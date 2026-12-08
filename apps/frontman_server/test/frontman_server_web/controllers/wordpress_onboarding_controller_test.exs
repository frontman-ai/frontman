defmodule FrontmanServerWeb.WordPressOnboardingControllerTest do
  use FrontmanServerWeb.ConnCase, async: false

  import FrontmanServer.StripeIntegrationCase

  alias FrontmanServer.Accounts.Scope
  alias FrontmanServer.BillingFixtures
  alias FrontmanServer.Repo
  alias FrontmanServer.Test.Fixtures.Accounts
  alias FrontmanServer.WordPress.Connection
  alias FrontmanServerWeb.ConnectHandoff

  setup :setup_paper_tiger

  test "requires sign in and retains the return path", %{conn: conn} do
    conn = get(conn, ~p"/wordpress/connect?check=1")
    assert redirected_to(conn) == ~p"/users/log-in"
    assert get_session(conn, :user_return_to) == "/wordpress/connect?check=1"
  end

  test "setup routes always prevent caching and referrer disclosure", %{conn: conn} do
    conn = log_in_user(conn, Accounts.user_fixture())

    for {method, path} <- [
          {:get, "/wordpress/connect"},
          {:get, "/wordpress/connect/status"},
          {:post, "/wordpress/connect/launch"},
          {:post, "/wordpress/connect/site"},
          {:post, "/wordpress/connect/checkout"},
          {:post, "/wordpress/connect/portal"}
        ] do
      response = conn |> recycle() |> dispatch(@endpoint, method, path, %{})
      assert get_resp_header(response, "cache-control") == ["no-store"]
      assert get_resp_header(response, "referrer-policy") == ["no-referrer"]
    end
  end

  test "site instructions precede purchase even without a subscription", %{conn: conn} do
    user = Accounts.user_fixture()
    conn = conn |> log_in_user(user) |> get(~p"/wordpress/connect")
    page = html_response(conn, 200)
    document = LazyHTML.from_document(page)
    instructions = LazyHTML.query(document, "#connect-no-sites") |> LazyHTML.text()
    assert instructions =~ "Install and activate"
    assert instructions =~ user.email
    assert instructions =~ "connect your site"
    refute page =~ ~s(id="connect-access")
    refute page =~ ~s(id="checkout-plan")
    assert PaperTiger.Test.requests(method: :get, path: "/v1/prices/price_monthly_test") == []
    assert LazyHTML.query(document, "#connect-continue") |> LazyHTML.to_tree() == []
    refute page =~ "ChatGPT"
  end

  test "active accounts receive setup without purchase controls", %{conn: conn} do
    scope = BillingFixtures.scope_with_allowed_access_fixture()
    conn = conn |> log_in_user(scope.user) |> get(~p"/wordpress/connect")
    page = html_response(conn, 200)
    assert page =~ "Install and activate"
    refute page =~ ~s(id="connect-access")
    refute page =~ "/wordpress/connect/checkout"
    refute page =~ "/wordpress/connect/portal"
  end

  test "a launched installation advances only after that installation is saved by this account",
       %{conn: conn} do
    for journey <- [:handoff, :generic] do
      user = Accounts.user_fixture()
      conn = conn |> recycle() |> log_in_user(user)

      {shown, path, ref} =
        case journey do
          :handoff ->
            started = get(conn, "/auth/mcp/workos?external_auth_id=original")
            path = redirected_to(started)

            {started |> recycle() |> get(path), path,
             get_session(started, :connect_handoff)["ref"]}

          :generic ->
            {get(conn, "/wordpress/connect"), "/wordpress/connect", ""}
        end

      poll = fn conn ->
        conn |> recycle() |> get("/wordpress/connect/status", ref: ref) |> json_response(200)
      end

      launch =
        shown
        |> recycle()
        |> post("/wordpress/connect/launch",
          site_url: "https://studio.example/blog/wp-admin/",
          setup_action: "install",
          interval: "monthly",
          ref: ref
        )

      destination =
        "https://studio.example/blog/wp-admin/plugin-install.php?tab=plugin-information&plugin=frontman-agentic-ai-editor"

      case journey do
        :generic ->
          assert redirected_to(launch, 303) == destination

        :handoff ->
          link =
            launch
            |> html_response(200)
            |> LazyHTML.from_document()
            |> LazyHTML.query("#wordpress-launch")

          assert LazyHTML.attribute(link, "href") == [destination]

          assert LazyHTML.attribute(link, "data-marker") == [
                   get_session(launch, :connect_handoff)["launch"].marker
                 ]
      end

      waiting = poll.(launch)
      refute poll.(shown) == waiting
      catalog = "https://studio.example/blog/wp-json/frontman/v1/tools"
      insert_site(Accounts.user_fixture(), catalog)
      assert poll.(launch) == waiting
      other = insert_site(user, "https://studio.example/other/wp-json/frontman/v1/tools")
      unmatched = poll.(launch)
      refute unmatched == waiting
      page = launch |> recycle() |> get(path) |> html_response(200)
      assert page =~ "Finish connecting studio.example/blog"
      refute page =~ ~s(id="checkout-plan")
      refute page =~ ~s(id="connect-continue")

      rejected =
        launch
        |> recycle()
        |> post("/wordpress/connect/checkout", ref: ref, interval: "monthly")

      assert redirected_to(rejected) == path

      if journey == :handoff do
        rejected =
          launch
          |> recycle()
          |> post("/auth/mcp/workos/pending", ref: ref, site_id: other.id)

        assert html_response(rejected, 403) =~ "Finish connecting studio.example/blog"
      end

      insert_site(user, catalog)
      refute poll.(launch) == unmatched
      page = launch |> recycle() |> get(path) |> html_response(200)
      assert page =~ "studio.example/blog is connected."
      assert page =~ ~s(id="checkout-plan")
      assert FrontmanServer.Billing.subscription_access(Scope.for_user(user)) == :none

      if journey == :generic do
        BillingFixtures.subscription_for_scope_fixture(Scope.for_user(user))
        finished = launch |> recycle() |> get(path)
        assert html_response(finished, 200) =~ ~s(id="connect-finished")

        assert finished |> recycle() |> get(path) |> html_response(200) =~
                 ~s(id="connect-change-site")
      end
    end

    assert PaperTiger.Test.requests(method: :post, path: "/v1/checkout/sessions") == []
  end

  test "a stale saved selection falls back to the sole owned site without accepting foreign submissions",
       %{conn: conn} do
    scope = BillingFixtures.scope_with_allowed_access_fixture()
    site = insert_site(scope.user, "https://remaining.example/wp-json/frontman/v1/tools")
    stale_id = Ecto.UUID.generate()

    conn =
      conn
      |> log_in_user(scope.user)
      |> put_session(:setup_site_id, stale_id)
      |> get("/auth/mcp/workos?external_auth_id=original")

    pending = get_session(conn, :connect_handoff)
    shown = conn |> recycle() |> get(redirected_to(conn))
    document = shown |> html_response(200) |> LazyHTML.from_document()

    assert LazyHTML.query(document, "#connect-selected-site") |> LazyHTML.text() =~
             "remaining.example"

    assert LazyHTML.query(document, "#connect-handoff input[name=site_id]")
           |> LazyHTML.attribute("value") == [site.id]

    assert LazyHTML.query(document, "#connect-continue") |> LazyHTML.text() =~
             "Continue to your assistant"

    rejected =
      shown
      |> recycle()
      |> post("/auth/mcp/workos/pending", ref: pending["ref"], site_id: stale_id)

    assert html_response(rejected, 403) =~ "Connect a site and activate assistant access"
    assert get_session(rejected, :connect_handoff) == pending
  end

  test "an expired launch cannot replace the site for the current attempt", %{conn: conn} do
    first =
      conn
      |> log_in_user(Accounts.user_fixture())
      |> get("/auth/mcp/workos?external_auth_id=first")

    second = first |> recycle() |> get("/auth/mcp/workos?external_auth_id=second")
    ref = get_session(second, :connect_handoff)["ref"]

    launch = fn conn, ref, site ->
      conn
      |> recycle()
      |> post("/wordpress/connect/launch",
        ref: ref,
        site_url: site,
        setup_action: "open",
        interval: "monthly"
      )
    end

    current = launch.(second, ref, "https://studio.example")

    link =
      current
      |> html_response(200)
      |> LazyHTML.from_document()
      |> LazyHTML.query("#wordpress-launch")

    assert LazyHTML.attribute(link, "href") == ["https://studio.example/wp-admin/plugins.php"]

    for stale <- ["", get_session(first, :connect_handoff)["ref"]] do
      rejected = launch.(current, stale, "https://other.example")
      assert html_response(rejected, 400) =~ "Resume your connection"

      assert rejected |> recycle() |> get(redirected_to(second)) |> html_response(200) =~
               "Finish connecting studio.example"
    end

    invalid = launch.(current, ref, "https://studio.example/?invalid=1")
    assert redirected_to(invalid) == redirected_to(second)
    page = invalid |> recycle() |> get(redirected_to(invalid)) |> html_response(200)
    assert page =~ "Enter an HTTPS WordPress site URL"
    assert page =~ "Finish connecting studio.example"

    invalid_action =
      current
      |> recycle()
      |> post("/wordpress/connect/launch",
        ref: ref,
        site_url: "https://other.example",
        setup_action: "unknown"
      )

    assert redirected_to(invalid_action) == redirected_to(second)
    page = invalid_action |> recycle() |> get(redirected_to(invalid_action)) |> html_response(200)
    assert page =~ "Choose whether to install or open the WordPress plugin."
    assert page =~ "Finish connecting studio.example"
  end

  test "site selection does not buy access or name a particular assistant", %{conn: conn} do
    for status <- ["none", "past_due", "unpaid", "canceled", "trialing", "active"] do
      user = Accounts.user_fixture()
      scope = Scope.for_user(user)

      if status != "none",
        do: BillingFixtures.subscription_for_scope_fixture(scope, %{status: status})

      site = insert_site(user, "https://owned.example/wp-json/frontman/v1/tools")
      signed_in = conn |> recycle() |> log_in_user(user) |> get(~p"/wordpress/connect")
      result = signed_in |> recycle() |> post(~p"/wordpress/connect/site", %{site_id: site.id})
      page = result |> recycle() |> get(redirected_to(result)) |> html_response(200)
      assert page =~ ~s(id="connect-selected-site")
      assert page =~ "owned.example"

      if status in ["trialing", "active"] do
        assert page =~ ~s(id="connect-finished")
      else
        assert page =~ ~s(id="connect-access")
      end

      assert get_session(result, :setup_site_id) == site.id
      assert Repo.reload!(site) == site
      refute page =~ "ChatGPT"
      refute page =~ "Verified read access"
      refute page =~ "secret-password"
      refute page =~ "secret-user"
    end
  end

  test "selection is scoped to the signed-in account and required for multiple sites", %{
    conn: conn
  } do
    user = Accounts.user_fixture()
    first = insert_site(user, "https://first.example/wp-json/frontman/v1/tools")
    insert_site(user, "https://second.example/wp-json/frontman/v1/tools")

    foreign =
      insert_site(Accounts.user_fixture(), "https://private.example/wp-json/frontman/v1/tools")

    conn = conn |> log_in_user(user) |> get(~p"/wordpress/connect")
    page = html_response(conn, 200)
    assert page =~ "Choose your WordPress site"
    refute page =~ "private.example"

    for id <- ["", "bad-id", Ecto.UUID.generate(), foreign.id] do
      result = conn |> recycle() |> post(~p"/wordpress/connect/site", %{site_id: id})
      page = result |> recycle() |> get(redirected_to(result)) |> html_response(200)
      assert page =~ "Choose a site connected to this account."
      refute page =~ ~s(id="connect-finished")
      refute get_session(result, :setup_site_id)
    end

    result = conn |> recycle() |> post(~p"/wordpress/connect/site", %{site_id: first.id})

    assert result |> recycle() |> get(redirected_to(result)) |> html_response(200) =~
             "first.example"

    assert get_session(result, :setup_site_id) == first.id
  end

  test "selected site survives checkout and polling refresh and rejects another account's site",
       %{conn: conn} do
    user = Accounts.user_fixture()
    first = insert_site(user, "https://first.example/wp-json/frontman/v1/tools")
    second = insert_site(user, "https://second.example/wp-json/frontman/v1/tools")

    foreign =
      insert_site(Accounts.user_fixture(), "https://private.example/wp-json/frontman/v1/tools")

    started = conn |> log_in_user(user) |> get("/auth/mcp/workos?external_auth_id=original")
    pending = get_session(started, :connect_handoff)

    selected =
      started
      |> recycle()
      |> post("/wordpress/connect/site", ref: pending["ref"], site_id: second.id)

    assert get_session(selected, :setup_site_id) == second.id
    shown = selected |> recycle() |> get(redirected_to(selected))
    document = shown |> html_response(200) |> LazyHTML.from_document()

    assert LazyHTML.query(document, "#connect-selected-site") |> LazyHTML.text() =~
             "second.example"

    assert LazyHTML.query(document, "#connect-change-site select option[selected]")
           |> LazyHTML.attribute("value") == [second.id]

    rejected =
      shown
      |> recycle()
      |> post("/wordpress/connect/site", ref: pending["ref"], site_id: foreign.id)

    assert get_session(rejected, :setup_site_id) == second.id

    checkout =
      rejected
      |> recycle()
      |> post("/wordpress/connect/checkout", ref: pending["ref"], interval: "monthly")

    assert redirected_to(checkout) =~ "http://localhost:"
    assert get_session(checkout, :setup_site_id) == second.id

    returned =
      checkout
      |> recycle()
      |> get("/auth/mcp/workos/pending", ref: pending["ref"], checkout: "success")

    page = html_response(returned, 200)
    assert page =~ ~s(id="checkout-pending")
    refute page =~ ~s(id="checkout-monthly")
    assert page =~ "second.example"
    assert Repo.reload!(first)
    assert get_session(returned, :connect_handoff) == pending
    document = LazyHTML.from_document(page)

    [refresh] =
      LazyHTML.query(document, "#hosted-setup") |> LazyHTML.attribute("data-setup-page-url")

    refreshed = returned |> recycle() |> get(refresh)
    assert html_response(refreshed, 200) =~ ~s(id="checkout-pending")
    refute refreshed.resp_body =~ ~s(id="checkout-plan")
    assert get_session(refreshed, :setup_site_id) == second.id
  end

  test "site selection preserves pending confirmation until persisted access allows it", %{
    conn: conn
  } do
    for journey <- [:generic, :handoff] do
      user = Accounts.user_fixture()
      scope = Scope.for_user(user)
      first = insert_site(user, "https://first.example/wp-json/frontman/v1/tools")
      second = insert_site(user, "https://second.example/wp-json/frontman/v1/tools")

      foreign =
        insert_site(Accounts.user_fixture(), "https://foreign.example/wp-json/frontman/v1/tools")

      started = conn |> recycle() |> log_in_user(user)

      {started, path} =
        case journey do
          :generic ->
            {get(started, "/wordpress/connect"), "/wordpress/connect"}

          :handoff ->
            started = get(started, "/auth/mcp/workos?external_auth_id=original")
            {started, redirected_to(started)}
        end

      separator = if journey == :generic, do: "?", else: "&"
      waiting = path <> separator <> "checkout=success"

      for {saved, form_id} <- [{nil, "connect-select-site"}, {first.id, "connect-change-site"}],
          chosen <- [second.id, foreign.id] do
        shown =
          started
          |> recycle()
          |> init_test_session(setup_site_id: saved)
          |> get(waiting)

        form =
          shown |> html_response(200) |> LazyHTML.from_document() |> LazyHTML.query("##{form_id}")

        params =
          form
          |> LazyHTML.query("input[type=hidden]")
          |> Enum.into(%{}, fn input ->
            [name] = LazyHTML.attribute(input, "name")
            {name, input |> LazyHTML.attribute("value") |> List.first("")}
          end)
          |> Map.put("site_id", chosen)

        assert params["checkout"] == "success"
        [action] = LazyHTML.attribute(form, "action")

        result =
          shown
          |> recycle()
          |> put_private(:plug_skip_csrf_protection, false)
          |> post(action, params)

        assert redirected_to(result) == waiting

        assert get_session(result, :setup_site_id) ==
                 if(chosen == foreign.id, do: saved, else: chosen)

        assert get_session(result, :connect_handoff) == get_session(started, :connect_handoff)
        refreshed = result |> recycle() |> get(redirected_to(result))
        page = html_response(refreshed, 200)
        refute page =~ ~s(id="checkout-plan")
        refute page =~ ~s(id="connect-continue")
        refute page =~ ~s(id="connect-finished")
        if chosen == foreign.id, do: assert(page =~ "Choose a site connected to this account.")
        if get_session(result, :setup_site_id), do: assert(page =~ ~s(id="checkout-pending"))
        assert FrontmanServer.Billing.subscription_access(scope) == :none
      end

      BillingFixtures.subscription_for_scope_fixture(scope)

      for chosen <- [second.id, foreign.id] do
        confirmed =
          started
          |> recycle()
          |> post("/wordpress/connect/site", %{
            ref: URI.decode_query(URI.parse(path).query || "")["ref"],
            site_id: chosen,
            checkout: "success"
          })

        assert redirected_to(confirmed) == path
      end
    end
  end

  test "selection, checkout and portal require CSRF", %{conn: conn} do
    user = Accounts.user_fixture()
    site = insert_site(user, "https://owned.example/wp-json/frontman/v1/tools")
    conn = conn |> log_in_user(user) |> get(~p"/wordpress/connect")
    document = conn |> html_response(200) |> LazyHTML.from_document()

    [token] =
      LazyHTML.query(document, "#checkout-plan input[name=_csrf_token]")
      |> LazyHTML.attribute("value")

    for path <- [
          "/wordpress/connect/launch",
          "/wordpress/connect/site",
          "/wordpress/connect/checkout",
          "/wordpress/connect/portal"
        ],
        params <- [%{}, %{_csrf_token: "invalid"}] do
      assert_raise Plug.CSRFProtection.InvalidCSRFTokenError, fn ->
        conn
        |> recycle()
        |> put_private(:plug_skip_csrf_protection, false)
        |> post(path, params)
      end
    end

    result =
      conn
      |> recycle()
      |> put_private(:plug_skip_csrf_protection, false)
      |> post("/wordpress/connect/site", %{site_id: site.id, _csrf_token: token})

    assert get_session(result, :setup_site_id) == site.id
    assert redirected_to(result) == "/wordpress/connect"
  end

  test "polling observes persisted sites and access without finishing setup", %{conn: conn} do
    user = Accounts.user_fixture()
    scope = Scope.for_user(user)
    conn = conn |> log_in_user(user) |> get(~p"/wordpress/connect")
    initial = conn |> recycle() |> get("/wordpress/connect/status") |> json_response(200)
    assert initial["expired"] == false
    assert is_binary(initial["revision"])
    assert conn |> recycle() |> get("/wordpress/connect/status") |> json_response(200) == initial

    site = insert_site(user, "https://owned.example/wp-json/frontman/v1/tools")
    sites = conn |> recycle() |> get("/wordpress/connect/status")
    sites_status = json_response(sites, 200)
    refute sites_status["revision"] == initial["revision"]
    refute get_session(sites, :setup_site_id)
    refute get_session(sites, :connect_handoff)

    BillingFixtures.subscription_for_scope_fixture(scope)
    access = sites |> recycle() |> get("/wordpress/connect/status")
    refute json_response(access, 200)["revision"] == sites_status["revision"]
    refute get_session(access, :setup_site_id)
    assert Repo.reload!(site) == site

    insert_site(Accounts.user_fixture(), "https://private.example/wp-json/frontman/v1/tools")

    assert access |> recycle() |> get("/wordpress/connect/status") |> json_response(200) ==
             json_response(access, 200)
  end

  test "hosted actions and polling require authentication", %{conn: conn} do
    for path <- [
          "/wordpress/connect/launch",
          "/wordpress/connect/site",
          "/wordpress/connect/checkout",
          "/wordpress/connect/portal"
        ] do
      assert conn |> post(path, %{}) |> redirected_to() == "/users/log-in"
    end

    assert conn |> get("/wordpress/connect/status") |> redirected_to() == "/users/log-in"
  end

  describe "same-tab assistant site setup" do
    test "chooses an offered interval before leaving, without checkout or assistant consent", %{
      conn: conn
    } do
      {shown, ref, path} = assistant_site_form(conn, Accounts.user_fixture())
      form = launch_form(shown)
      assert LazyHTML.attribute(form, "target") == []

      assert LazyHTML.query(form, "input[name=interval]") |> LazyHTML.attribute("value") == [
               "monthly",
               "yearly"
             ]

      text = LazyHTML.text(form)
      assert text =~ "Monthly · USD 20.00 / month"
      assert text =~ "Yearly · USD 200.00 / year"
      assert text =~ "7 days free"
      assert text =~ "Payment method required"
      refute shown.resp_body =~ "Keep this"

      for invalid <- [nil, "", "weekly"] do
        rejected = launch_site(shown, ref, invalid)
        assert redirected_to(rejected) == path
        assert Phoenix.Flash.get(rejected.assigns.flash, :error) =~ "Choose an available"
        assert ConnectHandoff.launch_destination(rejected, ref) == :standard
        refute ConnectHandoff.intended_site(rejected, ref)
        refute get_session(rejected, :connect_handoff)["launch"]
      end

      for {value, interval} <- [{"monthly", :monthly}, {"yearly", :yearly}] do
        launched = launch_site(shown, ref, value)
        assert html_response(launched, 200) =~ ~s(id="wordpress-launch")
        assert ConnectHandoff.launch_destination(launched, ref) == {:checkout, interval}
        assert ConnectHandoff.launch_destination(launched, "stale") == :standard
        assert ConnectHandoff.intended_site(launched, ref) == "https://studio.example"

        assert launched
               |> recycle()
               |> get(path)
               |> launch_form()
               |> LazyHTML.query("input[name=interval][checked]")
               |> LazyHTML.attribute("value") == [value]

        blocked = launched |> recycle() |> post("/auth/mcp/workos/pending", ref: ref)
        assert html_response(blocked, 403) =~ "Connect a site and activate assistant access"

        checkout =
          launched |> recycle() |> post("/wordpress/connect/checkout", ref: ref, interval: value)

        assert redirected_to(checkout) == path
      end

      assert PaperTiger.Test.requests(method: :post, path: "/v1/checkout/sessions") == []
    end

    test "rechecks prices at POST and offers a retry instead of launching with an unknown plan",
         %{conn: conn} do
      {shown, ref, path} = assistant_site_form(conn, Accounts.user_fixture())
      assert launch_form(shown) |> LazyHTML.text() =~ "Yearly"
      prices = Application.fetch_env!(:frontman_server, :stripe)
      on_exit(fn -> Application.put_env(:frontman_server, :stripe, prices) end)

      Application.put_env(
        :frontman_server,
        :stripe,
        Keyword.put(prices, :yearly_price_id, "missing")
      )

      rejected = launch_site(shown, ref, "monthly")
      assert redirected_to(rejected) == path
      assert ConnectHandoff.launch_destination(rejected, ref) == :standard
      refute get_session(rejected, :connect_handoff)["launch"]
      form = rejected |> recycle() |> get(path) |> launch_form()
      assert LazyHTML.text(form) =~ "Refresh to try again"

      assert LazyHTML.query(form, "input[name=interval], button:not([disabled])")
             |> LazyHTML.to_tree() == []

      Application.put_env(:frontman_server, :stripe, prices)
      retried = rejected |> recycle() |> get(path) |> launch_site(ref, "yearly")
      assert ConnectHandoff.launch_destination(retried, ref) == {:checkout, :yearly}
      assert PaperTiger.Test.requests(method: :post, path: "/v1/checkout/sessions") == []
    end

    test "healthy subscriptions need no interval, price lookup or new checkout", %{conn: conn} do
      for status <- ["active", "trialing"] do
        scope = BillingFixtures.scope_with_subscription_fixture(status)
        {shown, ref, _path} = assistant_site_form(conn, scope.user)
        form = launch_form(shown)
        assert LazyHTML.attribute(form, "target") == []
        assert LazyHTML.text(form) =~ "No checkout is needed"
        refute shown.resp_body =~ "Choose billing interval"
        launched = launch_site(shown, ref, nil)
        assert html_response(launched, 200) =~ ~s(id="wordpress-launch")
        assert ConnectHandoff.launch_destination(launched, ref) == :assistant
      end

      assert PaperTiger.Test.requests(method: :get, path: "/v1/prices/price_monthly_test") == []
      assert PaperTiger.Test.requests(method: :post, path: "/v1/checkout/sessions") == []
    end

    test "standalone, inactive, and existing-site accounts stay on the standard path", %{
      conn: conn
    } do
      standalone = conn |> log_in_user(Accounts.user_fixture()) |> get("/wordpress/connect")
      inactive = BillingFixtures.scope_with_blocked_access_fixture()
      {control, ref, _path} = assistant_site_form(conn, inactive.user)

      for shown <- [standalone, control] do
        assert LazyHTML.attribute(launch_form(shown), "target") == ["_blank"]
        refute shown.resp_body =~ "Choose billing interval"
      end

      assert ConnectHandoff.launch_destination(launch_site(control, ref, "yearly"), ref) ==
               :standard

      user = Accounts.user_fixture()
      insert_site(user, "https://existing.example/wp-json/frontman/v1/tools")
      {existing, ref, _path} = assistant_site_form(conn, user)
      assert existing.resp_body =~ ~s(id="checkout-plan")
      launched = launch_site(existing, ref, "yearly")
      assert ConnectHandoff.launch_destination(launched, ref) == :standard
      assert PaperTiger.Test.requests(method: :post, path: "/v1/checkout/sessions") == []
    end

    test "launch choices do not carry across attempts or account switches, and can be cleared alone",
         %{conn: conn} do
      {shown, ref, _path} = assistant_site_form(conn, Accounts.user_fixture())
      launched = launch_site(shown, ref, "yearly")
      assert ConnectHandoff.launch_destination(launched, ref) == {:checkout, :yearly}

      cleared =
        build_conn()
        |> init_test_session(get_session(launched))
        |> assign(:current_scope, launched.assigns.current_scope)
        |> ConnectHandoff.finish_return(get_session(launched, :connect_handoff))

      assert ConnectHandoff.launch_destination(cleared, ref) == :standard
      assert ConnectHandoff.intended_site(cleared, ref) == "https://studio.example"

      assert get_session(cleared, :connect_handoff)["launch"].marker ==
               get_session(launched, :connect_handoff)["launch"].marker

      next = launched |> recycle() |> get("/auth/mcp/workos?external_auth_id=next")
      assert ConnectHandoff.launch_destination(next, ref) == :standard

      assert ConnectHandoff.launch_destination(next, get_session(next, :connect_handoff)["ref"]) ==
               :standard

      switched = launched |> recycle() |> post("/auth/mcp/workos/switch-account", ref: ref)
      assert ConnectHandoff.launch_destination(switched, ref) == :standard
      refute get_session(switched, :connect_handoff)["launch"]
    end
  end

  defp assistant_site_form(conn, user) do
    started =
      conn |> recycle() |> log_in_user(user) |> get("/auth/mcp/workos?external_auth_id=setup")

    path = redirected_to(started)
    {started |> recycle() |> get(path), get_session(started, :connect_handoff)["ref"], path}
  end

  defp launch_form(conn) do
    conn
    |> html_response(200)
    |> LazyHTML.from_document()
    |> LazyHTML.query("#connect-site-launch")
  end

  defp launch_site(conn, ref, interval) do
    params = %{ref: ref, site_url: "https://studio.example", setup_action: "install"}
    params = if interval, do: Map.put(params, :interval, interval), else: params
    conn |> recycle() |> post("/wordpress/connect/launch", params)
  end

  defp insert_site(user, catalog) do
    %Connection{user_id: user.id}
    |> Connection.changeset(%{
      catalog_url: catalog,
      call_url: catalog,
      username: "secret-user",
      password: "secret-password"
    })
    |> Repo.insert!()
  end
end
