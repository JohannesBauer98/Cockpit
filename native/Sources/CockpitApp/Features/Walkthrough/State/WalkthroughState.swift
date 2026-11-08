import AppContracts
import Combine
import Foundation

package enum WalkthroughStep: String, CaseIterable, Codable, Identifiable {
  case welcome, file, overview, imports, analysis, finish

  package var id: String { rawValue }
  package var index: Int { Self.allCases.firstIndex(of: self)! }
  package var title: String {
    switch self {
    case .welcome: L10n.text("Welcome to Cockpit")
    case .file: L10n.text("One file. Your whole portfolio.")
    case .overview: L10n.text("See what changed.")
    case .imports: L10n.text("Review before importing.")
    case .analysis: L10n.text("Go beyond the balance.")
    case .finish: L10n.text("Make Cockpit yours.")
    }
  }
  package var message: String {
    switch self {
    case .welcome:
      L10n.text("Understand your portfolio, from your first transaction to your next decision.")
    case .file: L10n.text("Create a local portfolio file, or open one you already have.")
    case .overview:
      L10n.text("Switch between portfolio value and return. Choose a period to explore your performance.")
    case .imports:
      L10n.text("Import PP XML, CSV or supported statement PDFs. Check destinations and duplicates before applying transactions.")
    case .analysis:
      L10n.text("Compare performance, inspect your asset mix and track payments. Build a dashboard for the views you use most.")
    case .finish:
      L10n.text("Create a portfolio file to start fresh, or open an existing Cockpit file.")
    }
  }
  package var symbol: String {
    switch self {
    case .welcome, .overview: "chart.line.uptrend.xyaxis"
    case .file: "doc.text"
    case .imports: "square.and.arrow.down"
    case .analysis: "chart.pie"
    case .finish: "checkmark.circle"
    }
  }
  package var isWorkbench: Bool { [.overview, .imports, .analysis].contains(self) }
  package var progressLabel: String {
    L10n.text("Step %@ of %@", String(index + 1), String(Self.allCases.count))
  }
}

package struct WalkthroughProgress: Codable, Equatable {
  package enum Disposition: String, Codable { case inProgress, finished, skipped, existing }
  package var disposition: Disposition
  package var step: WalkthroughStep
  package init(disposition: Disposition, step: WalkthroughStep = .welcome) {
    self.disposition = disposition
    self.step = step
  }
}

/// Presentation state has no document, store, provider or account access.
@MainActor package final class WalkthroughState: ObservableObject {
  @Published package private(set) var step: WalkthroughStep
  package var didChange: ((WalkthroughStep) -> Void)?

  package init(step: WalkthroughStep = .welcome) { self.step = step }
  package func show(_ step: WalkthroughStep) {
    guard self.step != step else { return }
    self.step = step
    didChange?(step)
  }
  package func next() {
    let steps = WalkthroughStep.allCases
    guard step.index + 1 < steps.count else { return }
    show(steps[step.index + 1])
  }
  package func back() {
    guard step.index > 0 else { return }
    show(WalkthroughStep.allCases[step.index - 1])
  }
}
