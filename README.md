# pb16250-camera

[![build](https://github.com/ClemensOSS/pb16250-camera/actions/workflows/build.yml/badge.svg)](https://github.com/ClemensOSS/pb16250-camera/actions/workflows/build.yml)

Camera support for the **Dell Pro 16 Plus PB16250** on Debian 13: Intel IPU6
with the OmniVision OV05C10 sensor behind a Synaptics SVP7500 vision chip
(CVS). The camera appears in PipeWire as **Dell IPU6 Camera**, at
1920x1080, 30 fps, for browsers and other PipeWire applications.

It combines:

- Intel's [ipu6-drivers](https://github.com/intel/ipu6-drivers) (PSYS and
  the OV05C10 sensor driver), [ipu6-camera-bins](https://github.com/intel/ipu6-camera-bins)
  (firmware libraries, proprietary), [ipu6-camera-hal](https://github.com/intel/ipu6-camera-hal)
  and [icamerasrc](https://github.com/intel/icamerasrc), pinned in
  `sources/revisions.tsv`;
- the `ipu-bridge` and CVS drivers copied from Debian's Linux 7.3.4 source;
- small patches in `patches/`, see Patches and upstream status;
- an on-demand PipeWire provider that only starts the camera while an
  application streams.

The IPU6 core, USBIO and INT3472 drivers come from the Debian kernel
unchanged. The camera LED is not a reliable privacy indicator; use the
physical privacy shutter.

| Package | Contents |
|---|---|
| `pb16250-camera` | metapackage: installs everything below |
| `pb16250-camera-pipewire` | PipeWire provider and its systemd units |
| `gstreamer1.0-pb16250-icamerasrc` | Intel's GStreamer camera source |
| `libpb16250-camhal0` | Intel camera HAL and sensor configuration |
| `libpb16250-ipu6-bins` | Intel IPU6 firmware libraries (proprietary) |
| `pb16250-ipu6-drivers-dkms` | Intel PSYS driver (DKMS) |
| `pb16250-ov05c10-cvs-dkms` | OV05C10 sensor driver, patched (DKMS) |
| `pb16250-ipu-bridge-dkms` | IPU bridge with OV05C10 link frequencies (DKMS) |
| `pb16250-intel-cvs-led-dkms` | CVS driver, patched for this laptop's firmware (DKMS) |

## Supported systems

| System | Status |
|---|---|
| Debian 13 (trixie) with the trixie-backports kernel, 7.3.4 or newer | maintained, built in CI |
| Debian 13 with its stock 6.12 kernel | not supported: needs 7.3.4 or newer |
| Debian testing / unstable | not built: the package scripts target trixie |
| other distributions | not packaged; the install from source is Debian-specific too |

This repository normally follows the Debian backports kernel: when
trixie-backports moves to a new kernel series, the kernel components and
patches are updated to match. CI builds the DKMS modules against the current
backports headers on every push and once a week, so a backports kernel that
breaks the build shows up even without a new commit.

## Installing the backports kernel (Debian stable)

Enable trixie-backports, with `non-free-firmware` for the Intel camera
firmware:

```sh
sudo tee /etc/apt/sources.list.d/debian-backports.sources <<EOF
Types: deb
URIs: http://deb.debian.org/debian
Suites: trixie-backports
Components: main non-free-firmware
Signed-By: /usr/share/keyrings/debian-archive-keyring.gpg
EOF
sudo apt update
```

Install the kernel, its headers and the firmware from backports, then
reboot into it:

```sh
sudo apt install -t trixie-backports linux-image-amd64 linux-headers-amd64 firmware-intel-graphics
sudo reboot
uname -r        # e.g. 7.3.4+deb13-amd64
```

Once installed from backports, the kernel and headers are upgraded from
backports by a normal `apt upgrade`, and DKMS rebuilds the drivers for every
new kernel. The backports kernel is signed by Debian, so it boots with
Secure Boot.

## Secure Boot

With Secure Boot the kernel only loads signed modules. DKMS signs them with
its own key (`/var/lib/dkms/mok.key`, created on the first DKMS build).
After the first build, check `mokutil --test-key /var/lib/dkms/mok.pub`.
If the certificate is missing from the enrolled keys, use
[MOK Watch](https://github.com/ClemensOSS/mok-watch) or enroll it manually.

```sh
sudo mokutil --import /var/lib/dkms/mok.pub   # asks for a one-time password
sudo reboot                                   # MOK manager: Enroll MOK, enter it
mokutil --test-key /var/lib/dkms/mok.pub      # "is already enrolled"
```

Details: [Secure Boot checks](manual/checks.md#secure-boot).

## Install

Pick one of the two ways; don't mix them.

### Debian packages (recommended)

Boot the [backports kernel](#installing-the-backports-kernel-debian-stable)
first. Add the [ClemensOSS Trixie repository](https://clemensoss.github.io/apt/)
with `main contrib non-free`. If you already use the original `main`-only
source, update it using the same guide. APT pulls in the four DKMS drivers,
Intel's proprietary IPU6 libraries and the PipeWire integration.

```sh
sudo apt install pb16250-camera
dkms status
```

Check that all four drivers show `installed` for the running kernel.
With Secure Boot enabled, complete [key enrollment](#secure-boot) if needed.
Save your work, shut down fully to reset the CVS chip, then power on again.

After powering on, choose **Dell IPU6 Camera** in your application. Browsers
need PipeWire camera support switched on; see the
[camera test](manual/checks.md#camera-test). `pb16250-camera-setup --status`
checks the installation.

APT upgrades the stack together. For local builds, see the
[packaging guide](manual/packaging.md). To remove the runtime packages, run

```sh
sudo apt purge pb16250-camera pb16250-camera-pipewire \
    gstreamer1.0-pb16250-icamerasrc libpb16250-camhal0 libpb16250-ipu6-bins \
    pb16250-ipu6-drivers-dkms pb16250-ov05c10-cvs-dkms \
    pb16250-ipu-bridge-dkms pb16250-intel-cvs-led-dkms
```

The [package guide](manual/packages.md) has the details.

### From source, without packages

Numbered scripts build and install the same stack directly, with a backup
for rollback; see the [source install guide](manual/README.md) and the
[script reference](manual/scripts.md).

## Status

The packages are installed and working on the maintainer's PB16250; the
install from source was tested there before (see [camera checks](manual/checks.md)
for what to check).

## Patches and upstream status

The patches in `patches/` are applied to build copies only, never to the
pinned sources; [sources](manual/sources.md) has the details.

| Patch | Upstream | Status |
|---|---|---|
| `ipu-bridge-ov05c10-link-frequency` | Linux | upstream in 7.4 (f9536a8065d9); drop once 7.4 is the minimum |
| `cvs-legacy-protocol-host-id` | Linux | not sent yet; linux-next's own change breaks sensor I2C on this laptop |
| `cvs-ownership-handshake-debug` | Linux | not sent yet |
| `ov05c10-control-runtime-pm` | intel/ipu6-drivers | not sent yet; the in-tree OV05C10 driver lacks the modes the HAL uses |

## Development

### Layout

| Path | What |
|---|---|
| `sources/revisions.tsv` | Intel repositories, branches and pinned commits |
| `sources/intel/` | Intel checkouts, fetched by `scripts/01-sources.sh` (ignored by Git) |
| `sources/kernel/` | `ipu-bridge` and CVS sources from Debian's kernel, with `SHA256SUMS` |
| `patches/` | local changes, shared by the packages and the install from source |
| `packaging/` | Debian packaging of the six source packages; `versions.tsv` holds their versions |
| `scripts/` | numbered install-from-source steps, package build (`build-debs.sh`), helpers |
| `tests/` | unit tests: `python3 -m unittest discover -s tests -v` |
| `manual/` | install guides and maintainer documentation |
| `ci/`, `.github/workflows/` | CI: build targets (`ci/targets.json`) and the build script |

### Updating

Updating an Intel component or moving to a new kernel series means
reviewing the upstream changes and porting the patches; there is no
automatic update. See [sources](manual/sources.md#future-updates-and-installation)
and [building](manual/packaging.md) for the steps and the versioning in
`packaging/versions.tsv`.

### CI and releases

`.github/workflows/build.yml` runs `ci/build.sh` in a Debian container for
each target in `ci/targets.json`, on every push and pull request, and
weekly:

| Target | Container | Kernel headers |
|---|---|---|
| Debian stable | `debian:trixie` | trixie-backports |

Each build:

1. Fetches the pinned Intel sources (`scripts/01-sources.sh`) and runs the
   unit tests, including the source checks.
2. Builds all six source packages with `scripts/build-debs.sh`, as an
   ordinary user, in clean trixie sbuild chroots, with lintian.
3. Installs the four DKMS packages and builds their modules against the
   newest trixie-backports kernel headers. This shows that the modules
   compile against the current backports kernel; it does not test hardware.

All packages and the source packages with their sbuild logs are kept as a
workflow artifact.

To release, raise the `pb16250-camera` version in `packaging/versions.tsv`,
add its changelog entry (`packaging/pb16250-camera/debian/changelog`),
commit, then tag and push:

```sh
git tag -a v<version> -m "pb16250-camera <version>" && git push origin v<version>
```

CI then creates the GitHub release from that changelog entry and attaches
the nine runtime packages (everything but `-dev` and `-dbgsym`). The tag must
match the `pb16250-camera` version.

Future tagged builds also attach `apt.tar` for the
[APT archive](https://github.com/ClemensOSS/apt#publish-another-package).
It preserves Debian filenames, source packages, binary packages and SHA-256
checksums. Debug symbols and build logs stay in CI.

To run the CI build locally, use a fresh clone (the container works on it as
root); sbuild needs a privileged container:

```sh
git clone https://github.com/ClemensOSS/pb16250-camera.git /tmp/pb16250-camera-ci
cd /tmp/pb16250-camera-ci
docker run --rm -t --privileged -v "$PWD":/src -w /src \
    -e DIST=trixie -e KERNEL_SUITE=trixie-backports \
    debian:trixie sh ci/build.sh
```

## Licenses

The scripts, packaging, PipeWire provider and documentation are GPL-2.0-only
(`LICENSE`). The kernel sources and patches are GPL-2.0 like the kernel.
Intel's components keep their own licenses: GPL-2.0 (ipu6-drivers),
Apache-2.0 (camera HAL), LGPL-2.1 (icamerasrc) and Intel's binary
redistribution terms for ipu6-camera-bins, which are not covered by this
repository's license. Each package's `debian/copyright` lists them.

## Contributing

Contributions are welcome: fixes, packaging for other distributions, and
support for other laptops that can reuse these drivers (Intel IPU6 cameras,
OV05C10 sensors). I only actively maintain the Debian packages for Debian 13
with the backports kernel, so packaging for other systems needs someone to
keep it working.

## AI usage

Everything authored in this repository (scripts, packaging, local patches,
the PipeWire provider, CI and documentation) was made with an AI coding
assistant (Claude, by Anthropic), directed by the maintainer, who tests it
on a PB16250. Third-party sources (Intel's repositories, the kernel
sources) are not AI-written. The model used for the initial import is not
recorded; later commits name it in a `Co-Authored-By:` trailer or a
`Model:` line.

## Known gaps

- Only 1920x1080 at 30 fps works; higher modes fail in the HAL.
- The camera LED is controlled by the CVS firmware and is not a reliable
  privacy indicator.
- The patched CVS driver replaces the kernel's own, so the camera stack is
  not yet entirely stock kernel.
