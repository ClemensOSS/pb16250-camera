# Install Debian packages

For **Dell Pro 16 Plus PB16250, Debian 13 amd64**, with kernel **7.3.4 or newer**.
The reference kernel is **7.3.4+deb13-amd64**. Newer kernels may need patch updates.
Build and package checks passed; the packaged stack still needs its first
installation and hardware test on the target laptop.

Use one complete runtime package set. No source checkout or sbuild is needed
on the target; DKMS compiles the modules locally using matching kernel headers.
Do not mix this with the [source installation](README.md).

An unlit camera LED does not prove capture is off. Use the physical privacy shutter.

## 1. Prepare Debian

For an existing experimental/manual camera installation, complete
[migration](package-maintenance.md#migration) before installing new headers or packages.


Check the machine and OS:

```sh
cat /etc/os-release
cat /sys/class/dmi/id/product_name
dpkg --print-architecture
uname -r
```

Use official Debian trixie, trixie-security and trixie-updates sources. Add
trixie-backports if it is not already configured. Inspect existing source files
first; avoid a second entry if backports is already present:

```sh
grep -R -n 'trixie-backports' /etc/apt/sources.list /etc/apt/sources.list.d 2>/dev/null
```

If absent, create `/etc/apt/sources.list.d/debian-backports.sources` with
`sudoedit` and the following contents:

```sh
sudoedit /etc/apt/sources.list.d/debian-backports.sources
```

This follows Debian's documented format, with `non-free-firmware` added for
the Intel firmware package:

```text
Types: deb deb-src
URIs: http://deb.debian.org/debian
Suites: trixie-backports
Components: main non-free-firmware
Enabled: yes
Signed-By: /usr/share/keyrings/debian-archive-keyring.gpg
```

Install kernel/header metapackages and Debian's firmware:

```sh
sudo apt update
sudo apt install -t trixie-backports linux-image-amd64 linux-headers-amd64 firmware-intel-graphics
sudo apt install dkms mokutil kmod v4l-utils gstreamer1.0-tools \
  gstreamer1.0-plugins-base gstreamer1.0-plugins-good gstreamer1.0-pipewire \
  pipewire wireplumber xdg-desktop-portal
```

Use the portal backend for your desktop: GNOME normally has
`xdg-desktop-portal-gnome`; KDE normally has `xdg-desktop-portal-kde`.
Keep the normal desktop audio/session setup. You do not need v4l2loopback.
Debian documents selective backports installation in its
[backports instructions](https://backports.debian.org/Instructions/).

If the installed kernel differs from the running one, save work, reboot into
it, and check before continuing:

```sh
uname -r
test -d "/lib/modules/$(uname -r)/build" && echo 'Matching headers present'
dpkg --compare-versions "$(uname -r | cut -d+ -f1 | cut -d- -f1)" ge 7.3.4
```

The last command must exit successfully. Keep a previous working kernel in
GRUB. Do not install new headers while obsolete camera DKMS entries still
need cleanup: header installation can trigger their rebuilds.

## 2. Install the runtime packages

In this workspace, `packages/runtime/` contains the nine required packages.
`packages/development/` and `packages/debug/` are optional. These local folders
are ignored by Git. To build a set, see the [maintainer guide](packaging.md).

Alternatively, each [GitHub release](https://github.com/ClemensOSS/pb16250-camera/releases)
carries the same nine runtime packages, built by CI with sbuild (see
[CI and releases](../README.md#ci-and-releases)). Download all `.deb` assets of
one release into an empty `packages/runtime/` folder and continue below; there
is no `SHA256SUMS` file there, so skip the checksum command. There is no APT
repository.

Local package links depend on retained build output. When transferring them,
use `cp -aL packages DESTINATION` to copy the actual files.
From the directory containing `packages/`:

```sh
(cd packages/runtime && sha256sum -c SHA256SUMS)
sudo apt install ./packages/runtime/*.deb
sudo dkms status -k "$(uname -r)"
```

Checksums detect corruption; they do not authenticate downloads. Review APT's
transaction. Stop on build failures, legacy-file conflicts or unrelated removals.
All four camera DKMS registrations must show **installed** for the running kernel.
When upgrading from a 7.2.6-based set, APT removes `pb16250-int3472-dkms`;
DKMS then restores the stock INT3472 modules, which already wait long enough
for the sensor handshake.
Preserve local calibration when dpkg asks about `/etc/camera` changes.

## 3. Secure Boot and power cycle

Complete the [signing-key check and enrollment](checks.md#secure-boot), then:

```sh
sudo update-initramfs -u -k "$(uname -r)"
sudo poweroff
```

Power on again so the new modules load and CVS firmware resets.

## 4. Check and test

From your normal desktop terminal:

```sh
pb16250-camera-setup --status
systemctl status "camera-pipewire@$(id -u).service" --no-pager
```

Packages enable the provider automatically for desktop PipeWire sessions.
Choose **Dell IPU6 Camera**, then follow the
[browser settings and picture test](checks.md#camera-test).
The status command checks installation, not actual capture.

See [troubleshooting](checks.md#troubleshooting),
[kernel updates](checks.md#kernel-updates), and
[package updates, removal and disabling](package-maintenance.md).
