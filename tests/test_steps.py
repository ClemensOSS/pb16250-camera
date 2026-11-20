#!/usr/bin/env python3
"""Non-privileged recipe checks; never install or start camera hardware."""

from pathlib import Path
import os
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[1]
SCRIPTS = sorted((ROOT / "scripts").glob("[0-9]*.sh"))


class StepTests(unittest.TestCase):
    def run_script(self, name, *args):
        return subprocess.run(
            ["bash", str(ROOT / "scripts" / name), *args],
            capture_output=True, text=True, check=False,
        )

    def test_shell_syntax_and_help(self):
        for script in SCRIPTS:
            result = subprocess.run(
                ["bash", "-n", str(script)], capture_output=True, text=True,
            )
            self.assertEqual(result.returncode, 0, result.stderr)
            result = self.run_script(script.name, "--help")
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertIn("Usage:", result.stdout)

    def test_plan_does_not_install(self):
        result = self.run_script("00-prerequisites.sh", "--plan")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("firmware-iwlwifi", result.stdout)
        self.assertIn("7.3.4+deb13-amd64", result.stdout)
        result = self.run_script("01-sources.sh", "--plan")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("icamerasrc_slim_api", result.stdout)

    def test_manual_covers_browser_camera_backends(self):
        manual = (ROOT / "manual/README.md").read_text()
        self.assertIn("checks.md#secure-boot", manual)
        self.assertIn("checks.md#camera-test", manual)
        manual += (ROOT / "manual/checks.md").read_text()
        self.assertIn("cd ~/Code/pb16250_camera_manual_code", manual)
        self.assertIn("media.webrtc.camera.allow-pipewire", manual)
        self.assertIn("chrome://flags/#enable-webrtc-pipewire-camera", manual)
        self.assertIn("--enable-features=WebRtcPipeWireCamera", manual)
        self.assertIn("mokutil --import /var/lib/dkms/mok.pub", manual)
        self.assertIn("not proof that the camera is off", manual)
        self.assertIn("physical camera privacy shutter/switch", manual)

    def test_invalid_arguments_fail(self):
        for script in SCRIPTS:
            result = self.run_script(script.name, "--not-an-option")
            self.assertNotEqual(result.returncode, 0, script.name)
            self.assertIn("ERROR:", result.stderr)

    def test_autoinstall_policy_staging_and_minimum(self):
        with tempfile.TemporaryDirectory(prefix="pb16250-policy-") as temp:
            stage = Path(temp) / "stage"
            result = self.run_script("08-enable-autoinstall.sh", "--destdir", str(stage))
            self.assertEqual(result.returncode, 0, result.stderr)
            policies = sorted((stage / "etc/dkms").glob("*.conf"))
            self.assertEqual(len(policies), 7)
            for policy in policies:
                result = subprocess.run(
                    ["bash", "-c",
                     'PACKAGE_NAME="$1"; source "$2"; '
                     'printf "%s\\n%s\\n%s\\n" "$AUTOINSTALL" '
                     '"${BUILD_EXCLUSIVE_KERNEL_MIN:-}" "${BUILD_EXCLUSIVE_KERNEL:-}"',
                     "policy", policy.stem, str(policy)],
                    capture_output=True, text=True, check=False,
                )
                self.assertEqual(result.returncode, 0, result.stderr)
                if policy.stem in ("int3472", "usbio", "vision-drivers"):
                    self.assertEqual(result.stdout.splitlines()[0], "no")
                else:
                    self.assertEqual(result.stdout.splitlines(), ["yes", "7.3.4", ""])
            for kernel in ("6.12.111", "7.2.6", "7.3.3", "7.3.4", "7.3.5", "7.4.0", "8.0.0"):
                result = subprocess.run(
                    ["bash", "-c",
                     'PACKAGE_NAME=ipu-bridge; source "$1"; '
                     'dpkg --compare-versions "$2" ge "$BUILD_EXCLUSIVE_KERNEL_MIN"',
                     "minimum", str(stage / "etc/dkms/ipu-bridge.conf"), kernel],
                    capture_output=True, text=True, check=False,
                )
                self.assertEqual(result.returncode, 1 if kernel in ("6.12.111", "7.2.6", "7.3.3") else 0)
            older = stage / "etc/dkms/ipu-bridge.conf"
            older.write_text(older.read_text().replace('"7.3.4"', '"7.2.6"'))
            result = subprocess.run(
                ["bash", "-c", 'source "$1"; check_autoinstall_overrides "$2"',
                 "overrides", str(ROOT / "scripts/common.sh"), str(stage)],
                capture_output=True, text=True, check=False,
            )
            self.assertEqual(result.returncode, 0, result.stderr)
            (stage / "etc/dkms/usbio-custom.conf").write_text('AUTOINSTALL="no"\n')
            result = subprocess.run(
                ["bash", "-c", 'source "$1"; check_autoinstall_overrides "$2"',
                 "overrides", str(ROOT / "scripts/common.sh"), str(stage)],
                capture_output=True, text=True, check=False,
            )
            self.assertNotEqual(result.returncode, 0)
            self.assertIn("Review version/kernel-specific", result.stderr)

    @unittest.skipUnless((ROOT / "sources/intel/ipu6-drivers/.git").exists(),
                         "Reference Intel checkouts are not downloaded")
    def test_source_checks(self):
        result = self.run_script("01-sources.sh", "--check")
        self.assertEqual(result.returncode, 0, result.stderr)

    @unittest.skipUnless(
        (ROOT / "sources/intel/ipu6-drivers/.git").exists()
        and os.uname().release == "7.3.4+deb13-amd64",
        "Requires the reference checkouts and audited kernel",
    )
    def test_preparation_does_not_mutate_sources_or_overwrite(self):
        with tempfile.TemporaryDirectory(prefix="pb16250-modules-") as temp:
            result = self.run_script(
                "02-build-modules.sh", "--prepare-only", "--output", temp,
            )
            self.assertEqual(result.returncode, 0, result.stderr)
            root = Path(temp)
            packages = list(root.iterdir())
            self.assertEqual(len(packages), 4)
            self.assertFalse(list(root.glob("usbio-*")))
            self.assertFalse(list(root.glob("int3472-*")))
            for package in packages:
                config = (package / "dkms.conf").read_text()
                self.assertIn('AUTOINSTALL="yes"', config)
                self.assertIn('BUILD_EXCLUSIVE_KERNEL_MIN="7.3.4"', config)
                self.assertNotIn('BUILD_EXCLUSIVE_KERNEL="', config)
                result = subprocess.run(
                    ["bash", "-c",
                     'kernelver="$1"; kernel_source_dir=/unused; dkms_tree=/unused; '
                     'source "$2"; printf "%s\\n" "${BUILT_MODULE_NAME[@]}"',
                     "modules", os.uname().release, str(package / "dkms.conf")],
                    capture_output=True, text=True, check=False,
                )
                self.assertEqual(result.returncode, 0, result.stderr)
                names = result.stdout.splitlines()
                if package.name.startswith("ipu6-drivers-"):
                    self.assertNotIn("ov05c10", names)
                    self.assertIn("intel-ipu6-psys", names)
                elif package.name.startswith("ov05c10-cvs-"):
                    self.assertEqual(names, ["ov05c10"])
            sensor = next(root.glob("ov05c10-cvs-*")) / "ov05c10.c"
            text = sensor.read_text()
            handler = text[text.index("static int ov05c10_set_ctrl("):]
            self.assertLess(
                handler.index("pm_runtime_get_if_in_use"),
                handler.index("cci_write"),
            )
            cvs = next(root.glob("intel-cvs-led-*")) / "core.c"
            self.assertIn("legacy protocol firmware, skipping host identifier", cvs.read_text())
            self.assertIn("owner %s: resp=%d", cvs.read_text())
            bridge = next(root.glob("ipu-bridge-*")) / "ipu-bridge.c"
            self.assertIn(
                'IPU_SENSOR_CONFIG("OVTI05C1", 2, 480000000, 900000000)',
                bridge.read_text(),
            )
            original = (ROOT / "sources/kernel/cvs/core.c").read_text()
            self.assertNotIn("legacy protocol firmware, skipping host identifier", original)
            result = self.run_script(
                "02-build-modules.sh", "--prepare-only", "--output", temp,
            )
            self.assertNotEqual(result.returncode, 0)
            self.assertIn("already exists", result.stderr)


if __name__ == "__main__":
    unittest.main()
