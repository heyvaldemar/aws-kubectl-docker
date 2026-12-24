# Building and testing the image

The `Dockerfile` accepts the following build arguments:

| ARG          | Default    | Purpose                                                                  |
|--------------|------------|--------------------------------------------------------------------------|
| `KUBE_VERSION` | `latest` | Pin a specific `kubectl` release (e.g. `v1.38.0`). `latest` fetches the current stable from `dl.k8s.io`. |
| `VCS_REF`      | `unknown`| Commit SHA, stamped into `org.opencontainers.image.revision`.             |
| `BUILD_DATE`   | `unknown`| ISO-8601 build timestamp, stamped into `org.opencontainers.image.created`.|
| `TARGETARCH`   | auto     | Target architecture (`amd64`/`arm64`). Supplied automatically by `buildx`.|

## Local single-arch (dev)

```bash
# From the folder with the Dockerfile
docker build -t aws-kubectl:local .
```

## Pin a specific kubectl

```bash
docker build --build-arg KUBE_VERSION=v1.38.0 \
  -t aws-kubectl:local .
```

If `KUBE_VERSION` is omitted, the build fetches the latest stable from `dl.k8s.io`.

## Stamp revision and build date (recommended for release builds)

```bash
docker build \
  --build-arg KUBE_VERSION=v1.38.0 \
  --build-arg VCS_REF="$(git rev-parse HEAD)" \
  --build-arg BUILD_DATE="$(date -u +'%Y-%m-%dT%H:%M:%SZ')" \
  -t aws-kubectl:local .
```

## Multi-arch build & push (amd64 + arm64)

```bash
docker buildx create --name x --use || docker buildx use x

# Generic tag (no OS name in the tag)
docker buildx build \
  --platform linux/amd64,linux/arm64 \
  --build-arg VCS_REF="$(git rev-parse HEAD)" \
  --build-arg BUILD_DATE="$(date -u +'%Y-%m-%dT%H:%M:%SZ')" \
  -t heyvaldemar/aws-kubectl:latest \
  --push .

# Or pin kubectl in a tag users can reason about
KUBE_VERSION=v1.38.0
docker buildx build \
  --platform linux/amd64,linux/arm64 \
  --build-arg KUBE_VERSION=$KUBE_VERSION \
  --build-arg VCS_REF="$(git rev-parse HEAD)" \
  --build-arg BUILD_DATE="$(date -u +'%Y-%m-%dT%H:%M:%SZ')" \
  -t heyvaldemar/aws-kubectl:kube-$KUBE_VERSION \
  --push .
```

Verify:

```bash
docker buildx imagetools inspect heyvaldemar/aws-kubectl:latest
```

> Optional supply-chain flags (if you want SBOM/provenance):
> `--sbom=true --provenance=true`

## Local build & test (using the repo script)

This repo includes `scripts/smoke-test.sh` to validate the tools in the image. CI runs it on every push and pull request against an image built from the commit, before anything is published: the publish job waits for it. It also checks that the image runs as UID 10001 with a writable `HOME`, and [`tests/plant-violations.py`](../tests/plant-violations.py) proves the test can fail by rebuilding the image with each promise broken, five ways listed in [`tests/plants.tsv`](../tests/plants.tsv): running as root, jq or envsubst left out, the version marker not matching kubectl, and `HOME` left unwritable.

1. **Build locally**

```bash
docker build -t aws-kubectl:local .
```

2. **Run the smoke test**

```bash
chmod +x scripts/smoke-test.sh
./scripts/smoke-test.sh                # defaults to aws-kubectl:local
./scripts/smoke-test.sh your/tag:dev   # test any tag you pass
```

The script checks:

- OS/arch
- Versions: AWS CLI, kubectl (client), jq, envsubst, curl, unzip
- That `/etc/kube-version` matches `kubectl version --client`
- That the image runs as UID 10001, GID 0, with a writable `HOME=/home/app`
- Binary locations & CA bundle
- HTTPS reachability (header-only)
- (Optional) AWS STS + `kubectl` cluster calls if you mount `~/.aws` / `~/.kube`

<details>
<summary>Quick verification one-liners (click to expand)</summary>

```bash
IMG=aws-kubectl:local

# OS/arch
docker run --rm $IMG sh -lc 'uname -a; echo -n "Arch: "; uname -m'

# Core tools & versions
docker run --rm $IMG aws --version
docker run --rm $IMG kubectl version --client --output=yaml
docker run --rm $IMG jq --version
docker run --rm $IMG envsubst --version
docker run --rm $IMG sh -c 'curl --version | head -n1'
docker run --rm $IMG sh -c 'unzip -v | head -n2'

# Resolved kubectl release stamped at build time
docker run --rm $IMG cat /etc/kube-version

# Binaries present where expected
docker run --rm $IMG sh -c 'ls -l /usr/local/bin/kubectl; for b in aws jq envsubst curl unzip; do command -v "$b"; done'

# CA bundle present + HTTPS sanity
docker run --rm $IMG sh -c 'ls -lh /etc/ssl/certs/ca-certificates.crt'
docker run --rm $IMG sh -c 'curl -fsSI -o /dev/null -w "HTTPS OK (%{http_code})\n" https://kubernetes.io'
```

### Optional “real” checks (with mounted config)

```bash
# AWS identity (requires valid creds)
docker run --rm --user "$(id -u):0" \
  -v ~/.aws:/home/app/.aws \
  aws-kubectl:local aws sts get-caller-identity

# Current k8s context & nodes (requires valid kubeconfig)
docker run --rm --user "$(id -u):0" \
  -v ~/.kube:/home/app/.kube \
  aws-kubectl:local kubectl config current-context

docker run --rm --user "$(id -u):0" \
  -v ~/.kube:/home/app/.kube \
  aws-kubectl:local kubectl get nodes -o wide
```

</details>
