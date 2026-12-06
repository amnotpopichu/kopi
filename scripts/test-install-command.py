"""Test the documented installer command without networking or installing anything."""
from hashlib import sha256
from html import unescape
from pathlib import Path
import os
import re
import shutil
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[1]
SCRIPT = b'print -r -- ran > "$MARKER"\n'
PINNED_HASH = "4edbb6c96366994372d54c478461027cdd17f3e92ededcaa6a8f461911e1eaf9"


@unittest.skipUnless(shutil.which("zsh") and shutil.which("shasum"), "needs zsh and shasum")
class TerminalInstallerTests(unittest.TestCase):
    def setUp(self):
        readme = (ROOT / "README.md").read_text()
        site = (ROOT / "site/index.html").read_text()
        self.command = re.search(
            r'Or install from Terminal\s+```bash\n([^\n]+)', readme
        ).group(1)
        self.assertEqual(self.command, unescape(re.search(r'<code id="command">(.+?)</code>', site).group(1)))
        self.assertIn(PINNED_HASH, self.command)

    def verify_download(self, download):
        with tempfile.TemporaryDirectory(prefix="kopi installer test ") as directory:
            base = Path(directory)
            caller = base / "caller"
            caller.mkdir()
            existing = caller / "install.sh"
            existing.write_text("existing work\n")
            temp = base / "tmp files"
            temp.mkdir()
            marker = base / "ran"
            fixture = base / "fixture"
            fixture.write_bytes(SCRIPT if download != "wrong digest" else b'print wrong > "$MARKER"\n')
            curl = base / "curl"
            curl.write_text(
                '#!/bin/sh\n'
                'while [ "$#" -gt 0 ]; do\n'
                '  case "$1" in\n'
                '    -*o) shift; cp "$FIXTURE" "$1"; exit "$DOWNLOAD_STATUS";;\n'
                '  esac\n'
                '  shift\n'
                'done\n'
                'exit 1\n'
            )
            curl.chmod(0o755)
            command = self.command.replace(PINNED_HASH, sha256(SCRIPT).hexdigest())
            env = dict(os.environ, PATH=f"{base}:{os.environ['PATH']}", TMPDIR=str(temp),
                       MARKER=str(marker), FIXTURE=str(fixture),
                       DOWNLOAD_STATUS="1" if download == "failure" else "0")
            result = subprocess.run(["zsh", "-fc", command], cwd=caller, env=env, capture_output=True)
            self.assertEqual(existing.read_text(), "existing work\n")
            self.assertEqual(sorted(p.name for p in caller.iterdir()), ["install.sh"])
            self.assertEqual(list(temp.iterdir()), [])
            self.assertEqual(result.returncode == 0, download == "valid", result.stderr)
            self.assertEqual(marker.exists(), download == "valid")
            if marker.exists():
                self.assertEqual(marker.read_text(), "ran\n")

    def test_valid_download_is_executed_without_overwriting_local_files(self):
        self.verify_download("valid")

    def test_checksum_mismatch_never_executes(self):
        self.verify_download("wrong digest")

    def test_failed_download_leaves_no_files_behind(self):
        self.verify_download("failure")


if __name__ == "__main__":
    unittest.main()
