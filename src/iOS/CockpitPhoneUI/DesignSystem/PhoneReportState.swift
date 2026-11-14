import AppCharts
import AppContracts
import AppPresentation
import PaymentsState
import PortfolioCore
import SwiftUI
import UniformTypeIdentifiers

struct PhoneReportState: View {
  @EnvironmentObject private var model: PhoneModel
  var entirePortfolio = false
  var body: some View {
    if model.reporting {
      ProgressView(L10n.text("Calculating…")).frame(maxWidth: .infinity).padding(28)
    } else if let message = entirePortfolio ? model.homeReportError : model.reportError {
      PhoneMessages(title: L10n.text("Report unavailable"), messages: [message], symbol: "exclamationmark.circle")
    } else {
      PhoneEmpty(title: L10n.text("No report available"), symbol: "chart.bar")
    }
  }
}

/// A fixed set of row slots, with no financial values or visible loading caption.
struct PhoneLoadingRows: View {
  let count: Int
  var rowHeight: CGFloat = 44

  var body: some View {
    VStack(spacing: 0) {
      ForEach(0..<count, id: \.self) { row in
        if row > 0 { Divider() }
        HStack {
          LoadingBar(width: 132)
          Spacer()
          LoadingBar(width: 68)
        }.padding(.horizontal, 13).frame(height: rowHeight)
      }
    }.accessibilityHidden(true)
  }
}
