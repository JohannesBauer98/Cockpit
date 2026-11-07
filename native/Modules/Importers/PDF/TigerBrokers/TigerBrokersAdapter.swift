import ImportKit

public struct TigerBrokersAdapter: PDFAdapter {
  public static let id = "tigerbrokers"
  public static let priority = 590
  public static func matches(_ raw: String) -> Bool { isTigerBrokersDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseTigerBrokersPDF(raw, context: context)
  }
}
