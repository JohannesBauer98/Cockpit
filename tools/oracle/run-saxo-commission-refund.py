#!/usr/bin/env python3
"""Derive the Saxo commission credit from its statement and the original no-credit JAR case."""
from copy import deepcopy
from decimal import Decimal, ROUND_HALF_UP
from pathlib import Path
import datetime
import hashlib
import json
import re
import subprocess

import sys
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from reference_cases import ReferenceCase, reference_url, reference_glob

ROOT = Path(__file__).resolve().parents[2]
SOURCE = reference_url(('saxobank/fixtures/Verkauf01.txt'))
VARIANT = reference_url(('saxobank/variants/VerkaufOhneErstattung.txt'))


def number(value):
    return Decimal(value.replace('.', '').replace(',', '.'))


def row(lines, label):
    date = r'[0-9]{2}-[A-Za-z]{3}-[0-9]{4}'
    money = r'-?[0-9.,]+'
    prefix = re.escape(label) + ' ' if label else ''
    pattern = rf'{prefix}([0-9]+) ({date}) ({date}) ({money}) ({money}) ({money}) ({money})'
    found = [re.fullmatch(pattern, line) for line in lines]
    found = [match for match in found if match]
    assert len(found) == 1, f'Expected exactly one {label or "commission credit"} row'
    fields = found[0].groups()
    original, rate, conversion, booked = map(number, fields[3:])
    assert rate == 1 and conversion == 0 and original == booked
    return fields, booked


def original(path):
    output = subprocess.check_output(
        [sys.executable, str(ROOT / 'tools/oracle/run-pdf.py'), 'saxobank', str(path)], text=True)
    result = json.loads(output)
    case = result['cases'][0]
    assert not case['errors'] and len(case['transactions']) == 1
    assert not case['transactions'][0]['failure']
    return result


def main():
    source = SOURCE.read_text()
    lines = [re.sub(r'\s+', ' ', line.strip()) for line in source.splitlines()]
    principal, market = row(lines, 'Aktienbetrag')
    commission, fee = row(lines, 'Provision')
    stamp, tax = row(lines, 'Stempelgebühr')
    credit, refund = row(lines, '')
    credit_line = next(index for index, line in enumerate(lines) if line.startswith(credit[0] + ' '))
    assert lines[credit_line - 1] == 'Kundenprovisionsgu' and lines[credit_line + 1] == 'tschrift'
    assert principal[1:3] == commission[1:3] == stamp[1:3] == credit[1:3]
    assert market > 0 and fee < 0 and tax < 0 and refund == -fee
    assert lines.count('ID CHF CHF CHF') == 1
    prices = [re.fullmatch(r'.* Preis ([0-9.,]+) CHF', line) for line in lines]
    quantities = [re.fullmatch(r'.* Menge (-[0-9.,]+)', line) for line in lines]
    prices = [match for match in prices if match]
    quantities = [match for match in quantities if match]
    assert len(prices) == len(quantities) == 1
    quantity = -number(quantities[0][1])
    assert (quantity * number(prices[0][1])).quantize(Decimal('.01'), rounding=ROUND_HALF_UP) == market
    nets = [re.fullmatch(r'Nettobetrag - - - - - 0,00 ([0-9.,]+)', line) for line in lines]
    nets = [match for match in nets if match]
    assert len(nets) == 1
    net = number(nets[0][1])
    sale = market + fee + tax
    assert sale > 0 and sale + refund == net
    start = source.index('Kundenprovisionsgu\n')
    end = source.index('tschrift\n', start) + len('tschrift\n')
    sale_text = format(sale, ',.2f').replace(',', '#').replace('.', ',').replace('#', '.')
    derived = (source[:start] + source[end:]).replace(nets[0][1], sale_text)
    assert derived.encode() == VARIANT.read_bytes(), 'The no-credit variant must differ only by the credit and settlement'
    baseline = original(SOURCE)
    no_credit = original(VARIANT)
    expected_sale = deepcopy(no_credit['cases'][0]['transactions'][0])
    assert expected_sale['type'] == 'SELL' and expected_sale['currency'] == 'CHF'
    assert Decimal(expected_sale['amount']) == sale * 100
    assert Decimal(expected_sale['shares']) == quantity * 100_000_000
    assert Decimal(expected_sale['fees']) == -fee * 100 and Decimal(expected_sale['taxes']) == -tax * 100
    expected_sale['source'] = SOURCE.name
    expected_refund = deepcopy(expected_sale)
    expected_refund.update(type='FEES_REFUND', amount=str(int(refund * 100)), fees='0', taxes='0', units=[],
                           date=datetime.datetime.strptime(credit[1], '%d-%b-%Y').isoformat(timespec='minutes'),
                           note=expected_sale['note'] + ' | Kundenprovisionsgutschrift ' + credit[0])
    provenance = {
        'sourceCommit': baseline['provenance']['sourceCommit'],
        'derivation': 'Original JAR sale without the separately printed commission credit, plus that dated credit. The two cash legs sum to the original statement settlement.',
        'original': baseline['provenance'],
        'noCreditVariant': no_credit['provenance'],
        'sourceSha256': hashlib.sha256(SOURCE.read_bytes()).hexdigest(),
        'variantSha256': hashlib.sha256(VARIANT.read_bytes()).hexdigest(),
        'driverSha256': hashlib.sha256(Path(__file__).read_bytes()).hexdigest(),
    }
    print(json.dumps({'bank': 'saxobank', 'cases': [{
        'file': SOURCE.name, 'transactions': [expected_sale, expected_refund], 'errors': [],
        'reason': 'The printed CHF 3.00 commission credit is a separate FEES_REFUND. The sale retains its commission debit and both cash legs reconcile with CHF 1130.17.',
    }], 'provenance': provenance}, ensure_ascii=False, indent=2))


if __name__ == '__main__':
    main()
