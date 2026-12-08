import assert from "node:assert/strict";
import {execFileSync} from "node:child_process";
import {chromium} from "playwright";
import {signInFixture} from "./fixture-auth.mjs";

const base = new URL(process.argv[2]);
assert.equal(base.hostname, "127.0.0.1");
assert.equal(process.env.MIX_ENV, "test");
const suffix = process.env.MIX_TEST_DB_SUFFIX;
assert.match(suffix, /^_onboarding_browser_[0-9a-f]{16}$/);

function saveRequestedConnection() {
  execFileSync("mix", ["run", "--no-start", "--no-compile", "-e", `
    alias FrontmanServer.{Repo, Vault}
    config = Repo.config()
    true = config[:database] == "frontman_server_test" <> System.fetch_env!("MIX_TEST_DB_SUFFIX")
    true = config[:hostname] in ["127.0.0.1", "localhost"]
    nil = config[:url]
    {:ok, _} = Application.ensure_all_started(:postgrex)
    {:ok, _} = Application.ensure_all_started(:ecto_sql)
    {:ok, _} = Repo.start_link(pool: DBConnection.ConnectionPool, pool_size: 1)
    {:ok, _} = Vault.start_link()
    catalog = "https://studio.example/blog/wp-json/frontman/v1/tools"
    Repo.insert!(%FrontmanServer.WordPress.Connection{
      user_id: System.fetch_env!("ONBOARDING_USER_ID"), catalog_url: catalog,
      call_url: catalog <> "/call", username: "browser-fixture",
      password: Base.url_encode64(:crypto.strong_rand_bytes(32))})
  `], {timeout: 30_000});
}

const browser = await chromium.launch({args: ["--host-resolver-rules=MAP studio.example ~NOTFOUND"]});
try {
  const context = await browser.newContext();
  const page = await context.newPage();
  await page.goto(new URL("/auth/mcp/workos?external_auth_id=installation-checkpoint", base).href);
  await signInFixture(page, base, process.env.ONBOARDING_TEST_EMAIL, process.env.ONBOARDING_TEST_PASSWORD);
  await page.getByLabel("WordPress site URL").fill("https://studio.example/blog");
  const setupUrl = page.url();
  const [popup, request] = await Promise.all([
    context.waitForEvent("page"),
    context.waitForEvent("request", r => r.url().startsWith("https://studio.example/blog/wp-admin/")),
    page.getByRole("button", {name: "Install Frontman", exact: true}).click(),
  ]);
  assert.equal(request.frame().page(), popup);
  await popup.close();
  await page.getByRole("heading", {name: "Finish connecting studio.example/blog"}).waitFor();
  assert.equal(page.url(), setupUrl);
  assert.equal(await page.locator("#checkout-plan").count(), 0);

  saveRequestedConnection();
  await page.getByRole("button", {name: "Continue to checkout"}).waitFor();
  assert.equal(page.url(), setupUrl);
  console.log("Installation checkpoint passed: WordPress opened in another tab; setup updated in place.");
} finally {
  await browser.close();
}
