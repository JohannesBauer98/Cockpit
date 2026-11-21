import AppKit
import SwiftUI

/// Keeps the sidebar width and titlebar separator attached to the same native divider.
struct SidebarSplitWidth: NSViewRepresentable {
  let width: Double
  let resized: (Double) -> Void

  func makeNSView(context: Context) -> WidthView { WidthView() }

  func updateNSView(_ view: WidthView, context: Context) {
    view.resized = resized
    view.request(width)
  }

  static func dismantleNSView(_ view: WidthView, coordinator: ()) {
    NotificationCenter.default.removeObserver(view)
  }

  final class WidthView: NSView {
    var resized: ((Double) -> Void)?
    private weak var split: NSSplitView?
    private weak var column: NSView?
    private var requested: Double?
    private var pending = true
    private var applying = false

    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      NotificationCenter.default.removeObserver(self)
      split = nil
      column = nil
      pending = true
      if window != nil {
        NotificationCenter.default.addObserver(
          self, selector: #selector(toolbarWillAddItem), name: NSToolbar.willAddItemNotification,
          object: nil)
        scheduleApply()
      }
    }

    override func layout() {
      super.layout()
      scheduleApply()
    }

    func request(_ width: Double) {
      if requested != width {
        requested = width
        pending = true
      }
      scheduleApply()
    }

    private func scheduleApply() {
      DispatchQueue.main.async { [weak self] in self?.apply() }
    }

    private func apply() {
      guard let requested, let window else { return }
      if split == nil {
        var child: NSView = self
        while let parent = child.superview {
          if let split = parent as? NSSplitView, split.isVertical,
            split.arrangedSubviews.first === child
          {
            self.split = split
            column = child
            NotificationCenter.default.addObserver(
              self, selector: #selector(splitResized), name: NSSplitView.didResizeSubviewsNotification,
              object: split)
            break
          }
          child = parent
        }
      }
      guard let split, let column else { return }
      // Use the same thin boundary for the content split and its titlebar section.
      if split.dividerStyle != .thin { split.dividerStyle = .thin }
      let separator = window.toolbar?.items.compactMap { $0 as? NSTrackingSeparatorToolbarItem }
        .first { $0.dividerIndex == 0 }
      if let separator, separator.splitView !== split {
        separator.splitView = split
      }
      guard pending, !column.isHidden, column.frame.width > 0 else { return }
      pending = false
      if abs(column.frame.width - requested) < 1 { return }
      applying = true
      split.setPosition(column.frame.minX + requested, ofDividerAt: 0)
      applying = false
    }

    @objc private func toolbarWillAddItem(_ notification: Notification) {
      guard let toolbar = notification.object as? NSToolbar, toolbar === window?.toolbar else { return }
      // SwiftUI installs and replaces toolbar items after the content has entered its window.
      scheduleApply()
    }

    @objc private func splitResized(_ notification: Notification) {
      if pending { scheduleApply() }
      guard !applying, !pending, let column, !column.isHidden, window?.inLiveResize == false,
        let event = NSApp.currentEvent, event.window === window,
        event.type == .leftMouseDragged || event.type == .leftMouseDown
      else { return }
      let width = SidebarLayout.clampedWidth(column.frame.width.rounded())
      DispatchQueue.main.async { [weak self] in
        guard let self, self.window != nil, !self.pending, width != self.requested,
          let column = self.column, SidebarLayout.clampedWidth(column.frame.width.rounded()) == width
        else { return }
        self.resized?(width)
      }
    }
  }
}
