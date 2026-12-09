defmodule FrontmanServerWeb.MCPSitesTest do
  use FrontmanServerWeb.ConnCase, async: false
  use Oban.Testing, repo: FrontmanServer.Repo

  import FrontmanServer.StripeIntegrationCase

  alias Anubis.Server.{Context, Frame}
  alias Anubis.Server.Handlers.Tools
  alias Anubis.Server.Transport.StreamableHTTP.Plug, as: AnubisPlug
  alias Anubis.Server.Transport.StreamableHTTP.StatelessBinding
  alias FrontmanServer.Accounts.Scope
  alias FrontmanServer.Billing
  alias FrontmanServer.Billing.Subscription
  alias FrontmanServer.BillingFixtures
  alias FrontmanServer.Repo
  alias FrontmanServer.Tasks
  alias FrontmanServer.Tasks.RunAllowance
  alias FrontmanServer.Test.Fixtures.Accounts, as: AccountsFixtures
  alias FrontmanServer.Test.Fixtures.Tasks, as: TasksFixtures
  alias FrontmanServer.WordPress
  alias FrontmanServer.WordPress.Connection
  alias FrontmanServer.Workers.SyncResendContact
  alias FrontmanServerWeb.MCP.Server

  setup :setup_paper_tiger

  test "protocol outcomes emit allowlisted events without claiming discovery is WordPress use" do
    handler = observe_tool_calls()
    event = [:frontman_server, :mcp, :tool_call, :stop]
    user = AccountsFixtures.user_fixture()
    subscription = BillingFixtures.subscription_for_scope_fixture(Scope.for_user(user))

    assert %{"result" => _} = sdk_request(user, "tools/list")
    refute_received {^event, ^handler, _, _}

    assert %{"result" => _} =
             sdk_request(user, "tools/call", %{
               "name" => "list_sites",
               "arguments" => %{"private" => "secret"}
             })

    assert_receive {^event, ^handler, %{count: 1}, first}

    assert first == %{
             user_id: user.id,
             client: "unknown",
             tool_category: :discovery,
             outcome: :success
           }

    assert %{"error" => _} =
             sdk_request(
               user,
               "tools/call",
               %{
                 "name" => "private-tool-name",
                 "arguments" => %{"site_id" => "https://private.example/token"}
               },
               nil,
               "https://claude.ai/oauth/mcp-oauth-client-metadata"
             )

    assert_receive {^event, ^handler, %{count: 1}, second}

    assert second == %{
             user_id: user.id,
             client: "claude",
             tool_category: :unknown,
             outcome: :failure
           }

    assert %{"result" => _} =
             sdk_request(
               user,
               "tools/call",
               %{"name" => "list_sites", "arguments" => %{}},
               nil,
               "https://chatgpt.com/oauth/client.json"
             )

    assert_receive {^event, ^handler, %{count: 1}, chatgpt}

    assert chatgpt == %{
             user_id: user.id,
             client: "chatgpt",
             tool_category: :discovery,
             outcome: :success
           }

    subscription |> Subscription.changeset(%{status: "canceled"}) |> Repo.update!()

    assert %{"error" => _} =
             sdk_request(user, "tools/call", %{"name" => "list_sites", "arguments" => %{}})

    assert_receive {^event, ^handler, %{count: 1}, third}

    assert third == %{
             user_id: user.id,
             client: "unknown",
             tool_category: :discovery,
             outcome: :failure
           }

    refute_received {^event, ^handler, _, _}
  end

  test "SDK lists only the authenticated account's sites without credentials or endpoints" do
    owner = AccountsFixtures.user_fixture()
    BillingFixtures.subscription_for_scope_fixture(Scope.for_user(owner))
    other = AccountsFixtures.user_fixture()
    first = insert_site(owner, "first.example")
    second = insert_site(owner, "second.example")
    insert_site(other, "private.example")
    frame = %Frame{context: %Context{auth: %{sub: owner.id}}}

    assert {:reply, %{"tools" => [%{name: "list_sites"}]}, _} =
             Tools.handle_list(%{}, frame, Server)

    request = %{
      "method" => "tools/call",
      "params" => %{"name" => "list_sites", "arguments" => %{}}
    }

    assert {:reply, %{"content" => [%{"text" => text}]}, returned} =
             Server.handle_request(request, frame)

    assert returned.assigns == frame.assigns
    assert %{"sites" => sites} = Jason.decode!(text)

    assert Enum.sort(sites) ==
             Enum.sort([
               %{"id" => first.id, "label" => "first.example"},
               %{"id" => second.id, "label" => "second.example"}
             ])

    refute text =~ "private.example"
    refute text =~ "secret"
    refute text =~ "/tools"
    assert_inactive(owner)
  end

  test "empty accounts return no sites and missing subjects fail closed" do
    user = AccountsFixtures.user_fixture()
    BillingFixtures.subscription_for_scope_fixture(Scope.for_user(user))
    request = %{"params" => %{"name" => "list_sites", "arguments" => %{}}}
    frame = %Frame{context: %Context{auth: %{sub: user.id}}}

    assert {:reply, %{"tools" => [%{"name" => "list_sites"}]}, _} =
             Server.handle_request(%{"method" => "tools/list"}, frame)

    assert {:reply, %{"content" => [%{"text" => text}]} = result, _} =
             Server.handle_request(Map.put(request, "method", "tools/call"), frame)

    refute result["isError"]

    assert %{
             "sites" => [],
             "status" => "connection_required",
             "connection_url" => "https://resource.example/wordpress/connect",
             "explanation" => explanation,
             "next_steps" => steps
           } = Jason.decode!(text)

    assert is_binary(explanation) and byte_size(explanation) > 0
    assert is_list(steps) and steps != []
    assert Enum.all?(steps, &is_binary/1)

    site = insert_site(user, "connected.example")

    assert {:reply, %{"content" => [%{"text" => text}]}, _} =
             Server.handle_request(Map.put(request, "method", "tools/call"), frame)

    assert Jason.decode!(text) == %{
             "sites" => [%{"id" => site.id, "label" => "connected.example"}]
           }

    assert {:error, _, _} =
             Server.handle_request(Map.put(request, "method", "tools/call"), %Frame{})
  end

  test "HTTP discovery declares read-only OAuth-protected site discovery for empty accounts" do
    user = AccountsFixtures.user_fixture()
    BillingFixtures.subscription_for_scope_fixture(Scope.for_user(user))

    assert %{"result" => %{"tools" => [tool]}} = sdk_request(user, "tools/list")
    assert tool["name"] == "list_sites"
    assert tool["title"] == "List WordPress Sites"
    assert tool["inputSchema"] == %{"type" => "object", "properties" => %{}}

    assert tool["annotations"] == %{
             "readOnlyHint" => true,
             "destructiveHint" => false,
             "openWorldHint" => false,
             "idempotentHint" => true
           }

    assert_oauth(tool)
    assert_inactive(user)
  end

  test "parsed SDK calls reject absent, malformed and foreign selectors before discovery" do
    owner = AccountsFixtures.user_fixture()
    BillingFixtures.subscription_for_scope_fixture(Scope.for_user(owner))
    other = AccountsFixtures.user_fixture()
    owned = insert_site(owner, "owner.invalid")
    foreign = insert_site(other, "foreign.invalid")
    Repo.delete!(owned)

    frame = %Frame{
      context: %Context{auth: %{sub: owner.id}},
      assigns: %{mcp_catalog: :original, current_scope: Scope.for_user(other)}
    }

    record_requests()

    for arguments <- [
          %{},
          %{"site_id" => nil},
          %{"site_id" => "bad"},
          %{"site_id" => "https://owner.invalid"},
          %{"site_id" => foreign.id},
          %{"site_id" => owned.id}
        ] do
      request = %{
        "method" => "tools/call",
        "params" => %{"name" => "wp_read_post", "arguments" => arguments}
      }

      assert {:error, error, returned} = Server.handle_request(request, frame)
      assert error.code == -32_602

      assert error.data.message ==
               "Call list_sites and pass an accessible site's id as site_id. " <>
                 "If no sites are listed, connect a WordPress site first."

      assert returned.assigns == frame.assigns
    end

    assert {:reply, %{"tools" => [%{"name" => "list_sites"}]}, returned} =
             Server.handle_request(%{"method" => "tools/list"}, frame)

    assert returned.assigns == frame.assigns

    for id <- [foreign.id, "bad", owned.id] do
      assert {:error, :connection_failed} = WordPress.catalog(Scope.for_user(owner), id, 1_000)
    end

    deadline = System.monotonic_time(:millisecond) + 1_000

    results =
      owner
      |> Scope.for_user()
      |> WordPress.stream_catalogs([foreign.id, owned.id], deadline)
      |> Enum.to_list()

    assert Enum.sort(results) ==
             Enum.sort([
               {:ok, {foreign.id, {:error, :connection_failed}}},
               {:ok, {owned.id, {:error, :connection_failed}}}
             ])

    refute_received {:outbound, _, _, "owner.invalid"}
    refute_received {:outbound, _, _, "foreign.invalid"}
    assert_inactive(owner)
  end

  test "stateless SDK binding parses and dispatches a request with verified claims" do
    user = AccountsFixtures.user_fixture()
    BillingFixtures.subscription_for_scope_fixture(Scope.for_user(user))
    site = insert_site(user, "owned.example")

    assert %{"result" => %{"content" => [%{"text" => text}]}} =
             sdk_request(user, "tools/call", %{"name" => "list_sites", "arguments" => %{}})

    assert Jason.decode!(text) == %{"sites" => [%{"id" => site.id, "label" => "owned.example"}]}

    for arguments <- [%{}, %{"site_id" => Ecto.UUID.generate()}] do
      assert %{"error" => %{"code" => -32_602, "data" => %{"message" => message}}} =
               sdk_request(user, "tools/call", %{
                 "name" => "wp_read_post",
                 "arguments" => arguments
               })

      assert message =~ "Call list_sites"
      assert message =~ "site_id"
    end

    refute_received {:outbound, _, _, "owned.example"}
    assert_inactive(user)
  end

  test "input augmentation accepts literal reference names but rejects unsafe schema positions" do
    base = %{
      "type" => "object",
      "properties" => %{
        "$ref" => %{"type" => "string", "default" => %{"$ref" => "literal"}},
        "id" => %{"type" => "integer", "minimum" => 1}
      },
      "required" => ["id"]
    }

    assert Server.supported_input?(base)

    assert Server.supported_input?(
             put_in(base, ["properties", "settings"], %{
               "type" => "object",
               "properties" => %{},
               "minProperties" => 1
             })
           )

    for schema <- [
          Map.put(base, "$ref", "#/$defs/id"),
          Map.put(base, "const", %{}),
          Map.put(base, "enum", [%{}]),
          put_in(base, ["properties", "id", "pattern"], 42),
          put_in(base, ["properties", "id", "x-mcp-header"], "Id"),
          put_in(base, ["properties", "site_id"], %{"type" => "string"})
        ] do
      refute Server.supported_input?(schema)
    end
  end

  test "onboarding saves owned sites without purchase and rejects foreign sites without catalog requests",
       %{
         conn: conn
       } do
    user = AccountsFixtures.user_fixture()
    site = insert_site(user, "owned.invalid")
    foreign = insert_site(AccountsFixtures.user_fixture(), "foreign.invalid")
    record_requests()
    conn = conn |> log_in_user(user) |> get("/wordpress/connect")

    conn = conn |> recycle() |> post("/wordpress/connect/site", %{site_id: site.id})
    conn = conn |> recycle() |> get(redirected_to(conn))
    assert html_response(conn, 200) =~ ~s(id="connect-selected-site")
    assert get_session(conn, :setup_site_id) == site.id
    assert Billing.subscription_access(Scope.for_user(user)) == :none
    refute_received {:wordpress_event, :catalog, _, _}

    BillingFixtures.subscription_for_scope_fixture(Scope.for_user(user))

    for id <- ["bad-id", foreign.id] do
      result = conn |> recycle() |> post("/wordpress/connect/site", %{site_id: id})
      result = result |> recycle() |> get(redirected_to(result))
      assert html_response(result, 200) =~ "Choose a site connected to this account."
      assert result.resp_body =~ ~s(id="connect-selected-site")
      assert get_session(result, :setup_site_id) == site.id
      refute_received {:wordpress_event, :catalog, _, _}
    end
  end

  @tag :wordpress_runtime
  @tag skip: System.get_env("FRONTMAN_WP_RUNTIME_URL") == nil
  test "HTTP discovery fetches all 33 catalogs without concurrent requests to one origin" do
    handler = observe_tool_calls()
    user = AccountsFixtures.user_fixture()
    BillingFixtures.subscription_for_scope_fixture(Scope.for_user(user))
    connect_wordpress_runtime(user, 33)

    site_id = user |> Scope.for_user() |> WordPress.list_sites() |> List.last() |> Map.fetch!(:id)
    assert {:ok, %{"tools" => catalog}} = WordPress.catalog(Scope.for_user(user), site_id, 5_000)

    assert %{"result" => %{"tools" => tools}} =
             sdk_request(user, "tools/list", %{}, List.duplicate("GET", 33))

    expected = catalog |> Enum.map(& &1["name"]) |> MapSet.new()
    actual = tools |> Enum.map(& &1["name"]) |> MapSet.new() |> MapSet.delete("list_sites")
    assert actual == expected

    if System.get_env("FRONTMAN_WP_EXPECT_WOO") == "1" do
      assert MapSet.member?(expected, "wc_create_product")
    end

    by_name = Map.new(tools, &{&1["name"], &1})

    for remote <- catalog do
      tool = Map.fetch!(by_name, remote["name"])
      assert is_binary(remote["title"]) and String.trim(remote["title"]) != ""
      assert tool["title"] == remote["title"]
      assert tool["description"] == remote["description"]
      assert tool["annotations"] == remote["annotations"]

      for hint <- ~w(readOnlyHint destructiveHint openWorldHint idempotentHint) do
        assert is_boolean(tool["annotations"][hint])
      end

      schema = remote["inputSchema"]

      assert tool["inputSchema"] ==
               schema
               |> Map.put(
                 "properties",
                 Map.put(Map.get(schema, "properties", %{}), "site_id", %{
                   "type" => "string",
                   "description" =>
                     "The connected site's id returned by list_sites. Call list_sites first; do not use a URL or WordPress post ID."
                 })
               )
               |> Map.put("required", ["site_id" | Map.get(schema, "required", [])])
    end

    Enum.each(tools, &assert_oauth/1)
    assert_inactive(user)

    assert %{"result" => %{"content" => [_ | _], "isError" => false}} =
             sdk_request(user, "tools/call", %{
               "name" => "wp_get_site_info",
               "arguments" => %{"site_id" => site_id}
             })

    assert_receive {[:frontman_server, :mcp, :tool_call, :stop], ^handler, %{count: 1}, metadata}

    assert metadata == %{
             user_id: user.id,
             client: "unknown",
             tool_category: :wordpress,
             outcome: :success
           }

    assert %DateTime{} = first_use = Repo.reload!(user).first_message_at

    assert [%{args: args}] =
             all_enqueued(worker: SyncResendContact, args: %{user_id: user.id})

    assert args == %{"activation" => true, "user_id" => user.id}

    assert %{"result" => %{"isError" => false}} =
             sdk_request(user, "tools/call", %{
               "name" => "wp_get_site_info",
               "arguments" => %{"site_id" => site_id}
             })

    assert Repo.reload!(user).first_message_at == first_use
    assert [_] = all_enqueued(worker: SyncResendContact, args: %{user_id: user.id})

    submit_prompt(user)
    assert Repo.reload!(user).first_message_at == first_use
    assert [%{args: ^args}] = all_enqueued(worker: SyncResendContact, args: %{user_id: user.id})
  end

  @tag :wordpress_runtime
  @tag skip: System.get_env("FRONTMAN_WP_RUNTIME_URL") == nil
  test "onboarding saves the selected runtime site without fetching its catalog", %{conn: conn} do
    user = AccountsFixtures.user_fixture()
    BillingFixtures.subscription_for_scope_fixture(Scope.for_user(user))
    [site] = connect_wordpress_runtime(user, 1)
    insert_site(user, "offline.invalid")
    record_requests()

    conn = conn |> log_in_user(user) |> get("/wordpress/connect")
    refute html_response(conn, 200) =~ "Verified read access"
    conn = conn |> recycle() |> post("/wordpress/connect/site", %{site_id: site.id})
    conn = conn |> recycle() |> get(redirected_to(conn))
    page = html_response(conn, 200)
    assert page =~ ~s(id="connect-finished")
    assert page =~ URI.parse(site.catalog_url).host
    assert get_session(conn, :setup_site_id) == site.id
    assert length(WordPress.list_sites(Scope.for_user(user))) == 2
    assert page =~ "Return to your AI assistant"
    refute page =~ "https://chatgpt.com/"
    refute_received {:wordpress_event, :catalog, _, _}
    refute_received {:wordpress_event, :call, _, _}
    refute_received {:outbound, _, _, "offline.invalid"}
    assert_inactive(user)
  end

  @tag :wordpress_runtime
  @tag skip: System.get_env("FRONTMAN_WP_RUNTIME_URL") == nil
  test "remote tool errors do not activate" do
    handler = observe_tool_calls()
    user = AccountsFixtures.user_fixture()
    BillingFixtures.subscription_for_scope_fixture(Scope.for_user(user))
    [site] = connect_wordpress_runtime(user, 1)

    assert %{"result" => %{"isError" => true}} =
             sdk_request(user, "tools/call", %{
               "name" => "wp_read_post",
               "arguments" => %{"site_id" => site.id, "id" => 2_147_483_647}
             })

    assert_inactive(user)

    assert_receive {[:frontman_server, :mcp, :tool_call, :stop], ^handler, %{count: 1}, metadata}

    assert metadata == %{
             user_id: user.id,
             client: "unknown",
             tool_category: :wordpress,
             outcome: :failure
           }

    submit_prompt(user)
    assert %DateTime{} = first_use = Repo.reload!(user).first_message_at
    assert [%{args: args}] = all_enqueued(worker: SyncResendContact, args: %{user_id: user.id})
    assert args == %{"activation" => true, "user_id" => user.id}

    assert %{"result" => %{"isError" => false}} =
             sdk_request(user, "tools/call", %{
               "name" => "wp_get_site_info",
               "arguments" => %{"site_id" => site.id}
             })

    assert Repo.reload!(user).first_message_at == first_use
    assert [%{args: ^args}] = all_enqueued(worker: SyncResendContact, args: %{user_id: user.id})
  end

  @tag :wordpress_runtime
  @tag skip: System.get_env("FRONTMAN_WP_RUNTIME_URL") == nil
  test "HTTP discovery fails completely during outages while selected-site calls keep working" do
    user = AccountsFixtures.user_fixture()
    BillingFixtures.subscription_for_scope_fixture(Scope.for_user(user))
    [selected, offline] = connect_wordpress_runtime(user, 2)
    url = selected.catalog_url
    invalid_url = String.replace(url, "/frontman/v1/tools", "/wp/v2/types")
    params = %{"name" => "wp_read_post", "arguments" => %{"site_id" => selected.id, "id" => 1}}

    assert %{"result" => %{"tools" => tools}} = sdk_request(user, "tools/list")

    assert_received {:wordpress_event, :catalog, %{duration_ms: _}, %{outcome: :ok}}

    assert_received {:wordpress_event, :discovery,
                     %{duration_ms: elapsed, validated: 2, total: 2}, %{outcome: :ok}}

    assert is_integer(elapsed) and elapsed >= 0

    expected = MapSet.new(tools, & &1["name"])

    assert %{"result" => %{"content" => [%{"text" => before}], "isError" => false}} =
             sdk_request(user, "tools/call", params)

    assert %{"id" => 1} = Jason.decode!(before)

    assert_received {:wordpress_event, :call, %{status_code: 200}, %{outcome: :ok}}

    for {catalog_url, category} <- [
          {invalid_url, :schema},
          {"https://offline.invalid/tools", :transport}
        ] do
      offline
      |> Repo.reload!()
      |> Connection.changeset(%{catalog_url: catalog_url})
      |> Repo.update!()

      assert_discovery_failure(user, category)

      assert %{"result" => %{"content" => [%{"text" => ^before}], "isError" => false}} =
               sdk_request(user, "tools/call", params, ["GET", "POST"])
    end

    invalid =
      params
      |> Map.put("name", "wp_update_post")
      |> put_in(["arguments", "content"], 123)

    assert %{"error" => _} = sdk_request(user, "tools/call", invalid, ["GET", "POST"])

    assert %{"result" => %{"content" => [%{"text" => ^before}], "isError" => false}} =
             sdk_request(user, "tools/call", params, ["GET", "POST"])

    offline |> Repo.reload!() |> Connection.changeset(%{catalog_url: url}) |> Repo.update!()
    assert %{"result" => %{"tools" => recovered}} = sdk_request(user, "tools/list")
    assert MapSet.new(recovered, & &1["name"]) == expected
  end

  @tag :wordpress_client
  @tag skip: System.get_env("FRONTMAN_WP_RUNTIME_URL") == nil
  @tag timeout: 180_000
  test "the real client approves, restores and changes WordPress access", %{
    sandbox_owner: owner
  } do
    user = AccountsFixtures.user_fixture()
    BillingFixtures.subscription_for_scope_fixture(Scope.for_user(user))
    assert FrontmanServer.Providers.available_models(Scope.for_user(user)) == %{groups: []}

    api = start_wordpress_browser_server(owner)
    auth = embedded_client_auth(user, wordpress_origin())
    prepare_wordpress_browser(api, %{token: auth.token})
    run_wordpress_browser(api, "Client__WordPressBrowser")

    assert [%{id: id}] = WordPress.list_sites(Scope.for_user(user))
    assert {:ok, %{"tools" => [_ | _]}} = WordPress.catalog(Scope.for_user(user), id, 5_000)
  end

  @tag :wordpress_client
  @tag skip: System.get_env("FRONTMAN_WP_RUNTIME_URL") == nil
  @tag timeout: 180_000
  test "WordPress-first sign-in does not claim another tab's assistant handoff", %{
    conn: conn,
    sandbox_owner: owner
  } do
    user = AccountsFixtures.user_fixture(%{email: "site-owner@example.test"})
    scope = Scope.for_user(user)
    BillingFixtures.subscription_for_scope_fixture(scope)
    {login, _stored_token} = AccountsFixtures.generate_user_magic_link_token(user)
    signed_in = post(conn, ~p"/users/log-in", %{"user" => %{"token" => login}})
    %{value: session} = Map.fetch!(signed_in.resp_cookies, "_frontman_server_key")

    api = start_wordpress_browser_server(owner)
    prepare_wordpress_browser(api, %{hosted_session: session})

    passwords = wordpress_password_ids()
    assert WordPress.list_sites(scope) == []
    run_wordpress_browser(api, "Client__WordPressHandoffIsolation")
    assert [%{label: "127.0.0.1"}] = WordPress.list_sites(scope)
    remaining = wordpress_password_ids()
    assert [_new_password] = remaining -- passwords
    assert passwords -- remaining == []
  end

  defp wordpress_origin do
    %{scheme: scheme, host: host, port: port} =
      URI.parse(System.fetch_env!("FRONTMAN_WP_RUNTIME_URL"))

    "#{scheme}://#{host}:#{port}"
  end

  defp start_wordpress_browser_server(owner) do
    server =
      start_supervised!(
        {Bandit,
         plug: {FrontmanServerWeb.WordPressRuntime, owner},
         scheme: :https,
         port: 0,
         ip: {127, 0, 0, 1},
         certfile: System.fetch_env!("FRONTMAN_WP_RUNTIME_CERT"),
         keyfile: System.fetch_env!("FRONTMAN_WP_RUNTIME_KEY")}
      )

    {:ok, {_, api_port}} = ThousandIsland.listener_info(server)
    api = "https://localhost:#{api_port}"

    assert {:error, %ArgumentError{}} =
             Req.get(api, plugins: [FrontmanServerWeb.WordPressRuntime])

    api
  end

  defp prepare_wordpress_browser(api, credentials) do
    path = Path.join(System.fetch_env!("FRONTMAN_WP_RUNTIME_DIRECTORY"), "client.json")

    File.open!(path, [:write, :exclusive], fn file ->
      File.chmod!(path, 0o600)

      IO.write(
        file,
        Jason.encode!(Map.merge(credentials, %{origin: wordpress_origin(), api: api}))
      )
    end)

    on_exit(fn -> File.rm(path) end)
    wordpress_php(["/tmp/RunWordPressRuntimeTest.php", "client-setup"])
  end

  defp wordpress_password_ids do
    wordpress_php([
      "-r",
      ~S"""
      require '/var/www/html/wp-load.php';
      $passwords = WP_Application_Passwords::get_user_application_passwords(get_user_by('login', 'admin')->ID);
      $ids = array_column($passwords, 'uuid');
      sort($ids);
      echo json_encode($ids, JSON_THROW_ON_ERROR);
      """
    ])
    |> Jason.decode!()
  end

  defp wordpress_php(args) do
    {output, status} =
      System.cmd(
        System.get_env("CONTAINER_RUNTIME", "docker"),
        ["exec", System.fetch_env!("FRONTMAN_WP_RUNTIME_CONTAINER"), "php" | args]
      )

    assert status == 0
    output
  end

  defp run_wordpress_browser(api, suite) do
    {output, status} =
      System.cmd("make", ["test", "TEST_FILTER=test/#{suite}.test.res.mjs"],
        cd: Path.expand("../../../../libs/client", __DIR__),
        env: [{"FRONTMAN_WP_CLIENT_API", api}],
        stderr_to_stdout: true
      )

    assert status == 0, output
  end

  test "catalog union augments inputs and rejects conflicts" do
    schema = %{"type" => "object", "properties" => %{"id" => %{"type" => "integer"}}}
    site = Ecto.UUID.generate()
    first = %{"name" => "tool", "inputSchema" => schema}
    other = Ecto.UUID.generate()
    unsupported = Map.put(first, "outputSchema", %{"type" => "object"})
    conflict = Map.put(first, "inputSchema", %{"type" => "object"})
    reserved = %{"name" => "list_sites", "inputSchema" => schema}

    tools =
      Server.catalog_tools([{site, first}, {other, first}, {other, reserved}], ["list_sites"])

    assert [tool] = tools
    assert tool.input_schema["required"] == ["site_id"]
    assert tool.input_schema["properties"]["id"] == %{"type" => "integer"}
    assert tool.input_schema["properties"]["site_id"]["description"] =~ "returned by list_sites"

    assert {:ok, %{"site_id" => ^site, "id" => 1}} =
             tool.validate_input.(%{"site_id" => site, "id" => 1})

    assert Server.catalog_tools([{other, unsupported}], []) == []
    assert Server.catalog_tools([{other, Map.put(first, "outputSchema", nil)}], []) == []

    refute Enum.any?(
             Server.catalog_tools([{site, first}, {other, conflict}], []),
             &(&1.name == first["name"])
           )
  end

  test "SDK pagination preserves descriptor metadata but replaces upstream OAuth declarations" do
    site = Ecto.UUID.generate()

    remote = %{
      "name" => "wp_read_post",
      "title" => "Read post",
      "description" => "Read stored post content.",
      "inputSchema" => %{"type" => "object", "properties" => %{}},
      "annotations" => %{
        "readOnlyHint" => true,
        "destructiveHint" => false,
        "openWorldHint" => false,
        "idempotentHint" => true
      },
      "icons" => [%{"src" => "https://example.com/icon.png"}],
      "securitySchemes" => [%{"type" => "noauth"}],
      "_meta" => %{
        "securitySchemes" => [%{"type" => "noauth"}],
        "ai.frontman/tool-metadata" => %{"access" => "read"}
      }
    }

    assert [tool] = Server.catalog_tools([{site, remote}], [])
    user = AccountsFixtures.user_fixture()
    BillingFixtures.subscription_for_scope_fixture(Scope.for_user(user))

    frame = %Frame{
      context: %Context{auth: %{sub: user.id}},
      tools: %{tool.name => tool},
      pagination_limit: 1
    }

    assert {:reply, %{"tools" => [first], "nextCursor" => cursor}, returned} =
             Server.handle_request(%{"method" => "tools/list"}, frame)

    assert first["name"] == "list_sites"
    assert_oauth(first)
    refute Map.has_key?(returned.assigns, :mcp_catalog)

    assert {:reply, page, _} =
             Server.handle_request(
               %{"method" => "tools/list", "params" => %{"cursor" => cursor}},
               frame
             )

    assert %{"tools" => [forwarded]} = page |> JSON.encode!() |> Jason.decode!()
    refute Map.has_key?(page, "nextCursor")
    assert_oauth(forwarded)
    assert forwarded["_meta"]["ai.frontman/tool-metadata"] == %{"access" => "read"}

    for key <- ~w(name title description annotations icons) do
      assert forwarded[key] == remote[key]
    end

    assert forwarded["inputSchema"] == tool.input_schema
  end

  test "hosted tools require an eligible subscription without consuming free turns" do
    user = AccountsFixtures.user_fixture()
    scope = Scope.for_user(user)
    site = insert_site(user, "entitlement.invalid")
    record_requests()

    requests = [
      {"tools/list", %{}},
      {"tools/call", %{"name" => "list_sites", "arguments" => %{}}},
      {"tools/call", %{"name" => "wp_read_post", "arguments" => %{"site_id" => site.id}}}
    ]

    assert_denied = fn ->
      for {method, params} <- requests do
        assert %{"error" => %{"code" => -32_000, "message" => message}} =
                 sdk_request(user, method, params)

        assert message == "An active subscription or eligible trial is required for hosted MCP"
      end

      refute_received {:outbound, _, _, "entitlement.invalid"}
    end

    assert_denied.()
    assert Tasks.remaining_runs(scope) == 5
    BillingFixtures.run_allowance_fixture(scope, 5)
    assert_denied.()
    assert Tasks.remaining_runs(scope) == 0

    subscription = BillingFixtures.subscription_for_scope_fixture(scope, %{status: "trialing"})

    for status <- ~w(canceled past_due unpaid incomplete incomplete_expired paused) do
      subscription |> Subscription.changeset(%{status: status}) |> Repo.update!()
      assert_denied.()
      assert Repo.get!(RunAllowance, user.id).used == 5
    end

    subscription
    |> Subscription.changeset(%{status: "active", cancel_at: ~U[2020-01-01 00:00:00Z]})
    |> Repo.update!()

    assert %{"result" => %{"content" => [%{"text" => text}]}} =
             sdk_request(user, "tools/call", %{"name" => "list_sites", "arguments" => %{}})

    assert %{"sites" => [%{"id" => id}]} = Jason.decode!(text)
    assert id == site.id

    subscription |> Subscription.changeset(%{status: "canceled"}) |> Repo.update!()
    assert_denied.()
    assert Tasks.remaining_runs(scope) == 0
  end

  test "trial access permits discovery and site listing until canceled without using free turns" do
    user = AccountsFixtures.user_fixture()
    scope = Scope.for_user(user)
    subscription = BillingFixtures.subscription_for_scope_fixture(scope, %{status: "trialing"})
    BillingFixtures.run_allowance_fixture(scope, 1)

    assert Billing.subscription_access(scope) == {:allowed, "trialing"}

    assert %{"result" => %{"tools" => [%{"name" => "list_sites"}]}} =
             sdk_request(user, "tools/list")

    site = insert_site(user, "trial.example")

    assert %{"result" => %{"content" => [%{"text" => text}]}} =
             sdk_request(user, "tools/call", %{"name" => "list_sites", "arguments" => %{}})

    assert %{"sites" => [%{"id" => id}]} = Jason.decode!(text)
    assert id == site.id
    assert Repo.get!(RunAllowance, user.id).used == 1

    for field <- [:cancel_at, :canceled_at] do
      subscription
      |> Ecto.Changeset.change(%{field => ~U[2030-01-01 00:00:00Z]})
      |> Repo.update!()

      assert Billing.subscription_access(scope) == {:inactive, "trialing"}
      assert %{"error" => %{"code" => -32_000}} = sdk_request(user, "tools/list")
      subscription |> Repo.reload!() |> Ecto.Changeset.change(%{field => nil}) |> Repo.update!()
    end

    subscription |> Repo.reload!() |> Ecto.Changeset.change(status: "canceled") |> Repo.update!()
    assert Billing.subscription_access(scope) == {:inactive, "canceled"}

    assert %{"error" => %{"code" => -32_000}} =
             sdk_request(user, "tools/call", %{"name" => "list_sites", "arguments" => %{}})

    assert Tasks.remaining_runs(scope) == 4
  end

  def record_request([:anubis_mcp, :server, :request], _, %{id: id}, {test, id})
      when is_binary(id),
      do: Process.put(:"$callers", [test])

  def record_request(
        [:frontman_server, :wordpress, kind, :stop],
        measurements,
        metadata,
        {test, _}
      ) do
    if test in [self() | Process.get(:"$callers", [])],
      do: send(test, {:wordpress_event, kind, measurements, metadata})
  end

  def record_request([:finch, :request, :start], _, %{request: request}, {test, id}) do
    if test in [self() | Process.get(:"$callers", [])],
      do: send(test, {:outbound, id, request.method, request.host})
  end

  def record_request(
        [:finch, :request, :stop],
        _,
        %{request: request, result: {:ok, _}},
        {test, id}
      ) do
    if test in [self() | Process.get(:"$callers", [])],
      do: send(test, {:completed, id, request.method, request.host})
  end

  def record_request([:finch, phase, :stop], %{duration: duration}, metadata, {test, id})
      when phase in [:queue, :connect, :send, :recv] do
    if test in [self() | Process.get(:"$callers", [])] do
      elapsed = System.convert_time_unit(duration, :native, :millisecond)
      send(test, {:http_phase, id, phase, elapsed, Map.has_key?(metadata, :error)})
    end
  end

  def record_request(_, _, _, _), do: :ok

  defp record_requests(id \\ nil) do
    handler = {__MODULE__, make_ref()}

    phases =
      case System.get_env("FRONTMAN_WP_DIAGNOSTICS") do
        "1" -> for phase <- [:queue, :connect, :send, :recv], do: [:finch, phase, :stop]
        _ -> []
      end

    :ok =
      :telemetry.attach_many(
        handler,
        [
          [:finch, :request, :start],
          [:finch, :request, :stop],
          [:anubis_mcp, :server, :request],
          [:frontman_server, :wordpress, :catalog, :stop],
          [:frontman_server, :wordpress, :call, :stop],
          [:frontman_server, :wordpress, :discovery, :stop]
        ] ++ phases,
        &__MODULE__.record_request/4,
        {self(), id}
      )

    on_exit(fn -> :telemetry.detach(handler) end)
    handler
  end

  defp sdk_conn(body) do
    Plug.Test.conn(:post, "/mcp", Jason.encode!(body))
    |> Plug.Conn.put_req_header("content-type", "application/json")
    |> Plug.Conn.put_req_header("accept", "application/json")
    |> Plug.Conn.put_req_header("mcp-protocol-version", "2026-07-28")
    |> Plug.Conn.put_req_header("mcp-method", body["method"])
    |> then(fn conn ->
      case body["params"]["name"] do
        nil -> conn
        name -> Plug.Conn.put_req_header(conn, "mcp-name", name)
      end
    end)
  end

  defp sdk_request(
         user,
         method,
         params \\ %{},
         expected_methods \\ nil,
         client_id \\ "mcp-test-client"
       ) do
    body = %{
      "jsonrpc" => "2.0",
      "id" => Ecto.UUID.generate(),
      "method" => method,
      "params" =>
        Map.put(params, "_meta", %{
          "io.modelcontextprotocol/protocolVersion" => "2026-07-28",
          "io.modelcontextprotocol/clientCapabilities" => %{},
          "io.modelcontextprotocol/clientInfo" => %{"name" => "test", "version" => "1"}
        })
    }

    handler = record_requests(body["id"])
    conn = sdk_conn(body)

    context = %{
      auth: %{sub: user.id, client_id: client_id},
      assigns: %{},
      req_headers: conn.req_headers
    }

    try do
      started = System.monotonic_time(:millisecond)

      response =
        StatelessBinding.call(conn, "2026-07-28", context, AnubisPlug.init(server: Server))

      if System.get_env("FRONTMAN_WP_DIAGNOSTICS") == "1" do
        phases =
          body["id"]
          |> collect_http_phases(512, [])
          |> Enum.group_by(&elem(&1, 0))
          |> Map.new(fn {phase, samples} ->
            {phase,
             %{
               count: length(samples),
               max_ms: samples |> Enum.map(&elem(&1, 1)) |> Enum.max(),
               errors: Enum.count(samples, &elem(&1, 2))
             }}
          end)

        IO.puts(
          "WORDPRESS_HTTP_TIMINGS " <>
            Jason.encode!(%{
              method: method,
              elapsed_ms: System.monotonic_time(:millisecond) - started,
              phases: phases
            })
        )
      end

      assert response.status == 200

      if expected_methods do
        id = body["id"]
        host = System.fetch_env!("FRONTMAN_WP_RUNTIME_URL") |> URI.parse() |> Map.fetch!(:host)

        for method <- expected_methods do
          assert_received {:outbound, ^id, ^method, ^host}
          assert_received {event, ^id, ^method, ^host}
          assert event == :completed
        end

        refute_received {:outbound, ^id, _, _}
        refute_received {:completed, ^id, _, _}
      end

      Jason.decode!(response.resp_body)
    after
      :telemetry.detach(handler)
    end
  end

  defp collect_http_phases(_id, 0, samples), do: samples

  defp collect_http_phases(id, remaining, samples) do
    receive do
      {:http_phase, ^id, phase, elapsed, error} ->
        collect_http_phases(id, remaining - 1, [{phase, elapsed, error} | samples])
    after
      0 -> samples
    end
  end

  defp assert_oauth(tool) do
    assert tool["securitySchemes"] == [%{"type" => "oauth2", "scopes" => []}]
    assert tool["_meta"]["securitySchemes"] == tool["securitySchemes"]
  end

  defp assert_discovery_failure(user, category) do
    response = sdk_request(user, "tools/list")

    assert %{"error" => %{"code" => -32_000, "message" => "WordPress catalog unavailable"}} =
             response

    refute Map.has_key?(response, "result")
    assert_received {:wordpress_event, _, %{duration_ms: _}, %{outcome: ^category}}
  end

  defp assert_inactive(user) do
    assert is_nil(Repo.reload!(user).first_message_at)
    assert all_enqueued(worker: SyncResendContact, args: %{user_id: user.id}) == []
  end

  defp submit_prompt(user) do
    scope = Scope.for_user(user)
    BillingFixtures.allow_access_for_scope_fixture(scope)
    task = TasksFixtures.task_fixture(scope)

    assert {:ok, _} =
             Tasks.submit_user_message(scope, %{
               task_id: task.id,
               message_id: Ecto.UUID.generate(),
               message: TasksFixtures.user_content("hello"),
               model: "openrouter:openai/gpt-5.5",
               agent_id: "test-frontman"
             })
  end

  defp connect_wordpress_runtime(user, count) when count > 0 do
    url = System.fetch_env!("FRONTMAN_WP_RUNTIME_URL")
    password = File.read!(System.fetch_env!("FRONTMAN_WP_RUNTIME_PASSWORD"))

    for _ <- 1..count do
      %Connection{user_id: user.id}
      |> Connection.changeset(%{
        catalog_url: url,
        call_url: url <> "/call",
        username: "admin",
        password: password
      })
      |> Repo.insert!()
    end
  end

  defp insert_site(user, host) do
    %Connection{user_id: user.id}
    |> Connection.changeset(%{
      catalog_url: "https://#{host}/tools",
      call_url: "https://#{host}/tools/call",
      username: "secret-user",
      password: "secret-password"
    })
    |> Repo.insert!()
  end

  defp observe_tool_calls do
    handler =
      :telemetry_test.attach_event_handlers(self(), [[:frontman_server, :mcp, :tool_call, :stop]])

    on_exit(fn -> :telemetry.detach(handler) end)
    handler
  end
end
