#!/usr/bin/env python3
"""Validate the complete CI result, including an intentional tooling-only plan."""
import os


def successful(plan, tooling, native, iphone, required):
    expected = 'success' if required == 'true' else 'skipped'
    return (plan == 'success' and tooling == 'success'
            and required in ('true', 'false')
            and native == expected and iphone == expected)


if __name__ == '__main__':
    raise SystemExit(0 if successful(*(os.environ.get(key, '') for key in
        ('PLAN_RESULT', 'TOOLING_RESULT', 'NATIVE_RESULT', 'IPHONE_RESULT', 'NATIVE_REQUIRED'))) else 1)
