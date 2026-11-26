import AppContracts
import AppKit
import DesignSystem
import SwiftUI

struct TaxonomyCategoryList: NSViewRepresentable {
  struct Row: Equatable {
    let id: String
    let title: String
    let depth: Int
  }

  let rows: [Row]
  @Binding var selection: String
  let canMove: (String, TaxonomyCategoryPlacement) -> Bool
  let move: (String, TaxonomyCategoryPlacement) -> Bool
  @Environment(\.isEnabled) private var isEnabled

  func makeCoordinator() -> Coordinator { Coordinator(self) }

  func makeNSView(context: Context) -> NSScrollView {
    let table = NSTableView()
    let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("Category"))
    column.resizingMask = .autoresizingMask
    table.addTableColumn(column)
    table.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
    table.headerView = nil
    table.style = .sourceList
    table.backgroundColor = .clear
    table.rowHeight = 34
    table.intercellSpacing = .zero
    table.allowsEmptySelection = false
    table.allowsMultipleSelection = false
    table.verticalMotionCanBeginDrag = true
    table.draggingDestinationFeedbackStyle = .regular
    table.setAccessibilityLabel(L10n.text("Categories"))
    table.registerForDraggedTypes([Coordinator.categoryType])
    table.setDraggingSourceOperationMask(.move, forLocal: true)
    table.setDraggingSourceOperationMask([], forLocal: false)
    table.dataSource = context.coordinator
    table.delegate = context.coordinator
    table.autoresizingMask = [.width]

    let scroll = NSScrollView()
    scroll.drawsBackground = false
    scroll.hasVerticalScroller = true
    scroll.autohidesScrollers = true
    scroll.documentView = table
    return scroll
  }

  func updateNSView(_ scroll: NSScrollView, context: Context) {
    guard let table = scroll.documentView as? NSTableView else { return }
    context.coordinator.update(self, table: table)
  }

  @MainActor final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    static let categoryType = NSPasteboard.PasteboardType("de.johannes.cockpit.classification-category")
    private var view: TaxonomyCategoryList
    private var syncing = false
    private var loaded = false

    init(_ view: TaxonomyCategoryList) { self.view = view }

    func update(_ view: TaxonomyCategoryList, table: NSTableView) {
      let needsReload = !loaded || self.view.rows != view.rows
      self.view = view
      syncing = true
      defer { syncing = false }
      table.isEnabled = view.isEnabled
      if needsReload {
        table.reloadData()
        loaded = true
      }
      if let index = view.rows.firstIndex(where: { $0.id == view.selection }), table.selectedRow != index {
        table.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
        table.scrollRowToVisible(index)
      }
    }

    func numberOfRows(in tableView: NSTableView) -> Int { view.rows.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
      let cell = tableView.makeView(withIdentifier: CategoryCell.reuseIdentifier, owner: self) as? CategoryCell
        ?? CategoryCell(frame: .zero)
      cell.configure(view.rows[row])
      return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
      guard !syncing, let table = notification.object as? NSTableView,
        view.rows.indices.contains(table.selectedRow) else { return }
      view.selection = view.rows[table.selectedRow].id
    }

    func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> (any NSPasteboardWriting)? {
      guard view.isEnabled, view.rows.indices.contains(row), view.rows[row].depth > 0 else { return nil }
      let item = NSPasteboardItem()
      item.setString(view.rows[row].id, forType: Self.categoryType)
      return item
    }

    func tableView(_ tableView: NSTableView, validateDrop info: any NSDraggingInfo,
      proposedRow row: Int, proposedDropOperation operation: NSTableView.DropOperation) -> NSDragOperation {
      guard let drop = dropTarget(in: tableView, info: info), view.canMove(drop.source, drop.placement) else { return [] }
      tableView.setDropRow(drop.indicatorRow, dropOperation: drop.operation)
      return .move
    }

    func tableView(_ tableView: NSTableView, acceptDrop info: any NSDraggingInfo,
      row: Int, dropOperation: NSTableView.DropOperation) -> Bool {
      guard let drop = dropTarget(in: tableView, info: info) else { return false }
      return view.move(drop.source, drop.placement)
    }

    private func dropTarget(in table: NSTableView, info: any NSDraggingInfo)
      -> (source: String, placement: TaxonomyCategoryPlacement, indicatorRow: Int, operation: NSTableView.DropOperation)? {
      guard view.isEnabled, (info.draggingSource as? NSTableView) === table,
        let source = info.draggingPasteboard.string(forType: Self.categoryType) else { return nil }
      // Use the hovered row before retargeting: the same insertion line can
      // represent placements on different levels of the category tree.
      let point = table.convert(info.draggingLocation, from: nil)
      let index = table.row(at: point)
      guard view.rows.indices.contains(index) else { return nil }
      let row = view.rows[index]
      let frame = table.rect(ofRow: index)
      if row.depth > 0 {
        if point.y < frame.minY + frame.height * 0.28 { return (source, .before(row.id), index, .above) }
        if point.y > frame.maxY - frame.height * 0.28 {
          let afterBranch = view.rows[(index + 1)...].firstIndex { $0.depth <= row.depth } ?? view.rows.count
          return (source, .after(row.id), afterBranch, .above)
        }
      }
      return (source, .inside(row.id), index, .on)
    }
  }

  private final class CategoryCell: NSTableCellView {
    static let reuseIdentifier = NSUserInterfaceItemIdentifier("TaxonomyCategoryCell")
    private let title = NSTextField(labelWithString: "")
    private let symbol = NSImageView()
    private let grip = NSImageView()
    private var leading: NSLayoutConstraint?

    override init(frame: NSRect) {
      super.init(frame: frame)
      identifier = Self.reuseIdentifier
      textField = title
      title.font = .systemFont(ofSize: NSFont.systemFontSize)
      title.lineBreakMode = .byTruncatingTail
      title.setContentHuggingPriority(.defaultLow, for: .horizontal)
      title.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
      symbol.contentTintColor = NSColor(WorkbenchStyle.teal)
      grip.contentTintColor = .secondaryLabelColor
      let gripImage = NSImage(systemSymbolName: "line.3.horizontal", accessibilityDescription: nil)
      grip.image = gripImage?.withSymbolConfiguration(.init(pointSize: 11, weight: .medium))
      symbol.setAccessibilityElement(false)
      grip.setAccessibilityElement(false)

      let stack = NSStackView(views: [symbol, title, grip])
      stack.alignment = .centerY
      stack.spacing = 8
      stack.translatesAutoresizingMaskIntoConstraints = false
      addSubview(stack)
      let leading = stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8)
      self.leading = leading
      NSLayoutConstraint.activate([
        leading, stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
        stack.centerYAnchor.constraint(equalTo: centerYAnchor),
      ])
    }

    required init?(coder: NSCoder) { nil }

    func configure(_ row: Row) {
      title.stringValue = row.title
      title.toolTip = row.title
      setAccessibilityIdentifier("classification.category.\(row.id)")
      grip.isHidden = row.depth == 0
      leading?.constant = 8 + CGFloat(min(row.depth, 8)) * 12
      symbol.image = NSImage(systemSymbolName: row.depth == 0 ? "list.bullet.indent" : "circle.fill",
        accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: row.depth == 0 ? 14 : 8, weight: .regular))
    }
  }
}
