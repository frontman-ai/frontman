import { randomUUID } from "node:crypto";
import { chromium } from "playwright";
import { expect } from "vitest";
import { signupTest, type Signup } from "../helpers/assistant-signup.js";

signupTest("email")("a user who changes the signup address can resend a code and resume assistant setup", { retry: 0 }, async ({ signup }) => {
  await verifySignup(signup, { changeAddress: true });
});

signupTest("none")("a user unknown to both Frontman and WorkOS can sign up from assistant setup", { retry: 0 }, async ({ signup }) => {
  await verifySignup(signup);
});

async function verifySignup(signup: Signup, { changeAddress = false } = {}) {
  const browser = await chromium.launch();
  try {
    const page = await browser.newPage();
    await page.goto(`${signup.origin}/auth/mcp/workos?external_auth_id=${randomUUID()}`);
    await page.locator("#assistant-requirements").waitFor();
    if (changeAddress) {
      await page.getByLabel("Email address").fill(`typo-${signup.email}`);
      await page.getByRole("button", { name: "Continue with email" }).click();
      await page.getByRole("button", { name: "Use a different email" }).click();
      await page.locator("#assistant-requirements").waitFor();
    }
    await page.getByLabel("Email address").fill(signup.email.toUpperCase());
    await page.getByRole("button", { name: "Continue with email" }).click();

    const code = page.locator('input[autocomplete="one-time-code"]');
    await code.waitFor();
    expect(await page.locator('input[type="password"]').count()).toBe(0);
    expect(await page.locator("main").textContent()).toContain(signup.email);
    if (changeAddress) {
      await page.getByRole("button", { name: "Resend code" }).click();
      await code.waitFor();
    }
    const issued = await signup.code();
    const verify = page.getByRole("button", { name: /verify and sign in/i });
    await code.fill(issued === "000000" ? "000001" : "000000");
    await verify.click();
    await code.waitFor();
    await code.fill(issued);
    await verify.click();

    await page.waitForURL(`${signup.origin}/auth/mcp/workos/pending?ref=*`);
    const ref = new URL(page.url()).searchParams.get("ref");
    expect(ref).toBeTruthy();
    expect(await page.locator('#connect-switch-account input[name="ref"]').inputValue()).toBe(ref);
    expect(await page.locator("#connect-account").textContent()).toBe(signup.email);
    await page.getByRole("heading", { name: "Connect your WordPress site" }).waitFor();
  } finally {
    await browser.close();
  }
}
