defmodule FrontmanServer.Test.Fixtures.Accounts do
  @moduledoc """
  This module defines test helpers for creating
  entities via the `FrontmanServer.Accounts` context.
  """

  use Boundary,
    top_level?: true,
    check: [in: false, out: false]

  import Ecto.Query

  alias FrontmanServer.Accounts
  alias FrontmanServer.Accounts.Scope
  alias FrontmanServer.Providers

  def unique_user_email, do: "user#{System.unique_integer()}@example.com"
  def valid_user_password, do: "hello world!"

  def unique_user_name, do: "User #{System.unique_integer()}"

  def valid_user_attributes(attrs \\ %{}) do
    Enum.into(attrs, %{
      email: unique_user_email(),
      name: unique_user_name()
    })
  end

  def unconfirmed_user_fixture(attrs \\ %{}) do
    {:ok, user} =
      attrs
      |> valid_user_attributes()
      |> Accounts.register_user()

    user
  end

  def user_fixture(attrs \\ %{}) do
    user = unconfirmed_user_fixture(attrs)

    token =
      extract_user_token(fn url ->
        Accounts.deliver_login_instructions(user, url)
      end)

    {:ok, {user, _expired_tokens}} =
      Accounts.login_user_by_magic_link(token)

    user
  end

  def setup_user(context) do
    scope = user_scope_fixture()

    case context do
      %{billing: :active} -> FrontmanServer.BillingFixtures.allow_access_for_scope_fixture(scope)
      %{} -> :ok
    end

    %{scope: scope}
  end

  def user_scope_fixture do
    user = user_fixture()
    user_scope_fixture(user)
  end

  def user_scope_fixture(user) do
    scope = Scope.for_user(user)
    :ok = Providers.upsert_api_key(scope, "openrouter", "sk-or-test")
    scope
  end

  def user_scope_fixture(user, organization) do
    Scope.for_user(user, organization)
  end

  def set_password(user) do
    {:ok, {user, _expired_tokens}} =
      Accounts.update_user_password(user, %{password: valid_user_password()})

    user
  end

  def extract_user_token(fun) do
    {:ok, captured_email} = fun.(&"[TOKEN]#{&1}[TOKEN]")
    [_, token | _] = String.split(captured_email.text_body, "[TOKEN]")
    token
  end

  def override_token_authenticated_at(token, authenticated_at) when is_binary(token) do
    FrontmanServer.Repo.update_all(
      from(t in Accounts.UserToken,
        where: t.token == ^token
      ),
      set: [authenticated_at: authenticated_at]
    )
  end

  def generate_user_magic_link_token(user) do
    {encoded_token, user_token} = Accounts.UserToken.build_email_token(user, "login")
    FrontmanServer.Repo.insert!(user_token)
    {encoded_token, user_token.token}
  end

  def offset_user_token(token, amount_to_add, unit) do
    dt = DateTime.add(DateTime.utc_now(:second), amount_to_add, unit)

    FrontmanServer.Repo.update_all(
      from(ut in Accounts.UserToken, where: ut.token == ^token),
      set: [inserted_at: dt, authenticated_at: dt]
    )
  end

  def unique_workos_user_id, do: "user_#{System.unique_integer([:positive])}"

  def workos_user_fixture(workos_user_id \\ unique_workos_user_id()) do
    user_fixture()
    |> Ecto.Changeset.change(workos_user_id: workos_user_id)
    |> FrontmanServer.Repo.update!()
  end

  def valid_identity_attributes(attrs \\ %{}) do
    Enum.into(attrs, %{
      provider: "github",
      provider_email: unique_user_email(),
      provider_name: unique_user_name()
    })
  end

  def identity_fixture(user, attrs \\ %{}) do
    attrs = valid_identity_attributes(attrs) |> Map.put(:user_id, user.id)

    {:ok, identity} =
      %Accounts.UserIdentity{}
      |> Accounts.UserIdentity.changeset(attrs)
      |> FrontmanServer.Repo.insert()

    identity
  end
end
