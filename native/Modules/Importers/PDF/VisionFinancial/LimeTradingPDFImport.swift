import ImportKit
func isLimeTradingDocument(_ raw: String) -> Bool {
    VisionFinancialIssuer.limeTrading.identifies(raw)
}

func parseLimeTradingPDF(_ raw: String, context: ImportContext) -> ImportPreview {
    parseVisionFinancialStatement(raw, context: context, issuer: .limeTrading)
}
