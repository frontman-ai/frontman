defmodule FrontmanServerWeb.WordPressApprovalControllerTest do
  use FrontmanServerWeb.ConnCase, async: true

  alias FrontmanServer.BillingFixtures
  alias FrontmanServer.Test.Fixtures.Accounts

  test "resume confirms the exact installation and requires both the session and the launching tab",
       %{conn: conn} do
    owner = BillingFixtures.scope_with_allowed_access_fixture().user
    start = conn |> log_in_user(owner) |> get("/auth/mcp/workos?external_auth_id=approval")
    %{"ref" => ref} = get_session(start, :connect_handoff)
    site = "https://studio.example/blog"

    params = %{
      site: site,
      challenge: Base.url_encode64(:crypto.strong_rand_bytes(32), padding: false)
    }

    launch =
      start
      |> recycle()
      |> post("/wordpress/connect/launch", ref: ref, site_url: site, setup_action: "install")

    marker = launch_marker(launch)
    resume = launch |> recycle() |> get("/wordpress/connect/resume", params)
    page = html_response(resume, 200)
    assert page =~ ~s(id="wordpress-resume")
    refute page =~ marker
    refute page =~ owner.email

    for bad <- [Map.put(params, :site, "https://studio.example"), %{site: site}] do
      rejected = launch |> recycle() |> get("/wordpress/connect/resume", bad)
      assert html_response(rejected, 400) =~ "Go to Frontman setup"
    end

    for bad <- [
          params,
          Map.put(params, :marker, "wrong"),
          %{params | site: "https://studio.example/other"} |> Map.put(:marker, marker)
        ] do
      rejected = resume |> recycle() |> post("/wordpress/connect/resume", bad)
      assert html_response(rejected, 400) =~ "Go to Frontman setup"
      assert get_resp_header(rejected, "location") == []
    end

    assert_raise Plug.CSRFProtection.InvalidCSRFTokenError, fn ->
      resume
      |> recycle()
      |> put_private(:plug_skip_csrf_protection, false)
      |> post("/wordpress/connect/resume", Map.put(params, :marker, marker))
    end
  end

  test "signing back in on the return page restores the launch only for the original account",
       %{conn: conn} do
    owner = BillingFixtures.scope_with_allowed_access_fixture().user
    site = "https://studio.example"

    for login_user <- [owner, Accounts.user_fixture()] do
      start =
        conn |> recycle() |> log_in_user(owner) |> get("/auth/mcp/workos?external_auth_id=new")

      ref = get_session(start, :connect_handoff)["ref"]

      launch =
        start
        |> recycle()
        |> post("/wordpress/connect/launch", ref: ref, site_url: site, setup_action: "install")

      marker = launch_marker(launch)
      FrontmanServer.Accounts.delete_user_session_token(get_session(launch, :user_token))

      return_url =
        "/wordpress/connect/resume?" <>
          URI.encode_query(%{site: site, challenge: String.duplicate("x", 43)})

      signed_out = launch |> recycle() |> get(return_url)
      assert redirected_to(signed_out) == "/users/log-in"
      {token, _} = Accounts.generate_user_magic_link_token(login_user)
      signed_in = signed_out |> recycle() |> post("/users/log-in", user: %{token: token})
      assert redirected_to(signed_in) == return_url
      resumed = signed_in |> recycle() |> get(return_url)

      if login_user.id == owner.id do
        assert html_response(resumed, 200) =~ ~s(id="wordpress-resume")
        assert get_session(resumed, :connect_handoff)["launch"].marker == marker
      else
        assert html_response(resumed, 400) =~ "Go to Frontman setup"
        refute get_session(resumed, :connect_handoff)
      end
    end
  end

  test "inspection translates the stored return choice for the plugin", %{conn: conn} do
    user = Accounts.user_fixture()
    site = "https://studio.example/blog"
    secret = fn -> Base.url_encode64(:crypto.strong_rand_bytes(32), padding: false) end
    verifier = secret.()

    for {stored, hint} <- [
          {nil, nil},
          {"monthly", "checkout"},
          {"yearly", "checkout"},
          {"assistant", "assistant"},
          {"returned", "assistant"}
        ] do
      request = secret.()

      FrontmanServer.Repo.insert!(%FrontmanServer.WordPress.SetupApproval{
        attempt_hash: :crypto.strong_rand_bytes(32),
        user_id: user.id,
        site: site,
        request_hash: :crypto.hash(:sha256, request),
        challenge: :crypto.hash(:sha256, verifier),
        expires_at: System.system_time(:second) + 600,
        continuation: stored
      })

      response =
        conn
        |> recycle()
        |> put_req_header("content-type", "application/json")
        |> post("/api/wordpress/setup/inspect", %{
          request: request,
          site_url: site,
          verifier: verifier
        })
        |> json_response(200)

      if hint,
        do: assert(response["continuation"] == hint),
        else: refute(Map.has_key?(response, "continuation"))
    end
  end

  test "WordPress requests require JSON proof, not a browser session or query parameters", %{
    conn: conn
  } do
    user = Accounts.user_fixture()

    for action <- ["inspect", "approve"] do
      path = "/api/wordpress/setup/#{action}"

      denied =
        conn
        |> recycle()
        |> log_in_user(user)
        |> put_req_header("content-type", "application/json")
        |> post(path <> "?request=guess&site_url=https%3A%2F%2Fsite.example&verifier=guess", "{}")

      assert json_response(denied, 403) == %{"error" => "invalid_approval"}
      assert get_resp_header(denied, "cache-control") == ["no-store"]

      assert conn
             |> recycle()
             |> put_req_header("content-type", "application/x-www-form-urlencoded")
             |> post(path, "request=guess")
             |> response(415)
    end
  end

  defp launch_marker(conn) do
    link =
      conn
      |> html_response(200)
      |> LazyHTML.from_document()
      |> LazyHTML.query("#wordpress-launch")

    [marker] = LazyHTML.attribute(link, "data-marker")
    marker
  end
end
