defmodule FrontmanServer.Accounts.WorkOSTest do
  use FrontmanServer.DataCase, async: true
  use Oban.Testing, repo: FrontmanServer.Repo

  import FrontmanServer.Test.Fixtures.Accounts

  alias FrontmanServer.Accounts
  alias FrontmanServer.Accounts.WorkOS
  alias FrontmanServer.Workers.EnterActivationCampaign
  alias FrontmanServer.Workers.NotifyDiscordNewUser
  alias FrontmanServer.Workers.SendWelcomeEmail
  alias FrontmanServer.Workers.SyncResendContact

  describe "Accounts.get_email_authorization_url/3" do
    test "rejects a blank or malformed email" do
      for email <- [nil, %{}, "  ", "not-an-email", String.duplicate("x", 160) <> "@example.com"] do
        assert {:error, :invalid_email} =
                 Accounts.get_email_authorization_url(email, "https://example.com/auth", "state")
      end
    end
  end

  describe "WorkOS.sign_in_from_auth_response/2" do
    test "MagicAuth creates a confirmed account and queues signup jobs only once" do
      email = unique_user_email()
      workos_id = unique_provider_id()
      body = auth_response("MagicAuth", workos_id, email)
      assert {:ok, user} = WorkOS.sign_in_from_auth_response(body, "wordpress")
      assert %{id: id, confirmed_at: %DateTime{}, hashed_password: nil} = Repo.reload!(user)
      assert Accounts.get_user_by_email(email).id == id

      for worker <- [SendWelcomeEmail, SyncResendContact, EnterActivationCampaign] do
        assert [_] = all_enqueued(worker: worker, args: %{user_id: id})
      end

      assert [_] =
               all_enqueued(
                 worker: NotifyDiscordNewUser,
                 args: %{user_id: id, framework: "wordpress"}
               )

      jobs = all_enqueued()

      assert {:ok, %{id: ^id}} = WorkOS.sign_in_from_auth_response(body, nil)
      password_body = auth_response("Password", workos_id, email)
      assert {:ok, %{id: ^id}} = WorkOS.sign_in_from_auth_response(password_body, nil)
      assert [%{provider: "email", provider_id: ^workos_id}] = Accounts.list_user_identities(user)
      assert all_enqueued() == jobs
    end

    test "a different verified method and changed email still resolve to the original WorkOS owner" do
      user = user_fixture()
      %{id: id} = user
      identity = identity_fixture(user, provider: "github")
      new_email = unique_user_email()
      body = auth_response("MagicAuth", identity.provider_id, new_email)
      jobs = all_enqueued()

      assert {:ok, %{id: ^id}} = WorkOS.sign_in_from_auth_response(body, nil)
      assert [%{id: identity_id}] = Accounts.list_user_identities(user)
      assert identity_id == identity.id
      assert Repo.aggregate(Accounts.User, :count) == 1
      assert all_enqueued() == jobs
    end

    test "verified email signs in the matching confirmed account without signup jobs" do
      %{id: id} = user = user_fixture() |> set_password()
      body = auth_response("MagicAuth", unique_provider_id(), user.email)
      assert {:ok, %{id: ^id}} = WorkOS.sign_in_from_auth_response(body, nil)
      assert all_enqueued() == []
    end

    test "does not link or confirm an unconfirmed password-bearing local account" do
      user = unconfirmed_user_fixture(%{password: valid_user_password()})
      body = auth_response("MagicAuth", unique_provider_id(), user.email)

      assert {:error, _} = WorkOS.sign_in_from_auth_response(body, nil)
      assert Repo.reload!(user).confirmed_at == nil
      assert Accounts.list_user_identities(user) == []
      assert all_enqueued() == []
    end

    test "confirms a passwordless local account and expires its outstanding tokens" do
      %{id: id} = user = unconfirmed_user_fixture()
      {token, _hashed_token} = generate_user_magic_link_token(user)
      body = auth_response("MagicAuth", unique_provider_id(), user.email)

      assert {:ok, %{id: ^id, confirmed_at: %DateTime{}}} =
               WorkOS.sign_in_from_auth_response(body, nil)

      assert {:error, :not_found} = Accounts.login_user_by_magic_link(token)
      assert all_enqueued() == []
    end

    test "cannot attach a WorkOS subject reconciled to a different local account" do
      user = user_fixture()

      body =
        auth_response("MagicAuth", unique_provider_id(), user.email)
        |> put_in(["user", "external_id"], Ecto.UUID.generate())

      assert {:error, :external_identity_conflict} = WorkOS.sign_in_from_auth_response(body, nil)
      assert Accounts.list_user_identities(user) == []
      assert all_enqueued() == []
    end

    test "email matching cannot introduce a second WorkOS subject for Connect" do
      user = user_fixture()
      identity = identity_fixture(user, provider: "google")
      body = auth_response("MagicAuth", unique_provider_id(), user.email)

      assert {:error, :external_identity_conflict} = WorkOS.sign_in_from_auth_response(body, nil)
      assert Accounts.list_user_identities(user) == [identity]
      assert all_enqueued() == []
    end

    test "rejects a WorkOS ID owned by two accounts even if the method and email match one" do
      first = user_fixture()
      other = user_fixture()
      id = unique_provider_id()
      github = identity_fixture(first, provider: "github", provider_id: id)
      google = identity_fixture(other, provider: "google", provider_id: id)
      jobs = all_enqueued()

      for method <- ["GitHubOAuth", "MagicAuth"] do
        body = auth_response(method, id, first.email)
        assert {:error, _} = WorkOS.sign_in_from_auth_response(body, nil)
      end

      assert Accounts.list_user_identities(first) == [github]
      assert Accounts.list_user_identities(other) == [google]
      assert all_enqueued() == jobs
    end

    test "requires boolean true for email_verified before signing in with any method" do
      for method <- ["MagicAuth", "Password", "GoogleOAuth", "GitHubOAuth"] do
        body = auth_response(method, unique_provider_id(), unique_user_email())

        for user <- [
              Map.delete(body["user"], "email_verified"),
              %{body["user"] | "email_verified" => false},
              %{body["user"] | "email_verified" => "true"}
            ] do
          assert {:error, _} = WorkOS.sign_in_from_auth_response(%{body | "user" => user}, nil)
        end
      end

      refute Repo.exists?(Accounts.User)
      assert all_enqueued() == []
    end

    test "an existing identity does not bypass email verification" do
      user = user_fixture()
      identity = identity_fixture(user, provider: "google")
      body = auth_response("GoogleOAuth", identity.provider_id, user.email)
      unverified = put_in(body, ["user", "email_verified"], false)
      assert {:error, _} = WorkOS.sign_in_from_auth_response(unverified, nil)
      assert Accounts.list_user_identities(user) == [identity]
      assert all_enqueued() == []
    end
  end

  defp auth_response(method, workos_id, email) do
    %{
      "authentication_method" => method,
      "user" => %{
        "id" => workos_id,
        "email" => email,
        "email_verified" => true,
        "first_name" => "Dev",
        "last_name" => "Example"
      }
    }
  end
end
