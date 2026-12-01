defmodule FrontmanServer.Accounts.WorkOSOwnershipConcurrencyTest do
  use ExUnit.Case, async: false

  import FrontmanServer.Test.Fixtures.Accounts

  alias Ecto.Adapters.SQL.Sandbox
  alias FrontmanServer.Accounts
  alias FrontmanServer.Accounts.WorkOS
  alias FrontmanServer.Repo

  setup do
    :ok = Sandbox.checkout(Repo, sandbox: false)
    %{owner: local_owner(), subject: unique_workos_user_id()}
  end

  test "two local owners cannot claim the same WorkOS subject through different methods", %{
    owner: owner,
    subject: subject
  } do
    contender = local_owner()

    race_claims({owner, subject}, {contender, subject})

    assert Repo.reload!(contender).workos_user_id == nil
    assert Accounts.list_user_identities(contender) == []
  end

  test "two WorkOS subjects cannot claim the same local owner through different methods", %{
    owner: owner,
    subject: subject
  } do
    race_claims({owner, subject}, {owner, unique_workos_user_id()})
  end

  defp local_owner do
    user = user_fixture()
    on_exit(fn -> Sandbox.unboxed_run(Repo, fn -> Repo.delete!(user) end) end)
    assert is_nil(user.workos_user_id)
    user
  end

  defp response(user, subject, method) do
    %{
      "authentication_method" => method,
      "user" => %{
        "id" => subject,
        "external_id" => user.id,
        "email" => user.email,
        "email_verified" => true
      }
    }
  end

  defp race_claims({owner, subject}, {second_owner, second_subject}) do
    owner_id = owner.id
    first = response(owner, subject, "GitHubOAuth")
    second = response(second_owner, second_subject, "GoogleOAuth")

    {:ok, contender} =
      Repo.transaction(fn ->
        assert {:ok, %{id: ^owner_id}} = WorkOS.sign_in_from_auth_response(first, nil)
        task = claim_on_separate_connection(second, self())
        assert_receive {:claiming, backend}, 5_000
        await_blocked_claim(backend, 500)
        task
      end)

    assert {:error, :external_identity_conflict} = Task.await(contender, 5_000)
    assert {:ok, %{id: ^owner_id}} = WorkOS.sign_in_from_auth_response(first, nil)
    assert {:error, :external_identity_conflict} = WorkOS.sign_in_from_auth_response(second, nil)

    assert Repo.reload!(owner).workos_user_id == subject
    assert [%{provider: "github"}] = Accounts.list_user_identities(owner)
  end

  defp claim_on_separate_connection(response, parent) do
    Task.async(fn ->
      Sandbox.unboxed_run(Repo, fn ->
        %{rows: [[backend]]} = Repo.query!("SELECT pg_backend_pid()")
        send(parent, {:claiming, backend})
        WorkOS.sign_in_from_auth_response(response, nil)
      end)
    end)
  end

  defp await_blocked_claim(_backend, 0), do: flunk("second claim never waited on the first")

  defp await_blocked_claim(backend, remaining) do
    case Repo.query!("SELECT pg_backend_pid() = ANY(pg_blocking_pids($1))", [backend]).rows do
      [[true]] ->
        :blocked

      [[false]] ->
        Process.sleep(10)
        await_blocked_claim(backend, remaining - 1)
    end
  end
end
