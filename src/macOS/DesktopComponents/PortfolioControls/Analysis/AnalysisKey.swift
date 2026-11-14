import AppContracts
import PortfolioCore

package struct AnalysisKey: Equatable {
  package var options: OverviewOptions
  package var scope: ReportScopeSelection
  package var document: DocumentStamp
  package var count: Int
  package var selection: String

  @MainActor package init(_ reading: any DocumentReading, options: OverviewOptions,
    scope: ReportScopeSelection, selection: String = "")
  {
    self.options = options
    self.scope = scope
    document = DocumentStamp(reading)
    count = reading.document.transactions.count
    self.selection = selection
  }
}
