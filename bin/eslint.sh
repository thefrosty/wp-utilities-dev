#!/usr/bin/env bash

set -e

source "$(dirname "$0")/functions.sh"
echo 'Checking ESLint'

# Which linter runs, first match wins:
#   1. JS_LINTER=eslint|standard forces one.
#   2. An ESLint flat config in the project (eslint.config.js/.mjs/.cjs/.ts/.mts/.cts) → `eslint`.
#      This is how neostandard (standard's successor) runs: it's an ESLint config with no CLI of its own.
#   3. Otherwise → `standard` (the original behaviour; configured by package.json's "standard" key).
ESLINT_CONFIGS=(eslint.config.js eslint.config.mjs eslint.config.cjs eslint.config.ts eslint.config.mts eslint.config.cts)

jsFiles=""
jsFilesCount=0
for f in ${commitFiles}; do
	if [[ ! -e ${f} ]]; then
		continue
	fi
	if [[ ${f} =~ \.(js|jsx|mjs|cjs)$ ]]; then
		jsFilesCount=$((jsFilesCount + 1))
		jsFiles="$jsFiles $f"
	fi
done
if [[ ${jsFilesCount} == 0 ]]; then
	echo "No JS files updated, nothing to check."
	exit 0
fi

jsFiles=$(echo "${jsFiles}" | xargs)
echo "Checking files: $jsFiles"

linter="${JS_LINTER:-}"
if [[ -z "$linter" ]]; then
	linter="standard"
	for config in "${ESLINT_CONFIGS[@]}"; do
		if [[ -f "$config" ]]; then
			linter="eslint"
			echo "Found $config"
			break
		fi
	done
fi

case "$linter" in
	eslint)
		echo "Linter: eslint"
		# --no-install: use the project's own ESLint (and its config's plugins), never a downloaded one.
		# --no-warn-ignored: changed files matching the config's ignores (vendored/minified JS) are skipped quietly.
		# shellcheck disable=SC2086
		npx --no-install eslint --no-warn-ignored ${jsFiles}
		;;
	standard)
		echo "Linter: standard"
		# shellcheck disable=SC2086
		npx standard ${jsFiles}
		;;
	*)
		echo "Unknown JS_LINTER '$linter': use 'eslint' or 'standard'."
		exit 1
		;;
esac
