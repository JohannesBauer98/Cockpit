import AppInterface
import AppPresentation
import DesktopPortfolioControls
import PortfolioCore

extension AnalysisKey {
  @MainActor package init(_ model: FeatureModel, selection: String = "") {
    self.init(model, options: model.options, scope: model.reportScopeSelection, selection: selection)
  }
}

extension ReportAnalysisRequest {
  @MainActor package init(_ model: FeatureModel, options: OverviewOptions? = nil) {
    self.init(
      document: model.document, scope: model.reportScopeSelection, options: options ?? model.options
    )
  }
}
