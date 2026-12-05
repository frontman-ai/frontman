# Frontman Server
# Copyright (C) 2025 Frontman AI
#
# Licensed under the AGPL-3.0 — see LICENSE for details.
# Additional terms apply — see AI-SUPPLEMENTARY-TERMS.md

defmodule FrontmanServerWeb.Router do
  use FrontmanServerWeb, :router

  import FrontmanServerWeb.UserAuth

  pipeline :browser do
    plug(:accepts, ["html"])
    plug(:fetch_session)
    plug(:fetch_live_flash)
    plug(:put_root_layout, html: {FrontmanServerWeb.Layouts, :root})
    plug(:protect_from_forgery)
    plug(:put_secure_browser_headers)
    plug(:fetch_current_scope_for_user)
    plug(FrontmanServerWeb.Plugs.SentryContext)
  end

  pipeline :api do
    plug(:accepts, ["json"])
  end

  pipeline :connect_handoff do
    plug(:put_secure_browser_headers, %{
      "cache-control" => "no-store",
      "referrer-policy" => "no-referrer",
      "content-security-policy" => "base-uri 'self'; frame-ancestors 'self';"
    })
  end

  pipeline :bearer_api do
    plug(:accepts, ["json"])
    plug(:require_embedded_client_bearer_token)
    plug(FrontmanServerWeb.Plugs.SentryContext)
  end

  scope "/", FrontmanServerWeb do
    get("/.well-known/oauth-protected-resource/mcp", McpServerController, :metadata)
    get("/.well-known/oauth-protected-resource", McpServerController, :metadata)
    get("/.well-known/openai-apps-challenge", DomainVerificationController, :openai)
  end

  scope "/auth/mcp/workos", FrontmanServerWeb do
    pipe_through([:connect_handoff, :browser])
    get("/", ConnectHandoffController, :create, log: false)
  end

  scope "/auth/mcp/workos", FrontmanServerWeb do
    pipe_through([:connect_handoff, :browser, :require_authenticated_user])
    get("/pending", ConnectHandoffController, :show, log: false)
    post("/pending", ConnectHandoffController, :complete, log: false)
    post("/switch-account", ConnectHandoffController, :switch_account, log: false)
  end

  scope "/", FrontmanServerWeb do
    pipe_through(:browser)

    get("/", PageController, :home)
    get("/billing/stripe-return/success", BillingController, :stripe_return_success)
    get("/billing/stripe-return/cancel", BillingController, :stripe_return_cancel)

    get(
      "/billing/stripe-return/customer-portal",
      BillingController,
      :stripe_return_customer_portal
    )

    delete("/users/log-out", UserSessionController, :delete)
    get("/users/log-out", UserSessionController, :confirm_logout)
    get("/users/popup-complete", UserSessionController, :popup_complete)
  end

  scope "/health", FrontmanServerWeb do
    pipe_through(:api)

    get("/", HealthController, :index)
    get("/ready", HealthController, :ready)
  end

  scope "/auth", FrontmanServerWeb do
    pipe_through([:browser, :redirect_if_user_is_authenticated])

    get("/callback", OAuthController, :callback)
    get("/verify-email", OAuthController, :verify_email_form)
    post("/verify-email", OAuthController, :verify_email)
    post("/:provider", OAuthController, :request)
  end

  scope "/auth", FrontmanServerWeb do
    pipe_through([:browser, :require_authenticated_user])

    get("/link/callback", OAuthController, :link_callback)
    get("/:provider/link", OAuthController, :link_request)
    delete("/:provider/unlink", OAuthController, :unlink)
  end

  scope "/", FrontmanServerWeb do
    pipe_through([:browser, :redirect_if_user_is_authenticated])

    get("/users/register", UserSessionController, :new)

    get("/users/log-in", UserSessionController, :new)
    get("/users/log-in/:token", UserSessionController, :confirm)
    post("/users/log-in", UserSessionController, :create)
  end

  scope "/", FrontmanServerWeb do
    pipe_through([:connect_handoff, :browser, :require_authenticated_user])

    get("/wordpress/connect", ConnectHandoffController, :setup)
    post("/wordpress/connect/launch", ConnectHandoffController, :launch, log: false)
    get("/wordpress/connect/resume", WordPressApprovalController, :resume, log: false)
    post("/wordpress/connect/resume", WordPressApprovalController, :authorize, log: false)
    get("/wordpress/connect/returned", ConnectHandoffController, :returned, log: false)
    post("/wordpress/connect/returned", ConnectHandoffController, :continue_return, log: false)
    post("/wordpress/connect/site", ConnectHandoffController, :select_site, log: false)
    get("/wordpress/connect/status", ConnectHandoffController, :status, log: false)
    post("/wordpress/connect/checkout", ConnectHandoffController, :checkout, log: false)
    post("/wordpress/connect/portal", ConnectHandoffController, :portal, log: false)
  end

  scope "/", FrontmanServerWeb do
    pipe_through([:browser, :require_authenticated_user])

    get("/users/settings", UserSettingsController, :edit)
    put("/users/settings", UserSettingsController, :update)
    get("/users/settings/confirm-email/:token", UserSettingsController, :confirm_email)
  end

  scope "/api", FrontmanServerWeb do
    pipe_through(:api)

    get("/integrations/latest-versions", IntegrationsController, :latest_versions)
    post("/stripe/webhook", StripeWebhookController, :create)
    post("/support/questions", SupportQuestionController, :create, log: false)
    post("/wordpress/setup/inspect", WordPressApprovalController, :details, log: false)
    post("/wordpress/setup/approve", WordPressApprovalController, :approve, log: false)
  end

  scope "/api", FrontmanServerWeb do
    pipe_through(:bearer_api)

    delete("/client-token", ClientTokenController, :delete)
    post("/wordpress/connections", WordPressConnectionController, :create, log: false)
    get("/wordpress/connections/status", WordPressConnectionController, :status, log: false)

    get("/billing/status", BillingController, :status)
    post("/billing/checkout", BillingController, :checkout)
    post("/billing/customer-portal", BillingController, :customer_portal)

    get("/user/me", UserMeController, :show)
    get("/user/api-keys", UserApiKeyController, :index)
    post("/user/api-keys", UserApiKeyController, :create)
    get("/user/api-key-usage", UserApiKeyController, :usage)

    get("/oauth/anthropic/authorize-url", AnthropicOAuthController, :authorize_url)
    post("/oauth/anthropic/exchange", AnthropicOAuthController, :exchange)
    delete("/oauth/anthropic/disconnect", AnthropicOAuthController, :disconnect)
    get("/oauth/anthropic/status", AnthropicOAuthController, :status)

    post("/oauth/openai/initiate", OpenAIOAuthController, :initiate)
    post("/oauth/openai/poll", OpenAIOAuthController, :poll)
    delete("/oauth/openai/disconnect", OpenAIOAuthController, :disconnect)
    get("/oauth/openai/status", OpenAIOAuthController, :status)

    get("/user/custom-providers", CustomProvidersController, :index)
    post("/user/custom-providers", CustomProvidersController, :create)
    put("/user/custom-providers/:provider_id", CustomProvidersController, :update)
    delete("/user/custom-providers/:provider_id", CustomProvidersController, :delete)
  end

  if Application.compile_env(:frontman_server, :dev_routes) do
    import Phoenix.LiveDashboard.Router

    scope "/dev" do
      pipe_through(:browser)

      live_dashboard("/dashboard", metrics: FrontmanServerWeb.Telemetry)
      forward("/mailbox", Plug.Swoosh.MailboxPreview)
    end
  end
end
