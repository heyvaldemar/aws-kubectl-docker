# syntax=docker/dockerfile:1.7

# ──────────────────────────────────────────────────────────────────────────────
# Stage 1: builder
#   Downloads AWS CLI v2 and kubectl, verifies the AWS CLI archive against the
#   AWS CLI team's PGP signature and kubectl against its sha256, unpacks both.
#   Build-only tooling (unzip, gnupg) lives here and never enters the final image.
# ──────────────────────────────────────────────────────────────────────────────
# Digest pinned. It moves only when a pull request changes it; Dependabot docker updates are off since 2026-09-06.
FROM ubuntu:26.04@sha256:f3d28607ddd78734bb7f71f117f3c6706c666b8b76cbff7c9ff6e5718d46ff64 AS builder

ARG TARGETARCH
ARG KUBE_VERSION=latest
ARG DEBIAN_FRONTEND=noninteractive

SHELL ["/bin/bash", "-o", "pipefail", "-c"]

# hadolint ignore=DL3008
RUN apt-get update \
 && apt-get install -y --no-install-recommends \
      ca-certificates \
      curl \
      gnupg \
      unzip \
 && rm -rf /var/lib/apt/lists/*

WORKDIR /build

# THE AWS CLI ARCHIVE IS VERIFIED, NOT TRUSTED. AWS signs every archive with the
# AWS CLI team's PGP key and publishes the key in its install guide
# (https://docs.aws.amazon.com/cli/latest/userguide/getting-started-install.html).
# The key is kept in this repository; the build requires a valid signature by
# exactly this fingerprint, so a key swapped in the file fails too. The key
# expires on 2027-07-01; the publish workflow goes red 30 days before that, so
# the refresh is a pull request, not a broken Monday build.
ARG AWS_CLI_KEY_FPR=FB5DB77FD5C118B80511ADA8A6310ACC4672475C
COPY aws-cli-public-key.asc /build/aws-cli-public-key.asc

# Resolve architecture (fallback if TARGETARCH not provided).
# KARCH is for kubectl (amd64|arm64); AWS_ARCH is for AWS CLI (x86_64|aarch64).
# Resolved kubectl version is written to /build/kube-version for the final stage.
RUN KARCH="${TARGETARCH:-$(dpkg --print-architecture)}" \
 && case "$KARCH" in \
      amd64) AWS_ARCH="x86_64" ;; \
      arm64) AWS_ARCH="aarch64" ;; \
      *) echo "Unsupported architecture: $KARCH" >&2; exit 1 ;; \
    esac \
 # ----- AWS CLI v2 -----
 && curl -fsSL "https://awscli.amazonaws.com/awscli-exe-linux-${AWS_ARCH}.zip" -o awscliv2.zip \
 && curl -fsSL "https://awscli.amazonaws.com/awscli-exe-linux-${AWS_ARCH}.zip.sig" -o awscliv2.sig \
 && GNUPGHOME="$(mktemp -d)" && export GNUPGHOME \
 && gpg --batch --quiet --import /build/aws-cli-public-key.asc \
 && { gpg --batch --status-file gpg.status --verify awscliv2.sig awscliv2.zip 2>/dev/null || true; } \
 && grep -q "^\[GNUPG:\] VALIDSIG ${AWS_CLI_KEY_FPR} " gpg.status \
 && rm -rf "$GNUPGHOME" awscliv2.sig gpg.status \
 && unzip -q awscliv2.zip \
 && ./aws/install --bin-dir /usr/local/bin --install-dir /usr/local/aws-cli \
 && install -D -m 0644 aws/THIRD_PARTY_LICENSES /build/licenses/aws-cli/THIRD_PARTY_LICENSES \
 && rm -rf awscliv2.zip aws \
 # ----- kubectl (versioned + checksum verification) -----
 && if [ "${KUBE_VERSION}" = "latest" ]; then \
        KUBE_VERSION="$(curl -fsSL https://dl.k8s.io/release/stable.txt)"; \
    fi \
 && curl -fsSLo kubectl "https://dl.k8s.io/release/${KUBE_VERSION}/bin/linux/${KARCH}/kubectl" \
 && curl -fsSLo kubectl.sha256 "https://dl.k8s.io/release/${KUBE_VERSION}/bin/linux/${KARCH}/kubectl.sha256" \
 && echo "$(cat kubectl.sha256)  kubectl" | sha256sum -c - \
 && install -o root -g root -m 0755 kubectl /usr/local/bin/kubectl \
 && rm -f kubectl kubectl.sha256 \
 && printf '%s\n' "$KUBE_VERSION" > /build/kube-version

# ──────────────────────────────────────────────────────────────────────────────
# Stage 2: final
#   Runtime toolchain: aws, kubectl, jq, envsubst, curl, unzip, ca-certificates.
#   `unzip` is retained in the final image for backwards compatibility with
#   users of heyvaldemar/aws-kubectl:latest (500K+ pulls) who rely on it for
#   ad-hoc zip extraction in CI/CD pipelines.
#   As of v2.0 the image runs as non-root (UID 10001, GID 0). Users who need
#   root can override with `--user 0:0`. See README "Breaking Changes in v2.0".
# ──────────────────────────────────────────────────────────────────────────────
FROM ubuntu:26.04@sha256:f3d28607ddd78734bb7f71f117f3c6706c666b8b76cbff7c9ff6e5718d46ff64 AS final

ARG KUBE_VERSION=latest
ARG VCS_REF=unknown
ARG BUILD_DATE=unknown
ARG TARGETARCH
ARG DEBIAN_FRONTEND=noninteractive

SHELL ["/bin/bash", "-o", "pipefail", "-c"]

# hadolint ignore=DL3008
RUN apt-get update \
 && apt-get install -y --no-install-recommends \
      ca-certificates \
      curl \
      jq \
      gettext-base \
      unzip \
 && rm -rf /var/lib/apt/lists/*

COPY --from=builder /usr/local/aws-cli /usr/local/aws-cli
COPY --from=builder /usr/local/bin/kubectl /usr/local/bin/kubectl
COPY --from=builder /build/kube-version /etc/kube-version

# WHOSE SOFTWARE THIS IS. The licences of what no Ubuntu package installs, and
# the list of third-party licences AWS ships in the AWS CLI archive. The label
# below names them; tests/licences-test.sh keeps the two and the programs in step.
COPY licenses/ /licenses/
COPY --from=builder /build/licenses/ /licenses/

# Recreate the `aws` and `aws_completer` entry-point symlinks. The aws-cli v2
# binary uses a relative RPATH to find its bundled libpython, so it must run
# from inside /usr/local/aws-cli/v2/current/ — COPY would dereference the
# original /usr/local/bin/aws symlink and break the binary.
RUN ln -s /usr/local/aws-cli/v2/current/bin/aws /usr/local/bin/aws \
 && ln -s /usr/local/aws-cli/v2/current/bin/aws_completer /usr/local/bin/aws_completer

LABEL org.opencontainers.image.title="aws-kubectl" \
      org.opencontainers.image.description="Ubuntu 26.04 image bundling AWS CLI v2, kubectl, jq, envsubst, curl and ca-certificates for CI/CD and local tooling." \
      org.opencontainers.image.authors="Vladimir Mikhalev <connect@valdemar.ai>" \
      org.opencontainers.image.vendor="heyvaldemar" \
      org.opencontainers.image.source="https://github.com/heyvaldemar/aws-kubectl-docker" \
      org.opencontainers.image.documentation="https://github.com/heyvaldemar/aws-kubectl-docker#readme" \
      org.opencontainers.image.url="https://hub.docker.com/r/heyvaldemar/aws-kubectl" \
      org.opencontainers.image.licenses="MIT AND Apache-2.0" \
      org.opencontainers.image.revision="${VCS_REF}" \
      org.opencontainers.image.created="${BUILD_DATE}" \
      io.heyvaldemar.kubectl.version="${KUBE_VERSION}"

# Create non-root user with UID 10001 and primary GID 0 (root group).
# GID 0 is OpenShift SCC compatible: OpenShift assigns random UIDs at runtime
# but always uses GID 0 for file ownership. Files owned by root group remain
# readable/writable. Also works on vanilla Kubernetes, Docker Desktop, and CI.
# UID 10001 is outside the standard user range (1000-9999) to avoid host UID
# collisions on developer machines running Ubuntu.
RUN useradd --system --uid 10001 --gid 0 \
      --home-dir /home/app --shell /sbin/nologin \
      --comment "aws-kubectl runtime user" app \
 && mkdir -p /home/app \
 && chown -R 10001:0 /home/app \
 && chmod -R g=u /home/app

# HOME must be set explicitly for kubectl/aws CLI cache paths to work
# (~/.kube/cache, ~/.aws/cli/cache, ~/.aws/sso/cache).
ENV HOME=/home/app

WORKDIR /home/app

USER 10001:0

CMD ["bash"]
