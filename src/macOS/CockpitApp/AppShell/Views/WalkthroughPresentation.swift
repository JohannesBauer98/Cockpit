import AppContracts
import AppInterface
import DesktopComponents
import FeatureWalkthrough
import SwiftUI

struct WalkthroughWindow: View {
  @ObservedObject var model: AppModel
  @ObservedObject var walkthrough: WalkthroughCoordinator
  @ObservedObject private var state: WalkthroughState
  @Binding var hidesFinancialValues: Bool
  let sidebarPreferences: SidebarPreferences

  init(
    model: AppModel, walkthrough: WalkthroughCoordinator, hidesFinancialValues: Binding<Bool>,
    sidebarPreferences: SidebarPreferences
  ) {
    self.model = model
    self.walkthrough = walkthrough
    self.sidebarPreferences = sidebarPreferences
    _state = ObservedObject(wrappedValue: walkthrough.state)
    _hidesFinancialValues = hidesFinancialValues
  }

  var body: some View {
    // Keep one RootView mounted: starting/ending the guide must not discard editors or drafts.
    RootView(model: model, hidesFinancialValues: $hidesFinancialValues,
      showsEmptyWorkbench: walkthrough.isPresented
        && (state.step.isWorkbench || state.step == .finish),
      sidebarPreferences: sidebarPreferences)
      .walkthroughGuide(
        state: state, isPresented: walkthrough.isPresented, hasOpenDocument: model.databaseReady,
        isAtDestination: state.step.section == nil || model.selection == state.step.section,
        onSkip: { walkthrough.dismiss(.skipped) }, onFinish: { walkthrough.dismiss(.finished) },
        onNewFile: model.chooseNewDatabase, onReveal: { reveal() })
      .portfolioOpening(model.isOpeningDatabase)
      .onChange(of: model.period) { _, _ in
        if walkthrough.isPresented { state.recordInteraction("period") }
      }
      .onChange(of: hidesFinancialValues) { _, _ in
        if walkthrough.isPresented { state.recordInteraction("privacy") }
      }
      .task(id: model.isOpeningDatabase) {
        guard !Task.isCancelled, !model.isOpeningDatabase else { return }
        await Task.yield()
        guard !Task.isCancelled, !model.isOpeningDatabase else { return }
        walkthrough.offerIfNeeded(hasOpenDocument: model.databaseReady)
      }
      .onChange(of: walkthrough.isPresented) { _, presented in
        if presented { reveal() }
      }
      .onChange(of: state.step) { _, _ in reveal() }
      .onChange(of: model.databaseReady) { _, ready in
        if ready { walkthrough.openedDocument() }
      }
      .onChange(of: model.documentIdentity) { _, _ in
        if model.databaseReady { walkthrough.openedDocument() }
      }
  }

  private func reveal() {
    if walkthrough.isPresented, let section = state.step.section {
      model.selection = section
    }
  }
}
