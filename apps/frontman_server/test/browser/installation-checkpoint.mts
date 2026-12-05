import assert from "node:assert/strict";
import {execFileSync} from "node:child_process";
import {dirname} from "node:path";
import {chromium} from "playwright";
import {signInFixture} from "./fixture-auth.mjs";

// The boundary under test starts at a persisted connection, not WordPress installation.
const base = new URL(process.argv[2]);
assert.equal(base.hostname, "127.0.0.1");
assert.equal(process.env.MIX_ENV, "test");
const suffix = process.env.MIX_TEST_DB_SUFFIX!;
assert.match(suffix, /^_onboarding_browser_[0-9a-f]{16}$/);

function saveConnection(installation: "other" | "blog") {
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
    catalog = "https://studio.example/${installation}/wp-json/frontman/v1/tools"
    Repo.insert!(%FrontmanServer.WordPress.Connection{
      user_id: System.fetch_env!("ONBOARDING_USER_ID"), catalog_url: catalog,
      call_url: catalog <> "/call", username: "browser-fixture",
      password: Base.url_encode64(:crypto.strong_rand_bytes(32))})
  `], {timeout: 30_000});
}

// Exercise the real dashboard redirect without making an outbound request to a WordPress site.
const browser = await chromium.launch({args: ["--host-resolver-rules=MAP studio.example ~NOTFOUND"]});
const recording = process.env.ONBOARDING_CHECKPOINT_VIDEO;
try {
  const context = await browser.newContext({
    viewport: {width: 1100, height: 900},
    recordVideo: recording ? {dir: dirname(recording)} : undefined,
  });
  const page = await context.newPage();
  await page.goto(new URL("/auth/mcp/workos?external_auth_id=installation-checkpoint", base).href);
  await signInFixture(page, base, process.env.ONBOARDING_TEST_EMAIL, process.env.ONBOARDING_TEST_PASSWORD);
  await page.getByLabel("WordPress site URL").fill("https://studio.example/blog");
  assert.equal(await page.locator("#connect-site-launch").evaluate((form: HTMLFormElement) => form.checkValidity()), true);
  const [popup] = await Promise.all([
    page.context().waitForEvent("page"),
    page.context().waitForEvent("request", r => r.url().startsWith("https://studio.example/blog/wp-admin/")),
    page.getByRole("button", {name: "Install Frontman", exact: true}).click(),
  ]);
  // A different tab can have the same login and site, but cannot take over the launched tab's approval.
  const unrelated = await context.newPage();
  const resume = new URL("/wordpress/connect/resume", base);
  resume.searchParams.set("site", "https://studio.example/blog");
  resume.searchParams.set("challenge", "a".repeat(43));
  await unrelated.goto(resume.href);
  await unrelated.getByRole("link", {name: "Go to Frontman setup"}).waitFor();
  assert.equal(await unrelated.locator("#wordpress-resume input[name=marker]").inputValue(), "");
  await unrelated.close();
  await popup.close();
  await page.getByRole("heading", {name: "Finish connecting studio.example/blog"}).waitFor();
  assert.equal(await page.locator("#checkout-plan").count(), 0);

  saveConnection("other");
  const response = await page.waitForResponse(r => r.url().includes("/wordpress/connect/status"));
  const {revision} = await response.json();
  assert.equal(revision, await page.locator("#hosted-setup").getAttribute("data-setup-revision"));
  assert.equal(await page.locator("#checkout-plan").count(), 0);

  saveConnection("blog");
  await page.getByText("studio.example/blog is connected.", {exact: true}).waitFor();
  await page.getByRole("button", {name: "Continue to checkout"}).waitFor();
  const video = page.video();
  if (recording) await page.screenshot({path: `${recording}.png`});
  await context.close();
  if (recording && video) await video.saveAs(recording);
  console.log("Installation checkpoint passed: close → waiting; sibling site → waiting; requested site → checkout offered.");
} finally {
  await browser.close();
}
