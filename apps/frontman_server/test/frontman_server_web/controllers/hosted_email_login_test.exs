defmodule FrontmanServerWeb.HostedEmailLoginTest do
  use FrontmanServerWeb.ConnCase, async: true

  @email "alex+frontman@example.com"
  @embedded %{"embedded_origin" => "https://site.example", "embedded_state" => "popup-123"}

  test "login and registration offer the same hosted email flow", %{conn: conn} do
    for path <- [~p"/users/log-in?framework=nextjs", ~p"/users/register?framework=nextjs"] do
      started = conn |> get(path) |> submit_email("  Alex+Frontman@Example.COM  ")
      assert_hosted_redirect(started)
      assert get_session(started, :signup_framework) == "nextjs"
      refute get_session(started, :user_return_to)
    end
  end

  test "assistant cancellation returns to the original handoff", %{conn: conn} do
    handoff = get(conn, ~p"/auth/mcp/workos?external_auth_id=email-setup")
    pending = get_session(handoff, :connect_handoff)
    return_to = get_session(handoff, :user_return_to)
    assert return_to =~ pending["ref"]

    unrelated = get(conn, ~p"/users/log-in?#{%{return_to: return_to}}")
    refute html_response(unrelated, 200) =~ ~s(id="assistant-requirements")

    started = handoff |> get(redirected_to(handoff)) |> submit_email(@email)
    state = assert_hosted_redirect(started)
    cancelled = get(started, ~p"/auth/callback", %{"error" => "access_denied", "state" => state})
    assert get_session(cancelled, :connect_handoff) == pending
    assert get_session(cancelled, :user_return_to) == return_to

    retry = get(cancelled, redirected_to(cancelled))
    assert html_response(retry, 200) =~ ~s(id="assistant-requirements")
    assert_hosted_redirect(submit_email(retry, @email))
  end

  test "embedded validation and cancellation keep the originating site's request", %{conn: conn} do
    page = get(conn, ~p"/users/log-in?#{@embedded}")
    invalid = submit_email(page, "invalid")
    assert html_response(invalid, 422) =~ "Enter a valid email address."
    refute get_session(invalid, :oauth_signin_state)

    started = submit_email(invalid, @email)
    state = assert_hosted_redirect(started)
    cancelled = get(started, ~p"/auth/callback", %{"error" => "access_denied", "state" => state})
    retry = URI.parse(redirected_to(cancelled))
    assert retry.path == ~p"/users/log-in"
    assert URI.decode_query(retry.query) == @embedded
    refute get_session(cancelled, :oauth_signin_state)
  end

  test "hosted email initiation requires CSRF and a body email", %{conn: conn} do
    page = get(conn, ~p"/users/log-in")
    {action, params} = email_form(page)

    assert_raise Plug.CSRFProtection.InvalidCSRFTokenError, fn ->
      protected_post(page, action, %{"email" => @email})
    end

    rejected = protected_post(page, action <> "?" <> URI.encode_query(email: @email), params)
    assert html_response(rejected, 422) =~ "Enter a valid email address."
    refute get_session(rejected, :oauth_signin_state)
  end

  defp submit_email(page, email) do
    {action, params} = email_form(page)
    protected_post(page, action, Map.put(params, "email", email))
  end

  defp protected_post(page, action, params) do
    page |> recycle() |> put_private(:plug_skip_csrf_protection, false) |> post(action, params)
  end

  defp email_form(page) do
    document = page |> html_response(page.status) |> LazyHTML.from_document()
    form = LazyHTML.query(document, "form[action='/auth/email']")
    assert [action] = LazyHTML.attribute(form, "action")
    assert LazyHTML.attribute(form, "method") == ["post"]
    assert LazyHTML.attribute(LazyHTML.query(form, "input[type=email]"), "name") == ["email"]
    assert LazyHTML.query(form, "[name=return_to]") |> LazyHTML.to_tree() == []

    hidden =
      Map.new(LazyHTML.query(form, "input[type=hidden]"), fn input ->
        [name] = LazyHTML.attribute(input, "name")
        [value] = LazyHTML.attribute(input, "value")
        {name, value}
      end)

    assert byte_size(Map.fetch!(hidden, "_csrf_token")) > 0
    {action, hidden}
  end

  defp assert_hosted_redirect(conn) do
    assert %URI{scheme: "https", host: "api.workos.com", path: "/user_management/authorize"} =
             location = URI.parse(redirected_to(conn))

    query = URI.decode_query(location.query)
    assert query["provider"] == "authkit"
    assert query["max_age"] == "0"
    assert query["login_hint"] == @email
    assert query["redirect_uri"] == url(~p"/auth/callback")
    state = Map.fetch!(query, "state")
    assert byte_size(state) > 0
    assert get_session(conn, :oauth_signin_state)["state"] == state
    state
  end
end
