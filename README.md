# ceph-csi-x86-64-v2

Upstream [ceph-csi](https://github.com/ceph/ceph-csi), unmodified, built on an x86-64-**v2** base:
`ghcr.io/lhns/ceph-csi-x86-64-v2:<upstream tag>`. The exception are the builds listed in
[`forks.txt`](forks.txt), see [Patched builds](#patched-builds).

## Why

From v3.18.0 upstream builds on Rocky Linux 10 (`build.env`: `BASE_IMAGE=quay.io/rockylinux/rockylinux:10`,
final stage `rockylinux:10-minimal`). EL10 requires x86-64-v3 (AVX2, FMA, BMI), so on older CPUs, e.g. Ivy Bridge,
the image dies with `Fatal glibc error: CPU does not support x86-64-v3`.

This repo changes only the base: Rocky Linux 9 / 9-minimal with the EL9 build of the same Ceph release (Tentacle),
set through upstream's `build.env` and the Dockerfile's `FINAL_BASE_IMAGE`. Everything else is upstream's
`make image-cephcsi`. See [`build.sh`](build.sh).

## Tests

[`ci.yml`](.github/workflows/ci.yml) runs upstream's tests against this build:

- upstream's GitHub checks, target for target: `go-test`, `go-test-api`, `go-lint`, `lint-extras`, `codespell`,
  `mod-check`, `link-check`, `tickgit`, `uncommitted-code-check`, the `e2e.test` build, `image-cephcsi` (amd64);
- upstream's CentOS CI e2e jobs (`ci/centos` branch) and its minikube acceptance workflow, on GitHub runners with
  minikube and Rook, via [`test/e2e.sh`](test/e2e.sh): cephfs, rbd, nfs and nvmeof on Kubernetes 1.33–1.35;
  cephfs, rbd and nfs through the operator, cephfs and rbd through the Helm charts; upgrade from
  `CSI_UPGRADE_VERSION`; Kubernetes external-storage;
- [`test/cpu.sh`](test/cpu.sh): the image's binaries and a librados/librbd/libcephfs smoke test under
  `qemu-x86_64 -cpu IvyBridge` and `-cpu Nehalem`. Upstream's v3.18.0 image must fail the same test.

A few specs fail identically with upstream's own image in this harness; `e2e.sh` tolerates exactly those, by name.
[`e2e-upstream-image.yml`](.github/workflows/e2e-upstream-image.yml) runs one e2e job against upstream's image,
to tell a regression in this build from a harness or runner problem.

[`patches/`](patches) fixes races in upstream's e2e code; `e2e/` only, the image is not patched.
`build.sh checkout` applies them and skips any that upstream has since taken.

## Releasing

[`release.yml`](.github/workflows/release.yml) runs daily. Every stable upstream release from v3.18.0 on that has no
GitHub release here goes through all of the above ([`ci.yml`](.github/workflows/ci.yml), one run per version). If
everything passes, the image is pushed once as `ghcr.io/lhns/ceph-csi-x86-64-v2:<version>`, and a GitHub release
`<version>` records its digest, base images and CI run. A tag that is already in ghcr is never pushed again; it
only gets its missing release. A failed version publishes nothing and is retried the next day.

Pushes and PRs only test, against the newest supported upstream release.
[`versions.Dockerfile`](versions.Dockerfile) pins the Rocky 9 bases (never built); Dependabot bumps them, and the next
new version is built on them. Consumers pin the digest from the release.

`workflow_dispatch` with `dry_run` plans, builds and tests without publishing.

## Patched builds

[`forks.txt`](forks.txt) lists versions that are not upstream tags: `<upstream tag>-lhns.<n> <repo> <commit>`. Such a
version is built from that commit of the fork (upstream's tag plus patches) instead of from upstream's tag, goes
through the same tests and release, and is tagged and pinned like any other. Plain `<upstream tag>` images stay
unmodified upstream.

- `v3.18.2-lhns.1`: [lhns/ceph-csi](https://github.com/lhns/ceph-csi) v3.18.2 plus "rbd: list children only when the
  snapshot limit is reached" (skips `listSnapAndChildren` in `flattenTemporaryClonedImages` below the snapshot limits).

## Decisions

Recorded in [`docs/adr/`](docs/adr). The x86-64-v2 Ceph image itself is built in
[lhns/ceph-nix](https://github.com/lhns/ceph-nix) ([ADR 0003](docs/adr/0003-ceph-image-lives-in-ceph-nix.md)).
