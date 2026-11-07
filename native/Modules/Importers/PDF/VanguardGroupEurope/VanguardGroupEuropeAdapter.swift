import ImportKit

public struct VanguardGroupEuropeAdapter: PDFAdapter {
  public static let id = "vanguardgroupeurope"
  public static let priority = 780
  public static func matches(_ raw: String) -> Bool { isVanguardGroupEuropeDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseVanguardGroupEuropePDF(raw, context: context)
  }
}
