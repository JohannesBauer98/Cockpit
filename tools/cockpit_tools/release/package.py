"""Package a verified native checkpoint and its tracked source without private working data."""
from pathlib import Path
from ..reference.cases import ReferenceCase
import argparse
import hashlib
import json
import shutil
import subprocess
import zipfile
from .evidence import native_source_hash, verification_inputs

from .. import ROOT

def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('destination', type=Path)
    args = parser.parse_args()
    destination = args.destination.resolve()
    if subprocess.check_output(['git', 'status', '--porcelain', '--untracked-files=normal'], cwd=ROOT):
        raise SystemExit('Commit the verified source tree before packaging.')
    checkpoint = json.loads((ReferenceCase('evidence/checkpoint').file('metadata/native-checkpoint.json')).read_text())
    bundle = ROOT / 'dist/Cockpit Portfolio.app'
    sha = lambda path: hashlib.sha256(path.read_bytes()).hexdigest()
    if checkpoint.get('releaseBuild') != 'passed' or sha(bundle / 'Contents/MacOS/Cockpit') != checkpoint['releaseBinarySha256']:
        raise SystemExit('The release build differs from the verified checkpoint.')
    if checkpoint.get('releaseInfoPlistSha256') and sha(bundle / 'Contents/Info.plist') != checkpoint['releaseInfoPlistSha256']:
        raise SystemExit('The app bundle metadata differs from the verified checkpoint.')
    if native_source_hash(ROOT) != checkpoint['sourceTreeSha256']:
        raise SystemExit('Native source files have changed since verification.')
    if checkpoint.get('verificationInputsSha256') and hashlib.sha256(json.dumps(verification_inputs(ROOT), sort_keys=True).encode()).hexdigest() != checkpoint['verificationInputsSha256']:
        raise SystemExit('Checks or references have changed since verification.')
    subprocess.run(['codesign', '--verify', '--strict', str(bundle)], check=True)
    if destination.exists():
        raise SystemExit('The output directory already exists. Choose a new path for this build.')
    destination.mkdir(parents=True)
    try:
        subprocess.run(['ditto', str(bundle), str(destination / bundle.name)], check=True)
        subprocess.run(['ditto', '-c', '-k', '--sequesterRsrc', '--keepParent', str(bundle), str(destination / 'Cockpit-Mac.zip')], check=True)
        paths = subprocess.check_output(['git', 'ls-files', '-z'], cwd=ROOT).decode().split('\0')
        with zipfile.ZipFile(destination / 'Cockpit-Quellcode.zip', 'w', compression=zipfile.ZIP_DEFLATED) as archive:
            for relative in sorted(filter(None, paths)):
                path = Path(relative)
                if path.parts[0] in {'.local', 'work', 'dist', '.git'} or path.suffix in {'.sqlite', '.db'} or path.name.startswith('.env'):
                    raise RuntimeError('Private or generated file in the source inventory: ' + relative)
                source = ROOT / path
                if source.is_symlink() or not source.is_file():
                    raise RuntimeError('Unexpected source path: ' + relative)
                archive.write(source, 'Cockpit-Quellcode/' + relative)
        shutil.copy2(ReferenceCase('evidence/checkpoint').file('metadata/native-checkpoint.json'), destination / 'Verification.json')
        shutil.copy2(ROOT / 'docs/QUICKSTART.md', destination / 'Quickstart.md')
        shutil.copy2(ROOT / 'docs/macos-first-launch.txt', destination / 'macOS First Launch.txt')
        commit = subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=ROOT, text=True).strip()
        (destination / 'Start Here.txt').write_text(
            'Cockpit Portfolio for macOS\n\n'
            'This build is ad hoc signed and is not notarized by Apple. '
            'If macOS blocks the first launch, read macOS First Launch.txt for the explanation '
            'and Open Anyway instructions.\n\n'
            'Open Cockpit Portfolio.app and choose a portfolio. The suggested directory for new files is '
            '~/Library/Application Support/Cockpit/Portfolios/\n\n'
            'Choose File → Import PP XML … to import an unencrypted Portfolio Performance XML file. '
            'The source XML stays intact. Backups and XML export are available in the same menu.\n\n'
            'Choose File → Close Portfolio File to return to the picker.\n\n'
            'Cockpit-Mac.zip contains the same app. Cockpit-Quellcode.zip contains the Swift source, reference evidence, and developer documentation.\n\n'
            'Quickstart.md covers setup and test workflows. Verification.json records the completed checks and their scope.\n\n'
            'Source commit: ' + commit + '\n', encoding='utf-8')
        subprocess.run(['codesign', '--verify', '--strict', str(destination / bundle.name)], check=True)
        manifest = {path.name: sha(path) for path in destination.iterdir() if path.is_file()}
        (destination / 'SHA256.json').write_text(json.dumps(manifest, indent=2) + '\n')
    except Exception:
        # Keep the incomplete output for diagnosis; never remove an arbitrary destination.
        raise
    print(destination)
