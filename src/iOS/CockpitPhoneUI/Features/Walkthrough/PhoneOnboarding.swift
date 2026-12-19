import AppContracts
import SwiftUI

extension WalkthroughStep {
  func phoneRoute(ready: Bool) -> PhoneRoute {
    switch self {
    case .welcome, .finish: ready ? .home : .documents
    case .file: .documents
    case .overview: .home
    case .imports: .section(.transfer)
    case .analysis: .section(.allocation)
    }
  }

  fileprivate var phoneTitle: String {
    switch self {
    case .welcome: L10n.text("Explore Cockpit")
    case .file: L10n.text("Choose a portfolio")
    case .overview: L10n.text("Explore the chart")
    case .imports: L10n.text("Review your import")
    case .analysis: L10n.text("Explore your allocation")
    case .finish: L10n.text("Keep amounts private")
    }
  }
}

private struct PhoneTourKey: EnvironmentKey {
  static let defaultValue: WalkthroughStep? = nil
}

extension EnvironmentValues {
  var phoneTour: WalkthroughStep? {
    get { self[PhoneTourKey.self] }
    set { self[PhoneTourKey.self] = newValue }
  }
}

struct PhoneTourAnchor: PreferenceKey {
  static var defaultValue: Anchor<CGRect>? { nil }
  static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
    value = nextValue() ?? value
  }
}

private struct PhoneTourHighlight: ViewModifier {
  @Environment(\.phoneTour) private var step
  @Environment(\.colorScheme) private var scheme
  let target: WalkthroughStep?

  func body(content: Content) -> some View {
    content.overlay {
      if let target, step == target {
        RoundedRectangle(cornerRadius: 16)
          .stroke(PhoneTheme.accent(scheme), lineWidth: 2)
          .padding(-2)
          .allowsHitTesting(false)
          .accessibilityHidden(true)
          .anchorPreference(key: PhoneTourAnchor.self, value: .bounds) { $0 }
      }
    }
  }
}

extension View {
  func phoneTourTarget(_ step: WalkthroughStep?) -> some View {
    modifier(PhoneTourHighlight(target: step))
  }
}

struct PhoneOnboarding: View {
  @EnvironmentObject private var model: PhoneModel
  @Environment(\.colorScheme) private var scheme
  @AccessibilityFocusState private var headingFocused: Bool
  @State private var height: CGFloat = 0
  let step: WalkthroughStep
  let anchor: Anchor<CGRect>?
  let move: (WalkthroughStep) -> Void
  let close: () -> Void

  var body: some View {
    GeometryReader { proxy in
      let target = anchor.map { proxy[$0] }
      let available = max(0, proxy.size.height - 24)
      let limit = min(available, max(210, available * 0.6))
      let bottom = max(0, available - height)
      let below = target.map { $0.maxY + 6 }
      let above = (target?.minY ?? 0) - height - 30
      let top = below.map { y in
        if y < 0 { return bottom }
        if y <= bottom { return y }
        if above >= 0 { return min(bottom, above) }
        return bottom
      } ?? bottom / 2
      ViewThatFits(in: .vertical) {
        card.fixedSize(horizontal: false, vertical: true)
        ScrollView { card }.scrollBounceBehavior(.basedOnSize)
      }
      .frame(maxWidth: 340, maxHeight: limit, alignment: .top)
      .fixedSize(horizontal: false, vertical: true)
      .background(PhoneTheme.surface(scheme), in: RoundedRectangle(cornerRadius: 20))
      .background {
        if let below, top == below {
          Rectangle().fill(PhoneTheme.surface(scheme)).frame(width: 14, height: 14)
            .rotationEffect(.degrees(45)).frame(maxHeight: .infinity, alignment: .top).offset(y: -7)
        }
      }
      .shadow(color: .black.opacity(0.18), radius: 12, y: 4)
      .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
      .padding(.horizontal, 22)
      .frame(maxWidth: .infinity)
      .offset(y: top + 12)
    }
    .onAppear { headingFocused = true }
  }

  private var card: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack {
        Text(step.progressLabel).font(.footnote.weight(.semibold))
          .foregroundStyle(PhoneTheme.accent(scheme)).accessibilityIdentifier("phone.tour.progress")
          .accessibilityFocused($headingFocused)
        Spacer()
        Button(action: close) {
          Image(systemName: "xmark").font(.subheadline.weight(.semibold))
            .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .accessibilityLabel(L10n.text("Skip tour")).accessibilityIdentifier("phone.tour.skip")
      }.padding(.trailing, -10)
      Text(step.phoneTitle).font(.headline).accessibilityAddTraits(.isHeader)
      Text(message).font(.subheadline).foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
      ViewThatFits(in: .horizontal) {
        HStack { actions }
        VStack { actions }
      }.padding(.top, 6)
    }
    .buttonStyle(.plain)
    .padding(.horizontal, 18).padding(.bottom, 14).padding(.top, 4)
  }

  @ViewBuilder private var actions: some View {
    Button(step == .welcome ? L10n.text("Skip tour") : L10n.text("Back")) {
      if step == .welcome { close() }
      else { move(WalkthroughStep.allCases[step.index - 1]) }
    }
    .font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 44)
    .accessibilityIdentifier("phone.tour.previous")
    PhoneAction(title: step == .welcome ? L10n.text("Start tour")
      : step == .finish ? L10n.text("Finish tour") : L10n.text("Next"),
      symbol: step == .finish ? "checkmark" : "arrow.right") {
      if step == .finish { close() }
      else { move(WalkthroughStep.allCases[step.index + 1]) }
    }.accessibilityIdentifier("phone.tour.next")
  }

  private var message: String {
    switch step {
    case .welcome: return step.message
    case .file: return model.isReady
      ? L10n.text("Create a portfolio, open a file or continue with this portfolio.")
      : step.emptyMessage
    case .overview: return model.homeOverview?.timeline.isEmpty == false
      ? L10n.text("Drag across the chart to see past values.") : step.emptyMessage
    case .imports: return model.isReady
      ? L10n.text("Choose a format to review your data before importing.") : step.emptyMessage
    case .analysis: return model.isReady
      ? L10n.text("Switch between market values and your own classifications.") : step.emptyMessage
    case .finish: return model.isReady
      ? L10n.text("Use the eye button to hide amounts. You can replay this guide from Settings.")
      : L10n.text("Once you open a portfolio, tap the eye to hide amounts.")
    }
  }
}
