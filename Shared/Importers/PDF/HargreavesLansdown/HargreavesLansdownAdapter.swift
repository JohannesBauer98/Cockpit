import ImportKit

public struct HargreavesLansdownAdapter: PDFAdapter {
  public static let id = "hargreaveslansdown"
  public static let priority = 240
  public static func matches(_ raw: String) -> Bool { isHargreavesLansdownDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseHargreavesLansdownPDF(raw, context: context)
  }
}
