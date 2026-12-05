defmodule FrontmanServerWeb.ConnectHandoff do
  @moduledoc false
  import Plug.Conn

  def init(opts), do: opts
  def expires_at(%{"started_at" => started_at}), do: started_at + 900

  def setup([], _selected, _status), do: {:site, :site_required}
  def setup(_sites, nil, _status), do: {:site, :site_selection_required}
  def setup(_sites, _selected, :none), do: {:access, :subscription_required}
  def setup(_sites, _selected, {:inactive, _}), do: {:access, :subscription_inactive}
  def setup(_sites, _selected, {:allowed, _}), do: {:return_to_assistant, :none}

  def intended_site(conn, ref) do
    journey = journey_key(conn, ref)

    case site_launch(conn) do
      {^journey, site, _plan} -> site
      _ -> nil
    end
  end

  def put_intended_site(conn, ref, site, plan) do
    put_session(conn, :wordpress_setup_target, {journey_key(conn, ref), site, plan})
  end

  def clear_intended_site(conn), do: delete_session(conn, :wordpress_setup_target)

  def launching_tab?(conn) do
    with expected when is_binary(expected) <- get_session(conn, :wordpress_launch_marker),
         marker when is_binary(marker) <- conn.body_params["marker"] do
      Plug.Crypto.secure_compare(expected, marker)
    else
      _ -> false
    end
  end

  def same_tab_enabled?,
    do: Application.get_env(:frontman_server, :wordpress_same_tab_setup, false)

  @doc """
  Reads a validated launch choice for the signed-in account's live assistant ref.
  `{:ok, nil}` means the account already had access at launch, not a grant of access.
  """
  @spec same_tab_plan(Plug.Conn.t(), String.t() | nil) ::
          {:ok, FrontmanServer.Billing.interval() | nil} | :error
  def same_tab_plan(conn, ref) do
    with true <- same_tab_enabled?(),
         {:ok, %{"user_id" => user_id, "ref" => ^ref}} when is_binary(user_id) <- pending(conn),
         {{^user_id, ^ref}, _site, {:same_tab, interval}} <- site_launch(conn) do
      {:ok, interval}
    else
      _ -> :error
    end
  end

  @doc "Discards the launch choice without consuming the intended site or assistant handoff."
  def clear_same_tab_plan(conn) do
    case site_launch(conn) do
      {journey, site, {:same_tab, _interval}} ->
        put_session(conn, :wordpress_setup_target, {journey, site, :default})

      _ ->
        conn
    end
  end

  # Sessions created before the experiment contain only the journey and site.
  defp site_launch(conn) do
    case get_session(conn, :wordpress_setup_target) do
      {journey, site} -> {journey, site, :default}
      launch -> launch
    end
  end

  # Renewal clears browser state. Only restore an existing launch for its original account.
  def restore_site_launch(conn, previous, user_id) do
    with %{"user_id" => ^user_id, "ref" => ref} <- get_session(previous, :connect_handoff),
         {{^user_id, ^ref}, _site, _plan} = target <- site_launch(previous),
         marker when is_binary(marker) <- get_session(previous, :wordpress_launch_marker) do
      conn
      |> put_session(:wordpress_setup_target, target)
      |> put_session(:wordpress_launch_marker, marker)
    else
      _ -> conn
    end
  end

  def revoke_site_approval(conn) do
    with %{user: %{id: user_id}} = scope <- conn.assigns[:current_scope],
         %{"user_id" => ^user_id, "onboarding_attempt_id" => attempt} <-
           get_session(conn, :connect_handoff),
         marker when is_binary(marker) <- get_session(conn, :wordpress_launch_marker) do
      FrontmanServer.WordPress.revoke_setup_approval(scope, attempt)
    end

    delete_session(conn, :wordpress_launch_marker)
  end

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
        now = System.system_time(:second)
        if now in started_at..expires_at(pending), do: {:ok, pending}, else: :error

      _ ->
        :error
    end
  end
end
