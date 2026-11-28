defmodule FrontmanServer.Observability.MCPHandoff do
  @moduledoc "Telemetry contract shared by the MCP handoff controller and its observers."
  @enforce_keys [:stage, :outcome, :reason, :user_id]
  defstruct @enforce_keys ++
              [
                client: :unknown,
                setup_step: nil,
                blocker: nil,
                checkout_returned: false,
                onboarding_attempt_id: nil
              ]

  def telemetry_name, do: [:frontman_server, :mcp, :handoff]
end
