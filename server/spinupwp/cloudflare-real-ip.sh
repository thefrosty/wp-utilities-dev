#!/usr/bin/env bash
# Writes Cloudflare's current IP ranges to an http-level Nginx include, so every site on this
# server logs and sees the visitor's IP (CF-Connecting-IP) instead of a Cloudflare edge.
# Only requests from Cloudflare's ranges are trusted, so sites not behind Cloudflare are unaffected.
#
# SpinupWP's nginx.conf loads every file in sites-enabled/ inside http { } (it has no conf.d/ include),
# so that's the default. Set CONF to write somewhere else. See README.md next to this script.
set -euo pipefail

CONF="${CONF:-/etc/nginx/sites-enabled/cloudflare-real-ip.conf}"
TMP="$(mktemp)"
trap 'rm -f "$TMP"' EXIT

v4="$(curl -fsS --max-time 20 https://www.cloudflare.com/ips-v4/)"
v6="$(curl -fsS --max-time 20 https://www.cloudflare.com/ips-v6/)"

# Refuse an empty or odd-looking list rather than trust nothing (or everything).
grep -Eq '^[0-9.]+/[0-9]+$' <<<"$v4" || { echo "Unexpected IPv4 list from Cloudflare" >&2; exit 1; }
grep -Eq '^[0-9a-f:]+/[0-9]+$' <<<"$v6" || { echo "Unexpected IPv6 list from Cloudflare" >&2; exit 1; }

{
  echo "# Managed by /usr/local/sbin/cloudflare-real-ip — $(date -u +%F). Don't edit by hand."
  echo "# Source: https://www.cloudflare.com/ips-v4/ and https://www.cloudflare.com/ips-v6/"
  for ip in $v4 $v6; do echo "set_real_ip_from $ip;"; done
  echo "real_ip_header CF-Connecting-IP;"
} >"$TMP"

# Nothing changed: done.
if [[ -f "$CONF" ]] && diff -q <(grep -v '^#' "$CONF") <(grep -v '^#' "$TMP") >/dev/null; then
  exit 0
fi

# Keep the backup outside Nginx's directories: a copy left next to $CONF in a directory Nginx loads
# with a wildcard (sites-enabled/*) would be loaded too, and its duplicate directives fail nginx -t.
BACKUP="$(mktemp)"
trap 'rm -f "$TMP" "$BACKUP"' EXIT
HAD_CONF=false
if [[ -f "$CONF" ]]; then HAD_CONF=true; cp -p "$CONF" "$BACKUP"; fi
install -m 644 "$TMP" "$CONF"

if nginx -t 2>/dev/null; then
  systemctl reload nginx
  echo "Updated $CONF and reloaded Nginx."
else
  if [[ "$HAD_CONF" == true ]]; then install -m 644 "$BACKUP" "$CONF"; else rm -f "$CONF"; fi
  nginx -t || true
  echo "nginx -t failed; restored the previous config." >&2
  exit 1
fi
