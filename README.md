# aws-kubectl Docker Image

[![Docker Pulls](https://img.shields.io/docker/pulls/heyvaldemar/aws-kubectl.svg)](https://hub.docker.com/r/heyvaldemar/aws-kubectl)
[![Docker Image Size](https://img.shields.io/docker/image-size/heyvaldemar/aws-kubectl/latest.svg)](https://hub.docker.com/r/heyvaldemar/aws-kubectl/tags)
[![Build Status](https://github.com/heyvaldemar/aws-kubectl-docker/actions/workflows/publish.yml/badge.svg?branch=main)](https://github.com/heyvaldemar/aws-kubectl-docker/actions/workflows/publish.yml)
[![OpenSSF Scorecard](https://api.scorecard.dev/projects/github.com/heyvaldemar/aws-kubectl-docker/badge)](https://scorecard.dev/viewer/?uri=github.com/heyvaldemar/aws-kubectl-docker)
[![Cosign Verified](https://img.shields.io/badge/cosign-verified-brightgreen?logo=sigstore)](https://github.com/heyvaldemar/aws-kubectl-docker/attestations)
[![OpenSSF Best Practices](https://www.bestpractices.dev/projects/14920/badge)](https://www.bestpractices.dev/projects/14920)
[![Licences: MIT, Apache-2.0](https://img.shields.io/badge/licences-MIT%20%7C%20Apache--2.0-blue.svg)](#licences)

This image bundles AWS CLI v2 (`aws`) and kubectl on Ubuntu 26.04. It also includes `jq`, `curl`, `unzip`, and `envsubst` (from `gettext-base`). Perfect for CI/CD steps, automation, and reproducible local scripting. Not affiliated with or endorsed by Amazon Web Services or the Kubernetes project.

🐳 Docker Hub: [heyvaldemar/aws-kubectl](https://hub.docker.com/r/heyvaldemar/aws-kubectl)

## Why this image?

| Need | This image | `amazon/aws-cli` | `bitnami/kubectl` | Alpine + scripts |
|------|-----------|------------------|-------------------|------------------|
| AWS CLI v2 | ✅ | ✅ | ❌ | manual |
| kubectl | ✅ | ❌ | ✅ | manual |
| jq, envsubst, curl, unzip | ✅ | ❌ | ❌ | manual |
| Multi-arch (amd64/arm64) | ✅ | ✅ | ✅ | depends |
| Cosign signatures | ✅ | ✅ | ❌ | ❌ |
| SBOM (SPDX) | ✅ | ❌ | ❌ | ❌ |
| SLSA build provenance | ✅ | ❌ | ❌ | ❌ |
| OpenSSF Scorecard | 8.1/10 (as of 2026-10-06) | N/A | N/A | N/A |
| Non-root default (UID 10001) | ✅ (v2.0+) | ❌ | ❌ | depends |
| Weekly base rebuild | ✅ | ✅ | ✅ | manual |

One image instead of three. Full supply-chain attestations. OpenShift-compatible out of the box.

## Prerequisites

- **Docker installed locally.** Quick check: `docker version`. The image ships AWS CLI v2 and `kubectl` inside, so you don't need either installed on your host. Multi-arch (amd64 + arm64): works on Linux, macOS (Intel + Apple Silicon), Windows + WSL2.
- **(Optional) AWS credentials in `~/.aws/`** if you want to run AWS commands. Create with `aws configure` from any machine that has aws-cli, or copy from an existing setup. The image mounts the dir read-only by convention.
- **(Optional) `kubeconfig` in `~/.kube/`** if you want to run `kubectl` commands against an existing cluster. Create with `aws eks update-kubeconfig --name <cluster>` or your tool of choice.

You can also run the container with no mounts for `aws --version`, `kubectl version --client`, or any tool that doesn't need cloud/cluster credentials.

## Getting started

```bash
# List S3 buckets (requires ~/.aws)
docker run --rm --user "$(id -u):0" \
  -v ~/.aws:/home/app/.aws \
  heyvaldemar/aws-kubectl aws s3 ls

# Get Kubernetes nodes (requires ~/.kube)
docker run --rm --user "$(id -u):0" \
  -v ~/.kube:/home/app/.kube \
  heyvaldemar/aws-kubectl kubectl get nodes

# Interactive shell with both
docker run -it --user "$(id -u):0" \
  -v ~/.aws:/home/app/.aws \
  -v ~/.kube:/home/app/.kube \
  heyvaldemar/aws-kubectl bash
```

Runs as non-root by default (UID 10001). See [Mounting credentials](#mounting-credentials) for permission details.

> 🚨 Existing v1.x user? The `v1-maintenance` tag reached end of support on 2026-07-20 and was last rebuilt on 2026-04-22; it gets no further updates. [Migration details →](#breaking-changes-in-v20)

## Pinning guidance

For production use, pin to an immutable semver tag, or follow your cluster's Kubernetes minor:

- ✅ Stable: `heyvaldemar/aws-kubectl:2.4.0`, immutable on Docker Hub, never purged, cosign-signed, kubectl 1.38. For kubectl 1.37: `2.3.3`
- ✅ Follow your cluster: `heyvaldemar/aws-kubectl:kube-1.38` (also `kube-1.37`, `kube-1.36`). Rebuilt every week with the current patch release and security updates, and never moved to another kubectl minor. `latest` follows the newest minor, so a pipeline on `latest` gets kubectl 1.38 the week it ships; kubectl is supported within one minor of the API server, which a cluster on 1.35 would no longer be.
- ⛔ Unsigned: `2.2.0`, `v2.2.0` and `kube-v1.37.1` (one digest) were published without a cosign signature and, being immutable, stay unsigned. Use `2.2.1` instead; see the [CHANGELOG](CHANGELOG.md).
- ⚠️ Fragile: `heyvaldemar/aws-kubectl:sha-1dfda81`. Short-SHA tags are deleted after 90 days

If you pin by manifest digest (recommended for maximum supply chain integrity), make sure the digest is also referenced by a semver tag. Otherwise the digest may become unpullable once short-SHA cleanup runs. To resolve a tag to its current digest:

```bash
docker buildx imagetools inspect heyvaldemar/aws-kubectl:2.0.0 \
  --format '{{.Manifest.Digest}}'
```

## Features

- **Ubuntu 26.04** base since 2.1.0 (2.0.0 runs Ubuntu 24.04).
- **AWS CLI v2** for full AWS management.
- **kubectl** (pin a specific version or use the latest stable at build time).
- `jq`, `curl`, `unzip`, `envsubst`, and `ca-certificates` preinstalled.
- **Multi-stage build**: build-only intermediates (AWS CLI zip, extracted tree, kubectl archive) never enter the final image.
- **Checksum verification** for `kubectl` during build.
- **Multi-arch ready** (amd64/arm64) when built/pushed with `buildx`.
- **OCI labels** (`org.opencontainers.image.*`) on every published image.
- **Resolved kubectl version** written to `/etc/kube-version` inside the image.

> Default user is non-root (UID 10001, GID 0) as of v2.0. If you need root (e.g. to install additional `apt` packages at runtime), override with `--user 0:0`. See [Breaking Changes in v2.0](#breaking-changes-in-v20) for migration details.

### Typical use cases

- **GitHub Actions / GitLab CI pipelines**: one image instead of installing aws-cli + kubectl + jq separately in every job
- **EKS cluster operations**: AWS auth via aws-cli, then kubectl against the cluster, in a single container
- **OpenShift / Pod Security Admission `restricted` namespaces**: the non-root default (UID 10001, GID 0) meets `runAsNonRoot`, and the smoke test runs the image as an arbitrary UID with GID 0 (`--user 1000680000:0`, every capability dropped, as `restricted-v2` assigns it) and has `aws` and `kubectl` write their configuration under `HOME`; the pod spec sets the rest of the `restricted` profile (`allowPrivilegeEscalation: false`, drop `ALL` capabilities, `RuntimeDefault` seccomp)
- **Multi-cluster scripting**: consistent tooling across dev/staging/prod kubeconfigs
- **Air-gapped or restricted networks**: pre-built image, no runtime `curl | bash`. the AWS CLI archive is verified against the AWS CLI team's PGP signature and kubectl against its sha256 at build time

## Supply chain

- Base image pinned by `sha256` digest (`ubuntu:26.04@sha256:…`). The digest moves only when a pull request changes it. Dependabot's `docker` updates were switched off on 2026-09-06, so the base is bumped by hand; the pinned digest dates from 2026-09-02.
- Multi-stage `Dockerfile` keeps build-only intermediate artefacts (the downloaded AWS CLI archive, extracted tree, kubectl tarball, and checksum file) out of the published image.
- `kubectl` binaries are verified against the upstream `sha256` checksum published at `dl.k8s.io` during build.
- The AWS CLI archive is verified against the AWS CLI team's PGP signature, by fingerprint `FB5D B77F D5C1 18B8 0511 ADA8 A631 0ACC 4672 475C`, with the key kept in this repository as AWS publishes it in its [install guide](https://docs.aws.amazon.com/cli/latest/userguide/getting-started-install.html). An archive signed by any other key fails the build. The key expires on 2027-07-01; CI goes red 30 days before, so the refresh is a pull request.
- **Nothing a pipeline relied on yesterday disappears today.** Before anything is published, every build is compared with the image already published under the same tag: every executable on its `PATH` (508 today, advertised or not), the user, `HOME`, working directory, entrypoint, command and `PATH`, the AWS CLI major, and kubectl no older and, on a `kube-<minor>` tag, on that minor. A removal has to be named in `tests/contract-removed.tsv` and the changelog. The test is shown each break it exists for (`tests/plants.tsv`).
- Weekly scheduled rebuilds (`cron: "0 6 * * 1"`) reinstall the packages the image adds on top of the base from the current Ubuntu archive, and fetch the current stable kubectl and AWS CLI. They do not move the pinned base layers; that takes a digest bump.
- CI lints the Dockerfile with `hadolint` and shell scripts with `shellcheck` before any build runs.
- Every third-party GitHub Action is pinned to a commit SHA with a version comment, with one exception: `release-assets.yml` and `publish.yml` call the SLSA generator's reusable workflow by tag (`@v2.1.0`), because the generator verifies its own reference at run time and refuses a SHA. `publish.yml` hands it the Docker Hub token, as it does `docker/login-action`: the generator needs to write the provenance next to the image. OpenSSF Scorecard counts those lines against Pinned-Dependencies.
- Build arguments `VCS_REF` and `BUILD_DATE` are stamped into `org.opencontainers.image.revision` and `org.opencontainers.image.created`, and the resolved kubectl release is exposed via `io.heyvaldemar.kubectl.version` and `/etc/kube-version`.
- Every published digest is cosign-signed via Sigstore keyless OIDC using the GitHub Actions identity for this repository, with two exceptions, both runs that never reached signing: the 2.2.0 release image (`2.2.0`, `v2.2.0`, `kube-v1.37.1`), and the image `latest`, `edge` and `kube-1.37` named from 2 November 2026 15:37 UTC to 4 November 04:33 UTC (`sha256:3276567dbfa2…`, no tag names it now), whose signing was skipped when the attestation failed. See the CHANGELOG.
- **A tag never names an unsigned image.** The build pushes the image by digest, with no tag. It is signed, then attested, its signature is checked on Docker Hub, and only then do the tags point at it; a run that cannot sign names nothing, and every tag keeps naming what it named. Afterwards every tag is read back from Docker Hub, and the run fails if the digest it names has no signature that verifies as this repository's publish workflow. Before anything is published, the `signing` job runs the same steps on a local registry with each failure planted: the attestation failing, signing failing or silently skipped (no tag is created, and `latest` stays on the earlier signed image), a tag moved to an image this workflow did not sign.
- **A release names an image that already exists.** It builds nothing: `release-image.yml` takes the image `main` built from the release's commit, checks its signature, attestations and provenance, compares it with the image the major tag names, and gives that digest its version. It fails if `main` published no image from that commit, and never moves a `kube-<minor>` tag.
- **SBOM** (SPDX, generated by BuildKit) and SLSA build provenance (`provenance: mode=max`) are attached to every published image.
- **SBOMs and a VEX, signed.** After an image is signed and named, the build attaches an SPDX and a CycloneDX SBOM for each architecture, and an OpenVEX document for each architecture and for the index, as cosign attestations signed by the same identity (see below). The step is shown working on a copy of the published image, on every pull request that changes it (`sbom-vex-rehearsal.yml`).
- **GitHub native build provenance** is attested via `actions/attest-build-provenance` and stored in [GitHub Attestations](https://github.com/heyvaldemar/aws-kubectl-docker/attestations). Registry push is disabled because Docker Hub's OCI referrer credential handoff proved unreliable in early Phase 2 hotfix testing. See [CHANGELOG](CHANGELOG.md) `[2.0.0]` CI section for context.
- **Trivy** scans the published image on every push; CRITICAL and HIGH fixable findings are uploaded as SARIF to the repository's GitHub Security tab.

### Verifying signatures, SBOMs and the VEX

Everything below runs on a machine that has nothing from this repository. Install [cosign](https://docs.sigstore.dev/cosign/system_config/installation/), [slsa-verifier](https://github.com/slsa-framework/slsa-verifier#installation), [grype](https://github.com/anchore/grype#installation) and `jq`. The commands are the ones [`scripts/verify-release.sh`](scripts/verify-release.sh) runs, and a test fails if this page and the script disagree. Release tags before `2.4.0` carry the signature but not the SLSA provenance, and those before `2.3.3` no SBOM and VEX attestations either.

Name the tag, and the three digests it points at:

```bash
IMAGE=heyvaldemar/aws-kubectl
TAG=latest
ISSUER=https://token.actions.githubusercontent.com
SOURCE=github.com/heyvaldemar/aws-kubectl-docker
BRANCH=main
ID_REGEXP='^https://github.com/heyvaldemar/aws-kubectl-docker/.github/workflows/publish.yml@refs/(heads/main|tags/v.+)$'
INDEX="$(docker buildx imagetools inspect "$IMAGE:$TAG" --format '{{.Manifest.Digest}}')"
AMD64="$(docker buildx imagetools inspect "$IMAGE:$TAG" --raw | jq -r '.manifests[] | select(.platform.os == "linux" and .platform.architecture == "amd64") | .digest')"
ARM64="$(docker buildx imagetools inspect "$IMAGE:$TAG" --raw | jq -r '.manifests[] | select(.platform.os == "linux" and .platform.architecture == "arm64") | .digest')"
```

**The signature.** It must verify as this repository's `publish.yml`, on `main` or on a release tag, and nothing else:

```bash
cosign verify "$IMAGE:$TAG" --certificate-identity-regexp "$ID_REGEXP" --certificate-oidc-issuer "$ISSUER"
```

**The signature and the attestations on each architecture.** Each architecture's image carries its own signature. The SBOMs (`spdxjson`, `cyclonedx`) and the VEX (`openvex`) are attestations signed by the same identity:

```bash
for DIGEST in "$AMD64" "$ARM64"; do
  cosign verify "$IMAGE@$DIGEST" --certificate-identity-regexp "$ID_REGEXP" --certificate-oidc-issuer "$ISSUER"
  for TYPE in spdxjson cyclonedx openvex; do
    cosign verify-attestation "$IMAGE@$DIGEST" --type "$TYPE" --certificate-identity-regexp "$ID_REGEXP" --certificate-oidc-issuer "$ISSUER"
  done
done
cosign verify-attestation "$IMAGE@$INDEX" --type openvex --certificate-identity-regexp "$ID_REGEXP" --certificate-oidc-issuer "$ISSUER"
```

**The SLSA provenance.** It must tie each digest to this source repository and its `main` branch. The provenance is made by `slsa-github-generator` in a job of its own and attached to the digest as a signed attestation; `slsa-verifier` needs no GitHub login:

```bash
slsa-verifier verify-image "$IMAGE@$INDEX" --source-uri "$SOURCE" --source-branch "$BRANCH"
```

**The scanner, with and without the VEX.** The VEX is a file you can take out of the attestation (the newest, if a re-run attached more than one):

```bash
cosign verify-attestation "$IMAGE@$AMD64" --type openvex --certificate-identity-regexp "$ID_REGEXP" --certificate-oidc-issuer "$ISSUER" | jq -rs '.[-1].payload' | base64 -d | jq '.predicate' > vex.openvex.json
grype "$IMAGE@$AMD64"
grype "$IMAGE@$AMD64" --vex vex.openvex.json
```

**What the VEX says, and what it does not.** This image is Ubuntu 26.04 with AWS CLI v2, kubectl and the tools a deploy job calls, and CI jobs this repository does not see run it, so nothing in it can honestly be called out of the execute path, and **no finding is called `not_affected`**: that status needs a check that runs on every image, and this image has none. Each finding the scanner reports is `affected`, with the action that follows: no fix exists in Ubuntu yet, a fix exists in Ubuntu (it reaches the image with the Monday rebuild for the packages the `Dockerfile` installs, and with the base image's pin, which moves by a pull request, for the rest), or a fix exists in AWS CLI or kubectl (both are downloaded at their newest release when the image is built, so the Monday rebuild takes it once upstream has released it). None is left `under_investigation`. The rules are in [`vex/decisions.json`](vex/decisions.json), the generator is [`scripts/make-vex.py`](scripts/make-vex.py), and a test plants each rule it exists for. The VEX does not shorten the scanner's list; it says what is done about each finding. To read an SBOM, take `.predicate` out of the `spdxjson` or `cyclonedx` attestation the way the VEX is taken out above.

## Tag management

Tags fall into six categories:

- **Exact semver** (`:2.0.0`, `:v2.0.0`): immutable on Docker Hub; the digest under these tags never changes after first push. Recommended for production pins.
- **Rolling semver** (`:2.4`, `:2`): mutable; each release moves them to the newest patch, and `:2` to the newest minor, which can bring a newer kubectl minor. Not rebuilt between releases. Kept forever.
- **Floating channels** (`:latest`, `:edge`): updated on every main build and by the weekly rebuild; kept forever. `:v1-maintenance` is frozen at its 2026-04-22 build (end of support 2026-07-20).
- **Kubernetes minor lines** (`:kube-1.38`, `:kube-1.37`, `:kube-1.36`): mutable; the three newest Kubernetes minors, the window upstream supports, each rebuilt every week and on every main build with its current patch release. A line stops moving when it falls out of the three. Kept forever.
- **Kubernetes-version pin** (`:kube-v1.36.0`): names the first release that shipped that kubectl. Immutable on Docker Hub; kept forever. `kube-v1.37.1` is unsigned (see Pinning guidance).
- **Short-SHA builds** (`:sha-<7char>`): produced by CI for every commit to main. Immutable while live; retained for 90 days, then automatically deleted by the `Docker Hub Tag Cleanup` workflow.

Cosign signatures (`:sha256-<digest>.sig`) are managed by Sigstore and are not deleted.

## Breaking changes in v2.0

Starting with v2.0.0, this image runs as a non-root user (UID 10001, GID 0)
by default. This is how hardened container images are built today, and it is
required for compatibility with OpenShift, the Kubernetes Pod Security Standards
`restricted` profile (enforced by Pod Security Admission; PodSecurityPolicy was
removed in Kubernetes 1.25), and enterprise security scanners.

### For most users: no changes needed

If you use this image for one-off CI commands (`aws s3 sync`, `kubectl apply`),
v2.0 works identically to v1.x.

### For users mounting volumes

If you mount a host directory or Kubernetes PVC, you may need to adjust file
ownership or run the container with a matching UID:

**Docker:**

```bash
docker run --rm -v "$PWD:/home/app" --user "$(id -u):0" \
  heyvaldemar/aws-kubectl:latest aws s3 ls
```

**Kubernetes:**

```yaml
spec:
  securityContext:
    runAsUser: 10001
    runAsGroup: 0
    fsGroup: 0
```

### Staying on v1.x

If v2.0 breaks your workflow and you need time to migrate, pin to the v1
maintenance track:

```bash
docker pull heyvaldemar/aws-kubectl:v1-maintenance
```

The `v1-maintenance` tag reached end of support on July 20, 2026. Its last
rebuild was on April 22, 2026, so it received no security updates between that
date and the end of support, and it is now frozen. Pin it only while you migrate.

## Mounting credentials

- `~/.aws` – AWS credentials/config (`credentials`, `config`). Mount to `/home/app/.aws` inside the container.
- `~/.kube` – kubeconfig(s). Mount to `/home/app/.kube` inside the container.

> The container's default user is UID 10001 with `HOME=/home/app`. Pass `--user "$(id -u):0"` when mounting host files so the container can read them.

## Running the container

Interactive shell with both configs (mount under `/home/app`, the non-root user's `HOME`, and match your host UID so the container can read the mounted files):

```bash
docker run -it \
  --user "$(id -u):0" \
  -v ~/.aws:/home/app/.aws \
  -v ~/.kube:/home/app/.kube \
  heyvaldemar/aws-kubectl bash
```

If you pulled an amd64-only tag on an ARM/M-series Mac:

```bash
docker run --platform linux/amd64 -it \
  --user "$(id -u):0" \
  -v ~/.aws:/home/app/.aws \
  -v ~/.kube:/home/app/.kube \
  heyvaldemar/aws-kubectl bash
```

### Execute commands directly (no shell)

```bash
# List S3 buckets
docker run --rm \
  --user "$(id -u):0" \
  -v ~/.aws:/home/app/.aws \
  heyvaldemar/aws-kubectl aws s3 ls

# Get Kubernetes nodes
docker run --rm \
  --user "$(id -u):0" \
  -v ~/.kube:/home/app/.kube \
  heyvaldemar/aws-kubectl kubectl get nodes
```

## Build it yourself

```bash
docker build -t aws-kubectl:local .
./scripts/smoke-test.sh aws-kubectl:local
```

[docs/building.md](docs/building.md) has the build arguments, the build for both architectures, what the smoke test checks, and the checks with your own credentials mounted.

## Security notes

- Runs as non-root by default (UID 10001, GID 0) as of v2.0.
- `kubectl` binaries are checksum-verified during build.
- APT is minimal (`--no-install-recommends`) and lists are cleaned.
- Pin `KUBE_VERSION` in CI for reproducibility.

## Run as root (override)

If a specific workflow requires root inside the container (e.g. installing additional `apt` packages at runtime, or restoring pre-v2.0 behaviour), override the user:

```bash
docker run --rm --user 0:0 heyvaldemar/aws-kubectl bash
```

## Standardization reference

How this image is built, signed, tagged and rebuilt is written up as a standard for any repository with a Dockerfile: [`IMAGE-PUBLISHING-RUNBOOK.md`](https://github.com/heyvaldemar/self-host-repo-hardening-runbook/blob/main/IMAGE-PUBLISHING-RUNBOOK.md), six phases, an optional move to a non-root user, and the pitfalls this repository met on the way.

## Licences

The image is labelled `MIT AND Apache-2.0`. Whose is what:

| What | Licence | Where the text is |
|---|---|---|
| This repository: the `Dockerfile`, the scripts, the tests | MIT | [LICENSE](LICENSE) |
| kubectl, from the Kubernetes project | Apache-2.0 | `/licenses/kubectl` in the image |
| AWS CLI v2, from Amazon Web Services | Apache-2.0 | `/licenses/aws-cli` in the image, with `THIRD_PARTY_LICENSES`, AWS's own list for the libraries inside it |
| Ubuntu's packages, `jq`, `curl` and `unzip` among them | each its own | `/usr/share/doc/<package>/copyright` in the image |
| Pebble, which Ubuntu's base image carries outside any package and nothing here uses | GPL-3.0 | [canonical/pebble](https://github.com/canonical/pebble) |

`tests/licences-test.sh` runs on every build. It fails when a program that neither Ubuntu's base image nor a package brought has no licence in the image, or when the label names other licences than the ones there.

## Bugs, changes and vulnerabilities

Report a bug or ask for a change in [issues](https://github.com/heyvaldemar/aws-kubectl-docker/issues). Pull requests are welcome: the smoke test, the contract test and the planted violations run on them before anything can merge. Report a vulnerability privately, as [SECURITY.md](SECURITY.md) describes.

---

## About the maintainer

<div align="center">

**Maintained by [Vladimir Mikhalev](https://github.com/heyvaldemar)** — Docker Captain · CNCF Ambassador · IBM Champion · AWS Community Builder

[YouTube](https://www.youtube.com/channel/UCf85kQ0u1sYTTTyKVpxrlyQ?sub_confirmation=1) · [Blog](https://heyvaldemar.com) · [LinkedIn](https://www.linkedin.com/in/heyvaldemar/)

</div>