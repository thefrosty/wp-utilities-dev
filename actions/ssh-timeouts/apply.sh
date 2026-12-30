#!/usr/bin/env bash
# Installs this action's sshd drop-in with SSH timeout settings. Run as root (with sudo) on the server
# by actions/ssh-timeouts, which uploads it.
#
# Usage: apply.sh FILE_NAME REMOVE CLIENT_ALIVE_INTERVAL CLIENT_ALIVE_COUNT_MAX CHANNEL_TIMEOUT \
#          UNUSED_CONNECTION_TIMEOUT LOGIN_GRACE_TIME
#   Writes /etc/ssh/sshd_config.d/FILE_NAME with each setting that isn't empty. REMOVE=true removes the
#   file instead. Nothing else in /etc/ssh is touched.
#
# sshd is tested (sshd -t) and reloaded only when the file changed. If the test fails, the previous
# file is put back and the script exits 1. sshd keeps the first value it reads for most settings, so
# the effective values (sshd -T) are compared with the file's and a warning names any that differ.

set -euo pipefail

file_name=$1
remove=$2
client_alive_interval=$3
client_alive_count_max=$4
channel_timeout=$5
unused_connection_timeout=$6
login_grace_time=$7

config_dir=/etc/ssh/sshd_config.d
main_config=/etc/ssh/sshd_config
target="${config_dir}/${file_name}"
sshd_bin=$(command -v sshd || echo /usr/sbin/sshd)

fail() {
  echo "::error::$1"
  exit 1
}

[[ "$file_name" =~ ^[A-Za-z0-9._-]+\.conf$ ]] || fail "Invalid file name '${file_name}'."
[ -x "$sshd_bin" ] || fail "sshd not found on the server."
[ -d "$config_dir" ] || fail "${config_dir} not found: this server's OpenSSH doesn't use drop-in files."
grep -Eqi "^[[:space:]]*Include[[:space:]]+${config_dir}/\*\.conf" "$main_config" ||
  fail "${main_config} doesn't include ${config_dir}/*.conf, so a drop-in file wouldn't be read."

wanted=$(mktemp)
backup=$(mktemp)
trap 'rm -f "$wanted" "$backup"' EXIT

# keyword -> value, in the order they're written. Empty values are left out (sshd's default applies).
settings=(
  "ClientAliveInterval=${client_alive_interval}"
  "ClientAliveCountMax=${client_alive_count_max}"
  "ChannelTimeout=${channel_timeout}"
  "UnusedConnectionTimeout=${unused_connection_timeout}"
  "LoginGraceTime=${login_grace_time}"
)

if [ "$remove" != 'true' ]; then
  {
    echo '# Managed by thefrosty/wp-utilities-dev/actions/ssh-timeouts. Changes here are overwritten.'
    for setting in "${settings[@]}"; do
      [ -n "${setting#*=}" ] && echo "${setting%%=*} ${setting#*=}"
    done
  } > "$wanted"
  grep -qv '^#' "$wanted" || fail "No settings to write: set at least one input, or remove: true."
fi

had_file=false
if [ -e "$target" ]; then
  had_file=true
  cp -p "$target" "$backup"
fi

if [ "$remove" = 'true' ]; then
  if [ "$had_file" = false ]; then
    echo "${target} isn't there; nothing to remove."
    exit 0
  fi
  rm -f "$target"
  echo "  - ${target}"
elif [ "$had_file" = true ] && cmp -s "$wanted" "$target"; then
  echo "${target} is up to date; nothing to reload."
  exit 0
else
  install -m 0644 -o root -g root "$wanted" "$target"
  [ "$had_file" = true ] && echo "  ~ ${target}" || echo "  + ${target}"
  sed 's/^/      /' "$target"
fi

if ! "$sshd_bin" -t; then
  if [ "$had_file" = true ]; then
    install -m 0644 -o root -g root "$backup" "$target"
  else
    rm -f "$target"
  fi
  fail "sshd -t failed with the new settings, so the previous file is back. ChannelTimeout and UnusedConnectionTimeout need OpenSSH 9.2 or later."
fi

# Settings another file (or the main config, before its Include line) already set win over this file.
# sshd -T prints the effective values; only the plain numbers are compared (it rewrites durations).
if [ "$remove" != 'true' ]; then
  effective=$("$sshd_bin" -T 2>/dev/null || true)
  for setting in "${settings[@]}"; do
    key=${setting%%=*}
    value=${setting#*=}
    [ -n "$value" ] || continue
    actual=$(printf '%s\n' "$effective" | awk -v k="${key,,}" '$1 == k { $1 = ""; sub(/^ /, ""); print; exit }')
    echo "  effective ${key}: ${actual:-unknown}"
    if [[ "$value" =~ ^[0-9]+$ && "$actual" != "$value" ]]; then
      echo "::warning::${key} is '${actual}', not '${value}': it's set earlier in ${main_config} or in a drop-in that sorts before ${file_name}."
    fi
  done
fi

# Ubuntu names the service ssh; others sshd. With socket activation (Ubuntu 24.04) the service may not be
# running, and the next connection starts sshd with the new settings anyway. Open sessions stay up.
for service in ssh sshd; do
  if systemctl is-active --quiet "$service" 2>/dev/null; then
    systemctl reload "$service"
    echo "Reloaded ${service}. New SSH connections use the new settings; open sessions keep theirs."
    exit 0
  fi
done
echo "sshd isn't running as a service right now; new connections will use the new settings."
