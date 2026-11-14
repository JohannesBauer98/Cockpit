import AppContracts
import DesktopComponents
import SwiftUI

/// Compact help, attached to existing controls by the layer below.
package struct WalkthroughView: View {
  @ObservedObject var state: WalkthroughState
  let hasOpenDocument: Bool
  var isAtDestination = true
  var onSkip: () -> Void = {}
  var onFinish: () -> Void = {}
  var onNewFile: () -> Void = {}
  var onReveal: () -> Void = {}
  @AccessibilityFocusState private var headingFocused: Bool

  private var welcome: Bool { state.step == .welcome }
  private var tried: Bool { state.triedSteps.contains(state.step) }

  package var body: some View {
    VStack(alignment: .leading, spacing: welcome ? 22 : 16) {
      HStack {
        Label(L10n.text("A quick look around"), systemImage: "sparkle")
          .font(.system(size: 11, weight: .semibold)).tracking(0.3)
          .foregroundStyle(WorkbenchStyle.teal)
        Spacer()
        Button(action: onSkip) {
          Image(systemName: "xmark").font(.system(size: 10, weight: .semibold))
            .foregroundStyle(.secondary).frame(width: 23, height: 23)
            .background(WorkbenchStyle.background, in: Circle())
        }
        .buttonStyle(.plain).keyboardShortcut(.cancelAction)
        .accessibilityLabel(L10n.text("Skip tour"))
        .accessibilityIdentifier("walkthrough-skip")
      }
      if welcome {
        Image(systemName: "chart.line.uptrend.xyaxis")
          .font(.system(size: 31, weight: .medium)).foregroundStyle(WorkbenchStyle.teal)
          .frame(width: 68, height: 68)
          .background(WorkbenchStyle.teal.opacity(0.09), in: RoundedRectangle(cornerRadius: 20))
          .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(WorkbenchStyle.teal.opacity(0.12)))
          .accessibilityHidden(true)
      }
      VStack(alignment: .leading, spacing: 9) {
        Text(state.step.title)
          .font(.system(size: welcome ? 27 : 20, weight: .semibold))
          .tracking(welcome ? -0.5 : -0.25)
          .accessibilityAddTraits(.isHeader).accessibilityFocused($headingFocused)
        Text(state.step == .file && hasOpenDocument
          ? L10n.text("This is your current portfolio. Use the File menu to open another file or make a backup.")
          : hasOpenDocument ? state.step.message : state.step.emptyMessage)
          .font(.system(size: 13)).lineSpacing(3).foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
      }
      if welcome {
        HStack(spacing: 7) {
          Label(L10n.text("About 2 minutes"), systemImage: "clock")
          Text("·").accessibilityHidden(true)
          Text(L10n.text("At your own pace"))
        }.font(.system(size: 11)).foregroundStyle(.secondary)
      } else if tried {
        Label(L10n.text("Tried it"), systemImage: "checkmark.circle.fill")
          .font(.system(size: 11, weight: .medium)).foregroundStyle(WorkbenchStyle.teal)
      } else if !isAtDestination, let section = state.step.section {
        Button(L10n.text("Show %@", section.title), action: onReveal)
          .buttonStyle(.link).font(.system(size: 12))
          .accessibilityIdentifier("walkthrough-reveal")
      } else if !hasOpenDocument && state.step != .file {
        Button(L10n.text("Create your portfolio file …"), action: onNewFile)
          .buttonStyle(.link).font(.system(size: 12))
          .accessibilityIdentifier("walkthrough-new")
      }
      VStack(spacing: 14) {
        if !welcome {
          HStack(spacing: 5) {
            ForEach(WalkthroughStep.allCases) { step in
              Capsule().fill(step.index <= state.step.index
                ? WorkbenchStyle.teal : Color.secondary.opacity(0.14))
                .frame(height: 3)
            }
          }.accessibilityHidden(true)
        }
        HStack(spacing: 10) {
          if welcome {
            Button(L10n.text("Not now"), action: onSkip)
              .buttonStyle(.plain).font(.system(size: 12)).foregroundStyle(.secondary)
          } else {
            Text(state.step.progressLabel).font(.system(size: 11)).foregroundStyle(.secondary)
              .accessibilityIdentifier("walkthrough-progress")
          }
          Spacer(minLength: 4)
          if !welcome {
            Button { state.back() } label: {
              Image(systemName: "chevron.left").font(.system(size: 11, weight: .semibold))
                .frame(width: 22, height: 22)
            }.buttonStyle(.borderless).accessibilityLabel(L10n.text("Back"))
              .accessibilityIdentifier("walkthrough-back")
          }
          Button(action: advance) {
            HStack(spacing: 7) {
              Text(welcome ? L10n.text("Start tour")
                : state.step == .finish ? L10n.text("Let's go") : L10n.text("Next"))
              Image(systemName: state.step == .finish ? "checkmark" : "arrow.right")
                .font(.system(size: 10, weight: .semibold))
            }.font(.system(size: 12, weight: .medium)).padding(.vertical, 3)
          }
          .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
          .accessibilityIdentifier("walkthrough-next")
        }
      }
    }
    .padding(welcome ? 28 : 22)
    .background(WorkbenchStyle.panel, in: RoundedRectangle(cornerRadius: 17))
    .overlay(RoundedRectangle(cornerRadius: 17).strokeBorder(WorkbenchStyle.panelBorder))
    .shadow(color: .black.opacity(0.13), radius: 24, y: 9)
    .tint(WorkbenchStyle.teal)
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("walkthrough")
    .onAppear { headingFocused = true }
    .onChange(of: state.step) { _, _ in headingFocused = true }
  }

  private func advance() {
    if state.step == .finish { onFinish() } else { state.next() }
  }
}

private struct GuideArrow: Shape {
  func path(in rect: CGRect) -> Path {
    Path { path in
      path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
      path.addLine(to: CGPoint(x: rect.midX, y: rect.minY))
      path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
      path.closeSubpath()
    }
  }
}

private struct WalkthroughOverlay: View {
  @ObservedObject var state: WalkthroughState
  let anchors: [String: Anchor<CGRect>]
  let hasOpenDocument: Bool
  let isAtDestination: Bool
  let onSkip: () -> Void
  let onFinish: () -> Void
  let onNewFile: () -> Void
  let onReveal: () -> Void
  @State private var height: CGFloat = 0

  var body: some View {
    GeometryReader { proxy in
      let welcome = state.step == .welcome
      let centered = welcome || state.step == .finish
      let width = min(welcome ? 420.0 : 350.0, proxy.size.width - 40)
      let placement = WalkthroughPlacement.resolve(
        target: anchors[state.step.target].map { proxy[$0] }, viewport: proxy.size,
        card: CGSize(width: width, height: height > 0 ? height : 280), centered: centered)
      if centered {
        Color.black.opacity(0.10).allowsHitTesting(false).accessibilityHidden(true)
      }
      WalkthroughView(
        state: state, hasOpenDocument: hasOpenDocument, isAtDestination: isAtDestination,
        onSkip: onSkip, onFinish: onFinish, onNewFile: onNewFile, onReveal: onReveal)
        .frame(width: width).fixedSize(horizontal: false, vertical: true)
        .background {
          GeometryReader { card in
            Color.clear
              .onAppear { height = card.size.height }
              .onChange(of: card.size.height) { _, value in height = value }
          }
        }
        .offset(x: placement.frame.minX, y: placement.frame.minY)
      if let arrow = placement.arrow, let point = placement.arrowPoint {
        GuideArrow().fill(WorkbenchStyle.panel)
          .frame(width: 17, height: 10)
          .rotationEffect(.degrees(arrow == .top ? 0 : arrow == .bottom ? 180 : arrow == .leading ? -90 : 90))
          .position(point).allowsHitTesting(false).accessibilityHidden(true)
      }
    }
    .animation(.easeInOut(duration: 0.18), value: state.step)
  }
}

private struct WalkthroughGuide: ViewModifier {
  @ObservedObject var state: WalkthroughState
  let isPresented: Bool
  let hasOpenDocument: Bool
  let isAtDestination: Bool
  let onSkip: () -> Void
  let onFinish: () -> Void
  let onNewFile: () -> Void
  let onReveal: () -> Void

  func body(content: Content) -> some View {
    content
      .environment(\.guidanceTarget, isPresented ? state.step.target : nil)
      .environment(\.guidanceInteraction, { [isPresented, state] target in
        if isPresented { state.recordInteraction(target) }
      })
      .overlayPreferenceValue(GuidanceBounds.self) { anchors in
        if isPresented {
          WalkthroughOverlay(state: state, anchors: anchors, hasOpenDocument: hasOpenDocument,
            isAtDestination: isAtDestination, onSkip: onSkip, onFinish: onFinish,
            onNewFile: onNewFile, onReveal: onReveal)
        }
      }
  }
}

extension View {
  package func walkthroughGuide(
    state: WalkthroughState, isPresented: Bool, hasOpenDocument: Bool, isAtDestination: Bool = true,
    onSkip: @escaping () -> Void = {}, onFinish: @escaping () -> Void = {},
    onNewFile: @escaping () -> Void = {}, onReveal: @escaping () -> Void = {}
  ) -> some View {
    modifier(WalkthroughGuide(state: state, isPresented: isPresented, hasOpenDocument: hasOpenDocument,
      isAtDestination: isAtDestination, onSkip: onSkip, onFinish: onFinish,
      onNewFile: onNewFile, onReveal: onReveal))
  }
}
