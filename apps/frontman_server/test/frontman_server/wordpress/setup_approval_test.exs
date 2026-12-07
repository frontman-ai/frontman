defmodule FrontmanServer.WordPress.SetupApprovalTest do
  # The concurrency case commits real rows on independent connections.
  use ExUnit.Case, async: false

  import Ecto.Changeset
  import FrontmanServer.Test.Fixtures.Accounts, only: [user_fixture: 0]

  alias Ecto.Adapters.SQL.Sandbox
  alias FrontmanServer.Accounts.Scope
  alias FrontmanServer.Repo
  alias FrontmanServer.WordPress
  alias FrontmanServer.WordPress.{Connection, SetupApproval}

  @site "https://127.0.0.1:8443/Blog"
  @invalid {:error, :invalid_approval}

  setup tags do
    unless tags[:unboxed], do: FrontmanServer.DataCase.setup_sandbox(tags)
    :ok
  end

  test "a valid-looking browser challenge does not attest to its installation" do
    scope = Scope.for_user(user_fixture())
    attempt = Ecto.UUID.generate()
    challenge = secret()
    deadline = System.system_time(:second) + 600

    for {caller, site, proof, expires} <- [
          {nil, @site, challenge, deadline},
          {scope, @site <> "/wp-admin", challenge, deadline},
          {scope, @site, "unexpected", deadline},
          {scope, @site, challenge, deadline - 600},
          # PublicURL denies the real loopback destination, rather than trusting its caller.
          {scope, @site, challenge, deadline}
        ] do
      assert WordPress.begin_setup_approval(caller, attempt, site, proof, expires) == @invalid
    end

    refute Repo.get(SetupApproval, :crypto.hash(:sha256, attempt))
  end

  test "inspection and approval require the verifier, live request and exact installation" do
    g = grant_fixture(user_fixture())
    expected = {:ok, %{email: g.scope.user.email, status: :pending}}
    assert WordPress.inspect_setup_approval(g.request, @site <> "/", g.verifier) == expected

    for {request, site, verifier} <- [
          {g.request, @site, nil},
          {g.request, @site, secret()},
          {g.request, @site, Base.url_encode64(g.row.challenge, padding: false)},
          {secret(), @site, g.verifier},
          {g.request, @site <> "/shop", g.verifier},
          {g.request, @site <> "/wp-admin", g.verifier},
          {g.request, "https://127.0.0.1/Blog", g.verifier}
        ] do
      assert WordPress.inspect_setup_approval(request, site, verifier) == @invalid
      assert WordPress.approve_setup_site(request, site, verifier, g.attrs) == @invalid
    end

    for {field, value} <- [
          {"catalog_url", @site <> "/shop/wp-json/frontman/v1/tools"},
          {"call_url", @site <> "/shop/wp-json/frontman/v1/tools/call"},
          {"call_url", "https://another.example/Blog/wp-json/frontman/v1/tools/call"},
          {"call_url", @site <> "/?rest_route=/other&rest_route=/frontman/v1/tools/call"},
          {"call_url", g.attrs["catalog_url"]}
        ] do
      attrs = Map.put(g.attrs, field, value)
      assert WordPress.approve_setup_site(g.request, @site, g.verifier, attrs) == @invalid
    end

    assert WordPress.list_sites(g.scope) == []
    assert WordPress.inspect_setup_approval(g.request, @site, g.verifier) == expected
  end

  test "a definitive catalog rejection invalidates the grant before authorizing credential cleanup" do
    g = grant_fixture(user_fixture())

    assert WordPress.approve_setup_site(g.request, @site, g.verifier, g.attrs) ==
             {:error, :connection_failed}

    assert WordPress.inspect_setup_approval(g.request, @site, g.verifier) == @invalid
    assert WordPress.approve_setup_site(g.request, @site, g.verifier, g.attrs) == @invalid
    assert finish(g) == @invalid
    assert WordPress.list_sites(g.scope) == []
  end

  test "only the right saved grant can continue to checkout, and only once" do
    g = grant_fixture(user_fixture(), "yearly")
    claim = &WordPress.consume_setup_return/3

    assert {:ok, %{status: :pending, continuation: "checkout"}} =
             WordPress.inspect_setup_approval(g.request, @site, g.verifier)

    assert claim.(g.scope, g.attempt, @site) == @invalid
    assert {:ok, _id} = finish(g)

    for {scope, attempt, site} <- [
          {Scope.for_user(user_fixture()), g.attempt, @site},
          {g.scope, Ecto.UUID.generate(), @site},
          {g.scope, g.attempt, @site <> "/other"}
        ] do
      assert claim.(scope, attempt, site) == @invalid
    end

    assert claim.(g.scope, g.attempt, @site) == {:ok, {:checkout, :yearly}}
    assert claim.(g.scope, g.attempt, @site) == @invalid

    # Back in the WordPress page still offers a way forward, never another automatic checkout.
    assert {:ok, %{status: :approved, continuation: "assistant"}} =
             WordPress.inspect_setup_approval(g.request, @site, g.verifier)
  end

  test "an approved grant without a continuation, live deadline or saved connection cannot return" do
    user = user_fixture()
    claim = &WordPress.consume_setup_return(&1.scope, &1.attempt, @site)

    legacy = grant_fixture(user)
    assert {:ok, _} = finish(legacy)
    assert claim.(legacy) == @invalid

    expired = grant_fixture(user, "assistant")
    assert {:ok, _} = finish(expired)
    Repo.update!(change(expired.row, expires_at: System.system_time(:second)))
    assert claim.(expired) == @invalid

    removed = grant_fixture(user, "monthly")
    assert {:ok, id} = finish(removed)
    Repo.delete!(Repo.get!(Connection, id))
    assert claim.(removed) == @invalid
  end

  test "assistant approval returns to the assistant once" do
    g = grant_fixture(user_fixture(), "assistant")
    assert {:ok, _} = finish(g)
    assert WordPress.consume_setup_return(g.scope, g.attempt, @site) == {:ok, :assistant}
    assert WordPress.consume_setup_return(g.scope, g.attempt, @site) == @invalid
  end

  test "revocation is scoped, and losing a race to revocation or expiry cannot save a site" do
    user = user_fixture()
    g = grant_fixture(user)
    assert :ok = WordPress.revoke_setup_approval(Scope.for_user(user_fixture()), g.attempt)
    assert {:ok, _} = WordPress.inspect_setup_approval(g.request, @site, g.verifier)
    assert :ok = WordPress.revoke_setup_approval(g.scope, g.attempt)
    assert WordPress.inspect_setup_approval(g.request, @site, g.verifier) == @invalid
    assert finish(g) == @invalid

    g = grant_fixture(user)
    g.row |> change(expires_at: System.system_time(:second)) |> Repo.update!()
    assert WordPress.inspect_setup_approval(g.request, @site, g.verifier) == @invalid
    assert finish(g) == @invalid
    assert WordPress.list_sites(g.scope) == []
  end

  @tag :unboxed
  test "competing catalog results commit one connection; lost responses can replay only that payload" do
    Sandbox.unboxed_run(Repo, fn ->
      user = user_fixture()

      try do
        g = grant_fixture(user, "monthly")
        assert [{:ok, id}, {:ok, id}] = compete(fn -> finish(g) end)
        assert [%{id: ^id}] = WordPress.list_sites(g.scope)

        claims = compete(fn -> WordPress.consume_setup_return(g.scope, g.attempt, @site) end)
        assert Enum.sort(claims) == [@invalid, {:ok, {:checkout, :monthly}}]

        assert {:ok, %{status: :approved}} =
                 WordPress.inspect_setup_approval(g.request, @site, g.verifier)

        assert WordPress.approve_setup_site(g.request, @site, g.verifier, g.attrs) == {:ok, id}

        # A late failed catalog response cannot undo or deny an already committed save.
        assert finish(g, {:error, :connection_failed}) == {:ok, id}

        assert WordPress.approve_setup_site(
                 g.request,
                 @site,
                 g.verifier,
                 Map.put(g.attrs, "password", secret())
               ) ==
                 @invalid

        assert :ok = WordPress.revoke_setup_approval(g.scope, g.attempt)

        assert WordPress.begin_setup_approval(
                 g.scope,
                 g.attempt,
                 @site,
                 secret(),
                 g.row.expires_at
               ) ==
                 @invalid

        assert [%{id: ^id}] = WordPress.list_sites(g.scope)
      after
        Repo.delete!(user)
      end
    end)
  end

  defp compete(fun) do
    parent = self()

    compete = fn ->
      send(parent, {:ready, self()})

      receive do
        :start -> fun.()
      after
        5_000 -> raise "Timed out waiting for the competing approval."
      end
    end

    contenders = for _ <- 1..2, do: Task.async(fn -> Sandbox.unboxed_run(Repo, compete) end)
    for _ <- contenders, do: assert_receive({:ready, _}, 5_000)
    Enum.each(contenders, &send(&1.pid, :start))
    Enum.map(contenders, &Task.await(&1, 5_000))
  end

  # Seed the durable state directly so these DB/race tests don't need a running WP
  # or a stand-in HTTP server. The real plugin/browser tests exercise the site proof.
  defp grant_fixture(user, continuation \\ nil) do
    request = secret()
    verifier = secret()
    attempt = Ecto.UUID.generate()

    row =
      Repo.insert!(%SetupApproval{
        attempt_hash: :crypto.hash(:sha256, attempt),
        user_id: user.id,
        site: @site,
        continuation: continuation,
        request_hash: :crypto.hash(:sha256, request),
        challenge: :crypto.hash(:sha256, verifier),
        expires_at: System.system_time(:second) + 600
      })

    attrs = %{
      "catalog_url" => @site <> "/?rest_route=/frontman/v1/tools",
      "call_url" => @site <> "/index.php?rest_route=%2Ffrontman%2Fv1%2Ftools%2Fcall",
      "username" => "test",
      "password" => secret(),
      "user_id" => Ecto.UUID.generate()
    }

    %{
      scope: Scope.for_user(user),
      request: request,
      verifier: verifier,
      attempt: attempt,
      row: row,
      attrs: attrs
    }
  end

  defp finish(g, result \\ :validated) do
    changeset = Connection.changeset(%Connection{user_id: Scope.user_id(g.scope)}, g.attrs)
    receipt = SetupApproval.receipt(g.verifier, apply_changes(changeset))
    candidate = if result == :validated, do: {:ok, changeset}, else: result
    SetupApproval.finish(g.row, receipt, candidate)
  end

  defp secret, do: Base.url_encode64(:crypto.strong_rand_bytes(32), padding: false)
end
