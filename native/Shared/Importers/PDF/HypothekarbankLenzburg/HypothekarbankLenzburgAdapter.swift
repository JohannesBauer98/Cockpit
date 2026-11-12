import ImportKit

public struct HypothekarbankLenzburgAdapter: PDFAdapter {
  public static let id = "hypothekarbanklenzburg"
  public static let priority = 570
  public static func matches(_ raw: String) -> Bool { isHypothekarbankLenzburgDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseHypothekarbankLenzburgPDF(raw, context: context)
  }
}
