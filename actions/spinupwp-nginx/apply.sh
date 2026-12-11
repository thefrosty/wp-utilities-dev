#!/usr/bin/env bash
# Installs a deploy's Nginx include files for one SpinupWP site. Run as root (with sudo) on the
# server by actions/spinupwp-nginx, which uploads it with the files.
#
# Usage: apply.sh DOMAIN PREFIX CONF_DIR
#   CONF_DIR holds before/, server/, location/ and after/ with *.conf files. Each one is installed as
#   /etc/nginx/sites-available/DOMAIN/<dir>/PREFIX<name>.conf. Files starting with PREFIX that are no
#   longer in CONF_DIR are removed. Nothing else on the server is touched (SpinupWP's own files,
#   such as server/https.conf, don't start with PREFIX).
#
# Nginx is tested (nginx -t) and reloaded only when something changed. If the test fails, the
# previous files are put back and the script exits 1.

set -euo pipefail
shopt -s nullglob

domain=$1
prefix=$2
conf=$3

if [[ ! "$domain" =~ ^[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?(\.[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?)+$ || ! "$prefix" =~ ^[A-Za-z0-9_-]+$ ]]; then
  echo "::error::Invalid domain '${domain}' or prefix '${prefix}'."
  exit 1
fi

# The include directories SpinupWP adds to each site (https://spinupwp.com/doc/changing-nginx-settings/).
dirs=(before server location after)
site="/etc/nginx/sites-available/${domain}"

if [ ! -d "$site" ]; then
  echo "::error::${site} not found. Is ${domain} a SpinupWP site on this server?"
  exit 1
fi

current=$(mktemp -d)
wanted=$(mktemp -d)
trap 'rm -rf "$current" "$wanted"' EXIT

# Snapshot the files this action manages, and build the set it should leave.
for dir in "${dirs[@]}"; do
  mkdir -p "${current}/${dir}" "${wanted}/${dir}"
  for file in "${site}/${dir}/${prefix}"*.conf; do
    cp -p "$file" "${current}/${dir}/"
  done
  for file in "${conf}/${dir}/"*.conf; do
    if [ ! -d "${site}/${dir}" ]; then
      echo "::error::${site}/${dir} doesn't exist on the server, so ${dir}/$(basename "$file") can't be installed."
      exit 1
    fi
    cp "$file" "${wanted}/${dir}/${prefix}$(basename "$file")"
  done
done

if diff -r "$current" "$wanted" >/dev/null; then
  echo "Nginx includes for ${domain} are up to date; nothing to reload."
  exit 0
fi

# Replace this action's files (and only those) in each include directory.
install_set() {
  local from=$1 dir file
  for dir in "${dirs[@]}"; do
    [ -d "${site}/${dir}" ] || continue
    rm -f "${site}/${dir}/${prefix}"*.conf
    for file in "${from}/${dir}/"*.conf; do
      install -m 0644 -o root -g root "$file" "${site}/${dir}/$(basename "$file")"
    done
  done
}

# Summary: + added, ~ changed, - removed.
for dir in "${dirs[@]}"; do
  for file in "${wanted}/${dir}/"*.conf; do
    name=$(basename "$file")
    if [ ! -e "${current}/${dir}/${name}" ]; then
      echo "  + ${dir}/${name}"
    elif ! cmp -s "$file" "${current}/${dir}/${name}"; then
      echo "  ~ ${dir}/${name}"
    fi
  done
  for file in "${current}/${dir}/"*.conf; do
    [ -e "${wanted}/${dir}/$(basename "$file")" ] || echo "  - ${dir}/$(basename "$file")"
  done
done
install_set "$wanted"

if ! nginx -t; then
  echo "::error::nginx -t failed with the new include files; restoring the previous ones."
  install_set "$current"
  nginx -t
  exit 1
fi

service nginx reload
echo "Installed the Nginx includes for ${domain} and reloaded Nginx."
