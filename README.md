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
| `actionlint.sh` | Runs [actionlint](https://github.com/rhysd/actionlint) on changed GitHub Actions workflows (see below). |
| `create-all-branches.sh` | In CI, fetches and creates local tracking branches for every remote branch. |
| `eslint.sh` | Lints changed JS files (`.js`, `.jsx`, `.mjs`, `.cjs`) with ESLint or standard (see below). |
| `install-wp-tests.sh` | Installs WordPress and the WordPress PHPUnit test suite (from wp-cli's scaffold). |
| `phpcbf.sh` | Runs `phpcbf` on the PHP files changed against the default branch. |
| `phpcs.sh` | Runs `phpcs` on the PHP files changed against the default branch. |
| `phpstan.sh` | Runs `phpstan analyze` on changed PHP files (excluding `tests/`). |
| `psalm.sh` | Runs `psalm` on changed PHP files (excluding `tests/`). |
| `stylelint.sh` | Runs the project's Stylelint (`npx --no-install stylelint`) on changed `.css`/`.scss` files. |

The PHP, JS, CSS and workflow scripts only lint files changed against the default branch (`develop` unless `--default-branch=…`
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

### `actionlint.sh`: GitHub Actions workflows

Lints the changed `.github/workflows/*.yml`/`*.yaml` files with [actionlint](https://github.com/rhysd/actionlint).
actionlint is a Go binary, so it isn't part of this package. The script uses the first of these it finds:

1. **`ACTIONLINT`**: a path to an actionlint binary.
2. **`actionlint` on `PATH`** (for example from `brew install actionlint`).
3. **A pinned release from GitHub.** It downloads `ACTIONLINT_VERSION` (default `1.7.12`) for your OS and
   architecture (Linux or macOS, amd64 or arm64), checks it against the release's `checksums.txt`, and caches it
   in `${XDG_CACHE_HOME:-~/.cache}/wp-utilities-dev/actionlint/<version>/`.

Arguments are passed to actionlint, e.g. `bash ./vendor/bin/actionlint.sh -ignore 'SC2086'`. actionlint also runs
[shellcheck](https://github.com/koalaman/shellcheck) and pyflakes on `run:` scripts when they're on `PATH` (they
are on GitHub's Ubuntu runners); pass `-shellcheck=` to turn that off.

To lint every workflow rather than the changed ones, set `CHANGED_FILES`:

```bash
CHANGED_FILES="$(echo .github/workflows/*.yml)" bash ./vendor/bin/actionlint.sh
```

## Usage

`composer.json`:

```json
"scripts": {
  "phpcs": "bash ./vendor/bin/phpcs.sh --standard=phpcs-ruleset.xml",
  "phpcs:fix": "bash ./vendor/bin/phpcbf.sh --standard=phpcs-ruleset.xml",
  "phpstan": "bash ./vendor/bin/phpstan.sh",
  "psalm": "bash ./vendor/bin/psalm.sh",
  "actionlint": "bash ./vendor/bin/actionlint.sh"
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
