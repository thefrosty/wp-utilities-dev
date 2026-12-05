// @ts-check
const { expect } = require('@playwright/test')
const fixtures = require('./fixtures')
const { createHelpers, expectStatus } = require('./helpers')

/** Path used to request a page that doesn't exist. */
const NOT_FOUND_PATH = '/this-page-does-not-exist-e2e/'
const HTTP_NOT_FOUND = 404
const HTTP_OK = 200
/** How long to keep listening after `load` for late analytics beacons (Koko, gtag, Cloudflare). */
const BEACON_GRACE_MS = 2_000

/**
 * @typedef {object} SuiteOptions
 * @property {import('@playwright/test').TestType<any, any>} [test] Defaults to `test` from ./fixtures (analytics blocked).
 * @property {ReturnType<typeof createHelpers>} [helpers] Defaults to `createHelpers()`.
 */

/**
 * @typedef {object} PageCase
 * @property {string} path
 * @property {RegExp | string} title Expected `<title>`.
 * @property {string} [bodyClass] A class the `<body>` must have (the template, e.g. `home`, `archive-post`).
 * @property {RegExp | string} [heading] A heading inside the main content area.
 * @property {RegExp | string} [crumbs] Expected breadcrumb trail text.
 * @property {number} [status] Expected HTTP status (default 200).
 */

/**
 * One test per page: status, `<title>`, body class, heading and breadcrumbs, plus `visit()`'s checks (no PHP
 * errors, chrome rendered, no uncaught JS errors).
 * @param {PageCase[]} pages
 * @param {SuiteOptions} [options]
 */
function definePageTests (pages, { test = fixtures.test, helpers = createHelpers() } = {}) {
  for (const { path, title, bodyClass, heading, crumbs, status = HTTP_OK } of pages) {
    test(`renders ${path}`, async ({ page }) => {
      await helpers.visit(page, path, { status })
      await expect(page).toHaveTitle(title)
      if (bodyClass) {
        await expect(page.locator('body')).toHaveClass(new RegExp(`(^|\\s)${bodyClass}(\\s|$)`))
      }
      if (heading) {
        await expect(page.locator(helpers.chrome.main).first().getByRole('heading').filter({ hasText: heading }).first()).toBeVisible()
      }
      if (crumbs) {
        await expect(helpers.breadcrumbs(page)).toHaveText(crumbs)
      }
    })
  }
}

/**
 * Unknown URLs return the 404 template.
 * @param {SuiteOptions & { title?: RegExp | string, bodyClass?: string, searchForm?: string }} [options]
 *   `searchForm`: a selector the 404 template must contain (e.g. `form.search-form`).
 */
function defineNotFoundTest ({ test = fixtures.test, helpers = createHelpers(), title, bodyClass = 'error404', searchForm } = {}) {
  test('unknown URLs return the 404 template', async ({ page }) => {
    await helpers.visit(page, NOT_FOUND_PATH, { status: HTTP_NOT_FOUND })
    if (title) {
      await expect(page).toHaveTitle(title)
    }
    await expect(page.locator('body')).toHaveClass(new RegExp(`(^|\\s)${bodyClass}(\\s|$)`))
    if (searchForm) {
      await expect(page.locator(searchForm).first()).toBeAttached()
    }
  })
}

/**
 * No analytics request reaches its server, and (since the page does load trackers) at least one was blocked,
 * so a silently moved tracker fails the test instead of slipping through.
 * @param {SuiteOptions & { path?: string, hosts?: string[], koko?: boolean, expectBlocked?: boolean }} [options]
 *   `hosts`/`koko` must match the blocking in `test` (see `createTest()`); `expectBlocked: false` for sites with no trackers.
 */
function defineAnalyticsTest ({ test = fixtures.test, helpers = createHelpers(), path = '/', hosts = fixtures.ANALYTICS_HOSTS, koko = true, expectBlocked = true } = {}) {
  test('no analytics request leaves the browser', async ({ page }) => {
    const isAnalytics = (/** @type {import('@playwright/test').Request} */ request) =>
      fixtures.isAnalyticsHost(new URL(request.url()), hosts) || (koko && fixtures.isKokoCollect(request))
    /** @type {string[]} */
    const sent = []
    /** @type {string[]} */
    const blocked = []
    page.on('requestfinished', (request) => { if (isAnalytics(request)) sent.push(`${request.method()} ${request.url()}`) })
    page.on('requestfailed', (request) => { if (isAnalytics(request)) blocked.push(`${request.method()} ${request.url()}`) })

    await helpers.visit(page, path)
    // Not 'networkidle': embeds such as Stripe keep the network busy.
    await page.waitForTimeout(BEACON_GRACE_MS)

    expect(sent, 'analytics requests that reached their server').toEqual([])
    if (expectBlocked) {
      expect(blocked.length, 'no analytics requests were seen at all: has the tracking setup changed?').toBeGreaterThan(0)
    }
  })
}

/**
 * The RSS feed and the core sitemap index respond with the right content.
 * @param {SuiteOptions & { feed?: string | false, sitemap?: string | false }} [options] `false` skips one.
 */
function defineFeedAndSitemapTests ({ test = fixtures.test, feed = '/feed/', sitemap = '/wp-sitemap.xml' } = {}) {
  test('feed and sitemap @desktop-only', async ({ request }) => {
    if (feed) {
      const response = await request.get(feed)
      await expectStatus(response, HTTP_OK)
      expect(response.headers()['content-type']).toContain('rss+xml')
    }
    if (sitemap) {
      const response = await request.get(sitemap)
      await expectStatus(response, HTTP_OK)
      expect(await response.text()).toContain('<sitemapindex')
    }
  })
}

module.exports = { definePageTests, defineNotFoundTest, defineAnalyticsTest, defineFeedAndSitemapTests, NOT_FOUND_PATH }
