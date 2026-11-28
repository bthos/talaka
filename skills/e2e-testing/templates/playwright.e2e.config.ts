/**
 * E2E suite config — copied from the e2e-testing skill. Adjust the marked lines; keep the rest.
 *
 * Runs against the artifact that ships: a web app's production build behind its own preview server,
 * or (extensions, desktop) a test build made once in globalSetup. Not part of the unit runner:
 * exclude tests/e2e/** there, run this through `test:e2e`.
 */
import { defineConfig, devices } from '@playwright/test';

const PORT = 4173; // ADJUST: the preview server's port

export default defineConfig({
  testDir: './tests/e2e',
  testMatch: '**/*.spec.ts',
  // A cold browser (and an extension's service worker) can take tens of seconds on a scanned machine.
  timeout: 60_000,
  expect: { timeout: 10_000 },
  // No retries: a retry that passes hides a flake. Fix the cause instead.
  retries: 0,
  forbidOnly: !!process.env.CI,
  // ADJUST: raise only when specs share nothing (no persistent profile, no fixed port, no shared state).
  workers: 1,
  fullyParallel: false,
  reporter: [['list'], ['html', { open: 'never', outputFolder: 'playwright-report' }]],
  use: {
    baseURL: `http://127.0.0.1:${PORT}`,
    // Pinned so dates, times and number formats render the same on every machine.
    locale: 'en-GB',
    timezoneId: 'UTC',
    trace: 'retain-on-failure',
  },
  projects: [{ name: 'chromium', use: { ...devices['Desktop Chrome'] } }],

  // Web app: build for production, then serve that build. Never the dev server: the dev server is
  // not what ships, and the bug class this suite exists for lives in the build.
  // ADJUST: the project's own build and preview commands.
  webServer: {
    command: `npm run build && npm run preview -- --port ${PORT} --strictPort`,
    url: `http://127.0.0.1:${PORT}`,
    reuseExistingServer: !process.env.CI,
    timeout: 180_000,
  },

  // Extension or desktop app: delete webServer and baseURL above, and build the test artifact once
  // per run instead (same bundler options as production, fixture entry swapped in).
  // globalSetup: './tests/e2e/support/global-setup.ts',
});
