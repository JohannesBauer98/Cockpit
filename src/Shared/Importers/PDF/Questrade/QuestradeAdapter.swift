import ImportKit

public struct QuestradeAdapter: PDFAdapter {
  public static let id = "questrade"
  public static let priority = 700
  public static func matches(_ raw: String) -> Bool { isQuestradeDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseQuestradePDF(raw, context: context)
  }
}
