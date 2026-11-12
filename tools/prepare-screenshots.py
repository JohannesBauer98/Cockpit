#!/usr/bin/env python3
"""Create a deterministic, wholly synthetic PP XML portfolio for documentation."""
from datetime import date, timedelta
from pathlib import Path
import math
import uuid
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
DESTINATION = ROOT / '.local/screenshots/Cockpit-Demo.xml'


def child(parent, tag, value=None, **attributes):
    node = ET.SubElement(parent, tag, {key: str(value) for key, value in attributes.items()})
    if value is not None:
        node.text = str(value)
    return node


def identifier(label):
    return str(uuid.uuid5(uuid.NAMESPACE_URL, 'cockpit-documentation/' + label))


def main():
    if DESTINATION.exists():
        raise SystemExit('Demo XML already exists. Choose a fresh screenshot directory before regenerating.')
    # Reuse the public format skeleton, never local portfolio data.
    root = ET.parse(ROOT / 'src/reference/synthetic.xml').getroot()
    for name in ('securities', 'accounts', 'portfolios', 'watchlists', 'taxonomies', 'plans', 'dashboards'):
        root.find(name).clear()
    specifications = [('Global Equity Fund', 100, 60), ('European Equity Fund', 80, 40), ('Bond Fund', 50, 70)]
    start, end = date(2024, 1, 1), date(2026, 11, 6)
    for index, (name, initial, shares) in enumerate(specifications, 1):
        security = child(root.find('securities'), 'security')
        child(security, 'uuid', identifier(name)); child(security, 'name', name)
        child(security, 'currencyCode', 'EUR'); child(security, 'feed', 'MANUAL')
        prices = child(security, 'prices')
        for offset in range((end - start).days + 1):
            # Fixed illustrative prices, unrelated to actual market data.
            if (start + timedelta(days=offset)).weekday() >= 5:
                continue
            drift = offset * (9000 if index < 3 else 1600)
            wave = round(math.sin(offset / 41 + index) * (1000000 if index < 3 else 180000))
            scaled = initial * 1000000 + drift + wave
            child(prices, 'price', t=str(start + timedelta(days=offset)), v=scaled * 100)
    account = child(root.find('accounts'), 'account')
    child(account, 'uuid', identifier('cash')); child(account, 'name', 'Cash Account'); child(account, 'currencyCode', 'EUR')
    cash = child(account, 'transactions')
    portfolio = child(root.find('portfolios'), 'portfolio')
    child(portfolio, 'uuid', identifier('portfolio')); child(portfolio, 'name', 'Demo Portfolio')
    child(portfolio, 'referenceAccount', reference='/client/accounts/account')
    holdings = child(portfolio, 'transactions')

    def transaction(parent, kind, day, amount, security=None, shares=None, label=''):
        tag = 'account-transaction' if parent is cash else 'portfolio-transaction'
        row = child(parent, tag)
        child(row, 'uuid', identifier(tag + kind + day + str(security) + label))
        child(row, 'date', day + 'T10:00'); child(row, 'currencyCode', 'EUR')
        child(row, 'amount', amount); child(row, 'type', kind)
        if security is not None:
            child(row, 'security', reference=f'/client/securities/security[{security}]')
        if shares is not None:
            child(row, 'shares', shares * 100000000)

    transaction(cash, 'DEPOSIT', '2024-01-01', 2500000)
    for index, (_, initial, shares) in enumerate(specifications, 1):
        for target in (cash, holdings):
            transaction(target, 'BUY', '2024-01-02', initial * shares * 100, index, shares)
        for year in (2024, 2025, 2026):
            for month in (3, 6, 9):
                transaction(cash, 'DIVIDENDS', f'{year}-{month:02}-15', 2400 + index * 850 + (year - 2024) * 180, index, shares)
    transaction(cash, 'FEES', '2026-06-01', 1200)
    taxonomy = child(root.find('taxonomies'), 'taxonomy')
    child(taxonomy, 'id', identifier('taxonomy')); child(taxonomy, 'name', 'Asset Classes')
    top = child(taxonomy, 'root'); child(top, 'id', identifier('root')); child(top, 'name', 'Portfolio'); child(top, 'weight', 10000)
    classes = child(top, 'children')
    for index, (name, weight, color) in enumerate([('Global Equities', 4500, '#2364AA'), ('European Equities', 2500, '#3DA5A0'), ('Bonds', 2000, '#E9A23B'), ('Cash', 1000, '#8C91A0')], 1):
        row = child(classes, 'classification'); child(row, 'id', identifier(name)); child(row, 'name', name)
        child(row, 'weight', weight); child(row, 'color', color)
        assignment = child(child(row, 'assignments'), 'assignment'); child(assignment, 'weight', 10000)
        reference = f'/client/securities/security[{index}]' if index < 4 else '/client/accounts/account'
        child(assignment, 'investmentVehicle', reference=reference)
    dashboard = child(root.find('dashboards'), 'dashboard', name='Portfolio at a Glance')
    child(dashboard, 'id', identifier('dashboard')); child(dashboard, 'configuration')
    columns = child(dashboard, 'columns')
    for widgets in ([('TOTAL_SUM', 'Total Assets'), ('TTWROR', 'Time-Weighted Return'), ('HEATMAP', 'Monthly Returns'), ('EARNINGS_PER_MONTH_CHART', 'Monthly Income')],):
        column = child(columns, 'column'); child(column, 'weight', 1); elements = child(column, 'widgets')
        for kind, label in widgets:
            widget = child(elements, 'widget', type=kind); child(widget, 'label', label); child(widget, 'configuration')
    DESTINATION.parent.mkdir(parents=True, exist_ok=True)
    ET.indent(root, space='  ')
    ET.ElementTree(root).write(DESTINATION, encoding='utf-8', xml_declaration=True)
    print('Synthetic screenshot portfolio: ' + str(DESTINATION.relative_to(ROOT)))


if __name__ == '__main__':
    main()
