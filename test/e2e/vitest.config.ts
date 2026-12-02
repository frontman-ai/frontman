import { defineConfig } from "vitest/config";

export default defineConfig({
  test: {
    testTimeout: 180_000,
    hookTimeout: 120_000,

    retry: 1,

    pool: "forks",
    poolOptions: {
      forks: { singleFork: true },
    },
    fileParallelism: false,
    sequence: { concurrent: false },

    include: process.env.E2E_WORKOS_BASE_URL
      ? ["tests/verified-email.test.ts"]
      : ["tests/**/*.test.ts"],
    exclude: process.env.E2E_WORKOS_BASE_URL ? [] : ["tests/verified-email.test.ts"],

    globalSetup: ["./global-setup.ts"],
  },
});
