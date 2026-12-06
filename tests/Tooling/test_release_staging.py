"""Retry staging an existing release without touching the network or Apple services."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

from tools.cockpit_tools import ROOT


@unittest.skipUnless(shutil.which("jq"), "Release staging requires jq")
class ReleaseStagingTests(unittest.TestCase):
    def test_existing_assets_are_reused_and_only_missing_draft_assets_are_uploaded(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            files = ["Cockpit-1.2.3-macOS-arm64.dmg", "Cockpit-Quellcode.zip"]
            for name in files:
                (root / name).write_bytes(b"fixture")
            gh = root / "gh"
            gh.write_text("""#!/bin/sh
case "$1 $2" in
  "release view") cat "$RELEASE_DIR/draft.json" ;;
  "release upload") basename "$4" >> "$RELEASE_DIR/uploaded" ;;
  "api "*) echo "$RELEASE_TAG_OBJECT" ;;
  *) exit 2 ;;
esac
""")
            gh.chmod(0o755)
            sha = "a" * 40
            environment = dict(os.environ, PATH=directory + os.pathsep + os.environ["PATH"],
                               RELEASE_DIR=directory, GH_REPO="test/fixture", RELEASE_TAG="v1.2.3",
                               RELEASE_TAG_OBJECT=sha, RELEASE_COMMIT=sha)
            for draft, assets, code, uploads in (
                    (True, files, 0, []), (True, files[:1], 0, files[1:]),
                    (False, files, 0, []), (False, [], 1, [])):
                with self.subTest(draft=draft, assets=assets):
                    log = root / "uploaded"
                    log.write_text("")
                    (root / "draft.json").write_text(json.dumps({
                        "isDraft": draft, "body": f"<!-- cockpit-release-tag-object: {sha} -->",
                        "assets": [{"name": name, "state": "uploaded", "size": 7} for name in assets]}))
                    result = subprocess.run(["bash", str(ROOT / "tools/stage-release.sh")], env=environment,
                                            text=True, capture_output=True)
                    self.assertEqual(result.returncode, code, result.stderr)
                    self.assertEqual(log.read_text().splitlines(), uploads)
