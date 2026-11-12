# ImportKit

Own side-effect-free import contexts, previews, batch models, reconciliation metadata, decimal parsing and PDF normalization. Depend only on PortfolioCore and Foundation. Keep existing decimal rules and persisted metadata unchanged. Maintain coverage for IO results and PDF dispatch goldens. Manual verification is available with `PP_CHECK_MODULES=io python3 tools/check-native.py` and the shared platform gate; run only the scope explicitly requested by the user.
