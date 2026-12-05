defmodule FrontmanServer.WordPress.InstallationTest do
  use ExUnit.Case, async: true

  alias FrontmanServer.WordPress.Installation

  @tools "/frontman/v1/tools"

  describe "from_input/1" do
    test "recognizes launcher entry points at the root and in a subdirectory" do
      for prefix <- ["", "/Shop/Blog"],
          suffix <- [
            "",
            "/",
            "/index.php",
            "/index.php/frontman/",
            "/frontman",
            "/wp-admin/",
            "/wp-admin/network/plugins.php"
          ] do
        assert Installation.from_input("HTTPS://Example.COM:443" <> prefix <> suffix) ==
                 {:ok, "https://example.com" <> prefix}
      end
    end

    test "preserves non-default ports and paths that merely resemble entry points" do
      for path <- ["/wp-admin-backup", "/My%20Site/Frontman", "/Frontman/v2"] do
        assert Installation.from_input("https://localhost:8443#{path}/") ==
                 {:ok, "https://localhost:8443#{path}"}
      end

      assert Installation.from_input("https://[::1]:8443/wp-admin/") ==
               {:ok, "https://[::1]:8443"}
    end

    test "rejects malformed or ambiguous URLs without returning user information" do
      for input <- [
            nil,
            [],
            <<255>>,
            "example.com",
            "//example.com",
            "http://example.com",
            "https:///Blog",
            "https://user:password@example.com",
            "https://example.com/wp-admin?key=value",
            "https://example.com/#fragment",
            "https://example.com:bad",
            "https://example.com:",
            "https://example.com:65536",
            "https://exa%2fmple.com",
            "https://127.1",
            "https://example.com\\other",
            "https://example.com/Blog//wp-admin",
            "https://example.com/Blog/../Other",
            "https://example.com/%2E%2e",
            "https://example.com/Blog%2fOther",
            "https://example.com/Blog%5cOther",
            "https://example.com/Blog%252fOther",
            "https://example.com/Blog%0A",
            "https://example.com/%xy",
            "https://example.com/" <> String.duplicate("x", 512)
          ] do
        assert Installation.from_input(input) == :error
      end
    end
  end

  test "builds the exact dashboard destinations for a canonical installation" do
    base = "https://example.com:8443/Blog"

    assert Installation.dashboard_url(base, "install") ==
             base <>
               "/wp-admin/plugin-install.php?tab=plugin-information&plugin=frontman-agentic-ai-editor"

    assert Installation.dashboard_url(base, "open") ==
             base <> "/wp-admin/admin.php?page=frontman&frontman_intent=assistant"
  end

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
        assert Installation.matches_catalog?(base, "https://EXAMPLE.com:443" <> path <> suffix)
      end

      assert Installation.matches_catalog?(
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
        refute Installation.matches_catalog?("https://example.com/Blog", other <> endpoint)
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
        refute Installation.matches_catalog?(base, base <> suffix)
      end
    end
  end
end
