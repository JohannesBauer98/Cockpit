"""Validate the complete release CI result, including an intentional tooling-only plan."""
import os


def successful(plan, tooling, native, macos_required):
    expected_native = {'true': 'success', 'false': 'skipped'}.get(macos_required)
    return plan == 'success' and tooling == 'success' and native == expected_native


def main() -> None:
    raise SystemExit(0 if successful(*(os.environ.get(key, '') for key in
        ('PLAN_RESULT', 'TOOLING_RESULT', 'NATIVE_RESULT', 'MACOS_REQUIRED'))) else 1)
