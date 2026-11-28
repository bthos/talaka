/**
 * The harness tests itself — copied from the e2e-testing skill. If either test here goes red, every
 * other green result in the suite is suspect: a test could be talking to a real server, or swallowing
 * page errors.
 *
 * ADJUST: import from './support/extension.fixture' for an extension suite.
 */
import { test, expect } from './support/fixtures';

test('harness: no test can reach a real host', async ({ page }) => {
  await expect(page.goto('https://example.com/')).rejects.toThrow();
});

test.fail('harness: a page that throws fails its test', async ({ page }) => {
  const thrown = page.waitForEvent('pageerror');
  await page.setContent('<script>setTimeout(() => { throw new Error("harness self-test"); }, 0)</script>');
  await thrown;
  // The shared error guard must fail this test on teardown; test.fail() turns that into a pass.
});
