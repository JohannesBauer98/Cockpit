#!/usr/bin/env python3
"""Validate the complete CI result, including an intentional tooling-only plan."""
import os


def successful(plan, tooling, native, iphone, macos_required, iphone_required):
    def matches(result, required):
        return {'true': 'success', 'false': 'skipped'}.get(required) == result

    return (plan == 'success' and tooling == 'success'
            and matches(native, macos_required) and matches(iphone, iphone_required))


if __name__ == '__main__':
    raise SystemExit(0 if successful(*(os.environ.get(key, '') for key in
        ('PLAN_RESULT', 'TOOLING_RESULT', 'NATIVE_RESULT', 'IPHONE_RESULT', 'MACOS_REQUIRED', 'IPHONE_REQUIRED'))) else 1)
