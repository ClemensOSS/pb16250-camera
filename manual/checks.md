# Secure Boot, camera tests and troubleshooting

Both installation methods use these checks. Return to your installation guide
after enrolling the key: [source](README.md) or [packages](packages.md).

## Secure Boot


On a first installation, DKMS automatically generates its signing key and
certificate during the first module build or package installation. To prepare them before
that build, after installing DKMS, run:

```sh
sudo dkms generate_mok
```

The default files are `/var/lib/dkms/mok.key` (private signing key) and
`/var/lib/dkms/mok.pub` (public certificate to enroll). Reuse an existing pair;
do not delete it for a reinstall. If only one file remains, investigate before
generating: DKMS can replace the pair when either file is missing. These
instructions assume Debian's default key paths; review any custom
`mok_signing_key`/`mok_certificate` settings in `/etc/dkms/framework.conf`
or `framework.conf.d/` first. Never publish or commit `mok.key`.

See Debian's [DKMS manual](https://manpages.debian.org/trixie/dkms/dkms.8.en.html#generate_mok)
and [Secure Boot guide](https://wiki.debian.org/SecureBoot#DKMS_and_Secure_Boot).
Generating the pair does not enroll the certificate. With Secure Boot enabled:

```sh
mokutil --sb-state
sudo mokutil --ignore-keyring --test-key /var/lib/dkms/mok.pub
```

If the certificate is not enrolled:

```sh
sudo mokutil --import /var/lib/dkms/mok.pub
sudo reboot
```

Choose a temporary enrollment password. At the firmware's blue MOK screen,
select **Enroll MOK**, confirm the certificate, enter that password, and
reboot. Repeat `--ignore-keyring --test-key` to confirm enrollment before continuing.
Look for **already enrolled**: mokutil 0.7.2 returns status **1** for that
successful enrollment result, so do not interpret its exit status alone.
The scripts check the explicit result and reject pending/blocked keys or errors.
With Secure Boot disabled, enrollment is unnecessary; modules are still signed.

## Camera test

The camera LED is controlled separately from capture. An unlit LED is **not
proof that the camera is off**. Use the **physical camera privacy shutter/switch**
when you need privacy.

Browser settings: enable camera support, not just PipeWire screen sharing:

- **Firefox / Firefox ESR:** open `about:config`, set
  `media.webrtc.camera.allow-pipewire` to **true**, then fully restart Firefox.
- **Chromium / Chrome / Brave / Edge:** open
  `chrome://flags/#enable-webrtc-pipewire-camera` (or the browser's equivalent
  flags page), enable **PipeWire Camera support**, then fully restart.
  Alternatively, launch Chromium with `--enable-features=WebRtcPipeWireCamera`
  after closing all existing instances.

If the preference/flag is absent, use a browser build with PipeWire camera
support; do not assume setting an unknown option enables the backend.
Grant website and desktop-portal camera permissions, then select
**Dell IPU6 Camera**. These names are verified against
[Firefox preferences](https://github.com/mozilla/gecko-dev/blob/master/modules/libpref/init/StaticPrefList.yaml)
and [Chromium flags](https://github.com/chromium/chromium/blob/main/chrome/browser/about_flags.cc).

The working output is **1920x1080 at 30 fps**. Higher resolutions were
advertised but failed HAL processing-graph selection; do not treat them as
working modes. 30 fps is configured, not a guarantee of actual delivered FPS.

Preview or select the camera in your application:

```sh
gst-launch-1.0 -e pipewiresrc target-object=dell-ipu6-camera \
  ! 'video/x-raw,format=YUY2,width=1920,height=1080,framerate=30/1' \
  ! videoconvert ! autovideosink
```

Open/close three times; check image, frame rate, LED on during capture and off
after stopping. Also check two simultaneous clients and suspend/resume.

## Troubleshooting

```sh
sudo dkms status
journalctl -u "camera-pipewire@$(id -u).service" -b --no-pager -n 100
sudo journalctl -k -b --no-pager -g 'intel_cvs|ov05c10|usbio|ipu6' -n 100
gst-inspect-1.0 icamerasrc
```

For a DKMS failure, inspect `make.log` under the reported
`/var/lib/dkms/NAME/VERSION/` build tree. Check matching headers and kernel
compatibility. For packages, run `sudo dpkg --audit`; after fixing the cause,
`sudo dpkg --configure -a` retries unfinished configuration.

For legacy-file conflicts, inventory and archive the old manual installation;
do not use `dpkg --force-overwrite`. If the browser has no camera, check the
service, desktop PipeWire session, portal backend and browser setting.
Do not run two direct HAL producers concurrently.

## Kernel updates

```sh
sudo apt update
sudo apt install -t trixie-backports linux-image-amd64 linux-headers-amd64
sudo dkms status -k NEW_KERNEL_RELEASE
```

Replace `NEW_KERNEL_RELEASE` with the installed release. All five camera
registrations must show **installed** before rebooting. Keep matching headers:
DKMS attempts builds automatically for kernels at least 7.2.6, but cannot port
patches when kernel interfaces change. Userspace needs no rebuild for a kernel
update. After reboot, repeat your installation guide's verification and the
camera test above.

Keep the previous kernel in GRUB as a temporary fallback. Continue security
updates even if the camera needs repairs on a newer kernel. Backports security
updates are best-effort; keep normal Debian security updates enabled too.
