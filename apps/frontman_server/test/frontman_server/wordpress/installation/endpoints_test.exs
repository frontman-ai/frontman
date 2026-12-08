defmodule FrontmanServer.WordPress.Installation.EndpointsTest do
  use ExUnit.Case, async: true

  alias FrontmanServer.WordPress.Installation.Endpoints

  @tools "/frontman/v1/tools"

  describe "matches_catalog?/2" do
    test "matches pretty, PATHINFO, and plain REST catalogs for the exact base" do
      for path <- ["", "/Blog"],
          suffix <- [
            "/wp-json" <> @tools,
            "/index.php/wp-json" <> @tools,
            "/?rest_route=" <> @tools,
            "/index.php?rest_route=%2Ffrontman%2Fv1%2Ftools"
          ] do
        base = "https://example.com" <> path
        assert Endpoints.matches_catalog?(base, "https://EXAMPLE.com:443" <> path <> suffix)
      end

      assert Endpoints.matches_catalog?(
               "https://example.com:8443/Blog",
               "https://example.com:8443/Blog/wp-json" <> @tools
             )
    end

    test "does not infer an installation from a shared hostname or path prefix" do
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
        refute Endpoints.matches_catalog?("https://example.com/Blog", other <> endpoint)
      end
    end

    test "rejects other endpoints, fragments, and ambiguous routes" do
      base = "https://example.com/Blog"
      pretty = "/wp-json" <> @tools
      plain = "/?rest_route=" <> @tools

      for suffix <- [
            "/tools",
            pretty <> "/call",
            pretty <> "#credentials",
            pretty <> "?rest_route=" <> @tools,
            plain <> "/call",
            plain <> "&rest_route=/other",
            plain <> "&context=edit",
            "/different.php?rest_route=" <> @tools
          ] do
        refute Endpoints.matches_catalog?(base, base <> suffix)
      end
    end
  end
end
