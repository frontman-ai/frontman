defmodule FrontmanServerWeb.ConnectHandoffController do
  use FrontmanServerWeb, :controller

  alias FrontmanServer.Billing
  alias FrontmanServer.Observability.MCPHandoff
  alias FrontmanServer.WordPress
  alias FrontmanServer.WordPress.Installation
  alias FrontmanServerWeb.{ConnectHandoff, SetupCheckpoint, UserAuth}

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
        respond_with_checkpoint(conn, nil, checkpoint(conn, nil))
    end
  end

  def status(conn, params) do
    case valid_journey?(conn, params["ref"]) do
      true ->
        json(conn, %{revision: checkpoint(conn, params["ref"]).revision, expired: false})

      false ->
        json(conn, %{expired: true})
    end
  end

  def launch(conn, params) do
    ref = params["ref"]

    with true <- valid_journey?(conn, ref),
         {:ok, action} <- launch_action(params["setup_action"]),
         {:ok, site} <- Installation.from_input(params["site_url"]),
         {:ok, plan} <-
           select_launch_plan(launch_offer(conn, ref), conn.body_params["interval"]) do
      conn
      |> ConnectHandoff.revoke_site_approval()
      |> launch_wordpress(ref, site, action, Installation.dashboard_url(site, action), plan)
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
    ref = params["ref"]

    if valid_journey?(conn, ref) do
      page = checkpoint(conn, ref, {:submitted, params["site_id"]})

      conn =
        case page.selected do
          nil -> put_flash(conn, :error, "Choose a site connected to this account.")
          site -> put_session(conn, :setup_site_id, site.id)
        end

      redirect(conn, to: checkpoint_path(ref, page.access, params["checkout"]))
    else
      expired(conn)
    end
  end

  def checkout(conn, params) do
    with true <- valid_journey?(conn, params["ref"]),
         %{id: _} <- checkpoint(conn, params["ref"]).selected,
         {:ok, interval} <- checkout_interval(params["interval"]) do
      open_checkout(conn, params["ref"], interval)
    else
      nil -> redirect(conn, to: journey_path(params["ref"]))
      _ -> expired(conn)
    end
  end

  def returned(conn, _params) do
    case ConnectHandoff.pending(conn) do
      {:ok, %{"launch" => %{next: next}}} when next != :standard ->
        render(conn, :returned,
          form: Phoenix.Component.to_form(%{}),
          page_title: "Continuing setup"
        )

      _ ->
        redirect(conn, to: ~p"/wordpress/connect")
    end
  end

  def continue_return(conn, _params) do
    scope = conn.assigns.current_scope

    with {:ok, %{"ref" => ref, "launch" => launch} = pending} <-
           ConnectHandoff.pending(conn),
         true <- ConnectHandoff.launching_tab?(conn, launch),
         {:ok, choice} <-
           WordPress.consume_setup_return(scope, launch.marker, launch.installation) do
      conn |> ConnectHandoff.finish_return(pending) |> continue_approved(ref, choice)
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
        page = checkpoint(conn, ref)
        record_handoff(conn, pending, :checkpoint, page.blocker)
        respond_with_checkpoint(conn, ref, page)

      :error ->
        invalid_handoff(conn, :checkpoint)
    end
  end

  def show(conn, _params), do: invalid_handoff(conn, :checkpoint)

  def complete(conn, %{"ref" => ref} = params) do
    case pending(conn, ref) do
      {:ok, pending} ->
        page = checkpoint(conn, ref, {:submitted, params["site_id"]})

        case page.blocker do
          :none ->
            conn
            |> put_session(:setup_site_id, page.selected.id)
            |> complete_pending(pending, page)

          blocker ->
            record_handoff(conn, pending, :completion, blocker)

            conn
            |> put_flash(
              :error,
              "Connect a site and activate assistant access before continuing."
            )
            |> put_status(:forbidden)
            |> respond_with_checkpoint(ref, page)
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
        |> put_session(
          :connect_handoff,
          pending |> Map.delete("launch") |> Map.put("user_id", nil)
        )
        |> put_session(:user_return_to, ~p"/auth/mcp/workos/pending?#{%{ref: ref}}")
        |> redirect(to: ~p"/users/log-in")

      :error ->
        expired(conn)
    end
  end

  def switch_account(conn, _params), do: expired(conn)

  defp checkpoint(conn, ref, selection \\ nil) do
    SetupCheckpoint.load(
      conn.assigns.current_scope,
      ConnectHandoff.intended_site(conn, ref),
      selection || {:display, get_session(conn, :setup_site_id)}
    )
  end

  defp respond_with_checkpoint(%{params: %{"checkout" => "success"}} = conn, ref, %{
         access: {:allowed, _}
       }) do
    redirect(conn, to: journey_path(ref))
  end

  defp respond_with_checkpoint(
         conn,
         nil,
         %{blocker: :none, target: target, selected: site} = page
       )
       when is_binary(target) do
    conn
    |> put_session(:setup_site_id, site.id)
    |> ConnectHandoff.clear_standalone_target()
    |> render_checkpoint(nil, page)
  end

  defp respond_with_checkpoint(conn, ref, page), do: render_checkpoint(conn, ref, page)

  defp render_checkpoint(conn, ref, page) do
    scope = conn.assigns.current_scope

    checkout? =
      page.blocker in [:subscription_required, :subscription_inactive] &&
        conn.params["checkout"] != "success"

    render(conn, :show,
      form:
        Phoenix.Component.to_form(%{
          "ref" => ref,
          "site_id" => page.selected && page.selected.id,
          "site_url" => page.target,
          "interval" => saved_launch_interval(conn, ref)
        }),
      intended_label: page.target && String.replace_prefix(page.target, "https://", ""),
      site_offer: site_plan_offer(scope, ref, page),
      ref: ref,
      sites: page.sites,
      selected: page.selected,
      blocker: page.blocker,
      page_url: checkpoint_path(ref, page.access, conn.params["checkout"]),
      offers: if(checkout?, do: Billing.checkout_offers(scope, page.access), else: {:ok, []}),
      has_customer: checkout? && Billing.has_customer?(scope),
      revision: page.revision,
      page_title: "Connect your WordPress site"
    )
  end

  defp launch_offer(_conn, ref) when ref in [nil, ""], do: :default

  defp launch_offer(conn, ref),
    do: site_plan_offer(conn.assigns.current_scope, ref, checkpoint(conn, ref))

  defp site_plan_offer(_scope, ref, _) when ref in [nil, ""], do: :default

  defp site_plan_offer(_scope, _ref, %{has_sites?: false, access: {:allowed, _}}),
    do: :active_plan

  defp site_plan_offer(scope, _ref, %{has_sites?: false, access: :none}) do
    case Billing.checkout_offers(scope, :none) do
      {:ok, [_ | _] = offers} -> {:choose, offers}
      {:ok, []} -> :prices_unavailable
      {:error, _reason} -> :prices_unavailable
    end
  end

  defp site_plan_offer(_scope, _ref, _), do: :default

  defp select_launch_plan(:default, _interval), do: {:ok, :standard}
  defp select_launch_plan(:active_plan, _interval), do: {:ok, :assistant}

  defp select_launch_plan({:choose, offers}, interval) do
    case Enum.find(offers, &(Atom.to_string(&1.interval) == interval)) do
      nil -> {:error, "Choose an available billing interval before opening WordPress."}
      offer -> {:ok, {:checkout, offer.interval}}
    end
  end

  defp select_launch_plan(:prices_unavailable, _interval) do
    {:error, "Plan prices could not be confirmed. Refresh setup and try again."}
  end

  defp saved_launch_interval(conn, ref) do
    case ConnectHandoff.launch_destination(conn, ref) do
      {:checkout, interval} -> interval
      _ -> nil
    end
  end

  defp launch_wordpress(conn, ref, site, _action, destination, :standard) when ref in [nil, ""] do
    conn
    |> ConnectHandoff.put_standalone_target(site)
    |> put_status(:see_other)
    |> redirect(external: destination)
  end

  defp launch_wordpress(conn, ref, site, action, destination, next) do
    marker = :crypto.strong_rand_bytes(32) |> Base.url_encode64(padding: false)
    destination = if action == "open", do: site <> "/wp-admin/plugins.php", else: destination

    conn
    |> ConnectHandoff.put_launch(ref, site, marker, next)
    |> render(:launch, marker: marker, destination: destination, page_title: "Open WordPress")
  end

  defp launch_action(action) when action in ["install", "open"], do: {:ok, action}
  defp launch_action(_), do: {:error, "Choose whether to install or open the WordPress plugin."}

  defp valid_journey?(conn, ref) when ref in [nil, ""], do: ConnectHandoff.pending(conn) == :error
  defp valid_journey?(conn, ref), do: match?({:ok, _}, pending(conn, ref))
  defp journey_path(ref) when ref in [nil, ""], do: ~p"/wordpress/connect"
  defp journey_path(ref), do: ~p"/auth/mcp/workos/pending?#{%{ref: ref}}"

  defp checkpoint_path(ref, {:allowed, _}, _checkout), do: journey_path(ref)

  defp checkpoint_path(ref, _status, "success") do
    separator = if ref in [nil, ""], do: "?", else: "&"
    journey_path(ref) <> separator <> "checkout=success"
  end

  defp checkpoint_path(ref, _status, _checkout), do: journey_path(ref)

  defp continue_approved(conn, ref, "assistant"), do: redirect(conn, to: journey_path(ref))

  defp continue_approved(conn, ref, choice) do
    scope = conn.assigns.current_scope

    with {:ok, interval} <- checkout_interval(choice),
         :none <- Billing.subscription_access(scope),
         {:ok, offers} <- Billing.checkout_offers(scope, :none),
         true <- Enum.any?(offers, &(&1.interval == interval)) do
      open_checkout(conn, ref, interval)
    else
      _ -> redirect(conn, to: journey_path(ref))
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

  defp complete_pending(conn, pending, page) do
    with {:ok, url} <-
           FrontmanServer.Accounts.complete_oauth2(
             conn.assigns.current_scope,
             pending["external_auth_id"]
           ),
         true <- FrontmanServerWeb.MCP.trusted_redirect?(url) do
      record_handoff(conn, pending, :completion, :redirected)

      conn
      |> delete_session(:connect_handoff)
      |> ConnectHandoff.clear_standalone_target()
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
        |> respond_with_checkpoint(pending["ref"], page)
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
