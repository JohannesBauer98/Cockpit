"""Resolve the public example XML or an explicitly selected PP XML file."""
from pathlib import Path
from typing import Optional

ROOT = Path(__file__).resolve().parents[1]
DEFAULT_EXAMPLE = ROOT / "src/reference" / "synthetic.xml"


def example_xml_path(override: Optional[str]) -> Path:
    return ROOT / Path(override) if override else DEFAULT_EXAMPLE
