import { randomUUID } from "node:crypto";
import { chromium } from "playwright";
import { expect } from "vitest";
import { signupTest } from "../helpers/assistant-signup.js";

for (const provider of ["Google", "GitHub"] as const) {
  signupTest(provider)(`a ${provider} identity new to Frontman can resume assistant setup`, { retry: 0 }, async ({ signup }) => {
    const browser = await chromium.launch();
    try {
      const page = await browser.newPage();
      await page.goto(`${signup.origin}/auth/mcp/workos?external_auth_id=${randomUUID()}`);
      await page.locator("#assistant-requirements").waitFor();
      const [request] = await Promise.all([
        page.waitForRequest(`${signup.providerOrigin}/user_management/authorize?*`),
        page.getByRole("button", { name: `Continue with ${provider}`, exact: true }).click(),
      ]);
      const params = new URL(request.url()).searchParams;
      expect(params.get("provider")).toBe(`${provider}OAuth`);
      expect(params.has("login_hint")).toBe(false);
      await page.waitForURL(`${signup.origin}/auth/mcp/workos/pending?ref=*`);
      await page.getByRole("heading", { name: "Connect your WordPress site" }).waitFor();
      expect(await page.locator("#connect-account").textContent()).toBe(signup.email);
      await page.goto(`${signup.origin}/users/settings`);
      expect(await page.getByRole("link", { name: "Disconnect" }).getAttribute("href"))
        .toBe(`/auth/${provider.toLowerCase()}/unlink`);
    } finally {
      await browser.close();
    }
  });
}
