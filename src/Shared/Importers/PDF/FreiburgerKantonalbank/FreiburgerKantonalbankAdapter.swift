import ImportKit

public struct FreiburgerKantonalbankAdapter: PDFAdapter {
  public static let id = "freiburgerkantonalbank"
  public static let priority = 160
  public static func matches(_ raw: String) -> Bool { isFreiburgerKantonalbankDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseFreiburgerKantonalbankPDF(raw, context: context)
  }
}
