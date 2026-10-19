"""Exercise Debian enablement in an isolated root; never touch live services."""
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
DEBIAN = ROOT / 'packaging/pb16250-camera/debian'


class PackageServiceTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)
        units = self.root / 'usr/lib/systemd/system'
        units.mkdir(parents=True)
        (self.root / 'usr/bin').mkdir()
        (self.root / 'usr/bin/systemctl').symlink_to('/usr/bin/systemctl')
        for name in ('camera-pipewire@.path', 'camera-pipewire@.service'):
            shutil.copy(DEBIAN / name, units)
        (units / 'user@.service').write_text('[Service]\nExecStart=/bin/true\n')
        self.env = dict(os.environ, DPKG_ROOT=str(self.root),
                        DPKG_MAINTSCRIPT_PACKAGE='pb16250-camera-pipewire')
        self.link = self.root / 'etc/systemd/system/user@.service.wants/camera-pipewire@.path'

    def run_cmd(self, *args):
        return subprocess.run(args, env=self.env, check=True,
                              capture_output=True, text=True)

    def configure(self):
        self.run_cmd('sh', str(DEBIAN / 'pb16250-camera-pipewire.postinst'), 'configure')

    def test_install_upgrade_purge(self):
        self.configure()
        self.assertTrue(self.link.is_symlink())
        self.configure()
        self.assertTrue(self.link.is_symlink())
        self.run_cmd('sh', str(DEBIAN / 'pb16250-camera-pipewire.postrm'), 'purge')
        self.assertFalse(self.link.is_symlink())

    def test_upgrade_preserves_disable(self):
        self.configure()
        self.run_cmd('systemctl', '--root=' + str(self.root), 'disable', 'camera-pipewire@.path')
        self.configure()
        self.assertFalse(self.link.is_symlink())

    def test_upgrade_preserves_instance_mask(self):
        self.configure()
        self.run_cmd('systemctl', '--root=' + str(self.root), 'mask', 'camera-pipewire@1000.path')
        self.configure()
        mask = self.root / 'etc/systemd/system/camera-pipewire@1000.path'
        self.assertEqual(os.readlink(mask), '/dev/null')

    def test_disabled_preset_is_respected(self):
        presets = self.root / 'etc/systemd/system-preset'
        presets.mkdir(parents=True)
        (presets / '00-local.preset').write_text('disable camera-pipewire@.path\n')
        self.configure()
        self.assertFalse(self.link.is_symlink())
