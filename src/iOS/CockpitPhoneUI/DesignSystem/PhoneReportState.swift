import AppCharts
import AppContracts
import AppPresentation
import PaymentsState
import PortfolioCore
import SwiftUI
import UniformTypeIdentifiers

struct PhoneReportState: View {
  @EnvironmentObject private var model: PhoneModel
  var body: some View {
    if model.reporting {
      ProgressView(L10n.text("Calculating…")).frame(maxWidth: .infinity).padding(28)
    } else if let message = model.reportError {
      PhoneMessages(title: L10n.text("Report unavailable"), messages: [message], symbol: "exclamationmark.circle")
    } else {
      PhoneEmpty(title: L10n.text("No report available"), symbol: "chart.bar")
    }
  }
}
