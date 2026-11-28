defmodule FrontmanServerWeb.MCP.HandoffEvent do
  @moduledoc "The server-side decision recorded at an MCP handoff, before the assistant is known."
  require Logger

  alias FrontmanServer.Observability.MCPHandoff

  def access(scope, stage, context) do
    {outcome, reason} =
      case context.blocker do
        :none -> {:allowed, :eligible_subscription}
        :subscription_required -> {:blocked, :no_subscription}
        :subscription_inactive -> {:blocked, :ineligible_subscription}
        blocker -> {:blocked, blocker}
      end

    emit(scope, stage, outcome, reason, context)
  end

  def redirected(scope, context), do: emit(scope, :completion, :redirected, :authorized, context)

  def authorization_failed(scope, context),
    do: emit(scope, :completion, :failed, :authorization_failed, context)

  def invalid(scope, stage), do: emit(scope, stage, :failed, :invalid_request, %{})

  defp emit(scope, stage, outcome, reason, context) do
    event =
      %MCPHandoff{
        stage: stage,
        outcome: outcome,
        reason: reason,
        user_id: scope && scope.user.id
      }
      |> struct!(context)

    :telemetry.execute(MCPHandoff.telemetry_name(), %{count: 1}, event)

    Logger.info(
      "MCP handoff stage=#{event.stage} outcome=#{event.outcome} reason=#{event.reason} client=#{event.client}"
    )
  end
end
