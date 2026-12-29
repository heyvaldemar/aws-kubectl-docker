# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [2.4.0] - 2026-12-29

**`2` moves from kubectl 1.37 to kubectl 1.38.** Everything else a pipeline uses stays: the user, `HOME`, the working directory, every program on the `PATH`, the AWS CLI major. If your cluster is on Kubernetes 1.36 or older, pin `kube-1.36` (rebuilt every week) or `2.3.3` instead: kubectl is supported within one minor of the API server. `2.3` stays on 2.3.3 with kubectl 1.37.3, and `kube-1.36`, `kube-1.37`, `kube-1.38`, `latest` and `edge` are not touched by this release.

kubectl 1.38 itself removed the `KUBECTL_REMOTE_COMMAND_WEBSOCKETS` and `KUBECTL_PORT_FORWARD_WEBSOCKETS` environment variables, and `kubectl label --list` and `kubectl annotate --list` now refuse to change labels or annotations in the same command. The rest is in the [Kubernetes 1.38 changelog](https://github.com/kubernetes/kubernetes/blob/master/CHANGELOG/CHANGELOG-1.38.md).

There is no 2.3.4 image. 2.3.4 is a release on GitHub whose commit said `[skip ci]`, so nothing was published for it; its changes are in this one.

### Changed

- **A release names the image `main` built, and builds nothing.** A release tag used to start the publish workflow again. That second build was another image than the one `main` had tested, it moved the weekly `kube-<minor>` tags, and its provenance would have named the tag, so the README's `slsa-verifier … --source-branch main` would have refused them until the next Monday. Now `release-image.yml` finds the image `main` built from the release's commit, checks its signature, attestations and provenance the way the README tells a user to, compares it with the image `2` names, and gives that digest its names: `2.4.0`, `v2.4.0`, `2.4`, `2` and, if it is still free, `kube-v1.38.0`. It fails when `main` published no image from that commit, when the image says it is another version, and when a version tag already names another image. `tests/release-plants.sh` shows it each of these on a local registry.
- **The image says which version it is.** `org.opencontainers.image.version` was `latest` on every image built from `main`. It is now the newest version in this file, with `+<commit>` after it while there are unreleased changes.
- AWS CLI 2.44.8 (2.42.5 in 2.3.3), kubectl 1.38.0 (1.37.3), and the current Ubuntu packages. The rebuild that this release names may carry newer patch releases than these; `aws --version` and `/etc/kube-version` say which.

### Added

- **A test that the image says whose software is in it.** `tests/licences-test.sh` lists every program on the image's `PATH` that neither the base image nor a distribution package brought, and fails when one is not in `tests/licences.tsv`, when its licence's text is not in the image, or when the label names other licences than the list. A program added without its licence now stops the build. `tests/plants.tsv` has a plant for each.
- **The smoke test runs the image as an arbitrary UID with GID 0.** OpenShift's `restricted-v2` SCC does not run the image as 10001: it picks a UID from the namespace's range (`1000680000` and the like), keeps GID 0, drops every capability and leaves that UID without an `/etc/passwd` entry. `scripts/smoke-test.sh` now runs `--user 1000680000:0 --cap-drop ALL --security-opt no-new-privileges`, requires `HOME=/home/app` to be writable, `aws --version` and `kubectl version --client` to work, and `aws configure set` and `kubectl config set-context` to write their files under `HOME`. The README has promised "OpenShift-compatible out of the box" since v2.0.0 with no test behind it; the image already passed (checked on the published `latest` of 2026-12-08), and now a rebuild that loses `chmod g=u` on `/home/app` while keeping the 10001 owner, which the old checks pass, is noticed: `tests/plants.tsv` has the plant, and it fails on that line. Tests only: nothing in the image changes.

### Fixed

- **Docker Hub shows the whole README again.** It keeps 25,000 bytes of a page and had dropped the last 5,400: the security notes, the licences and how to report a vulnerability. How to build and test the image moved to [`docs/building.md`](docs/building.md), and the contents list is gone.
- **The README names the Kubernetes minors the image has**: `kube-1.38`, `kube-1.37` and `kube-1.36`. It still said 1.37, 1.36 and 1.35.
- **The links on the Docker Hub page work.** Docker Hub does not know this repository, so `LICENSE`, `SECURITY.md` and every other relative link of the README led to a 404 there. The publish workflow now sends them written out in full, and `tests/docker-hub-page.py` fails when a link leads nowhere or when the page would be longer than the 25,000 bytes Docker Hub keeps.
- **The image says which licences it carries.** `org.opencontainers.image.licenses` said `MIT`, which is the licence of this repository's files, not of kubectl and AWS CLI v2, which are Apache-2.0. It is now `MIT AND Apache-2.0`, the texts are in `/licenses`, with the third-party list AWS ships in the AWS CLI archive, and the README has a Licences section. No program changes.

## [2.3.4] - 2026-12-08

### Added

- **SLSA Build L3 provenance on every published digest.** After the build job has signed a line's index digest and attached the SBOMs and the VEX, `slsa-github-generator` (a reusable workflow GitHub runs in its own job, with its own identity, so the job that builds cannot reach the key that signs the provenance) attaches provenance to it as a signed attestation, and a job on a fresh runner with no login and no secret checks it with `slsa-verifier verify-image` for this repository and `main`. It runs after the tags are named: a failure moves no tag and fails the run. Images published before this release carry the signature, SBOMs and VEX but no provenance, and are not changed. `scripts/verify-release.sh` and the README give the command.
- **A VEX with decisions.** `vex/decisions.json` holds three standing rules and `scripts/make-vex.py` applies them: every finding the scanner reports is `affected`, with the action that follows (no fix exists yet; a fix exists in Ubuntu, which reaches the image with the Monday rebuild for the packages the Dockerfile installs and with the base image's pin for the rest; a fix exists in a component built from a pinned release, which moves with a pull request). Nothing is called `not_affected`: AWS CLI, kubectl and the base's tools are what a job runs, and no check that runs on every image shows a package out of reach. None is left `under_investigation` (a test plants every severity, fix state and package kind). Until now the VEX said `under_investigation` for all 324 findings of 7 December.

### Changed

- `scripts/verify-release.sh` verifies the provenance too (the rehearsal skips it, for a copy has none) and fails when a finding is left `under_investigation`.
- The step that attaches SBOMs and the VEX first checks that the digest carries this run's signature, and fails without attaching anything if it does not. Before, it ran after any outcome of the signing step but a cancellation.

### Security

- **cosign moves from v2.6.1 to v2.6.6** wherever the pipeline installs it: the publish workflow, the signing and SBOM and VEX actions, and the rehearsal. v2.6.6 fixes two medium advisories about the old attestation format ([GHSA-vv3j-mww7-7h5p](https://github.com/sigstore/cosign/security/advisories/GHSA-vv3j-mww7-7h5p), [GHSA-m887-h3mp-ww97](https://github.com/sigstore/cosign/security/advisories/GHSA-m887-h3mp-ww97)). Still the v2 line: signatures stay tag-based on Docker Hub.

## [2.3.3] - 2026-12-02

### Added

- SPDX and CycloneDX SBOMs for each architecture, and an OpenVEX document for each architecture and for the index, attached to every published image as cosign attestations signed by the publish workflow's identity. The VEX starts honest: every finding nobody has reviewed is `under_investigation`; `vex/decisions.json` holds the reviews.
- `scripts/verify-release.sh`, the README's verification commands as a script, and a test that fails when the README and the script disagree. A rehearsal workflow runs the SBOM and VEX steps on a copy of the published image on every pull request that changes them.

### Notes

- No image, tag or contract changes: the attestations are added beside the signature after the tags are named, and a failure to attach them fails the job without moving a tag.

## [2.3.2] - 2026-11-15

### Changed

- **A tag never names an unsigned image.** The build pushes the image by digest, with no tag (`push-by-digest=true`). The signing action signs it, attests it, checks that the signature is on Docker Hub and verifies as this workflow, and only then points the tags at it, with `docker buildx imagetools create --prefer-index=false`, which copies the index as it is, so each tag names the signed digest. In 2.3.1 the tags still moved with the push: anything that failed between the push and the signature left them on an unsigned image for a while, 37 hours here on 2 November 2026 and 89 minutes in heyvaldemar/kubectl-docker on 5 November. A run that cannot sign now names nothing, and every tag keeps naming what it named. The signing test shows it: with signing failing, `latest` stays on the earlier run's signed image and a tag new in that run never appears. The read-back after the tags is unchanged.
- **Cosign is installed before anything is pushed.** The build job installs cosign v2.6.1 before the push, and the signing action finds it there. On 5 November 2026 in heyvaldemar/kubectl-docker, GitHub answered `cosign-installer` 504 after the push; now a failed install fails the job before even the untagged image is pushed.

## [2.3.1] - 2026-11-15

### Added

- **Every tag a run pushes is read back from Docker Hub after signing.** For each one the run resolves the digest the tag names now, and requires that digest's cosign signature (`sha256-<digest>.sig`, HTTP 200) and a `cosign verify` that passes: for the digest this run pushed, as this run's exact workflow identity and commit; for a digest another run has moved the tag to since, as this repository's publish workflow on any ref. A missing signature fails the job. A digest this run built is then signed again; a digest it did not build never is. It also runs after a push refused half way, which is how 2.2.0 went out unsigned: the build reports no digest then, so the tags it had already moved are reported and fail the job, but are not signed. What it found goes to the run summary (`scripts/verify-published.sh`).
- **The signing steps are shown each failure they exist for, before anything is published.** Signing, attesting and reading back are one action, `.github/actions/sign-attest-verify`. The build job runs it after its push, and a new `signing` job runs it six times on throwaway images in a registry on the runner, signed with keys made there. The cases: nothing planted; the real attestation step failing, as it did on 2 November (the job has no OIDC token, so the step fails before it contacts anything; the image is signed before the failure, and the job still fails); signing failing; signing skipped without an error, where the read-back alone fails the job and signs the digest; a tag another run moved to an image signed by a stranger's key (the job fails, and that image is left as it is); and a push that stopped half way (the job fails, nothing is signed). Nothing reaches Docker Hub, GitHub's attestation store or Sigstore's public log. The build waits for it, and so does the required check.

### Changed

- **`SECURITY.md` and the image's `org.opencontainers.image.authors` label give the public contact address**, and `SECURITY.md` links GitHub's form for a private vulnerability report directly. Images published from 2.3.1 on carry the new label; the immutable tags before it keep the one they shipped with. Nothing else in the image changes.

### Fixed

- **Signing no longer depends on the build attestation.** The cosign steps came after `actions/attest-build-provenance` and ran only if it succeeded. On 2 November 2026 Rekor, Sigstore's transparency log, answered that attestation `(502) Bad Gateway` in the weekly run ([41472494237](https://github.com/heyvaldemar/aws-kubectl-docker/actions/runs/41472494237)): the image was already pushed, signing was skipped, and `latest`, `edge` and `kube-1.37` named an unsigned image, `sha256:3276567dbfa21b24ebc48dfac0a02884239b104628c66fae143eff9bf07f640d`, from 15:37 UTC that day until the next push to main replaced it at 04:33 UTC on 4 November. No tag names it now; it can still be pulled by digest, and it stays unsigned, because a signature made now would name a later run than the one that built it. The pushed digest is now signed first, then attested; a failed attestation still fails the job, after the signature exists. It is signed once, not once per tag (the signature belongs to the digest either way), and a failed attempt is tried again twice.
- **The smoke test's HTTPS check gives up after 20 seconds.** `scripts/smoke-test.sh` asked `https://kubernetes.io` with no time limit, so a connection that stalled hung the test until the job's own timeout instead of failing it. `curl --max-time 20` now fails it. Test script only; the image is unchanged.

### Security

- **The Docker Hub token and the JWT are no longer on a command line.** `scripts/cleanup-legacy-tags.sh` and the `dockerhub-tag-cleanup` workflow logged in with the access token inside curl's `-d` argument, and sent the JWT as `-H "Authorization: Bearer …"`: both in curl's arguments, where every user on the machine (or every process on the runner) reads them with `ps`. The login body now reaches curl on stdin (`-d @-`, built by `python3` or `jq` from the environment), and the JWT a config file only the job's user can read (`-K`).

## [2.3.0] - 2026-10-26

### Added

- **A tag per Kubernetes minor: `kube-1.37`, `kube-1.36`, `kube-1.35`.** The three newest minors, each rebuilt every week and on every main build with its current patch release and the week's security updates, and never moved to another minor. `latest` follows the newest minor, so a pipeline on it got a new kubectl minor the week one shipped, and kubectl is supported within one minor of the API server. Nothing about the existing tags changes.
- **A contract test against the published image, before anything is published.** The smoke test asks whether the advertised tools work; this asks whether anything a pipeline used yesterday is gone today: every executable on `PATH` (508, advertised or not), the user, `HOME`, working directory, entrypoint, command and `PATH`, the AWS CLI major, and kubectl no older (and on its own minor, on a `kube-<minor>` tag). A deliberate removal must be named in `tests/contract-removed.tsv`. Shown its breaks: a tool nobody advertised (`tar`) removed, the working directory moved.
- **The AWS CLI archive is verified against the AWS CLI team's PGP signature**, by fingerprint, with the key AWS publishes kept in the repository. An archive signed by any other key fails the build (a planted wrong fingerprint is caught). The key expires on 2027-07-01; CI goes red 30 days before.

### Fixed

- **The pinning claim names its one exception.** The README said every
  third-party Action is pinned to a commit SHA; the SLSA generator in
  `release-assets.yml` is pinned by tag, as it must be, and Scorecard counts
  it. The workflow comment that said Scorecard does not count it is corrected
  too.
- **"checksum-verified" now says what is verified.** It said so of both tools
  while only kubectl was checked, against its sha256. This release adds the AWS
  CLI's PGP signature check (above), and the README, the Docker Hub short
  description and the Dockerfile comment say which check covers which tool.
- **PodSecurityPolicy is gone from the docs.** It was removed in Kubernetes
  1.25; the README now refers to the Pod Security Standards `restricted`
  profile and Pod Security Admission, and says which part of that profile the
  image meets (`runAsNonRoot`) and which the pod spec sets.
- **The documentation now matches the image.** Since #40 (2026-09-02) the
  base is Ubuntu 26.04; the README, the OCI description label and the Docker
  Hub short description still said 24.04. 2.0.0 runs 24.04; 2.1.0 and later
  run 26.04.
- **The README no longer says Dependabot refreshes the base image.**
  Dependabot's docker updates were switched off in #57 (2026-09-06); the
  pinned digest moves only by pull request. The weekly rebuild refreshes the
  added packages, kubectl and the AWS CLI, not the base layers.
- **`v1-maintenance` end of support is stated as it happened.** Support ended
  on 2026-07-20, and the tag's last rebuild was on 2026-04-22, so the promised
  security rebuilds did not ship. README and SECURITY.md now say so.
- **The unsigned tags are labelled.** `2.2.0`, `v2.2.0` and `kube-v1.37.1`
  share one unsigned digest; the README's stable pin example is now 2.2.1.
- **The weekly build and a manual dispatch no longer repeat the v2.2.0
  failure.** 2.2.1 limited `sha-<commit>` to branch runs, and the weekly
  schedule and a manual dispatch are branch runs too: each rebuilds a commit
  main has already published, so the next one would have pushed `latest` and
  `edge`, been refused on the existing `sha-<commit>`, and stopped before
  signing, leaving `latest` on an unsigned image. `sha-<commit>` is now added
  only when Docker Hub does not already hold it, the same check
  `kube-<version>` has.

## [2.2.1] - 2026-09-26

### Fixed

- **A release on a commit main has already published now completes.** The
  v2.2.0 run pushed `2.2.0`, `2.2`, `2`, `v2.2.0` and `kube-v1.37.1`, then
  Docker Hub refused `sha-83be903`: the push to main had published that tag
  minutes earlier, and `sha-*` tags are immutable there. The run stopped before
  signing, the build attestation and the Trivy scan, so **the 2.2.0 image
  carries no cosign signature**. Use 2.2.1, the same Dockerfile published
  completely. `sha-<commit>` now comes from branch pushes only, and
  `kube-<version>`, immutable too, is added only when Docker Hub does not
  already hold it: it names the first image that shipped that kubectl.

## [2.2.0] - 2026-09-26

### Added

- **The smoke test runs in CI, and nothing is published before it passes.** `scripts/smoke-test.sh` existed and ran only when someone ran it. A `test` job now builds the image from the commit, runs it, and gates the publish job; the smoke test also checks that the image runs as UID 10001 with a writable `HOME`, the promise of v2.0. `tests/plant-violations.py` rebuilds the image with each promise broken five ways and requires the smoke test to fail on every one.

### Fixed

- **A scan of the published image that cannot finish now fails the run.** The
  Trivy job carried `continue-on-error: true`. Findings never failed it - the
  action's exit code defaults to 0 - so the only thing the flag could hide was a
  scan that did not complete, and then the SARIF upload is skipped too: no
  result in the Security tab and a green run. Every scan here has completed so
  far, which is why nothing showed; the fleet-wide fix for the same flag missed
  this repository because it is not a compose template.

## [2.1.0] - 2026-09-22

### Added
- OpenSSF Scorecard analysis workflow (`.github/workflows/scorecard.yml`).
  Runs weekly on Tuesdays at 06:00 UTC (after the Monday rebuild and cleanup
  workflows), on every push to `main`, and on branch-protection-rule changes.
  Publishes results to the public OpenSSF API (scorecard.dev viewer) and
  uploads SARIF to the GitHub Security tab. README badge added next to the
  license badge; the badge populates automatically after the first run
  completes on `main`.
- Weekly `Docker Hub Tag Cleanup` GitHub Actions workflow
  (`.github/workflows/dockerhub-tag-cleanup.yml`). Deletes `sha-*` image tags
  older than 90 days on Mondays at 07:00 UTC (one hour after the publish
  rebuild), preventing unbounded tag accumulation on Docker Hub. Scheduled
  runs auto-delete; manual `workflow_dispatch` defaults to dry-run for safety.
- `scripts/cleanup-legacy-tags.sh`: one-shot local cleanup for legacy
  long-SHA (40-char hex) tags from the pre-Phase-1 CI era. Dry-run by default;
  `--execute` requires typed `DELETE` confirmation. The 19 target tags are
  hardcoded in the script so the operation is auditable in version control.
- Cosign Verified badge in README linking to the attestations page.

### Changed
- README restructured for evaluator-first audience: added "Why this image?"
  comparison table (vs. `amazon/aws-cli`, `bitnami/kubectl`, Alpine+scripts),
  added "Getting started" quickstart with three concrete invocations, moved
  "Tag management" up to position 6, moved "Breaking Changes in v2.0" down
  to position 7 (after established context), collapsed the Quick Verification
  one-liner wall under `<details>`, reordered badges (security before legal),
  added a Table of Contents, and renamed "Prerequisites" to "Mounting
  credentials" for clarity.
- Badge row reordered: usage → size → CI → security → supply-chain → legal.
- Obsolete "Tagging / Versioning Policy" section removed, superseded by the
  newer "Tag management" section, which reflects current tag categories and
  the 90-day `sha-*` retention policy.
- ABOUT section in README trimmed to a compact maintainer footer (YouTube · Blog · LinkedIn). The Docker CEO recognition video and Scott Johnston quote live in the profile README at [github.com/heyvaldemar/heyvaldemar](https://github.com/heyvaldemar/heyvaldemar), not duplicated into individual repos.

### Removed
- 19 legacy long-SHA image tags from Docker Hub (ranging from ~5 months to
  ~2 years old, all from the pre-Phase-1 CI era). These were never documented
  as stable pins and carried accumulated CVE noise. Current-generation
  consumers use semver tags (`:2.0.0`, `:2.0`, `:2`), floating channels
  (`:latest`, `:edge`, `:v1-maintenance`), the `kube-vX.Y.Z` pin, or short
  `sha-*` tags for the last 90 days of builds. Cosign `.sig` tags were
  preserved.

### Fixed
- README: corrected stale claim about `actions/attest-build-provenance` registry push behavior. The line was introduced in PR #16 when registry push was attempted, but was never updated after PR #20 hotfix flipped `push-to-registry: false` due to Docker Hub OCI referrer credential handoff issues. README now correctly describes attestations as stored in GitHub Attestations only.
- CI workflow: `Install cosign` step now skipped on PR builds, mirroring the existing PR-skip pattern on `Login to Docker Hub`, `Attest build provenance`, and `Sign image with cosign`. Removes ~30s of wasted work per PR build and eliminates GitHub releases CDN as a PR-build flake surface (hit a transient 502 on PR #32 requiring a re-run).
- CI workflow: `kube-v*` tag now only generated on semver tag releases (was
  previously generated on every push, causing Docker Hub immutability conflicts
  after the immutability policy was enabled). Main pushes no longer fail at
  the publish step. The cosign signing step now runs reliably for `:latest`,
  restoring signatures on floating tags.
- CI workflow: cosign signing step now uses `set -euo pipefail` and explicit
  per-tag error handling, preventing silent partial signing failures.
- OpenSSF Scorecard publication to `api.scorecard.dev`, corrected the
  `ossf/scorecard-action` pin from the annotated tag object SHA (`99c09fe`)
  to the actual commit SHA (`4eaacf0`). The previous pin used the tag object
  SHA returned by GitHub's `git/refs/tags/...` API; Scorecard's
  imposter-commit verification rejected it and refused to publish results,
  blocking README badge activation. `v2.4.3` itself is unchanged.
- CI workflow: `sha-*` tag emission scoped to `push` and `pull_request`
  events only. Same root cause as the prior `kube-v*` and `:latest` fixes:
  the weekly scheduled rebuild and `workflow_dispatch` reuse the source SHA
  but produce a fresh image manifest digest (newer base layers), and pushing
  to `sha-<X>` is rejected by Docker Hub's tag-immutability policy with
  HTTP 403. Surfaced by the 2026-05-04 cron run, which collided with the
  `sha-0546ce8` tag pushed earlier the same day by the Dependabot
  `github/codeql-action` bump (PR #36). Fix mirrors the `kube-v*` pattern:
  `enable=${{ github.event_name == 'push' || github.event_name == 'pull_request' }}`.
  PR builds keep emitting the tag for label completeness; `push: false` keeps
  it out of the registry. Schedule and manual dispatch now only re-tag the
  mutable `:latest` and `:edge` channels with fresh base layers, preserving
  the "first push owns the immutable `sha-*` tag" semantic that downstream
  consumers depend on.

## [2.0.0] - 2026-04-21

### BREAKING CHANGES
- Container now runs as non-root user (UID 10001, GID 0) by default. Users who depend
  on running as root must override with `--user 0:0`. Volume mounts may require
  adjusted file ownership or `--user "$(id -u):0"` so the container can read the
  mounted host files. See the README "Breaking Changes in v2.0" section for the full
  migration guide.
- Default `WORKDIR` changed from `/` to `/home/app`. Scripts that assumed a specific
  working directory should set it explicitly via `-w` or `WORKDIR`.
- Default mount paths for AWS and kube configs documented as `/home/app/.aws` and
  `/home/app/.kube` (previously `/root/.aws` and `/root/.kube`). The old paths still
  work if you mount there and override with `--user 0:0`, but are no longer the
  documented contract.

### Added
- Non-root runtime user `app` (UID 10001, primary GID 0) created via `useradd
  --system`. Home directory `/home/app` is owned by UID 10001, GID 0 with group-write
  permissions (`chmod g=u`) for OpenShift SCC `restricted-v2` compatibility.
- `HOME=/home/app` set via `ENV` so kubectl and AWS CLI cache directories
  (`~/.kube/cache`, `~/.aws/cli/cache`, `~/.aws/sso/cache`) resolve correctly for
  users who override `--user`.
- Compatibility with OpenShift Security Context Constraints (SCC) `restricted-v2`
  profile and Kubernetes `restricted` Pod Security Standard.
- README "Breaking Changes in v2.0" section at the top of the document, with Docker
  and Kubernetes migration examples and the `v1-maintenance` escape hatch.
- README "Run as root (override)" section documenting `--user 0:0` for workflows that
  need root inside the container.
- Workflow tag patterns `type=semver,pattern={{major}}` (produces `2`) and
  `type=ref,event=tag` (produces `v2.0.0`), so consumers can pin at three granularities:
  `heyvaldemar/aws-kubectl:2`, `:2.0`, or `:2.0.0`.
- Multi-stage `Dockerfile` with a dedicated `builder` stage. Build-only intermediate
  artefacts (the downloaded AWS CLI zip, its extracted tree, the kubectl archive and
  its checksum file) no longer pollute the final image.
- `# syntax=docker/dockerfile:1.7` directive for modern BuildKit features.
- Full OCI image labels: `org.opencontainers.image.{title,description,authors,vendor,source,documentation,url,licenses,revision,created}`
  plus `io.heyvaldemar.kubectl.version`.
- Resolved kubectl release is written to `/etc/kube-version` inside the image for runtime
  inspection and drift detection.
- Build arguments `VCS_REF` and `BUILD_DATE` stamped into image labels on every build.
- `.hadolint.yaml` configuration (with a documented exception for `DL3008`; weekly rebuilds
  pick up Ubuntu security updates).
- `CHANGELOG.md` following the Keep a Changelog format.
- README badges for Docker Pulls, image size, build status, and license.
- README "Supply chain" section describing the Phase 1 hardening work and teasing Phase 2
  (Cosign signatures, SBOM attestations, SLSA provenance) and Phase 3 (non-root runtime).
- GitHub Actions workflow `publish.yml` replacing the previous single-job pipeline, now
  with a separate `lint` job (`hadolint` + `shellcheck`) that blocks the build, metadata
  via `docker/metadata-action`, multi-arch build (`linux/amd64`, `linux/arm64`),
  GitHub Actions cache (`type=gha,mode=max`), weekly rebuild schedule (Mondays 06:00 UTC),
  pull-request dry-run builds (`push=false`), and a Docker Hub description sync step on
  pushes to `main`.
- All third-party GitHub Actions pinned to a commit SHA with a `# vX` version comment.
- Cosign keyless image signatures (Sigstore OIDC) on every published digest.
- SBOM attached to every published image (SPDX format via BuildKit).
- SLSA build provenance attestation (`provenance: mode=max`) on every published image.
- GitHub native build provenance attestation via `actions/attest-build-provenance`.
- Trivy vulnerability scan on every published image, uploading SARIF to the GitHub
  Security tab (CRITICAL and HIGH severities, fixable CVEs only).
- `SECURITY.md`: vulnerability disclosure policy and supply-chain verification
  instructions.
- `LICENSE`: canonical MIT license text at repo root.
- `.dockerignore`: excludes repo metadata from the build context.
- README "Upgrade Notes" section: flags the `v2.0` non-root breaking change on the
  horizon.
- README "Verifying signatures" subsection: `cosign verify` invocation for the
  published image.

### Changed
- Default `USER` directive changed from root (implicit) to `10001:0`.
- Default `WORKDIR` changed to `/home/app`.
- README volume-mount examples updated to mount under `/home/app/.aws` and
  `/home/app/.kube` with `--user "$(id -u):0"` so host files remain readable by the
  container's non-root user.
- README `## Run as non-root (optional)` section renamed to `## Run as root
  (override)` and rewritten. Non-root is now the default, the escape hatch is root.
- `scripts/smoke-test.sh` now fails hard on missing tools (no `|| true` fallbacks for core
  checks), asserts that `/etc/kube-version` matches `kubectl version --client`, and prefers
  `sh -c` over `bash -lc`.
- README "Build Instructions" section documents the new `VCS_REF` and `BUILD_DATE` build
  arguments and recommends stamping them for release builds.
- Workflow triggers expanded from "push to main" only to include pull requests, semver
  tags `v*.*.*`, a weekly cron, and manual dispatch.
- Workflow permissions tightened to the least-privilege set required for each action
  (`contents: read`, `packages: write`, `id-token: write`, `attestations: write`,
  `security-events: write`).
- Workflow concurrency is keyed per-ref; in-progress runs are cancelled only for pull
  requests so branch/tag builds always complete.
- CI: explicit `flavor: latest=false` in metadata-action: `:latest` now only bumps on
  main pushes, not on semver tag pushes.
- `unzip` is installed into the final image via an explicit multi-stage `COPY`/install
  path rather than side-effect-ing from the AWS CLI extraction step, but remains present
  in the runtime toolchain. Retained for backwards compatibility with users of
  `heyvaldemar/aws-kubectl:latest` who rely on `unzip` for ad-hoc zip extraction in CI
  pipelines; removal is deferred to a future major release after a deprecation notice.
- Dockerfile base image pinned by digest (`ubuntu:24.04@sha256:…`) for reproducible,
  auditable builds. Dependabot's `docker` ecosystem tracks upstream digest bumps weekly.
- CI permissions narrowed from workflow-scope to per-job least-privilege. `lint`:
  `contents: read`; `build`: `contents: read`, `packages: write`, `id-token: write`,
  `attestations: write`, `security-events: write`; `scan-trivy`: `contents: read`,
  `security-events: write`; `dockerhub-description`: default (empty) permissions.
- CI jobs and the long-running build step gained explicit `timeout-minutes` ceilings
  (`lint: 5`, `build: 30`, `Build and push` step: `20`, `scan-trivy: 10`,
  `dockerhub-description: 5`) replacing the GitHub default of 360 minutes.
- Dependabot groups minor/patch `github-actions` and `docker` ecosystem bumps into a
  single PR each week; major bumps continue to open individual PRs.
- Docs: unified About footer with canonical block (reusable across heyvaldemar public
  repos); Docker Hub short-description trimmed from 109 bytes to 82 bytes so it stops
  being silently truncated by Docker Hub.
- CI: `actions/attest-build-provenance` no longer pushes attestations as OCI referrers
  to Docker Hub (unreliable credential handoff); attestations remain available via
  GitHub Attestations storage at
  `https://github.com/heyvaldemar/aws-kubectl-docker/attestations`.

### Removed
- `.github/FUNDING.yml`: sponsor discovery moves to heyvaldemar.com.
- Legacy README sections: first-person bio, paid-membership tier references, affiliate
  links (VPN/password-manager partner links, Udemy), `kit.co` gear shortcuts,
  cryptocurrency wallet addresses, Discord invite, octocat gif, and footer SVG.

### Security
- `kubectl` binaries continue to be verified against the upstream SHA-256 checksum
  published at `dl.k8s.io` before installation. Verification now happens inside the
  isolated builder stage.
- Non-root runtime by default removes an implicit privilege-escalation risk in
  workflows that previously inherited root from `:latest`.

### Migration
- Existing `v1.x` users: pin to `heyvaldemar/aws-kubectl:v1-maintenance` for 90 days
  (through 2026-07-20) of security updates while migrating. After that date the
  `v1-maintenance` tag is frozen: no further rebuilds.
- Most CI workflows (no volume mount, one-shot `aws`/`kubectl` commands) will work
  unchanged.
- Docker volume-mount workflows: add `--user "$(id -u):0"` and change the mount path
  from `/root/.aws` → `/home/app/.aws` (same for `.kube`).
- Kubernetes workloads: set `securityContext.runAsUser: 10001`,
  `runAsGroup: 0`, `fsGroup: 0`. See the README "Breaking Changes in v2.0" section
  for the full spec.

[Unreleased]: https://github.com/heyvaldemar/aws-kubectl-docker/compare/v2.4.0...HEAD
[2.4.0]: https://github.com/heyvaldemar/aws-kubectl-docker/compare/v2.3.4...v2.4.0
[2.3.4]: https://github.com/heyvaldemar/aws-kubectl-docker/compare/v2.3.3...v2.3.4
[2.3.3]: https://github.com/heyvaldemar/aws-kubectl-docker/compare/v2.3.2...v2.3.3
[2.3.2]: https://github.com/heyvaldemar/aws-kubectl-docker/compare/v2.3.1...v2.3.2
[2.3.1]: https://github.com/heyvaldemar/aws-kubectl-docker/compare/v2.3.0...v2.3.1
[2.3.0]: https://github.com/heyvaldemar/aws-kubectl-docker/compare/v2.2.1...v2.3.0
[2.2.1]: https://github.com/heyvaldemar/aws-kubectl-docker/compare/v2.2.0...v2.2.1
[2.2.0]: https://github.com/heyvaldemar/aws-kubectl-docker/compare/v2.1.0...v2.2.0
[2.1.0]: https://github.com/heyvaldemar/aws-kubectl-docker/compare/v2.0.0...v2.1.0
[2.0.0]: https://github.com/heyvaldemar/aws-kubectl-docker/releases/tag/v2.0.0
