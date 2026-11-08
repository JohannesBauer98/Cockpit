#!/usr/bin/env python3
"""Validate the complete CI result, including an intentional no-macOS plan."""
import os


def successful(plan, tooling, native, required):
    return (plan == 'success' and tooling == 'success'
            and required in ('true', 'false')
            and native == ('success' if required == 'true' else 'skipped'))


if __name__ == '__main__':
    raise SystemExit(0 if successful(*(os.environ.get(key, '') for key in
        ('PLAN_RESULT', 'TOOLING_RESULT', 'NATIVE_RESULT', 'NATIVE_REQUIRED'))) else 1)
