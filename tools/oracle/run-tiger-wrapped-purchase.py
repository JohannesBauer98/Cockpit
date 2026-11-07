#!/usr/bin/env python3
"""Qualify the omitted Tiger purchase using its printed trades and complete cash report."""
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
SOURCE = reference_url(('tigerbrokerspteltd/AccountStatement11_late24.txt'))
NUMBER = r'(?:[0-9]{1,3}(?:,[0-9]{3})+|[0-9]+)(?:\.[0-9]+)?'
DAY = r'[0-9]{4}-[0-9]{2}-[0-9]{2}'


def value(text):
    return Decimal(text.replace(',', ''))


def one(lines, pattern):
    found = [match for line in lines if (match := re.fullmatch(pattern, line))]
    assert len(found) == 1, f'Expected one source row: {pattern}'
    return found[0]


def cents(amount):
    assert amount == amount.quantize(Decimal('.01'))
    return str(int(amount * 100))


def main():
    lines = [' '.join(line.split()) for line in SOURCE.read_text().splitlines()]
    lines = [line for line in lines if line]
    first = lines.index('Trades')
    last = lines.index('Holdings', first)
    trades = lines[first:last]
    day = one(trades, rf'Commission: ({DAY})')[1]
    index = trades.index('Commission: ' + day)
    name = re.fullmatch(r'(.+) ([0-9]{4})-', trades[index + 1])
    row = re.fullmatch(rf'US [A-Z]+ Open ({NUMBER}) ({NUMBER}) ({NUMBER}) 0\.00 -({NUMBER})', trades[index + 2])
    tail = re.fullmatch(r'\(([A-Z0-9.]+)\) Platform Fee: 0\.00 0\.00 ([0-9]{2}:[0-9]{2}:[0-9]{2}), US USD', trades[index + 3])
    settlement = re.fullmatch(r'[0-9]{2}-[0-9]{2}', trades[index + 4])
    platform = re.fullmatch(rf'-({NUMBER}) /Eastern', trades[index + 5])
    assert all([name, row, tail, settlement, platform])
    assert datetime.date.fromisoformat(name[2] + '-' + settlement[0]) >= datetime.date.fromisoformat(day)
    quantity, price, gross, commission = map(value, row.groups())
    fee = value(platform[1])
    assert quantity > 0 and (quantity * price).quantize(Decimal('.01'), rounding=ROUND_HALF_UP) == gross
    assert lines.count(tail[1] + ' ' + name[1] + ' 1') == 1

    baseline = json.loads(subprocess.check_output(
        [sys.executable, str(ROOT / 'tools/oracle/run-pdf.py'), 'tigerbrokerspteltd', str(SOURCE)], text=True))
    original = baseline['cases'][0]
    assert not original['errors'] and not original['skippedItems']
    assert all(row['failure'] is None for row in original['transactions'])
    original_buys = [row for row in original['transactions'] if row['type'] == 'BUY']
    dividends = [row for row in original['transactions'] if row['type'] == 'DIVIDENDS']
    assert len(original_buys) == 1 and len(dividends) == 8 and len(original['transactions']) == 9
    buy = original_buys[0]
    assert buy['ticker'] == tail[1] and buy['securityName'] == name[1] and buy['currency'] == 'USD'
    missing = deepcopy(buy)
    missing.update(date=day + 'T' + tail[2], amount=cents(gross + commission + fee),
                   shares=str(int(quantity * 100_000_000)), fees=cents(commission + fee),
                   units=[dict(buy['units'][0], amount=cents(fee)), dict(buy['units'][1], amount=cents(commission))])
    corrected = deepcopy(original)
    corrected['transactions'].insert(1, missing)
    corrected['reason'] = 'The original omits the explicitly printed April 8 purchase. Both purchases, fees and paid dividends reconcile with the trade totals and complete USD cash report.'

    totals = one(trades, rf'Total ({NUMBER}) 0\.00 -({NUMBER}) 0\.00 0\.00 USD')
    detail = one(trades, rf'({NUMBER}) ({NUMBER}) 0\.00 -({NUMBER}) 0\.00 0\.00 USD')
    buys = [buy, missing]
    total_gross = sum((value(row['amount']) - value(row['fees'])) / 100 for row in buys)
    total_fees = sum(value(row['fees']) / 100 for row in buys)
    assert total_gross == value(totals[1]) == value(detail[2])
    assert total_fees == value(totals[2]) == value(detail[3])
    assert sum(value(row['shares']) / 100_000_000 for row in buys) == value(detail[1])

    cash_lines = lines[lines.index('Cash Report') + 1:first]
    cash = {}
    for label in ['Starting Cash', 'Commissions', 'Platform Fees', 'Dividends', 'Net Trades (Purchase)',
                  'Settlement Fees', 'Withholding Tax', 'Ending Cash', 'Ending Settled Cash']:
        found = one(cash_lines, re.escape(label) + rf' (-?{NUMBER}) (-?{NUMBER}) (0(?:\.0+)?)')
        assert value(found[1]) == value(found[2])
        cash[label] = value(found[1])
    assert cash_lines.count('Currency: USD') == 1
    assert cash['Net Trades (Purchase)'] == -total_gross
    assert cash['Commissions'] == -(value(buy['units'][1]['amount']) / 100 + commission)
    assert cash['Platform Fees'] == -(value(buy['units'][0]['amount']) / 100 + fee)
    assert cash['Settlement Fees'] == -value(buy['units'][2]['amount']) / 100
    assert cash['Dividends'] == sum((value(row['amount']) + value(row['taxes'])) / 100 for row in dividends)
    assert cash['Withholding Tax'] == -sum(value(row['taxes']) / 100 for row in dividends)
    assert cash['Starting Cash'] + sum(cash[key] for key in ['Commissions', 'Platform Fees', 'Dividends',
        'Net Trades (Purchase)', 'Settlement Fees', 'Withholding Tax']) == cash['Ending Cash'] == cash['Ending Settled Cash']
    print(json.dumps({'bank': 'tigerbrokerspteltd', 'cases': [corrected], 'provenance': {
        'sourceCommit': baseline['provenance']['sourceCommit'], 'original': baseline['provenance'],
        'derivation': 'Original JAR rows plus the separately printed purchase, independently checked with Decimal against gross, quantity, fees, trade totals and all USD cash report components.',
        'sourceSha256': hashlib.sha256(SOURCE.read_bytes()).hexdigest(),
        'driverSha256': hashlib.sha256(Path(__file__).read_bytes()).hexdigest(),
    }}, ensure_ascii=False, indent=2))


if __name__ == '__main__':
    main()
