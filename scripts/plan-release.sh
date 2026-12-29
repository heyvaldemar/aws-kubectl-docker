#!/usr/bin/env bash
# What a release may name, decided before any tag moves.
#
#   IMAGE=heyvaldemar/aws-kubectl RELEASE_TAG=v2.4.0 COMMIT=<40 hex> \
#   RELEASES="$(git tag --list 'v*')" scripts/plan-release.sh
#
# A release builds nothing. Main has already built an image from the release's
# commit, tested it, compared it with the published one, signed it and given it
# provenance; the release gives that very digest its version. So a release tag
# passes the same checks as latest (its provenance names main too), and the
# weekly kube-<minor> tags are not touched by a release.
#
# It reads the registry and changes nothing. It stops when
#   - main has published no image from this commit. That was 2.3.4: a release on
#     GitHub with no image, because its commit said [skip ci];
#   - the image says it was built from another commit, or is another version;
#   - the version already names another image. Version tags are immutable;
#   - the registry's answer is anything but a digest or "not found". An error
#     is never read as "the tag is free".
#
# The moving tags (2.4 and 2) follow only the highest release of their line: a
# fix released for 2.3 after 2.4.0 does not take 2 back to 2.3.
# kube-v<kubectl> names the first release that shipped that kubectl and stays.
#
# To $GITHUB_OUTPUT: digest, major, version, tags (the names to create, one
# full reference per line, empty when a run again finds them all in place) and
# names (every name the digest must have when this is done).
set -euo pipefail

: "${IMAGE:?IMAGE is the repository on the registry}"
: "${RELEASE_TAG:?RELEASE_TAG is the tag of the release, v1.2.3}"
: "${COMMIT:?COMMIT is the commit the tag points at}"
: "${RELEASES:?RELEASES is every release tag of the repository, one per line}"
output="${GITHUB_OUTPUT:-/dev/stdout}"

stop() { echo "::error::$*"; exit 1; }

[[ "$RELEASE_TAG" =~ ^v([0-9]+)\.([0-9]+)\.([0-9]+)$ ]] || stop "${RELEASE_TAG} is not vMAJOR.MINOR.PATCH"
major="${BASH_REMATCH[1]}"
line="${major}.${BASH_REMATCH[2]}"
version="${RELEASE_TAG#v}"
[[ "$COMMIT" =~ ^[0-9a-f]{40}$ ]] || stop "${COMMIT} is not a full commit id"
grep -qxF "$RELEASE_TAG" <<< "$RELEASES" || stop "${RELEASE_TAG} is not among the repository's release tags"

errors="$(mktemp)"
trap 'rm -f "$errors"' EXIT

# named <tag>: NAMED is the digest the tag names, empty when there is no such tag.
named() {
  local ref="${IMAGE}:$1" pause
  for pause in ${REGISTRY_PAUSES:-10 30} last; do
    NAMED=""
    if NAMED="$(docker buildx imagetools inspect "$ref" --format '{{.Manifest.Digest}}' 2> "$errors")"; then
      [[ "$NAMED" =~ ^sha256:[0-9a-f]{64}$ ]] && return 0
      echo "0" > "$errors"
    elif grep -qF "${ref}: not found" "$errors"; then
      NAMED=""
      return 0
    fi
    [ "$pause" = last ] || sleep "$pause"
  done
  stop "the registry did not say what ${ref} names: $(tail -n 1 "$errors")"
}

# highest <line>: the highest release of 2 or of 2.4.
highest() {
  local pattern="^v${1//./\\.}(\\.[0-9]+)+\$"
  grep -E "$pattern" <<< "$RELEASES" | grep -E '^v[0-9]+\.[0-9]+\.[0-9]+$' | sort -V | tail -n 1
}

source="sha-${COMMIT:0:7}"
named "$source"
[ -n "$NAMED" ] || stop "NO IMAGE: main has published none from ${COMMIT} (there is no ${IMAGE}:${source}), so ${RELEASE_TAG} is a release nobody can pull. Publish this commit from main (Publish Docker Image, green), then run this job again. A commit that says [skip ci] is never published: release the next one."
digest="$NAMED"

config="$(docker buildx imagetools inspect "${IMAGE}@${digest}" --format '{{json .Image}}')"
# label <name>: what every architecture's label says, once if they agree.
label() { jq -r --arg name "$1" '[.. | objects | .Labels? // empty | .[$name] // "missing"] | unique | join(" ")' <<< "$config"; }
revision="$(label org.opencontainers.image.revision)"
[ "$revision" = "$COMMIT" ] || stop "${IMAGE}:${source} says it was built from ${revision:-nothing}, not from ${COMMIT}"
says="$(label org.opencontainers.image.version)"
[ "$says" = "$version" ] || stop "${IMAGE}:${source} says it is version ${says:-nothing}, not ${version}: the release's commit has to have ## [${version}] as the newest heading of CHANGELOG.md, with nothing left under [Unreleased]"
kubectl="$(label io.heyvaldemar.kubectl.version)"
[[ "$kubectl" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || stop "${IMAGE}:${source} names no kubectl version (${kubectl:-nothing})"

tags=""
names=""
name() {
  names="${names}${IMAGE}:$1"$'\n'
  if [ "$NAMED" = "$digest" ]; then
    echo "$1: names this image already"
  else
    tags="${tags}${IMAGE}:$1"$'\n'
    echo "$1: ${NAMED:-new}${NAMED:+ (moves)}"
  fi
}

echo "${RELEASE_TAG} is ${IMAGE}@${digest}, built by main from ${COMMIT}, kubectl ${kubectl}"
for tag in "$version" "v$version"; do
  named "$tag"
  [ -z "$NAMED" ] || [ "$NAMED" = "$digest" ] || stop "${IMAGE}:${tag} already names ${NAMED}; a version never moves"
  name "$tag"
done
for tag in "$line" "$major"; do
  top="$(highest "$tag")"
  if [ "$top" = "$RELEASE_TAG" ]; then
    named "$tag"
    name "$tag"
  else
    echo "${tag}: stays, ${top} is the highest release of that line"
  fi
done
named "kube-${kubectl}"
if [ -z "$NAMED" ] || [ "$NAMED" = "$digest" ]; then
  name "kube-${kubectl}"
else
  echo "kube-${kubectl}: stays on ${NAMED}, the first release that shipped it"
fi

{
  echo "digest=${digest}"
  echo "major=${major}"
  echo "version=${version}"
  echo "tags<<END_OF_TAGS"
  printf '%s' "$tags"
  echo "END_OF_TAGS"
  echo "names<<END_OF_NAMES"
  printf '%s' "$names"
  echo "END_OF_NAMES"
} >> "$output"
