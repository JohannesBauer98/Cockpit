import ImportKit

public struct LegacyBrokersAdapter: PDFAdapter {
  public static let id = "legacybrokers"
  public static let priority = 1160
  public static func matches(_ raw: String) -> Bool { true }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseLegacyBrokerPDF(raw, context: context)
  }
}
