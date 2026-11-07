import ImportKit

public struct BarclaysBankIrelandAdapter: PDFAdapter {
  public static let id = "barclaysbankireland"
  public static let priority = 300
  public static func matches(_ raw: String) -> Bool { isBarclaysBankIrelandDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseBarclaysBankIrelandPDF(raw, context: context)
  }
}
