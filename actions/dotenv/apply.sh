#!/usr/bin/env bash
# Runs on the server (piped to `bash -s` by actions/dotenv). Replaces the managed block in an env file with the
# block in $VALUES, leaving every other line as it is. Prints key names only, never values.
#   $1 the env file's absolute path   $2 the block's name   $3 "true" for a dry run
# The caller defines VALUES (the new block's lines) above this script.
set -euo pipefail

file=$1
name=$2
dry_run=$3
begin="# >>> BEGIN managed by GitHub Actions: ${name} >>>"
end="# <<< END managed by GitHub Actions: ${name} <<<"
key_pattern='^[[:space:]]*(export[[:space:]]+)?[A-Za-z_][A-Za-z0-9_]*='

fail() { echo "::error::$1"; exit 1; }

# The KEY names set in some lines.
keys_of() {
  printf '%s\n' "$1" | grep -E "$key_pattern" | sed -E 's/^[[:space:]]*(export[[:space:]]+)?([A-Za-z_][A-Za-z0-9_]*)=.*/\2/' | sort -u || true
}

# The line that sets KEY in some lines.
line_of() {
  printf '%s\n' "$2" | grep -E "^[[:space:]]*(export[[:space:]]+)?$1=" || true
}

[ -L "$file" ] && fail "${file} is a symlink: point path and file at the real file."
[ -d "$(dirname "$file")" ] || fail "$(dirname "$file") doesn't exist on the server."

# Read with a sentinel, so trailing newlines and blank lines survive $(...).
existing=''
if [ -f "$file" ]; then
  existing=$(cat "$file"; printf x)
  existing=${existing%x}
fi

begins=$(printf '%s' "$existing" | grep -cxF -- "$begin" || true)
ends=$(printf '%s' "$existing" | grep -cxF -- "$end" || true)
if [ "$begins" -gt 1 ] || [ "$ends" -gt 1 ] || [ "$begins" != "$ends" ]; then
  fail "${file} has ${begins} BEGIN and ${ends} END lines for the '${name}' block: fix it by hand, so there is one of each or none."
fi

if [ "$begins" -eq 1 ]; then
  # before and after keep their own lines exactly, blank lines included.
  before=$(printf '%s' "$existing" | awk -v b="$begin" '$0 == b { exit } { print }'; printf x)
  before=${before%x}
  old=$(printf '%s' "$existing" | awk -v b="$begin" -v e="$end" 'f && $0 == e { exit } f { print } $0 == b { f = 1 }')
  after=$(printf '%s' "$existing" | awk -v e="$end" 'f { print } $0 == e { f = 1 }'; printf x)
  after=${after%x}
else
  before=$existing
  old=''
  after=''
fi

# A managed key also set outside the block would be loaded twice, and which one wins depends on the loader.
outside=$(printf '%s\n%s\n' "$before" "$after")
conflicts=$(comm -12 <(keys_of "$VALUES") <(keys_of "$outside") | tr '\n' ' ')
if [ -n "${conflicts// /}" ]; then
  fail "${file} also sets ${conflicts}outside the managed block. Remove them there, or from the action's values."
fi

added=() changed=() removed=() unchanged=0
while IFS= read -r key; do
  [ -z "$key" ] && continue
  previous=$(line_of "$key" "$old")
  if [ -z "$previous" ]; then
    added+=("$key")
  elif [ "$previous" != "$(line_of "$key" "$VALUES")" ]; then
    changed+=("$key")
  else
    unchanged=$((unchanged + 1))
  fi
done < <(keys_of "$VALUES")
while IFS= read -r key; do
  [ -z "$key" ] && continue
  [ -z "$(line_of "$key" "$VALUES")" ] && removed+=("$key")
done < <(keys_of "$old")

echo "Managed block '${name}' in ${file}:"
echo "  added: ${added[*]:-none}"
echo "  changed: ${changed[*]:-none}"
echo "  removed: ${removed[*]:-none}"
echo "  unchanged: ${unchanged}"

block=$(printf '%s\n%s\n%s\n' "$begin" "$VALUES" "$end"; printf x)
block=${block%x}
if [ "$begins" -eq 1 ]; then
  # The block where it was, between the lines that were around it.
  content="${before}${block}${after}"
elif [ -n "$existing" ]; then
  # Appended after a blank line, the file's last line ended first if it wasn't.
  [ "${existing: -1}" != $'\n' ] && existing_end=$'\n' || existing_end=''
  content="${existing}${existing_end}"$'\n'"${block}"
else
  content=$block
fi

if [ "$content" == "$existing" ]; then
  echo "No changes."
  exit 0
fi

if [ "$dry_run" == 'true' ]; then
  echo "Dry run: ${file} was not changed."
  exit 0
fi

# Write a private temp file beside the env file, keep the file's mode, and move it into place in one step.
tmp=$(mktemp "$(dirname "$file")/.dotenv.XXXXXX")
trap 'rm -f "$tmp"' EXIT
if [ -f "$file" ]; then
  chmod "$(stat -c '%a' "$file")" "$tmp"
fi
printf '%s' "$content" > "$tmp"
mv -f "$tmp" "$file"
trap - EXIT
echo "Wrote ${file}."
