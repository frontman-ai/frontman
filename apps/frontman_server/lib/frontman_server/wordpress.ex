# Frontman Server
# Copyright (C) 2025 Frontman AI
#
# Licensed under the AGPL-3.0 — see LICENSE for details.
# Additional terms apply — see AI-SUPPLEMENTARY-TERMS.md

defmodule FrontmanServer.WordPress do
  @moduledoc false

  alias FrontmanServer.Accounts.Scope
  alias FrontmanServer.Protocols.MCP.Schema
  alias FrontmanServer.{PublicURL, Repo}
  alias FrontmanServer.WordPress.{Connection, Installation, SetupApproval}

  def list_sites(%Scope{} = scope) do
    Enum.map(owned_site_rows(scope), &site_summary/1)
  end

  def setup_sites(%Scope{} = scope, intended_base) do
    sites = owned_site_rows(scope)

    # Repeat saves for one installation must not create another setup choice.
    matching =
      if is_nil(intended_base),
        do: sites,
        else:
          List.wrap(
            Enum.find(sites, &Installation.matches_catalog?(intended_base, &1.catalog_url))
          )

    {sites != [], Enum.map(matching, &site_summary/1)}
  end

  def setup_launch(input, action) when action in ["install", "open"] do
    case Installation.from_input(input) do
      {:ok, base} -> {:ok, base, Installation.dashboard_url(base, action)}
      :error -> :error
    end
  end

  def setup_launch(_input, _action), do: :error

  defdelegate installation_base(url), to: Installation, as: :site_base

  @doc """
  Exchanges a signed-in, CSRF-checked site launch for an opaque WP approval request.
  The caller supplies its session's launch marker, canonical installation and Unix deadline,
  not browser assertions. WordPress must confirm the S256 challenge at that installation.
  Reissuing rotates a pending request; a consumed attempt cannot be reissued.
  """
  def begin_setup_approval(scope, attempt, site, challenge, deadline, continuation \\ :standard) do
    SetupApproval.begin(
      scope,
      attempt,
      site,
      challenge,
      deadline,
      continuation,
      &site_proves_challenge?/2
    )
  end

  defdelegate revoke_setup_approval(scope, attempt), to: SetupApproval, as: :revoke

  defdelegate consume_setup_return(scope, attempt, site), to: SetupApproval, as: :consume_return

  def inspect_setup_approval(request, site, verifier) do
    with {:ok, approval} <- SetupApproval.authenticate(request, site, verifier) do
      details = %{email: approval.user.email, status: SetupApproval.status(approval)}

      case approval.continuation do
        interval when interval in ["monthly", "yearly"] ->
          {:ok, Map.put(details, :continuation, "checkout")}

        state when state in ["assistant", "returned"] ->
          {:ok, Map.put(details, :continuation, "assistant")}

        nil ->
          {:ok, details}
      end
    end
  end

  @doc """
  Pairs only the installation and user named in the approval. A successful retry returns
  the original connection ID. `:connection_failed` means the catalog failed validation and
  the pending grant was atomically rejected. Only then can WP revoke its new password;
  a stale request or an ambiguous delivery does not establish that the password is unused.
  """
  def approve_setup_site(
        request,
        site,
        verifier,
        %{"catalog_url" => catalog, "call_url" => call} = attrs
      ) do
    with {:ok, approval} <- SetupApproval.authenticate(request, site, verifier),
         true <- Installation.matches_catalog?(approval.site, catalog),
         true <- Installation.matches_call?(approval.site, call),
         {:ok, changeset} <- connection_changeset(Scope.for_user(approval.user), attrs) do
      connection = Ecto.Changeset.apply_changes(changeset)
      receipt = SetupApproval.receipt(verifier, connection)

      candidate =
        case SetupApproval.status(approval) do
          :approved -> {:error, :invalid_approval}
          :pending -> validate_catalog(changeset)
        end

      SetupApproval.finish(approval, receipt, candidate)
    else
      _ -> {:error, :invalid_approval}
    end
  end

  def approve_setup_site(_request, _site, _verifier, _attrs), do: {:error, :invalid_approval}

  def catalog(%Scope{} = scope, site_id, timeout) when timeout > 0 do
    request_site(scope, site_id, :get, nil, timeout)
  end

  def discover_tools(%Scope{} = scope, site_ids) do
    started = System.monotonic_time(:millisecond)
    deadline = started + 6_000

    {status, result, validated} =
      scope
      |> stream_catalogs(site_ids, deadline)
      |> Enum.reduce_while({:ok, [], 0}, fn
        {:ok, {id, {:ok, catalog}}}, {:ok, entries, validated} ->
          case validated_tools(catalog, deadline) do
            {:ok, tools} ->
              {:cont, {:ok, Enum.map(tools, &{id, &1}) ++ entries, validated + 1}}

            {:error, reason} ->
              {:halt, {:error, reason, validated}}
          end

        {:exit, :timeout}, {:ok, _, validated} ->
          {:halt, {:error, :timeout, validated}}

        {:exit, _}, {:ok, _, validated} ->
          {:halt, {:error, :task_exit, validated}}

        _, {:ok, _, validated} ->
          category =
            if System.monotonic_time(:millisecond) >= deadline,
              do: :deadline_expired,
              else: :request_failed

          {:halt, {:error, category, validated}}
      end)

    outcome = if status == :ok, do: :ok, else: result
    discovery_event(outcome, started, validated, length(site_ids))
    {status, result}
  end

  @doc """
  Streams catalogs until an absolute monotonic deadline in milliseconds.

  Loads owned connections before starting cancellable HTTP workers. Cancellation
  must not interrupt a database checkout and disconnect its transaction.
  Each batch contains at most one connection per origin, so discovery cannot
  flood a shared WordPress server while independent origins remain concurrent.
  """
  def stream_catalogs(%Scope{} = scope, site_ids, deadline) do
    connections =
      scope
      |> Scope.user_id()
      |> Connection.owned_ids(site_ids)
      |> Repo.all()
      |> Map.new(&{&1.id, &1})

    site_ids
    |> Enum.group_by(fn id ->
      case Map.fetch(connections, id) do
        {:ok, connection} -> origin(connection.catalog_url)
        :error -> {:missing, id}
      end
    end)
    |> Map.values()
    |> catalog_batches()
    |> Stream.flat_map(fn batch ->
      Task.async_stream(
        batch,
        &fetch_catalog(connections, &1, deadline),
        max_concurrency: 32,
        ordered: false,
        timeout: max(deadline - System.monotonic_time(:millisecond), 1),
        on_timeout: :kill_task
      )
    end)
  end

  def call(%Scope{} = scope, site_id, name, arguments) do
    request_site(scope, site_id, :post, %{name: name, arguments: arguments}, 15_000)
  end

  def connect(%Scope{} = scope, params) do
    with {:ok, changeset} <- connection_changeset(scope, params),
         {:ok, validated} <- validate_catalog(changeset),
         {:ok, connection} <- Repo.insert(validated, log: false) do
      {:ok, connection.id}
    else
      _ -> {:error, :connection_failed}
    end
  end

  def connected?(%Scope{} = scope, catalog_url) when is_binary(catalog_url) do
    scope |> Scope.user_id() |> Connection.owned_catalog(catalog_url) |> Repo.exists?()
  end

  defp connection_changeset(
         %Scope{} = scope,
         %{
           "catalog_url" => catalog_url,
           "call_url" => call_url,
           "username" => username,
           "password" => password
         } = params
       )
       when is_binary(catalog_url) and is_binary(call_url) and is_binary(username) and
              is_binary(password) and byte_size(catalog_url) <= 2048 and
              byte_size(call_url) <= 2048 and byte_size(username) in 1..255 and
              byte_size(password) in 1..256 do
    with {:ok, origin} <- origin(catalog_url),
         {:ok, ^origin} <- origin(call_url),
         %{valid?: true} = changeset <-
           Connection.changeset(
             %Connection{user_id: Scope.user_id(scope)},
             Map.take(params, ~w[catalog_url call_url username password])
           ) do
      {:ok, changeset}
    else
      _ -> {:error, :connection_failed}
    end
  end

  defp connection_changeset(%Scope{}, _params), do: {:error, :connection_failed}

  defp validate_catalog(changeset) do
    connection = Ecto.Changeset.apply_changes(changeset)

    case request_connection(connection, :get, nil, 15_000) do
      {:ok, %{"tools" => tools}} when is_list(tools) -> {:ok, changeset}
      _ -> {:error, :connection_failed}
    end
  end

  defp site_proves_challenge?(site, challenge) do
    url =
      site <>
        "/index.php?" <>
        URI.encode_query(%{"rest_route" => "/frontman/v1/setup-proof/" <> challenge})

    match?(
      {:ok, %{"challenge" => ^challenge}},
      request_json(:setup_proof, [method: :get, url: url], 3_000, 1024)
    )
  end

  defp owned_site_rows(scope) do
    scope |> Scope.user_id() |> Connection.sites_for_user() |> Repo.all()
  end

  defp site_summary(site), do: %{id: site.id, label: URI.parse(site.catalog_url).host}

  defp validated_tools(%{"tools" => tools} = catalog, deadline) do
    defaults = %{"resultType" => "complete", "ttlMs" => 0, "cacheScope" => "private"}

    cond do
      Map.get(catalog, "resultType", "complete") != "complete" -> {:error, :incomplete}
      Map.get(catalog, "nextCursor") not in [nil, ""] -> {:error, :paginated}
      not Schema.bounded?(catalog) -> {:error, :bounds}
      System.monotonic_time(:millisecond) >= deadline -> {:error, :deadline_expired}
      Schema.validate_tools_list_envelope(Map.merge(defaults, catalog)) == :ok -> {:ok, tools}
      true -> {:error, :schema}
    end
  end

  defp validated_tools(_, _deadline), do: {:error, :schema}

  defp discovery_event(outcome, started, validated, total) do
    :telemetry.execute(
      [:frontman_server, :wordpress, :discovery, :stop],
      %{
        duration_ms: max(System.monotonic_time(:millisecond) - started, 0),
        validated: validated,
        total: total
      },
      %{outcome: outcome}
    )
  end

  defp catalog_batches(groups) do
    Stream.unfold(groups, fn
      [] ->
        nil

      groups ->
        {batch, remaining} = Enum.unzip(Enum.map(groups, fn [id | rest] -> {id, rest} end))
        {batch, Enum.reject(remaining, &(&1 == []))}
    end)
  end

  defp fetch_catalog(connections, id, deadline) do
    remaining = deadline - System.monotonic_time(:millisecond)

    result =
      case Map.fetch(connections, id) do
        {:ok, connection} when remaining > 0 ->
          request_connection(connection, :get, nil, remaining)

        _ ->
          {:error, :connection_failed}
      end

    {id, result}
  end

  defp request_site(scope, site_id, method, body, timeout) do
    with {:ok, site_id} <- Ecto.UUID.cast(site_id),
         %Connection{} = connection <-
           scope |> Scope.user_id() |> Connection.owned() |> Repo.get(site_id) do
      request_connection(connection, method, body, timeout)
    else
      _ -> {:error, :connection_failed}
    end
  end

  defp request_connection(connection, method, body, timeout) do
    url =
      case method do
        :get -> connection.catalog_url
        :post -> connection.call_url
      end

    request(url, connection.username, connection.password, method, body, timeout)
  end

  defp origin(url) do
    case URI.parse(url) do
      %URI{scheme: "https", host: host, userinfo: nil, fragment: nil, port: port}
      when is_binary(host) and byte_size(host) > 0 ->
        {:ok, {String.downcase(host), port}}

      _ ->
        {:error, :invalid_url}
    end
  end

  defp request(url, username, password, method, body, timeout) do
    kind = if method == :get, do: :catalog, else: :call
    options = [method: method, url: url, auth: {:basic, "#{username}:#{password}"}, json: body]
    request_json(kind, options, timeout, 1_000_000)
  end

  defp request_json(kind, options, timeout, max_bytes) do
    started = System.monotonic_time(:millisecond)
    client = Req.new(Application.get_env(:frontman_server, __MODULE__, plugins: [PublicURL]))

    task =
      Task.async(fn ->
        Req.request(
          client,
          options ++
            [
              redirect: false,
              retry: false,
              receive_timeout: min(timeout, 10_000),
              decode_body: false,
              into: fn {:data, data}, {req, resp} ->
                case byte_size(resp.body) + byte_size(data) <= max_bytes do
                  true -> {:cont, {req, %{resp | body: resp.body <> data}}}
                  false -> {:halt, {req, %{resp | status: 0, body: ""}}}
                end
              end
            ]
        )
      end)

    {result, outcome, status} =
      request_result(Task.yield(task, timeout) || Task.shutdown(task, :brutal_kill))

    request_event(kind, outcome, status, started)
    result
  end

  defp request_result({:ok, {:ok, %{status: 200, body: response}}}) do
    result = Jason.decode(response)
    outcome = if match?({:ok, _}, result), do: :ok, else: :invalid_json
    {result, outcome, 200}
  end

  defp request_result({:ok, {:ok, %{status: status}}} = result),
    do: {{:error, :request_failed}, request_failure(result), status}

  defp request_result(result), do: {{:error, :request_failed}, request_failure(result), 0}

  defp request_failure({:ok, {:ok, %{status: 0}}}), do: :oversized_result
  defp request_failure({:ok, {:ok, %{status: _}}}), do: :non_200
  defp request_failure({:ok, {:error, %Req.TransportError{reason: :timeout}}}), do: :timeout
  defp request_failure({:ok, {:error, _}}), do: :transport
  defp request_failure(nil), do: :timeout
  defp request_failure(_), do: :task_exit

  defp request_event(kind, outcome, status, started) do
    :telemetry.execute(
      [:frontman_server, :wordpress, kind, :stop],
      %{duration_ms: max(System.monotonic_time(:millisecond) - started, 0), status_code: status},
      %{outcome: outcome}
    )
  end
end
