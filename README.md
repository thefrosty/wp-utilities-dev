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
| `thefrosty/wp-utilities-dev/actions/playwright@main` | Runs a project's Playwright suite and uploads the report (see [Browser tests action](#browser-tests-action)). |
| `thefrosty/wp-utilities-dev/actions/typos@main` | Spell-checks the repository with [crate-ci/typos](https://github.com/crate-ci/typos), using the project's `_typos.toml`. `crate-ci/typos` is pinned only here, so Dependabot updates it in one place. |
| `thefrosty/wp-utilities-dev/actions/spinupwp-nginx@main` | Deploys a repository's Nginx include files to a [SpinupWP](https://spinupwp.com) site, then tests and reloads Nginx (see [SpinupWP Nginx includes](#spinupwp-nginx-includes)). |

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

Inputs: `php-version` and `extensions-cache-key` (required), `token` (required; used for Composer's GitHub auth and to
list the changed files), `extensions` (default `curl, mysql, zip`), `coverage` (default `xdebug`), `tools` (default
`composer`) and `composer-auth-json`. Moving from `thefrosty/ci-setup@main` only changes the `uses:` line.

The `files` output lists the files a pull request (or push) changed, space-separated, leaving out deleted files:

- **Pull requests:** the PR's own file list (its "Files changed" tab, up to 3,000 files), so a branch that's behind its
  base branch still gets just its own changes. On a private repository the token needs `pull-requests: read`
  (`permissions:` in the workflow).
- **Fallback:** when that list can't be read (e.g. only `contents: read`), and for pushes, it compares
  `base...head` from the merge base (up to 300 files) and logs a notice saying so.

### Typos

```yaml
name: Check for typos
on:
  pull_request:
permissions:
  contents: read
jobs:
  spelling:
    name: Spell Check with Typos
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v7
      - uses: thefrosty/wp-utilities-dev/actions/typos@main
```

Inputs pass straight through to `crate-ci/typos`: `files`, `extend_identifiers`, `extend_words`, `isolated`,
`write_changes` and `config`. With none, it checks the whole repository with the project's `_typos.toml` (or
`typos.toml` / `.typos.toml`). Projects should drop their own `crate-ci/typos` step, so Dependabot only bumps it here.

## Browser tests (e2e)

`e2e/` holds shared [Playwright](https://playwright.dev) pieces for testing a live WordPress site: a config factory
(`createConfig`), a `test` that blocks analytics, page checks (`createHelpers().visit()`, `expectStatus()`), and spec
generators for page renders, the 404 template, analytics and the feed/sitemap. Projects install it from GitHub next to
their own `@playwright/test`:

```bash
npm install --save-dev @playwright/test github:thefrosty/wp-utilities-dev
```

See **[e2e/README.md](e2e/README.md)** for the exports, a project layout, running the tests and the Cloudflare bypass.

## Browser tests action

`thefrosty/wp-utilities-dev/actions/playwright@main` runs a project's Playwright suite (for example one built on this
repo's `e2e/` module): it sets up Node, installs the project's dependencies (`npm ci` with a lockfile), installs the
browsers (cached per Playwright version), runs `playwright test` and uploads the report, even when tests fail. The
project's workflow keeps its own triggers:

```yaml
name: Browser tests
on:
  workflow_run:
    workflows: ["Deploy"]
    types: [completed]
  schedule:
    - cron: "17 13 * * *"
  workflow_dispatch:
    inputs:
      base_url:
        description: "Site to test"
        required: false

jobs:
  playwright:
    if: github.event_name != 'workflow_run' || github.event.workflow_run.conclusion == 'success'
    runs-on: ubuntu-latest
    timeout-minutes: 20
    steps:
      - uses: actions/checkout@v7
      - uses: thefrosty/wp-utilities-dev/actions/playwright@main
        with:
          base-url: ${{ inputs.base_url }}
          bypass-token: ${{ secrets.E2E_BYPASS_TOKEN }}
```

Inputs: `working-directory` (default `tests/e2e`), `base-url` (passed as `BASE_URL`; empty uses the config's default),
`bypass-token` (passed as `E2E_BYPASS_TOKEN`), `node-version` (default `24`), `browsers` (default `chromium`),
`report-name` (default `playwright-report`) and `retention-days` (default `14`).

## SpinupWP Nginx includes

`thefrosty/wp-utilities-dev/actions/spinupwp-nginx@main` keeps a SpinupWP site's custom Nginx config in the project's
repository. SpinupWP includes every file in four directories of each site
([docs](https://spinupwp.com/doc/changing-nginx-settings/)), and the action writes only there:

| Repository | Installed as | Included |
|---|---|---|
| `.spinupwp/nginx/before/*.conf` | `/etc/nginx/sites-available/{domain}/before/deploy-*.conf` | before the `server` block |
| `.spinupwp/nginx/server/*.conf` | `…/server/deploy-*.conf` | inside `server`, before the `location` blocks |
| `.spinupwp/nginx/location/*.conf` | `…/location/deploy-*.conf` | at the end of the PHP `location` block |
| `.spinupwp/nginx/after/*.conf` | `…/after/deploy-*.conf` | after the `server` block |

- **Only its own files:** every installed file gets the `prefix` (default `deploy-`), and only files with that prefix are
  ever replaced or removed. SpinupWP's own files (such as `server/https.conf`) and anything added by hand are left alone.
  Removing a file from the repository removes it from the server on the next deploy.
- **Safe reloads:** Nginx is reloaded only when a file changed. The new files are tested with `nginx -t` first; if the
  test fails, the previous files are put back and the step fails.
- **Checked before upload:** the step fails if a file is outside those four directories, isn't a `.conf` file, or if
  the domain isn't a plain domain name.

It connects as a SpinupWP **sudo user** (the site user can't write to `/etc/nginx`): the action uploads the files and a
small script to a private temp directory over SSH, and runs the script with `sudo`, passing the password on stdin.

```yaml
      - name: Nginx includes
        uses: thefrosty/wp-utilities-dev/actions/spinupwp-nginx@main
        with:
          host: ${{ secrets.DEPLOY_HOST }}
          user: ${{ secrets.SPINUPWP_SUDO_USER }}
          ssh-key: ${{ secrets.SPINUPWP_SUDO_SSH_KEY }}
          sudo-password: ${{ secrets.SPINUPWP_SUDO_PASSWORD }}
          known-hosts: ${{ secrets.SPINUPWP_KNOWN_HOSTS }}
          domain: example.com
```

Inputs: `host`, `user`, `ssh-key` and `domain` (required); `port` (default `22`); `sudo-password` (empty when sudo needs
none); `known-hosts` (the server's `known_hosts` line(s), e.g. from `ssh-keyscan HOST`; empty trusts `ssh-keyscan` at
run time); `source` (default `.spinupwp/nginx`); `prefix` (default `deploy-`).

Give the sudo user an SSH key used only for deploys (add its public key to the sudo user in SpinupWP). If the project
deploys its files with `rsync`, exclude `.spinupwp/` from it.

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
