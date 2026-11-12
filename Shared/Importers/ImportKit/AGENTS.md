# ImportKit

Own side-effect-free import contexts, previews, batch models, reconciliation metadata, decimal parsing and PDF normalization. Depend only on PortfolioCore and Foundation. Keep existing decimal rules and persisted metadata unchanged. Run `PP_CHECK_MODULES=io python3 tools/check-native.py`; changes to this shared boundary require the full gate. Complete when existing IO results and PDF dispatch goldens are unchanged.
