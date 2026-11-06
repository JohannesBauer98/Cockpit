"""Resolve the local example XML and public CI fixture."""
from pathlib import Path
from typing import Optional

ROOT = Path(__file__).resolve().parents[1]
LOCAL_EXAMPLE = ROOT / ".local" / "fixtures" / "Vermoegen_Example.xml"


def example_xml_path(override: Optional[str]) -> Path:
    return ROOT / Path(override) if override else LOCAL_EXAMPLE
