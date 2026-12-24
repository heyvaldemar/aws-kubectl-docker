#!/usr/bin/env bash
# Does the image say whose software is in it?
#
#   tests/licences-test.sh <image>
#
# Kept the same in heyvaldemar/aws-kubectl-docker, kubectl-docker and
# os-shell-docker.
#
# A program on the image's PATH comes from the distribution's base image, from
# one of its packages, which installs its own licence under /usr/share/doc, or
# from somewhere else: a release the Dockerfile downloads or builds.
# tests/licences.tsv names every program of the third kind, the directory in
# the image that holds its licence, and the licence's SPDX name. This fails
# when:
#
#   - a program neither the base image nor a package brought is not in that
#     list, so somebody added one and not its licence;
#   - the list names a program the image does not have;
#   - the directory holds no LICENSE file, or the text of another licence;
#   - org.opencontainers.image.licenses is anything but MIT, for this
#     repository's own files, and the licences in the list. The label is
#     checked twice: on the image, and in publish.yml, which sets it again over
#     the Dockerfile's when the image is published.
set -euo pipefail
IMAGE="${1:?usage: licences-test.sh <image>}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LIST="$ROOT/tests/licences.tsv"
fail=0
bad() { echo "FAIL: $*" >&2; fail=1; }
ok() { echo "OK: $*"; }
sh_in() { docker run --rm --entrypoint sh "$IMAGE" -c "$1"; }
entries() { grep -vE '^[[:space:]]*(#|$)' "$LIST"; }

# The base image, by the first layer: of the images the Dockerfile starts a
# stage from, the one this image begins with. What it carries is the
# distribution's, packaged or not (Debian puts a policy-rc.d there itself,
# Ubuntu its Pebble), and is not this repository's to name.
layer() { docker image inspect -f '{{index .RootFS.Layers 0}}' "$1"; }
base=""
while read -r ref; do
  docker image inspect "$ref" >/dev/null 2>&1 || docker pull -q "$ref" >/dev/null
  if [ "$(layer "$ref")" = "$(layer "$IMAGE")" ]; then base="$ref"; break; fi
done < <(sed -nE 's/^FROM (--platform=[^ ]+ )?([^ ]+@sha256:[0-9a-f]{64}).*/\2/p' "$ROOT/Dockerfile" | sort -u)
[ -n "$base" ] || { echo "FAIL: $IMAGE begins with none of the images its Dockerfile names" >&2; exit 1; }

# unowned IMAGE: every program on PATH, by the file its links end at, less the
# files the package database lists, each with its sha256. The leading /usr is
# taken off both sides: /bin and /usr/bin are one directory, and packages name
# either.
unowned() {
  # shellcheck disable=SC2016  # expanded by the container's shell, not this one
  docker run --rm --entrypoint sh "$1" -c '
    set -e
    export LC_ALL=C
    tab="$(printf "\t")"
    cat /var/lib/dpkg/info/*.list | sed "s#^/usr/#/#" | sort -u > /tmp/owned
    old="$IFS"; IFS=:; set -- $PATH; IFS="$old"
    for dir in "$@"; do
      [ -d "$dir" ] || continue
      for file in "$dir"/*; do
        if [ -f "$file" ] && [ -x "$file" ]; then
          real="$(readlink -f "$file")"
          printf "%s\t%s\t%s\n" "$(printf "%s" "$real" | sed "s#^/usr/#/#")" "${file##*/}" "$real"
        fi
      done
    done | sort -u -t "$tab" -k 1,1 -k 2,2 > /tmp/programs
    [ "$(join -t "$tab" /tmp/programs /tmp/owned | wc -l)" -gt 100 ] || { echo "the package database owns almost nothing: this test is reading it wrong" >&2; exit 1; }
    join -t "$tab" -v 1 /tmp/programs /tmp/owned | while IFS="$tab" read -r _ name real; do
      printf "%s\t%s\n" "$name" "$(sha256sum "$real" | cut -c 1-64)"
    done | sort -u
  '
}
here="$(unowned "$IMAGE")"
theirs="$(unowned "$base")"
unowned="$(LC_ALL=C comm -23 <(printf '%s\n' "$here") <(printf '%s\n' "$theirs") | cut -f 1 | LC_ALL=C sort -u)"
ok "the base image, ${base%%@*}, has these of its own outside any package: $(cut -f 1 <<<"$theirs" | tr '\n' ' ')"
listed="$(entries | cut -f 1 | LC_ALL=C sort -u)"

unlisted="$(LC_ALL=C comm -23 <(printf '%s\n' "$unowned") <(printf '%s\n' "$listed") | tr '\n' ' ')"
if [ -z "${unlisted// /}" ]; then
  ok "every program added outside a package is in tests/licences.tsv ($(tr '\n' ' ' <<<"$unowned"))"
else
  bad "neither the base image nor a package brought these, and tests/licences.tsv does not name them: ${unlisted}(add each with its licence)"
fi
absent="$(LC_ALL=C comm -13 <(printf '%s\n' "$unowned") <(printf '%s\n' "$listed") | tr '\n' ' ')"
if [ -z "${absent// /}" ]; then ok "every program in tests/licences.tsv is in the image"; else bad "in tests/licences.tsv and not in the image: $absent"; fi

expected=MIT
while IFS=$'\t' read -r program dir spdx; do
  expected="$expected"$'\n'"$spdx"
  text="$(sh_in "cat '$dir'/LICENSE*" 2>/dev/null || true)"
  case "$spdx" in
    Apache-2.0) phrase="TERMS AND CONDITIONS FOR USE, REPRODUCTION, AND DISTRIBUTION" ;;
    MIT) phrase="Permission is hereby granted, free of charge" ;;
    *) bad "$program: this test does not know the text of $spdx; teach it"; continue ;;
  esac
  if [ -z "$text" ]; then
    bad "$program: $dir holds no licence"
  elif grep -qF "$phrase" <<<"$text"; then
    ok "$program: $spdx, its text in $dir"
  else
    bad "$program: the text in $dir is not $spdx"
  fi
done < <(entries)

ids() { tr ' ' '\n' <<<"$1" | grep -vx AND | LC_ALL=C sort -u; }
expected="$(LC_ALL=C sort -u <<<"$expected")"
label="$(docker image inspect -f '{{index .Config.Labels "org.opencontainers.image.licenses"}}' "$IMAGE")"
published="$(sed -n 's/^ *org\.opencontainers\.image\.licenses=//p' "$ROOT/.github/workflows/publish.yml")"
if [ "$(ids "$label")" = "$expected" ]; then ok "the image's label says $label"; else bad "the image's label says '$label', the software in it: $(tr '\n' ' ' <<<"$expected")"; fi
if [ "$published" = "$label" ]; then ok "publish.yml sets the same label"; else bad "publish.yml sets '$published' over the image's '$label'"; fi

[ "$fail" -eq 0 ] || { echo "The image does not say whose software is in it." >&2; exit 1; }
echo "The image says whose software is in it."
