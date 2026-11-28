defmodule FrontmanServer.Observability.Heap do
  @moduledoc "Delivers signed-in MCP events to the same Heap identity as the embedded client."
  require Logger

  alias FrontmanServer.Observability.MCPHandoff

  def attach do
    case :telemetry.attach_many(
           __MODULE__,
           [MCPHandoff.telemetry_name(), [:frontman_server, :mcp, :tool_call, :stop]],
           &__MODULE__.handle_event/4,
           nil
         ) do
      :ok -> :ok
      {:error, :already_exists} -> :ok
    end
  end

  def handle_event(_, _, %MCPHandoff{user_id: nil}, _), do: :ok

  def handle_event(_, _, %MCPHandoff{} = event, _) do
    track(
      "mcp_handoff",
      event.user_id,
      Map.take(event, [
        :stage,
        :outcome,
        :reason,
        :client,
        :setup_step,
        :blocker,
        :checkout_returned,
        :onboarding_attempt_id
      ])
    )
  end

  def handle_event(
        [:frontman_server, :mcp, :tool_call, :stop],
        _measurements,
        %{user_id: user_id, client: client, tool_category: category, outcome: outcome},
        _config
      )
      when is_binary(user_id) and client in ["chatgpt", "claude", "unknown"] and
             category in [:discovery, :wordpress, :unknown] and outcome in [:success, :failure],
      do:
        track("mcp_tool_call_completed", user_id, %{
          client: client,
          tool_category: category,
          outcome: outcome
        })

  defp track(name, user_id, properties) do
    if app_id = Application.get_env(:frontman_server, :heap_app_id) do
      payload = %{
        app_id: app_id,
        event: name,
        identity: user_id,
        properties: properties,
        timestamp: DateTime.utc_now() |> DateTime.to_iso8601(),
        idempotency_key: Ecto.UUID.generate()
      }

      deliver(payload)
    end
  end

  defp deliver(payload) do
    case Task.Supervisor.start_child(FrontmanServer.HeapSupervisor, fn ->
           post(payload)
         end) do
      {:ok, _pid} -> :ok
      {:error, :max_children} -> {:error, :capacity}
    end
  catch
    :exit, _reason -> {:error, :unavailable}
  end

  defp post(payload) do
    case Req.post("https://heapanalytics.com/api/track",
           json: payload,
           redirect: false,
           retry: false,
           connect_options: [timeout: 2_000],
           receive_timeout: 5_000
         ) do
      {:ok, %{status: status}} when status in 200..299 -> :ok
      {:ok, _response} -> Logger.warning("Heap delivery failed; event dropped")
      {:error, _reason} -> Logger.warning("Heap delivery failed; event dropped")
    end
  end
end
