#!/usr/bin/env bash

set -e

source "$(dirname "$0")/functions.sh"
echo 'Checking Stylelint'

# Lints the changed stylesheets (.css, .scss) with the project's own Stylelint and config
# (e.g. stylelint.config.mjs extending stylelint-config-standard). --no-install: never a downloaded Stylelint.
cssFiles=""
cssFilesCount=0
for f in ${commitFiles}; do
	if [[ ! -e ${f} ]]; then
		continue
	fi
	if [[ ${f} =~ \.(css|scss)$ ]]; then
		cssFilesCount=$((cssFilesCount + 1))
		cssFiles="$cssFiles $f"
	fi
done
if [[ ${cssFilesCount} == 0 ]]; then
	echo "No CSS files updated, nothing to check."
	exit 0
fi

cssFiles=$(echo "${cssFiles}" | xargs)
echo "Checking files: $cssFiles"

# --allow-empty-input: every changed file may match the config's ignoreFiles (vendored/minified CSS).
# shellcheck disable=SC2086
npx --no-install stylelint --allow-empty-input ${cssFiles}
