import ImportKit

public struct ScorePriorityAdapter: PDFAdapter {
  public static let id = "scorepriority"
  public static let priority = 760
  public static func matches(_ raw: String) -> Bool { isScorePriorityDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseScorePriorityPDF(raw, context: context)
  }
}
