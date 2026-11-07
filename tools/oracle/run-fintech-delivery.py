#!/usr/bin/env python3
"""Compare PP delivery values with full-precision printed acquisition prices."""
from copy import deepcopy
from decimal import Decimal, ROUND_HALF_UP, localcontext
import hashlib
import json
from pathlib import Path
import re
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[2]


def sha256(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def number(text):
    return Decimal(text.replace('.', '').replace(',', '.'))


def main():
    paths = [Path(path).resolve() for path in sys.argv[1:]]
    if not paths:
        raise SystemExit('Provide the public incoming delivery statement paths.')
    run = subprocess.check_output(
        [sys.executable, str(ROOT / 'tools/oracle/run-pdf.py'), 'fintechgroupbank', *map(str, paths)], text=True)
    original = json.loads(run)
    corrected = deepcopy(original)
    for path, case in zip(paths, corrected['cases']):
        if path.name != case['file'] or case['errors']:
            raise ValueError('Original input or extraction errors differ.')
        blocks = re.split(r'(?m)^Depoteingang +', path.read_text())[1:]
        if len(blocks) != len(case['transactions']):
            raise ValueError(f'Original delivery count differs for {path.name}.')
        derivations = []
        for block, booking in zip(blocks, case['transactions']):
            quantity = re.search(r'(?m)^Stk\./Nominale\s*:\s*([\d.,]+) (Stk|EUR)\b', block)
            price = re.search(r'(?m)^Kurs\s*:\s*([\d.,]+) EUR\s+Devisenkurs\s*:\s*([\d.,]+)', block)
            day = re.search(r'(?m)^Datum\s*:\s*([\d.]+)', block)
            if not quantity or not price or not day or number(price[2]) != 1:
                raise ValueError('Missing original acquisition data or a non-unit rate.')
            shares = number(quantity[1]) / (100 if quantity[2] == 'EUR' else 1)
            unit_price = number(price[1])
            with localcontext() as context:
                context.prec = 40
                exact = shares * unit_price
                value = exact.quantize(Decimal('.01'), rounding=ROUND_HALF_UP)
                digits = len(price[1].split(',')[-1])
                quantum = Decimal(10) ** -digits / 2
                endpoints = [(shares * (unit_price + sign * quantum)).quantize(Decimal('.01'), rounding=ROUND_HALF_UP)
                             for sign in (-1, 1)]
            if (booking['type'] != 'DELIVERY_INBOUND' or booking['currency'] != 'EUR'
                    or booking['shares'] != str(int(shares * 100_000_000)) or any(v != value for v in endpoints)):
                raise ValueError('The printed price interval does not establish the recorded quantity and a unique cent value.')
            derivations.append({
                'shares': str(shares), 'unitPrice': str(unit_price), 'exactValue': str(exact),
                'printedDate': day[1], 'originalMinorAmount': booking['amount'],
                'correctedMinorAmount': str(int(value * 100)),
            })
            booking['amount'] = str(int(value * 100))
        case['derivations'] = derivations
        case['reason'] = 'Acquisition value from the full printed unit price and quantity, rounded once to cents.'
    corrected['provenance']['originalHarnessSha256'] = corrected['provenance'].pop('harnessSha256')
    corrected['provenance'].update({
        'engine': f'PP {upstream.VERSION} original extraction with independent Python Decimal acquisition-value derivation',
        'derivationSha256': sha256(Path(__file__)),
        'rounding': 'Printed quantity times full unit price, ROUND_HALF_UP to cents. Both printed-price interval endpoints must give the same cent value.',
    })
    print(json.dumps(corrected, ensure_ascii=False, indent=2))


if __name__ == '__main__':
    main()
