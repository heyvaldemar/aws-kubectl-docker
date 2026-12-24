#!/usr/bin/env bash
# Does the image say whose software is in it?
#
#   tests/licences-test.sh <image>
#
# Kept the same in heyvaldemar/aws-kubectl-docker, kubectl-docker and
# os-shell-docker.
#
# A program on the image's PATH comes from a distribution package, which
# installs its own licence under /usr/share/doc, or from somewhere else: a
# release the Dockerfile downloads or builds. tests/licences.tsv names every
# program of the second kind, the directory in the image that holds its
# licence, and the licence's SPDX name. This fails when:
#
#   - a program no package owns is not in that list, so somebody added one and
#     not its licence;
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

# Every program on PATH, by the file its links end at, less the files the
# package database lists. The leading /usr is taken off both sides: /bin and
# /usr/bin are one directory, and packages name either.
# shellcheck disable=SC2016  # expanded by the container's shell, not this one
unowned="$(sh_in '
  set -e
  export LC_ALL=C
  tab="$(printf "\t")"
  cat /var/lib/dpkg/info/*.list | sed "s#^/usr/#/#" | sort -u > /tmp/owned
  old="$IFS"; IFS=:; set -- $PATH; IFS="$old"
  for dir in "$@"; do
    [ -d "$dir" ] || continue
    for file in "$dir"/*; do
      if [ -f "$file" ] && [ -x "$file" ]; then
        printf "%s\t%s\n" "$(readlink -f "$file" | sed "s#^/usr/#/#")" "${file##*/}"
      fi
    done
  done | sort -u -t "$tab" -k 1,1 -k 2,2 > /tmp/programs
  [ "$(join -t "$tab" /tmp/programs /tmp/owned | wc -l)" -gt 100 ] || { echo "the package database owns almost nothing: this test is reading it wrong" >&2; exit 1; }
  join -t "$tab" -v 1 /tmp/programs /tmp/owned | cut -f 2 | sort -u
')"
listed="$(entries | cut -f 1 | LC_ALL=C sort -u)"

unlisted="$(LC_ALL=C comm -23 <(printf '%s\n' "$unowned") <(printf '%s\n' "$listed") | tr '\n' ' ')"
if [ -z "${unlisted// /}" ]; then
  ok "every program no package owns is in tests/licences.tsv ($(tr '\n' ' ' <<<"$unowned"))"
else
  bad "no package owns these, and tests/licences.tsv does not name them: ${unlisted}(add each with its licence)"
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
