// @ts-check
const { defineConfig, devices } = require('@playwright/test')

/** Environment variable with the site under test (overrides `baseURL`). */
const BASE_URL_ENV = 'BASE_URL'
/** Environment variable with a token sent on every request, so a WAF rule can let the CI runner through. */
const BYPASS_TOKEN_ENV = 'E2E_BYPASS_TOKEN'
/** Header that carries the bypass token. */
const BYPASS_TOKEN_HEADER = 'x-e2e-token'
/** Tests tagged with this in their title only run in the desktop project. */
const DESKTOP_ONLY_TAG = /@desktop-only/

const TEST_TIMEOUT_MS = 30_000
const EXPECT_TIMEOUT_MS = 10_000
const CI_RETRIES = 1
const CI_WORKERS = 2
const DESKTOP_VIEWPORT = { width: 1280, height: 900 }

/**
 * A Playwright config for testing a live WordPress site.
 * - `BASE_URL` (env) picks the site under test; `baseURL` is the default (production, usually).
 * - `E2E_BYPASS_TOKEN` (env), when set, is sent as an `x-e2e-token` header on every request.
 * - Two projects: desktop Chromium (1280×900) and mobile Chromium (Pixel 7). Tests with `@desktop-only` in
 *   their title skip the mobile project.
 * - In CI: one retry, two workers, `forbidOnly`, and list + HTML + GitHub reporters.
 * @param {{ baseURL: string, testDir?: string, overrides?: import('@playwright/test').PlaywrightTestConfig }} options
 *   `overrides` is merged over the result (shallowly) for anything else.
 * @returns {import('@playwright/test').PlaywrightTestConfig}
 */
function createConfig ({ baseURL, testDir = './specs', overrides = {} }) {
  const isCI = !!process.env.CI
  const token = process.env[BYPASS_TOKEN_ENV]

  return defineConfig({
    testDir,
    timeout: TEST_TIMEOUT_MS,
    expect: { timeout: EXPECT_TIMEOUT_MS },
    fullyParallel: true,
    forbidOnly: isCI,
    retries: isCI ? CI_RETRIES : 0,
    workers: isCI ? CI_WORKERS : undefined,
    reporter: isCI ? [['list'], ['html', { open: 'never' }], ['github']] : [['list'], ['html', { open: 'never' }]],
    use: {
      baseURL: (process.env[BASE_URL_ENV] || baseURL).replace(/\/$/, ''),
      extraHTTPHeaders: token ? { [BYPASS_TOKEN_HEADER]: token } : {},
      trace: 'retain-on-failure',
      screenshot: 'only-on-failure'
    },
    projects: [
      { name: 'desktop-chromium', use: { ...devices['Desktop Chrome'], viewport: DESKTOP_VIEWPORT } },
      { name: 'mobile-chromium', use: { ...devices['Pixel 7'] }, grepInvert: DESKTOP_ONLY_TAG }
    ],
    ...overrides
  })
}

module.exports = { createConfig, BASE_URL_ENV, BYPASS_TOKEN_ENV, BYPASS_TOKEN_HEADER, DESKTOP_ONLY_TAG }
