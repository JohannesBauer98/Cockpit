#!/usr/bin/env python3
"""Execute the original PP parsers for the pinned public native-test corpus.

Development only: requires Python, pinned PP and the checked ECJ JAR.
The native application has no dependency on this toolchain.
"""
import upstream
from pathlib import Path
import json
import subprocess
import sys

root = Path(__file__).resolve().parents[2]
source = root / f'work/pp-{upstream.VERSION}/name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf'
# Earlier adapters used selected trade/income variants. New families use their entire public corpus.
selected_layouts = (
    'scalablecapital', 'baaderbank', 'ingdiba', 'dkb', 'comdirect', 'consorsbank', 'sbroker', 'commerzbank',
)
all_layouts = (
    'traderepublic', 'postbank', 'fintechgroupbank', 'n26bankag', 'deutschebank',
    'dab', 'onvista', 'degiro', 'c24bankgmbh', 'alpaccapital', 'bank11', 'bundesschatz', 'raisinbankag',
    'tradegateag', 'fordmoney', 'openbanksa',
    'volkswagenbank', 'bawagag', 'orangebank', 'relai', 'robinhood',
    'crowdestor', 'ginmon', 'sberbankeuropeag', 'creditmutuelalliancefederale', 'withebankgmbh',
    'suressedirektbank', 'nordaxbankab', 'upvest', 'debituminvestments',
    'bigbank', 'solarisbank', 'modenaestonia', 'audibank', 'ayvensbank', 'medirectbankplc',
    'bank99', 'chase', 'nibcbank', 'fidelityinternational', 'freiburgerkantonalbank', 'norddeutschelandesbank',
    'volksbankwien', 'simpel', 'wealthsimpleInvestmentsInc', 'avivaplc',
    'thurgauerkantonalbank', 'schwab',
    'austriananadibank', 'hargreaveslansdownplc', 'etrade', 'firstradesecuritiesinc', 'kfintech',
    'basellandschaftlichekantonalbank', 'stakeshopptyltd', 'selfwealth', 'ajbellsecuritieslimited', 'computershare',
    'akfbank', 'swisscardaecs', 'estateguru', 'abnamrogroup',
    'barclaysbankirelandplc', 'commsec', 'advanziabank', 'bondoracapital', 'vzvermoegenszentrumag', 'vbankag',
    'dekabank', 'sydbankas', 'dzbankgruppe', 'ebase', 'raiffeisenbankgruppe', 'easybankag', 'jtdirektbank', 'sutorbankgmbh',
    'postfinance', 'quirinbankag', 'erstebank', 'swissquote', 'targobank', 'bison', 'bsdex', 'saxobank',
    'arkeadirectbank', 'direkt1822bank', 'alpian',
    'neonswitzerlandag', 'liechtensteinischelb', 'ubsag', 'zuercherkantonalbank', 'dadatbankenhaus',
    'keytradebank', 'filfondbank', 'fondsdepotbank', 'kbcgroupnv', 'creditsuisseag', 'hypothekarbanklenzburgag',
    'bankslm', 'tigerbrokerspteltd', 'santanderconsumerbank', 'mlpbank',
    'genobroker', 'findependentag', 'morganstanley', 'pictetciegruppesa', 'stgallerkantonalbank',
    'lgtbank', 'oldenburgischelandesbankag', 'unicredit',
    'questradegroup',
    'trading212', 'wirbank',
    'revolutltd', 'limetradingcorp', 'libertyvorsorgeag', 'weberbank', 'merkurprivatbank', 'vdkbanknv',
    'apobank', 'sunrise', 'scorepriorityinc', 'dreibankenedv', 'vanguardgroupeurope', 'schelhammercapitalbankag', 'cetesdirecto',
    'boursedirect', 'umweltbankag',
    'bancobilbaovizcayaargentaria', 'boursobank', 'directasim', 'gladbacherbankag',
    'renaultbankdirekt', 'hellobank',
)
extractor_names = {'n26bankag': 'n26', 'c24bankgmbh': 'c24'}
reports = []
for bank in ('traderepublic', *selected_layouts, *all_layouts[1:]):
    files = sorted(
        path for path in (source / bank).glob('*.txt')
        if bank in all_layouts or path.name.startswith(('Kauf', 'Verkauf', 'Sparplan', 'Dividende'))
    )
    if not files:
        raise SystemExit(f'Fehlendes Tag-0.90.0-Fixture-Verzeichnis: {source / bank}')
    extractor = extractor_names.get(bank, bank)
    result = subprocess.run([sys.executable, str(root / 'tools/oracle/run-pdf.py'), extractor, *map(str, files)], check=True, capture_output=True, text=True)
    report = json.loads(result.stdout)
    report['bank'] = bank
    reports.append(report)
output = root / '.local/oracle/native-pdf-corpus-values.json'
output.parent.mkdir(parents=True, exist_ok=True)
output.write_text(json.dumps(reports, ensure_ascii=False, indent=2) + '\n')
print(f'Generated original values for {sum(len(r["cases"]) for r in reports)} public fixtures in {output}')
