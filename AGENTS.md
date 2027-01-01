# AGENTS.md

This file provides guidance to Claude Code (claude.ai/code) & Grok Build (x.ai.build) when working with code in this repository.

## What This Is

`thefrosty/wp-utilities-dev` holds shared development scripts for [thefrosty/wp-utilities](https://github.com/thefrosty/wp-utilities)
and the plugins, packages and sites built on it. Projects install it as a `require-dev` Composer dependency, and
Composer links each script into the project's `vendor/bin/`. The scripts used to live in wp-utilities' `bin/`
directory and moved here so they stay out of production installs.

There's no PHP library code and no PHPUnit suite: the package is the scripts in `bin/`, the composite GitHub Actions in
`actions/`, a server script in `server/`, the shared Playwright module in `e2e/` (with `package.json`, installed from GitHub by npm), `composer.json`
and the README.

## Code Structure

- `bin/functions.sh` - Sourced by every script. Works out the default branch, the list of changed files
  (`commitFiles`, or `CHANGED_FILES` when set) and `BIN_DIR`, and provides `source_bin_file` (runs a tool from the
  project's `./vendor/bin` first, then from this package).
- `bin/phpcs.sh` / `bin/phpcbf.sh` - PHPCS / PHPCBF on changed `.php` files (PHPCompatibility `testVersion` from the project's ruleset, else `PHP_VERSION`, default `8.4`).
- `bin/phpstan.sh` / `bin/psalm.sh` - Static analysis on changed PHP files, excluding `tests/`.
- `bin/plugin-zip.sh` - Builds a plugin's installable zip: the last commit's files (without `export-ignore`d ones) and the
  production Composer dependencies, in a directory named after the plugin. Its autoloader goes after the site's
  (`prepend-autoloader` is `false`, unless composer.json sets it). It works in a temporary directory, so it never changes
  the project's files. It has options in place of the changed-files list, so it doesn't source
  `functions.sh`.
- `bin/deploy.sh` - Deploys a project from a developer's computer when GitHub Actions can't. It reads the inputs of the
  project's `actions/deploy` step from the default branch's workflow (with awk), so keep it in step with that action: the
  same rsync options and rules. It has to work in macOS's Bash 3.2 and awk: no associative arrays, `mapfile`,
  `${var,,}` or empty arrays. CI's `deploy-script` job runs it against an SSH server on localhost.
- `bin/eslint.sh` - Lints changed `.js`/`.jsx`/`.mjs`/`.cjs` files. Picks the linter in this order: `JS_LINTER=eslint|standard`;
  ESLint (`npx --no-install eslint --no-warn-ignored`) when the project has an `eslint.config.{js,mjs,cjs,ts,mts,cts}`,
  which is how neostandard runs; otherwise `npx standard`.
- `bin/clover-results.php` - Fails when the line coverage in a Clover report is below a minimum percentage. Replaces the
  `tests/clover-results.php` copies in the projects.
- `bin/remove-dev-files.php` - Removes development files (its `DEVELOPMENT_FILES` list) from the top level of a project's
  production packages, from the project's `pre-autoload-dump` Composer script. It skips development packages, symlinks, Git
  checkouts and what a package autoloads; `extra.remove-dev-files` has the project's `keep` and `remove`. Only add names
  to the list that no package can need on a site. CI's `remove-dev-files` job runs it with real Composer installs.
- `bin/stylelint.sh` - Lints changed `.css`/`.scss` files with the project's own Stylelint and config
  (`npx --no-install stylelint --allow-empty-input`).
- `bin/install-wp-tests.sh` - Installs WordPress and its PHPUnit test suite (from wp-cli's scaffold).
- `bin/create-all-branches.sh` - In CI, creates local tracking branches for every remote branch.
- `actions/<name>/action.yml` - Composite GitHub Actions, used as `thefrosty/wp-utilities-dev/actions/<name>@main`.
  `actions/ci-setup` (PHP + Composer setup and the changed-files list) moved here from `thefrosty/ci-setup`. It caches
  Composer's cache directory and, with `wp-tests`, WordPress and the test suite (keyed on the released version), and
  `mysql: 'true'` starts the runner's own MySQL instead of a service container; CI's `ci-setup` job runs it that way. Its
  changed files come from the PR's file list (`gh api .../pulls/N/files`), falling back to `compare/base...head`;
  `actions/playwright` runs a project's Playwright suite and uploads the report; `actions/typos` wraps
  `crate-ci/typos`, pinned only here so Dependabot updates it in one place (this repo's own `typos.yml` uses it).
  `actions/publish-plugin` runs `bin/plugin-zip.sh` and attaches the zip to the release. CI's `publish-plugin` job builds
  an example plugin with it. Plugins' release zips depend on it, so compare a few plugins' zips before and after a
  change.
  `actions/create-release` (`create-release.sh`) publishes a release, and its tag, when a `release/<version>` branch is
  merged. Tags and releases made with a workflow's own token don't start other workflows, so everything that needs the
  release runs after it in the same job. `share.sh` then adds a text about the release to the run's summary, to copy or
  to open in X; it may fail without failing the job. CI's `create-release` job runs it with the real `gh` against
  `.github/actions/github-api`, a CI-only stand-in for GitHub's API, so it never makes a real release.
  `actions/edd-release` (`edd-release.sh`) sends a release to a store's EDD download REST route (`POST
  /wp-json/<route>/<download-id>`, Application Password auth, `multipart/form-data`): version, last updated date, the repository and
  release URL, the changelog as HTML (GitHub's Markdown API: the version's section of the project's `CHANGELOG.md`
  when it has one, found with awk, else the release notes; `changelog-source` picks), the plugin header's requirements, and the file as a link to the release
  asset, an uploaded zip, or nothing. The README documents the fields, which the stores implement: keep them backward
  compatible. CI's `edd-release` job runs it against a PHP built-in server that records the request.
  `actions/spinupwp-nginx` installs a project's `.spinupwp/nginx/{before,server,location,after}/*.conf` into a SpinupWP
  site's Nginx include directories as a sudo user (only files with its `deploy-` prefix), then runs `nginx -t` and
  reloads, restoring the previous files if the test fails; `apply.sh` is the script it runs on the server with sudo.
  `actions/ssh-timeouts` writes sshd timeout settings (`ClientAliveInterval`, `ClientAliveCountMax`, `ChannelTimeout`,
  `UnusedConnectionTimeout`, `LoginGraceTime`) to its own `/etc/ssh/sshd_config.d/10-deploy-ssh-timeouts.conf` as a sudo
  user, runs `sshd -t` and reloads sshd, restoring the previous file on failure (`apply.sh` runs on the server with sudo).
  sshd keeps the first value it reads, so the file sorts early and the effective values are checked with `sshd -T`.
  CI's `ssh-timeouts` job runs it against the runner's own sshd.
  `actions/deploy` syncs a project to a server with `rsync --delay-updates --delete-after` (the caller's `filter` rules first, then
  `.git/`, `.github/`, `.claude/`, `node_modules/` and, with `composer: true`, `/vendor/`), then runs `composer install`
  and any `post-deploy` commands over SSH. CI's `deploy` job runs it against an SSH server on localhost.
  `actions/dotenv` writes `values` (KEY=value lines, usually secrets) between `# >>> BEGIN managed by GitHub
  Actions: <block> >>>` and its END line in a server's `.env`, leaving the other lines alone; `apply.sh` runs on the
  server via `bash -s`, with the values in a quoted heredoc ahead of it. It refuses a managed key also set outside the
  block, unbalanced markers and an empty block, and prints key names only. CI's `dotenv` job tests it over SSH.
  Both jobs start their test server with `.github/actions/ssh-server` (sshd on localhost and a key for the runner
  user), a CI-only action kept out of `actions/` so it isn't offered to consumers.
  Don't `export-ignore` `actions/`: Actions downloads the repository archive, which leaves out export-ignored paths.
- `server/spinupwp/cloudflare-real-ip.sh` - Not a project script and not in `"bin"`: installed by hand on a SpinupWP
  server (`/usr/local/sbin/cloudflare-real-ip`, weekly cron) to write Cloudflare's ranges as `set_real_ip_from` plus
  `real_ip_header CF-Connecting-IP` to `/etc/nginx/sites-enabled/cloudflare-real-ip.conf` (`CONF` overrides), then
  `nginx -t` and reload, restoring the previous file on failure. Its backup stays outside Nginx's directories, since a
  copy in `sites-enabled/` would be loaded too. `server/spinupwp/README.md` has the install steps. `server/` is
  `export-ignore`d, so Composer installs leave it out; install it from GitHub.
- The shared PHPCS standard, `TheFrostyCodingStandard`, lives in
  [thefrosty/coding-standard](https://github.com/thefrosty/coding-standard), not here.
- `e2e/` - Shared Playwright pieces for live-site browser tests: `config.js` (`createConfig`), `fixtures.js` (analytics
  blocking), `helpers.js` (`createHelpers`, `visit`, `expectStatus`), `suites.js` (`definePageTests` and friends),
  re-exported by `index.js` and documented in `e2e/README.md`. `@playwright/test` is a peer dependency. Don't
  `export-ignore` `e2e/` or `package.json`: npm installs GitHub dependencies from the repository archive.

## Conventions

- Every script in `bin/` must be listed in `composer.json`'s `"bin"` array and be executable (`chmod +x`); CI checks both.
- Bash scripts start with `#!/usr/bin/env bash`, `set -e`, and source `functions.sh` via `"$(dirname "$0")/functions.sh"`,
  if they need the changed files.
- The lint scripts only check files changed against the default branch (`develop` unless `--default-branch=…`), and
  exit 0 with a message when there's nothing to check.
- Behaviour changes must stay backward compatible for projects already using the scripts (add opt-in detection or
  environment variables rather than changing defaults), and must be documented in the README's scripts table.

## Build and Linting

CI (`.github/workflows/main.yml`) runs on every pull request:

- `composer validate --strict --no-check-lock`
- `bash -n` on every `bin/*.sh`, `actions/*/*.sh` and `server/*/*.sh`
- every `"bin"` entry exists and is executable
- every `actions/*/action.yml` parses and is a composite action
- `node --check` on every `e2e/*.js`

Run the same checks locally before opening a pull request:

```
composer validate --strict --no-check-lock
for f in bin/*.sh actions/*/*.sh server/*/*.sh; do bash -n "$f"; done
```

To try a lint script in a project, run it from the project's root with a stub or real tool on `PATH` and
`CHANGED_FILES` set, e.g. `CHANGED_FILES="src/foo.js" bash /path/to/wp-utilities-dev/bin/eslint.sh`.

## Releasing

Consumers that require `dev-main` pick up changes as soon as they're merged; tag a release for consumers on a
version constraint.
