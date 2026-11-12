import ImportKit

public struct BondoraCapitalAdapter: PDFAdapter {
  public static let id = "bondoracapital"
  public static let priority = 320
  public static func matches(_ raw: String) -> Bool { isBondoraCapitalDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseBondoraCapitalPDF(raw, context: context)
  }
}
