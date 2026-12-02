import { randomUUID } from "node:crypto";
import { chromium } from "playwright";
import { expect } from "vitest";
import { verifiedEmailTest } from "../helpers/verified-email.js";

verifiedEmailTest("verified email signup resumes assistant setup", { retry: 0 }, async ({ signup }) => {
  const browser = await chromium.launch();
  try {
    const page = await browser.newPage();
    await page.goto(`${signup.origin}/auth/mcp/workos?external_auth_id=${randomUUID()}`);
    await page.locator("#assistant-requirements").waitFor();
    await page.getByLabel("Email address").fill(signup.email);
    await page.getByRole("button", { name: "Continue with email" }).click();

    expect(await page.locator('input[type="email"]').inputValue()).toBe(signup.email);
    await page.getByRole("button", { name: "Continue", exact: true }).click();
    await page.locator('input[type="password"]').fill(signup.password);
    await page.getByRole("button", { name: "Continue", exact: true }).click();
    const code = page.locator('input[autocomplete="one-time-code"]');
    await code.waitFor();
    await code.fill(await signup.code());
    await page.getByRole("button", { name: "Continue", exact: true }).click();

    await page.waitForURL(`${signup.origin}/auth/mcp/workos/pending?ref=*`);
    const ref = new URL(page.url()).searchParams.get("ref");
    expect(ref).toBeTruthy();
    expect(await page.locator('#connect-switch-account input[name="ref"]').inputValue()).toBe(ref);
    expect(await page.locator("#connect-account").textContent()).toBe(signup.email);
    await page.getByRole("heading", { name: "Connect your WordPress site" }).waitFor();
  } finally {
    await browser.close();
  }
});
