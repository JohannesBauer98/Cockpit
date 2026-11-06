#!/usr/bin/env python3
"""Übernimmt die Vermögen-Beispiel-XML in den lokalen Projektordner."""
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
        help="Unverschlüsselte Portfolio-Performance-Beispieldatei",
    )
    override = parser.parse_args().source
    source = override.expanduser() if override else Path.home() / "Downloads" / LOCAL_EXAMPLE.name
    if override is None and not source.exists() and LOCAL_EXAMPLE.is_file():
        print(f"Beispiel-XML bereits vorhanden: {LOCAL_EXAMPLE.relative_to(ROOT)}")
        return
    LOCAL_EXAMPLE.parent.mkdir(parents=True, exist_ok=True)
    with source.open("rb") as original:
        with NamedTemporaryFile(dir=LOCAL_EXAMPLE.parent) as staged:
            shutil.copyfileobj(original, staged)
            staged.flush()
            client = ET.parse(staged.name).getroot()
            if client.tag != "client" or client.find("version") is None:
                raise ValueError("Die Eingabe ist keine Portfolio-Performance-XML.")
            try:
                os.link(staged.name, LOCAL_EXAMPLE)
            except FileExistsError:
                if not filecmp.cmp(staged.name, LOCAL_EXAMPLE, shallow=False):
                    raise ValueError("Im Projekt liegt bereits eine andere Beispiel-XML.")
    print(f"Beispiel-XML bereit: {LOCAL_EXAMPLE.relative_to(ROOT)}")


if __name__ == "__main__":
    try:
        main()
    except ET.ParseError:
        raise SystemExit("Die Eingabe lässt sich nicht als unverschlüsselte XML lesen.")
    except (OSError, ValueError) as error:
        raise SystemExit(str(error))
