import { execFileSync } from "node:child_process";
import { randomUUID } from "node:crypto";
import { resolve } from "node:path";
import { chromium } from "playwright";
import { expect, it } from "vitest";

it("verified email signup resumes the original assistant request", { retry: 0 }, async () => {
  const { E2E_WORKOS_BASE_URL: emulator, E2E_WORKOS_EMAIL: email, E2E_WORKOS_PASSWORD: password } = process.env;
  if (!emulator || !email || !password) throw new Error("Run with make e2e-verified-email");
  const origin = "https://localhost:4002";
  const browser = await chromium.launch();
  try {
    const page = await browser.newPage();
    await page.goto(`${origin}/auth/mcp/workos?external_auth_id=${randomUUID()}`);
    await page.locator("#assistant-requirements").waitFor();
    await page.getByLabel("Email address").fill(email);
    await page.getByRole("button", { name: "Continue with email" }).click();

    await page.waitForURL(`${emulator}/user_management/authorize?**`);
    expect(await page.locator('input[type="email"]').inputValue()).toBe(email);
    await page.getByRole("button", { name: "Continue", exact: true }).click();
    await page.locator('input[type="password"]').fill(password);
    await page.getByRole("button", { name: "Continue", exact: true }).click();
    const code = page.locator('input[autocomplete="one-time-code"]');
    await code.waitFor();

    const events = await page.request.get(`${emulator}/events?events=email_verification.created`, {
      headers: { Authorization: `Bearer ${process.env.WORKOS_API_KEY}` },
    });
    expect(events.status()).toBe(200);
    const { data }: { data: { data: { email: string; user_id: string; code: string } }[] } = await events.json();
    const verification = data.find((event) => event.data.email === email)?.data;
    if (!verification) throw new Error("No verification event for the new user");
    await code.fill(verification.code);
    await page.getByRole("button", { name: "Continue", exact: true }).click();

    await page.waitForURL(`${origin}/auth/mcp/workos/pending?ref=*`);
    const ref = new URL(page.url()).searchParams.get("ref");
    expect(ref).toBeTruthy();
    expect(await page.locator('#connect-switch-account input[name="ref"]').inputValue()).toBe(ref);
    expect(await page.locator("#connect-account").textContent()).toBe(email);
    await page.getByRole("heading", { name: "Connect your WordPress site" }).waitFor();

    execFileSync("mix", ["run", "--no-start", "-e", `
      alias FrontmanServer.{Accounts, Repo}
      {:ok, _} = Application.ensure_all_started(:ecto_sql)
      {:ok, _} = Application.ensure_all_started(:postgrex)
      {:ok, _} = Repo.start_link()
      provider_id = System.fetch_env!("E2E_VERIFIED_PROVIDER_ID")
      [user] = Repo.all_by(Accounts.User, email: System.fetch_env!("E2E_WORKOS_EMAIL"))
      true = not is_nil(user.confirmed_at)
      [%{provider: "email", provider_id: ^provider_id}] = Accounts.WorkOS.list_identities(user)
      Repo.delete!(user)
    `], {
      cwd: resolve(import.meta.dirname, "../../../apps/frontman_server"),
      env: { ...process.env, MIX_ENV: "e2e", E2E_VERIFIED_PROVIDER_ID: verification.user_id },
    });
  } finally {
    await browser.close();
  }
});
