#!/usr/bin/env bash
# Naming a release, shown each thing it must refuse or leave alone.
#
#   REG=localhost:5000 tests/release-plants.sh
#
# release-image.yml gives a release's version to the image main has already
# built. This runs the same two scripts, scripts/plan-release.sh and
# scripts/tag-digest.sh, against a registry on the runner that holds one-file
# images with the labels the publish workflow sets. Nothing reaches Docker Hub.
#
#   a release       every name it should have, on the digest main built; 2.3,
#                   latest and kube-1.38 stay; a second run changes nothing
#   no image        main never published the commit (2.3.4, [skip ci])
#   another commit  the image's label names another commit
#   another version the changelog of that commit was not the release's
#   a taken version 2.4.0 already names another image
#   an older line   2.3.5 after 2.4.0 does not take 2 back
#   a taken kubectl kube-v1.38.0 stays on the first image that shipped it
#   no answer       a registry that does not answer is not "the tag is free"
#   an odd tag      a release that is not vMAJOR.MINOR.PATCH
set -euo pipefail

cd "$(dirname "$0")/.."
reg="${REG:-localhost:5000}"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
export SIGNING_LOG="$work/signing.log"
accept='application/vnd.oci.image.index.v1+json, application/vnd.docker.distribution.manifest.list.v2+json, application/vnd.oci.image.manifest.v1+json, application/vnd.docker.distribution.manifest.v2+json'
A=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
B=bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb

digest_of() {
  curl -sS -I --max-time 10 -H "Accept: ${accept}" "http://${reg}/v2/$1/manifests/$2" \
    | tr -d '\r' | awk 'tolower($1) == "docker-content-digest:" { print $2 }'
}

# push <repo> <commit> <version> <kubectl> <tag>...: a one-file image with the
# labels the publish workflow sets, under those tags.
push() {
  local repo=$1 commit=$2 version=$3 kubectl=$4 ctx tag
  shift 4
  ctx="$(mktemp -d)"
  printf '%s\n' "$repo $commit $version" > "$ctx/plant"
  printf 'FROM scratch\nCOPY plant /plant\n' > "$ctx/Dockerfile"
  docker build -q --provenance=false --sbom=false -t "${reg}/${repo}:$1" \
    --label "org.opencontainers.image.revision=${commit}" \
    --label "org.opencontainers.image.version=${version}" \
    --label "io.heyvaldemar.kubectl.version=${kubectl}" "$ctx" > /dev/null
  for tag in "$@"; do
    docker tag "${reg}/${repo}:$1" "${reg}/${repo}:${tag}"
    docker push -q "${reg}/${repo}:${tag}" > /dev/null
  done
  rm -rf "$ctx"
}

# plan <repo> <release tag> <commit> <releases>: runs the planner; its output
# goes to $work/out, what it says to $work/said.
plan() {
  : > "$work/out"
  IMAGE="${IMAGE_OVERRIDE:-${reg}/$1}" RELEASE_TAG=$2 COMMIT=$3 RELEASES=$4 REGISTRY_PAUSES=1 \
    GITHUB_OUTPUT="$work/out" scripts/plan-release.sh > "$work/said" 2>&1
}
# lines <key>: a multi-line output of the last plan.
lines() { awk -v key="$1<<" 'on && /^END_OF_/ { exit } on { print } index($0, key) == 1 { on = 1 }' "$work/out"; }
value() { sed -n "s/^$1=//p" "$work/out"; }

missed=0
expect() {
  if "${@:2}"; then echo "  ok      $1"; else echo "  MISSED  $1"; sed 's/^/          /' "$work/said"; missed=1; fi
}
refused() { ! plan "${@:2}" && grep -qF -- "$1" "$work/said" && [ ! -s "$work/out" ]; }
same() { [ "$1" = "$2" ]; }
said() { grep -qF -- "$1" "$work/said"; }
refs() { local repo=$1; shift; printf "${reg}/${repo}:%s\n" "$@"; }

releases=$'v2.3.3\nv2.3.4\nv2.4.0'

echo "a release"
push release "$B" 2.3.3 v1.37.3 2.3.3 2.3 2
push release "$A" 2.4.0 v1.38.0 "sha-${A:0:7}" latest kube-1.38
old="$(digest_of release 2)"
new="$(digest_of release latest)"
expect "it is planned" plan release v2.4.0 "$A" "$releases"
expect "on the digest main built" same "$(value digest)" "$new"
expect "with these names and no other" same "$(lines tags)" "$(refs release 2.4.0 v2.4.0 2.4 2 kube-v1.38.0)"
expect "in the line of 2" same "$(value major)" 2
IMAGE="${reg}/release" DIGEST="$new" TAGS="$(lines tags)" scripts/tag-digest.sh > "$work/said" 2>&1 || missed=1
for tag in 2.4.0 v2.4.0 2.4 2 kube-v1.38.0 latest kube-1.38; do
  expect "$tag names it" same "$(digest_of release "$tag")" "$new"
done
expect "2.3 and 2.3.3 stay" same "$(digest_of release 2.3) $(digest_of release 2.3.3)" "$old $old"
expect "a second run is planned" plan release v2.4.0 "$A" "$releases"
expect "and has nothing left to name" same "$(lines tags)" ""
expect "and still checks every name" same "$(lines names)" "$(refs release 2.4.0 v2.4.0 2.4 2 kube-v1.38.0)"

echo "no image"
expect "refused, and says why" refused "NO IMAGE" release v2.4.0 cccccccccccccccccccccccccccccccccccccccc "$releases"

echo "another commit"
push other-commit "$B" 2.4.0 v1.38.0 "sha-${A:0:7}"
expect "refused" refused "was built from ${B}" other-commit v2.4.0 "$A" "$releases"

echo "another version"
push other-version "$A" "2.3.4+${A:0:7}" v1.38.0 "sha-${A:0:7}"
expect "refused" refused "says it is version 2.3.4+${A:0:7}, not 2.4.0" other-version v2.4.0 "$A" "$releases"

echo "a taken version"
push taken "$B" 2.4.0 v1.38.0 2.4.0
push taken "$A" 2.4.0 v1.38.0 "sha-${A:0:7}"
expect "refused" refused "a version never moves" taken v2.4.0 "$A" "$releases"

echo "an older line"
push older "$B" 2.4.0 v1.38.0 2.4.0 2.4 2
push older "$A" 2.3.5 v1.37.4 "sha-${A:0:7}"
expect "it is planned" plan older v2.3.5 "$A" "${releases}"$'\nv2.3.5'
expect "2.3 follows it, 2 stays" same "$(lines tags)" "$(refs older 2.3.5 v2.3.5 2.3 kube-v1.37.4)"
expect "and says why" said "2: stays, v2.4.0 is the highest release of that line"

echo "a taken kubectl"
push kubectl "$B" 2.4.0 v1.38.0 2.4.0 kube-v1.38.0
push kubectl "$A" 2.4.1 v1.38.0 "sha-${A:0:7}"
expect "it is planned" plan kubectl v2.4.1 "$A" "${releases}"$'\nv2.4.1'
expect "kube-v1.38.0 is not among the names" same "$(lines names)" "$(refs kubectl 2.4.1 v2.4.1 2.4 2)"

echo "no answer"
IMAGE_OVERRIDE=localhost:9/release
expect "refused, not taken for a free tag" refused "did not say what" release v2.4.0 "$A" "$releases"
unset IMAGE_OVERRIDE

echo "an odd tag"
expect "refused" refused "is not vMAJOR.MINOR.PATCH" release v2.4 "$A" "$releases"

echo "the version an image says it is"
printf '# Changelog\n\n## [Unreleased]\n\n## [2.4.0] - 2026-12-29\n\n- a\n\n## [2.3.4] - 2026-12-08\n' > "$work/released.md"
printf '# Changelog\n\n## [Unreleased]\n\n- b\n\n## [2.4.0] - 2026-12-29\n\n- a\n' > "$work/ahead.md"
printf '# Changelog\n\n## [Unreleased]\n\n- b\n' > "$work/none.md"
: > "$work/said"
expect "a release's commit says the release" same "$(scripts/image-version.sh "$A" "$work/released.md")" 2.4.0
expect "a commit after it says so" same "$(scripts/image-version.sh "$A" "$work/ahead.md")" "2.4.0+${A:0:7}"
none() { ! scripts/image-version.sh "$A" "$work/none.md" > "$work/said" 2>&1; }
expect "a changelog with no release is an error" none

if [ "$missed" != 0 ]; then
  echo "::error::naming a release did something it must not (MISSED above)"
  exit 1
fi
echo "a release names what main built, and nothing it must leave alone"
