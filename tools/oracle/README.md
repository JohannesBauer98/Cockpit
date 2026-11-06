# Portfolio Performance reference tools

The Python runners compile small Java harnesses against the original Portfolio Performance 0.90.0 program. Each runner exercises an original calculation, parser, or provider and emits a reference result for the Swift checks. The pinned source revision is `789cbb149c2d891d9c353dbac467a15f91e5890b`.

The runners use the installed app's plug-in JARs, its Java 21 runtime, and the checksum-pinned ECJ 3.39.0 compiler. The default plug-in directory is `/Applications/PortfolioPerformance.app/Contents/Eclipse/plugins`. Place the compiler at `.local/oracle/ecj-3.39.0.jar`. For environment overrides, see the runner you are using.

`run.py` reads portfolio XML. `run-pdf.py` invokes a bank parser on statement text. The feature-specific runners cover CSV, charts, plans, quotes, and other independently checked behavior. Local HTTP fixtures under `http-fixture/` and `yahoo-http-fixture/` let the original providers run against controlled responses.

Keep new reports local until the fixture, provenance, and scope are reviewed. Use the [reference directory](../../reference/README.md) to find tracked comparisons.
