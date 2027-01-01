#!/usr/bin/env bash
# Sends a release to a store's EDD download route: version, last updated date, changelog, requirements and the file.
# Run by actions/edd-release/action.yml, which passes the inputs as environment variables.
set -euo pipefail

fail() {
  echo "::error::$1"
  exit 1
}

[ -n "${STORE_URL:-}" ] || fail 'store-url is required.'
[[ "${DOWNLOAD_ID:-}" =~ ^[1-9][0-9]*$ ]] || fail 'download-id must be a download post ID.'
[ -n "${STORE_USER:-}" ] && [ -n "${STORE_PASSWORD:-}" ] || fail 'username and application-password are required.'
echo "::add-mask::${STORE_PASSWORD}"

# create-release's release, in a workflow that has no release event to read these from.
if [ -n "${RELEASE_TAG:-}" ]; then
  release=$(gh api "repos/${REPOSITORY}/releases/tags/${RELEASE_TAG}") || fail "There's no release ${RELEASE_TAG}."
  TAG=$RELEASE_TAG
  RELEASE_BODY=$(jq -r '.body // ""' <<< "$release")
  PUBLISHED_AT=$(jq -r .published_at <<< "$release")
  RELEASE_URL=$(jq -r .html_url <<< "$release")
fi

version=${VERSION:-${TAG#v}}
[ -n "$version" ] || fail 'No version: set the version input, or run the action for a release.'

if [ -n "${PUBLISHED_AT:-}" ]; then
  last_updated=$(date -u -d "$PUBLISHED_AT" +%F)
else
  last_updated=$(date -u +%F)
fi

# Text fields go in with --form-string, so a value starting with @ or < isn't read as a file name.
fields=(--form-string "version=${version}" --form-string "last_updated=${last_updated}")

# Where the release came from, for the store's records (an activity log, for example).
fields+=(--form-string "repository=${REPOSITORY}")
if [ -n "${RELEASE_URL:-}" ]; then
  fields+=(--form-string "release_url=${RELEASE_URL}")
fi

# The section of a changelog file for a version: the lines under its heading (`## 1.2.3`, `## [1.2.3] - 2026-12-24`,
# `## v1.2.3`…) up to the next heading of the same or a higher level, without the blank lines around them.
changelog_section() {
  awk -v version="$2" '
    function level(line) { match(line, /^#+/); return RLENGTH }
    BEGIN {
      escaped = version
      gsub(/[][\\.+*?(){}|^$]/, "\\\\&", escaped)
      heading = "^#+[[:space:]]+\\[?v?" escaped "(\\]|:|[[:space:]]|$)"
    }
    found && /^#+[[:space:]]/ && level($0) <= depth { exit }
    found { lines[++count] = $0; if ($0 ~ /[^[:space:]]/) { if (!first) first = count; last = count }; next }
    $0 ~ heading { found = 1; depth = level($0) }
    END { for (i = first; first && i <= last; i++) print lines[i] }
  ' "$1"
}

# The changelog: the changelog input, else the version's section of the changelog file (which has no links to tags or
# compare views, unlike GitHub's generated release notes), else the release notes.
changelog_source=${CHANGELOG_SOURCE:-auto}
case "$changelog_source" in
  auto | file | release | none) ;;
  *) fail "changelog-source must be auto, file, release or none, not '${changelog_source}'." ;;
esac
if [ -z "${CHANGELOG:-}" ] && { [ "$changelog_source" = auto ] || [ "$changelog_source" = file ]; }; then
  if [ -n "${CHANGELOG_FILE:-}" ] && [ -f "$CHANGELOG_FILE" ]; then
    CHANGELOG=$(changelog_section "$CHANGELOG_FILE" "$version")
    if [ -n "$CHANGELOG" ]; then
      echo "Changelog: the ${version} section of ${CHANGELOG_FILE}."
    elif [ "$changelog_source" = file ]; then
      fail "${CHANGELOG_FILE} has no section for ${version}, e.g. a '## ${version}' heading."
    else
      echo "::notice::${CHANGELOG_FILE} has no section for ${version}: sending the release notes."
    fi
  elif [ "$changelog_source" = file ]; then
    fail "changelog-source is file, but there's no ${CHANGELOG_FILE:-changelog file} in $(pwd)."
  fi
fi
if [ -z "${CHANGELOG:-}" ] && { [ "$changelog_source" = auto ] || [ "$changelog_source" = release ]; }; then
  CHANGELOG=${RELEASE_BODY:-}
  [ -z "$CHANGELOG" ] || echo 'Changelog: the release notes.'
fi

if [ -n "${CHANGELOG:-}" ]; then
  # EDD Software Licensing shows the changelog as HTML: GitHub renders the Markdown the way the release page does.
  changelog=$(gh api markdown -f text="$CHANGELOG" -f mode=gfm -f context="$REPOSITORY") ||
    fail 'Could not turn the changelog into HTML with the GitHub Markdown API.'
  fields+=(--form-string "changelog=${changelog}")
fi

# A plugin header value, e.g. `header 'Requires PHP' file.php`, or nothing.
header() {
  grep -m1 -iE "^[[:space:]/*#@]*${1}:" "$2" 2>/dev/null | sed -E "s/^[^:]*:[[:space:]]*//; s/[[:space:]]*(\*\/)?[[:space:]]*\$//" || true
}

if [ "${REQUIREMENTS:-true}" == 'true' ]; then
  plugin_file=${PLUGIN_FILE:-}
  if [ -z "$plugin_file" ]; then
    plugin_file=$(grep -l -m1 -iE '^[[:space:]/*#@]*Plugin Name:' ./*.php 2>/dev/null | head -n1 || true)
  fi
  [ -n "$plugin_file" ] && [ -f "$plugin_file" ] || fail 'No plugin file with a Plugin Name header: set plugin-file, or requirements: false.'

  requires_php=$(header 'Requires PHP' "$plugin_file")
  requires_wp=$(header 'Requires at least' "$plugin_file")
  tested_up_to=$(header 'Tested up to' "$plugin_file")
  if [ -z "$tested_up_to" ] && [ -f readme.txt ]; then
    tested_up_to=$(header 'Tested up to' readme.txt)
  fi

  echo "Requirements from ${plugin_file}: PHP '${requires_php}', WordPress '${requires_wp}', tested up to '${tested_up_to}'."
  fields+=(--form-string "requires_php=${requires_php}" --form-string "requires_wp=${requires_wp}")
  fields+=(--form-string "tested_up_to=${tested_up_to}")
fi

fields+=(--form-string "file_mode=${FILE_MODE}")
case "$FILE_MODE" in
  link)
    file_url=${FILE_URL:-"${SERVER_URL}/${REPOSITORY}/releases/download/${TAG}/${SLUG}.zip"}
    [[ "$file_url" == https://* ]] || fail "file-url must be an https URL: ${file_url}"
    fields+=(--form-string "file_url=${file_url}")
    echo "Download file: ${file_url}"
    ;;
  upload)
    [ -n "${FILE:-}" ] && [ -f "$FILE" ] || fail "file-mode upload needs the zip's path in file: '${FILE:-}' isn't a file."
    fields+=(-F "file=@${FILE};type=application/zip")
    echo "Download file: uploading ${FILE##*/} ($(wc -c < "$FILE") bytes)"
    ;;
  none)
    ;;
  *)
    fail "file-mode must be link, upload or none, not '${FILE_MODE}'."
    ;;
esac

# Without a name, the store keeps the file's current name (a new file gets the zip's name).
if [ "$FILE_MODE" != 'none' ] && [ -n "${FILE_NAME:-}" ]; then
  fields+=(--form-string "file_name=${FILE_NAME}")
fi

endpoint="${STORE_URL%/}/wp-json/${ROUTE#/}"
endpoint="${endpoint%/}/${DOWNLOAD_ID}"
response=$(mktemp)
trap 'rm -f "$response"' EXIT

# The password goes to curl on stdin as a config line, so it isn't in the process list.
credentials="${STORE_USER}:${STORE_PASSWORD}"
credentials=${credentials//\\/\\\\}
credentials=${credentials//\"/\\\"}
status=$(printf 'user = "%s"\n' "$credentials" |
  curl --config - --silent --show-error --output "$response" --write-out '%{http_code}' \
    --retry 2 --max-time 300 "${fields[@]}" "$endpoint") || fail "Could not reach ${endpoint}."

{
  echo 'response<<EDD_RELEASE_RESPONSE'
  cat "$response"
  echo
  echo 'EDD_RELEASE_RESPONSE'
} >> "$GITHUB_OUTPUT"

if [[ "$status" != 2* ]]; then
  cat "$response"
  echo
  fail "The store answered HTTP ${status} for download ${DOWNLOAD_ID}."
fi

echo "Download ${DOWNLOAD_ID} updated to ${version} (HTTP ${status})."
cat "$response"
echo
