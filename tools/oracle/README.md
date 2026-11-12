# Portfolio Performance reference tools

The Python runners compile small Java harnesses against the original the pinned Portfolio Performance release program. Each runner exercises an original calculation, parser, or provider and emits a reference result for the Swift checks. The pinned source revision is `tools/oracle/upstream.json`.

The runners use the installed app's plug-in JARs, its Java 21 runtime, and the checksum-pinned ECJ 3.39.0 compiler. The default plug-in directory is `/Applications/PortfolioPerformance.app/Contents/Eclipse/plugins`. Place the compiler at `.local/oracle/ecj-3.39.0.jar`. For environment overrides, see the runner you are using.

`run.py` reads portfolio XML. `run-pdf.py` invokes a bank parser on statement text. The feature-specific runners cover CSV, charts, plans, quotes, and other independently checked behavior. Local HTTP fixtures under `http-fixture/` and `yahoo-http-fixture/` let the original providers run against controlled responses.

Keep new reports local until the fixture, provenance, and scope are reviewed. Use the [reference directory](../../src/reference/README.md) to find tracked comparisons.

Historical bank-specific Java sources live under `banks/<bank>/`, alongside their specialized runners where available. For the original PP 0.90.0 corpora, run `python3 tools/oracle/banks/degiro/run-degiro-pdf.py` or `python3 tools/oracle/banks/traderepublic-complete/run-oracle.py` from the repository root. These specialized runners retain their recorded version and checksum pins; the general runners use the central current pin. Original notices and historical JSON retain their source-era paths and hashes, with current destinations recorded in `factory/reference-layout.json`.

`regenerate-fixtures.py` resolves the small regression corpus through manifest aliases. Shared Trade Republic inputs come from the complete corpus, while regenerated case and provenance labels retain the legacy names expected by the recorded comparisons. Do not recreate duplicate fixture files to preserve a label.

The [central pin](upstream.json) owns current version/commit/JAR/compiler checksums. Set PP_PLUGINS, JAVA_HOME, PP_ECJ and optionally PP_UPSTREAM_PIN for an isolated Linux or candidate run. `refresh.py --output <local-directory> --dry-run` regenerates tracked public reports and records every difference/failure without modifying tracked files. Unknown recipes or missing inputs stop the refresh. `apply-refresh.py` accepts only a complete artifact and updates manifest aliases/hashes/catalogs with the pin. See [Software factory](../../docs/SOFTWARE_FACTORY.md) for upstream rollout.

Generated calendar rows belong at `.local/oracle/pp-calendar-reference.txt`; `CalendarCheck.swift` reads that path when run from the repository root. `PPCalendarDump.java` regenerates the rows using the pinned original JAR. Temporary probes belong in `work/experiments/<topic>/` and per-run output in `work/runs/<date>-<topic>/`. Keep local historical evidence under `.local/evidence/` and preserve the paths and hashes recorded by the comparisons. See [workspace storage](../../docs/DEVELOPMENT.md#workspace-storage).
