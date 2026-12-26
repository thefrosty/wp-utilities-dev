# Cloudflare real IP for a SpinupWP server

When sites are behind Cloudflare, every request reaches Nginx from a Cloudflare edge address. Without the real IP
module set up, that edge address is what the access logs, PHP's `REMOTE_ADDR`, WordPress, login lockouts and any
`limit_req` rate limit see as the visitor, so a rate limit is shared by everyone behind the same edge.

`cloudflare-real-ip.sh` writes Cloudflare's current ranges as `set_real_ip_from` lines, plus
`real_ip_header CF-Connecting-IP;`, to one file that Nginx loads inside `http { }`. That covers every site on the server
at once. Only requests from Cloudflare's ranges get their address replaced, so:

- sites that aren't behind Cloudflare are unaffected;
- a request that goes around Cloudflare to the server keeps its own address, and a forged `CF-Connecting-IP` header is
  ignored.

The script:

1. Fetches <https://www.cloudflare.com/ips-v4/> and <https://www.cloudflare.com/ips-v6/>.
2. Refuses a list that is empty or doesn't look like IP ranges.
3. Does nothing when the ranges haven't changed.
4. Writes the file, runs `nginx -t` and reloads Nginx. If the test fails, it restores the previous file (or removes the
   new one) and exits 1.

It writes `/etc/nginx/sites-enabled/cloudflare-real-ip.conf` by default; set `CONF` to write somewhere else.

## Where the file goes

A SpinupWP server's `nginx.conf` may not load `/etc/nginx/conf.d/` at all, even though the public
[spinupwp/wordpress-nginx](https://github.com/spinupwp/wordpress-nginx) config includes `conf.d/*.conf`. On the server
this was set up on, the only includes inside `http { }` were `mime.types`, `global/brotli.conf` and `sites-enabled/*`.

`sites-enabled/*` loads every file in that directory, not only site configs, so a file there with only these directives
applies at the `http` level. It also means the weekly run writes the file again if it's ever removed.

Check your own server before installing:

```bash
grep -n include /etc/nginx/nginx.conf
```

If it includes another directory inside `http { }` that you'd rather use (`conf.d/*.conf`, for example), set `CONF` to a
file there, both when you run the script and in the cron line.

Don't use a site's `before/` directory instead. It's also loaded at the `http` level, but the file goes away if that
site is deleted, and a second `real_ip_header` at the same level stops Nginx from starting.

## Install

As a sudo user on the server:

1. Check that nothing already sets the real IP (comments that mention it don't count):

   ```bash
   sudo nginx -T 2>/dev/null | grep -nE '^\s*(set_real_ip_from|real_ip_header)'
   ```

   It should print nothing. If it prints lines, use that setup or this one, not both.

2. Download the script and install it:

   ```bash
   curl -fsSL https://raw.githubusercontent.com/thefrosty/wp-utilities-dev/main/server/spinupwp/cloudflare-real-ip.sh -o cloudflare-real-ip.sh
   sudo install -m 755 cloudflare-real-ip.sh /usr/local/sbin/cloudflare-real-ip
   rm cloudflare-real-ip.sh
   ```

3. Run it once:

   ```bash
   sudo /usr/local/sbin/cloudflare-real-ip
   ```

   It prints `Updated /etc/nginx/sites-enabled/cloudflare-real-ip.conf and reloaded Nginx.`

4. Run it weekly, so a change to Cloudflare's ranges is picked up:

   ```bash
   echo '17 4 * * 1 root /usr/local/sbin/cloudflare-real-ip >/dev/null' | sudo tee /etc/cron.d/cloudflare-real-ip
   ```

   With a custom location, put `CONF=/path/to/file.conf ` before `/usr/local/sbin/cloudflare-real-ip` here and in step 3.

## Check it

```bash
sudo nginx -T 2>/dev/null | grep -c '^\s*set_real_ip_from'
```

This prints the number of Cloudflare ranges (22 in December 2026: 15 IPv4 and 7 IPv6).

Then load a page on one of the sites through Cloudflare and look at the newest access log line:

```bash
sudo tail -1 /var/log/nginx/access.log
```

It should start with your own public IP, not a Cloudflare address. Sites that write their own access log show the same.

## Troubleshooting

- **The count is 0, but the file exists.** Nginx isn't loading the directory it's in. Run
  `grep -n include /etc/nginx/nginx.conf` and point `CONF` at a directory that's included inside `http { }`.
- **Running it again prints nothing and exits 0.** That's expected: the ranges haven't changed since the last run.
- **`Unexpected IPv4 list from Cloudflare` (or IPv6), or a `curl` error.** The server couldn't fetch Cloudflare's lists.
  Nothing was changed; try again later.
- **`nginx -t failed; restored the previous config.`** The previous file is back in place and Nginx wasn't reloaded.
  The `nginx -t` output above the message says what's wrong; a duplicate `real_ip_header` means another config already
  sets it (see step 1).

## Removing it

```bash
sudo rm /etc/cron.d/cloudflare-real-ip /usr/local/sbin/cloudflare-real-ip /etc/nginx/sites-enabled/cloudflare-real-ip.conf
sudo nginx -t && sudo systemctl reload nginx
```
