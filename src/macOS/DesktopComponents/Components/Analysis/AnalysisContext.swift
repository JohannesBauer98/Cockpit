import DesignSystem
import AppContracts
import AppInterface
import Charts
import Foundation
import PortfolioCore
import SwiftUI

package struct AnalysisKey: Equatable {
  package var options: OverviewOptions
  package var scope: ReportScopeSelection
  package var document: DocumentStamp
  package var count: Int
  package var selection: String

  @MainActor package init(_ model: FeatureModel, selection: String = "") {
    options = model.options
    scope = model.reportScopeSelection
    document = DocumentStamp(model)
    count = model.document.transactions.count
    self.selection = selection
  }
}

extension ReportAnalysisRequest {
  @MainActor package init(_ model: FeatureModel, options: OverviewOptions? = nil) {
    self.init(
      document: model.document, scope: model.reportScopeSelection, options: options ?? model.options
    )
  }
}
