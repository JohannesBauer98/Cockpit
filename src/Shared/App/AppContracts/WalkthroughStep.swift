package enum WalkthroughStep: String, CaseIterable, Codable, Identifiable, Hashable {
  case welcome, file, overview, imports, analysis, finish

  package var id: String { rawValue }
  package var index: Int { Self.allCases.firstIndex(of: self)! }
  package var title: String {
    switch self {
    case .welcome: L10n.text("Welcome to Cockpit Portfolio", key: "Welcome to Cockpit")
    case .file: L10n.text("One file. Your whole portfolio.")
    case .overview: L10n.text("See what changed.")
    case .imports: L10n.text("Review before importing.")
    case .analysis: L10n.text("Go beyond the balance.")
    case .finish: L10n.text("Make Cockpit Portfolio yours.", key: "Make Cockpit yours.")
    }
  }
  package var message: String {
    switch self {
    case .welcome: L10n.text("Get to know your portfolio in a few simple steps. Try the controls as you go.")
    case .file: L10n.text("Your portfolio lives in one local file. Create one, or open a file you already have.")
    case .overview: L10n.text("See your progress over time. Try another period to explore your own performance.")
    case .imports: L10n.text("Bring your transactions together. Choose a format, then review the preview before importing.")
    case .analysis: L10n.text("Discover how your assets are distributed. Explore market values and your own classifications.")
    case .finish: L10n.text("Your portfolio, your pace. Hide amounts with the eye button and replay this guide from Help.")
    }
  }
  package var emptyMessage: String {
    switch self {
    case .overview: L10n.text("Your performance will appear here after your first transactions. For now, explore the empty overview.")
    case .imports: L10n.text("This is where you bring in your data. Open or create your own file when you are ready.")
    case .analysis: L10n.text("Your asset mix will appear here. No holdings yet? You can still explore the other sections.")
    default: message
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
  package var section: AppSection? {
    switch self {
    case .overview: .overview
    case .imports: .transfer
    case .analysis: .allocation
    default: nil
    }
  }
  package var progressLabel: String {
    L10n.text("Step %@ of %@", String(index + 1), String(Self.allCases.count))
  }
}
