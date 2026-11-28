/**
 * Shared fixtures for a web app's E2E suite — copied from the e2e-testing skill.
 * Every spec imports `test` and `expect` from here, never from @playwright/test.
 *
 *  - Sealed network: any request to a host outside ALLOWED_HOSTS is aborted, so no test can reach a
 *    real server, even through a URL nobody mocked. Mocked HTTP (MSW in the app, or page.route in a
 *    spec) is served before it gets here.
 *  - Silent errors fail the test: every console error and uncaught page error in any page of the
 *    context is collected, and the test fails on teardown if there is one. CSP violations and
 *    unhandled rejections only ever show up there.
 */
import { test as base, expect, type Page } from '@playwright/test';

// ADJUST: the hosts the app under test is served from. Nothing else is reachable.
const ALLOWED_HOSTS: Record<string, true> = { '127.0.0.1': true, localhost: true, '[::1]': true };

export const test = base.extend<{ pageErrors: string[] }>({
  context: async ({ context }, use) => {
    await context.route('**/*', (route) => {
      const { protocol, hostname } = new URL(route.request().url());
      if (protocol === 'data:' || protocol === 'blob:' || ALLOWED_HOSTS[hostname]) return route.fallback();
      return route.abort('blockedbyclient');
    });
    await use(context);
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
