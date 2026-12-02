import { randomUUID } from "node:crypto";
import { createEmulator } from "@workos/emulate";
import { expect, it } from "vitest";
import { databaseTask, startPhoenix, waitForServer } from "./phoenix.js";

export type Signup = { origin: string; providerOrigin: string; email: string; code: () => Promise<string> };

export const signupTest = (seed: "none" | "email" | "Google" | "GitHub", liveSocial = false) => it.extend<{ signup: Signup }>({
  signup: async ({}, use) => {
    const id = randomUUID().replaceAll("-", "");
    const email = liveSocial ? process.env.E2E_STAGING_SOCIAL_EMAIL : `verified-${id}@example.test`;
    if (!email) throw new Error("Specify a fresh staging provider account in E2E_STAGING_SOCIAL_EMAIL");
    await using resources = new AsyncDisposableStack();
    const users = seed === "none" ? [] : seed === "email" ? [{ email, email_verified: false }]
      : [{ email, email_verified: true, oauth_provider: `${seed}OAuth` }];
    const emulator = liveSocial ? undefined : await createEmulator({ port: 0, seed: { users } });
    if (emulator) resources.defer(() => emulator.close());
    const providerOrigin = emulator?.url ?? "https://api.workos.com";
    const apiKey = emulator?.apiKey ?? process.env.WORKOS_API_KEY;
    if (liveSocial) {
      const lookup = new URL("/user_management/users", providerOrigin);
      lookup.searchParams.set("email", email);
      const response = await fetch(lookup, { headers: { Authorization: `Bearer ${apiKey}` } });
      if (!response.ok) throw new Error(`Staging user lookup returned ${response.status}`);
      expect((await response.json()).data, "This address must be new to staging WorkOS").toEqual([]);
    }
    const origin = "https://localhost:4003";
    const env = { ...process.env, MIX_ENV: "e2e", DB_NAME: `frontman_e2e_signup_${id}`,
      E2E_WORKOS_BASE_URL: providerOrigin, WORKOS_API_KEY: apiKey, WORKOS_CLIENT_ID: emulator ? "client_signup_e2e" : process.env.WORKOS_CLIENT_ID };
    databaseTask("create", env);
    resources.defer(() => databaseTask("drop", env));
    databaseTask("migrate", env);
    resources.defer(startPhoenix(env));
    await waitForServer(`${origin}/users/log-in`, "assistant signup Phoenix");
    await use({ origin, providerOrigin, email, code: async () => {
      if (!emulator) throw new Error("Only emulator tests may retrieve verification codes");
      const response = await fetch(`${emulator.url}/events?events=magic_auth.created`, {
        headers: { Authorization: `Bearer ${emulator.apiKey}` },
      });
      if (!response.ok) throw new Error(`Verification events returned ${response.status}`);
      const { data } = await response.json();
      const event = data.findLast(({ data }: { data: { email: string } }) => data.email === email);
      if (!event?.data.code) throw new Error("No verification code for the signup address");
      return event.data.code;
    } });
  },
});
