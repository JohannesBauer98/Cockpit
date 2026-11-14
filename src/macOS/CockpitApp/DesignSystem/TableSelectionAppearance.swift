import AppKit
import SwiftUI

/// Put this marker in one cell per row of an opt-in native table. AppKit still owns
/// selection and keyboard handling; the adapter changes only how the row is painted.
package struct TableSelectionMark: View {
  private let selected: Bool

  package init(selected: Bool) { self.selected = selected }

  package var body: some View {
    Image(systemName: "checkmark.circle.fill")
      .font(.subheadline.weight(.semibold))
      .foregroundStyle(WorkbenchStyle.teal)
      .opacity(selected ? 1 : 0)
      .frame(width: 16)
      .background {
        NativeRowAppearance(selected: selected)
          .frame(width: 1, height: 1)
      }
      .allowsHitTesting(false)
      .accessibilityHidden(true)
  }
}

private struct NativeRowAppearance: NSViewRepresentable {
  let selected: Bool

  func makeNSView(context: Context) -> Anchor { Anchor() }

  func updateNSView(_ view: Anchor, context: Context) {
    view.selected = selected
    view.scheduleUpdate()
  }

  static func dismantleNSView(_ view: Anchor, coordinator: ()) {
    view.unmount()
  }

  final class Anchor: NSView {
    var selected = false
    private var scheduled = false
    private var mounted = true
    private let highlight = Highlight(frame: .zero)

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToSuperview() {
      super.viewDidMoveToSuperview()
      scheduleUpdate()
    }

    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      scheduleUpdate()
    }

    override func layout() {
      super.layout()
      scheduleUpdate()
    }

    func unmount() {
      mounted = false
      highlight.removeFromSuperview()
    }

    func scheduleUpdate() {
      guard mounted, !scheduled else { return }
      scheduled = true
      DispatchQueue.main.async { [weak self] in
        guard let self else { return }
        self.scheduled = false
        if self.mounted { self.applyAppearance() }
      }
    }

    private func applyAppearance() {
      var ancestor = superview
      var row: NSTableRowView?
      var table: NSTableView?
      while let view = ancestor {
        if row == nil { row = view as? NSTableRowView }
        if let host = view as? NSTableView {
          table = host
          break
        }
        ancestor = view.superview
      }
      guard window != nil, let row, let table else {
        highlight.removeFromSuperview()
        return
      }
      // Disable only this table's system highlight, including its active-window blue.
      if table.selectionHighlightStyle != .none { table.selectionHighlightStyle = .none }
      if row.selectionHighlightStyle != .none { row.selectionHighlightStyle = .none }
      guard selected else {
        highlight.removeFromSuperview()
        return
      }
      if highlight.superview !== row {
        highlight.removeFromSuperview()
        highlight.frame = row.bounds
        highlight.autoresizingMask = [.width, .height]
        highlight.setAccessibilityElement(false)
        row.addSubview(highlight, positioned: .below, relativeTo: nil)
      }
      highlight.needsDisplay = true
    }
  }

  private final class Highlight: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidChangeEffectiveAppearance() {
      super.viewDidChangeEffectiveAppearance()
      needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
      let rect = bounds.insetBy(dx: 1, dy: 1)
      guard rect.width > 6, rect.height > 4 else { return }
      let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
      let fill = dark
        ? NSColor(srgbRed: 0.15, green: 0.27, blue: 0.26, alpha: 1)
        : NSColor(srgbRed: 0.88, green: 0.94, blue: 0.93, alpha: 1)
      let rail = dark
        ? NSColor(srgbRed: 0.43, green: 0.76, blue: 0.69, alpha: 1)
        : NSColor(srgbRed: 0.12, green: 0.40, blue: 0.37, alpha: 1)
      fill.setFill()
      NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6).fill()
      rail.setFill()
      let leading = userInterfaceLayoutDirection == .rightToLeft ? rect.maxX - 4 : rect.minX + 2
      NSBezierPath(
        roundedRect: NSRect(x: leading, y: rect.minY + 3, width: 2, height: rect.height - 6),
        xRadius: 1, yRadius: 1
      ).fill()
    }
  }
}
