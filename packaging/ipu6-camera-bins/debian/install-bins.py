#!/usr/bin/python3
"""Install the vendor binaries without modifying their contents."""
import os
from pathlib import Path
import shutil

libdir = Path("usr/lib") / os.environ["DEB_HOST_MULTIARCH"]
runtime = Path("debian/libpb16250-ipu6-bins")
dev = Path("debian/libpb16250-ipu6-bins-dev")
for variant in ("ipu6", "ipu6ep", "ipu6epmtl"):
    for name in (f"lib{variant}.a", f"libia_p2p-{variant}.a"):
        if not (Path("lib") / name).is_file():
            raise RuntimeError(f"Missing supplied Intel archive: {name}")
for source in Path("lib").glob("lib*"):
    target = (dev if source.suffix == ".a" else runtime) / libdir / source.name
    target.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy2(source, target, follow_symlinks=False)
    if source.name.endswith(".so.0"):
        link = dev / libdir / source.name.removesuffix(".0")
        link.parent.mkdir(parents=True, exist_ok=True)
        link.symlink_to(source.name)
shutil.copytree("include", dev / "usr/include")
pc = dev / libdir / "pkgconfig"
shutil.copytree("lib/pkgconfig", pc)
for path in pc.glob("*.pc"):
    lines = path.read_text().splitlines()
    path.write_text("\n".join(
        f"libdir=${{prefix}}/lib/{os.environ['DEB_HOST_MULTIARCH']}"
        if line.startswith("libdir=") else line for line in lines) + "\n")
names = " ".join(p.name for p in Path("lib").glob("lib*.so.0"))
Path("debian/libpb16250-ipu6-bins.preinst").write_text(
    '#!/bin/sh\nset -e\ncase "$1" in install|upgrade)\n'
    f'  for name in {names}; do\n'
    '    if [ -e "/usr/lib/$name" ] || [ -L "/usr/lib/$name" ]; then\n'
    '      echo "Legacy /usr/lib/$name may override the packaged libraries. Review migration first." >&2\n'
    '      exit 1\n'
    '    fi\n'
    '  done\n;; esac\n#DEBHELPER#\n')
