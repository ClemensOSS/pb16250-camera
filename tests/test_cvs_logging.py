#!/usr/bin/env python3
"""Check ownership diagnostics without changing installed camera modules."""

from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[1]


class CvsLoggingTests(unittest.TestCase):
    def test_ownership_trace_is_debug_only(self):
        with tempfile.TemporaryDirectory(prefix="pb16250-cvs-log-") as temp:
            source = Path(temp) / "core.c"
            shutil.copyfile(ROOT / "sources/kernel/cvs/core.c", source)
            for name in ("cvs-legacy-protocol-host-id.patch",
                         "cvs-ownership-handshake-debug.patch"):
                result = subprocess.run(
                    ["patch", "--batch", "--forward", "--fuzz=0", "-p1",
                     "-d", temp, "-i", str(ROOT / "patches" / name)],
                    capture_output=True, text=True, check=False,
                )
                self.assertEqual(result.returncode, 0, result.stderr)
            code = source.read_text()
            self.assertRegex(code, r'dev_dbg\(cvs_dev\(ctx\),\s*"owner %s:')
            self.assertNotRegex(code, r'dev_info\(cvs_dev\(ctx\),\s*"owner %s:')
            self.assertIn("++tries < 20", code)
            self.assertIn("status = cmd->param.param == ret ? 0 : -EINVAL;", code)
            self.assertIsNotNone(re.search(r"dev_err\(", code))


if __name__ == "__main__":
    unittest.main()
