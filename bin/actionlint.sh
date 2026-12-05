#!/usr/bin/env bash

set -e

source "$(dirname "$0")/functions.sh"
echo 'Checking actionlint'

# Lints the changed GitHub Actions workflows (.github/workflows/*.yml|yaml) with actionlint
# (https://github.com/rhysd/actionlint). actionlint is a Go binary, so it isn't part of this Composer package:
# ACTIONLINT (a path) wins, then an `actionlint` on PATH, then a pinned release downloaded from GitHub (checksum
# verified) and cached under ${XDG_CACHE_HOME:-~/.cache}/wp-utilities-dev/actionlint/<version>/.
ACTIONLINT_VERSION="${ACTIONLINT_VERSION:-1.7.12}"
ACTIONLINT_RELEASES="https://github.com/rhysd/actionlint/releases/download"

workflowFiles=""
workflowFilesCount=0
for f in ${commitFiles}; do
	if [[ ! -e ${f} ]]; then
		continue
	fi
	if [[ ${f} =~ ^\.github/workflows/[^/]+\.ya?ml$ ]]; then
		workflowFilesCount=$((workflowFilesCount + 1))
		workflowFiles="$workflowFiles $f"
	fi
done
if [[ ${workflowFilesCount} == 0 ]]; then
	echo "No workflow files updated, nothing to check."
	exit 0
fi

workflowFiles=$(echo "${workflowFiles}" | xargs)
echo "Checking files: $workflowFiles"

# Print the sha256 of a file with whichever tool the OS has.
function sha256_of() {
	if command -v sha256sum >/dev/null 2>&1; then
		sha256sum "$1" | cut -d ' ' -f 1
	else
		shasum -a 256 "$1" | cut -d ' ' -f 1
	fi
}

# Download (once) and print the path of the pinned actionlint release for this OS/architecture.
function download_actionlint() {
	local os arch archive dir tmp expected actual
	case "$(uname -s)" in
	Linux) os="linux" ;;
	Darwin) os="darwin" ;;
	*) echo "actionlint: unsupported OS $(uname -s); install actionlint or set ACTIONLINT." >&2 && return 1 ;;
	esac
	case "$(uname -m)" in
	x86_64 | amd64) arch="amd64" ;;
	arm64 | aarch64) arch="arm64" ;;
	*) echo "actionlint: unsupported architecture $(uname -m); install actionlint or set ACTIONLINT." >&2 && return 1 ;;
	esac

	dir="${XDG_CACHE_HOME:-$HOME/.cache}/wp-utilities-dev/actionlint/${ACTIONLINT_VERSION}"
	if [[ -x "${dir}/actionlint" ]]; then
		echo "${dir}/actionlint"
		return 0
	fi

	archive="actionlint_${ACTIONLINT_VERSION}_${os}_${arch}.tar.gz"
	tmp=$(mktemp -d)
	echo "Downloading actionlint ${ACTIONLINT_VERSION} (${os}/${arch})" >&2
	curl -fsSL -o "${tmp}/${archive}" "${ACTIONLINT_RELEASES}/v${ACTIONLINT_VERSION}/${archive}"
	curl -fsSL -o "${tmp}/checksums.txt" \
		"${ACTIONLINT_RELEASES}/v${ACTIONLINT_VERSION}/actionlint_${ACTIONLINT_VERSION}_checksums.txt"

	expected=$(awk -v name="${archive}" '$2 == name { print $1 }' "${tmp}/checksums.txt")
	actual=$(sha256_of "${tmp}/${archive}")
	if [[ -z "${expected}" || "${expected}" != "${actual}" ]]; then
		rm -rf "${tmp}"
		echo "actionlint: checksum mismatch for ${archive}" >&2
		return 1
	fi

	tar -xzf "${tmp}/${archive}" -C "${tmp}" actionlint
	mkdir -p "${dir}"
	mv "${tmp}/actionlint" "${dir}/actionlint"
	chmod +x "${dir}/actionlint"
	rm -rf "${tmp}"
	echo "${dir}/actionlint"
}

if [[ -n "${ACTIONLINT}" ]]; then
	actionlint="${ACTIONLINT}"
elif command -v actionlint >/dev/null 2>&1; then
	actionlint=$(command -v actionlint)
else
	actionlint=$(download_actionlint)
fi

# Extra arguments are passed through, e.g. `-ignore 'pattern'` or `-shellcheck=` (actionlint runs shellcheck and
# pyflakes on `run:` scripts when they're on PATH).
# shellcheck disable=SC2086
"${actionlint}" "$@" ${workflowFiles}
