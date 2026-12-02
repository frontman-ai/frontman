# Frontman Server
# Copyright (C) 2025 Frontman AI
#
# Licensed under the AGPL-3.0 — see LICENSE for details.
# Additional terms apply — see AI-SUPPLEMENTARY-TERMS.md

defmodule FrontmanServerWeb.OAuthController do
  use FrontmanServerWeb, :controller

  alias FrontmanServer.Accounts
  alias FrontmanServer.Accounts.WorkOS.AuthError
  alias FrontmanServerWeb.EmbeddedClientAuth
  alias FrontmanServerWeb.UserAuth

  import FrontmanServerWeb.UserAuth, only: [require_sudo_mode: 2]

  plug(:require_sudo_mode when action in [:link_request, :link_callback, :unlink])
  plug(EmbeddedClientAuth when action == :request)
  plug(FrontmanServerWeb.ConnectHandoff)

  def request(conn, %{"provider" => "email"}) do
    conn
    |> delete_session(:oauth_signin_state)
    |> delete_session(:pending_auth)
    |> start_magic_auth(conn.body_params["email"])
  end

  def request(conn, %{"provider" => provider}) do
    authorize(conn, %{provider: provider}, url(~p"/auth/callback"), :oauth_signin_state)
  end

  defp start_magic_auth(conn, email) do
    case Accounts.start_magic_auth(email) do
      {:ok, challenge} ->
        pending =
          Map.merge(challenge, %{
            "kind" => "magic_auth",
            "state" => new_state(),
            "request" => conn.assigns.embedded_request
          })

        conn |> put_session(:pending_auth, pending) |> redirect(to: ~p"/auth/verify-email")

      {:error, :invalid_email} ->
        conn
        |> put_status(422)
        |> put_flash(:error, "Enter a valid email address.")
        |> put_view(FrontmanServerWeb.UserSessionHTML)
        |> render(:new, form: Phoenix.Component.to_form(%{}, as: "user"))

      {:error, _reason} ->
        conn = put_flash(conn, :error, "Could not send a code. Please try again.")

        if get_session(conn, :pending_auth),
          do: redirect(conn, to: ~p"/auth/verify-email"),
          else: redirect(conn, to: login_path(conn))
    end
  end

  def callback(conn, params) do
    if valid_state?(conn, params, :oauth_signin_state) do
      request = get_session(conn, :oauth_signin_state)["embedded_request"]

      conn
      |> delete_session(:oauth_signin_state)
      |> assign(:embedded_request, request)
      |> assign(:oauth_signin_state, params["state"])
      |> complete_sign_in(params)
    else
      complete_sign_in(conn, %{})
    end
  end

  defp complete_sign_in(conn, %{"code" => code}) do
    require Logger

    signup_framework = get_session(conn, :signup_framework)

    case Accounts.authenticate_with_oauth(code, signup_framework) do
      {:ok, user} ->
        conn
        |> put_flash(:info, "Welcome!")
        |> UserAuth.log_in_user(user, %{"remember_me" => "true"})

      {:error, %AuthError{code: "email_verification_required"} = error} ->
        Logger.info("Email verification required, redirecting to verify-email page")

        conn
        |> put_session(:pending_auth, %{
          "token" => error.pending_authentication_token,
          "email" => error.email,
          "request" => conn.assigns.embedded_request,
          "state" => conn.assigns.oauth_signin_state
        })
        |> redirect(to: ~p"/auth/verify-email")

      {:error, _reason} ->
        Logger.debug("OAuth authentication failed")
        complete_sign_in(conn, %{})
    end
  end

  defp complete_sign_in(conn, params) do
    message =
      if params["error"] == "access_denied",
        do: "Sign in was cancelled.",
        else: "Authentication failed. Please try again."

    conn
    |> put_flash(:error, message)
    |> redirect(to: login_path(conn))
  end

  defp login_path(conn) do
    query =
      case conn.assigns[:embedded_request] do
        %{"origin" => origin, "state" => state} ->
          [embedded_origin: origin, embedded_state: state]

        nil ->
          []
      end

    ~p"/users/log-in?#{query}"
  end

  def verify_email_form(conn, _params) do
    case get_session(conn, :pending_auth) do
      nil ->
        conn
        |> put_flash(:error, "No pending verification. Please sign in again.")
        |> redirect(to: ~p"/users/log-in")

      pending ->
        conn
        |> assign(:embedded_request, pending["request"])
        |> FrontmanServerWeb.ConnectHandoff.call([])
        |> render(:verify_email,
          email: pending["email"],
          state: pending["state"],
          magic_auth: pending["kind"] == "magic_auth"
        )
    end
  end

  def verify_email(conn, _params) do
    state = conn.body_params["state"]
    signup_framework = get_session(conn, :signup_framework)

    case get_session(conn, :pending_auth) do
      %{"state" => ^state, "kind" => "magic_auth"} = pending when is_binary(state) ->
        conn
        |> assign(:embedded_request, pending["request"])
        |> handle_magic_auth(conn.body_params, pending, signup_framework)

      %{"state" => ^state, "token" => token, "request" => request} when is_binary(state) ->
        case Accounts.authenticate_with_email_verification(
               conn.body_params["code"],
               token,
               signup_framework
             ) do
          {:ok, user} ->
            conn
            |> assign(:embedded_request, request)
            |> delete_session(:pending_auth)
            |> put_flash(:info, "Email verified. Welcome!")
            |> UserAuth.log_in_user(user, %{"remember_me" => "true"})

          {:error, %AuthError{message: message}} ->
            conn
            |> put_flash(:error, message || "Invalid verification code. Please try again.")
            |> redirect(to: ~p"/auth/verify-email")

          {:error, _reason} ->
            conn
            |> put_flash(:error, "Verification failed. Please try again.")
            |> redirect(to: ~p"/auth/verify-email")
        end

      %{"kind" => "magic_auth"} ->
        conn
        |> put_flash(:error, "This form is out of date. Use the most recent code.")
        |> redirect(to: ~p"/auth/verify-email")

      _ ->
        conn
        |> put_flash(:error, "No pending verification. Please sign in again.")
        |> redirect(to: ~p"/users/log-in")
    end
  end

  defp handle_magic_auth(conn, %{"intent" => "resend"}, pending, _framework) do
    start_magic_auth(conn, pending["email"])
  end

  defp handle_magic_auth(conn, %{"intent" => "change_email"}, _pending, _framework) do
    conn |> delete_session(:pending_auth) |> redirect(to: login_path(conn))
  end

  defp handle_magic_auth(conn, params, pending, framework) do
    case Accounts.authenticate_with_magic_auth(pending, params["code"], framework) do
      {:ok, user} ->
        conn
        |> delete_session(:pending_auth)
        |> put_flash(:info, "Welcome!")
        |> UserAuth.log_in_user(user, %{"remember_me" => "true"})

      {:error, _reason} ->
        conn
        |> put_flash(:error, "Could not verify this code. Try again or request a new code.")
        |> redirect(to: ~p"/auth/verify-email")
    end
  end

  def link_request(conn, %{"provider" => provider}) do
    authorize(conn, %{provider: provider}, url(~p"/auth/link/callback"), :oauth_state)
  end

  def link_callback(conn, params) do
    if valid_state?(conn, params, :oauth_state),
      do: complete_link(delete_session(conn, :oauth_state), params),
      else: complete_link(conn, %{})
  end

  defp complete_link(conn, %{"code" => code}) do
    user = Accounts.scope_user(conn.assigns.current_scope)

    case Accounts.link_oauth_provider(user, code) do
      {:ok, identity} ->
        conn
        |> put_flash(:info, "#{provider_display_name(identity.provider)} connected successfully.")
        |> redirect(to: ~p"/users/settings")

      {:error, _reason} ->
        complete_link(conn, %{})
    end
  end

  defp complete_link(conn, %{"error" => "access_denied"}) do
    conn
    |> put_flash(:error, "Connection was cancelled.")
    |> redirect(to: ~p"/users/settings")
  end

  defp complete_link(conn, _params) do
    conn
    |> put_flash(:error, "Connection failed. Please try again.")
    |> redirect(to: ~p"/users/settings")
  end

  def unlink(conn, %{"provider" => provider}) do
    user = Accounts.scope_user(conn.assigns.current_scope)

    case Accounts.unlink_oauth_provider(user, provider) do
      {:ok, _identity} ->
        conn
        |> put_flash(:info, "#{provider_display_name(provider)} disconnected.")
        |> redirect(to: ~p"/users/settings")

      {:error, reason} when reason in [:not_found, :unsupported_provider] ->
        send_resp(conn, :not_found, "Not Found")
    end
  end

  defp authorize(conn, method, redirect_uri, key) do
    state = new_state()
    request = Map.merge(method, %{redirect_uri: redirect_uri, state: state})

    case Accounts.get_oauth_authorization_url(request) do
      {:ok, url} ->
        conn
        |> put_session(key, %{
          "state" => state,
          "embedded_request" => conn.assigns[:embedded_request]
        })
        |> redirect(external: url)

      {:error, :unsupported_provider} ->
        send_resp(conn, :not_found, "Not Found")
    end
  end

  defp new_state, do: :crypto.strong_rand_bytes(16) |> Base.url_encode64(padding: false)

  defp valid_state?(_conn, %{"state" => ""}, _key), do: false

  defp valid_state?(conn, %{"state" => state}, key) when is_binary(state) do
    case get_session(conn, key) do
      %{"state" => ^state} -> true
      _ -> false
    end
  end

  defp valid_state?(_conn, _params, _key), do: false

  defp provider_display_name("github"), do: "GitHub"
  defp provider_display_name("google"), do: "Google"
end
