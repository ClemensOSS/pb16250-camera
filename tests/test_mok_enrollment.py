#!/usr/bin/env python3
"""Exercise mokutil enrollment outcomes without writing EFI variables."""

from pathlib import Path
import os
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[1]


class MokEnrollmentTests(unittest.TestCase):
    def check_result(self, message, status):
        with tempfile.TemporaryDirectory(prefix="pb16250-mok-") as temp:
            root = Path(temp)
            certificate = root / "mok.pub"
            certificate.write_text("mock certificate\n")
            mock = root / "mokutil"
            mock.write_text(
                '#!/bin/bash\n'
                '[[ $1 == --ignore-keyring && $2 == --test-key ]] || exit 99\n'
                'printf "%s %s\\n" "$3" "$MOK_MESSAGE"\n'
                'exit "$MOK_STATUS"\n'
            )
            mock.chmod(0o755)
            env = dict(os.environ, PATH=f"{root}:{os.environ['PATH']}",
                       MOK_MESSAGE=message, MOK_STATUS=str(status))
            return subprocess.run(
                ["bash", "-c", 'source "$1"; check_mok_enrollment "$2"',
                 "enrollment", str(ROOT / "scripts/common.sh"), str(certificate)],
                env=env, capture_output=True, text=True, check=False,
            )

    def test_confirmed_enrollment_accepts_both_status_conventions(self):
        for message in ("is already enrolled", "is already in db"):
            for status in (0, 1):
                with self.subTest(message=message, status=status):
                    result = self.check_result(message, status)
                    self.assertEqual(result.returncode, 0, result.stderr)

    def test_unenrolled_pending_and_blocked_keys_fail(self):
        for message, status in (
            ("is not enrolled", 0),
            ("is already in the enrollment request", 1),
            ("is blocked in dbx", 1),
            ("is blocked in MokListX", 1),
            ("is already in the deletion request", 1),
        ):
            with self.subTest(message=message):
                result = self.check_result(message, status)
                self.assertNotEqual(result.returncode, 0)
                self.assertIn("ERROR:", result.stderr)

    def test_errors_are_not_treated_as_enrollment(self):
        for message, status in (
            ("unrecognised response", 0),
            ("unrecognised response", 1),
            ("is already enrolled", 255),
        ):
            with self.subTest(message=message, status=status):
                result = self.check_result(message, status)
                self.assertNotEqual(result.returncode, 0)
                self.assertIn("Cannot confirm MOK enrollment", result.stderr)


if __name__ == "__main__":
    unittest.main()
