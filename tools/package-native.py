#!/usr/bin/env python3
"""Package a verified native checkpoint and its tracked source without private working data."""
from pathlib import Path
import argparse
import hashlib
import json
import shutil
import subprocess
import zipfile
from native_release import native_source_hash, verification_inputs

ROOT = Path(__file__).resolve().parents[1]
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('destination', type=Path)
args = parser.parse_args()
destination = args.destination.resolve()
if subprocess.check_output(['git', 'status', '--porcelain', '--untracked-files=normal'], cwd=ROOT):
    raise SystemExit('Bitte den geprüften Quellstand zuerst lokal committen.')
checkpoint = json.loads((ROOT / 'reference/native-checkpoint.json').read_text())
bundle = ROOT / 'dist/Vermoegen.app'
sha = lambda path: hashlib.sha256(path.read_bytes()).hexdigest()
if checkpoint.get('releaseBuild') != 'passed' or sha(bundle / 'Contents/MacOS/Vermoegen') != checkpoint['releaseBinarySha256']:
    raise SystemExit('Der Release-Build entspricht nicht dem geprüften Checkpoint.')
if native_source_hash(ROOT) != checkpoint['sourceTreeSha256']:
    raise SystemExit('Der native Quellcode hat sich seit dem Checkpoint geändert.')
if checkpoint.get('verificationInputsSha256') and hashlib.sha256(json.dumps(verification_inputs(ROOT), sort_keys=True).encode()).hexdigest() != checkpoint['verificationInputsSha256']:
    raise SystemExit('Prüfprogramme oder Referenzen haben sich seit dem Checkpoint geändert.')
subprocess.run(['codesign', '--verify', '--strict', str(bundle)], check=True)
if destination.exists():
    raise SystemExit('Das Ausgabeverzeichnis existiert bereits. Für einen neuen Stand einen neuen Namen verwenden.')
destination.mkdir(parents=True)
try:
    subprocess.run(['ditto', str(bundle), str(destination / bundle.name)], check=True)
    subprocess.run(['ditto', '-c', '-k', '--sequesterRsrc', '--keepParent', str(bundle), str(destination / 'Vermoegen-Mac.zip')], check=True)
    paths = subprocess.check_output(['git', 'ls-files', '-z'], cwd=ROOT).decode().split('\0')
    with zipfile.ZipFile(destination / 'Vermoegen-Quellcode.zip', 'w', compression=zipfile.ZIP_DEFLATED) as archive:
        for relative in sorted(filter(None, paths)):
            path = Path(relative)
            if path.parts[0] in {'.local', 'work', 'dist', '.git'} or path.suffix in {'.sqlite', '.db'} or path.name.startswith('.env'):
                raise RuntimeError('Private oder generierte Datei im Quellinventar: ' + relative)
            source = ROOT / path
            if source.is_symlink() or not source.is_file():
                raise RuntimeError('Unerwarteter Quellpfad: ' + relative)
            archive.write(source, 'Vermoegen-Quellcode/' + relative)
    shutil.copy2(ROOT / 'reference/native-checkpoint.json', destination / 'Pruefstand.json')
    shutil.copy2(ROOT / 'docs/TESTVERSION.md', destination / 'Testanleitung.md')
    commit = subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=ROOT, text=True).strip()
    (destination / 'Start.txt').write_text(
        'Vermögen für macOS\n\n'
        'Vermoegen.app öffnen. Unter Ablage → PP-XML importieren lässt sich eine unverschlüsselte Portfolio-Performance-Datei übernehmen. Die Quelldatei bleibt erhalten.\n\n'
        'Beim Start ein Vermögen auswählen. Vorgeschlagener Ordner für neue Dateien: ~/Library/Application Support/Vermoegen/Portfolios/\n'
        'Ablage → Vermögen schließen führt zurück zur Auswahl. Sicherung und XML-Export stehen im Menü Ablage.\n\n'
        'Vermoegen-Mac.zip enthält dieselbe Mac-App. Vermoegen-Quellcode.zip enthält den Swift-/SwiftUI-Quellcode, die Factory und die Entwicklungsanleitung README.md. Kein Node-Server erforderlich.\n\n'
        'Testanleitung.md beschreibt die Einrichtung einer separaten Testdatei und die Testabläufe. Pruefstand.json dokumentiert die ausgeführten Prüfungen und ihren Umfang.\n\n'
        'Lokaler Quellstand: ' + commit + '\n', encoding='utf-8')
    subprocess.run(['codesign', '--verify', '--strict', str(destination / bundle.name)], check=True)
    manifest = {path.name: sha(path) for path in destination.iterdir() if path.is_file()}
    (destination / 'SHA256.json').write_text(json.dumps(manifest, indent=2) + '\n')
except Exception:
    # Keep the incomplete output for diagnosis; never remove an arbitrary destination.
    raise
print(destination)
