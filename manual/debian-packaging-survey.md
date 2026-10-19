# Existing Debian and Ubuntu packaging

Checked 2026-10-11. Public Salsa project searches for `ipu6`, `camhal`, and
`icamera` found no matching Intel stack packaging. The `icamera` result was
the unrelated `libasicamera2` astronomy-camera library. Debian's all-suite
package searches likewise returned no source names matching `ipu6`, or binary
names matching `camhal` or `icamera`. This is a search result, not proof that
no unpublished or differently named packaging exists.

| Component | Existing packaging found | Implication for this repository |
| --- | --- | --- |
| `ipu6-camera-bins` userspace libraries | Ubuntu OEM packaging on Launchpad | Useful packaging reference; still needs a trixie build |
| `ipu6-camera-hal` | Ubuntu OEM packaging on Launchpad | Compare with our newer pinned HAL and PipeWire integration |
| `icamerasrc` | Ubuntu OEM `ipu6-icamerasrc` packaging; source package `gst-plugins-icamera` | Useful reference for plugin and interface-library packaging |
| Intel out-of-tree `ipu6-drivers` | Ubuntu source package `ipu6-drivers` | Still needs our pinned sources and separate patched OV05C10 package |
| Intel IPU firmware | Debian `firmware-intel-graphics`, source `firmware-nonfree` | Already consumed as a dependency; do not duplicate |
| Kernel bridge, INT3472 and CVS | Debian `linux` source | Our small DKMS source package carries the local patches |
| Local PipeWire provider and metapackage | Authored in this repository | Keep local packaging |

The existing Ubuntu userspace packaging follows the same one-source-per-repo
division. It is a useful reference for reducing maintenance, but its package
dependencies and service integration need review before adopting it. In
particular, the HAL packaging history includes v4l2loopback/v4l2-relayd
configuration, whereas our integration uses the local PipeWire provider.
No Ubuntu APT source has been added, and our builds continue to use stock
trixie plus the packages built in this repository.

## Sources

- [Salsa public IPU6 project search](https://salsa.debian.org/api/v4/projects?search=ipu6&simple=true&per_page=100)
- [Salsa public camhal project search](https://salsa.debian.org/api/v4/projects?search=camhal&simple=true&per_page=100)
- [Salsa public icamera project search](https://salsa.debian.org/api/v4/projects?search=icamera&simple=true&per_page=100)
- [Debian firmware package](https://packages.debian.org/trixie/firmware-intel-graphics)
- [Debian firmware packaging on Salsa](https://salsa.debian.org/kernel-team/firmware-nonfree)
- [Debian kernel packaging on Salsa](https://salsa.debian.org/kernel-team/linux)
- [Ubuntu OEM IPU6 package overview](https://launchpad.net/~oem-solutions-group/+archive/ubuntu/intel-ipu6)
- [Ubuntu bins packaging](https://code.launchpad.net/~oem-solutions-engineers/ipu6-camera-bins/+git/packaging/+ref/main)
- [Ubuntu HAL packaging](https://code.launchpad.net/~oem-solutions-engineers/ipu6-camera-hal/+git/packaging/+ref/main)
- [Ubuntu icamerasrc packaging](https://code.launchpad.net/~oem-solutions-engineers/ipu6-icamerasrc/+git/packaging/+ref/main)
- [Ubuntu driver source archive](https://archive.ubuntu.com/ubuntu/pool/universe/i/ipu6-drivers/)
