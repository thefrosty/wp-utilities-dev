# SSH timeouts

`thefrosty/wp-utilities-dev/actions/ssh-timeouts@main` sets a server's SSH timeouts in its own sshd drop-in file,
`/etc/ssh/sshd_config.d/10-deploy-ssh-timeouts.conf`, as a sudo user. It tests the config (`sshd -t`) before reloading
sshd, and puts the previous file back if the test fails. It never edits `/etc/ssh/sshd_config` or any other file.

Out of the box, Ubuntu (and so [SpinupWP](https://spinupwp.com)) leaves `ClientAliveInterval` at `0`, so sshd never
checks idle connections. Dead connections (a laptop that went to sleep, a dropped Wi-Fi network) hang around until TCP
gives up, and a firewall or router that drops quiet connections can cut off a long deploy or a `wp` command over SSH.

## Workflow

Run it by hand, or after provisioning a server:

```yaml
name: SSH timeouts

on:
  workflow_dispatch:

jobs:
  ssh-timeouts:
    runs-on: ubuntu-latest
    steps:
      - uses: thefrosty/wp-utilities-dev/actions/ssh-timeouts@main
        with:
          host: ${{ secrets.DEPLOY_HOST }}
          user: ${{ secrets.SPINUPWP_SUDO_USER }}
          ssh-key: ${{ secrets.SPINUPWP_SUDO_SSH_KEY }}
          sudo-password: ${{ secrets.SPINUPWP_SUDO_PASSWORD }}
          known-hosts: ${{ secrets.SPINUPWP_KNOWN_HOSTS }}
          # Optional, idle limits (OpenSSH 9.2+, e.g. Ubuntu 24.04):
          channel-timeout: 'session=1h'
          unused-connection-timeout: '15m'
```

The secrets are the same as for [SpinupWP Nginx includes](../spinupwp-nginx/README.md): a SpinupWP **sudo user** (not a
site user), its SSH key, its password (empty if sudo needs none) and the server's `known_hosts` line(s).

## Inputs

| Input | Default | sshd setting | What it does |
|---|---|---|---|
| `client-alive-interval` | `300` | `ClientAliveInterval` | After this many seconds without hearing from the client, sshd checks it's still there. |
| `client-alive-count-max` | `3` | `ClientAliveCountMax` | After this many unanswered checks, sshd drops the connection. The defaults drop a dead connection after 15 minutes. |
| `channel-timeout` | (unset) | `ChannelTimeout` | Closes a channel with no traffic for this long, e.g. `session=1h` for idle shells. Several pairs are separated by spaces. OpenSSH 9.2+. |
| `unused-connection-timeout` | (unset) | `UnusedConnectionTimeout` | Closes a connection with no open channels after this long, e.g. `15m`. OpenSSH 9.2+. |
| `login-grace-time` | (unset) | `LoginGraceTime` | Time allowed to finish logging in, e.g. `30` or `1m`. |
| `file-name` | `10-deploy-ssh-timeouts.conf` | | The drop-in's name in `/etc/ssh/sshd_config.d`. |
| `remove` | `false` | | `true` removes the drop-in, back to the server's own settings. |
| `host`, `port`, `user`, `ssh-key`, `sudo-password`, `known-hosts` | | | As in [SpinupWP Nginx includes](../spinupwp-nginx/README.md). |

An empty input leaves that setting out, so sshd's own default applies. Times use sshd's format: a number of seconds, or
a number with `s`, `m`, `h`, `d` or `w` (`1h30m`).

**Client-alive checks don't end idle sessions.** A client that's still connected answers them, however long it sits
idle. They only clear out connections whose client is gone. To close idle shells, use `channel-timeout`.

## How it works

1. The inputs are checked on the runner, so a typo fails before anything connects to the server.
2. `apply.sh` is uploaded to a private temp directory and run with sudo (the password goes in on stdin).
3. It checks that `/etc/ssh/sshd_config` includes `/etc/ssh/sshd_config.d/*.conf`, and writes the drop-in only if it
   changed.
4. `sshd -t` tests the config. If it fails, for example because `ChannelTimeout` needs a newer OpenSSH, the previous
   file is put back and the job fails.
5. sshd is reloaded. SSH sessions that are already open, including the action's own, stay up. New connections use the
   new settings.

sshd keeps the **first** value it reads for these settings, so the drop-in is named `10-…` to sort before Ubuntu's
`50-cloud-init.conf`. After installing, the action compares `ClientAliveInterval` and `ClientAliveCountMax` with what
`sshd -T` says is in effect, and warns if an earlier file (or a line before the `Include` in `sshd_config`) overrides
them.

## Troubleshooting

- **"doesn't include /etc/ssh/sshd_config.d/*.conf"**: the server's OpenSSH predates drop-in files (Ubuntu 20.04 and
  later have them), or the `Include` line was removed. Add `Include /etc/ssh/sshd_config.d/*.conf` at the top of
  `/etc/ssh/sshd_config`.
- **"sshd -t failed"**: the job log shows sshd's message. On an older OpenSSH, leave `channel-timeout` and
  `unused-connection-timeout` empty.
- **A warning that a value isn't in effect**: run `sudo grep -ri clientalive /etc/ssh/` on the server to find the file
  that sets it first.
