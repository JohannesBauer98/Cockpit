"""Exercise source-only release staging without touching the network or Apple services."""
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
    def test_only_the_source_archive_is_staged(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            source = "Cockpit-Quellcode.zip"
            legacy_dmg = "Cockpit-1.2.3-macOS-arm64.dmg"
            (root / source).write_bytes(b"fixture")
            gh = root / "gh"
            gh.write_text("""#!/bin/sh
case "$1 $2" in
  "release view") test -f "$RELEASE_DIR/draft.json" && cat "$RELEASE_DIR/draft.json" ;;
  "release create") printf '%s\\n' "$@" >> "$RELEASE_DIR/created" ;;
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
            (root / legacy_dmg).write_bytes(b"fixture")
            script = ["bash", str(ROOT / "tools/stage-release.sh")]
            created = subprocess.run(script, env=environment, text=True, capture_output=True)
            self.assertEqual(created.returncode, 0, created.stderr)
            args = (root / "created").read_text().splitlines()
            self.assertEqual(args[2:5], ["v1.2.3", str(root / source), "--verify-tag"])
            self.assertIn("--draft", args)
            self.assertTrue(all(legacy_dmg not in arg for arg in args))
            self.assertIn("https://apps.apple.com/app/id6842915058", args[args.index("--notes") + 1])

            for draft, assets, code, uploads in (
                    (True, [source], 0, []), (True, [], 0, [source]),
                    (True, [source, legacy_dmg], 1, []),
                    (False, [source, legacy_dmg], 0, []), (False, [], 1, [])):
                with self.subTest(draft=draft, assets=assets):
                    log = root / "uploaded"
                    log.write_text("")
                    (root / "draft.json").write_text(json.dumps({
                        "isDraft": draft, "body": f"<!-- cockpit-release-tag-object: {sha} -->",
                        "assets": [{"name": name, "state": "uploaded", "size": 7} for name in assets]}))
                    result = subprocess.run(script, env=environment, text=True, capture_output=True)
                    self.assertEqual(result.returncode, code, result.stderr)
                    self.assertEqual(log.read_text().splitlines(), uploads)
