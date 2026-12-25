#!/usr/bin/env bash
# Publishes a GitHub release, and its tag, for a version.
# Run by actions/create-release/action.yml, which passes the inputs as environment variables.
set -euo pipefail

fail() {
  echo "::error::$1"
  exit 1
}

# release/1.2.3 and release/v1.2.3 are both version 1.2.3.
version=${VERSION:-${BRANCH##*/}}
version=${version#v}
[[ "$version" =~ ^[0-9]+(\.[0-9]+)*([.+-]?[0-9A-Za-z]+)*$ ]] ||
  fail "'${version}' isn't a version. Name the branch release/<version>, or set the version input."

if [ "${CHECK_VERSION:-true}" == 'true' ]; then
  main_file=$(grep -lE '^[[:space:]/*#@]*Plugin Name:' ./*.php 2> /dev/null | head -n 1 || true)
  [ -n "$main_file" ] || fail 'No PHP file has a "Plugin Name" header. Set check-version to false for a package.'

  header=$(sed -nE 's/^[[:space:]\/*#@]*Version:[[:space:]]*([^[:space:]]+).*/\1/p' "$main_file" | head -n 1)
  [ "$header" == "$version" ] ||
    fail "The release is ${version}, but the Version header in ${main_file#./} is ${header:-missing}."
fi

files=()
while read -r file; do
  [ -z "$file" ] && continue
  [ -f "$file" ] || fail "'${file}' doesn't exist."
  files+=("$file")
done <<< "${FILES:-}"

case "${TAG_PREFIX:-auto}" in
  auto)
    last_tag=$(gh api "repos/${REPOSITORY}/releases?per_page=10" --jq '[.[] | select(.draft | not)][0].tag_name // ""')
    [[ "$last_tag" =~ ^v[0-9] ]] && prefix='v' || prefix=''
    ;;
  v) prefix='v' ;;
  none) prefix='' ;;
  *) fail "tag-prefix must be auto, v or none, not '${TAG_PREFIX}'." ;;
esac

tag="${prefix}${version}"

# A version with letters, such as 1.2.3-RC1 or 1.2.3-beta.2, is a pre-release.
[[ "$version" =~ [A-Za-z] ]] && prerelease=true || prerelease=false

# matching-refs also finds 1.2.30 for 1.2.3.
existing=$(gh api "repos/${REPOSITORY}/git/matching-refs/tags/${tag}" --jq ".[] | select(.ref == \"refs/tags/${tag}\") | .ref")

if [ -n "$existing" ]; then
  tagged=$(gh api "repos/${REPOSITORY}/commits/${tag}" --jq .sha)
  [ "$tagged" == "$SHA" ] || fail "The tag ${tag} already exists, for another commit (${tagged})."
fi

# Running a job again after a later step failed: the release is already there.
if [ -n "$existing" ] && gh api "repos/${REPOSITORY}/releases/tags/${tag}" --silent 2> /dev/null; then
  echo "${tag} is already released."
else
  arguments=(--repo "$REPOSITORY" --target "$SHA" --generate-notes)
  [ "$prerelease" == 'false' ] || arguments+=(--prerelease)

  # With files, this makes a draft, uploads them and then publishes it, so nobody gets a release without its files.
  gh release create "$tag" ${files[@]+"${files[@]}"} "${arguments[@]}"
fi

{
  echo "tag=${tag}"
  echo "version=${version}"
  echo "prerelease=${prerelease}"
} >> "$GITHUB_OUTPUT"
