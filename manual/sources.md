# Dell Pro 16 Plus PB16250 Intel camera sources

This workspace reproduces the sources behind the working 2026-10-08
OV05C10 / new bridge / firmware-led.4 setup. It is not a generic Intel
camera installer. Source preparation does not install anything.

## Layout

```text
sources/
  revisions.tsv          Intel repository URLs, branches, and reference commits
  intel/                 Four required Git checkouts; excluded from workspace Git
  kernel-source.txt      Exact Debian kernel source provenance
  kernel/                Unmodified bridge and CVS source copies
  kernel/SHA256SUMS       Checksums of the copied kernel files
patches/                 Required patches, applied only to build copies
scripts/
  00-07                  Prerequisites through PipeWire/rollback
  08                     Enable autoinstall for an existing working installation
  extract-kernel-sources.sh
  pipewire-camera/       Local on-demand provider, not Intel upstream
manual/                  Workspace instructions
```

The Intel checkouts have their original GitHub origins and a local feature
branch, so they can be fetched and updated independently. They start at the
recorded working revisions rather than untested newer upstream revisions.
They contain no old build artifacts or our earlier installation documentation.
They have no Git object-alternate dependency on the original checkouts.
They are deliberately not embedded in this standalone repository as Gitlinks.
The PipeWire provider and its installer/unit are copied from the earlier
working integration, without the old compiled executable. It stays fixed
at the verified 1920x1080 format.

## Sources and patch plan

| Component | Source | Patch handling in the module build script |
|---|---|---|
| IPU6 core / ISYS | Installed kernel | Retain; do not rebuild from Intel's out-of-tree repository |
| Sensor / PSYS | `sources/intel/ipu6-drivers` | Its DKMS definition applies `patches/0001-v6.10-IPU6-headers-used-by-PSYS.patch` once; apply the local OV05C10 patch before building the sensor |
| USBIO / GPIO / I2C | Installed Debian kernel | Retain stock modules; no DKMS replacement |
| Bridge | `sources/kernel/ipu-bridge` | `ipu-bridge-ov05c10-link-frequency.patch` |
| CVS | `sources/kernel/cvs` | `cvs-legacy-protocol-host-id.patch`, then `cvs-ownership-handshake-debug.patch` |
| INT3472 | Installed kernel | Retain stock modules; Linux 7.3 waits 200 ms for the sensor handshake |
| Firmware / binary libraries | `sources/intel/ipu6-camera-bins` | No local patch |
| Camera HAL | `sources/intel/ipu6-camera-hal` | No local source patch |
| GStreamer source | `sources/intel/icamerasrc` | No local source patch; build against the intended HAL |

DKMS uses autoinstall with a minimum kernel of 7.3.4. The generated full Intel
package excludes OV05C10 from its install list; only `ov05c10-cvs` installs
the patched sensor. The installer also disables USBIO replacement, legacy
`vision-drivers` autoinstall and the INT3472 replacement shipped by older
releases. USBIO/GPIO/I2C are provided by Debian's kernel; no replacement
package is needed. Intel archived `usbio-drivers`; it is no longer used.

Upstream status of the local patches:

- Bridge: upstream as f9536a8065d9 in Linux 7.4. Drop it once 7.4 is the minimum.
- CVS legacy protocol and ownership retries: not upstream. linux-next instead
  drops only the privacy-LED control bit, which breaks sensor I2C on this laptop.
- OV05C10 runtime PM: applies to Intel's out-of-tree driver. The linux-next
  in-tree driver lacks the 2888x1808 mode and the 900 MHz link that the HAL uses.

The local sensor patch is `ov05c10-control-runtime-pm.patch`. It expects a
flat `ov05c10.c` in the build directory; the bridge/CVS patches
likewise expect their respective flat source directories. Apply each with
`patch --batch --forward --fuzz=0 -p1 -d BUILD_COMPONENT`.
The bridge patch came from Intel's kernel patch set; its paths were
normalized for the extracted source layout.

Do not apply patches in the clean source snapshots. Copy to `build/` or
versioned DKMS source directories first. Do not register another full IPU6
package supplying OV05C10 alongside this recipe: it could overwrite the
patched sensor unless the same exclusion policy is applied.

The CVS handshake patch retains the working candidate's retries.
Ownership/latency messages use `dev_dbg`, quiet by default and available
through kernel dynamic debug when needed. Error reporting is unchanged.
Do not use the rejected firmware-privacy patch or
install the old `vision-drivers` module with this new media graph.
The old setup used Intel's separate `vision-drivers` repository; the new
setup uses CVS support integrated into Linux's media framework instead.
Our patched kernel-derived CVS module still replaces the stock module,
so this machine is not yet running an entirely unmodified kernel camera stack.
Do not apply unrelated sensor patches or the old PHY patch.

## Re-extracting kernel components

The complete source archive is not copied here. To reproduce the clean
snapshot from the installed Debian source package into a **new** directory:

```sh
bash scripts/extract-kernel-sources.sh \
    /usr/src/linux-source-7.2.tar.xz /path/to/new-kernel-sources
```

The script checks the reference archive's SHA-256 and refuses to overwrite
an existing destination. To verify the existing snapshot:

```sh
(cd sources/kernel && sha256sum --check SHA256SUMS)
```

## Future updates and installation

Fetch each Intel repository's documented branch, examine changes against
its recorded reference commit, and port patches before advancing the
reference revisions. Do not blindly update every component and assume the
combination is compatible. A different kernel needs separately extracted
sources and a patch audit; this extraction helper intentionally rejects
non-reference archives.

The numbered scripts build modules, stage userspace, then install the stack
and the on-demand PipeWire provider. See [the installation manual](README.md).
There is no automatic update script: new revisions require review first.
Loopback devices and CVS firmware flashing are not needed.
