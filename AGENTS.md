# AGENTS.md

This file provides guidance to Claude Code (claude.ai/code) & Grok Build (x.ai.build) when working with code in this repository.

## What This Is

`thefrosty/wp-utilities-dev` holds shared development scripts for [thefrosty/wp-utilities](https://github.com/thefrosty/wp-utilities)
and the plugins, packages and sites built on it. Projects install it as a `require-dev` Composer dependency, and
Composer links each script into the project's `vendor/bin/`. The scripts used to live in wp-utilities' `bin/`
directory and moved here so they stay out of production installs.

There's no PHP library code and no PHPUnit suite: the package is the Bash scripts in `bin/`, the `TheFrostyCodingStandard` PHPCS standard in
`TheFrostyCodingStandard/` (the package's Composer type is `phpcodesniffer-standard`), the composite GitHub Actions in
`actions/`, the shared Playwright module in `e2e/` (with `package.json`, installed from GitHub by npm), `composer.json`
and the README.

## Code Structure

- `bin/functions.sh` - Sourced by every script. Works out the default branch, the list of changed files
  (`commitFiles`, or `CHANGED_FILES` when set) and `BIN_DIR`, and provides `source_bin_file` (runs a tool from the
  project's `./vendor/bin` first, then from this package).
- `bin/phpcs.sh` / `bin/phpcbf.sh` - PHPCS / PHPCBF on changed `.php` files (PHPCompatibility `testVersion` from `PHP_VERSION`, default `8.4`).
- `bin/phpstan.sh` / `bin/psalm.sh` - Static analysis on changed PHP files, excluding `tests/`.
- `bin/eslint.sh` - Lints changed `.js`/`.jsx`/`.mjs`/`.cjs` files. Picks the linter in this order: `JS_LINTER=eslint|standard`;
  ESLint (`npx --no-install eslint --no-warn-ignored`) when the project has an `eslint.config.{js,mjs,cjs,ts,mts,cts}`,
  which is how neostandard runs; otherwise `npx standard`.
- `bin/stylelint.sh` - Lints changed `.css`/`.scss` files with the project's own Stylelint and config
  (`npx --no-install stylelint --allow-empty-input`).
- `bin/install-wp-tests.sh` - Installs WordPress and its PHPUnit test suite (from wp-cli's scaffold).
- `bin/create-all-branches.sh` - In CI, creates local tracking branches for every remote branch.
- `actions/<name>/action.yml` - Composite GitHub Actions, used as `thefrosty/wp-utilities-dev/actions/<name>@main`.
  `actions/ci-setup` (PHP + Composer setup and the changed-files list) moved here from `thefrosty/ci-setup`. Its
  changed files come from the PR's file list (`gh api .../pulls/N/files`), falling back to `compare/base...head`;
  `actions/playwright` runs a project's Playwright suite and uploads the report; `actions/typos` wraps
  `crate-ci/typos`, pinned only here so Dependabot updates it in one place (this repo's own `typos.yml` uses it).
  `actions/spinupwp-nginx` installs a project's `.spinupwp/nginx/{before,server,location,after}/*.conf` into a SpinupWP
  site's Nginx include directories as a sudo user (only files with its `deploy-` prefix), then runs `nginx -t` and
  reloads, restoring the previous files if the test fails; `apply.sh` is the script it runs on the server with sudo.
  Don't `export-ignore` `actions/`: Actions downloads the repository archive, which leaves out export-ignored paths.
- `TheFrostyCodingStandard/ruleset.xml` - The shared PHPCS standard (WordPress-Docs, WordPress i18n, PSR-12, Slevomat incl.
  `ClassStructure` ordering public → protected → private, static first, PHPCompatibility). Projects use `<rule ref="TheFrostyCodingStandard"/>` and keep their files, args, `testVersion`,
  `minimum_supported_wp_version` and `text_domain` in their own ruleset. The sniff packages it needs are in `require`,
  and dealerdirect's installer registers it. `tests/phpcs/Pass.php` must pass and `tests/phpcs/Fail.php` must fail it
  (CI checks both); `tests/` is export-ignored.
- `e2e/` - Shared Playwright pieces for live-site browser tests: `config.js` (`createConfig`), `fixtures.js` (analytics
  blocking), `helpers.js` (`createHelpers`, `visit`, `expectStatus`), `suites.js` (`definePageTests` and friends),
  re-exported by `index.js` and documented in `e2e/README.md`. `@playwright/test` is a peer dependency. Don't
  `export-ignore` `e2e/` or `package.json`: npm installs GitHub dependencies from the repository archive.

## Conventions

- Every script in `bin/` must be listed in `composer.json`'s `"bin"` array and be executable (`chmod +x`); CI checks both.
- Scripts start with `#!/usr/bin/env bash`, `set -e`, and source `functions.sh` via `"$(dirname "$0")/functions.sh"`.
- The lint scripts only check files changed against the default branch (`develop` unless `--default-branch=…`), and
  exit 0 with a message when there's nothing to check.
- Changing `TheFrostyCodingStandard/ruleset.xml` changes the standard for every project using it: tightening a rule can fail their
  CI, so call that out in the pull request.
- Behaviour changes must stay backward compatible for projects already using the scripts (add opt-in detection or
  environment variables rather than changing defaults), and must be documented in the README's scripts table.

## Build and Linting

CI (`.github/workflows/main.yml`) runs on every pull request:

- `composer validate --strict --no-check-lock`
- `bash -n` on every `bin/*.sh` and `actions/*/*.sh`
- every `"bin"` entry exists and is executable
- every `actions/*/action.yml` parses and is a composite action
- `node --check` on every `e2e/*.js`
- `composer install`, then `TheFrostyCodingStandard` is listed by `phpcs -i`, `tests/phpcs/Pass.php` passes and `tests/phpcs/Fail.php`
  fails with a `ClassStructure` error

Run the same checks locally before opening a pull request:

```
composer validate --strict --no-check-lock
for f in bin/*.sh actions/*/*.sh; do bash -n "$f"; done
```

To try a lint script in a project, run it from the project's root with a stub or real tool on `PATH` and
`CHANGED_FILES` set, e.g. `CHANGED_FILES="src/foo.js" bash /path/to/wp-utilities-dev/bin/eslint.sh`.

## Releasing

Consumers that require `dev-main` pick up changes as soon as they're merged; tag a release for consumers on a
version constraint.
