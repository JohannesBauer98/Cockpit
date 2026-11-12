import ImportKit

public struct PaymentStatementsAdapter: PDFAdapter {
  public static let id = "paymentstatements"
  public static let priority = 960
  public static func matches(_ raw: String) -> Bool { PaymentStatementBank.identify(raw) != nil }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    guard let bank = PaymentStatementBank.identify(raw) else {
      var preview = ImportPreview(source: id)
      preview.errors = ["The document does not match this PDF adapter."]
      return preview
    }
    return parsePaymentStatementPDF(raw, bank: bank, context: context)
  }
}
