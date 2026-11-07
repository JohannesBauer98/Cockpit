import ImportKit

public struct FidelityInternationalAdapter: PDFAdapter {
  public static let id = "fidelityinternational"
  public static let priority = 150
  public static func matches(_ raw: String) -> Bool { isFidelityInternationalDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseFidelityInternationalPDF(raw, context: context)
  }
}
