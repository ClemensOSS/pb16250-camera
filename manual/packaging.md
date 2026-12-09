# Maintainer reference: Debian source packages and sbuild

The integration repository builds six independent Debian source packages and
12 binary packages. Users install the `pb16250-camera` metapackage. Each Intel
repository has its own source package, version, build dependencies and Debian
packaging; a driver-only update does not require a userspace rebuild.

| Source package | Binary packages |
| --- | --- |
| `ipu6-camera-bins` | `libpb16250-ipu6-bins`, `libpb16250-ipu6-bins-dev` |
| `ipu6-camera-hal` | `libpb16250-camhal0`, `libpb16250-camhal-dev` |
| `icamerasrc` | `gstreamer1.0-pb16250-icamerasrc` |
| `ipu6-drivers` | `pb16250-ipu6-drivers-dkms`, `pb16250-ov05c10-cvs-dkms` |
| `pb16250-camera-kernel` | `pb16250-ipu-bridge-dkms`, `pb16250-int3472-dkms`, `pb16250-intel-cvs-led-dkms` |
| `pb16250-camera` | `pb16250-camera-pipewire`, `pb16250-camera` |

The two `-dev` packages are build dependencies, not dependencies of the user
metapackage. Firmware, kernel images/headers and desktop libraries come from
Debian; the custom packages do not duplicate Debian firmware or USBIO.

## Repository and patch structure

```
sources/intel/                  Pinned upstream checkouts
sources/revisions.tsv          Upstream URLs and commits
sources/kernel/                Small clean kernel source snapshots
patches/                       Canonical patches shared with the manual recipe
packaging/versions.tsv          Independent Debian source-package versions
packaging/<source>/debian/      Packaging template for each source package
packaging/common/              Helpers copied into individual source packages
scripts/export-debian-sources.py
scripts/build-debs.sh
scripts/sbuild-packages.sh
```

Currently the Intel checkouts are ignored directories downloaded by step 01,
not Git submodules. They can later become pinned submodules without changing
the exported Debian source layouts. That conversion must also update step
01's checkout validation to accept submodule gitfiles and detached HEADs.

The four Intel source packages use `3.0 (quilt)`: the pinned upstream tree is
an `.orig.tar.xz`, while the package definitions and patches are in a separate
`.debian.tar.xz`. The kernel source package also uses quilt over the extracted
kernel snapshot. Only the locally authored provider/metapackage source uses
`3.0 (native)`.

The exporter assigns the OV05C10 patch to `ipu6-drivers`; the bridge, INT3472
and two CVS patches belong to `pb16250-camera-kernel`. It normalizes the flat
paths used by the manual recipe into the upstream source layouts and creates
`debian/patches/series` in the appropriate exported package. Quilt applies
those patches before the build. Clean upstream checkouts remain unchanged;
DKMS receives already-patched sources. Intel's separate PSYS header patch
still runs through its upstream DKMS definition, exactly once.

`packaging/versions.tsv` gives each upstream snapshot its own date/commit
version and Debian revision. Bump the Debian revision when only its packaging
or local patches change, and update the snapshot version when advancing the
upstream commit. The exporter rejects Intel versions that do not match the
recorded commit/date. The templates' `@source-name@` version placeholders are
resolved during export; the resulting source packages contain normal Debian
control files with no dependency on this integration checkout.

Exact version dependencies select the reviewed combination: the HAL selects
the Intel libraries, icamerasrc selects the HAL, and the integration package
selects icamerasrc and the driver packages. When intentionally changing that
combination, rebuild the affected dependent packages too. Unrelated source
packages retain their own versions.

## Build all packages with sbuild

On the build machine:

```sh
sudo apt install sbuild mmdebstrap uidmap dpkg-dev git python3
bash scripts/01-sources.sh
bash scripts/build-debs.sh
```

Output is under `build/packages/<source>/`, with the completed binary set in
`build/packages/repo/`. The helper refuses to overwrite an existing export;
use `--output build/packages-next` for another one. `JOBS=8` changes the default
four compiler jobs.

The helper creates a dedicated stock-Debian image at
`build/sbuild/trixie-amd64.tar.zst` from the official Debian mirror. It leaves
your existing sbuild cache alone. Each source builds in its own disposable
trixie environment. Successful builds seed sbuild's `--extra-package`
repository for subsequent builds: binaries from the Intel library package
satisfy the HAL build dependencies, and the HAL development package then
satisfies icamerasrc. No component uses the host's installed camera libraries.
Only official trixie and the packages just built are used.

To separate source export from building:

```sh
bash scripts/build-debs.sh --source-only --output build/packages-next
bash scripts/sbuild-packages.sh build/packages-next
```

`build-order.tsv` records the exported source names and versions. To rebuild
one source independently, run sbuild from that source's output directory:

```sh
sbuild --chroot-mode=unshare --dist=trixie --arch=amd64 --arch-all \
  --chroot=/absolute/path/to/build/sbuild/trixie-amd64.tar.zst \
  --extra-package=/absolute/path/to/build/packages-next/repo \
  --no-source --jobs=4 ./*.dsc
```

The extra packages must include the prerequisite versions in `Build-Depends`.
The source archives are self-contained: Git access and network downloads from
upstream are unnecessary during compilation. sbuild installs the declared
build dependencies before disabling build-network access. User namespaces are
required for the unshare backend; configured schroots can build the same
`.dsc` files. No camera hardware, running-kernel headers or MOK key is used
in the package build. DKMS compilation happens on the target at installation.

CI builds the same source packages (see [CI and releases](#ci-and-releases));
there is no signed APT repository. Keep `.dsc`, source archives, `.changes`
and `.buildinfo` alongside release binaries. This is a local package set, not an
official Debian archive submission. Intel's proprietary binaries retain their
license notices and are copied without stripping or DWARF rewriting.

## CI and releases

`.github/workflows/build.yml` runs `ci/build.sh` in a Debian container for
each target in `ci/targets.json`, on every push and pull request, and
weekly:

| Target | Container | Kernel headers |
|---|---|---|
| Debian stable | `debian:trixie` | trixie-backports |

Each build:

1. Fetches the pinned Intel sources (`scripts/01-sources.sh`) and runs the
   unit tests, including the source checks.
2. Builds all source packages with `bash scripts/build-debs.sh`, as an
   ordinary user, in clean trixie sbuild chroots, with sbuild's lintian
   checks.
3. Installs the five DKMS packages and builds their modules against the
   newest trixie-backports kernel headers. This shows that the modules
   compile against the current backports kernel; it does not test hardware.

The weekly run catches a new backports kernel that breaks the module build
without a new commit. The binaries (`out/`) and source packages with sbuild
logs (`out/source/`) are kept as a workflow artifact.

To release, update the `pb16250-camera` version in `packaging/versions.tsv`
and its changelog, commit, then tag and push:

```sh
git tag -a v<version> -m "pb16250-camera <version>" && git push origin v<version>
```

CI then creates the GitHub release from the newest `pb16250-camera` changelog
entry and attaches the ten runtime packages (everything but `-dev` and
`-dbgsym`). The tag must match the `pb16250-camera` version.

To run the CI build locally, use a fresh clone (the container works on it as
root); sbuild needs a privileged container:

```sh
git clone https://github.com/ClemensOSS/pb16250-camera.git /tmp/pb16250-camera-ci
cd /tmp/pb16250-camera-ci
docker run --rm -t --privileged -v "$PWD":/src -w /src \
    -e DIST=trixie -e KERNEL_SUITE=trixie-backports \
    debian:trixie sh ci/build.sh
```

## Installation and migration

User-facing instructions are in the separate [prebuilt package manual](packages.md).
That manual covers prerequisites, existing-installation cleanup, installation,
Secure Boot, activation, browser settings, testing, updates and removal.
The [script manual](README.md) is for the independent source-installation path.

## Validation

Build-time checks inspect actual `.deb` contents for duplicate ownership,
firmware or `/usr/local` payloads, modified vendor binaries, DKMS lifecycle
hooks and module definitions, and runtime dependency resolution. GStreamer
plugin discovery and provider `--help` run without starting capture. A clean
sbuild proves build/installable-artifact consistency; kernel module builds
and hardware behavior still require verification on the target kernel/laptop.

References: [sbuild](https://wiki.debian.org/sbuild),
[dh_dkms](https://manpages.debian.org/trixie/dh-dkms/dh_dkms.1.en.html),
[Debian source formats](https://manpages.debian.org/trixie/dpkg-dev/dpkg-source.1.en.html).
