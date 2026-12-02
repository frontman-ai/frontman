# Frontman Server
# Copyright (C) 2025 Frontman AI
#
# Licensed under the AGPL-3.0 — see LICENSE for details.
# Additional terms apply — see AI-SUPPLEMENTARY-TERMS.md

defmodule FrontmanServer.Accounts.WorkOS do
  @moduledoc """
  Handles logins via WorkOS.

  This module provides functions to:
  - Generate authorization URLs for OAuth providers
  - Authenticate users with OAuth codes
  - Link/unlink OAuth providers to existing accounts
  - Handle email verification for providers that don't auto-verify
  """

  alias Ecto.Multi
  alias FrontmanServer.Accounts.Scope
  alias FrontmanServer.Accounts.User
  alias FrontmanServer.Accounts.UserIdentity
  alias FrontmanServer.Accounts.WorkOS.AuthError
  alias FrontmanServer.Repo
  alias FrontmanServer.Workers.EnterActivationCampaign
  alias FrontmanServer.Workers.NotifyDiscordNewUser
  alias FrontmanServer.Workers.SendWelcomeEmail
  alias FrontmanServer.Workers.SyncResendContact

  import Ecto.Changeset

  @supported_providers Application.compile_env!(:frontman_server, [
                         :workos_config,
                         :supported_providers
                       ])

  def complete_oauth2(%Scope{} = scope, external_auth_id)
      when is_binary(external_auth_id) do
    user = Scope.user(scope)
    config = Application.fetch_env!(:frontman_server, :workos_config)

    with :ok <- reconcile_connect_user(user, config),
         {:ok, %{redirect_uri: url}} when is_binary(url) <-
           WorkOS.Connect.complete_oauth2(
             workos_client(),
             %{external_auth_id: external_auth_id, user: %{id: user.id, email: user.email}},
             timeout: Keyword.fetch!(config, :receive_timeout_ms),
             max_retries: Keyword.fetch!(config, :completion_max_retries)
           ) do
      {:ok, url}
    else
      _ -> {:error, :connect_failed}
    end
  end

  defp reconcile_connect_user(user, config) do
    case user |> list_identities() |> Enum.map(& &1.provider_id) |> Enum.uniq() do
      [] ->
        :ok

      [provider_id] ->
        conflicting =
          UserIdentity |> UserIdentity.for_other_user(provider_id, user.id) |> Repo.exists?()

        if conflicting,
          do: {:error, :ambiguous_identity},
          else: reconcile_connect_identity(user.id, provider_id, config)

      _ ->
        {:error, :ambiguous_identity}
    end
  end

  defp reconcile_connect_identity(user_id, provider_id, config) do
    opts = [
      timeout: Keyword.fetch!(config, :receive_timeout_ms),
      max_retries: Keyword.fetch!(config, :completion_max_retries)
    ]

    case WorkOS.UserManagement.get_user(workos_client(), provider_id, opts) do
      {:ok, %WorkOS.User{id: ^provider_id, external_id: ^user_id}} ->
        :ok

      {:ok, %WorkOS.User{id: ^provider_id, external_id: external_id}}
      when external_id in [nil, ""] ->
        case WorkOS.UserManagement.update_user(
               workos_client(),
               provider_id,
               %{external_id: user_id},
               opts
             ) do
          {:ok, %WorkOS.User{id: ^provider_id, external_id: ^user_id}} -> :ok
          _ -> {:error, :identity_update_failed}
        end

      _ ->
        {:error, :identity_conflict}
    end
  end

  @doc "Requests a WorkOS-delivered sign-in code without creating a local account."
  def start_magic_auth(email) do
    case apply_action(User.sign_in_email_changeset(email), :validate) do
      {:ok, user} -> create_magic_auth(user.email)
      {:error, _changeset} -> {:error, :invalid_email}
    end
  end

  defp create_magic_auth(email) do
    config = Application.fetch_env!(:frontman_server, :workos_config)

    case WorkOS.UserManagement.create_magic_auth(workos_client(), %{email: email},
           timeout: Keyword.fetch!(config, :receive_timeout_ms),
           max_retries: 0
         ) do
      {:ok, %WorkOS.MagicAuthSendMagicAuthCodeAndReturnResponse{email: ^email, user_id: id}}
      when is_binary(id) and id != "" ->
        {:ok, %{"email" => email, "user_id" => id}}

      _ ->
        {:error, :magic_auth_unavailable}
    end
  end

  def authenticate_with_magic_auth(%{"email" => email, "user_id" => user_id}, code, framework)
      when is_binary(code) and byte_size(code) == 6 do
    body = %{
      client_id: workos_client_id(),
      client_secret: workos_api_key(),
      grant_type: "urn:workos:oauth:grant-type:magic-auth:code",
      email: email,
      code: code
    }

    case post_authenticate_request(body, "magic auth") do
      {:ok, "MagicAuth", %{"id" => ^user_id, "email" => ^email, "email_verified" => true} = user} ->
        sign_in_authenticated_user("MagicAuth", user, framework)

      _ ->
        {:error, :magic_auth_failed}
    end
  end

  def authenticate_with_magic_auth(_pending, _code, _framework), do: {:error, :invalid_code}

  @doc "Builds a hosted WorkOS authorization URL for a sign-in or provider link request."
  def get_authorization_url(%{provider: provider} = request)
      when provider in @supported_providers do
    opts =
      request
      |> Map.take([:redirect_uri, :state])
      |> Map.put(:provider, provider_to_workos(provider))

    {:ok, WorkOS.UserManagement.get_authorization_url(workos_client(), opts)}
  end

  def get_authorization_url(_request), do: {:error, :unsupported_provider}

  @doc """
  Authenticates a user with an OAuth authorization code.

  Hosted email sign-in requires a verified address and rejects conflicting local
  subject or account matches. Social sign-in resolves the provider identity first.

  Note: We use a raw HTTP call instead of the SDK to capture the full error
  response, including `pending_authentication_token` for email verification.
  """
  def authenticate_with_code(code, signup_framework \\ nil)

  def authenticate_with_code(code, signup_framework)
      when is_binary(code) and code != "" and
             (is_nil(signup_framework) or is_binary(signup_framework)) do
    with {:ok, method, claims} <- exchange_code(code) do
      sign_in_authenticated_user(method, claims, signup_framework)
    end
  end

  def authenticate_with_code(code, _signup_framework) when not is_binary(code) or code == "",
    do: {:error, {:invalid_argument, :code}}

  def authenticate_with_code(_code, _signup_framework),
    do: {:error, {:invalid_argument, :signup_framework}}

  @doc """
  Completes authentication after email verification.

  Used when the initial OAuth returns `email_verification_required`. The user
  receives a verification code via email, which is then submitted along with
  the pending authentication token to complete the flow.
  """
  def authenticate_with_email_verification(
        code,
        pending_authentication_token,
        signup_framework \\ nil
      )

  def authenticate_with_email_verification(code, pending_authentication_token, signup_framework)
      when is_binary(code) and code != "" and is_binary(pending_authentication_token) and
             pending_authentication_token != "" and
             (is_nil(signup_framework) or is_binary(signup_framework)) do
    body = %{
      client_id: workos_client_id(),
      client_secret: workos_api_key(),
      grant_type: "urn:workos:oauth:grant-type:email-verification:code",
      code: code,
      pending_authentication_token: pending_authentication_token
    }

    with {:ok, method, claims} <- post_authenticate_request(body, "email verify") do
      sign_in_authenticated_user(method, claims, signup_framework)
    end
  end

  def authenticate_with_email_verification("", _pending_authentication_token, _signup_framework),
    do: {:error, {:invalid_argument, :code}}

  def authenticate_with_email_verification(_code, "", _signup_framework),
    do: {:error, {:invalid_argument, :pending_authentication_token}}

  def authenticate_with_email_verification(code, _pending_authentication_token, _signup_framework)
      when not is_binary(code),
      do: {:error, {:invalid_argument, :code}}

  def authenticate_with_email_verification(_code, pending_authentication_token, _signup_framework)
      when not is_binary(pending_authentication_token),
      do: {:error, {:invalid_argument, :pending_authentication_token}}

  def authenticate_with_email_verification(_code, _token, _framework),
    do: {:error, {:invalid_argument, :signup_framework}}

  @doc """
  Links an OAuth provider to an existing user account.

  Returns `{:ok, identity}` on success or `{:error, changeset}` on failure.
  """
  def link_provider(%User{} = user, code) when is_binary(code) and code != "" do
    with {:ok, method, claims} <- exchange_code(code),
         {:ok, %{provider: provider} = profile} when provider in @supported_providers <-
           parse_profile(method, claims) do
      Repo.insert(build_identity_changeset(user, profile))
    else
      {:ok, _profile} -> {:error, :unsupported_provider}
      error -> error
    end
  end

  def link_provider(%User{}, _code), do: {:error, {:invalid_argument, :code}}

  @doc """
  Unlinks an OAuth provider from a user account.

  Returns `{:ok, identity}` on success or `{:error, :not_found}` if the identity doesn't exist.
  """
  def unlink_provider(%User{} = user, provider) when provider in @supported_providers do
    case get_identity_by_provider(user, provider) do
      nil -> {:error, :not_found}
      identity -> Repo.delete(identity)
    end
  end

  def unlink_provider(%User{}, _provider), do: {:error, :unsupported_provider}

  @doc """
  Lists all OAuth identities for a user.
  """
  def list_identities(%User{} = user) do
    UserIdentity
    |> UserIdentity.for_user(user.id)
    |> Repo.all()
  end

  @doc """
  Gets a specific identity by provider for a user.
  """
  def get_identity_by_provider(%User{} = user, provider) when is_binary(provider) do
    UserIdentity
    |> UserIdentity.for_user_and_provider(user.id, provider)
    |> Repo.one()
  end

  defp workos_to_provider("GitHubOAuth", _), do: {:ok, "github"}
  defp workos_to_provider("GoogleOAuth", _), do: {:ok, "google"}

  defp workos_to_provider(method, true) when method in ["MagicAuth", "Password"],
    do: {:ok, "email"}

  defp workos_to_provider(method, _) when method in ["MagicAuth", "Password"],
    do: {:error, {:invalid_auth_response_field, :email_verified}}

  defp workos_to_provider(authentication_method, _) do
    {:error, {:invalid_authentication_method, authentication_method}}
  end

  defp extract_name(user) do
    case Enum.reject([user["first_name"], user["last_name"]], &(&1 in [nil, ""])) do
      [] -> String.split(user["email"], "@", parts: 2) |> hd()
      parts -> Enum.join(parts, " ")
    end
  end

  @doc "Resolves identity data from a successful server-side WorkOS exchange, never from browser parameters."
  def sign_in_authenticated_user(method, claims, signup_framework) do
    with {:ok, profile} <- parse_profile(method, claims),
         {:ok, identity, user} <- sign_in_account(profile) do
      case Repo.transaction(build_oauth_multi(identity, user, profile, signup_framework)) do
        {:ok, %{user: user}} -> {:ok, user}
        {:error, _step, reason, _changes} -> {:error, reason}
      end
    end
  end

  defp sign_in_account(%{provider: "email"} = profile) do
    identities = Repo.all_by(UserIdentity, provider_id: profile.provider_id)
    identity = Enum.find(identities, List.first(identities), &(&1.provider == "email"))
    email_match = Repo.get_by(User, email: profile.provider_email)

    with {:ok, user} <- email_owner(identity, email_match) do
      verified_email_account(profile, user, identity, identities)
    end
  end

  defp sign_in_account(profile) do
    identity = Repo.one(UserIdentity.for_provider_identity(profile.provider, profile.provider_id))
    existing_user = Repo.get_by(User, email: profile.provider_email)
    {:ok, identity, existing_user}
  end

  defp email_owner(nil, email_match), do: {:ok, email_match}
  defp email_owner(identity, nil), do: {:ok, Repo.get!(User, identity.user_id)}
  defp email_owner(%{user_id: id}, %User{id: id} = user), do: {:ok, user}
  defp email_owner(_, _), do: {:error, :external_identity_conflict}

  defp verified_email_account(profile, user, identity, identities) do
    owner_id = user && user.id

    cond do
      profile.external_id not in [nil, "", owner_id] or
          Enum.any?(identities, &(&1.user_id != owner_id)) ->
        {:error, :external_identity_conflict}

      match?(%User{confirmed_at: nil}, user) ->
        {:error, :unconfirmed_account}

      user && Enum.any?(list_identities(user), &(&1.provider_id != profile.provider_id)) ->
        {:error, :external_identity_conflict}

      true ->
        {:ok, identity, user}
    end
  end

  defp build_oauth_multi(%UserIdentity{} = identity, _existing_user, _profile, _signup_framework) do
    now = DateTime.utc_now(:second)

    Multi.new()
    |> Multi.update(:identity, UserIdentity.touch_changeset(identity))
    |> Multi.update(
      :user,
      User |> Repo.get!(identity.user_id) |> change(last_signed_in_at: now)
    )
  end

  defp build_oauth_multi(nil, %User{} = user, profile, _signup_framework) do
    now = DateTime.utc_now(:second)

    Multi.new()
    |> Multi.insert(:identity, build_identity_changeset(user, profile))
    |> Multi.update(:user, change(user, last_signed_in_at: now))
  end

  defp build_oauth_multi(nil, nil, profile, signup_framework) do
    Multi.new()
    |> Multi.insert(
      :user,
      User.oauth_registration_changeset(%User{}, %{
        email: profile.provider_email,
        name: profile.provider_name
      })
    )
    |> Multi.insert(:identity, fn %{user: user} ->
      build_identity_changeset(user, profile)
    end)
    |> Oban.insert(:welcome_email, fn %{user: user} ->
      SendWelcomeEmail.new(%{user_id: user.id})
    end)
    |> Oban.insert(:sync_resend_contact, fn %{user: user} ->
      SyncResendContact.new(%{user_id: user.id})
    end)
    |> Oban.insert(:activation_entry, fn %{user: user} ->
      EnterActivationCampaign.new(%{user_id: user.id})
    end)
    |> Oban.insert(:notify_discord, fn %{user: user} ->
      NotifyDiscordNewUser.new(notify_discord_args(user.id, signup_framework))
    end)
  end

  defp notify_discord_args(user_id, nil), do: %{user_id: user_id}
  defp notify_discord_args(user_id, framework), do: %{user_id: user_id, framework: framework}

  defp build_identity_changeset(user, profile) do
    %UserIdentity{user_id: user.id}
    |> UserIdentity.changeset(profile)
    |> put_change(:last_signed_in_at, DateTime.utc_now(:second))
  end

  defp provider_to_workos("github"), do: "GitHubOAuth"
  defp provider_to_workos("google"), do: "GoogleOAuth"

  defp exchange_code(code) do
    body = %{
      client_id: workos_client_id(),
      client_secret: workos_api_key(),
      grant_type: "authorization_code",
      code: code
    }

    post_authenticate_request(body, "auth")
  end

  defp post_authenticate_request(body, context, attempt \\ 1) do
    require Logger

    config = Application.fetch_env!(:frontman_server, :workos_config)
    max_attempts = Keyword.fetch!(config, :max_attempts)

    case Req.post(
           "#{Keyword.fetch!(config, :api_base)}/user_management/authenticate",
           [
             json: body,
             redirect: false,
             receive_timeout: Keyword.fetch!(config, :receive_timeout_ms),
             connect_options: [timeout: Keyword.fetch!(config, :connect_timeout_ms)]
           ] ++ Application.get_env(:frontman_server, :workos_req_options, [])
         ) do
      {:ok,
       %Req.Response{status: 200, body: %{"authentication_method" => method, "user" => user}}} ->
        {:ok, method, user}

      {:ok, %Req.Response{status: 200}} ->
        {:error, :invalid_auth_response}

      {:ok, %Req.Response{status: status, body: error_body}} when is_map(error_body) ->
        Logger.debug("WorkOS #{context} error - status: #{status}")
        {:error, AuthError.from_response(error_body)}

      {:ok, %Req.Response{}} ->
        {:error, :invalid_auth_response}

      {:error, %Req.TransportError{reason: :closed}} when attempt < max_attempts ->
        Logger.warning(
          "WorkOS #{context} request transport closed (attempt #{attempt}/#{max_attempts}); retrying"
        )

        post_authenticate_request(body, context, attempt + 1)

      {:error, %Req.TransportError{reason: :closed} = reason} ->
        Logger.error(
          "WorkOS #{context} request failed after #{attempt} attempt(s): #{inspect(reason)}"
        )

        {:error, reason}

      {:error, reason} ->
        Logger.error("WorkOS #{context} request failed")
        {:error, reason}
    end
  end

  defp parse_profile(authentication_method, user) when is_map(user) do
    with {:ok, user_id} <- require_non_empty_binary(user["id"], :user_id),
         {:ok, user_email} <- require_non_empty_binary(user["email"], :user_email),
         {:ok, auth_method} <-
           require_non_empty_binary(authentication_method, :authentication_method),
         {:ok, provider} <- workos_to_provider(auth_method, user["email_verified"]) do
      {:ok,
       %{
         provider: provider,
         provider_id: user_id,
         provider_email: user_email,
         provider_name: extract_name(user),
         provider_avatar_url: user["profile_picture_url"],
         external_id: user["external_id"]
       }}
    end
  end

  defp parse_profile(_, _), do: {:error, :invalid_auth_response}

  defp require_non_empty_binary("", field), do: {:error, {:invalid_auth_response_field, field}}
  defp require_non_empty_binary(value, _field) when is_binary(value), do: {:ok, value}

  defp require_non_empty_binary(_value, field),
    do: {:error, {:invalid_auth_response_field, field}}

  defp workos_client do
    config = Application.fetch_env!(:frontman_server, :workos_config)

    WorkOS.client(
      api_key: workos_api_key(),
      client_id: workos_client_id(),
      base_url: Keyword.fetch!(config, :api_base)
    )
  end

  defp workos_api_key do
    Application.get_env(:workos, WorkOS.Client)[:api_key]
  end

  defp workos_client_id do
    Application.get_env(:workos, WorkOS.Client)[:client_id]
  end
end
