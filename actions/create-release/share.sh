#!/usr/bin/env bash
# Adds a text about the release to the workflow run's summary, to copy or to open in X.
# Run by actions/create-release/action.yml, which passes the inputs as environment variables.
set -euo pipefail

name=$(sed -nE 's/^[[:space:]\/*#@]*Plugin Name:[[:space:]]*(.*[^[:space:]])[[:space:]]*$/\1/p' ./*.php 2> /dev/null | head -n 1 || true)
name=${name:-${REPOSITORY##*/}}
text=${SHARE_TEXT//'{name}'/"$name"}
text=${text//'{version}'/"$VERSION"}
url=${SHARE_URL:-${GITHUB_SERVER_URL}/${REPOSITORY}/releases/tag/${TAG}}
query=$(jq --null-input --raw-output --arg text "$text" --arg url "$url" '"text=\($text | @uri)&url=\($url | @uri)"')

cat >> "$GITHUB_STEP_SUMMARY" <<SUMMARY
### Share ${name} ${VERSION}

\`\`\`text
${text}
${url}
\`\`\`

Copy the text, or [open it in X](https://x.com/intent/post?${query}) with the post filled in.
SUMMARY
