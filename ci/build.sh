#!/bin/sh
# CI build. Run as root in a privileged Debian container with a tty (sbuild
# needs user namespaces and /dev/console), from a scratch checkout of the
# repository; see "CI and releases" in manual/packaging.md:
#
#   docker run --rm -t --privileged -v "$PWD":/src -w /src \
#       -e DIST=trixie -e KERNEL_SUITE=trixie-backports \
#       debian:trixie sh ci/build.sh
#
# Settings (environment), as in ci/targets.json:
#   DIST          release to build for (default: the container's
#                 VERSION_CODENAME); the package scripts support trixie only
#   KERNEL_SUITE  apt suite for the kernel headers, e.g. trixie-backports
#                 (default: the container's own sources)
#
#  1. Fetch the pinned Intel sources (scripts/01-sources.sh) and run the
#     unit tests, which then include the source checks.
#  2. Build all source packages with sbuild (scripts/build-debs.sh), as an
#     ordinary user, into out/ (binaries) and out/source/ (source packages,
#     logs).
#  3. Install the DKMS packages and build their modules against the newest
#     kernel headers of KERNEL_SUITE.
set -eu

export DEBIAN_FRONTEND=noninteractive
. /etc/os-release
DIST=${DIST:-$VERSION_CODENAME}
KERNEL_SUITE=${KERNEL_SUITE:-}

group() { echo "::group::$*"; }
endgroup() { echo "::endgroup::"; }
as_builder() { runuser -u builder -- env HOME=/home/builder "$@"; }

if [ "$DIST" != trixie ]; then
	echo "::error::the package scripts build for trixie only, not $DIST" >&2
	exit 1
fi

group "Install build tools and kernel headers"
if [ -n "$KERNEL_SUITE" ]; then
	cat > /etc/apt/sources.list.d/ci-kernel.sources <<EOT
Types: deb
URIs: http://deb.debian.org/debian
Suites: $KERNEL_SUITE
Components: main
Signed-By: /usr/share/keyrings/debian-archive-keyring.gpg
EOT
fi
apt-get update -q
apt-get install -y -q --no-install-recommends \
	ca-certificates git python3 curl dpkg-dev sbuild mmdebstrap uidmap \
	iproute2 zstd lintian systemd build-essential dkms kmod openssl
apt-get install -y -q --no-install-recommends \
	${KERNEL_SUITE:+-t "$KERNEL_SUITE"} linux-headers-amd64
endgroup

KVER=$(ls /usr/src | sed -n 's/^linux-headers-\(.*-amd64\)$/\1/p' | sort -V | tail -n 1)
VERSION=$(awk '$1 == "pb16250-camera" { print $2 }' packaging/versions.tsv)
echo "pb16250-camera $VERSION for $DIST ($PRETTY_NAME), kernel headers $KVER"

# The package scripts refuse to run as root; sbuild runs unprivileged in
# user namespaces.
id builder > /dev/null 2>&1 || useradd -m builder
grep -q '^builder:' /etc/subuid ||
	usermod --add-subuids 100000-165535 --add-subgids 100000-165535 builder
chown -R builder: .

group "Fetch the pinned Intel sources"
as_builder bash scripts/01-sources.sh
endgroup

group "Unit tests"
as_builder python3 -m unittest discover -s tests -v
endgroup

group "Build all source packages with sbuild"
as_builder env JOBS="$(nproc)" bash scripts/build-debs.sh --output build/packages
endgroup

mkdir -p out/source
cp build/packages/repo/*.deb out/
for f in build/packages/*/*; do
	case $f in
	build/packages/repo/*) ;;
	*:*) ;; # sbuild's timestamped log; the .build symlink is copied instead
	*.dsc | *.tar.* | *.changes | *.buildinfo | *.build) cp "$f" out/source/ ;;
	esac
done
ls -l out out/source

# release notes: the newest entry of the integration package's changelog
sed -n '3,/^ -- /p' packaging/pb16250-camera/debian/changelog | sed '$d' \
	> out/release-notes.md

group "Install the DKMS packages and build the modules"
apt-get install -y -q ./out/*-dkms_*.deb
dkms status
dkms status | sed -n 's|^\([^/]*\)/\([^,:]*\).*|\1 \2|p' | sort -u |
	while read -r module version; do
		dkms build -m "$module" -v "$version" -k "$KVER" --force
	done
endgroup

fail=
for m in $(dkms status | sed -n 's|^\([^/]*\)/\([^,:]*\).*|\1/\2|p' | sort -u); do
	kos=$(find "/var/lib/dkms/$m/$KVER" -name '*.ko*' 2> /dev/null)
	if [ -z "$kos" ]; then
		echo "::error::DKMS did not build $m for $KVER" >&2
		fail=1
	fi
	for ko in $kos; do
		echo "$m: $(basename "$ko"): vermagic $(modinfo -F vermagic "$ko")"
	done
done
[ -z "$fail" ]
