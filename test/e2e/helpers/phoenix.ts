import { execFileSync, spawn } from "node:child_process";
import { once } from "node:events";
import { resolve } from "node:path";

export const SERVER_DIR = resolve(import.meta.dirname, "../../../apps/frontman_server");

export async function waitForServer(url: string, label: string) {
  const deadline = Date.now() + 60_000;
  while (Date.now() < deadline) {
    const res = await fetch(url).catch(() => null);
    if (res && (res.ok || res.status === 302 || res.status === 404)) return;
    await new Promise((resolve) => setTimeout(resolve, 500));
  }
  throw new Error(`${label} did not become ready at ${url}`);
}

export function databaseTask(task: "create" | "migrate" | "drop", env: NodeJS.ProcessEnv) {
  execFileSync("mix", [`ecto.${task}`, "--quiet"], { cwd: SERVER_DIR, env, stdio: "inherit" });
}

export function startPhoenix(env: NodeJS.ProcessEnv) {
  const server = spawn("mix", ["phx.server"], { cwd: SERVER_DIR, env, stdio: ["ignore", "pipe", "pipe"] });
  server.stdout.on("data", (chunk: Buffer) => {
    if (/Running|Access|error/i.test(chunk.toString())) process.stdout.write(chunk);
  });
  server.stderr.on("data", (chunk: Buffer) => {
    if (/error/i.test(chunk.toString())) process.stderr.write(chunk);
  });
  const stopped = once(server, "exit");
  return async () => { server.kill(); await stopped; };
}
