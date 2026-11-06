# Application module instructions

Keep window and process lifecycle in the SwiftUI scene. Place session state and document operations under [Session](Session/README.md), screens under [Views](Views/README.md), and translations under `Resources`. Keep domain calculations in PortfolioCore.

Use English source copy with `L10n.text` and add German translations under `Resources/de.lproj`. Use a context key when two translations share the same English label. Keep `L10n.legacyText` for labels that still come from stored data or legacy format values. Keep privacy-aware rendering on `FinancialValue` and `FinancialContent`. Guard asynchronous writes with the document identity and revision used to start the operation. Check new application behavior through `python3 native/UITests/check.py` and the running app.
