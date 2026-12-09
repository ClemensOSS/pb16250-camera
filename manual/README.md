# Install from source

For **Dell Pro 16 Plus PB16250, Debian 13 amd64**, with kernel **7.3.4 or newer**.
The tested reference is **7.3.4+deb13-amd64**. Later kernels may need patch updates.
For finished `.deb` files, use the [package guide](packages.md) instead.
Do not mix the two installation methods.

The firmware controls the LED separately: an unlit LED is **not proof that the camera is off**.
Use the **physical camera privacy shutter/switch** when you need privacy.

Run each step separately and stop on errors. Start in this repository:

```sh
cd ~/Code/pb16250_camera_manual_code
```

## 1. Prepare Debian

```sh
bash scripts/00-prerequisites.sh --plan
sudo bash scripts/00-prerequisites.sh
sudo reboot
```

This installs backports kernel/headers, firmware and build dependencies.
Keep the kernel/header metapackages installed and the previous kernel in GRUB.

## 2. Fetch sources and build modules

After booting the new kernel:

```sh
uname -r
bash scripts/01-sources.sh
sudo bash scripts/02-build-modules.sh
```

This fetches pinned Intel sources and builds/signs four DKMS components.
Debian supplies USBIO; no USBIO replacement or `vision-drivers` is needed.

## 3. Check Secure Boot

Follow the [signing-key check and enrollment instructions](checks.md#secure-boot).
Enroll the existing DKMS certificate if Secure Boot requires it, then return here.

## 4. Build and install

Build userspace as your normal user:

```sh
bash scripts/03-build-userspace.sh
```

Close camera applications and stop existing camera producers before installing:

```sh
sudo bash scripts/04-install-stack.sh
sudo poweroff
```

Keep the backup path printed by step 04. Installation checks package ownership
and configuration conflicts, installs the stack, and updates initramfs.
A full power cycle resets CVS firmware. Power on again, then verify:

```sh
bash scripts/05-verify-stack.sh
```

## 5. Enable and test

From your normal desktop terminal:

```sh
sudo bash scripts/06-pipewire.sh
sudo systemctl enable --now "camera-pipewire@$(id -u).service"
```

Choose **Dell IPU6 Camera** in your application. Capture starts on demand.
Follow the [browser settings and picture test](checks.md#camera-test).
Your desktop needs PipeWire and its matching portal backend.

## Updates and rollback

Follow the shared [kernel update instructions](checks.md#kernel-updates).
New installations already enable DKMS autoinstall. For older installations,
see [step 08](scripts.md#08-future-kernel-policy-only).

To restore a step-04 backup, stop camera producers, boot the kernel recorded
in the backup, and replace the example path below with your backup path:

```sh
sudo bash scripts/07-rollback.sh /var/backups/pb16250-camera-TIMESTAMP-PID
sudo poweroff
```

Rollback restores prior camera modules/userspace, not APT packages or step 06's
provider files. The provider installer keeps separate `.before-*` backups.
A first-install rollback may leave the stock system without a working camera.

See [troubleshooting](checks.md#troubleshooting), the [script reference](scripts.md),
and [source/patch provenance](sources.md) for details. Keep the checkout used
for installation: source, patch and script changes affect its release identifier.
