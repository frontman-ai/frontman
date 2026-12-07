defmodule FrontmanServer.WordPressTest do
  use FrontmanServer.DataCase, async: true

  import FrontmanServer.Test.Fixtures.Accounts, only: [user_fixture: 0]

  alias FrontmanServer.Accounts.Scope
  alias FrontmanServer.WordPress
  alias FrontmanServer.WordPress.Connection

  describe "setup_sites/2" do
    test "without an intended base it returns the same owned sites as MCP discovery" do
      owner = user_fixture()
      scope = Scope.for_user(owner)
      legacy = insert_site(owner, "https://legacy.example/tools")
      current = insert_site(owner, "https://studio.example/wp-json/frontman/v1/tools")
      insert_site(user_fixture(), legacy.catalog_url)

      expected =
        Enum.sort_by(
          [%{id: legacy.id, label: "legacy.example"}, %{id: current.id, label: "studio.example"}],
          & &1.id
        )

      assert WordPress.list_sites(scope) == expected
      assert WordPress.setup_sites(scope, nil) == {true, expected}
    end

    test "requires an owned exact match and picks the lowest connection ID for duplicate saves" do
      owner = user_fixture()
      scope = Scope.for_user(owner)
      base = "https://studio.example/blog"
      catalog_url = base <> "/wp-json/frontman/v1/tools"
      insert_site(user_fixture(), catalog_url)

      assert WordPress.setup_sites(scope, base) == {false, []}
      assert WordPress.setup_sites(scope, nil) == {false, []}

      insert_site(owner, "https://studio.example/blog-archive/wp-json/frontman/v1/tools")
      assert WordPress.setup_sites(scope, base) == {true, []}

      first = insert_site(owner, catalog_url)
      second = insert_site(owner, catalog_url)

      assert WordPress.setup_sites(scope, base) ==
               {true, [%{id: min(first.id, second.id), label: "studio.example"}]}

      assert length(WordPress.list_sites(scope)) == 3
    end
  end

  test "setup_launch/2 builds the selected dashboard URL from the canonical installation" do
    base = "https://studio.example/blog"
    input = base <> "/wp-admin/"

    assert WordPress.setup_launch(input, "open") ==
             {:ok, base, base <> "/wp-admin/admin.php?page=frontman&frontman_intent=assistant"}

    plugin = "tab=plugin-information&plugin=frontman-agentic-ai-editor"

    assert WordPress.setup_launch(input, "install") ==
             {:ok, base, base <> "/wp-admin/plugin-install.php?" <> plugin}

    assert WordPress.setup_launch(input, "unknown") == :error
    assert WordPress.setup_launch("not a URL", "install") == :error
  end

  defp insert_site(user, catalog_url) do
    Repo.insert!(%Connection{
      user_id: user.id,
      catalog_url: catalog_url,
      call_url: catalog_url <> "/call",
      username: "test",
      password: Ecto.UUID.generate()
    })
  end
end
