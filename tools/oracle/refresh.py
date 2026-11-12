#!/usr/bin/env python3
"""Regenerate public oracle reports into an artifact; never overwrite tracked evidence.

Historical provenance supplies inputs/options, not commands. Only the static
runner table below can execute. Unknown recipes and changed dry-run values stop
the pipeline and remain visible in diff.json; they never become fresh evidence.
"""
import argparse
from collections import defaultdict
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys

import upstream

ROOT = upstream.ROOT
SIMPLE = {
    "cross-currency": "run-cross-currency.py", "cash-interest-fee": "run-cash-interest-fee.py",
    "plan-preview-schedule": "run-plan-next.py", "plan-preview-calendar": "run-plan-calendar.py",
    "dashboard-client-series": "run-dashboard-client-series.py",
    "dashboard-opening-series": "run-dashboard-opening-series.py",
    "dashboard-monthly-heatmap": "run-dashboard-monthly-heatmap.py",
    "dashboard-yearly-heatmap": "run-dashboard-yearly-heatmap.py",
    "chart-profile-style": "run-chart-profile-style.py", "asset-visibility": "run-asset-visibility.py",
    "json-values": "run-json-values.py", "json-unicode": "run-json-unicode.py",
    "json-filter-engine": "run-json-filters.py", "json-filter-provider": "run-json-filter-provider.py",
    "json-filter-edges": "run-json-filter-edges.py", "variable-urls": "run-variable-urls.py",
}
INPUT = {
    "chart-profiles": "run-chart-profiles.py", "chart-profiles-native": "run-chart-profiles.py",
    "yahoo-search-aggregation": "run-yahoo-search.py", "finnhub-quandl-fixtures": "run-provider-responses.py",
    "generic-download-fixtures": "run-generic-download.py", "additional-search-fixtures": "run-search-providers.py",
    "csv-position": "run-csv-position.py", "csv-security": "run-csv-security.py",
    "csv-transfer-fixtures": "run-csv-transfers.py",
}
QUOTE = {"amfi-nav-fixture":"AMFI", "ecb-sdmx-index":"ECB", "ecb-sdmx-monthly":"ECB",
         "ecb-sdmx-overnight":"ECB", "eurostat-string-boundaries":"EUROSTAT", "eurostat-float-boundaries":"EUROSTAT",
         "coingecko-dates":"COINGECKO", "quote-merge":"SECURITY_MERGE", "latest-quotes":"SECURITY_LATEST",
         "latest-quotes-edited":"LATEST_XML", "latest-provider-fixtures":"PROVIDER_LATEST",
         "security-search-fixtures":"SECURITY_SEARCH", "retired-provider":"RETIRED_PROVIDER"}


def semantic(value):
    """Exclude provenance/time-of-execution metadata, preserving financial values."""
    if isinstance(value, dict):
        return {k: semantic(v) for k, v in value.items() if k not in {"provenance", "checkedAt"}}
    if isinstance(value, list):
        return [semantic(v) for v in value]
    return value


def differences(before, after, path=""):
    if type(before) is not type(after):
        return [{"path": path, "before": before, "after": after}]
    if isinstance(before, dict):
        result = []
        for key in sorted(before.keys() | after.keys()):
            target = f"{path}/{key}"
            if key not in before or key not in after:
                result.append({"path": target, "before": before.get(key), "after": after.get(key)})
            else:
                result.extend(differences(before[key], after[key], target))
        return result
    if isinstance(before, list) and len(before) == len(after):
        return [change for index, (a, b) in enumerate(zip(before, after)) for change in differences(a, b, f"{path}/{index}")]
    return [] if before == after else [{"path": path, "before": before, "after": after}]


class Refresh:
    def __init__(self):
        self.by_hash = defaultdict(list)
        tracked = subprocess.check_output(["git", "ls-files", "-z", "src/reference"], cwd=ROOT).decode().split("\0")
        for name in filter(None, tracked):
            path = ROOT / name
            if path.is_file() and ".pp-" not in path.name:
                self.by_hash[hashlib.sha256(path.read_bytes()).hexdigest()].append(path)
        self.cache = {}

    def fixture(self, digest):
        paths = self.by_hash.get(digest, [])
        if not paths:
            raise ValueError(f"No tracked public fixture with SHA-256 {digest}")
        return paths[0]

    def run(self, runner, arguments=(), environment=None):
        if not re.fullmatch(r"run(?:-[a-z-]+)?\.py", runner) or not (ROOT / "tools/oracle" / runner).is_file():
            raise ValueError("Runner is not allowlisted")
        env = {k:v for k,v in os.environ.items() if not k.startswith("PP_ORACLE_") and not k.startswith("PP_PDF_SECURITY_")}
        env.update(environment or {})
        key = (runner, tuple(map(str, arguments)), tuple(sorted((environment or {}).items())))
        if key not in self.cache:
            result = subprocess.run([sys.executable, str(ROOT / "tools/oracle" / runner), *map(str, arguments)],
                                    cwd=ROOT, env=env, capture_output=True, text=True, timeout=240)
            if result.returncode:
                diagnostic = result.stderr or result.stdout
                # Python's CalledProcessError can print a megabyte-long classpath;
                # preserve the actual compiler/Java error instead.
                lines = [line for line in diagnostic.splitlines() if len(line) < 1000]
                raise RuntimeError(f"{runner}: " + "\n".join(lines[:20] + lines[-10:]))
            self.cache[key] = json.loads(result.stdout)
        return self.cache[key]

    def report(self, value, stem):
        if isinstance(value, list):
            pairs = [self.report(item, stem) for item in value]
            return [x[0] for x in pairs], sum(x[1] for x in pairs)
        if not isinstance(value, dict):
            return value, 0
        p = value.get("provenance", {})
        if p and "cases" in value and "bank" in value:
            fixtures = p.get("fixtures", [])
            if not fixtures:
                raise ValueError("PDF report lacks fixture hashes")
            arguments = [value["bank"]]
            if len(value["cases"]) == 1 and len(fixtures) > 1:
                arguments.append("--combine")
            arguments += [self.fixture(x["sha256"]) for x in fixtures]
            existing = p.get("existingSecurity", {})
            env = {"PP_PDF_SECURITY_"+key.upper():str(v) for key,v in existing.items() if v is not None}
            return self.run("run-pdf.py", arguments, env), 1
        if p and "date" in value and "baseCurrency" in value and p.get("inputSha256"):
            options = p.get("options", {})
            arguments = [self.fixture(p["inputSha256"]), options.get("date", value["date"])]
            start = options.get("startExclusive") or value.get("performance", {}).get("startExclusive")
            if start or p.get("ratesSha256"):
                if not start:
                    raise ValueError("FX core report lacks an explicit start date")
                arguments.append(start)
            if p.get("ratesSha256"):
                arguments.append(self.fixture(p["ratesSha256"]))
            env = {}
            for key, v in options.items():
                if key in {"date", "startExclusive"} or v is None or v is False:
                    continue
                name = re.sub(r"(?<!^)(?=[A-Z])", "_", key).upper()
                name = {"GENERATE_PLANS":"GENERATE", "FIFO_LOTS":"FIFO_LOTS", "LINEAR_REBALANCING":"LINEAR_REBALANCE", "IRR_CASES":"IRR"}.get(name, name)
                env["PP_ORACLE_"+name] = "1" if v is True else str(v)
            if not options:
                for key in ("payments", "interest", "trades", "rebalance", "eonia"):
                    if key in value:
                        env["PP_ORACLE_"+key.upper()] = "1"
            return self.run("run.py", arguments, env), 1
        if p:
            if stem in SIMPLE:
                return self.run(SIMPLE[stem]), 1
            digest = p.get("inputSha256") or p.get("fixtureSha256")
            if stem in INPUT:
                return self.run(INPUT[stem], [self.fixture(digest)]), 1
            if stem.startswith("csv-"):
                return self.run("run-csv.py", [self.fixture(digest)]), 1
            if stem in QUOTE:
                return self.run("run-quotes.py", [self.fixture(digest), "--provider", QUOTE[stem]]), 1
            if digest and ("network" in value or value.get("provider") == "EUROSTAT"):
                return self.run("run-quotes.py", [self.fixture(digest), "--provider", "PROVIDER_LATEST"]), 1
            if stem.startswith("dividend-"):
                arguments = [self.fixture(p["fixtureSha256"])]
                if p.get("xmlInputSha256"):
                    arguments += [self.fixture(p["xmlInputSha256"]), self.fixture(p["xmlOutputSha256"])]
                return self.run("run-dividends.py", arguments), 1
            if stem == "delivery-reversal":
                return self.run("run-investment-delivery.py", ["delivery"]), 1
            if stem == "dashboard-investment-heatmap":
                return self.run("run-investment-delivery.py", ["heatmap"]), 1
            if stem == "dashboard-series-selection":
                return self.run("run-dashboard-selection.py", [self.fixture(p["xmlSha256"])]), 1
            raise ValueError(f"No public regeneration recipe for {stem}")
        result, total = {}, 0
        for key, item in value.items():
            result[key], count = self.report(item, stem)
            total += count
        return result, total


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--dry-run", action="store_true")
    parser.add_argument("--only", nargs="*", help="Explicit public report stems for focused verification")
    args = parser.parse_args()
    upstream.verify_toolchain()
    refresher = Refresh()
    args.output.mkdir(parents=True, exist_ok=True)
    baseline = json.loads((ROOT / "tools/oracle/upstream.json").read_text())["version"]
    files = sorted((ROOT / "src/reference/cases").rglob(f"*.pp-{baseline}.json"))
    results = []
    for source in files:
        stem = source.name.split(".pp-")[0]
        if args.only and stem not in args.only:
            continue
        entry = {"source": str(source.relative_to(ROOT)), "sourceSha256": hashlib.sha256(source.read_bytes()).hexdigest()}
        try:
            before = json.loads(source.read_text())
            after, count = refresher.report(before, stem)
            if not count:
                raise ValueError("No executable oracle report in this historical artifact")
            destination = source.relative_to(ROOT).with_name(f"{stem}.pp-{upstream.VERSION}.json")
            target = args.output / destination
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_text(json.dumps(after, indent=2, ensure_ascii=False) + "\n")
            entry.update(destination=str(destination), reports=count, sha256=hashlib.sha256(target.read_bytes()).hexdigest(),
                         changes=differences(semantic(before), semantic(after)))
        except (ValueError, KeyError, OSError, RuntimeError, subprocess.SubprocessError) as error:
            entry["failure"] = str(error)
        results.append(entry)
        print(f'{entry["source"]}: {"FAILED" if "failure" in entry else str(len(entry["changes"]))+" changes"}', flush=True)
    failed = any("failure" in x for x in results)
    changed = any(x.get("changes") for x in results)
    report = {"pin": upstream.PIN, "scope": "tracked public fixtures only", "complete": not failed and not args.only,
              "dryRun": args.dry_run, "results": results}
    (args.output / "diff.json").write_text(json.dumps(report, indent=2, ensure_ascii=False) + "\n")
    (args.output / "upstream.json").write_text(json.dumps(upstream.PIN, indent=2) + "\n")
    if failed or (args.dry_run and changed):
        raise SystemExit("Reference refresh requires review; see diff.json. No pin was changed.")


if __name__ == "__main__":
    main()
