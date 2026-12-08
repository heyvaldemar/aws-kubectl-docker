#!/usr/bin/env bash
# Verifies a published tag the way README.md tells a user to: the cosign
# signature, the SBOM and VEX attestations, and the scanner with and without
# the VEX.
#
#   scripts/verify-release.sh <image> <tag>
#
# Needs: docker (buildx), cosign, slsa-verifier, grype, jq, base64. No registry login and no
# secret. Every command README.md shows is on a line of its own, written the
# same way here; tests/readme-commands.sh fails if the two drift apart.
# IDENTITY_REGEXP is for the rehearsal job only; README.md gives the default.
set -euo pipefail

IMAGE="${1:?usage: verify-release.sh <image> <tag>}"
TAG="${2:?tag}"
ISSUER=https://token.actions.githubusercontent.com
SOURCE=github.com/heyvaldemar/aws-kubectl-docker
BRANCH="${SOURCE_BRANCH:-main}"
ID_REGEXP="${IDENTITY_REGEXP:-^https://github.com/heyvaldemar/aws-kubectl-docker/.github/workflows/publish.yml@refs/(heads/main|tags/v.+)\$}"

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
cd "$work"

step() { printf '\n== %s\n' "$*"; }

step "the digests the tag names"
INDEX="$(docker buildx imagetools inspect "$IMAGE:$TAG" --format '{{.Manifest.Digest}}')"
AMD64="$(docker buildx imagetools inspect "$IMAGE:$TAG" --raw | jq -r '.manifests[] | select(.platform.os == "linux" and .platform.architecture == "amd64") | .digest')"
ARM64="$(docker buildx imagetools inspect "$IMAGE:$TAG" --raw | jq -r '.manifests[] | select(.platform.os == "linux" and .platform.architecture == "arm64") | .digest')"
for d in "$INDEX" "$AMD64" "$ARM64"; do
  [[ "$d" =~ ^sha256:[0-9a-f]{64}$ ]] || { echo "not a digest: ${d}" >&2; exit 1; }
done
echo "index ${INDEX}"
echo "amd64 ${AMD64}"
echo "arm64 ${ARM64}"

step "the signature and the attestations: the tag, and each architecture"
cosign verify "$IMAGE:$TAG" --certificate-identity-regexp "$ID_REGEXP" --certificate-oidc-issuer "$ISSUER" > /dev/null
for DIGEST in "$AMD64" "$ARM64"; do
  cosign verify "$IMAGE@$DIGEST" --certificate-identity-regexp "$ID_REGEXP" --certificate-oidc-issuer "$ISSUER" > /dev/null
  for TYPE in spdxjson cyclonedx openvex; do
    cosign verify-attestation "$IMAGE@$DIGEST" --type "$TYPE" --certificate-identity-regexp "$ID_REGEXP" --certificate-oidc-issuer "$ISSUER" > /dev/null
  done
done
cosign verify-attestation "$IMAGE@$INDEX" --type openvex --certificate-identity-regexp "$ID_REGEXP" --certificate-oidc-issuer "$ISSUER" > /dev/null

step "the SLSA provenance"
# SKIP_PROVENANCE is for the rehearsal job only: it signs a copy of an image,
# and a copy has no provenance. README.md gives the command unconditionally.
if [ -n "${SKIP_PROVENANCE:-}" ]; then
  echo "skipped: ${SKIP_PROVENANCE}"
else
  slsa-verifier verify-image "$IMAGE@$INDEX" --source-uri "$SOURCE" --source-branch "$BRANCH"
fi

step "the scanner, without and with the VEX"
cosign verify-attestation "$IMAGE@$AMD64" --type openvex --certificate-identity-regexp "$ID_REGEXP" --certificate-oidc-issuer "$ISSUER" | jq -rs '.[-1].payload' | base64 -d | jq '.predicate' > vex.openvex.json
before="$(grype "$IMAGE@$AMD64" -o json | jq '.matches | length')"
after="$(grype "$IMAGE@$AMD64" --vex vex.openvex.json -o json | jq '.matches | length')"
echo "findings without the VEX: ${before}; with it: ${after}"
[ "$after" -le "$before" ] || { echo "the VEX added findings to the scanner's list" >&2; exit 1; }
left="$(jq '[.statements[] | select(.status == "under_investigation")] | length' vex.openvex.json)"
jq -r '.statements | group_by(.status) | map("\(.[0].status): \(length)") | join(", ")' vex.openvex.json
[ "$left" = 0 ] || { echo "${left} findings are still under investigation" >&2; exit 1; }
grype "$IMAGE@$AMD64" --vex vex.openvex.json

echo
echo "verified: ${IMAGE}:${TAG} (${INDEX})"
