defmodule FrontmanServerWeb.ConnectHandoff do
  @moduledoc false
  import Plug.Conn

  def init(opts), do: opts
  def expires_at(%{"started_at" => started_at}), do: started_at + 900

  def intended_site(conn, ref) when ref in [nil, ""] do
    user_id = conn.assigns.current_scope.user.id

    case get_session(conn, :wordpress_setup_target) do
      {^user_id, site} -> site
      _ -> nil
    end
  end

  def intended_site(conn, ref), do: launch(conn, ref)[:installation]

  def put_standalone_target(conn, site),
    do: put_session(conn, :wordpress_setup_target, {conn.assigns.current_scope.user.id, site})

  def clear_standalone_target(conn), do: delete_session(conn, :wordpress_setup_target)

  def put_launch(conn, ref, site, marker, next) do
    %{"ref" => ^ref} = pending = get_session(conn, :connect_handoff)
    launch = %{installation: site, marker: marker, next: next}

    conn
    |> clear_standalone_target()
    |> put_session(:connect_handoff, Map.put(pending, "launch", launch))
  end

  def launch_destination(conn, ref), do: launch(conn, ref)[:next] || :standard

  defp launch(conn, ref) do
    case pending(conn) do
      {:ok, %{"ref" => ^ref, "launch" => launch}} -> launch
      _ -> nil
    end
  end

  def launching_tab?(%{body_params: %{"marker" => marker}}, %{marker: expected})
      when is_binary(marker),
      do: Plug.Crypto.secure_compare(expected, marker)

  def launching_tab?(_conn, _launch), do: false

  def finish_return(conn, pending),
    do: put_session(conn, :connect_handoff, put_in(pending, ["launch", :next], :standard))

  def revoke_site_approval(conn) do
    with %{user: %{id: user_id}} = scope <- conn.assigns[:current_scope],
         %{"user_id" => ^user_id, "launch" => %{marker: marker}} <-
           get_session(conn, :connect_handoff) do
      FrontmanServer.WordPress.revoke_setup_approval(scope, marker)
    end

    conn
  end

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
        now = System.system_time(:second)
        if now in started_at..expires_at(pending), do: {:ok, pending}, else: :error

      _ ->
        :error
    end
  end
end
