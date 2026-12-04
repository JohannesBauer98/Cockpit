import AppContracts
import PortfolioCore

package struct SettingsDraft {
  package var currency: String
  package init(document: PortfolioDocument) { currency = document.baseCurrency }
  @MainActor @discardableResult package func save(in model: any DocumentEditing, expected: DocumentStamp) async -> Bool {
    guard expected == DocumentStamp(model) else { return false }
    var updated = model.document
    do { updated.baseCurrency = try WorkbenchFormat.validatedCurrency(currency) }
    catch {
      model.error = error.localizedDescription
      return false
    }
    return await model.saveDocumentInBackground(updated, description: "Basiswährung gespeichert",
      statusMessage: nil, expected: expected)
  }
}
