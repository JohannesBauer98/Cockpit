#!/usr/bin/env python3
"""Copy the Cockpit example XML into the local workspace."""
import argparse
import filecmp
import os
from pathlib import Path
import shutil
from tempfile import NamedTemporaryFile
import xml.etree.ElementTree as ET

from example_fixture import LOCAL_EXAMPLE, ROOT


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--source", type=Path,
        help="Unencrypted Portfolio Performance example file",
    )
    override = parser.parse_args().source
    source = override.expanduser() if override else Path.home() / "Downloads" / LOCAL_EXAMPLE.name
    # Accept the original download name while staging it under the current app name.
    if override is None and not source.exists():
        legacy = Path.home() / "Downloads" / "Vermoegen_Example.xml"
        if legacy.is_file():
            source = legacy
    if override is None and not source.exists() and LOCAL_EXAMPLE.is_file():
        print(f"Example XML already available: {LOCAL_EXAMPLE.relative_to(ROOT)}")
        return
    LOCAL_EXAMPLE.parent.mkdir(parents=True, exist_ok=True)
    with source.open("rb") as original:
        with NamedTemporaryFile(dir=LOCAL_EXAMPLE.parent) as staged:
            shutil.copyfileobj(original, staged)
            staged.flush()
            client = ET.parse(staged.name).getroot()
            if client.tag != "client" or client.find("version") is None:
                raise ValueError("The input is not Portfolio Performance XML.")
            try:
                os.link(staged.name, LOCAL_EXAMPLE)
            except FileExistsError:
                if not filecmp.cmp(staged.name, LOCAL_EXAMPLE, shallow=False):
                    raise ValueError("The workspace already contains a different example XML.")
    print(f"Example XML available: {LOCAL_EXAMPLE.relative_to(ROOT)}")


if __name__ == "__main__":
    try:
        main()
    except ET.ParseError:
        raise SystemExit("Unable to read the input as unencrypted XML.")
    except (OSError, ValueError) as error:
        raise SystemExit(str(error))
