defmodule FrontmanServerWeb.ConnectHandoff do
  @moduledoc false
  import Plug.Conn

  def init(opts), do: opts

  def setup([], _selected, _status), do: {:site, :site_required}
  def setup(_sites, nil, _status), do: {:site, :site_selection_required}
  def setup(_sites, _selected, :none), do: {:access, :subscription_required}
  def setup(_sites, _selected, {:inactive, _}), do: {:access, :subscription_inactive}
  def setup(_sites, _selected, {:allowed, _}), do: {:return_to_assistant, :none}

  def intended_site(conn, ref) do
    journey = journey_key(conn, ref)

    case get_session(conn, :wordpress_setup_target) do
      {^journey, site} -> site
      _ -> nil
    end
  end

  def put_intended_site(conn, ref, site) do
    put_session(conn, :wordpress_setup_target, {journey_key(conn, ref), site})
  end

  def clear_intended_site(conn), do: delete_session(conn, :wordpress_setup_target)

  defp journey_key(conn, ref), do: {conn.assigns.current_scope.user.id, ref || ""}

  def call(conn, _opts) do
    assistant_connection =
      case conn.assigns[:embedded_request] do
        nil -> match?({:ok, _}, pending(conn))
        _request -> false
      end

    conn = assign(conn, :assistant_connection, assistant_connection)

    case assistant_connection do
      true ->
        conn
        |> assign(:trial_days, FrontmanServer.Billing.trial_days())
        |> put_resp_header("cache-control", "no-store")
        |> put_resp_header("referrer-policy", "no-referrer")

      false ->
        conn
    end
  end

  def pending(conn) do
    user_id = conn.assigns.current_scope && conn.assigns.current_scope.user.id

    case get_session(conn, :connect_handoff) do
      %{"user_id" => ^user_id, "ref" => ref, "started_at" => started_at} = pending
      when is_binary(ref) and is_integer(started_at) ->
        age = System.system_time(:second) - started_at
        if age >= 0 and age <= 900, do: {:ok, pending}, else: :error

      _ ->
        :error
    end
  end
end
