import AppContracts
import DesignSystem
import PortfolioCore

package struct SettingsDraft {
  package var currency: String
  package init(document: PortfolioDocument) { currency = document.baseCurrency }
  @MainActor @discardableResult package func save(in model: any DocumentEditing) -> Bool {
    model.updateDocument("Basiswährung gespeichert", statusMessage: nil) { document in
      document.baseCurrency = try WorkbenchFormat.validatedCurrency(currency)
    }
  }
}
