"""Run a packaged command from a stable script path under tools/."""
from importlib import import_module
from pathlib import Path
import sys


def run(module: str) -> None:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
    import_module(f"tools.cockpit_tools.{module}").main()
