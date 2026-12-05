// @ts-check
const { test, expect } = require('@playwright/test')

/** PHP notices/warnings/fatals printed into the page (display_errors on, or a broken template). */
const PHP_ERROR = /<b>(Fatal error|Warning|Notice|Deprecated|Parse error)<\/b>:|\bPHP (Fatal error|Warning|Notice|Deprecated):|There has been a critical error on this website/

/** Skip reason used when Cloudflare challenges the test runner instead of serving the site. */
const CLOUDFLARE_CHALLENGE_SKIP = 'Cloudflare challenged the test runner (cf-mitigated: challenge), so the site was never reached. Not a site bug: allow the runner with E2E_BYPASS_TOKEN and a WAF rule.'

/** Response headers that show who answered (Cloudflare or the origin), for failure messages. */
const DIAGNOSTIC_HEADERS = ['server', 'cf-ray', 'cf-mitigated', 'cf-cache-status', 'x-proxy-error']
/** How much of a response body to include in a failure message. */
const BODY_EXCERPT_LENGTH = 300
/** Responses with a status at or above this count as failed. */
const FIRST_ERROR_STATUS = 400
const HTTP_OK = 200

/** Default theme "chrome" every page must render: a header and the main content area. */
const DEFAULT_CHROME = { header: 'header', main: 'main' }
/** Default breadcrumb trail selector (Hybrid Core / Breadcrumb Trail). */
const DEFAULT_BREADCRUMBS = '.breadcrumb-trail'

/**
 * Was this response a Cloudflare challenge (Bot Fight Mode, a WAF challenge rule, ...)?
 * @param {import('@playwright/test').Response | import('@playwright/test').APIResponse | null} response
 */
function isCloudflareChallenge (response) {
  return !!response && response.headers()['cf-mitigated'] === 'challenge'
}

/**
 * Skip the current test (with the reason in the report) when Cloudflare challenged the request, instead of
 * failing it: the challenge says nothing about whether the site works.
 * @param {import('@playwright/test').Response | import('@playwright/test').APIResponse | null} response
 */
function skipIfCloudflareChallenge (response) {
  if (isCloudflareChallenge(response)) {
    test.info().annotations.push({ type: 'cloudflare-challenge', description: response?.url() ?? '' })
    test.skip(true, CLOUDFLARE_CHALLENGE_SKIP)
  }
}

/**
 * Collect uncaught JavaScript errors on a page. (Failed resource loads, such as blocked analytics, aren't page
 * errors, so they don't count.)
 * @param {import('@playwright/test').Page} page
 * @returns {Error[]}
 */
function trackPageErrors (page) {
  /** @type {Error[]} */
  const errors = []
  page.on('pageerror', (error) => errors.push(error))
  return errors
}

/**
 * Collect same-origin responses with a 4xx/5xx status (e.g. a blocked admin-ajax.php call).
 * @param {import('@playwright/test').Page} page
 * @returns {string[]}
 */
function trackFailedResponses (page) {
  /** @type {string[]} */
  const failed = []
  page.on('response', (response) => {
    const url = new URL(response.url())
    if (response.status() >= FIRST_ERROR_STATUS && url.origin === new URL(page.url() || response.url()).origin) {
      const headers = response.headers()
      failed.push(`${response.status()} ${url.pathname}${url.search} [server: ${headers.server ?? '?'}, cf-mitigated: ${headers['cf-mitigated'] ?? '-'}]`)
    }
  })
  return failed
}

/**
 * Describe a response for a failure message: status, the headers that show who answered, and the start of the body.
 * @param {import('@playwright/test').Response | import('@playwright/test').APIResponse} response
 */
async function describeResponse (response) {
  const headers = response.headers()
  let body = ''
  try {
    body = (await response.text()).replace(/\s+/g, ' ').slice(0, BODY_EXCERPT_LENGTH)
  } catch {
    body = '(no body)'
  }
  const who = DIAGNOSTIC_HEADERS
    .filter((name) => headers[name])
    .map((name) => `${name}: ${headers[name]}`)
    .join(', ')
  const hint = isCloudflareChallenge(response) ? `${CLOUDFLARE_CHALLENGE_SKIP} ` : ''
  return `${hint}HTTP ${response.status()} for ${response.url()} [${who}] ${body}`
}

/**
 * Assert a response's status, with `describeResponse()` in the failure message. Skips the test when Cloudflare
 * challenged the request.
 * @param {import('@playwright/test').Response | import('@playwright/test').APIResponse | null} response
 * @param {number} status
 */
async function expectStatus (response, status) {
  expect(response, 'no response').not.toBeNull()
  skipIfCloudflareChallenge(response)
  const actual = /** @type {NonNullable<typeof response>} */ (response).status()
  if (actual !== status) {
    expect(actual, await describeResponse(/** @type {NonNullable<typeof response>} */ (response))).toBe(status)
  }
}

/**
 * Helpers bound to a site's theme.
 * @param {{ chrome?: { header?: string, main?: string }, breadcrumbs?: string }} [site]
 *   `chrome`: selectors every page must render (default `header` and `main`); `breadcrumbs`: the breadcrumb
 *   trail (default `.breadcrumb-trail`).
 */
function createHelpers ({ chrome = {}, breadcrumbs: breadcrumbsSelector = DEFAULT_BREADCRUMBS } = {}) {
  const { header, main } = { ...DEFAULT_CHROME, ...chrome }

  /**
   * Open a path and check the basics every page should pass: expected HTTP status, no PHP error output, the
   * site chrome rendered, and no uncaught JS errors once loaded.
   * @param {import('@playwright/test').Page} page
   * @param {string} path
   * @param {{ status?: number }} [options]
   */
  async function visit (page, path, { status = HTTP_OK } = {}) {
    const errors = trackPageErrors(page)
    const response = await page.goto(path, { waitUntil: 'domcontentloaded' })
    expect(response, `no response for ${path}`).not.toBeNull()
    await expectStatus(response, status)

    const html = await page.content()
    expect(html, `PHP error output on ${path}`).not.toMatch(PHP_ERROR)
    await expect(page.locator(header).first()).toBeVisible()
    await expect(page.locator(main).first()).toBeAttached()

    await page.waitForLoadState('load')
    expect(errors.map(String), `uncaught JS errors on ${path}`).toEqual([])
    return response
  }

  /**
   * The breadcrumb trail.
   * @param {import('@playwright/test').Page} page
   */
  function breadcrumbs (page) {
    return page.locator(breadcrumbsSelector).first()
  }

  return { visit, breadcrumbs, chrome: { header, main } }
}

module.exports = {
  createHelpers,
  expectStatus,
  describeResponse,
  trackPageErrors,
  trackFailedResponses,
  isCloudflareChallenge,
  skipIfCloudflareChallenge,
  PHP_ERROR,
  CLOUDFLARE_CHALLENGE_SKIP,
  DEFAULT_CHROME,
  DEFAULT_BREADCRUMBS
}
