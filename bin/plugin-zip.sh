#!/usr/bin/env bash
#
# Builds a WordPress plugin's installable zip, with every file inside a directory named after the plugin.
#
# The files come from the last commit, without the ones .gitattributes marks as export-ignore: the same files Composer
# installs. The production Composer dependencies are installed next to them, in a temporary directory, so the project's
# own vendor/ directory doesn't change.
#
# The zip's autoloader is added after the ones that are already there ("prepend-autoloader": false), unless the plugin's
# composer.json sets that itself. Composer adds it before them by default, so every plugin would replace the packages of
# the site's own Composer install, and of the plugins before it.
#
# Without the directory, WordPress 7.1.4 and later give the plugin's folder a random name ("my-plugin-Q55G5BusYer3XBft"),
# so every upload is installed as another copy. Earlier versions named it after the zip file.

set -euo pipefail

function usage() {
  cat <<'USAGE'
Usage: plugin-zip.sh [options]

Run it from the plugin's root directory.

  --slug=NAME        The name of the zip file and of the directory in it (default: the current directory's name).
  --output=DIR       Where to write the zip file (default: build).
  --include=PATH     A file or directory that isn't in Git, such as a build step's output, or a development file that
                     the zip leaves out, such as assets/.htaccess. Repeatable.
  --exclude=PATH     A file or directory to leave out, such as vendor/acme/package/docs. Repeatable.
  --without=PACKAGE  A required Composer package to leave out, with its dependencies, because sites have it as a plugin of
                     its own, such as the plugin that this one extends. Repeatable.
  --version=VERSION  Fail unless the plugin's Version header is this version. A leading "v" is ignored.
  --versioned-copy   Also write NAME-VERSION.zip, for Git Updater.
USAGE
}

function error() {
  if [[ -n "${GITHUB_ACTIONS:-}" ]]; then
    echo "::error::$1" >&2
  else
    echo "Error: $1" >&2
  fi
  exit 1
}

# Paths are copied into, and deleted from, the temporary directory, so they can't point outside of it.
function check_path() {
  local path="${1%/}"

  if [[ -z "$path" || "$path" == /* || "/$path/" == */../* || "/$path/" == */./* ]]; then
    error "'$1' has to be a path inside the plugin."
  fi
}

# These have credentials or the project's history, so not even --include can add them.
function check_include() {
  case "/${1%/}/" in
  */.env/* | */.env.* | */.git/* | */.netrc/* | */.npmrc/* | */auth.json/*)
    error "'$1' can't be in a plugin's zip."
    ;;
  esac
}

# Takes a package out of the staged composer.json, and out of composer.lock if there is one.
function remove_package() {
  if ! php -r 'exit(isset(json_decode(file_get_contents($argv[1]), true)["require"][$argv[2]]) ? 0 : 1);' \
    "$PLUGIN/composer.json" "$1"; then
    error "composer.json doesn't require '$1'."
  fi

  if [[ -f "$PLUGIN/composer.lock" ]]; then
    composer remove "$1" --working-dir="$PLUGIN" --no-install --no-interaction --no-progress
  else
    composer remove "$1" --working-dir="$PLUGIN" --no-update --no-interaction
  fi
}

# Whether the staged composer.json says where its autoloader goes.
function has_autoloader_order() {
  php -r 'exit(isset(json_decode(file_get_contents($argv[1]), true)["config"]["prepend-autoloader"]) ? 0 : 1);' \
    "$PLUGIN/composer.json"
}

# Removes what a site doesn't need from a directory, but not the directory itself: hidden files and directories (.claude,
# .env, .git, .github, .idea, ...), and the configuration files of development tools.
function remove_development_files() {
  find "$1" -mindepth 1 \( -name '.*' -o -name '*.dist' -o -name '*.neon' -o -name '*.xml' -o -name auth.json \) \
    -prune -exec rm -rf {} +
}

EXCLUDES=()
EXPECTED_VERSION=''
INCLUDES=()
OUTPUT='build'
SLUG=$(basename "$PWD")
VERSIONED_COPY=false
WITHOUT=()

for arg in "$@"; do
  case $arg in
  --exclude=*) EXCLUDES+=("${arg#*=}") ;;
  --help) usage && exit 0 ;;
  --include=*) INCLUDES+=("${arg#*=}") ;;
  --output=*) OUTPUT="${arg#*=}" ;;
  --slug=*) SLUG="${arg#*=}" ;;
  --version=*) EXPECTED_VERSION="${arg#*=}" ;;
  --versioned-copy) VERSIONED_COPY=true ;;
  --without=*) WITHOUT+=("${arg#*=}") ;;
  *) usage >&2 && error "Unknown option: $arg" ;;
  esac
done

if [[ ! "$SLUG" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]]; then
  error "'$SLUG' isn't a valid plugin directory name."
fi

for path in ${INCLUDES[@]+"${INCLUDES[@]}"} ${EXCLUDES[@]+"${EXCLUDES[@]}"}; do
  check_path "$path"
done

for path in ${INCLUDES[@]+"${INCLUDES[@]}"}; do
  check_include "$path"
done

for package in ${WITHOUT[@]+"${WITHOUT[@]}"}; do
  if [[ ! "$package" =~ ^[a-z0-9]([a-z0-9._-]*)/[a-z0-9]([a-z0-9._-]*)$ ]]; then
    error "'$package' isn't a Composer package name."
  fi
done

STAGING=$(mktemp -d)
trap 'rm -rf "$STAGING"' EXIT
PLUGIN="$STAGING/$SLUG"

mkdir "$PLUGIN"
git archive HEAD | tar -x -C "$PLUGIN"

# The version, from the header of the plugin's main file.
MAIN_FILE=$(grep -lE '^[[:space:]/*#@]*Plugin Name:' "$PLUGIN"/*.php 2> /dev/null | head -n 1 || true)
if [[ -z "$MAIN_FILE" ]]; then
  error 'No PHP file in the root directory has a "Plugin Name" header.'
fi

VERSION=$(sed -nE 's/^[[:space:]\/*#@]*Version:[[:space:]]*([^[:space:]]+).*/\1/p' "$MAIN_FILE" | head -n 1)
if [[ -z "$VERSION" ]]; then
  error "$(basename "$MAIN_FILE") has no Version header."
fi

if [[ -n "$EXPECTED_VERSION" && "${EXPECTED_VERSION#v}" != "$VERSION" ]]; then
  error "The release is ${EXPECTED_VERSION#v}, but the Version header in $(basename "$MAIN_FILE") is $VERSION."
fi

# Composer needs composer.json, which is often export-ignored.
if git cat-file -e HEAD:composer.json 2> /dev/null; then
  git show HEAD:composer.json > "$PLUGIN/composer.json"
  composer_command='update'

  if git cat-file -e HEAD:composer.lock 2> /dev/null; then
    git show HEAD:composer.lock > "$PLUGIN/composer.lock"
    composer_command='install'
  fi

  for package in ${WITHOUT[@]+"${WITHOUT[@]}"}; do
    remove_package "$package"
  done

  if ! has_autoloader_order; then
    composer config prepend-autoloader false --working-dir="$PLUGIN"
  fi

  composer "$composer_command" --working-dir="$PLUGIN" --no-dev --optimize-autoloader --no-interaction --no-progress
fi

remove_development_files "$PLUGIN"
rm -rf "$PLUGIN"/{AGENTS.md,CLAUDE.md,GEMINI.md,composer.json,composer.lock,package.json,package-lock.json}

# After the development files are removed, so that a path that's named here is kept.
for path in ${INCLUDES[@]+"${INCLUDES[@]}"}; do
  path="${path%/}"

  if [[ ! -e "$path" ]]; then
    error "'$path' doesn't exist. Is there a build step that has to run first?"
  fi

  rm -rf "${PLUGIN:?}/$path"
  mkdir -p "$(dirname "$PLUGIN/$path")"
  cp -R "$path" "$PLUGIN/$path"
  remove_development_files "$PLUGIN/$path"
done

for path in ${EXCLUDES[@]+"${EXCLUDES[@]}"}; do
  rm -rf "${PLUGIN:?}/${path%/}"
done

mkdir -p "$OUTPUT"
OUTPUT=$(cd "$OUTPUT" && pwd)
rm -f "$OUTPUT/$SLUG.zip"
(cd "$STAGING" && zip -q -X -r "$OUTPUT/$SLUG.zip" "$SLUG")

if [[ "$VERSIONED_COPY" == true ]]; then
  cp "$OUTPUT/$SLUG.zip" "$OUTPUT/$SLUG-$VERSION.zip"
fi

if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
  echo "version=$VERSION" >> "$GITHUB_OUTPUT"
fi

echo "Built $OUTPUT/$SLUG.zip: $SLUG $VERSION, $(unzip -Z1 "$OUTPUT/$SLUG.zip" | grep -vc '/$') files"
