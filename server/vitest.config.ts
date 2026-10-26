import { defineConfig } from "vitest/config";

// Each test file starts its own embedded Postgres. On a slower laptop the first start can
// take 10+ seconds, so give hooks and tests more room than the 10 s default.
export default defineConfig({
  test: {
    hookTimeout: 60_000,
    testTimeout: 60_000,
  },
});
