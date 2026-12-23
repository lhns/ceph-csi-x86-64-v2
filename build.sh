#!/usr/bin/env bash
# Builds upstream ceph-csi $CEPH_CSI_VERSION with its own Makefile, on the EL9 (x86-64-v2) base pinned in
# versions.Dockerfile.
#   build.sh checkout     clone ceph/ceph-csi at that tag into ./src (a version listed in forks.txt: the fork's commit),
#                         point build.env at our base, apply patches/
#   build.sh image        make image-cephcsi -> quay.io/cephcsi/cephcsi:<tag>, the name upstream's e2e deploys
#   build.sh make ARGS    any other upstream make target
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
src=$here/src

pin() { awk -v s="$1" '$1 == "FROM" && $4 == s { print $2 }' "$here/versions.Dockerfile"; }
version=${CEPH_CSI_VERSION:-}
base=$(pin base)
final=$(pin final)

case ${1:-} in
checkout)
	[ -n "$version" ] || { echo "set CEPH_CSI_VERSION, e.g. v3.18.0" >&2; exit 2; }
	read -r _ repo ref < <(awk -v v="$version" '$1 == v' "$here/forks.txt") || true
	if [ -n "${ref:-}" ]; then
		git init --quiet "$src"
		cd "$src"
		git fetch --quiet --depth 1 "https://github.com/$repo" "$ref"
		git checkout --quiet FETCH_HEAD
		# The image is tagged and reports the version of build.env; make it the fork's.
		sed -i "s|^CSI_IMAGE_VERSION=.*|CSI_IMAGE_VERSION=$version|" build.env
	else
		git clone --quiet --depth 1 --branch "$version" https://github.com/ceph/ceph-csi "$src"
		cd "$src"
	fi
	# Upstream's only x86-64-v3 dependency is its EL10 base; Tentacle ships the same packages for EL9.
	sed -i -e "s|^BASE_IMAGE=.*|BASE_IMAGE=$base|" \
		-e "s|^FINAL_BASE_IMAGE=.*|FINAL_BASE_IMAGE=$final|" \
		-e 's|^\(CEPH_RELEASE_RPM=.*\)/el10/noarch/ceph-release-1-1\.el10\.noarch\.rpm$|\1/el9/noarch/ceph-release-1-1.el9.noarch.rpm|' \
		build.env
	grep -qx "BASE_IMAGE=$base" build.env || {
		echo "build.env: BASE_IMAGE not rewritten; upstream changed it" >&2; exit 1; }
	# Absent before v3.18.1. Where present, the Makefile passes it after $(CPUSET), so it wins.
	! grep -q '^FINAL_BASE_IMAGE=' build.env || grep -qx "FINAL_BASE_IMAGE=$final" build.env || {
		echo "build.env: FINAL_BASE_IMAGE not rewritten; upstream changed it" >&2; exit 1; }
	grep -q '^CEPH_RELEASE_RPM=.*/el9/noarch/ceph-release-1-1\.el9\.noarch\.rpm$' build.env || {
		echo "build.env: CEPH_RELEASE_RPM not rewritten; upstream changed it" >&2; exit 1; }
	# EPEL's thrift0.25 obsoletes thrift <= 0.25.0-2, so asking for `thrift` by name no longer resolves next to
	# Tentacle's ceph-common (needs libthrift-0.25). Dropped, the dependency pulls in thrift0.25.
	sed -i 's|--enablerepo=crb thrift |--enablerepo=crb |' deploy/cephcsi/image/Dockerfile
	! grep -q -- '--enablerepo=crb thrift ' deploy/cephcsi/image/Dockerfile
	# Fixes to upstream's e2e harness (e2e/ only, not in the image). A patch that reverses cleanly is
	# upstream already; one that neither applies nor reverses fails the build.
	for p in "$here"/patches/*.patch; do
		if git apply --check "$p" 2>/dev/null; then
			git apply "$p"
		elif git apply --reverse --check "$p" 2>/dev/null; then
			echo "${p##*/}: already upstream, skipped"
		else
			echo "${p##*/} does not apply to $version" >&2
			exit 1
		fi
	done
	# Committed so upstream's "tree is clean" checks (mod-check, check-all-committed) still apply.
	git add -A
	git -c user.name=ceph-csi-x86-64-v2 -c user.email=noreply@github.com commit --quiet -m "x86-64-v2 base, e2e fixes"
	git --no-pager show --stat --format='%h %s' HEAD
	git --no-pager diff HEAD^ HEAD
	;;
image)
	cd "$src"
	labels=(
		org.opencontainers.image.source=https://github.com/lhns/ceph-csi-x86-64-v2
		org.opencontainers.image.version="$version"
		org.opencontainers.image.revision="${GITHUB_SHA:-unknown}"
		org.opencontainers.image.base.name="$final"
		io.github.lhns.ci-run="${GITHUB_SERVER_URL:-}/${GITHUB_REPOSITORY:-}/actions/runs/${GITHUB_RUN_ID:-}"
	)
	# Makefiles before v3.18.1 don't forward FINAL_BASE_IMAGE; $(CPUSET) is the free slot in their
	# `docker build` line. From v3.18.1 build.env carries it, rewritten in checkout.
	make image-cephcsi CONTAINER_CMD=docker GOARCH=amd64 GIT_COMMIT="$(git rev-parse HEAD^)" \
		CPUSET="--build-arg=FINAL_BASE_IMAGE=$final $(printf -- '--label=%s ' "${labels[@]}")"
	;;
make)
	shift
	cd "$src"
	make CONTAINER_CMD=docker GOARCH=amd64 "$@"
	;;
*)
	sed -n '2,5p' "$0" >&2
	exit 2
	;;
esac
