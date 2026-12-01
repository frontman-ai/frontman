# Frontman Server
# Copyright (C) 2025 Frontman AI
#
# Licensed under the AGPL-3.0 — see LICENSE for details.
# Additional terms apply — see AI-SUPPLEMENTARY-TERMS.md

defmodule FrontmanServer.Accounts.WorkOS do
  @moduledoc """
  Handles WorkOS authentication via social providers and hosted AuthKit.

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
  alias FrontmanServer.Accounts.UserToken
  alias FrontmanServer.Accounts.WorkOS.AuthError
  alias FrontmanServer.Repo
  alias FrontmanServer.Workers.EnterActivationCampaign
  alias FrontmanServer.Workers.NotifyDiscordNewUser
  alias FrontmanServer.Workers.SendWelcomeEmail
  alias FrontmanServer.Workers.SyncResendContact

  import Ecto.Changeset

  @supported_providers Application.compile_env!(:frontman_server, :workos_config)
                       |> Keyword.fetch!(:supported_providers)

  def complete_oauth2(%Scope{} = scope, external_auth_id)
      when is_binary(external_auth_id) do
    config = Application.fetch_env!(:frontman_server, :workos_config)

    with %User{} = user <- Repo.get(User, Scope.user_id(scope)),
         :ok <- reconcile_connect_user(user, config),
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

  defp reconcile_connect_user(%User{workos_user_id: nil}, _config), do: :ok

  defp reconcile_connect_user(%User{id: user_id, workos_user_id: subject}, config) do
    opts = [
      timeout: Keyword.fetch!(config, :receive_timeout_ms),
      max_retries: Keyword.fetch!(config, :completion_max_retries)
    ]

    case WorkOS.UserManagement.get_user(workos_client(), subject, opts) do
      {:ok, %WorkOS.User{id: ^subject, external_id: ^user_id}} ->
        :ok

      {:ok, %WorkOS.User{id: ^subject, external_id: external_id}}
      when external_id in [nil, ""] ->
        case WorkOS.UserManagement.update_user(
               workos_client(),
               subject,
               %{external_id: user_id},
               opts
             ) do
          {:ok, %WorkOS.User{id: ^subject, external_id: ^user_id}} -> :ok
          _ -> {:error, :identity_update_failed}
        end

      _ ->
        {:error, :identity_conflict}
    end
  end

  @doc """
  Generates a WorkOS authorization URL for the given provider.

  ## Examples

      iex> get_authorization_url("github", "http://localhost:4000/auth/github/callback")
      {:ok, "https://api.workos.com/..."}

  """
  def get_authorization_url(provider, redirect_uri, state \\ nil)

  def get_authorization_url(provider, redirect_uri, state)
      when provider in @supported_providers do
    opts =
      %{
        provider: provider_to_workos(provider),
        redirect_uri: redirect_uri,
        state: state
      }
      |> Map.reject(fn {_k, v} -> is_nil(v) end)

    {:ok, WorkOS.UserManagement.get_authorization_url(workos_client(), opts)}
  end

  def get_authorization_url(_provider, _redirect_uri, _state) do
    {:error, :unsupported_provider}
  end

  @doc "Starts hosted AuthKit with an email hint, not a claim about who authenticated."
  def get_email_authorization_url(email, redirect_uri, state)
      when is_binary(redirect_uri) and is_binary(state) and state != "" do
    changeset =
      User.email_changeset(%User{}, %{email: normalize_email_hint(email)}, validate_unique: false)

    if changeset.valid? do
      {:ok,
       WorkOS.UserManagement.get_authorization_url(workos_client(), %{
         provider: "authkit",
         login_hint: get_field(changeset, :email),
         redirect_uri: redirect_uri,
         state: state,
         max_age: 0
       })}
    else
      {:error, :invalid_email}
    end
  end

  defp normalize_email_hint(email) when is_binary(email),
    do: email |> String.trim() |> String.downcase()

  defp normalize_email_hint(_email), do: nil

  @doc """
  Authenticates a user with an OAuth authorization code.

  This function:
  1. Exchanges the code with WorkOS for user profile data
  2. Extracts the provider from the authentication_method in the response
  3. Signs in the local owner of the verified WorkOS subject, regardless of method
  4. Claims an existing account by verified email when it has no WorkOS subject
  5. Creates a new user + identity → logs in

  Returns `{:ok, user}` on success or `{:error, reason}` on failure.

  Note: We use a raw HTTP call instead of the SDK to capture the full error
  response, including `pending_authentication_token` for email verification.
  """
  def authenticate_with_code(code, signup_framework \\ nil)

  def authenticate_with_code(code, nil) when is_binary(code) and code != "" do
    authenticate_with_code_internal(code, nil)
  end

  def authenticate_with_code(code, signup_framework)
      when is_binary(code) and code != "" and is_binary(signup_framework) do
    authenticate_with_code_internal(code, signup_framework)
  end

  def authenticate_with_code("", _signup_framework), do: {:error, {:invalid_argument, :code}}

  def authenticate_with_code(code, _signup_framework) when not is_binary(code),
    do: {:error, {:invalid_argument, :code}}

  def authenticate_with_code(_code, _signup_framework),
    do: {:error, {:invalid_argument, :signup_framework}}

  defp authenticate_with_code_internal(code, signup_framework) do
    with {:ok, body} <- authenticate_with_code_raw(code) do
      sign_in_from_auth_response(body, signup_framework)
    end
  end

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

  def authenticate_with_email_verification(code, pending_authentication_token, nil)
      when is_binary(code) and code != "" and is_binary(pending_authentication_token) and
             pending_authentication_token != "" do
    authenticate_with_email_verification_internal(code, pending_authentication_token, nil)
  end

  def authenticate_with_email_verification(code, pending_authentication_token, signup_framework)
      when is_binary(code) and code != "" and is_binary(pending_authentication_token) and
             pending_authentication_token != "" and is_binary(signup_framework) do
    authenticate_with_email_verification_internal(
      code,
      pending_authentication_token,
      signup_framework
    )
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

  def authenticate_with_email_verification(
        _code,
        _pending_authentication_token,
        _signup_framework
      ),
      do: {:error, {:invalid_argument, :signup_framework}}

  defp authenticate_with_email_verification_internal(
         code,
         pending_authentication_token,
         signup_framework
       ) do
    body = %{
      client_id: workos_client_id(),
      client_secret: workos_api_key(),
      grant_type: "urn:workos:oauth:grant-type:email-verification:code",
      code: code,
      pending_authentication_token: pending_authentication_token
    }

    with {:ok, response_body} <- post_authenticate_request(body, "email verify") do
      sign_in_from_auth_response(response_body, signup_framework)
    end
  end

  @doc "Processes a successful server-to-server authentication response. Never pass browser input."
  def sign_in_from_auth_response(body, signup_framework) do
    with {:ok, profile} <- extract_profile(body) do
      find_or_create_user_from_oauth(profile, signup_framework)
    end
  end

  @doc """
  Links an OAuth provider to an existing user account.

  Returns `{:ok, identity}` on success or `{:error, changeset}` on failure.
  """
  def link_provider(%User{} = user, code) when is_binary(code) and code != "" do
    with {:ok, body} <- authenticate_with_code_raw(code),
         {:ok, %{provider: provider} = profile} when provider in @supported_providers <-
           extract_profile(body) do
      create_identity(user, profile)
    else
      {:ok, profile} -> {:error, {:invalid_authentication_method, profile.provider}}
      {:error, _} = error -> error
    end
  end

  def link_provider(%User{}, ""), do: {:error, {:invalid_argument, :code}}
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

  defp extract_profile(%{
         "user" => %{"email_verified" => true} = user,
         "authentication_method" => auth_method
       }) do
    with {:ok, subject} <- require_non_empty_binary(user["id"], :user_id),
         {:ok, email} <- require_non_empty_binary(user["email"], :user_email),
         {:ok, provider} <- workos_to_provider(auth_method) do
      {:ok,
       %{
         provider: provider,
         subject: subject,
         external_id: user["external_id"],
         provider_email: email,
         provider_name: extract_name(user),
         provider_avatar_url: user["profile_picture_url"]
       }}
    end
  end

  defp extract_profile(_response), do: {:error, {:invalid_auth_response_field, :email_verified}}

  defp workos_to_provider(method) when method in ["MagicAuth", "Password"], do: {:ok, "email"}
  defp workos_to_provider("GitHubOAuth"), do: {:ok, "github"}
  defp workos_to_provider("GoogleOAuth"), do: {:ok, "google"}

  defp workos_to_provider(authentication_method) do
    {:error, {:invalid_authentication_method, authentication_method}}
  end

  defp extract_name(user) do
    first_name = user["first_name"]
    last_name = user["last_name"]
    email = user["email"]

    case first_name do
      nil -> extract_name_from_last_name_or_email(last_name, email)
      "" -> extract_name_from_last_name_or_email(last_name, email)
      value -> extract_name_with_last_name(value, last_name)
    end
  end

  defp extract_name_with_last_name(first_name, nil), do: first_name
  defp extract_name_with_last_name(first_name, ""), do: first_name
  defp extract_name_with_last_name(first_name, last_name), do: "#{first_name} #{last_name}"

  defp extract_name_from_last_name_or_email(nil, email), do: extract_name_from_email(email)
  defp extract_name_from_last_name_or_email("", email), do: extract_name_from_email(email)
  defp extract_name_from_last_name_or_email(last_name, _email), do: last_name

  defp extract_name_from_email(nil), do: "Unknown"
  defp extract_name_from_email(""), do: "Unknown"

  defp extract_name_from_email(email) do
    email
    |> String.split("@")
    |> List.first()
  end

  defp find_or_create_user_from_oauth(profile, signup_framework) do
    user =
      Repo.get_by(User, workos_user_id: profile.subject) ||
        Repo.get_by(User, email: profile.provider_email)

    cond do
      not matches_external_id?(user, profile.external_id) ->
        {:error, :external_identity_conflict}

      is_nil(user) ->
        register_user(profile, signup_framework)

      true ->
        sign_in_user(user, profile)
    end
  end

  defp sign_in_user(user, profile) do
    Repo.transact(fn ->
      now = DateTime.utc_now(:second)
      updates = [last_signed_in_at: now, updated_at: now]

      if user.workos_user_id == profile.subject do
        UserIdentity.for_user_and_provider(user.id, profile.provider)
        |> Repo.update_all(set: updates)
      end

      with {:ok, user, ownership} <-
             claim_subject(user, profile.subject, profile.provider_email, updates),
           {:ok, user} <- confirm_for_sign_in(user),
           {:ok, _} <- record_login_method(ownership, user, profile) do
        {:ok, user}
      end
    end)
  end

  defp confirm_for_sign_in(%User{confirmed_at: nil, hashed_password: hash}) when not is_nil(hash),
    do: {:error, :unconfirmed_password}

  defp confirm_for_sign_in(%User{confirmed_at: nil} = user) do
    Repo.delete_all(UserToken.by_user(user.id))
    Repo.update(User.confirm_changeset(user))
  end

  defp confirm_for_sign_in(user), do: {:ok, user}

  defp record_login_method(:claimed, user, profile),
    do: Repo.insert(build_identity_changeset(user, profile))

  defp record_login_method(:owned, _user, _profile), do: {:ok, nil}

  defp register_user(profile, signup_framework) do
    Multi.new()
    |> Multi.insert(
      :user,
      User.oauth_registration_changeset(%User{workos_user_id: profile.subject}, %{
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
    |> Repo.transaction()
    |> registration_result(profile)
  end

  defp registration_result({:ok, %{user: user}}, _profile), do: {:ok, user}

  defp registration_result({:error, :user, changeset, _}, profile) do
    if Enum.any?(changeset.errors, &ownership_collision?/1) do
      case Repo.get_by(User, workos_user_id: profile.subject, email: profile.provider_email) do
        %User{} = owner -> sign_in_user(owner, profile)
        nil -> {:error, :external_identity_conflict}
      end
    else
      {:error, changeset}
    end
  end

  defp registration_result({:error, _, reason, _}, _profile), do: {:error, reason}

  defp ownership_collision?({field, {_message, opts}}) when field in [:workos_user_id, :email],
    do: opts[:constraint] == :unique or opts[:validation] == :unsafe_unique

  defp ownership_collision?(_error), do: false

  defp notify_discord_args(user_id, nil), do: %{user_id: user_id}
  defp notify_discord_args(user_id, framework), do: %{user_id: user_id, framework: framework}

  defp build_identity_changeset(user, profile) do
    %UserIdentity{}
    |> UserIdentity.changeset(%{
      user_id: user.id,
      provider: profile.provider,
      provider_email: profile.provider_email,
      provider_name: profile.provider_name,
      provider_avatar_url: profile.provider_avatar_url
    })
    |> put_change(:last_signed_in_at, DateTime.utc_now(:second))
  end

  defp matches_external_id?(_user, external_id) when external_id in [nil, ""], do: true
  defp matches_external_id?(%User{id: id}, id), do: true
  defp matches_external_id?(_user, _id), do: false

  defp create_identity(user, profile) do
    Repo.transact(fn ->
      with true <- matches_external_id?(user, profile.external_id),
           {:ok, user, _} <-
             claim_subject(user, profile.subject, nil, updated_at: DateTime.utc_now(:second)) do
        Repo.insert(build_identity_changeset(user, profile))
      else
        _ -> {:error, %AuthError{code: "identity_already_linked"}}
      end
    end)
  end

  defp claim_subject(%User{workos_user_id: nil, id: id}, subject, email, updates) do
    query = User.for_workos_update(id, nil, email)

    case Repo.update_all(query, set: [{:workos_user_id, subject} | updates]) do
      {1, [user]} -> {:ok, user, :claimed}
      {0, []} -> update_owner(id, subject, updates)
    end
  rescue
    error in Postgrex.Error ->
      case error.postgres do
        %{code: :unique_violation, constraint: "users_workos_user_id_index"} ->
          {:error, :external_identity_conflict}

        _ ->
          reraise error, __STACKTRACE__
      end
  end

  defp claim_subject(%User{workos_user_id: subject, id: id}, subject, _email, updates),
    do: update_owner(id, subject, updates)

  defp claim_subject(_user, _subject, _email, _updates), do: {:error, :external_identity_conflict}

  defp update_owner(id, subject, updates) do
    case Repo.update_all(User.for_workos_update(id, subject), set: updates) do
      {1, [user]} -> {:ok, user, :owned}
      {0, []} -> {:error, :external_identity_conflict}
    end
  end

  defp provider_to_workos("github"), do: "GitHubOAuth"
  defp provider_to_workos("google"), do: "GoogleOAuth"

  defp authenticate_with_code_raw(code) do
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
             receive_timeout: Keyword.fetch!(config, :receive_timeout_ms),
             connect_options: [timeout: Keyword.fetch!(config, :connect_timeout_ms)]
           ] ++ Application.get_env(:frontman_server, :workos_req_options, [])
         ) do
      {:ok, %Req.Response{status: 200, body: response_body}} ->
        {:ok, response_body}

      {:ok, %Req.Response{status: status, body: error_body}} ->
        Logger.debug("WorkOS #{context} error - status: #{status}")
        {:error, AuthError.from_response(error_body)}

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
        Logger.error("WorkOS #{context} request failed: #{inspect(reason)}")
        {:error, reason}
    end
  end

  defp require_non_empty_binary(value, field) when is_binary(value) do
    if String.trim(value) == "",
      do: {:error, {:invalid_auth_response_field, field}},
      else: {:ok, value}
  end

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
