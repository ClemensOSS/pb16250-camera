# Package migration and removal

Return to the [package installation guide](packages.md).

## Migration


A machine previously used for camera experiments needs migration first.
Package preinstall checks reject known manual `/usr/lib` libraries, manual
systemd/tmpfiles overrides, and unmanaged matching `/usr/src` directories.
These guards do not discover every possible previous installation.

Before installing, stop/disable old camera services, back up calibration and
installed files, remove old camera packages through APT, unregister manual
camera DKMS versions, and archive their sources and manually installed files.
Use an explicit inventory: preserve Debian firmware, kernel images/headers,
stock USBIO and the machine's `/var/lib/dkms/mok.key` and `mok.pub`.
Remove camera-related DKMS entries only; another machine may also use DKMS
for networking, graphics or other unrelated hardware.

Keep a machine-specific inventory and recovery copy outside this repository.
Archive old `/etc/camera` for comparison; do not copy it over package defaults
without reviewing it. On a clean installation, no migration is needed.

## Updates and removal

For a camera-package update, close applications using the camera, install the
complete new runtime set, check DKMS and power-cycle if drivers changed. Provider
upgrades stop active watchers and instances; enabled watchers start again
automatically for logged-in users. Retain prior package sets and calibration
backups. Downgrading requires the matching set together, normally
using `apt install --allow-downgrades` with all its local runtime `.deb` files.

To remove the packaged camera stack:

```sh
sudo apt purge pb16250-camera pb16250-camera-pipewire \
  pb16250-ipu6-drivers-dkms pb16250-ov05c10-cvs-dkms \
  pb16250-ipu-bridge-dkms pb16250-int3472-dkms pb16250-intel-cvs-led-dkms \
  gstreamer1.0-pb16250-icamerasrc libpb16250-camhal0 libpb16250-ipu6-bins
```

Back up any modified `/etc/camera` first: purge removes conffiles. If optional
`-dev` or `-dbgsym` packages were installed, include them in the removal review.
Do not broadly autoremove kernel/firmware packages. Refresh initramfs if needed
and power-cycle before testing the resulting stock-driver state. Package
removal does not restore the earlier manual installation; that uses the retained
migration backup and a separately reviewed restore plan.

## Disable or re-enable capture

From your normal desktop terminal:

```sh
sudo systemctl mask --now "camera-pipewire@$(id -u).path"
sudo systemctl mask --now "camera-pipewire@$(id -u).service"
```

To re-enable, run `pb16250-camera-setup --enable`.
