defmodule FrontmanServer.WordPress.Onboarding do
  @moduledoc false

  def steps do
    [
      "Sign in to your WordPress Dashboard as an administrator. Click Plugins, then Add New Plugin. Search for Frontman - AI Website Editor. Click Install Now, then Activate.",
      "Open Frontman in WordPress. Sign in with the Frontman account you use for your AI assistant.",
      "Sign-in links the site unless you disabled MCP access. If your site is missing, open Settings → General in Frontman to connect it manually.",
      "Return to your AI assistant and ask: Check my connected WordPress sites."
    ]
  end
end
