import ImportKit

public struct LibertyVorsorgeAdapter: PDFAdapter {
  public static let id = "libertyvorsorge"
  public static let priority = 890
  public static func matches(_ raw: String) -> Bool { isLibertyVorsorgeDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseLibertyVorsorgePDF(raw, context: context)
  }
}
