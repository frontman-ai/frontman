/**
 * Vitest global setup — runs once before all e2e tests.
 *
 * 1. Creates + migrates the e2e database
 * 2. Seeds the test user + ChatGPT OAuth token
 * 3. Starts the Phoenix server (MIX_ENV=e2e)
 * 4. Starts the client Vite dev server (for serving the Frontman UI JS)
 * 5. Waits for both to be ready
 */

import { spawn, execSync, type ChildProcess } from "node:child_process";
import { resolve } from "node:path";
import { existsSync } from "node:fs";
import { databaseTask, SERVER_DIR, startPhoenix, waitForServer } from "./helpers/phoenix.js";

const ROOT = resolve(import.meta.dirname, "../..");
const CLIENT_DIR = resolve(ROOT, "libs/client");

const PHOENIX_PORT = 4002;
const CLIENT_PORT = 5173;

/** Resolve a CLI binary by walking up node_modules/.bin from startDir. */
function resolveBin(startDir: string, name: string): string {
  let dir = startDir;
  while (true) {
    const binPath = resolve(dir, "node_modules", ".bin", name);
    if (existsSync(binPath)) return binPath;
    const parent = resolve(dir, "..");
    if (parent === dir) break;
    dir = parent;
  }
  throw new Error(`Cannot find binary '${name}' starting from ${startDir}`);
}

const TRUTHY_ENV_VALUES = new Set(["1", "true", "yes", "on"]);
const FALSY_ENV_VALUES = new Set(["0", "false", "no", "off"]);

function parseEnvBoolean(name: string, defaultValue: boolean): boolean {
  const rawValue = process.env[name];

  if (!rawValue || rawValue.trim() === "") {
    return defaultValue;
  }

  const normalizedValue = rawValue.trim().toLowerCase();

  if (TRUTHY_ENV_VALUES.has(normalizedValue)) {
    return true;
  }

  if (FALSY_ENV_VALUES.has(normalizedValue)) {
    return false;
  }

  throw new Error(
    `[e2e] ${name} must be one of ${JSON.stringify([...TRUTHY_ENV_VALUES, ...FALSY_ENV_VALUES])}; got: ${JSON.stringify(rawValue)}`,
  );
}

const E2E_ENV = {
  ...process.env,
  MIX_ENV: "e2e",
  PHX_SERVER: parseEnvBoolean("PHX_SERVER", true) ? "true" : "false",
} satisfies NodeJS.ProcessEnv;

let stopPhoenix: ReturnType<typeof startPhoenix> | undefined;
let clientProc: ChildProcess | undefined;

export async function setup() {
  console.log("[e2e] Global setup starting…");

  for (const name of ["WORKOS_API_KEY", "WORKOS_CLIENT_ID"]) {
    const value = process.env[name]?.trim();
    if (!value || value.startsWith("op://")) {
      throw new Error(`[e2e] ${name} must be supplied as a resolved WorkOS development credential`);
    }
  }

  console.log("  [e2e] Creating and migrating e2e database…");
  databaseTask("create", E2E_ENV);
  databaseTask("migrate", E2E_ENV);

  console.log("  [e2e] Seeding test user…");
  execSync("mix run priv/repo/e2e_seeds.exs", {
    cwd: SERVER_DIR,
    env: E2E_ENV,
    stdio: "inherit",
  });

  console.log("  [e2e] Building Phoenix browser assets…");
  execSync("make assets-build", {
    cwd: SERVER_DIR,
    env: E2E_ENV,
    stdio: "inherit",
  });

  console.log("  [e2e] Starting Phoenix server on port", PHOENIX_PORT, "…");
  stopPhoenix = startPhoenix(E2E_ENV);

  console.log("  [e2e] Starting client Vite dev server on port", CLIENT_PORT, "…");
  const viteBin = resolveBin(CLIENT_DIR, "vite");
  clientProc = spawn(process.execPath, [viteBin, "--port", String(CLIENT_PORT), "--strictPort"], {
    cwd: CLIENT_DIR,
    env: { ...process.env, VITE_HEAP_APP_ID: "frontman-e2e-test" },
    stdio: "pipe",
  });
  clientProc.stdout?.on("data", (d: Buffer) => {
    const msg = d.toString();
    if (msg.includes("ready") || msg.includes("Local:") || msg.includes("Error")) {
      process.stdout.write(`  [client] ${msg}`);
    }
  });

  await Promise.all([
    waitForServer(`https://localhost:${PHOENIX_PORT}/users/log-in`, "Phoenix"),
    waitForServer(`http://localhost:${CLIENT_PORT}/src/Main.res.mjs`, "Client Vite"),
  ]);

  console.log("[e2e] Global setup complete.\n");
}

export async function teardown() {
  console.log("\n[e2e] Global teardown…");

  if (clientProc) {
    clientProc.kill("SIGTERM");
    console.log("  [e2e] Client Vite dev server stopped.");
  }

  if (stopPhoenix) {
    await stopPhoenix();
    console.log("  [e2e] Phoenix server stopped.");
  }

  console.log("[e2e] Teardown complete.");
}
