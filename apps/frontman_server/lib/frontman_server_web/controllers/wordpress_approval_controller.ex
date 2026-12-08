defmodule FrontmanServerWeb.WordPressApprovalController do
  use FrontmanServerWeb, :controller

  alias FrontmanServer.WordPress
  alias FrontmanServerWeb.ConnectHandoff

  plug :private_response

  def resume(conn, %{"site" => site, "challenge" => challenge}) do
    with {:ok, _pending, installation} <- matching_launch(conn, site),
         true <- is_binary(challenge) && byte_size(challenge) == 43 do
      conn
      |> put_view(FrontmanServerWeb.ConnectHandoffHTML)
      |> render(:resume_site,
        form: Phoenix.Component.to_form(%{"site" => installation, "challenge" => challenge}),
        page_title: "Continue assistant setup"
      )
    else
      _ -> unavailable(conn)
    end
  end

  def resume(conn, _params), do: unavailable(conn)

  def authorize(conn, _params) do
    with %{"site" => site, "challenge" => challenge} <- conn.body_params,
         {:ok, pending, installation} <- matching_launch(conn, site),
         true <- ConnectHandoff.launching_tab?(conn, pending["launch"]),
         {:ok, request} <-
           WordPress.begin_setup_approval(
             conn.assigns.current_scope,
             pending["launch"].marker,
             installation,
             challenge,
             ConnectHandoff.expires_at(pending),
             approval_choice(pending["launch"].next)
           ) do
      query = URI.encode_query(%{page: "frontman-assistant-approval", request: request})

      conn
      |> put_status(:see_other)
      |> redirect(external: installation <> "/wp-admin/admin.php?" <> query)
    else
      _ -> unavailable(conn)
    end
  end

  def details(
        %{body_params: %{"request" => request, "site_url" => site, "verifier" => proof}} = conn,
        _
      ) do
    case WordPress.inspect_setup_approval(request, site, proof) do
      {:ok, details} -> json(conn, plugin_details(details))
      _ -> denied(conn)
    end
  end

  def details(conn, _), do: denied(conn)

  def approve(
        %{body_params: %{"request" => request, "site_url" => site, "verifier" => proof} = body} =
          conn,
        _
      ) do
    attrs = Map.take(body, ~w(catalog_url call_url username password))

    case WordPress.approve_setup_site(request, site, proof, attrs) do
      {:ok, id} ->
        json(conn, %{id: id})

      {:error, :connection_failed} ->
        conn |> put_status(422) |> json(%{error: "connection_failed"})

      _ ->
        denied(conn)
    end
  end

  def approve(conn, _), do: denied(conn)

  defp approval_choice(:standard), do: nil
  defp approval_choice(:assistant), do: "assistant"

  defp approval_choice({:checkout, interval}) when interval in [:monthly, :yearly],
    do: Atom.to_string(interval)

  defp plugin_details(%{continuation: nil} = details), do: Map.delete(details, :continuation)

  defp plugin_details(%{continuation: interval} = details) when interval in ["monthly", "yearly"],
    do: %{details | continuation: "checkout"}

  defp plugin_details(%{continuation: state} = details) when state in ["assistant", "returned"],
    do: %{details | continuation: "assistant"}

  defp matching_launch(conn, site) when is_binary(site) do
    with {:ok, %{"launch" => %{installation: installation}} = pending} <-
           ConnectHandoff.pending(conn),
         {:ok, ^installation} <- WordPress.Installation.site_base(site) do
      {:ok, pending, installation}
    else
      _ -> :error
    end
  end

  defp matching_launch(_conn, _site), do: :error
  defp denied(conn), do: conn |> put_status(:forbidden) |> json(%{error: "invalid_approval"})

  defp unavailable(conn) do
    conn
    |> put_status(:bad_request)
    |> put_view(FrontmanServerWeb.ConnectHandoffHTML)
    |> render(:resume_site, form: nil, page_title: "Restart assistant setup")
  end

  defp private_response(conn, _opts) do
    conn
    |> put_resp_header("cache-control", "no-store")
    |> put_resp_header("referrer-policy", "no-referrer")
  end
end
