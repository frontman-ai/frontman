defmodule FrontmanServer.Observability.Heap do
  @moduledoc "Delivers signed-in MCP events to the same Heap identity as the embedded client."
  use Oban.Worker, queue: :default, max_attempts: 1
  require Logger

  alias FrontmanServer.Observability.MCPHandoff

  def attach do
    case :telemetry.attach(
           __MODULE__,
           MCPHandoff.telemetry_name(),
           &__MODULE__.enqueue/4,
           nil
         ) do
      :ok -> :ok
      {:error, :already_exists} -> :ok
    end
  end

  def enqueue(_, _, %MCPHandoff{user_id: nil}, _), do: :ok

  def enqueue(_, _, %MCPHandoff{} = event, _) do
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

  def tool_call_completed(user_id, client, category, outcome)
      when is_binary(user_id) and client in ["chatgpt", "claude", "unknown"] and
             category in [:discovery, :wordpress, :unknown] and outcome in [:success, :failure],
      do:
        track("mcp_tool_call_completed", user_id, %{
          client: client,
          tool_category: category,
          outcome: outcome
        })

  def client("https://claude.ai/oauth/mcp-oauth-client-metadata"), do: "claude"
  def client("https://chatgpt.com/oauth/client.json"), do: "chatgpt"
  def client(_), do: "unknown"

  @doc "Retained only to drain jobs persisted before task-based delivery."
  @impl true
  def perform(%Oban.Job{args: payload}) do
    if payload["app_id"] == Application.get_env(:frontman_server, :heap_app_id) do
      post(payload)
    end

    :ok
  end

  defp track(name, user_id, properties) do
    :telemetry.execute([:frontman_server, :heap, :event], %{count: 1}, %{
      event: name,
      identity: user_id,
      properties: properties
    })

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
