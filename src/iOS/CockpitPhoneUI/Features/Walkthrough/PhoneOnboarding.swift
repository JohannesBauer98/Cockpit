import AppCharts
import AppContracts
import AppPresentation
import PortfolioCore
import PortfolioMarketData
import SwiftUI

struct PhoneOnboarding: View {
  @EnvironmentObject private var model: PhoneModel
  @Binding var step: WalkthroughStep
  let push: (PhoneRoute) -> Void
  let close: () -> Void
  @AccessibilityFocusState private var headingFocused: Bool

  var body: some View {
    PhoneCard {
      VStack(alignment: .leading, spacing: 14) {
        Label(step.progressLabel, systemImage: step.symbol).font(.caption.weight(.semibold))
          .foregroundStyle(.secondary).accessibilityIdentifier("phone.tour.progress")
        Text(step.title).font(WorkbenchStyle.pageTitleFont).accessibilityAddTraits(.isHeader)
          .accessibilityFocused($headingFocused)
        Text(message).font(.body).foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
      }.padding(18)
    }
    if let section = step.section, model.isReady {
      PhoneAction(title: L10n.text("Show %@", section.phoneTitle), symbol: step.symbol, prominent: false) {
        push(section == .overview ? .home : .section(section))
      }.accessibilityIdentifier("phone.tour.destination")
    } else if step == .file || step.isWorkbench && !model.isReady {
      PhoneAction(title: L10n.text("Portfolios"), symbol: "folder", prominent: false) { push(.documents) }
        .accessibilityIdentifier("phone.tour.destination")
    }
    PhoneAction(title: step == .welcome ? L10n.text("Start tour")
      : step == .finish ? L10n.text("Let's go") : L10n.text("Next"),
      symbol: step == .finish ? "checkmark" : "arrow.right") {
      if step == .finish { close() }
      else { step = WalkthroughStep.allCases[step.index + 1] }
    }.accessibilityIdentifier("phone.tour.next")
    if step != .welcome {
      PhoneAction(title: L10n.text("Previous step"), symbol: "arrow.left", prominent: false) {
        step = WalkthroughStep.allCases[step.index - 1]
      }.accessibilityIdentifier("phone.tour.previous")
    }
    PhoneAction(title: L10n.text("Skip tour"), symbol: "xmark", prominent: false, action: close)
      .accessibilityIdentifier("phone.tour.skip")
      .onAppear { headingFocused = true }
      .onChange(of: step) { headingFocused = true }
  }

  private var message: String {
    if step == .finish {
      return L10n.text("Use the eye button to hide amounts. You can replay this guide from Settings.")
    }
    return model.isReady ? step.message : step.emptyMessage
  }
}
