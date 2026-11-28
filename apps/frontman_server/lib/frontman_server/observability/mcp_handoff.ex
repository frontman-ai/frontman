defmodule FrontmanServer.Observability.MCPHandoff do
  @moduledoc "Telemetry contract shared by the MCP handoff controller and its observers."
  @enforce_keys [:stage, :status, :user_id]
  defstruct @enforce_keys ++
              [
                checkout_returned: false,
                onboarding_attempt_id: nil
              ]

  def telemetry_name, do: [:frontman_server, :mcp, :handoff]
end
