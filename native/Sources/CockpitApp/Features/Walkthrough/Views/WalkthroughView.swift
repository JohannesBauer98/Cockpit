import AppContracts
import DesignSystem
import SwiftUI

/// The shell supplies existing app charts; this feature never imports another feature.
package struct WalkthroughView<Preview: View>: View {
  @ObservedObject private var state: WalkthroughState
  private let preview: (WalkthroughStep) -> Preview
  private let onSkip: () -> Void
  private let onFinish: () -> Void
  private let onNewFile: () -> Void
  private let onOpenFile: () -> Void
  @AccessibilityFocusState private var headingFocused: Bool

  package init(
    state: WalkthroughState,
    onSkip: @escaping () -> Void, onFinish: @escaping () -> Void,
    onNewFile: @escaping () -> Void, onOpenFile: @escaping () -> Void,
    @ViewBuilder preview: @escaping (WalkthroughStep) -> Preview
  ) {
    self.state = state
    self.onSkip = onSkip
    self.onFinish = onFinish
    self.onNewFile = onNewFile
    self.onOpenFile = onOpenFile
    self.preview = preview
  }

  package var body: some View {
    VStack(spacing: 0) {
      ScrollView {
        if state.step.isWorkbench { workbench } else { introduction }
      }
      .defaultScrollAnchor(.top)
      .id(state.step)
      if state.step.isWorkbench { coach }
      Divider()
      navigation
    }
    .background(WorkbenchStyle.background)
    .tint(WorkbenchStyle.accent)
    .environment(\.locale, AppLanguage.current.locale)
    .accessibilityIdentifier("walkthrough")
    .onAppear { headingFocused = true }
    .onChange(of: state.step) { _, _ in headingFocused = true }
    .onExitCommand(perform: onSkip)
    .onMoveCommand { direction in
      if direction == .left { state.back() }
      if direction == .right { advance() }
    }
  }

  private var introduction: some View {
    VStack(spacing: 20) {
      Image(systemName: state.step.symbol)
        .font(.system(size: 36, weight: .medium))
        .foregroundStyle(WorkbenchStyle.teal)
        .frame(width: 76, height: 76)
        .background(WorkbenchStyle.teal.opacity(0.10), in: RoundedRectangle(cornerRadius: 18))
        .accessibilityHidden(true)
      heading
      switch state.step {
      case .welcome:
        Text(L10n.text("Explore with sample data. Your own files stay untouched."))
          .foregroundStyle(.secondary)
        preview(.welcome)
          .frame(height: 235).clipped()
          .allowsHitTesting(false).accessibilityHidden(true)
        Label(L10n.text("About 2½ minutes"), systemImage: "clock")
          .font(.subheadline).foregroundStyle(.secondary)
      case .file:
        fileDiagram
        Text(L10n.text("Already use Portfolio Performance? Import its XML after creating a file."))
          .font(.subheadline).foregroundStyle(.secondary)
      case .finish:
        HStack(spacing: 20) {
          fileAction("New Portfolio File …", "Start with an empty file", "doc.badge.plus", onNewFile)
          fileAction("Open File …", "Continue with a Cockpit file", "folder", onOpenFile)
        }
        Text(L10n.text("To use Portfolio Performance data, create a file first, then import PP XML."))
          .font(.subheadline).foregroundStyle(.secondary)
        Label(
          L10n.text("Hide values with the eye button. Back up your file from the File menu."),
          systemImage: "eye"
        )
        .font(.subheadline).padding(14).frame(maxWidth: .infinity)
        .background(WorkbenchStyle.background, in: RoundedRectangle(cornerRadius: 10))
        Text(L10n.text("Replay this tour from Help.")).font(.caption).foregroundStyle(.secondary)
      default: EmptyView()
      }
    }
    .multilineTextAlignment(.center)
    .padding(30)
    .frame(maxWidth: 880)
    .background(WorkbenchStyle.panel, in: RoundedRectangle(cornerRadius: 18))
    .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(WorkbenchStyle.panelBorder))
    .padding(28)
    .frame(maxWidth: .infinity)
  }

  private var heading: some View {
    VStack(spacing: 10) {
      Text(state.step.title)
        .font(.system(size: state.step.isWorkbench ? 27 : 34, weight: .semibold))
        .accessibilityAddTraits(.isHeader)
        .accessibilityFocused($headingFocused)
      Text(state.step.message)
        .font(.title3).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
  }

  private var fileDiagram: some View {
    VStack(spacing: 16) {
      Label(L10n.text("My Portfolio"), systemImage: "doc.text")
        .font(.title2.weight(.semibold)).foregroundStyle(WorkbenchStyle.teal)
        .padding(20)
      Image(systemName: "arrow.down").foregroundStyle(.tertiary).accessibilityHidden(true)
      HStack(spacing: 24) {
        diagramCard("Accounts", "Cash and transactions", "wallet.bifold")
        diagramCard("Portfolios", "Securities and holdings", "chart.xyaxis.line")
      }
    }.padding(.vertical, 10)
  }

  private func diagramCard(_ title: String, _ caption: String, _ symbol: String) -> some View {
    VStack(spacing: 9) {
      Image(systemName: symbol).font(.title).foregroundStyle(WorkbenchStyle.teal)
        .accessibilityHidden(true)
      Text(L10n.text(title)).font(.headline)
      Text(L10n.text(caption)).font(.subheadline).foregroundStyle(.secondary)
    }
    .frame(maxWidth: .infinity).padding(24)
    .background(WorkbenchStyle.background, in: RoundedRectangle(cornerRadius: 12))
  }

  private func fileAction(
    _ title: String, _ caption: String, _ symbol: String, _ action: @escaping () -> Void
  ) -> some View {
    Button(action: action) {
      VStack(spacing: 12) {
        Image(systemName: symbol).font(.system(size: 34)).foregroundStyle(WorkbenchStyle.teal)
          .accessibilityHidden(true)
        Text(L10n.text(title)).font(.headline)
        Text(L10n.text(caption)).font(.subheadline).foregroundStyle(.secondary)
      }
      .padding(26).frame(maxWidth: .infinity, minHeight: 160)
      .background(WorkbenchStyle.background, in: RoundedRectangle(cornerRadius: 12))
      .contentShape(RoundedRectangle(cornerRadius: 12))
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier(title == "Open File …" ? "walkthrough-open" : "walkthrough-new")
  }

  private var workbench: some View {
    HStack(alignment: .top, spacing: 0) {
      sidebar.frame(width: 200)
      VStack(alignment: .leading, spacing: 18) {
        HStack {
          Text(state.step == .overview ? L10n.text("Overview")
            : state.step == .imports ? L10n.text("Import & Export") : L10n.text("Allocation"))
            .font(.largeTitle.weight(.semibold))
          Spacer()
          Label(L10n.text("Sample portfolio"), systemImage: "square.stack.3d.up")
            .font(.caption.weight(.medium)).foregroundStyle(WorkbenchStyle.teal)
            .padding(.horizontal, 12).padding(.vertical, 7)
            .background(WorkbenchStyle.teal.opacity(0.10), in: Capsule())
        }
        if state.step == .imports {
          WalkthroughImportPreview()
        } else {
          preview(state.step)
            .accessibilityLabel(L10n.text("Read-only sample portfolio"))
        }

      }
      .padding(24)
    }
  }

  // Keep the explanation visible even when the sample content needs scrolling at 1080 × 700.
  private var coach: some View {
    HStack {
      Spacer(minLength: 0)
      VStack(alignment: .leading, spacing: 10) {
        heading
        Text(state.step == .overview
          ? L10n.text("All values shown are sample data.")
          : state.step == .imports
            ? L10n.text("This tour does not import anything.")
            : L10n.text("Start with one view. Explore the rest later."))
          .font(.subheadline).foregroundStyle(.secondary)
      }
      .padding(20).frame(maxWidth: 720, alignment: .leading)
      .background(WorkbenchStyle.panel, in: RoundedRectangle(cornerRadius: 14))
      .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(WorkbenchStyle.teal.opacity(0.35)))
    }
    .padding(.horizontal, 24).padding(.bottom, 16)
  }

  private var sidebar: some View {
    VStack(alignment: .leading, spacing: 5) {
      Label("Cockpit", systemImage: "chart.line.uptrend.xyaxis")
        .font(.headline).foregroundStyle(WorkbenchStyle.teal).padding(.bottom, 14)
      sidebarGroup("Portfolio", [.overview, .securities, .accounts, .groups, .watchlists])
      sidebarGroup("Analysis", [.performance, .allocation, .trades, .payments, .dashboards])
      sidebarGroup("Transactions & Import", [.transactions, .plans, .transfer])
      sidebarGroup("Administration", [.currencies, .settings])
    }
    .padding(14)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .background(.quaternary.opacity(0.45))
    .accessibilityElement(children: .combine)
  }

  private func sidebarGroup(_ title: String, _ sections: [AppSection]) -> some View {
    VStack(alignment: .leading, spacing: 3) {
      Text(L10n.text(title)).font(.caption).foregroundStyle(.secondary).padding(.top, 8)
      ForEach(sections) { section in
        let selected = (state.step == .overview && section == .overview)
          || (state.step == .imports && section == .transfer)
          || (state.step == .analysis && section == .allocation)
        Label(section.title, systemImage: section.icon)
          .font(.subheadline).lineLimit(1).padding(.vertical, 5).padding(.horizontal, 6)
          .frame(maxWidth: .infinity, alignment: .leading)
          .foregroundStyle(selected ? WorkbenchStyle.teal : Color.primary)
          .background(selected ? WorkbenchStyle.teal.opacity(0.13) : .clear,
            in: RoundedRectangle(cornerRadius: 6))
      }
    }
  }

  private var navigation: some View {
    HStack(spacing: 16) {
      if state.step != .finish {
        Button(L10n.text("Skip tour"), action: onSkip)
          .accessibilityIdentifier("walkthrough-skip")
      }
      Button(L10n.text("Back")) { state.back() }
        .disabled(state.step == .welcome)
        .accessibilityIdentifier("walkthrough-back")
      Spacer(minLength: 8)
      HStack(spacing: 8) {
        ForEach(WalkthroughStep.allCases) { step in
          Circle().fill(step == state.step ? WorkbenchStyle.teal : Color.secondary.opacity(0.25))
            .frame(width: 8, height: 8)
        }
      }.accessibilityHidden(true)
      Text(state.step.progressLabel).font(.subheadline).foregroundStyle(.secondary)
        .accessibilityIdentifier("walkthrough-progress")
      Spacer(minLength: 8)
      Button(
        state.step == .welcome ? L10n.text("Start tour")
          : state.step == .finish ? L10n.text("Finish tour") : L10n.text("Next"),
        action: advance
      )
      .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
      .accessibilityIdentifier("walkthrough-next")
    }
    .padding(.horizontal, 28).padding(.vertical, 18)
    .background(WorkbenchStyle.panel)
  }

  private func advance() {
    if state.step == .finish { onFinish() } else { state.next() }
  }
}
