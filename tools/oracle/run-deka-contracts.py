#!/usr/bin/env python3
"""Check Deka contract movements independently and correct retrospective dividend quantities."""
from collections import Counter
from copy import deepcopy
from decimal import Decimal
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
FOLDER = ReferenceCase('pdf/dekabank').directory
FILES = [FOLDER / f'Quartalsbericht{number}.txt' for number in [19, 20, 21]]
NUMBER = r'[0-9][0-9.,]*'
DAY = r'[0-9]{2}\.[0-9]{2}\.[0-9]{4}'


def number(text):
    return Decimal(text.replace('.', '').replace(',', '.'))


def date(text):
    return datetime.datetime.strptime(text, '%d.%m.%Y').isoformat(timespec='minutes')


def fits(amount, price_text, shares_text):
    half = lambda text: Decimal(1).scaleb(-len(text.split(',')[1]) if ',' in text else 0) / 2
    price, shares = number(price_text), number(shares_text)
    price_half, quantity_half = half(price_text), half(shares_text)
    return price >= 0 and abs(amount - price * shares) <= price * quantity_half + shares * price_half \
        + price_half * quantity_half + Decimal('.005')


def main():
    original = json.loads(subprocess.check_output([sys.executable, str(ROOT / 'tools/oracle/run-pdf.py'),
        'dekabank', *map(str, FILES)], text=True))
    cases = deepcopy(original['cases'])
    evidence = []
    for path, case in zip(FILES, cases):
        assert not case['errors'] and not case['skippedItems']
        assert all(row['failure'] is None for row in case['transactions'])
        lines = [' '.join(line.split()) for line in path.read_text().splitlines()]
        start = next(i for i, line in enumerate(lines) if re.fullmatch(r'ISIN: XF[A-Z0-9]{10} .*', line))
        end = next(i for i in range(start, len(lines)) if re.fullmatch(r'Dieser (?:Report|Depotauszug) besteht aus [0-9]+ Seiten\.', lines[i]))
        contract = lines[start:end]
        funds = {}
        for line in contract:
            match = re.fullmatch(r'(.+) ([A-Z]{2}[A-Z0-9]{9}[0-9]) (?:GiroSammel|Wertpapierrechnung)', line)
            if match:
                funds[match[2]] = match[1]
        assert funds

        def fund(name):
            found = [isin for isin, full in funds.items() if full.startswith(name)]
            assert len(found) == 1, f'Ambiguous printed fund: {name}'
            return found[0]

        snapshots = []
        totals = []
        movements = []
        for i, line in enumerate(contract):
            match = re.fullmatch(rf'Bestand am ({DAY}) (.+?) ({NUMBER}) ({NUMBER}) ({NUMBER})', line)
            if match:
                assert fits(number(match[3]), match[4], match[5])
                snapshots.append((date(match[1]), fund(match[2]), number(match[3]), number(match[5])))
                continue
            match = re.fullmatch(rf'Gesamtbestand des Vertrages am ({DAY}) ({NUMBER})', line)
            if match:
                totals.append((date(match[1]), number(match[2])))
                continue
            match = re.fullmatch(rf'(.+?) ({NUMBER}) ({NUMBER}) ([+-]) *({NUMBER}) ({DAY}) ({DAY})', line)
            if match:
                prefixes = ['Ausschüttung / Kauf aus Ertrag', 'Zulagenzahlung 2019', 'Verkauf / Tausch',
                    'Kauf / Tausch', 'Vertragspreis', 'Schädliche Verwendung', 'Entgelt Auflösung',
                    'Steuerrückzahlung', 'Zulagenrückzahlung']
                kind = next((kind for kind in prefixes if match[1].startswith(kind + ' ')), None)
                assert kind, f'Unverified contract movement: {line}'
                isin = fund(match[1][len(kind) + 1:])
                amount, shares = number(match[2]), number(match[5])
                assert amount > 0 and shares > 0
                price = number(match[3])
                assert price > 0 and fits(amount, match[3], match[5])
                sale = kind in ['Verkauf / Tausch', 'Vertragspreis', 'Schädliche Verwendung',
                                'Entgelt Auflösung', 'Steuerrückzahlung', 'Zulagenrückzahlung']
                assert sale == (match[4] == '-')
                movements.append(dict(index=i, isin=isin, kind=kind, amount=amount,
                    shares=shares, signed=-shares if sale else shares, date=date(match[7]), paid=date(match[6])))
        first, last = min(row[0] for row in snapshots), max(row[0] for row in snapshots)
        opening = {row[1]: row[3] for row in snapshots if row[0] == first}
        closing = {row[1]: row[3] for row in snapshots if row[0] == last}
        assert len(totals) == 2 and set(closing) == set(funds)
        assert sum(row[2] for row in snapshots if row[0] == first) == totals[0][1]
        assert sum(row[2] for row in snapshots if row[0] == last) == totals[1][1]
        assert all(first < row['date'] <= last for row in movements)
        for isin in funds:
            assert opening.get(isin, 0) + sum(row['signed'] for row in movements if row['isin'] == isin) == closing[isin]

        def identity(row):
            return tuple(row.get(key) for key in ['type', 'date', 'isin', 'amount', 'shares', 'note'])

        expected = []
        for row in movements:
            kind = row['kind']
            kind_type = 'DELIVERY_INBOUND' if kind.startswith('Zulagenzahlung') else \
                'DELIVERY_OUTBOUND' if kind in ['Steuerrückzahlung', 'Zulagenrückzahlung'] else \
                'SELL' if row['signed'] < 0 else 'BUY'
            note = kind + ' ' + row['date'][:4] if kind == 'Vertragspreis' else \
                kind if kind in ['Entgelt Auflösung', 'Schädliche Verwendung', 'Steuerrückzahlung',
                                 'Zulagenrückzahlung'] or kind.startswith('Zulagenzahlung') else None
            expected.append(identity(dict(type=kind_type, date=row['date'], isin=row['isin'],
                amount=str(int(row['amount'] * 100)), shares=str(int(row['shares'] * 100_000_000)), note=note)))
        actual = [identity(row) for row in case['transactions'] if row['isin'] in funds and row['type'] != 'DIVIDENDS']
        assert Counter(expected) == Counter(actual), 'Every printed contract movement must match the original JAR'
        for row in movements:
            if row['kind'] in ['Vertragspreis', 'Entgelt Auflösung']:
                note = row['kind'] + ' ' + row['date'][:4] if row['kind'] == 'Vertragspreis' else row['kind']
                assert sum(1 for original_row in case['transactions'] if original_row['type'] == 'FEES'
                    and original_row['date'] == row['date'] and original_row['note'] == note
                    and Decimal(original_row['amount']) == row['amount'] * 100) == 1
            if row['kind'] != 'Ausschüttung / Kauf aus Ertrag':
                continue
            same_day = [other for other in movements if other['isin'] == row['isin'] and other['date'] == row['date']]
            assert len(same_day) == 1
            before = opening.get(row['isin'], 0) + sum(other['signed'] for other in movements
                if other['isin'] == row['isin'] and other['date'] < row['date'])
            backward = closing[row['isin']] - sum(other['signed'] for other in movements
                if other['isin'] == row['isin'] and other['date'] >= row['date'])
            assert before == backward and before > 0
            dividend = [original_row for original_row in case['transactions'] if original_row['type'] == 'DIVIDENDS'
                and original_row['isin'] == row['isin'] and original_row['date'] == row['paid']]
            assert len(dividend) == 1 and Decimal(dividend[0]['amount']) == row['amount'] * 100
            previous = dividend[0]['shares']
            dividend[0]['shares'] = str(int(before * 100_000_000))
            assert dividend[0]['shares'] != previous
            evidence.append(dict(file=path.name, isin=row['isin'], date=row['date'],
                originalShares=previous, chronologicalShares=dividend[0]['shares']))
        # The isolated refund fund is named in its own section even when absent from the
        # zero-value summary. The JAR's summary regex truncates the name at the colon.
        if path.name in ['Quartalsbericht20.txt', 'Quartalsbericht21.txt']:
            name = 'DekaLux-Geldmarkt: Euro'
            index = lines.index('ISIN: LU0052863874 Unterdepot: 99')
            assert lines[index - 1] == name
            rows = [row for row in case['transactions'] if row['isin'] == 'LU0052863874']
            assert len(rows) == 2 and all(row['securityName'] == 'Euro' for row in rows)
            for row in rows:
                row['securityName'] = name
        case['reason'] = 'Contract movements retain original amounts, dates, quantities and fees. Dividend entitlements use all earlier dated movements reconciled forwards and backwards with fund holdings. The full printed refund-fund name is preserved when present.'
    probe = FOLDER / 'probes/Q3_PDFKit.txt'
    original_lines = [' '.join(line.split()) for line in FILES[1].read_text().splitlines() if line.strip()]
    probe_lines = [' '.join(line.split()) for line in probe.read_text().splitlines() if line.strip()]
    assert original_lines[original_lines.index('Umsatzübersicht'):] == probe_lines[probe_lines.index('Umsatzübersicht'):], \
        'PDFKit may reflow the summary, but every financial and instrument section must remain identical'
    derived = deepcopy(cases[1])
    derived['file'] = 'probes/Q3_PDFKit.txt'
    print(json.dumps(dict(bank='dekabank', cases=cases, derivedCases=[derived], provenance=dict(
        sourceCommit=original['provenance']['sourceCommit'], original=original['provenance'],
        derivation='Printed contract ledger, opening and closing fund and contract totals, and original JAR cash, trade, delivery and fee outputs. No native output is used.',
        dividendEvidence=evidence, pdfkitProbeSha256=hashlib.sha256(probe.read_bytes()).hexdigest(),
        pdfkitProbeDerivation='PDFKit text from a locally generated PDF of original report 20. Financial and explicit instrument sections are unchanged after whitespace normalization; only the summary is reflowed.',
        driverSha256=hashlib.sha256(Path(__file__).read_bytes()).hexdigest())),
        ensure_ascii=False, indent=2))


if __name__ == '__main__':
    main()
