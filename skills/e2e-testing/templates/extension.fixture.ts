/**
 * Shared fixtures for a Chromium (MV3) extension's E2E suite — copied from the e2e-testing skill.
 * Every spec imports `test` and `expect` from here, never from @playwright/test.
 *
 *  - Loads the unpacked TEST build (fixture background entry, built once in globalSetup) into a
 *    persistent context on Playwright's bundled Chromium. Branded Chrome and Edge refuse side-loaded
 *    extensions under automation; headless works on the bundled build.
 *  - Sealed network at DNS: no host resolves, so nothing — page, service worker or chrome.* API —
 *    reaches a real server. page.route / context.route cannot see chrome.* calls.
 *  - The extension id comes from the service worker URL; never hard-code it.
 *  - Silent errors fail the test (console errors and uncaught page errors in any page).
 *
 * If the service worker never appears, the extension most likely failed to load (a missing file the
 * manifest declares, such as an icon). Load the build by hand in chrome://extensions and read the
 * error before suspecting headless mode.
 */
import path from 'node:path';
import { test as base, chromium, expect, type BrowserContext, type Page, type Worker } from '@playwright/test';
import { setTimeout as sleep } from 'node:timers/promises';

// ADJUST: the test build's directory. Relative paths resolve from where `playwright test` runs.
export const EXTENSION_DIR = path.resolve(process.env.E2E_EXTENSION_DIR ?? 'dist-e2e');

export async function launchExtension(viewport = { width: 1280, height: 820 }): Promise<BrowserContext> {
  return chromium.launchPersistentContext('', {
    channel: 'chromium',
    headless: true,
    args: [
      `--disable-extensions-except=${EXTENSION_DIR}`,
      `--load-extension=${EXTENSION_DIR}`,
      '--host-resolver-rules=MAP * ~NOTFOUND',
    ],
    locale: 'en-GB',
    timezoneId: 'UTC',
    viewport,
  });
}

/** A persistent Chromium can hang on close; stop waiting after 20 s so teardown never stalls the suite. */
export function closeExtension(context: BrowserContext): Promise<void> {
  return Promise.race([context.close().catch(() => {}), sleep(20_000)]);
}

export const test = base.extend<{
  serviceWorker: Worker;
  extensionId: string;
  pageErrors: string[];
}>({
  // eslint-disable-next-line no-empty-pattern
  context: async ({}, use) => {
    const context = await launchExtension();
    await use(context);
    await closeExtension(context);
  },

  serviceWorker: async ({ context }, use) => {
    let [worker] = context.serviceWorkers();
    if (!worker) worker = await context.waitForEvent('serviceworker', { timeout: 15_000 });
    await use(worker);
  },

  extensionId: async ({ serviceWorker }, use) => {
    await use(new URL(serviceWorker.url()).host);
  },

  pageErrors: [
    async ({ context }, use) => {
      const errors: string[] = [];
      const watch = (page: Page) => {
        page.on('console', (msg) => {
          // The location names the resource: a sealed request logs only "net::ERR_…", not its URL.
          if (msg.type() === 'error') errors.push(`console.error: ${msg.text()} (${msg.location().url || page.url()})`);
        });
        page.on('pageerror', (err) => errors.push(`pageerror: ${err.message}`));
      };
      context.pages().forEach(watch);
      context.on('page', watch);
      await use(errors);
      // A spec that expects an error asserts on it, then removes it: pageErrors.splice(i, 1).
      expect(errors, errors.join('\n')).toEqual([]);
    },
    { auto: true },
  ],
});

export { expect };
