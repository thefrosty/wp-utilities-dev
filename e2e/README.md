# Browser tests (e2e)

Shared [Playwright](https://playwright.dev) pieces for testing a **live** WordPress site: a config factory, a `test`
that blocks analytics, page checks, and generators for the specs every site needs. Projects keep their own specs for
anything site-specific (a cart, a lightbox, an API endpoint) and build them from the same helpers.

## Install

The module is the `e2e/` directory of this repository. It isn't published to npm; projects install it from GitHub,
next to their own `@playwright/test` (a peer dependency, so each project pins its own Playwright version):

```bash
npm install --save-dev @playwright/test github:thefrosty/wp-utilities-dev
```

It needs Node 20 or later and has no dependencies or install scripts of its own.

## A project's layout

```
tests/e2e/
├── package.json            # @playwright/test + github:thefrosty/wp-utilities-dev
├── playwright.config.js    # createConfig({ baseURL })
└── specs/
    ├── site.js             # this site's helpers (theme selectors) and test
    ├── pages.spec.js       # definePageTests(...), defineNotFoundTest(...)
    ├── analytics.spec.js   # defineAnalyticsTest(...)
    └── cart.spec.js        # site-specific specs
```

```js
// tests/e2e/playwright.config.js
module.exports = require('@thefrosty/wp-utilities-dev/e2e').createConfig({ baseURL: 'https://example.com' })
```

```js
// tests/e2e/specs/site.js: what's specific to this site's theme, shared by its specs
const { createHelpers, test, expect } = require('@thefrosty/wp-utilities-dev/e2e')

const helpers = createHelpers({ chrome: { header: '#header', main: 'main#content' } })

module.exports = { test, expect, helpers }
```

```js
// tests/e2e/specs/pages.spec.js
const { definePageTests, defineNotFoundTest } = require('@thefrosty/wp-utilities-dev/e2e')
const { test, helpers } = require('./site')

definePageTests([
  { path: '/', title: /^Example/, bodyClass: 'home' },
  { path: '/about/', title: /^About/, bodyClass: 'page', heading: /^About$/, crumbs: /Home.*About/ }
], { test, helpers })
defineNotFoundTest({ test, helpers, searchForm: 'form.search-form' })
```

```js
// tests/e2e/specs/cart.spec.js: a site-specific spec
const { test, expect, helpers } = require('./site')

test('checkout starts empty @desktop-only', async ({ page }) => {
  await helpers.visit(page, '/checkout/')
  await expect(page.locator('.edd_empty_cart')).toBeVisible()
})
```

## `createConfig({ baseURL, testDir, overrides })`

| Setting | Value |
|---|---|
| Site under test | `BASE_URL` (env) when set, otherwise `baseURL` (usually production). A trailing `/` is dropped. |
| WAF bypass | When `E2E_BYPASS_TOKEN` (env) is set, every request sends it as an `x-e2e-token` header. See [Cloudflare](#cloudflare). |
| Projects | `desktop-chromium` (1280×900) and `mobile-chromium` (Pixel 7). A test with `@desktop-only` in its title skips the mobile project. |
| Timeouts | 30s per test, 10s per `expect`. |
| In CI (`CI` set) | One retry, two workers, `forbidOnly`, and `list` + `html` + `github` reporters. Locally: no retries, `list` + `html`. |
| Artifacts | A trace and a screenshot for failed tests only. |
| `testDir` | Default `./specs`. |
| `overrides` | Merged over the result (shallowly) for anything else. |

## `test` and analytics blocking

Import `test` and `expect` from this module (or from your `site.js`) instead of `@playwright/test`. This `test` aborts
analytics requests in every browser context, so test runs don't show up as visits, events or e-commerce actions:

- Google Analytics / Google tag: `googletagmanager.com`, `google-analytics.com`, `analytics.google.com`
- Jetpack Stats: `stats.wp.com`, `pixel.wp.com`
- Cloudflare Web Analytics: `cloudflareinsights.com` (and `static.`)
- Koko Analytics: its `koko_analytics_collect` POST to the site, and `koko-analytics-collect.php`

`createTest({ hosts, koko })` makes a `test` with a different host list (`hosts` replaces `ANALYTICS_HOSTS`) or without
Koko blocking (`koko: false`). Pass the same options to `defineAnalyticsTest()`.

## `createHelpers({ chrome, breadcrumbs })`

Helpers bound to the site's theme:

- **`visit(page, path, { status })`** opens a page and checks:
  - the HTTP status (default 200);
  - no PHP error output (`Fatal error`, `Warning`, `Notice`, `Deprecated`, "There has been a critical error");
  - the theme's header is visible and its main area is attached;
  - no uncaught JavaScript errors once the page has loaded.

  `chrome` gives the selectors: `{ header, main }`, default `header` and `main`.
- **`breadcrumbs(page)`** returns the breadcrumb trail (default `.breadcrumb-trail`, Hybrid Core / Breadcrumb Trail).

Lower-level helpers, not tied to a theme:

| Helper | What it does |
|---|---|
| `expectStatus(response, status)` | Asserts the status, with `describeResponse()` in the failure message. |
| `describeResponse(response)` | Status, the headers that show who answered (`server`, `cf-ray`, `cf-mitigated`, `cf-cache-status`, `x-proxy-error`) and the start of the body. |
| `trackPageErrors(page)` | Collects uncaught JS errors. |
| `trackFailedResponses(page)` | Collects same-origin 4xx/5xx responses. |
| `isCloudflareChallenge(response)`, `skipIfCloudflareChallenge(response)` | See [Cloudflare](#cloudflare). |

## Spec generators

Each one takes `{ test, helpers }` (defaults: the module's `test` and `createHelpers()`) plus its own options.

| Generator | Tests |
|---|---|
| `definePageTests(pages)` | One test per page, `renders <path>`. Each entry: `path`, `title` (`<title>`), optional `bodyClass` (e.g. `home`, `archive-post`), `heading` (a heading in the main area), `crumbs` (breadcrumb text) and `status`. Plus everything `visit()` checks. |
| `defineNotFoundTest({ title, bodyClass, searchForm })` | `/this-page-does-not-exist-e2e/` returns 404 with the `error404` body class (or `bodyClass`), and optionally a `title` and a `searchForm` selector. |
| `defineAnalyticsTest({ path, hosts, koko, expectBlocked })` | Loads `path` (default `/`): no analytics request reaches its server, and at least one was blocked, so a tracker that moved fails the test instead of slipping through. Use `expectBlocked: false` for a site with no trackers. |
| `defineFeedAndSitemapTests({ feed, sitemap })` | `/feed/` is RSS and `/wp-sitemap.xml` is a sitemap index (`false` skips either). Desktop only. |

## Running

```bash
cd tests/e2e
npx playwright install chromium                          # once
npx playwright test                                       # against baseURL
BASE_URL=https://staging.example.com npx playwright test  # against another environment
npx playwright test --headed specs/cart.spec.js           # watch one file
npx playwright show-report                                # the HTML report
```

The tests are read-only checks of a live site: they don't log in or submit anything that changes data, so they're safe
to run against production. Keep it that way in site-specific specs (e.g. add to a cart and remove the item again, but
never check out).

In CI, the [`actions/playwright`](../README.md#browser-tests-action) action installs, runs and uploads the report.

## Cloudflare

Cloudflare's bot protection can challenge a CI runner instead of serving the page. When a response carries
`cf-mitigated: challenge`, `expectStatus()` (and so `visit()`) **skips** the test with a `cloudflare-challenge`
annotation instead of failing it, since a challenge says nothing about whether the site works.

To let the runner through:

1. Generate a random token and save it as the repository secret `E2E_BYPASS_TOKEN`.
2. Add a Cloudflare WAF custom rule that skips the bot checks when the `x-e2e-token` request header equals that token.
3. Pass the secret to the tests (`bypass-token` on the action, or `E2E_BYPASS_TOKEN` in the environment).
