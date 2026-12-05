# wp-utilities-dev

Shared development scripts for [thefrosty/wp-utilities](https://github.com/thefrosty/wp-utilities) and the plugins
and packages built on it. They used to ship inside wp-utilities' `bin/` directory; they live here so they can be a
`require-dev` dependency and stay out of production installs.

## Installation

```bash
composer require --dev thefrosty/wp-utilities-dev:dev-main
```

Composer links each script into your `vendor/bin` directory.

## Scripts

| Script | What it does |
|---|---|
| `create-all-branches.sh` | In CI, fetches and creates local tracking branches for every remote branch. |
| `eslint.sh` | Lints changed JS files (`.js`, `.jsx`, `.mjs`, `.cjs`) with ESLint or standard (see below). |
| `install-wp-tests.sh` | Installs WordPress and the WordPress PHPUnit test suite (from wp-cli's scaffold). |
| `phpcbf.sh` | Runs `phpcbf` on the PHP files changed against the default branch. |
| `phpcs.sh` | Runs `phpcs` on the PHP files changed against the default branch. |
| `phpstan.sh` | Runs `phpstan analyze` on changed PHP files (excluding `tests/`). |
| `psalm.sh` | Runs `psalm` on changed PHP files (excluding `tests/`). |
| `stylelint.sh` | Runs the project's Stylelint (`npx --no-install stylelint`) on changed `.css`/`.scss` files. |

The PHP, JS and CSS scripts only lint files changed against the default branch (`develop` unless `--default-branch=…`
is passed). Set `CHANGED_FILES` to a space-separated list to lint exactly those files instead, and `PHP_VERSION`
(default `8.4`) for the PHPCompatibility `testVersion`. Each one calls the tool from `./vendor/bin` first.

### `eslint.sh`: ESLint (neostandard) or standard

`eslint.sh` picks the linter for you, first match wins:

1. **`JS_LINTER=eslint` or `JS_LINTER=standard`** forces one.
2. **An ESLint flat config** (`eslint.config.js`, `.mjs`, `.cjs`, `.ts`, `.mts` or `.cts` in the working directory)
   runs `npx --no-install eslint --no-warn-ignored <files>`. This is how to use
   [neostandard](https://github.com/neostandard/neostandard), the successor to standard: it has no CLI of its own and
   runs through ESLint. Install `eslint` and `neostandard` as devDependencies, since `--no-install` never downloads them.
3. **Otherwise** it runs `npx standard <files>`, configured by the `"standard"` key in `package.json`. This was the
   only behaviour before.

```js
// eslint.config.mjs
import neostandard from 'neostandard'

export default neostandard({
  env: ['browser'],
  ignores: ['assets/vendor/**']
})
```

## GitHub Actions

Composite actions for CI, used straight from this repository (no Composer install needed):

| Action | What it does |
|---|---|
| `thefrosty/wp-utilities-dev/actions/ci-setup@main` | Checks out the repo, sets up PHP (with cached extensions) and Composer, runs `composer update`, and outputs the changed files as `files`. Formerly [`thefrosty/ci-setup`](https://github.com/thefrosty/ci-setup), which is deprecated. |

```yaml
- name: Setup
  id: ci-setup
  uses: thefrosty/wp-utilities-dev/actions/ci-setup@main
  with:
    extensions-cache-key: run-phpcs-8.4
    php-version: '8.4'
    token: ${{ secrets.GITHUB_TOKEN }}
    tools: 'composer, cs2pr'

- name: Run PHPCS
  run: composer phpcs
  env:
    CHANGED_FILES: ${{ steps.ci-setup.outputs.files }}
```

Inputs: `php-version` and `extensions-cache-key` (required), `token` (required; a token for Composer's GitHub auth),
`extensions` (default `curl, mysql, zip`), `coverage` (default `xdebug`), `tools` (default `composer`) and
`composer-auth-json`. Moving from `thefrosty/ci-setup@main` only changes the `uses:` line.

## Browser tests (e2e)

`e2e/` holds shared [Playwright](https://playwright.dev) pieces for testing a live WordPress site. It's a Node module,
so projects install it from GitHub (it isn't published to npm) next to their own `@playwright/test`:

```bash
npm install --save-dev @playwright/test github:thefrosty/wp-utilities-dev
```

| Export | What it does |
|---|---|
| `createConfig({ baseURL })` | Playwright config: `BASE_URL` (env) overrides `baseURL`, `E2E_BYPASS_TOKEN` (env) is sent as an `x-e2e-token` header (for a Cloudflare WAF bypass rule), desktop + mobile Chromium projects (`@desktop-only` in a title skips mobile), and CI retries/workers/reporters. `overrides` merges anything else. |
| `test`, `expect`, `createTest({ hosts, koko })` | `test` with analytics requests aborted in every browser context: Google Analytics/Tag, Jetpack Stats, Cloudflare Web Analytics and Koko Analytics by default. |
| `createHelpers({ chrome, breadcrumbs })` | `visit(page, path, { status })` opens a page and checks the status, no PHP error output, the theme's header and main area (`chrome`, default `header` / `main`) and no uncaught JS errors. `breadcrumbs(page)` returns the trail (default `.breadcrumb-trail`). |
| `expectStatus()`, `describeResponse()`, `trackPageErrors()`, `trackFailedResponses()` | Lower-level checks. A Cloudflare challenge (`cf-mitigated: challenge`) skips the test instead of failing it. |
| `definePageTests(pages)` | One test per page: title, body class, heading and breadcrumbs. |
| `defineNotFoundTest()`, `defineAnalyticsTest()`, `defineFeedAndSitemapTests()` | The 404 template, "no analytics request leaves the browser", and `/feed/` + `/wp-sitemap.xml`. |

```js
// tests/e2e/playwright.config.js
module.exports = require('@thefrosty/wp-utilities-dev/e2e').createConfig({ baseURL: 'https://example.com' })
```

```js
// tests/e2e/specs/site.spec.js
const { createHelpers, definePageTests, defineNotFoundTest } = require('@thefrosty/wp-utilities-dev/e2e')

const helpers = createHelpers({ chrome: { header: '#header', main: 'main#content' } })

definePageTests([
  { path: '/', title: /^Example/, bodyClass: 'home' },
  { path: '/about/', title: /^About/, bodyClass: 'page', heading: /^About$/, crumbs: /Home.*About/ }
], { helpers })
defineNotFoundTest({ helpers, searchForm: 'form.search-form' })
```

Site-specific specs import `test`, `expect` and the helpers the same way.

## Usage

`composer.json`:

```json
"scripts": {
  "phpcs": "bash ./vendor/bin/phpcs.sh --standard=phpcs-ruleset.xml",
  "phpcs:fix": "bash ./vendor/bin/phpcbf.sh --standard=phpcs-ruleset.xml",
  "phpstan": "bash ./vendor/bin/phpstan.sh",
  "psalm": "bash ./vendor/bin/psalm.sh"
}
```

GitHub Actions (after `composer install`):

```yaml
- name: Setup WordPress
  run: bash ./vendor/bin/install-wp-tests.sh wordpress_test root root 127.0.0.1:3306 latest true
```

## Migrating from `vendor/thefrosty/wp-utilities/bin`

wp-utilities v4 no longer ships `bin/`. Add this package with `composer require --dev thefrosty/wp-utilities-dev:dev-main`
and replace `./vendor/thefrosty/wp-utilities/bin/<script>.sh` with `./vendor/bin/<script>.sh` in your
`composer.json`, `package.json` and CI workflows.
