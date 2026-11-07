import ImportKit

public struct DebitumInvestmentsAdapter: PDFAdapter {
  public static let id = "debituminvestments"
  public static let priority = 100
  public static func matches(_ raw: String) -> Bool { isDebitumInvestmentsDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseDebitumInvestmentsPDF(raw, context: context)
  }
}
