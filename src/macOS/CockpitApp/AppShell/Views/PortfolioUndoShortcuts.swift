import AppContracts
import AppInterface
import AppKit
import DesignSystem
import FeatureAccounts
import FeatureAllocation
import FeatureAnalysis
import FeatureBookings
import FeatureCurrencies
import FeatureDashboards
import FeatureImports
import FeaturePayments
import FeaturePlanning
import FeatureSecurities
import FeatureSettings
import SwiftUI

struct PortfolioUndoShortcuts: NSViewRepresentable {
  let model: FeatureModel
  @Environment(\.isEnabled) private var isEnabled

  func makeNSView(context: Context) -> ShortcutView {
    let view = ShortcutView()
    view.model = model
    view.shortcutsEnabled = isEnabled
    return view
  }

  func updateNSView(_ view: ShortcutView, context: Context) {
    view.model = model
    view.shortcutsEnabled = isEnabled
  }

  static func dismantleNSView(_ view: ShortcutView, coordinator: ()) {
    view.removeMonitor()
  }

  final class ShortcutView: NSView {
    weak var model: FeatureModel?
    var shortcutsEnabled = true
    private var monitor: Any?

    override func viewWillMove(toWindow newWindow: NSWindow?) {
      removeMonitor()
      super.viewWillMove(toWindow: newWindow)
    }

    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      guard window != nil else { return }
      monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
        guard let self else { return event }
        return self.handle(event)
      }
    }

    func removeMonitor() {
      guard let monitor else { return }
      NSEvent.removeMonitor(monitor)
      self.monitor = nil
    }

    private func handle(_ event: NSEvent) -> NSEvent? {
      guard shortcutsEnabled, let model, model.databaseReady, !model.isOpeningDatabase,
        let window, event.window === window,
        window.isKeyWindow, window.attachedSheet == nil, NSApp.modalWindow == nil,
        event.charactersIgnoringModifiers?.lowercased() == "z"
      else { return event }

      // The native menu commands continue to handle the active text field.
      if let editor = window.firstResponder as? NSTextView, editor.isEditable { return event }

      let modifiers = event.modifierFlags.intersection([.command, .shift, .control, .option])
      if modifiers == .command, !model.history.isEmpty {
        if !event.isARepeat, !model.isSavingPortfolio { Task { await model.moveHistoryInBackground(redo: false) } }
        return nil
      }
      if modifiers == [.command, .shift], model.redoAvailable {
        if !event.isARepeat, !model.isSavingPortfolio { Task { await model.moveHistoryInBackground(redo: true) } }
        return nil
      }
      return event
    }
  }
}
