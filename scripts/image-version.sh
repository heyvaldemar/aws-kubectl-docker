#!/usr/bin/env bash
# The version an image built from this commit says it is, read from the
# changelog: the newest release there, and "+<commit>" after it while there are
# unreleased changes above it.
#
#   scripts/image-version.sh [<commit>] [<changelog>]
#
# The publish workflow puts it in org.opencontainers.image.version. A release
# names an image main has already built (scripts/plan-release.sh), so the image
# has to know its version before the release exists. Until 2.4.0 every image
# built from main said "latest" there.
set -euo pipefail
commit="${1:-}"
changelog="${2:-$(cd "$(dirname "$0")/.." && pwd)/CHANGELOG.md}"

newest="$(awk '/^## \[[0-9]+\.[0-9]+\.[0-9]+\] - /{ gsub(/[][]/, "", $2); print $2; exit }' "$changelog")"
if ! [[ "$newest" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "no release heading (## [1.2.3] - date) in ${changelog}" >&2
  exit 1
fi
unreleased="$(awk '/^## \[Unreleased\]/{ on = 1; next } /^## \[/{ exit } on && NF { print "yes"; exit }' "$changelog")"
if [ -n "$unreleased" ]; then
  echo "${newest}+${commit:0:7}"
else
  echo "$newest"
fi
