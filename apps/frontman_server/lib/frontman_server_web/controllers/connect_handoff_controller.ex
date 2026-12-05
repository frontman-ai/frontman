defmodule FrontmanServerWeb.ConnectHandoffController do
  use FrontmanServerWeb, :controller

  alias FrontmanServer.Billing
  alias FrontmanServer.Observability.MCPHandoff
  alias FrontmanServer.WordPress
  alias FrontmanServerWeb.{ConnectHandoff, UserAuth}

  def create(conn, %{"external_auth_id" => id})
      when is_binary(id) and byte_size(id) > 0 and byte_size(id) <= 512 do
    ref = Base.url_encode64(:crypto.strong_rand_bytes(24), padding: false)

    pending = %{
      "external_auth_id" => id,
      "ref" => ref,
      "onboarding_attempt_id" => Ecto.UUID.generate(),
      "started_at" => System.system_time(:second),
      "user_id" => conn.assigns.current_scope && conn.assigns.current_scope.user.id
    }

    path = ~p"/auth/mcp/workos/pending?#{%{ref: ref}}"

    conn =
      conn
      |> ConnectHandoff.revoke_site_approval()
      |> ConnectHandoff.clear_same_tab_plan()
      |> put_session(:connect_handoff, pending)

    if conn.assigns.current_scope do
      redirect(conn, to: path)
    else
      conn |> put_session(:user_return_to, path) |> redirect(to: ~p"/users/log-in")
    end
  end

  def create(conn, _params), do: expired(conn)

  def setup(conn, params) do
    conn = checkout_return(conn, params)

    case ConnectHandoff.pending(conn) do
      {:ok, pending} ->
        redirect(conn,
          to:
            checkpoint_path(
              pending["ref"],
              Billing.subscription_access(conn.assigns.current_scope),
              params["checkout"]
            )
        )

      :error ->
        render_checkpoint(conn, nil, Billing.subscription_access(conn.assigns.current_scope))
    end
  end

  def status(conn, params) do
    case valid_journey?(conn, params["ref"]) do
      true ->
        json(conn, %{revision: revision(conn), expired: false})

      false ->
        json(conn, %{expired: true})
    end
  end

  def launch(conn, params) do
    ref = params["ref"]

    with true <- valid_journey?(conn, ref),
         {:ok, site, destination} <-
           WordPress.setup_launch(params["site_url"], params["setup_action"]),
         {:ok, plan} <-
           select_launch_plan(site_plan_offer(conn, ref), conn.body_params["interval"]) do
      conn
      |> ConnectHandoff.revoke_site_approval()
      |> ConnectHandoff.put_intended_site(ref, site, plan)
      |> launch_wordpress(ref, site, params["setup_action"], destination)
    else
      false ->
        expired(conn)

      {:error, message} ->
        conn |> put_flash(:error, message) |> redirect(to: journey_path(ref))

      :error ->
        conn
        |> put_flash(
          :error,
          "Enter an HTTPS WordPress site URL without a username, password, query, or fragment."
        )
        |> redirect(to: journey_path(ref))
    end
  end

  def select_site(conn, params) do
    with true <- valid_journey?(conn, params["ref"]),
         %{id: id} <- selected_site(conn, params["site_id"]) do
      conn
      |> put_session(:setup_site_id, id)
      |> redirect(to: checkpoint_path(conn))
    else
      false ->
        expired(conn)

      nil ->
        conn
        |> put_flash(:error, "Choose a site connected to this account.")
        |> redirect(to: checkpoint_path(conn))
    end
  end

  def checkout(conn, params) do
    with true <- valid_journey?(conn, params["ref"]),
         %{id: _} <- selected_page_site(setup_sites(conn), get_session(conn, :setup_site_id)),
         {:ok, interval} <- checkout_interval(params["interval"]) do
      open_checkout(conn, params["ref"], interval)
    else
      nil -> redirect(conn, to: journey_path(params["ref"]))
      _ -> expired(conn)
    end
  end

  def returned(conn, _params) do
    with {:ok, pending} <- ConnectHandoff.pending(conn),
         {:ok, _plan} <- ConnectHandoff.same_tab_plan(conn, pending["ref"]) do
      render(conn, :returned,
        form: Phoenix.Component.to_form(%{}),
        page_title: "Continuing setup"
      )
    else
      _ -> redirect(conn, to: ~p"/wordpress/connect")
    end
  end

  def continue_return(conn, _params) do
    scope = conn.assigns.current_scope

    with {:ok, %{"ref" => ref, "onboarding_attempt_id" => attempt}} <-
           ConnectHandoff.pending(conn),
         true <- ConnectHandoff.launching_tab?(conn),
         {:ok, plan} <- ConnectHandoff.same_tab_plan(conn, ref),
         site when is_binary(site) <- ConnectHandoff.intended_site(conn, ref),
         choice = if(plan, do: Atom.to_string(plan), else: "assistant"),
         :ok <- WordPress.consume_setup_return(scope, attempt, site, choice) do
      conn = ConnectHandoff.clear_same_tab_plan(conn)

      if plan && checkout_offered?(scope, plan) do
        open_checkout(conn, ref, plan)
      else
        redirect(conn, to: journey_path(ref))
      end
    else
      _ -> redirect(conn, to: ~p"/wordpress/connect")
    end
  end

  def portal(conn, params) do
    with true <- valid_journey?(conn, params["ref"]),
         {:ok, portal_url} <-
           Billing.create_customer_portal_url(
             conn.assigns.current_scope,
             FrontmanServerWeb.Endpoint.url() <> journey_path(params["ref"])
           ) do
      redirect(conn, external: portal_url)
    else
      false ->
        expired(conn)

      {:error, _reason} ->
        conn
        |> put_flash(:error, "Billing management could not open. Try again.")
        |> redirect(to: journey_path(params["ref"]))
    end
  end

  def show(conn, %{"ref" => ref} = params) do
    conn = checkout_return(conn, params)

    case pending(conn, ref) do
      {:ok, pending} ->
        status = Billing.subscription_access(conn.assigns.current_scope)
        sites = setup_sites(conn)
        selected = selected_page_site(sites, get_session(conn, :setup_site_id))
        {_, blocker} = setup = ConnectHandoff.setup(sites, selected, status)
        record_handoff(conn, pending, :checkpoint, blocker)

        render_checkpoint(conn, ref, status, sites, selected, setup)

      :error ->
        invalid_handoff(conn, :checkpoint)
    end
  end

  def show(conn, _params), do: invalid_handoff(conn, :checkpoint)

  def complete(conn, %{"ref" => ref} = params) do
    case pending(conn, ref) do
      {:ok, pending} ->
        status = Billing.subscription_access(conn.assigns.current_scope)
        sites = setup_sites(conn)
        selected = selected_from_sites(sites, params["site_id"])
        {_, blocker} = setup = ConnectHandoff.setup(sites, selected, status)

        case setup do
          {:return_to_assistant, :none} ->
            conn |> put_session(:setup_site_id, selected.id) |> complete_pending(pending)

          _ ->
            record_handoff(conn, pending, :completion, blocker)

            conn
            |> put_flash(
              :error,
              "Connect a site and activate assistant access before continuing."
            )
            |> put_status(:forbidden)
            |> render_checkpoint(ref, status, sites, selected, setup)
        end

      :error ->
        invalid_handoff(conn, :completion)
    end
  end

  def complete(conn, _params), do: invalid_handoff(conn, :completion)

  def switch_account(conn, %{"ref" => ref}) do
    case pending(conn, ref) do
      {:ok, pending} ->
        conn
        |> UserAuth.end_user_session()
        |> put_session(:connect_handoff, Map.put(pending, "user_id", nil))
        |> put_session(:user_return_to, ~p"/auth/mcp/workos/pending?#{%{ref: ref}}")
        |> redirect(to: ~p"/users/log-in")

      :error ->
        expired(conn)
    end
  end

  def switch_account(conn, _params), do: expired(conn)

  defp render_checkpoint(conn, ref, status) do
    sites = setup_sites(conn, ref)
    selected = selected_page_site(sites, get_session(conn, :setup_site_id))

    render_checkpoint(
      conn,
      ref,
      status,
      sites,
      selected,
      ConnectHandoff.setup(sites, selected, status)
    )
  end

  defp render_checkpoint(
         %{params: %{"checkout" => "success"}} = conn,
         ref,
         {:allowed, _},
         _sites,
         _selected,
         _setup
       ) do
    redirect(conn, to: journey_path(ref))
  end

  defp render_checkpoint(conn, ref, status, sites, selected, {setup_step, blocker}) do
    scope = conn.assigns.current_scope

    offers =
      case {selected, status, conn.params["checkout"]} do
        {nil, _, _} ->
          {:ok, []}

        {_, {:allowed, _}, _return} ->
          {:ok, []}

        {_, _status, "success"} ->
          {:ok, []}

        _ ->
          Billing.checkout_offers(scope)
      end

    target = ConnectHandoff.intended_site(conn, ref)

    conn = finish_standalone_setup(conn, ref, setup_step, target, selected)

    render(conn, :show,
      form:
        Phoenix.Component.to_form(%{
          "ref" => ref,
          "site_id" => selected && selected.id,
          "site_url" => target,
          "interval" => saved_launch_interval(conn, ref)
        }),
      intended_label: target && String.replace_prefix(target, "https://", ""),
      site_offer: if(blocker == :site_required, do: site_plan_offer(conn, ref), else: :default),
      ref: ref,
      sites: sites,
      selected: selected,
      setup_step: setup_step,
      blocker: blocker,
      page_url: checkpoint_path(ref, status, conn.params["checkout"]),
      offers: offers,
      has_customer: Billing.has_customer?(scope),
      revision: revision(scope, sites, status, target),
      page_title: "Connect your WordPress site"
    )
  end

  defp site_plan_offer(_conn, ref) when ref in [nil, ""], do: :default

  defp site_plan_offer(conn, _ref) do
    scope = conn.assigns.current_scope

    # Check all owned sites, not just the intended installation shown by the checkpoint.
    with true <- ConnectHandoff.same_tab_enabled?(),
         [] <- WordPress.list_sites(scope) do
      case Billing.subscription_access(scope) do
        :none -> site_billing_intervals(scope)
        {:allowed, _} -> :active_plan
        {:inactive, _} -> :default
      end
    else
      _ -> :default
    end
  end

  defp site_billing_intervals(scope) do
    case Billing.checkout_offers(scope) do
      {:ok, [_ | _] = offers} -> {:choose, offers}
      {:ok, []} -> :prices_unavailable
      {:error, _reason} -> :prices_unavailable
    end
  end

  defp select_launch_plan(:default, _interval), do: {:ok, :default}
  defp select_launch_plan(:active_plan, _interval), do: {:ok, {:same_tab, nil}}

  defp select_launch_plan({:choose, offers}, interval) do
    case Enum.find(offers, &(Atom.to_string(&1.interval) == interval)) do
      nil -> {:error, "Choose an available billing interval before opening WordPress."}
      offer -> {:ok, {:same_tab, offer.interval}}
    end
  end

  defp select_launch_plan(:prices_unavailable, _interval) do
    {:error, "Plan prices could not be confirmed. Refresh setup and try again."}
  end

  defp saved_launch_interval(conn, ref) do
    case ConnectHandoff.same_tab_plan(conn, ref) do
      {:ok, interval} -> interval
      :error -> nil
    end
  end

  defp launch_wordpress(conn, ref, _site, _action, destination) when ref in [nil, ""] do
    conn |> put_status(:see_other) |> redirect(external: destination)
  end

  defp launch_wordpress(conn, _ref, site, action, destination) do
    marker = :crypto.strong_rand_bytes(32) |> Base.url_encode64(padding: false)
    destination = if action == "open", do: site <> "/wp-admin/plugins.php", else: destination

    conn
    |> put_session(:wordpress_launch_marker, marker)
    |> render(:launch, marker: marker, destination: destination, page_title: "Open WordPress")
  end

  defp selected_site(conn, id) do
    selected_from_sites(setup_sites(conn), id)
  end

  # Standalone setup has no final assistant callback to release its launch target.
  defp finish_standalone_setup(conn, nil, :return_to_assistant, target, site)
       when is_binary(target) do
    conn |> put_session(:setup_site_id, site.id) |> ConnectHandoff.clear_intended_site()
  end

  defp finish_standalone_setup(conn, _ref, _step, _target, _site), do: conn

  defp setup_sites(conn), do: setup_sites(conn, conn.params["ref"])

  defp setup_sites(conn, ref),
    do:
      WordPress.list_setup_sites(
        conn.assigns.current_scope,
        ConnectHandoff.intended_site(conn, ref)
      )

  defp selected_page_site([site], _id), do: site
  defp selected_page_site(sites, id), do: selected_from_sites(sites, id)

  defp selected_from_sites(sites, id) do
    case sites do
      [site] when id in [nil, ""] -> site
      sites -> Enum.find(sites, &(&1.id == id))
    end
  end

  defp revision(conn) do
    scope = conn.assigns.current_scope
    target = ConnectHandoff.intended_site(conn, conn.params["ref"])

    revision(
      scope,
      WordPress.list_setup_sites(scope, target),
      Billing.subscription_access(scope),
      target
    )
  end

  defp revision(scope, sites, status, target) do
    {scope.user.id, sites, status, target}
    |> :erlang.term_to_binary()
    |> then(&:crypto.hash(:sha256, &1))
    |> Base.url_encode64(padding: false)
  end

  defp valid_journey?(conn, ref) when ref in [nil, ""], do: ConnectHandoff.pending(conn) == :error
  defp valid_journey?(conn, ref), do: match?({:ok, _}, pending(conn, ref))
  defp journey_path(ref) when ref in [nil, ""], do: ~p"/wordpress/connect"
  defp journey_path(ref), do: ~p"/auth/mcp/workos/pending?#{%{ref: ref}}"

  defp checkpoint_path(conn) do
    checkpoint_path(
      conn.params["ref"],
      Billing.subscription_access(conn.assigns.current_scope),
      conn.params["checkout"]
    )
  end

  defp checkpoint_path(ref, {:allowed, _}, _checkout), do: journey_path(ref)

  defp checkpoint_path(ref, _status, "success") do
    separator = if ref in [nil, ""], do: "?", else: "&"
    journey_path(ref) <> separator <> "checkout=success"
  end

  defp checkpoint_path(ref, _status, _checkout), do: journey_path(ref)

  defp checkout_offered?(scope, plan) do
    with :none <- Billing.subscription_access(scope),
         {:ok, offers} <- Billing.checkout_offers(scope) do
      Enum.any?(offers, &(&1.interval == plan))
    else
      _ -> false
    end
  end

  defp open_checkout(conn, ref, interval) do
    return_url = FrontmanServerWeb.Endpoint.url() <> journey_path(ref)
    separator = if ref in [nil, ""], do: "?", else: "&"

    urls = %{
      success_url: return_url <> separator <> "checkout=success",
      cancel_url: return_url <> separator <> "checkout=cancel"
    }

    case Billing.start_checkout(conn.assigns.current_scope, interval, urls) do
      {:ok, %{"url" => checkout_url}} ->
        redirect(conn, external: checkout_url)

      {:error, _reason} ->
        conn
        |> put_flash(:error, "Checkout could not open. Try again, or manage your existing plan.")
        |> redirect(to: journey_path(ref))
    end
  end

  defp checkout_interval("monthly"), do: {:ok, :monthly}
  defp checkout_interval("yearly"), do: {:ok, :yearly}
  defp checkout_interval(_), do: :error

  defp checkout_return(conn, %{"checkout" => outcome}) when outcome in ["success", "cancel"] do
    message =
      case outcome do
        "success" ->
          "Welcome back. We are checking payment confirmation. Your saved setup is ready."

        "cancel" ->
          "Checkout was canceled. Your site setup is saved; choose a plan when you are ready."
      end

    put_flash(conn, :info, message)
  end

  defp checkout_return(conn, _params), do: conn

  defp expired(conn) do
    conn
    |> put_status(:bad_request)
    |> render(:expired, page_title: "Resume your connection")
  end

  defp complete_pending(conn, pending) do
    with {:ok, url} <-
           FrontmanServer.Accounts.complete_oauth2(
             conn.assigns.current_scope,
             pending["external_auth_id"]
           ),
         true <- FrontmanServerWeb.MCP.trusted_redirect?(url) do
      record_handoff(conn, pending, :completion, :redirected)

      conn
      |> delete_session(:connect_handoff)
      |> ConnectHandoff.clear_intended_site()
      |> redirect(external: url)
    else
      _ ->
        record_handoff(conn, pending, :completion, :authorization_failed)

        conn
        |> put_flash(
          :error,
          "Your assistant could not authorize this account. Try again or restart from your original assistant."
        )
        |> put_status(:bad_request)
        |> render_checkpoint(
          pending["ref"],
          Billing.subscription_access(conn.assigns.current_scope)
        )
    end
  end

  defp record_handoff(conn, pending, stage, status) do
    event = %MCPHandoff{
      stage: stage,
      status: if(status == :none, do: :ready, else: status),
      user_id: conn.assigns.current_scope && conn.assigns.current_scope.user.id,
      onboarding_attempt_id: pending["onboarding_attempt_id"],
      checkout_returned: conn.params["checkout"] in ["success", "cancel"]
    }

    :telemetry.execute(MCPHandoff.telemetry_name(), %{count: 1}, event)
  end

  defp invalid_handoff(conn, stage) do
    record_handoff(conn, %{}, stage, :invalid_request)
    expired(conn)
  end

  defp pending(conn, ref) do
    case ConnectHandoff.pending(conn) do
      {:ok, %{"user_id" => user_id, "ref" => ^ref} = pending} when is_binary(user_id) ->
        {:ok, pending}

      _ ->
        :error
    end
  end
end
