import AnalysisState
import AppContracts
import AppInterface
import DesktopPortfolioControls
import PortfolioCore
import SwiftUI

// Legacy call sites adapt the compatibility model to each control's explicit inputs.
extension ReportScopePicker {
  @MainActor package init(model: FeatureModel) {
    self.init(document: model.document, scope: Binding(
      get: { model.reportScopeSelection }, set: { model.reportScopeSelection = $0 }))
  }
}

extension PeriodPicker {
  @MainActor package init(model: FeatureModel) {
    self.init(settings: model.reportSettings)
  }
}

extension SelectionQuoteUpdateMenu {
  @MainActor package init(model: FeatureModel, securities: [Security], title: String, compact: Bool = false) {
    self.init(securities: securities, title: title, compact: compact, disabled: model.busy || model.quoteUpdating,
      update: model.updateQuotes(securityIds:mode:))
  }
}

extension QuoteUpdateProgress {
  @MainActor package init(model: FeatureModel) {
    self.init(updating: model.quoteUpdating, progress: model.quoteProgress, total: model.quoteTotal,
      cancel: model.cancelQuoteUpdate)
  }
}
