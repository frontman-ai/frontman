import { randomUUID } from "node:crypto";
import { createEmulator } from "@workos/emulate";
import { it } from "vitest";
import { databaseTask, startPhoenix, waitForServer } from "./phoenix.js";

export type Signup = { origin: string; providerOrigin: string; email: string; code: () => Promise<string> };

export const signupTest = (seed: "none" | "email" | "Google" | "GitHub") => it.extend<{ signup: Signup }>({
  signup: async ({}, use) => {
    const id = randomUUID().replaceAll("-", "");
    const email = `verified-${id}@example.test`;
    await using resources = new AsyncDisposableStack();
    const users = seed === "none" ? [] : seed === "email" ? [{ email, email_verified: false }]
      : [{ email, email_verified: true, oauth_provider: `${seed}OAuth` }];
    const emulator = await createEmulator({ port: 0, seed: { users } });
    resources.defer(() => emulator.close());
    const origin = "https://localhost:4003";
    const env = { ...process.env, MIX_ENV: "e2e", DB_NAME: `frontman_e2e_signup_${id}`,
      E2E_WORKOS_BASE_URL: emulator.url, WORKOS_API_KEY: emulator.apiKey, WORKOS_CLIENT_ID: "client_signup_e2e" };
    databaseTask("create", env);
    resources.defer(() => databaseTask("drop", env));
    databaseTask("migrate", env);
    resources.defer(startPhoenix(env));
    await waitForServer(`${origin}/users/log-in`, "assistant signup Phoenix");
    await use({ origin, providerOrigin: emulator.url, email, code: async () => {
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
