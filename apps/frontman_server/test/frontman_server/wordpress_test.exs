defmodule FrontmanServer.WordPressTest do
  use FrontmanServer.DataCase, async: true

  import FrontmanServer.Test.Fixtures.Accounts, only: [user_fixture: 0]

  alias FrontmanServer.Accounts.Scope
  alias FrontmanServer.WordPress
  alias FrontmanServer.WordPress.Connection

  describe "connected sites" do
    test "lists owned sites including legacy catalog URLs" do
      owner = user_fixture()
      scope = Scope.for_user(owner)

      legacy =
        insert_site(owner, "https://Legacy.example:8443/My%2FBlog/wp-json/frontman/v1/tools")

      current = insert_site(owner, "https://studio.example/wp-json/frontman/v1/tools")
      insert_site(user_fixture(), legacy.catalog_url)

      expected =
        Enum.sort_by(
          [%{id: legacy.id, label: "Legacy.example"}, %{id: current.id, label: "studio.example"}],
          & &1.id
        )

      assert WordPress.list_sites(scope) == expected
      assert WordPress.find_connected_site(scope, "https://legacy.example:8443/My%2FBlog") == nil
    end

    test "requires an owned exact match and picks the lowest connection ID for duplicate saves" do
      owner = user_fixture()
      scope = Scope.for_user(owner)
      base = "https://studio.example/blog"
      catalog_url = base <> "/wp-json/frontman/v1/tools"
      insert_site(user_fixture(), catalog_url)

      assert WordPress.list_sites(scope) == []
      assert WordPress.connection_status_for_installation(scope, base) == :no_connected_sites
      assert WordPress.find_connected_site(scope, base) == nil

      insert_site(owner, "https://studio.example/blog-archive/wp-json/frontman/v1/tools")

      assert WordPress.connection_status_for_installation(scope, base) ==
               :installation_not_connected

      assert WordPress.find_connected_site(scope, base) == nil

      first = insert_site(owner, catalog_url)
      second = insert_site(owner, catalog_url)

      expected = %{id: min(first.id, second.id), label: "studio.example"}
      assert WordPress.connection_status_for_installation(scope, base) == {:connected, expected}
      assert WordPress.find_connected_site(scope, base) == expected
      assert length(WordPress.list_sites(scope)) == 3
    end
  end

  @tools "/frontman/v1/tools"

  test "finds the saved connection for each WordPress REST catalog format" do
    for path <- ["", "/Blog"],
        endpoint <- [
          "/wp-json" <> @tools,
          "/index.php/wp-json" <> @tools,
          "/?rest_route=" <> @tools,
          "/index.php?rest_route=%2Ffrontman%2Fv1%2Ftools"
        ] do
      {id, result} =
        lookup_saved_catalog(
          "https://example.com" <> path,
          "https://EXAMPLE.com:443" <> path <> endpoint
        )

      assert %{id: ^id} = result
    end

    base = "https://example.com:8443/Blog"
    {id, result} = lookup_saved_catalog(base, base <> "/wp-json" <> @tools)
    assert %{id: ^id} = result
  end

  test "a shared hostname or path prefix does not identify a saved installation" do
    for other <- [
          "http://example.com/Blog",
          "https://www.example.com/Blog",
          "https://example.com:8443/Blog",
          "https://user@example.com/Blog",
          "https://example.com",
          "https://example.com/blog",
          "https://example.com/Blogs",
          "https://example.com/Blog/shop",
          "https://example.com/Blog/wp-admin",
          "https://example.com/Blog/frontman",
          "https://example.com/Blog%2f"
        ],
        endpoint <- ["/wp-json" <> @tools, "/index.php?rest_route=" <> @tools] do
      assert {_, nil} = lookup_saved_catalog("https://example.com/Blog", other <> endpoint)
    end
  end

  test "ignores saved URLs pointing at other endpoints, fragments, or ambiguous routes" do
    base = "https://example.com/Blog"
    pretty = "/wp-json" <> @tools
    plain = "/?rest_route=" <> @tools

    for suffix <- [
          "/tools",
          pretty <> "/call",
          pretty <> "#credentials",
          plain <> "/call",
          pretty <> "?rest_route=" <> @tools,
          plain <> "&rest_route=/other",
          plain <> "&context=edit",
          "/different.php?rest_route=" <> @tools
        ] do
      assert {_, nil} = lookup_saved_catalog(base, base <> suffix)
    end
  end

  defp lookup_saved_catalog(base, catalog_url) do
    owner = user_fixture()
    site = insert_site(owner, catalog_url)
    {site.id, WordPress.find_connected_site(Scope.for_user(owner), base)}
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
