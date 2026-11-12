import AppContracts
import Combine
import Foundation

extension WalkthroughStep {
  package var target: String {
    switch self {
    case .welcome: "navigation"
    case .file: "files"
    case .overview: "period"
    case .imports: "imports"
    case .analysis: "allocation-view"
    case .finish: "privacy"
    }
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
  @Published package private(set) var triedSteps: Set<WalkthroughStep> = []
  package var didChange: ((WalkthroughStep) -> Void)?

  package init(step: WalkthroughStep = .welcome) { self.step = step }
  package func recordInteraction(_ target: String) {
    guard step.target == target else { return }
    triedSteps.insert(step)
  }
  package func restart() {
    triedSteps.removeAll()
    show(.welcome)
  }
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
