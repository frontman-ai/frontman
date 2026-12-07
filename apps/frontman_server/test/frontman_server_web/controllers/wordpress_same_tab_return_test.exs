defmodule FrontmanServerWeb.WordPressSameTabReturnTest do
  use FrontmanServerWeb.ConnCase, async: false

  alias FrontmanServer.Accounts.Scope
  alias FrontmanServer.{BillingFixtures, Repo}
  alias FrontmanServer.Test.Fixtures.Accounts
  alias FrontmanServer.WordPress.{Connection, SetupApproval}

  setup :setup_paper_tiger

  setup %{conn: conn} do
    user = Accounts.user_fixture()
    started = conn |> log_in_user(user) |> get("/auth/mcp/workos?external_auth_id=same-tab-test")
    pending = get_session(started, :connect_handoff)
    site = "https://studio.example/blog"

    launch =
      started
      |> recycle()
      |> post("/wordpress/connect/launch",
        ref: pending["ref"],
        site_url: site,
        setup_action: "install",
        interval: "yearly"
      )

    link =
      launch
      |> html_response(200)
      |> LazyHTML.from_document()
      |> LazyHTML.query("#wordpress-launch")

    [marker] = LazyHTML.attribute(link, "data-marker")

    %{
      launch: launch,
      pending: pending,
      site: site,
      user: user,
      marker: marker
    }
  end

  test "the return GET never opens checkout, and missing consent or a different tab cannot start it",
       fixture do
    page = fixture.launch |> recycle() |> get("/wordpress/connect/returned")
    assert html_response(page, 200) =~ ~s(id="wordpress-returned")
    refute page.resp_body =~ fixture.marker
    assert redirected_to(return_from(page, fixture.marker)) == "/wordpress/connect"
    saved_approval(fixture)
    assert redirected_to(return_from(page, "unrelated-tab")) == "/wordpress/connect"
    assert checkout_requests() == []

    assert_raise Plug.CSRFProtection.InvalidCSRFTokenError, fn ->
      page
      |> recycle()
      |> put_private(:plug_skip_csrf_protection, false)
      |> post("/wordpress/connect/returned", marker: fixture.marker)
    end
  end

  test "verified return opens only the selected interval, even on duplicate delivery", fixture do
    saved_approval(fixture)

    relaunched =
      fixture.launch
      |> recycle()
      |> post("/wordpress/connect/launch",
        ref: fixture.pending["ref"],
        site_url: fixture.site,
        setup_action: "open"
      )

    new_marker = get_session(relaunched, :connect_handoff)["launch"].marker
    refute new_marker == fixture.marker
    assert redirected_to(return_from(relaunched, new_marker)) == "/wordpress/connect"
    assert checkout_requests() == []

    returned = return_from(fixture.launch, fixture.marker)
    assert redirected_to(returned) =~ "/checkout/"
    assert redirected_to(return_from(fixture.launch, fixture.marker)) == "/wordpress/connect"
    assert [%{params: params}] = checkout_requests()
    assert params["metadata"]["interval"] == "yearly"
    assert params["success_url"] =~ "/auth/mcp/workos/pending?ref=#{fixture.pending["ref"]}"
  end

  test "access acquired since launch proceeds to assistant consent instead of checkout",
       fixture do
    saved_approval(fixture)
    BillingFixtures.subscription_for_scope_fixture(Scope.for_user(fixture.user))
    next = return_from(fixture.launch, fixture.marker)
    assert redirected_to(next) == "/auth/mcp/workos/pending?ref=#{fixture.pending["ref"]}"

    assert next |> recycle() |> get(redirected_to(next)) |> html_response(200) =~
             "Continue to your assistant"

    assert checkout_requests() == []
  end

  test "a checkout choice in the browser cannot override an assistant-only approval", fixture do
    saved_approval(fixture, "assistant")
    next = return_from(fixture.launch, fixture.marker)
    assert redirected_to(next) == "/auth/mcp/workos/pending?ref=#{fixture.pending["ref"]}"
    assert checkout_requests() == []
  end

  defp return_from(conn, marker) do
    conn |> recycle() |> post("/wordpress/connect/returned", marker: marker, interval: "monthly")
  end

  defp checkout_requests,
    do: PaperTiger.Test.requests(method: :post, path: "/v1/checkout/sessions")

  defp saved_approval(%{user: user, marker: marker, site: site}, continuation \\ "yearly") do
    catalog = site <> "/wp-json/frontman/v1/tools"

    connection =
      Repo.insert!(%Connection{
        user_id: user.id,
        catalog_url: catalog,
        call_url: catalog <> "/call",
        username: "test",
        password: Ecto.UUID.generate()
      })

    Repo.insert!(%SetupApproval{
      user_id: user.id,
      attempt_hash: :crypto.hash(:sha256, marker),
      request_hash: :crypto.strong_rand_bytes(32),
      challenge: :crypto.strong_rand_bytes(32),
      expires_at: System.system_time(:second) + 60,
      site: site,
      connection_id: connection.id,
      receipt: :crypto.strong_rand_bytes(32),
      continuation: continuation
    })
  end
end
