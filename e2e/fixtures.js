// @ts-check
const base = require('@playwright/test')

/**
 * Third-party analytics hosts the tests never reach by default, so test runs don't show up as visits, events
 * or e-commerce actions:
 * - Google Analytics / Google tag (e.g. Site Kit): googletagmanager.com, google-analytics.com, analytics.google.com
 * - Jetpack Stats: stats.wp.com (script), pixel.wp.com (beacon)
 * - Cloudflare Web Analytics: static.cloudflareinsights.com (script), cloudflareinsights.com (beacon)
 */
const ANALYTICS_HOSTS = [
  'googletagmanager.com',
  'google-analytics.com',
  'analytics.google.com',
  'stats.wp.com',
  'pixel.wp.com',
  'cloudflareinsights.com'
]

/** Koko Analytics' pageview beacon: a POST whose body has this action. */
const KOKO_ACTION = 'koko_analytics_collect'
/** Koko Analytics' optimized collect endpoint. */
const KOKO_ENDPOINT = 'koko-analytics-collect'

/**
 * Is this URL on one of the hosts (or a subdomain of one)?
 * @param {URL} url
 * @param {string[]} [hosts]
 */
function isAnalyticsHost (url, hosts = ANALYTICS_HOSTS) {
  return hosts.some((host) => url.hostname === host || url.hostname.endsWith(`.${host}`))
}

/**
 * Is this a Koko Analytics collect request? Koko posts to `koko_analytics.url` (the site root) or, with its
 * optimized endpoint, to koko-analytics-collect.php.
 * @param {import('@playwright/test').Request} request
 */
function isKokoCollect (request) {
  if (request.url().includes(KOKO_ENDPOINT)) {
    return true
  }
  return request.method() === 'POST' && (request.postData() ?? '').includes(KOKO_ACTION)
}

/**
 * Abort every analytics request made by pages in this browser context. Aborted loads aren't page errors and
 * have no response, so `visit()` and `trackFailedResponses()` don't count them as failures.
 * @param {import('@playwright/test').BrowserContext} context
 * @param {{ hosts?: string[], koko?: boolean }} [options] `hosts` replaces the default list; `koko` (default
 *   true) also blocks Koko Analytics, which posts to the site itself.
 */
async function blockAnalytics (context, { hosts = ANALYTICS_HOSTS, koko = true } = {}) {
  await context.route((url) => isAnalyticsHost(url, hosts), (route) => route.abort('blockedbyclient'))
  if (koko) {
    // Koko posts to the site root, so only that URL (and its optimized endpoint) is routed, not every page:
    // GET page loads go through untouched.
    await context.route(
      (url) => (url.pathname === '/' && url.search === '') || url.pathname.endsWith(`/${KOKO_ENDPOINT}.php`),
      (route) => (isKokoCollect(route.request()) ? route.abort('blockedbyclient') : route.fallback())
    )
  }
}

/**
 * `test` with analytics blocked in every browser context.
 * @param {{ hosts?: string[], koko?: boolean }} [options] See `blockAnalytics()`.
 */
function createTest (options = {}) {
  return base.test.extend({
    context: async ({ context }, use) => {
      await blockAnalytics(context, options)
      await use(context)
    }
  })
}

/** `test` with the default analytics blocking. Specs import `test` and `expect` from here. */
const test = createTest()

module.exports = { test, expect: base.expect, createTest, blockAnalytics, isAnalyticsHost, isKokoCollect, ANALYTICS_HOSTS, KOKO_ACTION, KOKO_ENDPOINT }
