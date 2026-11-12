"""Content-based reuse of signed application bundles."""
from pathlib import Path
import hashlib
import json
import os
import shutil
import stat
import subprocess
import tempfile


def tree_digest(path: Path) -> str:
    digest = hashlib.sha256()
    for item in [path] + sorted(path.rglob('*')):
        digest.update(str(item.relative_to(path)).encode() + b'\0')
        digest.update(str(stat.S_IMODE(item.lstat().st_mode)).encode() + b'\0')
        if item.is_symlink():
            digest.update(b'link\0' + os.readlink(item).encode())
        elif item.is_file():
            digest.update(b'file\0' + item.read_bytes())
        else:
            digest.update(b'directory\0')
        digest.update(b'\0')
    return digest.hexdigest()


def package_bundle(bundle: Path, files: dict[str, Path], info: bytes, cache: Path) -> bool:
    """Return True after rebuilding; verify cached output before reusing it.

    Sign a fresh staging bundle so removed resources disappear and a failed
    signing command leaves the previous usable application in place.
    """
    inputs = hashlib.sha256(Path(__file__).read_bytes() + info)
    for destination, source in sorted(files.items()):
        inputs.update(destination.encode() + b'\0' + tree_digest(source).encode() + b'\0')
    key = inputs.hexdigest()
    cache.mkdir(parents=True, exist_ok=True)
    stamp = cache / (hashlib.sha256(str(bundle).encode()).hexdigest() + '.json')
    try:
        previous = json.loads(stamp.read_text())
        if previous['inputs'] == key and bundle.is_dir() and previous['bundle'] == tree_digest(bundle):
            subprocess.run(['codesign', '--verify', '--strict', str(bundle)], check=True)
            return False
    except (OSError, ValueError, KeyError, TypeError, subprocess.CalledProcessError):
        pass
    bundle.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix='.cockpit-build-', dir=bundle.parent) as temporary:
        staged = Path(temporary) / bundle.name
        for destination, source in files.items():
            target = staged / 'Contents' / destination
            target.parent.mkdir(parents=True, exist_ok=True)
            if source.is_dir():
                shutil.copytree(source, target)
            else:
                shutil.copy2(source, target)
        (staged / 'Contents/Info.plist').write_bytes(info)
        subprocess.run(['codesign', '--force', '--sign', '-', str(staged)], check=True)
        subprocess.run(['codesign', '--verify', '--strict', str(staged)], check=True)
        if bundle.exists():
            shutil.rmtree(bundle)
        staged.replace(bundle)
    # A missing or interrupted cache record only causes another rebuild.
    with tempfile.NamedTemporaryFile(mode='w', dir=cache, delete=False) as handle:
        json.dump({'inputs': key, 'bundle': tree_digest(bundle)}, handle)
        staged_stamp = Path(handle.name)
    staged_stamp.replace(stamp)
    return True
