#!/usr/bin/python3
"""Package already-patched sources; never build against the host kernel."""
import os
from pathlib import Path
import re
import shutil

ROOT = Path.cwd()
VERSION = os.environ["DEB_VERSION"]
POLICY = (ROOT / "debian/autoinstall.conf").read_text()


def finish(name, target, config):
    package = f"pb16250-{name}-dkms"
    config_path = Path("debian") / f"{package}.dkms.conf"
    (ROOT / config_path).write_text(config + "\n" + POLICY)
    (ROOT / "debian" / f"{package}.dkms").write_text(str(config_path) + "\n")
    (target / "dkms.conf").unlink(missing_ok=True)
    (ROOT / "debian" / f"{package}.preinst").write_text(
        '#!/bin/sh\nset -e\ncase "$1" in install|upgrade)\n'
        f'  for source in /usr/src/{name}-*; do\n'
        '    [ -d "$source" ] || continue\n'
        '    if ! dpkg-query -S "$source/dkms.conf" >/dev/null 2>&1; then\n'
        '      echo "Unmanaged DKMS source: $source. Review the documented migration first." >&2\n'
        '      exit 1\n'
        '    fi\n'
        '  done\n;; esac\n#DEBHELPER#\n')


def directory(name):
    target = ROOT / "debian" / f"pb16250-{name}-dkms/usr/src/{name}-{VERSION}"
    target.mkdir(parents=True)
    return target


def simple(name, source, modules, options=""):
    target = directory(name)
    if source.is_file():
        shutil.copy2(source, target)
        (target / "Makefile").write_text(f"obj-m += {modules[0]}.o\n")
    else:
        shutil.copytree(source, target, dirs_exist_ok=True)
    shutil.copy2(ROOT / "LICENSE", target / "LICENSE")
    config = f'PACKAGE_NAME="{name}"\nPACKAGE_VERSION="{VERSION}"\n'
    module_path = "${dkms_tree}/${PACKAGE_NAME}/${PACKAGE_VERSION}/build"
    for command, goal in (("MAKE", "modules"), ("CLEAN", "clean")):
        config += (f'{command}="make -C /lib/modules/${{kernelver}}/build '
                   f'M={module_path} {options} {goal}"\n')
    for index, module in enumerate(modules):
        config += f'BUILT_MODULE_NAME[{index}]="{module}"\n'
        config += f'DEST_MODULE_LOCATION[{index}]="/updates"\n'
    finish(name, target, config)


if (ROOT / "drivers").is_dir():
    target = directory("ipu6-drivers")
    for name in ("drivers", "include", "patches", "Makefile", "LICENSE"):
        source = ROOT / name
        if source.is_dir():
            shutil.copytree(source, target / name)
        else:
            shutil.copy2(source, target / name)
    config = re.sub(r"^PACKAGE_VERSION=.*$", f'PACKAGE_VERSION="{VERSION}"',
                    (ROOT / "dkms.conf").read_text(), flags=re.MULTILINE)
    config += '\nMAKE="make KERNELRELEASE=${kernelver} KERNEL_SRC=/lib/modules/${kernelver}/build"\n'
    config += 'CLEAN="make KERNELRELEASE=${kernelver} KERNEL_SRC=/lib/modules/${kernelver}/build clean"\n'
    finish("ipu6-drivers", target, config)
    simple("ov05c10-cvs", ROOT / "drivers/media/i2c/ov05c10.c", ["ov05c10"])
else:
    simple("ipu-bridge", ROOT / "ipu-bridge/ipu-bridge.c", ["ipu-bridge"])
    simple("int3472", ROOT / "int3472", ["intel_skl_int3472_discrete",
           "intel_skl_int3472_tps68470", "intel_skl_int3472_common"], "CONFIG_INTEL_SKL_INT3472=m")
    simple("intel-cvs-led", ROOT / "cvs", ["intel_cvs"], "CONFIG_VIDEO_INTEL_CVS=m")
