import AppContracts
import AppKit
import DesignSystem
import SwiftUI
import UniformTypeIdentifiers

struct SidebarEditor: View {
  let workspace: SidebarWorkspace
  @Binding var layout: SidebarLayout
  let cancel: () -> Void
  let done: () -> Void
  let openSettings: () -> Void

  @State private var dialog: Dialog?
  @State private var dragging: DragItem?
  @State private var hover: Insertion?
  @State private var temporarilyExpanded: String?
  @AccessibilityFocusState private var focusedMenu: DragItem?

  private enum Dialog: Identifiable {
    case manage
    case name(SidebarLayout.Group?)
    case delete(SidebarLayout.Group)

    var id: String {
      switch self {
      case .manage: "manage"
      case .name: "name"
      case .delete: "delete"
      }
    }
  }

  private enum DragItem: Hashable {
    case group(String)
    case entry(SidebarDestination)

    static let type = UTType(exportedAs: "de.johannes.cockpit.sidebar-item", conformingTo: .data)
  }

  private struct Insertion: Equatable {
    let item: DragItem
    let group: String
    let after: Bool
  }

  var body: some View {
    GeometryReader { viewport in
      editorContent.frame(width: viewport.size.width, height: viewport.size.height, alignment: .topLeading)
    }
    .sheet(item: $dialog) { dialog in
      switch dialog {
      case .manage:
        SidebarEntryManager(workspace: workspace, layout: $layout) { self.dialog = nil }
      case .name(let group):
        SidebarGroupNameSheet(group: group) { name in
          if let group { layout.renameGroup(group.id, to: name) }
          else { layout.addGroup(named: name) }
          self.dialog = nil
        } cancel: { self.dialog = nil }
      case .delete(let group):
        SidebarGroupDeleteSheet(group: group, targets: layout.groups.filter { $0.id != group.id }) {
          layout.deleteGroup(group.id, movingEntriesTo: $0)
          self.dialog = nil
        } cancel: { self.dialog = nil }
      }
    }
    .task(id: hover) {
      // Bridge the brief gap between the header losing the pointer and its first row receiving it.
      guard let hover, case .entry = dragging else {
        try? await Task.sleep(for: .milliseconds(150))
        if !Task.isCancelled { temporarilyExpanded = nil }
        return
      }
      if temporarilyExpanded != hover.group { temporarilyExpanded = nil }
      guard case .group = hover.item, layout.collapsed.contains(hover.group) else { return }
      try? await Task.sleep(for: .milliseconds(500))
      if !Task.isCancelled { temporarilyExpanded = hover.group }
    }
  }

  private var editorContent: some View {
    VStack(alignment: .leading, spacing: 0) {
      VStack(alignment: .leading, spacing: 3) {
        Text(L10n.text("Customize Sidebar"))
          .font(.headline)
          .accessibilityAddTraits(.isHeader)
        Text(L10n.text("Drag entries and groups to reorder them."))
          .font(.caption)
          .foregroundStyle(SidebarStyle.secondary)
          .fixedSize(horizontal: false, vertical: true)
      }
      .padding(.horizontal, 12)
      .padding(.bottom, 10)
      ScrollView {
        VStack(spacing: 8) {
          ForEach(layout.groups) { group in
            groupEditor(group)
          }
        }
        .padding(.horizontal, 10)
        .padding(.bottom, 8)
      }
      footer
    }
  }

  private func groupEditor(_ group: SidebarLayout.Group) -> some View {
    let expanded = !layout.collapsed.contains(group.id) || temporarilyExpanded == group.id
    return VStack(alignment: .leading, spacing: 0) {
      HStack(spacing: 6) {
        grip(.group(group.id), title: group.title, icon: "folder")
        Button {
          layout.setExpanded(!expanded, groupID: group.id)
          temporarilyExpanded = nil
        } label: {
          Image(systemName: expanded ? "chevron.down" : "chevron.right")
            .font(.caption.weight(.semibold))
            .frame(width: 14, height: 20)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L10n.text(expanded ? "Collapse %@" : "Expand %@", group.title))
        Text(group.title)
          .font(.subheadline.weight(.semibold))
          .lineLimit(1)
          .help(group.title)
          .accessibilityAddTraits(.isHeader)
        Spacer(minLength: 0)
        actionMenu(group.title, item: .group(group.id)) {
          orderActions(group.id, in: layout.groups.map(\.id)) {
            layout.moveGroup(group.id, relativeTo: $0, after: $1)
          }
          Button(L10n.text("Rename Group …")) { dialog = .name(group) }
          Button(L10n.text("Delete Group …"), role: .destructive) { dialog = .delete(group) }
            .disabled(layout.groups.count == 1)
        }
      }
      .padding(.horizontal, 5)
      .padding(.vertical, 4)
      .modifier(target(.group(group.id), group: group.id))
      if expanded {
        Rectangle().fill(SidebarStyle.separator).frame(height: 1).accessibilityHidden(true)
        if group.destinations.isEmpty {
          Text(L10n.text("Drop entries here"))
            .font(.caption)
            .foregroundStyle(SidebarStyle.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(8)
            .modifier(target(.group(group.id), group: group.id))
        }
        ForEach(group.destinations) { section in entry(section, group: group) }
      }
    }
    .background(SidebarStyle.text.opacity(0.055), in: RoundedRectangle(cornerRadius: 8))
  }

  private func entry(_ section: SidebarDestination, group: SidebarLayout.Group) -> some View {
    let visible = layout.isVisible(section)
    return HStack(spacing: 6) {
      grip(.entry(section), title: section.title, icon: section.icon)
      Label(section.title, systemImage: section.icon)
        .font(.subheadline)
        .lineLimit(2)
        .fixedSize(horizontal: false, vertical: true)
        .foregroundStyle(visible ? SidebarStyle.text : SidebarStyle.secondary)
        .help(section.title)
      Spacer(minLength: 0)
      Button {
        layout.toggleVisibility(section)
      } label: {
        Image(systemName: visible ? "eye" : "eye.slash")
          .frame(width: 20, height: 22)
      }
      .buttonStyle(.plain)
      .foregroundStyle(SidebarStyle.secondary)
      .help(L10n.text(visible ? "Hide %@" : "Show %@", section.title))
      .accessibilityLabel(L10n.text(visible ? "Hide %@" : "Show %@", section.title))
      actionMenu(section.title, item: .entry(section)) {
        orderActions(section, in: group.destinations) {
          layout.move(section, to: group.id, relativeTo: $0, after: $1)
        }
        Menu(L10n.text("Move to Group")) {
          ForEach(layout.groups.filter { $0.id != group.id }) { destination in
            Button(destination.title) {
              layout.move(section, to: destination.id)
              layout.setExpanded(true, groupID: destination.id)
              focusedMenu = .entry(section)
            }
          }
        }.disabled(layout.groups.count == 1)
      }
    }
    .padding(.horizontal, 5)
    .padding(.vertical, 2)
    .modifier(target(.entry(section), group: group.id))
  }

  private func actionMenu<Content: View>(
    _ title: String, item: DragItem, @ViewBuilder content: () -> Content
  ) -> some View {
    Menu(content: content) {
      Image(systemName: "ellipsis.circle").frame(width: 19, height: 22)
    }
    .menuStyle(.borderlessButton)
    .menuIndicator(.hidden)
    .fixedSize()
    .help(L10n.text("Actions for %@", title))
    .accessibilityLabel(L10n.text("Actions for %@", title))
    .accessibilityFocused($focusedMenu, equals: item)
  }

  private func orderActions<Item: Equatable>(
    _ item: Item, in items: [Item], move: @escaping (Item, Bool) -> Void
  ) -> some View {
    let index = items.firstIndex(of: item) ?? 0
    return Group {
      Button(L10n.text("Move Up")) { move(items[index - 1], false) }
        .disabled(index == 0)
      Button(L10n.text("Move Down")) { move(items[index + 1], true) }
        .disabled(index + 1 >= items.count)
    }
  }

  private func grip(_ item: DragItem, title: String, icon: String) -> some View {
    Image(systemName: "line.3.horizontal")
      .font(.caption.weight(.medium))
      .foregroundStyle(SidebarStyle.secondary)
      .frame(width: 17, height: 24)
      .contentShape(Rectangle())
      .onDrag {
        dragging = item
        let provider = NSItemProvider()
        provider.registerDataRepresentation(
          forTypeIdentifier: DragItem.type.identifier, visibility: .ownProcess
        ) { completion in
          completion(Data(), nil)
          return nil
        }
        return provider
      } preview: {
        Label(title, systemImage: icon)
          .padding(8)
          .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6))
      }
      .accessibilityHidden(true)
  }

  private var footer: some View {
    VStack(alignment: .leading, spacing: 7) {
      Rectangle().fill(SidebarStyle.separator).frame(height: 1).accessibilityHidden(true)
      Button { dialog = .name(nil) } label: {
        Label(L10n.text("New Group"), systemImage: "plus")
      }
      Button { dialog = .manage } label: {
        Label(L10n.text("Manage Entries …"), systemImage: "list.bullet")
      }
      .accessibilityIdentifier("sidebar-manage")
      HStack {
        Spacer(minLength: 0)
        Button(L10n.text("Cancel"), role: .cancel, action: cancel)
          .keyboardShortcut(.cancelAction)
        Button(L10n.text("Done"), action: done)
          .cockpitProminentButtonStyle()
          .keyboardShortcut(.defaultAction)
      }
      Rectangle().fill(SidebarStyle.separator).frame(height: 1).accessibilityHidden(true)
      SidebarActionRow(
        title: AppSection.settings.title, symbol: "lock", action: openSettings)
        .accessibilityHint(L10n.text("Always available"))
    }
    .controlSize(.small)
    .padding(.horizontal, 10)
    .padding(.bottom, 8)
  }

  private func target(_ item: DragItem, group: String) -> DropTarget {
    DropTarget(item: item, group: group, dragging: $dragging, hover: $hover) { insertion in
      switch (dragging, insertion.item) {
      case (.group(let id), .group(let anchor)):
        layout.moveGroup(id, relativeTo: anchor, after: insertion.after)
      case (.entry(let section), .group):
        layout.move(section, to: group)
      case (.entry(let section), .entry(let anchor)):
        layout.move(section, to: group, relativeTo: anchor, after: insertion.after)
      default: break
      }
      dragging = nil
      hover = nil
      temporarilyExpanded = nil
    }
  }

  private struct DropTarget: ViewModifier, DropDelegate {
    let item: DragItem
    let group: String
    @Binding var dragging: DragItem?
    @Binding var hover: Insertion?
    let insert: (Insertion) -> Void
    @State private var height: CGFloat = 0

    func body(content: Content) -> some View {
      content
        .contentShape(Rectangle())
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        .overlay(alignment: hover?.after == true ? .bottom : .top) {
          if hover?.item == item {
            Capsule().fill(Color.accentColor).frame(height: 3)
              .allowsHitTesting(false).accessibilityHidden(true)
          }
        }
        .onDrop(of: [DragItem.type], delegate: self)
    }

    func validateDrop(info: DropInfo) -> Bool {
      guard let dragging, dragging != item else { return false }
      if case .group = dragging, case .entry = item { return false }
      return true
    }

    func dropEntered(info: DropInfo) { _ = dropUpdated(info: info) }

    func dropUpdated(info: DropInfo) -> DropProposal? {
      guard validateDrop(info: info) else { return DropProposal(operation: .forbidden) }
      hover = insertion(at: info.location.y)
      return DropProposal(operation: .move)
    }

    func dropExited(info: DropInfo) {
      if hover?.item == item { hover = nil }
    }

    func performDrop(info: DropInfo) -> Bool {
      guard validateDrop(info: info) else { return false }
      insert(insertion(at: info.location.y))
      return true
    }

    private func insertion(at y: CGFloat) -> Insertion {
      if case .entry = dragging, case .group = item {
        return Insertion(item: item, group: group, after: true)
      }
      return Insertion(item: item, group: group, after: y >= height / 2)
    }
  }
}
