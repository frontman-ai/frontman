defmodule FrontmanServer.WordPress.InstallationTest do
  use ExUnit.Case, async: true

  alias FrontmanServer.WordPress.Installation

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
end
