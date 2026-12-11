# SpinupWP Nginx includes

`thefrosty/wp-utilities-dev/actions/spinupwp-nginx@main` keeps a [SpinupWP](https://spinupwp.com) site's custom Nginx
config in the project's repository and deploys it from GitHub Actions. You add `.conf` files to the repo; the action
installs them on the server, tests the config with `nginx -t`, and reloads Nginx.

- [How it works](#how-it-works)
- [Setup](#setup)
- [Workflow examples](#workflow-examples)
- [Config examples](#config-examples)
- [Inputs](#inputs)
- [Troubleshooting](#troubleshooting)

## How it works

SpinupWP includes every file in four directories of each site
([docs](https://spinupwp.com/doc/changing-nginx-settings/)). The action writes there and nowhere else:

| In the repository | Installed on the server as | Included by Nginx |
|---|---|---|
| `.spinupwp/nginx/before/*.conf` | `/etc/nginx/sites-available/{domain}/before/deploy-*.conf` | before the site's `server` block (the `http` context) |
| `.spinupwp/nginx/server/*.conf` | `/etc/nginx/sites-available/{domain}/server/deploy-*.conf` | inside the `server` block, before its `location` blocks |
| `.spinupwp/nginx/location/*.conf` | `/etc/nginx/sites-available/{domain}/location/deploy-*.conf` | at the end of the PHP `location` block |
| `.spinupwp/nginx/after/*.conf` | `/etc/nginx/sites-available/{domain}/after/deploy-*.conf` | after the site's `server` block (the `http` context) |

On each run:

1. **Check.** Every file must be a `.conf` file directly inside one of those four directories, and `domain` must be a
   real hostname. Anything else fails the step before it connects to the server.
2. **Upload.** The files and a small script (`apply.sh`) go over SSH to a private temp directory, as a SpinupWP
   **sudo user** (the site user can't write to `/etc/nginx`). The script runs with `sudo`; the password is passed on
   stdin, never on a command line. The temp directory is deleted afterwards.
3. **Sync.** Each file is installed with the `deploy-` prefix. Only files with that prefix are ever replaced or
   removed, so SpinupWP's own files (such as `server/https.conf`) and anything you added by hand are left alone.
   Deleting a file from the repository deletes it from the server on the next run.
4. **Test and reload.** If nothing changed, the step stops there (no reload). Otherwise it runs `nginx -t`; on success
   it reloads Nginx, and on failure it puts the previous files back and fails the step, so Nginx keeps running the
   config it had.

The log shows what changed:

```
  server/deploy-block-direct-wp-files.conf
  server/deploy-redirects.conf
2 include file(s) for example.com.
  + server/deploy-block-direct-wp-files.conf
  ~ server/deploy-redirects.conf
nginx: the configuration file /etc/nginx/nginx.conf syntax is ok
nginx: configuration file /etc/nginx/nginx.conf test is successful
Installed the Nginx includes for example.com and reloaded Nginx.
```

(`+` added, `~` changed, `-` removed.)

## Setup

1. **A deploy key for the sudo user.** Create a key used only for this:

   ```bash
   ssh-keygen -t ed25519 -f spinupwp-deploy -C "github-actions@example.com" -N ""
   ```

   Add `spinupwp-deploy.pub` to the sudo user in SpinupWP, and keep `spinupwp-deploy` (the private key) for the
   secret below.

2. **The server's host key** (recommended), so the action only talks to your server:

   ```bash
   ssh-keyscan example-server.com
   ```

3. **Secrets.** Add these to the repository (or to the environment the job uses):

   | Secret | Value |
   |---|---|
   | `SPINUPWP_SUDO_USER` | The sudo user's name |
   | `SPINUPWP_SUDO_SSH_KEY` | The contents of `spinupwp-deploy` |
   | `SPINUPWP_SUDO_PASSWORD` | The sudo user's password |
   | `SPINUPWP_KNOWN_HOSTS` | The output of `ssh-keyscan` |

   The examples below also use a `DEPLOY_HOST` secret for the server's hostname.

4. **The config files.** Add `.spinupwp/nginx/<dir>/*.conf` files (see [Config examples](#config-examples)).

5. **Keep them out of the web root.** If the project deploys its files with `rsync`, exclude the directory, e.g.
   `--exclude '/.spinupwp'`.

## Workflow examples

### Only when the config changes (recommended)

A workflow of its own, so the Nginx config deploys when it changes and a problem with it can't fail a site deploy.
`workflow_dispatch` lets you re-run it by hand, e.g. after rebuilding the server.

```yaml
# .github/workflows/nginx.yml
name: Nginx includes (SpinupWP)

on:
  push:
    branches:
      - main
    paths:
      - '.spinupwp/**'
      - '.github/workflows/nginx.yml'
  workflow_dispatch:

permissions:
  contents: read

concurrency:
  group: spinupwp-nginx
  cancel-in-progress: false

jobs:
  nginx:
    runs-on: ubuntu-latest
    steps:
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

### As a step of an existing deploy

Add it after the step that deploys the site's files. Every deploy then syncs the config; when nothing changed, the step
finishes without reloading Nginx.

```yaml
      - name: Deploy files
        # ... rsync with --exclude '/.spinupwp'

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

### Several sites on one server

Each site gets its own directory in the repository, set with `source`:

```yaml
jobs:
  nginx:
    runs-on: ubuntu-latest
    strategy:
      max-parallel: 1 # one Nginx reload at a time
      matrix:
        site:
          - { domain: example.com, source: .spinupwp/example.com }
          - { domain: shop.example.com, source: .spinupwp/shop.example.com }
    steps:
      - uses: actions/checkout@v7
      - uses: thefrosty/wp-utilities-dev/actions/spinupwp-nginx@main
        with:
          host: ${{ secrets.DEPLOY_HOST }}
          user: ${{ secrets.SPINUPWP_SUDO_USER }}
          ssh-key: ${{ secrets.SPINUPWP_SUDO_SSH_KEY }}
          sudo-password: ${{ secrets.SPINUPWP_SUDO_PASSWORD }}
          known-hosts: ${{ secrets.SPINUPWP_KNOWN_HOSTS }}
          domain: ${{ matrix.site.domain }}
          source: ${{ matrix.site.source }}
```

with `.spinupwp/example.com/server/*.conf`, `.spinupwp/shop.example.com/server/*.conf`, and so on.

### Two repositories, one site

If two repositories manage config for the same site, give each its own `prefix` so neither removes the other's files:

```yaml
        with:
          # ...
          domain: example.com
          prefix: theme-
```

## Config examples

Each file holds plain Nginx directives for the context its directory is included in. Name them for what they do; the
action adds the prefix.

### `server/`: inside the site's `server` block

The most common place. These are included before SpinupWP's `location` blocks, so a regex `location` here is matched
before the site's PHP handler.

Return a 404 for files WordPress only ever includes (scanners request them directly, and `wp-settings.php` run on its
own logs `Undefined constant "ABSPATH"`):

```nginx
# .spinupwp/nginx/server/block-direct-wp-files.conf
location ~* ^/(wp-settings|wp-config)\.php$ {
    return 404;
}
```

Hide files that shouldn't be public:

```nginx
# .spinupwp/nginx/server/block-repo-files.conf
location ~* ^/(composer\.(json|lock)|package(-lock)?\.json|readme\.html|license\.txt)$ {
    return 404;
}

location ~ /\.(git|env|ht) {
    return 404;
}
```

Redirects:

```nginx
# .spinupwp/nginx/server/redirects.conf
location = /old-page/ {
    return 301 /new-page/;
}

rewrite ^/blog/(\d{4})/(\d{2})/(.+)$ /$3 permanent;
```

### `before/`: before the `server` block

For directives that belong in the `http` context, such as `map` or `limit_req_zone`, usually paired with a `server/`
file that uses them. Names you define here are visible to every site on the server, so make them specific.

```nginx
# .spinupwp/nginx/before/blocked-agents.conf
map $http_user_agent $example_com_blocked_agent {
    default 0;
    ~*(MJ12bot|DotBot|PetalBot) 1;
}
```

```nginx
# .spinupwp/nginx/server/blocked-agents.conf
if ($example_com_blocked_agent) {
    return 403;
}
```

### `location/`: at the end of the PHP `location` block

For FastCGI settings on PHP requests. Directives that may appear more than once, like `fastcgi_param`, are safe;
a directive the PHP block already sets (check the site's config first) fails `nginx -t`, and the action rolls back.

```nginx
# .spinupwp/nginx/location/environment.conf
fastcgi_param WP_ENVIRONMENT_TYPE production;
```

### `after/`: after the `server` block

For extra `server` blocks, such as redirecting an old domain (point its DNS at the server first):

```nginx
# .spinupwp/nginx/after/old-domain.conf
server {
    listen 80;
    listen [::]:80;
    server_name old-example.com www.old-example.com;

    return 301 https://example.com$request_uri;
}
```

This only covers `http://`; to redirect `https://old-example.com` too, the block needs a certificate for that domain.

## Inputs

| Input | Required | Default | Description |
|---|---|---|---|
| `host` | yes | | Server hostname or IP |
| `port` | | `22` | SSH port |
| `user` | yes | | A SpinupWP sudo user (not the site user) |
| `ssh-key` | yes | | Private SSH key for the sudo user |
| `sudo-password` | | `''` | The sudo user's password (empty when sudo needs none) |
| `known-hosts` | | `''` | The server's `known_hosts` line(s). Empty: the host key is fetched with `ssh-keyscan` at run time (trust on first use) and the step logs a notice |
| `domain` | yes | | The SpinupWP site, i.e. the `/etc/nginx/sites-available/{domain}` directory |
| `source` | | `.spinupwp/nginx` | Directory in the repository with the `before/`, `server/`, `location/` and `after/` subdirectories |
| `prefix` | | `deploy-` | Prefix added to each installed file. Only files with this prefix are replaced or removed |

## Troubleshooting

- **`nginx -t failed with the new include files; restoring the previous ones.`** The output above it shows Nginx's
  error, with the file and line. The server is back on its previous config; fix the file and push again. To try a
  change by hand first, edit the file on the server and run `sudo nginx -t`.
- **`/etc/nginx/sites-available/{domain} not found`.** Check `domain` matches the site's directory on the server.
- **`/etc/nginx/sites-available/{domain}/after doesn't exist on the server`.** That include directory is missing on
  this site; remove the file from that directory in the repository, or create the directory on the server.
- **`Permission denied (publickey)`.** The deploy key's public half isn't on that sudo user, or `user` is wrong.
- **`sudo: incorrect password`** (or the step hangs on sudo). Check `SPINUPWP_SUDO_PASSWORD`.
- **`Host key verification failed`.** The server's host key changed (for example after a rebuild); update
  `SPINUPWP_KNOWN_HOSTS` with a fresh `ssh-keyscan`.
- **A file was removed from the repository but is still on the server.** Only files with the action's `prefix` are
  managed; files added by hand (or by an older prefix) stay until you delete them on the server.
