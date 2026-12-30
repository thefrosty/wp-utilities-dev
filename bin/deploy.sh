#!/usr/bin/env bash
#
# Deploys a project from your own computer, for when GitHub Actions can't. It takes the same steps as the project's
# workflow with this package's deploy action (actions/deploy), and reads the rsync rules, the Composer setting and the
# after-deploy commands from that workflow, so there's no second copy to fall behind.
#
# It deploys what's merged on GitHub, not what's in your checkout. It lists what would change on the server, and asks.
#
# macOS ships Bash 3.2: no associative arrays, mapfile, ${var,,} or empty arrays here.

set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)

function usage() {
  cat <<'USAGE'
Usage: deploy.sh [options]

Run it from the project's directory. It needs these settings, from the environment or the project's .env (which must
not be in Git):

  DEPLOY_SSH   The server's sign-in: user@host, or a Host from ~/.ssh/config.
  DEPLOY_PATH  The project's absolute directory on the server.

  --dry-run          List what would change, and change nothing on the server.
  --yes              Don't ask before deploying.
  --ref=COMMIT       Deploy an older commit of the branch, instead of the newest.
  --branch=NAME      The branch to deploy (default: the repository's default branch).
  --workflow=PATH    The workflow to read (default: .github/workflows/deploy.yml).
  --list             List every file, also when there are many.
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

function step() {
  printf '\n==> %s\n' "$1"
}

# A setting from the environment, or else the project's .env.
function setting() {
  local value

  value=${!1:-}
  if [[ -z "$value" && -f "$PROJECT/.env" ]]; then
    value=$(sed -n "s/^[[:space:]]*$1=//p" "$PROJECT/.env" | tail -n 1 |
      sed -E "s/[[:space:]]+$//; s/^\"(.*)\"$/\1/; s/^'(.*)'$/\1/")
  fi
  printf '%s' "$value"
}

# One step of the workflow: from the "- " line that has the text, or the one above it, to the next step.
function workflow_step() {
  awk -v text="$1" '
    function flush() { if (found && !done) { printf "%s", block; done = 1 } block = ""; found = 0 }
    match($0, /^ *- (name|uses|run|id|if|with|env):/) { flush() }
    { block = block $0 "\n"; if (index($0, text)) found = 1 }
    END { flush() }
  ' "$TEMP/workflow.yml"
}

# The value of a key in the YAML on stdin: the rest of its line, or the block under "key: |" with its indent removed.
function yaml_value() {
  awk -v key="$1" '
    done { next }
    !found && $0 ~ "^ +(- )?" key ":" {
      found = 1
      match($0, /^ +/); indent = RLENGTH
      value = $0; sub("^ +(- )?" key ": *", "", value)
      if (value !~ /^[|>]/) {
        sub(/ +#.*$/, "", value); gsub(/^["\047]|["\047]$/, "", value)
        print value; done = 1
      }
      next
    }
    found {
      if ($0 ~ /^ *$/) { print ""; next }
      match($0, /^ */)
      if (RLENGTH <= indent) { done = 1; next }
      if (!block) block = RLENGTH
      print substr($0, block + 1)
    }
  '
}

# Replaces ${{ vars.NAME || 'default' }} with NAME's setting, or the default.
function fill_variables() {
  local text="$1" found name value
  local pattern="[$][{][{] *vars[.]([A-Z0-9_]+) *([|][|] *'([^']*)' *)?[}][}]"

  while [[ "$text" =~ $pattern ]]; do
    found=${BASH_REMATCH[0]}
    name=${BASH_REMATCH[1]}
    value=${BASH_REMATCH[3]:-}
    [[ -z "$(setting "$name")" ]] || value=$(setting "$name")
    [[ "$value" =~ ^[A-Za-z0-9._:/-]*$ ]] || error "$name has characters that aren't safe in a command."
    text=${text/"$found"/$value}
  done
  case "$text" in
  *'${{'*) error "$WORKFLOW has a GitHub value in its commands that this script can't fill in." ;;
  esac
  printf '%s' "$text"
}

# rsync says this about every directory it keeps because the server has files of its own there.
function hide_kept_directories() {
  awk '!/^cannot delete non-empty directory: /'
}

function finish() {
  local status=$?

  [[ -z "$TEMP" ]] || rm -rf "$TEMP"
  [[ -z "$LOCK" ]] || rm -rf "$LOCK"
  if [[ "$status" -ne 0 ]]; then
    case "$STAGE" in
    before) echo 'Stopped. Nothing was changed on the server.' >&2 ;;
    sync) echo "The copy didn't finish. The live site is probably unchanged, but it may have some new files: run the deploy again." >&2 ;;
    server) echo "The new files are on the server, but the steps after them didn't finish. Fix the error above, then run the deploy again." >&2 ;;
    esac
  fi
}

DRY_RUN=false
CONFIRMED=false
LIST=false
REF=''
BRANCH=''
WORKFLOW=.github/workflows/deploy.yml
TEMP=''
LOCK=''
STAGE=''
# With more files than this, only the directories are listed.
MANY_FILES=100

for argument in "$@"; do
  case "$argument" in
  --dry-run) DRY_RUN=true ;;
  --yes) CONFIRMED=true ;;
  --list) LIST=true ;;
  --ref=?*) REF=${argument#--ref=} ;;
  --branch=?*) BRANCH=${argument#--branch=} ;;
  --workflow=?*) WORKFLOW=${argument#--workflow=} ;;
  -h | --help)
    usage
    exit 0
    ;;
  *)
    usage >&2
    exit 2
    ;;
  esac
done

PROJECT=$(git rev-parse --show-toplevel 2>/dev/null) || error "Run this from a project's directory."
[[ -f "$PROJECT/composer.json" ]] || error "$PROJECT has no composer.json."
if git -C "$PROJECT" ls-files --error-unmatch .env >/dev/null 2>&1; then
  error 'The .env is in Git. Take it out first, because it has secrets.'
fi

REMOTE=$(setting DEPLOY_SSH)
REMOTE_PATH=$(setting DEPLOY_PATH)
REMOTE_PATH=${REMOTE_PATH%/}
[[ -n "$REMOTE" && -n "$REMOTE_PATH" ]] || error "Set DEPLOY_SSH and DEPLOY_PATH in the project's .env: see deploy.sh --help."
[[ "$REMOTE" =~ ^[A-Za-z0-9_][A-Za-z0-9._@-]*$ ]] || error 'DEPLOY_SSH must be user@host, or a Host from ~/.ssh/config.'
# rsync deletes what the project doesn't have, so only take a plain absolute path at least two directories deep.
[[ "$REMOTE_PATH" =~ ^(/[A-Za-z0-9._-]+){2,}$ && "$REMOTE_PATH" != *..* ]] ||
  error 'DEPLOY_PATH must be an absolute path at least two directories deep, such as /sites/example.com/files.'
SSH_OPTIONS='-o BatchMode=yes -o ConnectTimeout=15 -o ServerAliveInterval=30'

for tool in git ssh composer rsync; do
  command -v "$tool" >/dev/null || error "$tool isn't installed. On a Mac: brew install $tool"
done
# macOS's own rsync is another program, or a version from 2006.
[[ "$(rsync --version 2>/dev/null)" =~ ^rsync\ +version\ v?[3-9] ]] ||
  error "This needs rsync 3, which macOS doesn't come with. Run: brew install rsync (then open a new terminal)."

# In a terminal, Git opens some output in a viewer that waits for a key.
export GIT_PAGER=cat
# The same permissions on the server as from GitHub Actions, whatever this computer's default is.
umask 022
STAGE=before
trap finish EXIT
trap 'exit 130' INT
trap 'exit 143' TERM HUP

# One deploy of each project at a time.
lock="${TMPDIR:-/tmp}/deploy-$(printf '%s' "$REMOTE$REMOTE_PATH" | tr -c 'A-Za-z0-9.-' '-').lock"
if ! mkdir "$lock" 2>/dev/null; then
  other=$(cat "$lock/pid" 2>/dev/null || true)
  if [[ -z "$other" ]] || kill -0 "$other" 2>/dev/null; then
    error "Another deploy of this project is running. If it isn't, delete $lock and try again."
  fi
fi
LOCK=$lock
echo "$$" >"$LOCK/pid"
TEMP=$(mktemp -d "${TMPDIR:-/tmp}/deploy.XXXXXX")

if [[ -z "$BRANCH" ]]; then
  BRANCH=$(git -C "$PROJECT" ls-remote --symref origin HEAD | awk '/^ref:/ { sub("refs/heads/", "", $2); print $2 }')
  [[ -n "$BRANCH" ]] || error "Couldn't find the repository's default branch. Name it with --branch."
fi

step "Getting $BRANCH from GitHub"
git -C "$PROJECT" fetch --quiet origin "+refs/heads/$BRANCH:refs/remotes/origin/$BRANCH"
COMMIT=$(git -C "$PROJECT" rev-parse --verify --quiet "${REF:-origin/$BRANCH}^{commit}") || error "There's no commit $REF."
git -C "$PROJECT" merge-base --is-ancestor "$COMMIT" "origin/$BRANCH" ||
  error "$COMMIT isn't on $BRANCH. Only merged code can be deployed."
echo "Commit: $COMMIT"
git -C "$PROJECT" log -1 --format='%s (%ad)' --date=short "$COMMIT"

# A clean copy of the commit, so nothing uncommitted or ignored in the checkout is sent.
SOURCE="$TEMP/source"
git clone --quiet --shared --no-checkout "$PROJECT" "$SOURCE"
git -C "$SOURCE" -c advice.detachedHead=false checkout --quiet --detach "$COMMIT"

# Always the branch's newest rules, even for an older commit: they protect what's on the server today.
git -C "$PROJECT" show "origin/$BRANCH:$WORKFLOW" >"$TEMP/workflow.yml" 2>/dev/null || error "$BRANCH has no $WORKFLOW."
[[ "$(grep -cE 'uses: *[^ ]+/actions/deploy@' "$TEMP/workflow.yml")" -eq 1 ]] ||
  error "$WORKFLOW must have one step with the deploy action."
workflow_step '/actions/deploy@' >"$TEMP/deploy.yml"
[[ -z "$(yaml_value source <"$TEMP/deploy.yml")" ]] || error "$WORKFLOW sets source, which this script doesn't support."
# Without what such a step builds, rsync would delete it from the server.
if grep -qE '^[^#]*(npm|npx|pnpm|yarn) ' "$TEMP/workflow.yml"; then
  error "$WORKFLOW builds something with npm or yarn, which this script doesn't do."
fi
RULES="$TEMP/filter"
yaml_value filter <"$TEMP/deploy.yml" | sed '/^[[:space:]]*$/d' >"$RULES"
grep -qxF -- '- /.env' "$RULES" || error "The filter in $WORKFLOW doesn't have '- /.env' to protect the server's, or couldn't be read."
# The deploy action's own rules, after the project's: rsync uses the first match.
printf '%s\n' '- .git/' '- .github/' '- .claude/' '- node_modules/' >>"$RULES"
POST_DEPLOY=$(fill_variables "$(yaml_value post-deploy <"$TEMP/deploy.yml")")
ON_SERVER=$(yaml_value composer <"$TEMP/deploy.yml")
ON_SERVER=${ON_SERVER:-true}
[[ "$ON_SERVER" == true || "$ON_SERVER" == false ]] || error "Couldn't read composer from $WORKFLOW."
COMPOSER_COMMAND=$(fill_variables "$(yaml_value composer-command <"$TEMP/deploy.yml")")
COMPOSER_COMMAND=${COMPOSER_COMMAND:-composer install --no-dev --no-interaction --no-progress --optimize-autoloader --prefer-dist}
if [[ "$ON_SERVER" == true ]]; then
  echo '- /vendor/' >>"$RULES"
fi

step "Checking the server ($REMOTE)"
expected=$(awk -F '"' '!name && $2 == "name" { name = $4 } END { print name }' "$SOURCE/composer.json")
[[ -n "$expected" ]] || error 'composer.json has no name.'
# Composer writes the project's name in vendor/. composer.json isn't always on the server.
# shellcheck disable=SC2086 # The options are separate words.
installed=$(ssh -n $SSH_OPTIONS "$REMOTE" "cat '$REMOTE_PATH/vendor/composer/installed.php'") ||
  error "Couldn't read $REMOTE_PATH/vendor/composer/installed.php. Check that 'ssh $REMOTE' signs in without a password, and DEPLOY_PATH. The first deploy to a new server has to come from GitHub Actions."
actual=$(printf '%s\n' "$installed" | awk -F "'" '!name && $2 == "name" { name = $4 } END { print name }')
[[ "$actual" == "$expected" ]] ||
  error "$REMOTE_PATH has '${actual:-another project}', not '$expected'. Check DEPLOY_PATH: a deploy there would delete that project."
echo "$REMOTE_PATH has $actual."

# The server's Composer checks its own PHP extensions, so this computer doesn't need them.
composer_options="--working-dir=$SOURCE --no-interaction --no-progress --ignore-platform-req=ext-*"
if [[ "$ON_SERVER" == true ]]; then
  step 'Choosing the Composer versions'
  if [[ -f "$SOURCE/composer.lock" ]]; then
    composer_options=''
  else
    composer_options="update $composer_options --no-install --no-scripts"
  fi
else
  step 'Installing the Composer packages in a copy'
  if [[ -f "$SOURCE/composer.lock" ]]; then
    composer_options="install $composer_options --no-dev --optimize-autoloader"
  else
    composer_options="update $composer_options --no-dev --optimize-autoloader"
  fi
  # For the workflow's PHP version, and not this computer's. The change to composer.json isn't sent.
  php=$(yaml_value php-version <"$TEMP/workflow.yml")
  if [[ "$php" =~ ^[0-9]+[.][0-9]+$ ]] && ! composer config --working-dir="$SOURCE" platform.php >/dev/null 2>&1; then
    composer config --working-dir="$SOURCE" platform.php "$php.99"
  fi
fi
if [[ -n "$composer_options" ]]; then
  # shellcheck disable=SC2086 # The options are separate words. In quotes, "ext-*" would be too.
  if ! (set -f && composer $composer_options) >"$TEMP/composer.log" 2>&1; then
    cat "$TEMP/composer.log" >&2
    error 'Composer failed.'
  fi
  git -C "$SOURCE" checkout --quiet -- composer.json
fi
# The project's own script can't do this here: this package isn't in the copy, which has no development packages.
if [[ "$ON_SERVER" == false ]] && grep -q 'remove-dev-files[.]php' "$SOURCE/composer.json"; then
  (cd "$SOURCE" && php "$SCRIPT_DIR/remove-dev-files.php") ||
    error "Couldn't remove the packages' development files."
fi
echo 'Done.'

# The workflow's own check that nothing is missing, because rsync deletes from the server what isn't in the copy.
check=$(workflow_step 'name: Check the build' | yaml_value run)
if [[ -n "$check" ]]; then
  (cd "$SOURCE" && bash --noprofile --norc -euo pipefail -c "$check") || error 'The build has something missing.'
  echo 'The build is complete.'
fi

# Runs rsync with the deploy action's options, and any given here. --delay-updates uploads every changed file before it
# moves any into place, so visitors hardly ever meet a mix of old and new code.
function sync_files() {
  rsync -rlptDz --delay-updates --delete-after --filter="merge $RULES" -e "ssh $SSH_OPTIONS" "$@" \
    "$SOURCE/" "$REMOTE:$REMOTE_PATH/"
}

step 'What would change'
# By content: every file in a fresh copy has a new date, so dates alone would list them all.
sync_files --dry-run --checksum --itemize-changes >"$TEMP/changes.raw"
awk '
  /^[*]deleting/ { sub(/^[*]deleting +/, ""); print "delete   " $0; next }
  /^[<c][fL][+]/ { sub(/^[^ ]+ /, ""); print "add      " $0; next }
  /^[<c][fL]c/   { sub(/^[^ ]+ /, ""); print "change   " $0 }
' "$TEMP/changes.raw" >"$TEMP/changes"
if [[ "$LIST" == true || "$(wc -l <"$TEMP/changes")" -le "$MANY_FILES" ]]; then
  sed 's/^/  /' "$TEMP/changes"
else
  # The first three levels, such as wp-content/plugins/my-plugin/.
  awk '
    { what = $1; sub(/^[a-z]+ +/, ""); n = split($0, part, "/"); path = ""
      for (i = 1; i < n && i <= 3; i++) path = path part[i] "/"
      if (path == "") path = $0
      key = sprintf("%-8s %s", what, path); if (!(key in total)) order[++keys] = key; total[key]++ }
    END { for (i = 1; i <= keys; i++) printf "  %s (%d)\n", order[i], total[order[i]] }
  ' "$TEMP/changes"
  echo '  Add --list to see every file.'
fi
count() { grep -c "^$1 " "$TEMP/changes" || true; }
summary="$(count add) to add, $(count change) to change, $(count delete) to delete"
echo "Files: $summary."
[[ "$ON_SERVER" == false ]] || echo 'Then Composer installs the packages on the server.'
[[ -z "$POST_DEPLOY" ]] || printf 'Then these run there:\n%s\n' "$(printf '%s\n' "$POST_DEPLOY" | sed 's/^/  /')"

if [[ "$DRY_RUN" == true ]]; then
  printf '\nPreview only: nothing was changed on the server.\n'
  exit 0
fi

if [[ "$CONFIRMED" != true ]]; then
  [[ -t 0 ]] || error "There's no terminal to ask in. Add --yes to deploy without asking."
  printf '\nThis changes the live site. Type "deploy" to go on: '
  read -r answer || answer=''
  [[ "$answer" == deploy ]] || error 'Not deployed.'
fi

STAGE=sync
step 'Sending the files'
sync_files 2>&1 | hide_kept_directories
echo "Sent: $summary."

STAGE=server
if [[ "$ON_SERVER" == true || -n "$POST_DEPLOY" ]]; then
  step 'Running the commands on the server'
  # On stdin, so nothing in them is read by the login shell's command line. In braces, so Bash reads all of them before it
  # runs any, and a command that reads stdin can't swallow the rest.
  {
    echo 'set -euo pipefail'
    echo '{'
    printf 'cd %q\n' "$REMOTE_PATH"
    [[ "$ON_SERVER" == false ]] || printf '%s\n' "$COMPOSER_COMMAND"
    [[ -z "$POST_DEPLOY" ]] || printf '%s\n' "$POST_DEPLOY"
    echo '} </dev/null'
  } >"$TEMP/remote.sh"
  # shellcheck disable=SC2086 # The options are separate words.
  ssh $SSH_OPTIONS "$REMOTE" 'bash -s' <"$TEMP/remote.sh"
fi

printf '\nDeployed %s to %s.\n' "$(git -C "$SOURCE" rev-parse --short HEAD)" "$REMOTE_PATH"
