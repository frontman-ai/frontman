defmodule FrontmanServer.Accounts.UserIdentityTest do
  use FrontmanServer.DataCase, async: true

  alias FrontmanServer.Accounts.UserIdentity

  import FrontmanServer.Test.Fixtures.Accounts

  describe "changeset/2" do
    setup do
      %{user: workos_user_fixture()}
    end

    test "requires provider", %{user: user} do
      attrs = valid_identity_attributes(user_id: user.id) |> Map.delete(:provider)
      changeset = UserIdentity.changeset(%UserIdentity{}, attrs)
      assert %{provider: ["can't be blank"]} = errors_on(changeset)
    end

    test "requires user_id", %{user: _user} do
      attrs = valid_identity_attributes()
      changeset = UserIdentity.changeset(%UserIdentity{}, attrs)
      assert %{user_id: ["can't be blank"]} = errors_on(changeset)
    end

    test "rejects an unknown authentication method", %{user: user} do
      attrs = valid_identity_attributes(user_id: user.id, provider: "invalid")
      changeset = UserIdentity.changeset(%UserIdentity{}, attrs)
      assert %{provider: ["is invalid"]} = errors_on(changeset)
    end

    test "accepts supported authentication methods", %{user: user} do
      for provider <- ~w(github google email) do
        attrs = valid_identity_attributes(user_id: user.id, provider: provider)
        assert UserIdentity.changeset(%UserIdentity{}, attrs).valid?
      end
    end

    test "enforces unique user_id + provider", %{user: user} do
      _existing = identity_fixture(user, provider: "github")

      {:error, changeset} =
        %UserIdentity{}
        |> UserIdentity.changeset(valid_identity_attributes(user_id: user.id, provider: "github"))
        |> Repo.insert()

      assert %{user_id: ["you have already connected this provider"]} = errors_on(changeset)
    end

    test "different accounts can link the same authentication method", %{user: user} do
      other = workos_user_fixture()
      assert identity_fixture(user, provider: "github").user_id == user.id
      assert identity_fixture(other, provider: "github").user_id == other.id
    end
  end
end
