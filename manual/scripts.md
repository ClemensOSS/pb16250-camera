# Script reference

For installation, follow the [source installation guide](README.md).


All numbered scripts support `--help`. Only 00, 01, and 08 have `--plan`;
there is no general dry-run flag. A failed command stops the script and leaves
its partial work available for inspection. No automatic rollback takes place.
Run commands individually and resolve errors before continuing.

| Script | Run as | Reads | Writes / side effects |
| --- | --- | --- | --- |
| `00-prerequisites.sh` | root; plan as user | OS, architecture, DMI, existing APT file | Backports source, APT packages including kernel/headers, firmware and build dependencies |
| `01-sources.sh` | user | `sources/revisions.tsv`, kernel checksums | Missing Git checkouts under `sources/intel/`; validates existing ones |
| `02-build-modules.sh` | root; preparation can run as user | Pinned sources, local patches, current kernel headers | Versioned `/usr/src` trees, DKMS registrations/builds and signing material |
| `03-build-userspace.sh` | user | Clean pinned Intel repositories | Copies and builds under `build/RELEASE/`, staged userspace and checksums |
| `04-install-stack.sh` | root | Stage manifests, DKMS builds, MOK and package ownership | Backup, `/usr` and `/etc` files, DKMS installation and overrides, linker cache, initramfs |
| `05-verify-stack.sh` | user | Installed/loaded modules, media graph, journal | Diagnostic output only; no camera stream |
| `06-pipewire.sh` | root; staging as user | Provider C source, development libraries | Provider binary, systemd template, tmpfiles definition; daemon reload |
| `07-rollback.sh` | root | A particular step-04 backup | Restores prior userspace/DKMS state for the matching running kernel |
| `08-enable-autoinstall.sh` | root; plan/staging as user | Existing camera registrations, MOK, overrides | Backed-up `/etc/dkms` policy files only |

### 00: dependencies and APT

Checks Debian 13, amd64 and the PB16250 model before changing the system.
Creates `/etc/apt/sources.list.d/debian-backports.sources` if absent; refuses
an existing file with different contents. Runs `apt-get update` and installs
the declared packages. This can upgrade already installed dependencies. It
does not reboot. Its `--plan` prints intended work without invoking APT.

### 01: reproducible source inputs

Clones only missing repositories, creates their `feature/pb16250-camera`
branch at the recorded commit and sets its upstream tracking branch. Existing
checkouts must have the expected HEAD, origin, tracking branch and clean
working tree. It never resets existing checkouts. `--check` performs validation
without downloading. Kernel snapshots are verified with `SHA256SUMS`.

### 02: patched sources, DKMS builds and signing

Checks the model, running kernel minimum, matching headers and that the
on-disk USBIO modules come from Debian's `kernel/` directories. Produces these
five DKMS registrations:

| DKMS name | Source and local behavior |
| --- | --- |
| `ipu6-drivers` | Intel PSYS and supporting sensors; upstream DKMS applies its header patch, and the install list excludes OV05C10 |
| `ipu-bridge` | Kernel bridge plus the OV05C10 link-frequency patch |
| `int3472` | Three kernel INT3472 modules plus handshake delay |
| `intel-cvs-led` | Kernel CVS plus legacy-protocol and ownership retry patches |
| `ov05c10-cvs` | Separate Intel OV05C10 sensor with runtime-PM control fix |

Copies sources before patching, applies patches with zero fuzz, and refuses
existing destination trees. Each tree contains its own `dkms.conf` with
`AUTOINSTALL=yes` and a 7.2.6 minimum. `dkms add` registers each tree; `dkms
build` compiles for the running kernel and signs using the machine's DKMS key.
The script checks that the generated modules carry a signer. It does not
install/load the modules or enroll the key. Registration does enable future
DKMS autoinstall attempts during kernel/header updates.

To inspect patched source trees without registering or building:

```sh
bash scripts/02-build-modules.sh --prepare-only --output /tmp/pb16250-source-review
```

The same kernel, header and source checks still apply. Use a fresh destination.

### 03: userspace staging

Copies Intel binary libraries, headers, pkg-config metadata and firmware into
`build/RELEASE/stage/`. Builds the HAL adaptor and all three plugins (`ipu6`,
`ipu6ep`, `ipu6epmtl`) with CMake and `USE_PG_LITE_PIPE=ON`. Builds the slim HAL
variant of icamerasrc with Autotools, staged HAL dependencies and gstdrmformat
disabled. `JOBS=8 bash scripts/03-build-userspace.sh` changes parallelism.

This path installs libraries to `/usr/lib` when step 04 is run, whereas the
Debian packages use the multiarch directory. The script checks the plugin's
RUNPATH and that it resolves the staged HAL, resets staged pkg-config prefixes
for deployment, then records file hashes and symlink targets. Staged firmware
is not permission to overwrite Debian-owned firmware during installation.

### 04: backed-up installation

Revalidates sources, signing/enrollment, staged file hashes and symlinks,
DKMS build state and custom override conflicts. Refuses active camera
producers. Before copying, examines every destination: retains Debian-owned
firmware and identical package-owned files, rejects other package conflicts,
and rejects changed `/etc/camera` files rather than overwriting calibration.

The printed `/var/backups/pb16250-camera-TIMESTAMP-PID` contains the kernel and
release identifiers, DKMS status, NUL-separated installed/previous file lists,
previous userspace archive, existing DKMS module archive if present, and saved
DKMS overrides. Keep it. Failure after writes begin can leave a partial install.

Copies the selected files, refreshes `ldconfig`, creates `/run/camera`, writes
camera autoinstall policies and disables legacy USBIO/vision autoinstall. It
uninstalls an installed legacy `vision-drivers` registration for the running
kernel, force-installs the five built registrations, then runs `depmod` and
`update-initramfs`. It does not remove every older DKMS registration, unload
modules or restart capture. Finish with a full power cycle.

### 05: verification after the power cycle

Requires the exact hash-derived release calculated from this checkout. Checks
all five registrations are installed, compares loaded versus on-disk source
versions for bridge/CVS/OV05C10, and checks loaded USBIO is not out-of-tree.
Reads `/dev/media0` for Intel CVS and OV05C10, prints library resolution and
recent kernel messages. Journal permissions may require a separate sudo
journal command. Passing these checks is not a picture, FPS or LED test.
Do not use this script to validate Debian packages: their versions/paths differ.

### 06: provider and systemd installation

Calls `install-pipewire-camera.sh`, which builds the C provider and installs:

- `/usr/local/libexec/ipu6-camera-provider`
- `/etc/systemd/system/camera-pipewire@.service`
- `/etc/tmpfiles.d/camera-hal.conf`

Existing files receive adjacent `.before-TIMESTAMP-PID` copies. The helper
creates tmpfiles and reloads systemd, but does not enable/start the unit or
change existing enablement. Stop an already running producer before replacing
its binary. The service runs as root and publishes to the selected desktop
user's PipeWire socket. Enable it explicitly as shown in the installation guide.

`bash scripts/06-pipewire.sh --destdir /tmp/pb16250-provider-review` stages
these paths under that directory without changing systemd; it still compiles
the provider in `scripts/pipewire-camera/` and needs development dependencies.

### 07: rollback is not a general uninstaller

Accepts only a complete step-04 backup for the running kernel. Stops with an
error if producers are active. Uninstalls that recipe release, disables its
autoinstall, restores saved overrides and reinstalls the previously installed
camera registrations recorded in the backup. Removes files listed by that
installation and extracts saved prior userspace, then refreshes linker/module
caches and initramfs. Requires a power cycle.

It leaves source trees and registrations for review, does not undo APT work,
and does not restore step 06's separately backed-up provider files. The module
archive is retained as recovery material; the script restores modules through
DKMS. A manually assembled older installation without a matching step-04
backup needs a separate inventory and cleanup, not this rollback command.

### 08: future-kernel policy only

Checks installed camera registrations, stock USBIO, signing and override
compatibility. Saves previous overrides, then writes five camera policies and
two disabling policies for USBIO/legacy vision. It refuses custom/version- or
kernel-specific overrides and global `no-autoinstall`. It does not build,
install, unload or reload modules, alter APT or remove old registrations.
`--destdir NEW_STAGING_ROOT` writes the proposed files and backup layout into
a new directory for inspection.

### Shared helpers and maintainer scripts

`common.sh` provides validation and error handling. The release suffix hashes
the source pins, kernel checksums, patches, DKMS policies and numbered scripts.
Changing those inputs changes the expected release; retain the checkout used
for an installation and its backup.

`extract-kernel-sources.sh ARCHIVE NEW_DIRECTORY` verifies the exact audited
kernel tarball checksum and extracts the small unpatched kernel components
and license. It cannot silently update this recipe to another kernel version.

The Debian build helpers (`build-debs.sh`, `export-debian-sources.py`,
`sbuild-packages.sh`) export quilt/native source packages and build in isolated
trixie environments. They do not install the result on the host; their inputs,
outputs and dependency order are documented in the [maintainer reference](packaging.md).
