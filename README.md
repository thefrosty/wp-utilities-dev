# wp-utilities-dev

Shared development scripts and GitHub Actions for [thefrosty/wp-utilities](https://github.com/thefrosty/wp-utilities) and the plugins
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
| `clover-results.php` | Fails when the line coverage in a Clover report is below a minimum: `clover-results.php tests/clover.xml 90`. |
| `create-all-branches.sh` | In CI, fetches and creates local tracking branches for every remote branch. |
| `deploy.sh` | Deploys a project from your own computer, for when GitHub Actions can't (see [Deploy without GitHub Actions](#deploy-without-github-actions)). |
| `eslint.sh` | Lints changed JS files (`.js`, `.jsx`, `.mjs`, `.cjs`) with ESLint or standard (see below). |
| `install-wp-tests.sh` | Installs WordPress and the WordPress PHPUnit test suite: WP-CLI's current scaffold template, which downloads from GitHub, no Subversion needed. |
| `phpcbf.sh` | Runs `phpcbf` on the PHP files changed against the default branch. |
| `phpcs.sh` | Runs `phpcs` on the PHP files changed against the default branch. |
| `phpstan.sh` | Runs `phpstan analyze` on changed PHP files (excluding `tests/`). |
| `plugin-zip.sh` | Builds a plugin's installable zip with its production Composer dependencies (see [Publish a plugin](#publish-a-plugin)). |
| `psalm.sh` | Runs `psalm` on changed PHP files (excluding `tests/`). |
| `remove-dev-files.php` | Removes the tests, CI workflows and linter settings that Composer packages left in their releases (see [below](#remove-dev-filesphp-development-files-in-packages)). |
| `stylelint.sh` | Runs the project's Stylelint (`npx --no-install stylelint`) on changed `.css`/`.scss` files. |

The PHP, JS and CSS scripts only lint files changed against the default branch (`develop` unless `--default-branch=…`
is passed). Set `CHANGED_FILES` to a space-separated list to lint exactly those files instead, and `PHP_VERSION`
(default `8.4`) for the PHPCompatibility `testVersion` when your ruleset doesn't set one. Each one calls the tool from `./vendor/bin` first.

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

### `remove-dev-files.php`: development files in packages

Some packages don't mark their development files as `export-ignore`, so Composer installs their tests, workflows and
settings on your site too. This removes them after every install and update. Add it to the project's `composer.json`:

```json
"scripts": {
  "pre-autoload-dump": "f=vendor/thefrosty/wp-utilities-dev/bin/remove-dev-files.php; [ ! -f $f ] || php $f"
}
```

- **Use that event and that path.** `pre-autoload-dump` runs on every install and update, before the optimized autoloader
  is written, so it doesn't list classes that are gone. `vendor/bin` doesn't exist yet at that point of a first install.
- **`[ ! -f $f ] ||` skips it with `--no-dev`,** which doesn't install this package. For a build without the files, run
  `composer install` first and `composer install --no-dev` (or `update`) after it, in the same directory: what the first
  one removed stays removed. [`deploy.sh`](#deploy-without-github-actions) does it for projects that have this script.
- **Preview it** with `vendor/bin/remove-dev-files.php --dry-run`.

It only looks at the top level of each production package, for names such as `tests`, `.github`, `phpunit.xml` and
`.editorconfig` (the whole list is at the top of the [script](bin/remove-dev-files.php)). It keeps READMEs, licenses and
changelogs, and never touches:

- development packages
- packages that are symlinks or Git checkouts
- what a package's autoloader or `bin` needs, so a package that loads classes from `tests/` keeps it

For the rest, name packages or paths in them in `composer.json`:

```json
"extra": {
  "remove-dev-files": {
    "keep": ["acme/whole-package", "acme/package/tests"],
    "remove": ["acme/package/docs"]
  }
}
```

## GitHub Actions

Composite actions for CI, used straight from this repository (no Composer install needed):

| Action | What it does |
|---|---|
| `thefrosty/wp-utilities-dev/actions/ci-setup@main` | Checks out the repo, sets up PHP (with cached extensions) and Composer (with a cached download cache), runs `composer update`, and outputs the changed files as `files`. Optionally starts the runner's MySQL and installs the WordPress test suite (cached). Formerly [`thefrosty/ci-setup`](https://github.com/thefrosty/ci-setup), which is deprecated. |
| `thefrosty/wp-utilities-dev/actions/playwright@main` | Runs a project's Playwright suite and uploads the report (see [Browser tests action](#browser-tests-action)). |
| `thefrosty/wp-utilities-dev/actions/publish-plugin@main` | Builds a plugin's installable zip and attaches it to the GitHub release (see [Publish a plugin](#publish-a-plugin)). |
| `thefrosty/wp-utilities-dev/actions/create-release@main` | Publishes a GitHub release, and its tag, when a `release/1.2.3` branch is merged (see [Create a release](#create-a-release)). |
| `thefrosty/wp-utilities-dev/actions/edd-release@main` | Updates an Easy Digital Downloads download on a store with a release: version, dates, changelog, requirements and the file (see [EDD download release](#edd-download-release)). |
| `thefrosty/wp-utilities-dev/actions/typos@main` | Spell-checks the repository with [crate-ci/typos](https://github.com/crate-ci/typos), using the project's `_typos.toml`. `crate-ci/typos` is pinned only here, so Dependabot updates it in one place. |
| `thefrosty/wp-utilities-dev/actions/spinupwp-nginx@main` | Deploys a repository's Nginx include files to a [SpinupWP](https://spinupwp.com) site, then tests and reloads Nginx (see [SpinupWP Nginx includes](#spinupwp-nginx-includes)). |
| `thefrosty/wp-utilities-dev/actions/ssh-timeouts@main` | Sets a server's SSH timeouts (`ClientAliveInterval` and friends) in its own sshd drop-in file, then tests and reloads sshd (see [SSH timeouts](#ssh-timeouts)). |
| `thefrosty/wp-utilities-dev/actions/deploy@main` | Syncs a project to a server with `rsync --delete`, then runs `composer install` there (see [Deploy over SSH](#deploy-over-ssh)). |
| `thefrosty/wp-utilities-dev/actions/dotenv@main` | Writes `KEY=value` lines, usually from GitHub secrets, into a managed block of a server's `.env`, leaving its other lines alone (see [Managed .env block](#managed-env-block)). |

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

#### WordPress test suite

For a PHPUnit job, `wp-tests: 'true'` also installs WordPress and its PHPUnit test suite with this package's
[`install-wp-tests.sh`](bin/install-wp-tests.sh), WP-CLI's current template. It downloads the suite from GitHub's
`WordPress/wordpress-develop` archives with curl, so the runner needs no Subversion. It replaces a workflow's own
**Install SVN** and **Setup WordPress** steps:

```yaml
- name: Setup
  id: ci-setup
  uses: thefrosty/wp-utilities-dev/actions/ci-setup@main
  with:
    extensions: 'curl, mysql, mysqli, zip'
    extensions-cache-key: run-phpunit-${{ matrix.wp-version }}-${{ matrix.php-version }}
    php-version: ${{ matrix.php-version }}
    token: ${{ secrets.GITHUB_TOKEN }}
    tools: 'composer, phpunit:11'
    wp-tests: 'true'
    wp-version: ${{ matrix.wp-version }}
    db-host: 127.0.0.1:${{ job.services.mysql.ports['3306'] }}
```

| Input | Default | |
|---|---|---|
| `wp-tests` | `'false'` | `'true'` to install WordPress and its test suite. |
| `wp-version` | `'latest'` | `latest`, `trunk`, `nightly` or a version number. |
| `db-host` | `'127.0.0.1'` | The test database host, with the MySQL service's mapped port. |
| `db-name` / `db-user` / `db-pass` | `wordpress_test` / `root` / `root` | The test database login. |
| `wp-tests-skip-db-create` | `'true'` | Leave it on when the MySQL service creates the database (`MYSQL_DATABASE`). Ignored with `mysql: 'true'`, which creates it. |
| `wp-tests-cache` | `'true'` | Cache WordPress and the suite, keyed on the released version (`latest` is looked up; an `x.y` version is refreshed weekly; `trunk` and `nightly` aren't cached). |
| `mysql` | `'false'` | `'true'` starts the runner's own MySQL in place of a service container (see [Faster PHPUnit jobs](#faster-phpunit-jobs)). |
| `composer-cache` | `'true'` | Cache Composer's downloads and package metadata, keyed on `composer.json` and `composer.lock`. |

WordPress goes to `/tmp/wordpress` and the suite to `/tmp/wordpress-tests-lib`, the script's defaults. Each run writes
a new `wp-tests-config.php`, so a cached suite never keeps an old run's database host.

#### Faster PHPUnit jobs

A MySQL service container is pulled and health-checked before the job's first step, which is often the slowest part
of a PHPUnit job (30 to 50 seconds). GitHub's Ubuntu runners already have MySQL installed and stopped (8.4 on
`ubuntu-latest`, user `root`, password `root`), and `mysql: 'true'` starts it in a few seconds. Drop the job's
`services:` block and its `db-host` port:

```yaml
- name: Setup
  id: ci-setup
  uses: thefrosty/wp-utilities-dev/actions/ci-setup@main
  with:
    extensions: 'curl, mysql, mysqli, zip'
    extensions-cache-key: run-phpunit-${{ matrix.wp-version }}-${{ matrix.php-version }}
    mysql: 'true'
    php-version: ${{ matrix.php-version }}
    token: ${{ secrets.GITHUB_TOKEN }}
    tools: 'composer, phpunit:11'
    wp-tests: 'true'
    wp-version: ${{ matrix.wp-version }}
```

To test against a MySQL version the runner doesn't have, keep the service, and shorten its health check so the job
starts as soon as MySQL is up: `--health-cmd="mysqladmin ping" --health-interval=2s --health-timeout=5s
--health-retries=30`.

**Caches need a run on the default branch.** GitHub only lets a pull request restore caches saved by its own earlier
runs or by its base branch. A workflow that runs on `pull_request` alone never saves anything on the base branch, so
every new pull request starts with cold caches (extensions, Composer and WordPress all download again). Run the CI
workflow on pushes to the default branch too, so each merge refreshes the caches every new pull request starts from:

```yaml
on:
  push:
    branches: [ main ]
  pull_request:
```

A run cancelled by `concurrency: cancel-in-progress` saves no caches either, so a pull request's caches come from its
last run that finished.

The `files` output lists the files a pull request (or push) changed, space-separated, leaving out deleted files:

- **Pull requests:** the PR's own file list (its "Files changed" tab, up to 3,000 files), so a branch that's behind its
  base branch still gets just its own changes. On a private repository the token needs `pull-requests: read`
  (`permissions:` in the workflow).
- **Fallback:** when that list can't be read (e.g. only `contents: read`), and for pushes, it compares
  `base...head` from the merge base (up to 300 files) and logs a notice saying so.

### Publish a plugin

`thefrosty/wp-utilities-dev/actions/publish-plugin@main` builds a plugin's installable zip when a release is published,
and attaches it to the release:

```yaml
name: Publish

on:
  release:
    types: [ published ]
  # Builds the zip as a workflow artifact, without a release.
  workflow_dispatch:

permissions:
  contents: write

jobs:
  publish:
    name: Build the zip and attach it to the release
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v7
      - uses: thefrosty/wp-utilities-dev/actions/publish-plugin@main
```

The zip has:

- **One directory with the plugin's name.** Without it, WordPress 7.1.4 and later give the plugin's folder a random name
  (`my-plugin-Q55G5BusYer3XBft`), so every upload is installed as another copy of the plugin. Earlier versions named it
  after the zip file.
- **The files Composer installs:** the last commit without what `.gitattributes` marks as `export-ignore`. Add a
  development file there to keep it out of both.
- **The production Composer dependencies.** They're installed in a temporary directory, so `composer.json` can be
  `export-ignore`d and the project's own `vendor/` doesn't change.

Even if `.gitattributes` doesn't have them, it leaves out:

- every hidden file and directory, also in dependencies: `.claude`, `.env`, `.git`, `.github`, `.idea` and so on;
- `*.dist`, `*.neon`, `*.xml` and `auth.json`, also in dependencies;
- `AGENTS.md`, `CLAUDE.md`, `GEMINI.md`, `composer.json`, `composer.lock`, `package.json` and `package-lock.json` in the
  plugin's root directory.

To ship one of them anyway, name it in `include`: `assets/.htaccess`, for example. An included directory still loses the
hidden files in it. `.env`, `.git`, `.netrc`, `.npmrc` and `auth.json` are always refused, because they can have
credentials or the project's history.

| Input | Default | |
|---|---|---|
| `slug` | the repository's name | Name of the zip file and of the directory in it. This is the plugin's directory on a site, so don't change it for a released plugin. |
| `php-version` | `'8.4'` | PHP version that Composer resolves the dependencies for. |
| `include` | | Files or directories that aren't in Git, one per line, such as what an npm build step made, or that the zip would leave out. |
| `exclude` | | Files or directories to leave out that `.gitattributes` can't, one per line, such as a dependency's data. |
| `without` | | Required Composer packages to leave out, one per line, because sites have them as a plugin of their own (see below). |
| `check-version` | `'true'` | Fail a release when its tag isn't the version in the plugin's header (a leading `v` is fine). With another version, sites are offered the same update again after they install it. |
| `versioned-copy` | `'false'` | Also attach `<slug>-<version>.zip`, for [Git Updater](https://git-updater.com). |
| `working-directory` | `'.'` | The plugin's root directory. |
| `token` | the workflow's token | For Composer's GitHub downloads, and to attach the zip. |

Outputs: `file` (the zip's path), `files` (the zip and its versioned copy, one per line) and `version` (from the
plugin's header).

A plugin with a build step runs it before the action:

```yaml
      - uses: actions/checkout@v7
      - uses: actions/setup-node@v7
        with:
          node-version: 24
      - run: npm install && npm run build
      - uses: thefrosty/wp-utilities-dev/actions/publish-plugin@main
        with:
          include: build
```

A plugin that extends another one can require it in `composer.json`, so that Composer installs both and checks the
version. The zip must not have a second copy of that plugin, so leave it out with `without`, and use WordPress'
`Requires Plugins` header for sites that install the zip:

```yaml
      - uses: thefrosty/wp-utilities-dev/actions/publish-plugin@main
        with:
          without: thefrosty/satispress
```

The zip's autoloader goes after the ones a site already has, so a site's own Composer packages are used before the
zip's, and plugins that bundle the same package all use one copy of it: the first plugin's. That copy can be older than the
plugin's own, so only use what the oldest version in `composer.json` has. To keep Composer's order, set
[`prepend-autoloader`](https://getcomposer.org/doc/06-config.md#prepend-autoloader) to `true` in `composer.json`.

To build the same zip on your computer, from the last commit, run `./vendor/bin/plugin-zip.sh` in the plugin's
directory. It writes `build/<directory name>.zip`; `--help` lists the options.

### Create a release

`thefrosty/wp-utilities-dev/actions/create-release@main` publishes a GitHub release when a release branch is merged, so
merging `release/1.2.3` releases version 1.2.3:

```yaml
name: Publish

on:
  pull_request:
    types: [ closed ]
    branches: [ main ]
  # A release that's published by hand.
  release:
    types: [ published ]
  # Builds the zip as a workflow artifact, without a release.
  workflow_dispatch:

permissions:
  contents: write

jobs:
  publish:
    name: Build the zip and publish the release
    # For pull requests, only merged release branches of this repository.
    if: >-
      github.event_name != 'pull_request' || (
        github.event.pull_request.merged &&
        startsWith(github.head_ref, 'release/') &&
        github.event.pull_request.head.repo.full_name == github.repository
      )
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v7
        with:
          ref: ${{ github.event.pull_request.merge_commit_sha }}
      - id: publish
        uses: thefrosty/wp-utilities-dev/actions/publish-plugin@main
      - id: release
        if: github.event_name == 'pull_request'
        uses: thefrosty/wp-utilities-dev/actions/create-release@main
        with:
          files: ${{ steps.publish.outputs.files }}
```

- **The version** is the branch's name after the last slash. It has to be the version in the plugin's header.
- **The tag** starts with a `v` if the last release's does, whether or not the branch's name has one.
- **The notes** are GitHub's generated release notes.
- **A version with letters**, such as `1.2.3-RC1`, is a pre-release.
- **Everything is built first.** If something fails before the release is published, there's no tag and no release. The
  files are uploaded before it's published, so sites never find a release without its zip. You can run a job again when
  a later step failed.

GitHub doesn't start other workflows for a tag or release that a workflow made with its own token. So don't put steps that
need the release in a workflow of their own with `on: release` or `on: push: tags`: add them to this job, after
create-release.

| Input | Default | |
|---|---|---|
| `files` | | Files to attach, one per line. |
| `version` | the merged branch's name after the last slash | The version to release, for workflows that don't run for a pull request. |
| `check-version` | `'true'` | Fail when the version isn't the one in the plugin's header. Set it to `'false'` for a package that isn't a plugin. |
| `tag-prefix` | `'auto'` | `auto` (like the last release), `v` or `none`. |
| `share-text` | `'{name} {version} is out.'` | The [text to share](#share-a-release). `{name}` is the plugin's name, or else the repository's. `''` for none. |
| `share-url` | the release on GitHub | The link below that text, such as the plugin's page. Set it in a private repository, where visitors can't open the release. |
| `working-directory` | `'.'` | The plugin's root directory. |
| `token` | the workflow's token | To create the release. |

Outputs: `tag`, `version` (without a `v`) and `prerelease` (`true` or `false`).

#### Share a release

The summary of the workflow run (Actions → the run) then has a short text about the release, with a button to copy it
and a link that opens X with the post filled in. Nothing is posted by itself, so it needs no X account or API key:

```text
Example 1.2.3 is out.
https://github.com/thefrosty/example/releases/tag/1.2.3
```

Pre-releases don't get one. For another text or link:

```yaml
with:
  share-text: 'New: {name} {version}. See what changed:'
  share-url: 'https://example.com/plugins/example/'
```

### EDD download release

`thefrosty/wp-utilities-dev/actions/edd-release@main` updates a plugin's [Easy Digital Downloads](https://easydigitaldownloads.com)
download on a store when a release is published. Run it after [Publish a plugin](#publish-a-plugin), so the zip is
already attached to the release:

```yaml
jobs:
  publish:
    name: Build the zip and update the store
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v7
      - id: publish
        uses: thefrosty/wp-utilities-dev/actions/publish-plugin@main
      - uses: thefrosty/wp-utilities-dev/actions/edd-release@main
        if: github.event_name == 'release'
        with:
          store-url: https://example.com
          download-id: '123'
          username: ${{ secrets.EDD_STORE_USER }}
          application-password: ${{ secrets.EDD_STORE_APPLICATION_PASSWORD }}
          # A paid plugin: send the zip to the store instead of linking the public release asset.
          # file-mode: upload
          # file: ${{ steps.publish.outputs.file }}
```

After [Create a release](#create-a-release), there's no release event to read the version and notes from, so give it the
tag. It's empty for a release that's published by hand, and then the event is used:

```yaml
      - uses: thefrosty/wp-utilities-dev/actions/edd-release@main
        if: github.event_name != 'workflow_dispatch'
        with:
          tag: ${{ steps.release.outputs.tag }}
```

It sends the store:

- **the version**, from the release tag without a leading `v`;
- **the last updated date**, the day the release was published (`Y-m-d`, UTC);
- **the changelog**, turned into HTML with GitHub's Markdown API: the version's section of the project's
  `CHANGELOG.md` when it has one, else the release notes (see [The changelog](#the-changelog));
- **the requirements**: `Requires PHP`, `Requires at least` and `Tested up to` from the plugin's header (`Tested up to`
  falls back to `readme.txt`);
- **the download file**, with `file-mode`:
  - `link` (the default) points it at the release's `<slug>.zip` asset. Anyone with the URL can download it, so use it
    for free plugins in public repositories.
  - `upload` sends the zip, so the store keeps it with its protected EDD files. Use it for paid plugins, or a private
    repository's.
  - `none` leaves the download's files alone.

| Input | Default | |
|---|---|---|
| `store-url` | | The store's home URL. Required. |
| `download-id` | | The EDD download's post ID. Required, so a download whose name differs from the plugin's still matches. |
| `username` | | A store user who can edit the download. Required. |
| `application-password` | | That user's [Application Password](https://make.wordpress.org/core/2020/11/05/application-passwords-integration-guide/). Required; keep it in a secret. |
| `file-mode` | `'link'` | `link`, `upload` or `none` (see above). |
| `file` | | The zip to send with `upload`, usually publish-plugin's `file` output. |
| `file-url` | the release's `<slug>.zip` | The URL to link with `link`. Must be `https`. |
| `file-name` | | The download file's name in EDD. Empty keeps its current name; a new file gets the zip's name. |
| `slug` | the repository's name | The release asset is `<slug>.zip`, as publish-plugin names it. |
| `tag` | the release event's | The release's tag, for a workflow that doesn't run for a release event. |
| `version` | the release tag | The version, without a leading `v`. |
| `changelog` | | Markdown, sent as it is. Empty: `changelog-source` decides. |
| `changelog-source` | `'auto'` | `auto`, `file`, `release` or `none` (see [The changelog](#the-changelog)). |
| `changelog-file` | `'CHANGELOG.md'` | The changelog file, relative to `working-directory`. Empty never reads a file. |
| `requirements` | `'true'` | Send the plugin header's requirements. |
| `plugin-file` | the PHP file with a `Plugin Name` header | The plugin's main file, relative to `working-directory`. |
| `working-directory` | `'.'` | The plugin's root directory. |
| `route` | `'edd-release/v1/downloads'` | The store's REST route, without `/wp-json/` or the download ID. |
| `token` | the workflow's token | For GitHub's API, which has the release and turns the notes into HTML. |

Output: `response`, the store's JSON. A response that isn't `2xx` fails the step and prints it.

#### The changelog

GitHub's generated release notes link every pull request and author and end with a "Full Changelog" compare link,
which a store's changelog doesn't need. So, unless the `changelog` input is set, `changelog-source` picks it:

- `auto` (the default): the version's section of `changelog-file`, if the file is there and has one; else the release
  notes.
- `file`: only the file's section. The step fails without the file or the section.
- `release`: only the release notes (the behaviour before `changelog-source`).
- `none`: no changelog, so the store keeps its own. Before `changelog-source`, an empty `changelog` input did this.

A version's section is everything under its heading, up to the next heading of the same level or higher. The heading
is the version, with or without `v` or `[ ]`, and may go on after a space, `]` or `:` — so
[Keep a Changelog](https://keepachangelog.com/)'s `## [1.2.3] - 2026-12-24`, `## 1.2.3 - 2026-12-24`, `## v1.2.3` and
`### 1.2.3` all match 1.2.3, and `## 1.2.30` or `## 1.2.3-RC1` don't:

```markdown
## 1.2.3 - 2026-12-24

- Fixed: the thing.
```

#### The store's route

EDD's own API can't change a download's meta or files, so the store needs a REST route for this action. The action sends
`POST /wp-json/<route>/<download-id>`, authenticated with the Application Password, as `multipart/form-data`:

| Field | When | |
|---|---|---|
| `version` | always | The release's version. |
| `last_updated` | always | `Y-m-d`. |
| `file_mode` | always | `link`, `upload` or `none`. |
| `repository` | always | The repository, `owner/name`. |
| `release_url` | for a release | The release's page on GitHub. |
| `changelog` | the release has notes | HTML. |
| `requires_php`, `requires_wp`, `tested_up_to` | `requirements` is on | The header's values, as written (each may be empty). |
| `file_url` | `link` | The asset's URL. |
| `file` | `upload` | The zip (`application/zip`). |
| `file_name` | `file-name` is set | The file's name in EDD. Without it, keep the current name. |

The route should check that the user can edit that download, and answer with JSON.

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

`thefrosty/wp-utilities-dev/actions/spinupwp-nginx@main` deploys a project's `.spinupwp/nginx/{before,server,location,after}/*.conf`
files to a [SpinupWP](https://spinupwp.com) site's Nginx include directories as a sudo user, then tests the config
(`nginx -t`) and reloads Nginx, restoring the previous files if the test fails. It only ever touches its own
(`deploy-`) files.

```yaml
      - uses: actions/checkout@v7
      - uses: thefrosty/wp-utilities-dev/actions/spinupwp-nginx@main
        with:
          host: ${{ secrets.DEPLOY_HOST }}
          user: ${{ secrets.SPINUPWP_SUDO_USER }}
          ssh-key: ${{ secrets.SPINUPWP_SUDO_SSH_KEY }}
          sudo-password: ${{ secrets.SPINUPWP_SUDO_PASSWORD }}
          known-hosts: ${{ secrets.SPINUPWP_KNOWN_HOSTS }}
          domain: example.com
```

See **[actions/spinupwp-nginx/README.md](actions/spinupwp-nginx/README.md)** for setup, workflow and config examples,
the inputs and troubleshooting.

## SSH timeouts

`thefrosty/wp-utilities-dev/actions/ssh-timeouts@main` sets a server's SSH timeouts as a sudo user. Ubuntu, and so
[SpinupWP](https://spinupwp.com), leaves `ClientAliveInterval` at `0`, so sshd never checks idle connections. The
action writes its own drop-in, `/etc/ssh/sshd_config.d/10-deploy-ssh-timeouts.conf`, tests the config (`sshd -t`) and
reloads sshd, restoring the previous file if the test fails. It defaults to `ClientAliveInterval 300` and
`ClientAliveCountMax 3`, and can also set `ChannelTimeout`, `UnusedConnectionTimeout` and `LoginGraceTime`.

```yaml
      - uses: thefrosty/wp-utilities-dev/actions/ssh-timeouts@main
        with:
          host: ${{ secrets.DEPLOY_HOST }}
          user: ${{ secrets.SPINUPWP_SUDO_USER }}
          ssh-key: ${{ secrets.SPINUPWP_SUDO_SSH_KEY }}
          sudo-password: ${{ secrets.SPINUPWP_SUDO_PASSWORD }}
          known-hosts: ${{ secrets.SPINUPWP_KNOWN_HOSTS }}
          channel-timeout: 'session=1h'
```

See **[actions/ssh-timeouts/README.md](actions/ssh-timeouts/README.md)** for the inputs, how it works and
troubleshooting.

## Cloudflare real IP on a SpinupWP server

[`server/spinupwp/cloudflare-real-ip.sh`](server/spinupwp/cloudflare-real-ip.sh) isn't a project script: it's installed
once on a [SpinupWP](https://spinupwp.com) server and run weekly by cron. It writes Cloudflare's current IP ranges
(`set_real_ip_from`, `real_ip_header CF-Connecting-IP`) to one file Nginx loads inside `http { }`, so every site behind
Cloudflare logs and sees the visitor's IP instead of a Cloudflare edge. It tests the config (`nginx -t`) before
reloading and restores the previous file if the test fails.

See **[server/spinupwp/README.md](server/spinupwp/README.md)** for where the file goes on a SpinupWP server, the install
steps, how to check it and troubleshooting.

## Deploy over SSH

`actions/deploy` deploys a project to a server you can SSH into:

1. It syncs the workspace with `rsync --delay-updates --delete-after`. Changed files are all uploaded first, then moved into place together, so a request during a deploy hardly ever meets a mix of old and new code. An upload that's cut off changes nothing live; the next deploy clears the `.~tmp~` folders it leaves. A file removed from the project is removed from the server.
2. It runs `composer install` in the project's directory on the server. `/vendor/` is left out of the sync, so Composer manages it there and removes packages that are no longer in `composer.lock`.
3. It runs any `post-deploy` commands.

```yaml
- name: Make composer.lock (when it isn't committed)
  run: composer update --no-install --no-interaction

- name: Deploy
  uses: thefrosty/wp-utilities-dev/actions/deploy@main
  with:
    host: ${{ secrets.DEPLOY_HOST }}
    user: ${{ secrets.DEPLOY_USER }}
    ssh-key: ${{ secrets.DEPLOY_KEY }}
    path: ${{ secrets.DEPLOY_PATH }}
    filter: |
      - /.env
      - /public/app/uploads/
      - /public/wp/
    post-deploy: wp cache flush
```

**`filter` is what keeps the server's own files.** Its lines are [rsync filter rules](https://download.samba.org/pub/rsync/rsync.1#FILTER_RULES), checked before the action's own. A path excluded with `-` is neither sent nor deleted. Exclude everything the server keeps for itself:
- `.env`, uploads, caches and logs;
- the directories Composer installs outside `vendor/`, such as Bedrock's `public/wp/` and `public/app/plugins/*`. To send one of your own plugins from there, add a `+` rule for it first.

`.git/`, `.github/`, `.claude/` and `node_modules/` are never sent.

**Try a new filter with `dry-run: 'true'` first.** It lists what rsync would send and delete (`*deleting` lines), and changes nothing on the server.

| Input | Default | What it is |
| --- | --- | --- |
| `host`, `user`, `ssh-key` | (required) | The server, the user that owns the site's files, and that user's private key |
| `path` | (required) | The project's absolute directory on the server, at least two levels deep, e.g. `/home/site/files` |
| `port` | `22` | SSH port |
| `known-hosts` | empty | The server's `known_hosts` lines. Empty trusts the key from `ssh-keyscan` on first use |
| `source` | `.` | The directory to deploy |
| `filter` | empty | rsync filter rules, one per line |
| `composer` | `true` | `false` syncs the workspace as it is, `vendor/` included, and runs no Composer |
| `composer-command` | `composer install --no-dev --no-interaction --no-progress --optimize-autoloader --prefer-dist` | Run on the server |
| `post-deploy` | empty | Shell commands run on the server after Composer |
| `dry-run` | `false` | `true` only lists the changes |

With `composer: true`, `composer.json` and `composer.lock` must be in the workspace, and the server needs PHP and Composer. While Composer runs, the new code is live with the old `vendor/`, so keep dependency changes and code that needs them in separate deploys when that matters.

### Deploy without GitHub Actions

`vendor/bin/deploy.sh` does the same from your own computer, for when Actions can't run: GitHub is down, or the account is out of minutes. It reads the `filter`, `composer`, `composer-command` and `post-deploy` inputs from the project's own workflow, so there's no second copy of them to keep.

**Set it up once:**

1. On a Mac, run `brew install rsync`: macOS doesn't come with rsync 3. You also need Composer.
2. Check that `ssh user@host` signs in as the user that owns the site's files, without asking for a password.
3. Add the server to the project's `.env`, which must not be in Git. They're the workflow's `user`, `host` and `path`:

   ```
   DEPLOY_SSH=user@host
   DEPLOY_PATH=/home/site/files
   ```

   For another port or key, use a `Host` from `~/.ssh/config` in place of `user@host`.

**Then, in the project's directory:**

| | Command |
| --- | --- |
| Preview, which changes nothing | `vendor/bin/deploy.sh --dry-run` |
| Deploy: shows the changes, then asks | `vendor/bin/deploy.sh` |
| Go back to an older commit | `vendor/bin/deploy.sh --ref=COMMIT` |

- It deploys what's merged to the default branch on GitHub, not what's in your checkout. `--branch=NAME` picks another one.
- It stops when `DEPLOY_PATH` has another project, so a wrong path can't wipe it. It looks for the project's Composer name in `vendor/composer/installed.php` on the server, so the first deploy to a new server has to come from Actions.
- With `composer: 'false'` it installs the packages in a temporary copy, for the PHP version of `config.platform` or else the workflow's `php-version`.
- It removes the packages' development files if `composer.json` has the [`remove-dev-files.php`](#remove-dev-filesphp-development-files-in-packages) script.
- It runs the workflow's step named "Check the build", if there is one. It runs no other steps. It stops when the workflow uses npm or yarn, because rsync would delete what they build from the server.
- `${{ vars.NAME || 'default' }}` in the commands is filled in from `.env`, or else with the default.
- It doesn't write a [managed .env block](#managed-env-block), and doesn't run any tests.

## Managed .env block

`actions/dotenv` keeps some of a server's `.env` values in GitHub secrets and leaves the rest to the server. It writes its lines between two marker lines, and replaces only what's between them on each run:

```
DB_PASSWORD=set-on-the-server
# >>> BEGIN managed by GitHub Actions: deploy >>>
STRIPE_SECRET_KEY=sk_live_…
# <<< END managed by GitHub Actions: deploy <<<
```

Run it before `actions/deploy`:

```yaml
- name: Update the managed .env block
  uses: thefrosty/wp-utilities-dev/actions/dotenv@main
  with:
    host: ${{ secrets.DEPLOY_HOST }}
    user: ${{ secrets.DEPLOY_USER }}
    ssh-key: ${{ secrets.DEPLOY_KEY }}
    path: ${{ secrets.DEPLOY_PATH }}
    values: |
      STRIPE_SECRET_KEY=${{ secrets.STRIPE_SECRET_KEY }}
      STRIPE_WEBHOOK_SECRET=${{ secrets.STRIPE_WEBHOOK_SECRET }}
```

- **Lines outside the block are never changed.** The first run appends the block, after a blank line.
- **A key in the block can't also be set outside it.** The run fails and names the key, since which value loads would depend on the loader. Move the key: delete it from the server's lines, or drop it from `values`.
- **A value of an unset secret is skipped** (`skip-empty`, on by default). Add keys to `values` before their secrets exist; each one is written once its secret has a value.
- **A block with no keys fails**, unless `allow-empty: 'true'`. This stops a run whose secrets are all missing from emptying the block.
- **Values are never printed.** The log lists key names as added, changed, removed or unchanged. The values travel on SSH's stdin in a quoted heredoc. The file is written to a temp file beside it and moved into place, keeping the file's mode (600 when it's new).
- **`dry-run: 'true'`** lists the key changes, and writes nothing.
- Lines are `KEY=value`, `export KEY=value`, `#` comments or blank. A value can't span lines.

| Input | Default | What it is |
| --- | --- | --- |
| `host`, `user`, `ssh-key` | (required) | As for `actions/deploy` |
| `path` | (required) | The project's absolute directory on the server |
| `values` | (required) | The block's lines |
| `port`, `known-hosts` | `22`, empty | As for `actions/deploy` |
| `file` | `.env` | The env file's name in `path` |
| `block` | `deploy` | The block's name, in its marker lines. Give each workflow that writes the same file its own |
| `skip-empty` | `true` | Leave out `KEY=` lines with no value |
| `allow-empty` | `false` | Let a block with no keys empty the block on the server |
| `dry-run` | `false` | Only list the key changes |

If both marker lines aren't there exactly once each, for example after a hand edit cut one, the run fails without changing the file. Fix the file by hand.

## PHPCS coding standard

`TheFrostyCodingStandard` moved to its own package,
[thefrosty/coding-standard](https://github.com/thefrosty/coding-standard):

```bash
composer require --dev thefrosty/coding-standard:dev-main
```

Your project's `phpcs-ruleset.xml` keeps `<rule ref="TheFrostyCodingStandard"/>` unchanged.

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
