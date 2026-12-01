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
  plug(EmbeddedClientAuth when action in [:request, :email_request])
  plug(FrontmanServerWeb.ConnectHandoff)

  def request(conn, %{"provider" => provider}) do
    authorize(conn, :oauth_signin_state, fn state ->
      Accounts.get_oauth_authorization_url(provider, url(~p"/auth/callback"), state)
    end)
  end

  def email_request(%{body_params: %{"email" => email}} = conn, _params) when is_binary(email) do
    authorize(conn, :oauth_signin_state, fn state ->
      Accounts.get_email_authorization_url(email, url(~p"/auth/callback"), state)
    end)
  end

  def email_request(conn, _params), do: invalid_email(conn)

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

    query =
      case conn.assigns[:embedded_request] do
        %{"origin" => origin, "state" => state} ->
          [embedded_origin: origin, embedded_state: state]

        nil ->
          []
      end

    conn
    |> put_flash(:error, message)
    |> redirect(to: ~p"/users/log-in?#{query}")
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
        |> render(:verify_email, email: pending["email"], state: pending["state"])
    end
  end

  def verify_email(conn, %{"code" => code} = params) do
    state = params["state"]
    signup_framework = get_session(conn, :signup_framework)

    case get_session(conn, :pending_auth) do
      %{"state" => ^state, "token" => token, "request" => request} when is_binary(state) ->
        case Accounts.authenticate_with_email_verification(code, token, signup_framework) do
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

      _ ->
        conn
        |> put_flash(:error, "No pending verification. Please sign in again.")
        |> redirect(to: ~p"/users/log-in")
    end
  end

  def link_request(conn, %{"provider" => provider}) do
    authorize(conn, :oauth_state, fn state ->
      Accounts.get_oauth_authorization_url(provider, url(~p"/auth/link/callback"), state)
    end)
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

      {:error, %error{}} when error in [AuthError, Req.TransportError, Ecto.Changeset] ->
        complete_link(conn, %{})

      {:error, {tag, _detail}}
      when tag in [
             :invalid_argument,
             :invalid_auth_response,
             :invalid_auth_response_field,
             :invalid_authentication_method
           ] ->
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

  defp authorize(conn, key, authorization_url) do
    state = :crypto.strong_rand_bytes(16) |> Base.url_encode64(padding: false)

    case authorization_url.(state) do
      {:ok, url} ->
        conn
        |> put_session(key, %{
          "state" => state,
          "embedded_request" => conn.assigns[:embedded_request]
        })
        |> redirect(external: url)

      {:error, :unsupported_provider} ->
        send_resp(conn, :not_found, "Not Found")

      {:error, :invalid_email} ->
        invalid_email(conn)
    end
  end

  defp invalid_email(conn) do
    conn
    |> put_status(422)
    |> put_flash(:error, "Enter a valid email address.")
    |> put_view(FrontmanServerWeb.UserSessionHTML)
    |> render(:new, form: Phoenix.Component.to_form(%{}, as: "user"))
  end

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
