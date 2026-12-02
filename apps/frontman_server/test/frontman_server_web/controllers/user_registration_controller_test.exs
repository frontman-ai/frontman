defmodule FrontmanServerWeb.UserRegistrationControllerTest do
  use FrontmanServerWeb.ConnCase, async: true

  import FrontmanServer.Test.Fixtures.Accounts

  describe "GET /users/register" do
    test "renders the shared sign-in and sign-up page", %{conn: conn} do
      conn = get(conn, ~p"/users/register")
      response = html_response(conn, 200)
      assert response =~ "Sign in or sign up for Frontman"
      assert response =~ "Continue with GitHub"
      assert response =~ "Continue with Google"
    end

    test "redirects if already logged in", %{conn: conn} do
      conn = conn |> log_in_user(user_fixture()) |> get(~p"/users/register")

      assert redirected_to(conn) == ~p"/"
    end
  end
end
