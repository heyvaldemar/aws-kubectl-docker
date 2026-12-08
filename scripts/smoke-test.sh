#!/usr/bin/env bash
# Smoke test for heyvaldemar/aws-kubectl images.
# Verifies the advertised toolchain is present, working, and consistent with
# the /etc/kube-version marker baked in at build time.
set -euo pipefail

IMAGE="${1:-aws-kubectl:local}"

say() { printf '\n>>> %s\n\n' "$*"; }
run() {
  echo "+ $*"
  sh -c "$*"
  echo
}

say "Image: $IMAGE"

run "docker run --rm '$IMAGE' sh -c 'uname -a; echo -n \"Arch: \"; uname -m'"

# Core toolchain: every binary must respond. No `|| true` fallbacks.
run "docker run --rm '$IMAGE' aws --version"
run "docker run --rm '$IMAGE' kubectl version --client --output=yaml"
run "docker run --rm '$IMAGE' jq --version"
run "docker run --rm '$IMAGE' envsubst --version"
run "docker run --rm '$IMAGE' sh -c 'curl --version | head -n1'"
run "docker run --rm '$IMAGE' sh -c 'unzip -v | head -n2'"

# Binary presence + CA bundle.
run "docker run --rm '$IMAGE' sh -c 'ls -l /usr/local/bin/kubectl; for b in aws jq envsubst curl unzip; do command -v \"\$b\"; done'"
run "docker run --rm '$IMAGE' sh -c 'ls -lh /etc/ssl/certs/ca-certificates.crt'"
run "docker run --rm '$IMAGE' sh -c 'curl -fsSI --max-time 20 -o /dev/null -w \"HTTPS OK (%{http_code})\\n\" https://kubernetes.io'"

# /etc/kube-version must match the kubectl client version reported at runtime.
say "Verifying /etc/kube-version matches kubectl --client"
FILE_VERSION="$(docker run --rm "$IMAGE" cat /etc/kube-version | tr -d '[:space:]')"
CLIENT_VERSION="$(docker run --rm "$IMAGE" kubectl version --client --output=json \
  | jq -r '.clientVersion.gitVersion')"

echo "/etc/kube-version    = $FILE_VERSION"
echo "kubectl client git   = $CLIENT_VERSION"

if [ -z "$FILE_VERSION" ] || [ -z "$CLIENT_VERSION" ]; then
  echo "FAIL: could not read one of the version strings." >&2
  exit 1
fi

if [ "$FILE_VERSION" != "$CLIENT_VERSION" ]; then
  echo "FAIL: /etc/kube-version ($FILE_VERSION) does not match kubectl client ($CLIENT_VERSION)." >&2
  exit 1
fi
echo "OK: /etc/kube-version matches kubectl client version"

# v2.0 moved the image off root: UID 10001, GID 0, HOME=/home/app and
# writable, so it runs under restricted pod security and OpenShift's
# arbitrary UIDs. A rebuild that lost the USER line would pass every check
# above and quietly run as root again.
say "Verifying the image runs as the unprivileged user it promises"
RUN_AS="$(docker run --rm "$IMAGE" sh -c 'echo "$(id -u):$(id -g) $HOME"')"
echo "runs as: $RUN_AS"
if [ "$RUN_AS" != "10001:0 /home/app" ]; then
  echo "FAIL: expected 10001:0 with HOME=/home/app, got '$RUN_AS'." >&2
  exit 1
fi
docker run --rm "$IMAGE" sh -c 'touch "$HOME/.probe" && rm "$HOME/.probe"' \
  || { echo "FAIL: HOME is not writable by the runtime user." >&2; exit 1; }
echo "OK: runs as 10001:0 with a writable HOME"

# OpenShift's restricted-v2 SCC (and any restricted namespace that sets
# runAsUser) does not run the image as 10001: it picks a UID from the
# namespace's range (1000680000 and the like), keeps GID 0, drops every
# capability, and leaves that UID without an /etc/passwd entry. The image
# promises to work like that ("OpenShift-compatible"), and the check above
# cannot see it: a HOME that only UID 10001 can write passes it. This runs the
# same tools as a UID the image has never heard of, and has them write what
# they write under HOME (AWS CLI's config, kubectl's kubeconfig), because a
# `touch` proves the directory and not the tools.
say "Verifying the image works as an arbitrary UID with GID 0 (OpenShift restricted-v2)"
ARBITRARY_UID=1000680000
arbitrary() {
  docker run --rm --user "${ARBITRARY_UID}:0" --cap-drop ALL --security-opt no-new-privileges "$IMAGE" "$@"
}
# shellcheck disable=SC2016  # expanded by the container's shell, not this one
RUN_AS="$(arbitrary sh -c 'echo "$(id -u):$(id -g) $HOME"')"
echo "runs as: $RUN_AS"
if [ "$RUN_AS" != "${ARBITRARY_UID}:0 /home/app" ]; then
  echo "FAIL: expected ${ARBITRARY_UID}:0 with HOME=/home/app, got '$RUN_AS'." >&2
  exit 1
fi
# shellcheck disable=SC2016
arbitrary sh -c 'touch "$HOME/.probe" && rm "$HOME/.probe"' \
  || { echo "FAIL: HOME is not writable for an arbitrary UID with GID 0." >&2; exit 1; }
arbitrary aws --version > /dev/null \
  || { echo "FAIL: aws does not run as an arbitrary UID." >&2; exit 1; }
arbitrary kubectl version --client > /dev/null \
  || { echo "FAIL: kubectl does not run as an arbitrary UID." >&2; exit 1; }
# shellcheck disable=SC2016
arbitrary sh -c 'aws configure set region us-east-1 && kubectl config set-context probe --cluster=probe > /dev/null && test -s "$HOME/.aws/config" && test -s "$HOME/.kube/config"' \
  || { echo "FAIL: aws or kubectl cannot write its configuration under HOME as an arbitrary UID." >&2; exit 1; }
echo "OK: runs as ${ARBITRARY_UID}:0 with every capability dropped; HOME is writable, aws and kubectl run and write their configuration"

# Optional real-world checks — these require local credentials and are
# expected to be best-effort, so we still guard them with `|| true`.
# As of v2.0 the image runs as UID 10001 with HOME=/home/app. Mount host config
# under /home/app and pass --user so the container can read host-owned files.
if [ -d "${HOME}/.aws" ]; then
  run "docker run --rm --user \"$(id -u):0\" -v '${HOME}/.aws:/home/app/.aws' '$IMAGE' aws sts get-caller-identity || true"
fi
if [ -d "${HOME}/.kube" ]; then
  run "docker run --rm --user \"$(id -u):0\" -v '${HOME}/.kube:/home/app/.kube' '$IMAGE' kubectl config current-context || true"
  run "docker run --rm --user \"$(id -u):0\" -v '${HOME}/.kube:/home/app/.kube' '$IMAGE' kubectl get nodes --request-timeout=5s -o name || true"
fi

say "All checks passed."
