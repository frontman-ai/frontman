# Frontman Server
# Copyright (C) 2025 Frontman AI
#
# Licensed under the AGPL-3.0 — see LICENSE for details.
# Additional terms apply — see AI-SUPPLEMENTARY-TERMS.md

defmodule FrontmanServer do
  @moduledoc """
  FrontmanServer keeps the contexts that define your domain
  and business logic.

  Contexts are also responsible for managing your data, regardless
  if it comes from the database, an external API or others.
  """

  @base_exports [
    {Accounts, []},
    {Billing, []},
    {Agents, []},
    {Organizations, []},
    {Providers, []},
    WordPress,
    WordPress.Installation,
    WordPress.Onboarding,
    {Skills, []},
    {Support, []},
    {Tasks, []},
    {Frameworks, []},
    BrandTokens,
    Repo,
    Vault,
    Image,
    CurrentPageContext,
    PublicURL,
    SubscriptionWebhook,
    Mailer,
    Release,
    Encrypted.Binary,
    {Tools, []},
    Observability.ConsoleHandler,
    Observability.Heap,
    Observability.MCPHandoff,
    Observability.SentryContext,
    Workers.GenerateTitle,
    Workers.EnterActivationCampaign,
    Workers.NotifyDiscordNewUser,
    Workers.SendAgentFeedbackToDiscord,
    Workers.SendWelcomeEmail,
    Workers.SyncResendContact
  ]

  @exports (case Mix.env() do
              :test -> @base_exports ++ [DataCase, ExecutionCase, Test.Fixtures.LLMProvider]
              _ -> @base_exports
            end)

  use Boundary, deps: [FrontmanServer.Protocols.MCP], exports: @exports
end
