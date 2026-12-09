#!/usr/bin/python3
"""Inspect built packages without installing them or accessing camera hardware."""
import argparse
import os
from pathlib import Path
import subprocess
import tempfile


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path)
    args = parser.parse_args()
    root = Path(__file__).resolve().parents[1]
    expected = {line.split(": ", 1)[1] for line in
                (root / "debian/control").read_text().splitlines()
                if line.startswith("Package: ")}
    packages = {}
    for deb in args.directory.glob("*.deb"):
        name = subprocess.check_output(["dpkg-deb", "-f", deb, "Package"], text=True).strip()
        if name in expected:
            if name in packages:
                raise RuntimeError(f"Multiple versions of {name} in {args.directory}")
            packages[name] = deb.resolve()
    if set(packages) != expected:
        raise RuntimeError(f"Missing packages: {expected - set(packages)}")
    with tempfile.TemporaryDirectory(prefix="pb16250-deb-check-") as temp:
        work = Path(temp)
        merged = work / "merged"
        owners = {}
        for name, deb in packages.items():
            extracted = work / name
            subprocess.run(["dpkg-deb", "-R", deb, extracted], check=True)
            for path in extracted.rglob("*"):
                if path.is_dir():
                    continue
                rel = path.relative_to(extracted)
                if rel.parts[0] == "DEBIAN":
                    continue
                if rel in owners:
                    raise RuntimeError(f"Duplicate ownership: {rel}: {owners[rel]}, {name}")
                owners[rel] = name
                if rel.is_relative_to("usr/local") or rel.is_relative_to("usr/lib/firmware"):
                    raise RuntimeError(f"Unexpected package path: {rel}")
            if name.endswith("-dkms"):
                for script in ("postinst", "prerm"):
                    text = (extracted / "DEBIAN" / script).read_text()
                    if "dkms" not in text:
                        raise RuntimeError(f"Missing DKMS lifecycle in {name}/{script}")
                if list(extracted.rglob("*.ko*")):
                    raise RuntimeError("DKMS package includes a host-built module")
                configs = list((extracted / "usr/src").glob("*/dkms.conf"))
                if len(configs) != 1:
                    raise RuntimeError(f"Expected one DKMS definition in {name}")
                values = subprocess.check_output([
                    "bash", "-c", 'kernelver=7.3.4; kernel_source_dir=/unused; '
                    'source "$1"; printf "%s\\n%s\\n" "$AUTOINSTALL" '
                    '"$BUILD_EXCLUSIVE_KERNEL_MIN"; printf "%s\\n" "${BUILT_MODULE_NAME[@]}"',
                    "check", str(configs[0])], text=True).splitlines()
                if values[:2] != ["yes", "7.3.4"]:
                    raise RuntimeError(f"Invalid DKMS autoinstall policy in {name}")
                if name == "pb16250-ipu6-drivers-dkms" and "ov05c10" in values[2:]:
                    raise RuntimeError("Full Intel package overwrites patched OV05C10")
                if name == "pb16250-ov05c10-cvs-dkms" and values[2:] != ["ov05c10"]:
                    raise RuntimeError("Patched sensor package has wrong install list")
            subprocess.run(["dpkg-deb", "-x", deb, merged], check=True)
        libdir = merged / "usr/lib/x86_64-linux-gnu"
        for source in (root / "lib").glob("lib*"):
            if source.is_file() and source.read_bytes() != (libdir / source.name).read_bytes():
                raise RuntimeError(f"Vendor binary modified in .deb: {source.name}")
        env = dict(os.environ, LD_LIBRARY_PATH=str(libdir),
                   GST_PLUGIN_PATH_1_0=str(libdir / "gstreamer-1.0"),
                   GST_PLUGIN_SYSTEM_PATH_1_0="", GST_REGISTRY_1_0=str(work / "registry.bin"))
        plugin = libdir / "gstreamer-1.0/libgsticamerasrc.so"
        for binary in (plugin, *(libdir / "libcamhal/plugins").glob("*.so"),
                       merged / "usr/libexec/ipu6-camera-provider"):
            if not binary.exists():
                continue
            links = subprocess.check_output(["ldd", binary], env=env, text=True)
            if "not found" in links:
                raise RuntimeError(f"Missing dependencies for {binary}:\n{links}")
        if plugin.exists():
            subprocess.run(["gst-inspect-1.0", str(plugin)], env=env, check=True,
                           stdout=subprocess.DEVNULL)
        provider = merged / "usr/libexec/ipu6-camera-provider"
        if provider.exists():
            subprocess.run([provider, "--help"], env=env, check=True,
                           stdout=subprocess.DEVNULL)
    print(f"Validated {len(packages)} packages: file ownership, vendor bytes, DKMS hooks and userspace loading.")


if __name__ == "__main__":
    main()
