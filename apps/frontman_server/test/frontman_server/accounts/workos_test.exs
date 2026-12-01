defmodule FrontmanServer.Accounts.WorkOSTest do
  use FrontmanServer.DataCase, async: true
  use Oban.Testing, repo: FrontmanServer.Repo

  import FrontmanServer.Test.Fixtures.Accounts

  alias FrontmanServer.Accounts
  alias FrontmanServer.Accounts.WorkOS

  test "rejects invalid email hints" do
    for email <- [nil, %{}, "  ", "not-an-email", String.duplicate("x", 160) <> "@example.com"] do
      assert {:error, :invalid_email} =
               Accounts.get_email_authorization_url(email, "https://example.com/auth", "state")
    end
  end

  test "a verified email cannot confirm or claim an unconfirmed password-bearing account" do
    user = unconfirmed_user_fixture(%{password: valid_user_password()})
    assert {:error, :unconfirmed_password} = sign_in("MagicAuth", profile(user.email))
    assert %{confirmed_at: nil, workos_user_id: nil} = Repo.reload!(user)
    assert Accounts.list_user_identities(user) == []
    assert all_enqueued() == []
  end

  test "hosted login confirms a passwordless account, expires its tokens and reuses its email identity" do
    %{id: id, email: email} = user = unconfirmed_user_fixture()
    {token, _hash} = generate_user_magic_link_token(user)
    profile = profile(email)
    assert {:ok, %{id: ^id, confirmed_at: %DateTime{}}} = sign_in("MagicAuth", profile)
    assert {:error, :not_found} = Accounts.login_user_by_magic_link(token)

    assert [%{provider: "email", provider_email: ^email} = identity] =
             Accounts.list_user_identities(user)

    old_login = ~U[2020-01-01 00:00:00Z]
    identity |> Ecto.Changeset.change(last_signed_in_at: old_login) |> Repo.update!()
    assert {:ok, %{id: ^id, hashed_password: nil}} = sign_in("Password", profile)
    assert DateTime.compare(Repo.reload!(identity).last_signed_in_at, old_login) == :gt
    assert all_enqueued() == []
  end

  test "conflicting subject, email and external ID claims cannot change either account" do
    owner = workos_user_fixture()
    other = user_fixture()
    linked = identity_fixture(owner, provider: "github")

    for method <- ["GitHubOAuth", "MagicAuth"],
        claims <- [
          profile(owner.email),
          Map.put(profile(other.email), "external_id", owner.id),
          Map.put(profile(other.email, owner.workos_user_id), "external_id", other.id)
        ] do
      assert {:error, :external_identity_conflict} = sign_in(method, claims)
    end

    assert Accounts.list_user_identities(owner) == [linked]
    assert Accounts.list_user_identities(other) == []
    assert Repo.reload!(owner).workos_user_id == owner.workos_user_id
    assert is_nil(Repo.reload!(other).workos_user_id)
    assert all_enqueued() == []
  end

  test "a claimed subject is protected even without linked method metadata" do
    owner = workos_user_fixture()
    assert {:error, :external_identity_conflict} = sign_in("GitHubOAuth", profile(owner.email))
    assert Repo.reload!(owner).workos_user_id == owner.workos_user_id
    assert Accounts.list_user_identities(owner) == []
    assert all_enqueued() == []
  end

  test "all methods require a verified email, even for an existing identity" do
    owner = workos_user_fixture()
    identity = identity_fixture(owner, provider: "google")

    for method <- ["MagicAuth", "Password", "GitHubOAuth", "GoogleOAuth"],
        user <- [profile(unique_user_email()), profile(owner.email, owner.workos_user_id)],
        unverified <- [
          Map.delete(user, "email_verified"),
          %{user | "email_verified" => false},
          %{user | "email_verified" => "true"}
        ] do
      assert {:error, {:invalid_auth_response_field, :email_verified}} =
               sign_in(method, unverified)
    end

    assert Repo.aggregate(Accounts.User, :count) == 1
    assert Accounts.list_user_identities(owner) == [identity]
    assert all_enqueued() == []
  end

  defp profile(email, subject \\ unique_workos_user_id()),
    do: %{"email" => email, "id" => subject, "email_verified" => true}

  defp sign_in(method, user) do
    WorkOS.sign_in_from_auth_response(%{"authentication_method" => method, "user" => user}, nil)
  end
end
