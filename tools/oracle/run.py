#!/usr/bin/env python3
"""Run the independent, original pinned Portfolio Performance Java core."""
import upstream
from pathlib import Path
import datetime
import hashlib
import json
import os
import re
import subprocess
import sys

root = Path(__file__).resolve().parents[2]
plugins = upstream.PLUGINS
java_home = upstream.JAVA_HOME
compiler = upstream.COMPILER
core = plugins / upstream.PIN["jars"]['name.abuchen.portfolio']["file"]
sha256 = lambda path: hashlib.sha256(path.read_bytes()).hexdigest()
expected = upstream.COMPILER_SHA
expected_core = upstream.PIN["jars"]['name.abuchen.portfolio']["sha256"]
args = sys.argv[1:]
if not args or any(not re.fullmatch(r"\d{4}-\d{2}-\d{2}", value) for value in args[1:3]):
    sys.exit("Usage: python3 tools/oracle/run.py <XML> [end date] [start date] [ECB XML]")
source = Path(args[0]).resolve()
end = args[1] if len(args) > 1 else datetime.date.today().isoformat()
if not compiler.exists() or sha256(compiler) != expected:
    sys.exit("The pinned ECJ 3.39.0 compiler is missing or has a different SHA-256 checksum.")
if not core.is_file() or sha256(core) != expected_core:
    sys.exit("The installed PP 0.90.0 core JAR has a different checksum from the pinned reference.")
classpath = os.pathsep.join(map(str, [core] + sorted(path for path in plugins.glob("*.jar") if not path.name.startswith("name.abuchen.portfolio_"))))
classes = root / ".local/oracle/classes"
classes.mkdir(parents=True, exist_ok=True)
java = str(upstream.JAVA)
subprocess.run([java, "-jar", str(compiler), "-21", "-cp", classpath, "-d", str(classes), str(root / "tools/oracle/PortfolioOracle.java")], check=True, capture_output=True, text=True)
parameters = [str(source), end] + ([args[2]] if len(args) > 2 else []) + ([str(Path(args[3]).resolve())] if len(args) > 3 else [])
result = json.loads(subprocess.check_output([java, "-cp", os.pathsep.join([str(classes), classpath]), "PortfolioOracle"] + parameters, text=True))
result["provenance"] = {"engine": "Portfolio Performance", "version": upstream.VERSION, "sourceCommit": upstream.COMMIT, "coreJarSha256": expected_core, "inputSha256": sha256(source), "harnessSha256": sha256(root / "tools/oracle/PortfolioOracle.java"), "compilerSha256": expected, "executedAt": datetime.datetime.now(datetime.timezone.utc).isoformat()}
result["provenance"]["options"] = {"date": end, "startExclusive": args[2] if len(args) > 2 else None, "trades": os.environ.get("PP_ORACLE_TRADES") == "1", "fifoLots": os.environ.get("PP_ORACLE_FIFO_LOTS") == "1", "depotGains": os.environ.get("PP_ORACLE_DEPOT_GAINS") == "1", "lotCurrencies": os.environ.get("PP_ORACLE_LOT_CURRENCIES"), "rebalance": os.environ.get("PP_ORACLE_REBALANCE") == "1", "rebalanceMulti": os.environ.get("PP_ORACLE_REBALANCE_MULTI"), "rebalanceExcludeStock": os.environ.get("PP_ORACLE_REBALANCE_EXCLUDE_STOCK") == "1", "rebalanceExcludeParent": os.environ.get("PP_ORACLE_REBALANCE_EXCLUDE_PARENT") == "1", "rebalanceRounding": os.environ.get("PP_ORACLE_REBALANCE_ROUNDING") == "1", "rebalanceParent": os.environ.get("PP_ORACLE_REBALANCE_PARENT") == "1", "rebalanceOverlap": os.environ.get("PP_ORACLE_REBALANCE_OVERLAP") == "1", "rebalanceInexact": os.environ.get("PP_ORACLE_REBALANCE_INEXACT") == "1", "rebalanceWeight": os.environ.get("PP_ORACLE_REBALANCE_WEIGHT"), "hashPerturb": os.environ.get("PP_ORACLE_HASH_PERTURB"), "splitPrecision": os.environ.get("PP_ORACLE_SPLIT_PRECISION") == "1", "planPrecision": os.environ.get("PP_ORACLE_PLAN_PRECISION") == "1", "quoteQuality": os.environ.get("PP_ORACLE_QUOTE_QUALITY") == "1", "svd": os.environ.get("PP_ORACLE_SVD") == "1", "linearRebalancing": os.environ.get("PP_ORACLE_LINEAR_REBALANCE") == "1", "events": os.environ.get("PP_ORACLE_EVENTS") == "1", "interest": os.environ.get("PP_ORACLE_INTEREST") == "1", "interestLong": os.environ.get("PP_ORACLE_INTEREST_LONG") == "1", "payments": os.environ.get("PP_ORACLE_PAYMENTS") == "1", "eonia": os.environ.get("PP_ORACLE_EONIA") == "1", "irrCases": os.environ.get("PP_ORACLE_IRR") == "1", "weights": os.environ.get("PP_ORACLE_WEIGHTS"), "portfolio": os.environ.get("PP_ORACLE_PORTFOLIO"), "account": os.environ.get("PP_ORACLE_ACCOUNT"), "portfolios": os.environ.get("PP_ORACLE_PORTFOLIOS"), "accounts": os.environ.get("PP_ORACLE_ACCOUNTS"), "generatePlans": os.environ.get("PP_ORACLE_GENERATE") == "1"}
if len(args) > 3:
    result["provenance"]["ratesSha256"] = sha256(Path(args[3]))
print(json.dumps(result, indent=2))
