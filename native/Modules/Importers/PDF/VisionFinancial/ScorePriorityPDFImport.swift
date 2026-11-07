import ImportKit
func isScorePriorityDocument(_ raw: String) -> Bool {
    VisionFinancialIssuer.scorePriority.identifies(raw)
}

func parseScorePriorityPDF(_ raw: String, context: ImportContext) -> ImportPreview {
    parseVisionFinancialStatement(raw, context: context, issuer: .scorePriority)
}
