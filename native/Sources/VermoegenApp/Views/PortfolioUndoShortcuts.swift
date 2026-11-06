import AppKit
import SwiftUI

struct PortfolioUndoShortcuts: NSViewRepresentable {
  let model: AppModel

  func makeNSView(context: Context) -> ShortcutView {
    let view = ShortcutView()
    view.model = model
    return view
  }

  func updateNSView(_ view: ShortcutView, context: Context) {
    view.model = model
  }

  static func dismantleNSView(_ view: ShortcutView, coordinator: ()) {
    view.removeMonitor()
  }

  final class ShortcutView: NSView {
    weak var model: AppModel?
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
      guard let model, model.databaseReady, let window, event.window === window,
        window.isKeyWindow, window.attachedSheet == nil, NSApp.modalWindow == nil,
        event.charactersIgnoringModifiers?.lowercased() == "z"
      else { return event }

      // Die nativen Menübefehle bleiben für das aktuelle Textfeld zuständig.
      if let editor = window.firstResponder as? NSTextView, editor.isEditable { return event }

      let modifiers = event.modifierFlags.intersection([.command, .shift, .control, .option])
      if modifiers == .command, !model.history.isEmpty {
        if !event.isARepeat { model.undo() }
        return nil
      }
      if modifiers == [.command, .shift], model.redoAvailable {
        if !event.isARepeat { model.redo() }
        return nil
      }
      return event
    }
  }
}
