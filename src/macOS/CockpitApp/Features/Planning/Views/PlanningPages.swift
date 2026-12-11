import AppContracts
import AppInterface
import DesignSystem
import Foundation
import PortfolioCore
import SwiftUI

package struct WatchlistsPage: View {
  @ObservedObject package var model: FeatureModel
  package let onSecurity: (String) -> Void
  @Environment(\.assetVisibility) private var visibility
  @State private var selectedID: String?
  @State private var editing: EditableItem<Watchlist>?

  package var body: some View {
    let lists = model.document.watchlists
    VStack(alignment: .leading, spacing: WorkbenchStyle.pageSpacing) {
      PageTitle(
        title: "Watchlists", subtitle: L10n.text("Follow securities in personal lists.")
      ) {
        Button {
          editing = EditableItem(row: nil)
        } label: {
          Label(L10n.text("Add watchlist"), systemImage: "plus")
        }.cockpitProminentButtonStyle()
      }
      QuoteUpdateProgress(model: model)
      if lists.isEmpty {
        Panel {
          EmptyPanel(
            L10n.text("No watchlists"),
            L10n.text("Create a list for securities you want to follow."),
            symbol: "star")
        }
      } else {
        browser(lists)
      }
    }
    .frame(maxHeight: .infinity, alignment: .topLeading)
    .onChange(of: lists.map(\.id)) { _, ids in
      if let selectedID, !ids.contains(selectedID) { self.selectedID = nil }
    }
    .sheet(item: $editing) { item in
      WatchlistSheet(row: item.row, model: model)
    }
  }

  private func browser(_ lists: [Watchlist]) -> some View {
    let membership = WatchlistMembership(
      lists: lists, securities: visibility.securities(in: model.document))
    let selected = lists.first { $0.id == selectedID }
    let members = selected.map { membership.byList[$0.id, default: []] } ?? membership.all
    return Panel {
      GeometryReader { viewport in
        // Reserve room for the name, identifier, currency and row action beside the navigator.
        let compact = viewport.size.width < 810
        HStack(spacing: 0) {
          if !compact {
            navigator(lists, membership: membership)
            Divider()
          }
          VStack(alignment: .leading, spacing: 16) {
            detailHeader(lists: lists, list: selected, members: members, compact: compact)
            Divider()
            if members.isEmpty {
              Text(
                (selected?.securityIds.isEmpty ?? !membership.hasAssignments)
                  ? L10n.text("No securities assigned yet.")
                  : L10n.text("No visible securities.")
              )
              .foregroundStyle(.secondary)
              .frame(maxWidth: .infinity, minHeight: 120)
            } else {
              WatchlistSecurityTable(members: members, onSecurity: onSecurity)
                .id(selected?.id)
            }
          }
          .padding(WorkbenchStyle.panelInset)
          .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
      }
    }
  }

  private func navigator(_ lists: [Watchlist], membership: WatchlistMembership) -> some View {
    VStack(alignment: .leading, spacing: 12) {
      Text(L10n.text("My Watchlists")).font(.headline).accessibilityAddTraits(.isHeader)
        .padding(.horizontal, 8)
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 3) {
          selectorRow(L10n.text("All"), icon: "list.bullet", id: nil, count: membership.all.count)
          Divider().padding(.vertical, 3).padding(.horizontal, 8)
          ForEach(lists) { list in
            selectorRow(
              list.name, icon: "star", id: list.id,
              count: membership.byList[list.id, default: []].count)
          }
        }
      }
    }
    .padding(12)
    .frame(width: 250)
    .frame(maxHeight: .infinity, alignment: .top)
    .background(WorkbenchStyle.background)
  }

  private func selectorRow(_ title: String, icon: String, id: String?, count: Int) -> some View {
    let isSelected = selectedID == id
    return Button {
      selectedID = id
    } label: {
      HStack(spacing: 9) {
        Image(systemName: icon).frame(width: 16).accessibilityHidden(true)
        Text(title).lineLimit(2).fontWeight(isSelected ? .semibold : .regular)
        Spacer(minLength: 4)
        Text(count, format: .number)
          .font(.caption.monospacedDigit())
          .padding(.horizontal, 7)
          .padding(.vertical, 3)
          .background(.primary.opacity(0.07), in: Capsule())
          .accessibilityHidden(true)
      }
      .padding(.horizontal, 8)
      .padding(.vertical, 5)
      .frame(minHeight: 36)
      .foregroundStyle(isSelected ? WorkbenchStyle.teal : .primary)
      .background {
        if isSelected { RoundedRectangle(cornerRadius: 8).fill(WorkbenchStyle.teal.opacity(0.14)) }
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityValue(L10n.text("Visible securities: %@", String(count)))
    .accessibilityAddTraits(isSelected ? .isSelected : [])
    .help(title)
  }

  private func detailHeader(lists: [Watchlist], list: Watchlist?, members: [Security], compact: Bool) -> some View {
    let heading = VStack(alignment: .leading, spacing: 4) {
      if compact {
        Picker(L10n.text("My Watchlists"), selection: $selectedID) {
          Text(L10n.text("All")).tag(nil as String?)
          ForEach(lists) { item in Text(item.name).tag(Optional(item.id)) }
        }
        .pickerStyle(.menu).labelsHidden()
        .help(list?.name ?? L10n.text("All"))
      } else {
        Text(list?.name ?? L10n.text("All")).font(.title2.weight(.semibold))
          .accessibilityAddTraits(.isHeader)
      }
      Text(L10n.text("Visible securities: %@", String(members.count)))
        .font(.subheadline).foregroundStyle(.secondary)
    }
    let actions = HStack(spacing: 8) {
      SelectionQuoteUpdateMenu(model: model, securities: members, title: L10n.text("Update quotes"))
      if let list {
        Button {
          editing = EditableItem(row: list)
        } label: {
          Label(L10n.text("Edit"), systemImage: "pencil")
        }
        .buttonStyle(.bordered)
        .help(L10n.text("Edit %@", list.name))
      }
    }.fixedSize()
    return ViewThatFits(in: .horizontal) {
      HStack(spacing: 12) {
        heading
        Spacer(minLength: 0)
        actions
      }
      VStack(alignment: .leading, spacing: 8) {
        heading
        actions
      }
    }
  }

  package init(model: FeatureModel, onSecurity: @escaping (String) -> Void) {
    self.model = model
    self.onSecurity = onSecurity
  }
}

package struct WatchlistSecurityTable: View {
  @State private var order: [TableColumnSort<Security>] = []
  package let members: [Security]
  package let onSecurity: (String) -> Void

  package var body: some View {
    let shape = RoundedRectangle(cornerRadius: 8)
    let rows = sortedTableRows(members, using: order)
    VStack(spacing: 0) {
      HStack(spacing: 12) {
        TableSortHeader(
          title: L10n.text("Security"),
          comparator: .text("name", { assetStatusLabel($0.name, retired: $0.retired) }),
          order: $order
        )
        .frame(maxWidth: .infinity, alignment: .leading)
        TableSortHeader(
          title: L10n.text("Identifier"),
          comparator: .text(
            "identifier",
            watchlistIdentifier), order: $order
        ).frame(width: 110, alignment: .leading)
        TableSortHeader(
          title: L10n.text("Currency"), comparator: .text("currency", { $0.currency }),
          order: $order
        )
        .frame(width: 70, alignment: .leading)
        Color.clear.frame(width: 14, height: 14).accessibilityHidden(true)
      }
      .padding(.horizontal, 14)
      .font(.subheadline.weight(.semibold))
      .padding(.vertical, 9)
      .background(WorkbenchStyle.background)
      .accessibilityAddTraits(.isHeader)
      Divider()
      ScrollView {
        LazyVStack(spacing: 0) {
          ForEach(rows) { security in
            Button {
              onSecurity(security.id)
            } label: {
              columns(
                name: assetStatusLabel(security.name, retired: security.retired),
                identifier: watchlistIdentifier(security) ?? "—",
                currency: security.currency
              ) {
                Image(systemName: "chevron.right")
                  .font(.caption.weight(.medium)).foregroundStyle(.secondary)
              }
              .padding(.vertical, 8)
              .frame(minHeight: 36)
              .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if security.id != rows.last?.id { Divider() }
          }
        }
      }
    }
    .clipShape(shape)
    .overlay { shape.strokeBorder(WorkbenchStyle.panelBorder).allowsHitTesting(false) }
  }

  private func columns<Trailing: View>(
    name: String, identifier: String, currency: String, @ViewBuilder trailing: () -> Trailing
  ) -> some View {
    HStack(spacing: 12) {
      Text(name).fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
      Text(identifier).lineLimit(1).truncationMode(.middle).help(identifier)
        .frame(width: 110, alignment: .leading)
      Text(currency).frame(width: 70, alignment: .leading)
      trailing().frame(width: 14, height: 14).accessibilityHidden(true)
    }
    .padding(.horizontal, 14)
  }

  package init(members: [Security], onSecurity: @escaping (String) -> Void) {
    self.members = members
    self.onSecurity = onSecurity
  }
}

package struct WatchlistSheet: View {
  package let row: Watchlist?
  @ObservedObject package var model: FeatureModel
  @Environment(\.dismiss) private var dismiss
  @Environment(\.assetVisibility) private var visibility
  @State private var saving = false
  @State private var name: String
  @State private var members: Set<String>
  @State private var search = ""
  @State private var error: String?
  @State private var deleting = false

  package init(row: Watchlist?, model: FeatureModel) {
    self.row = row
    self.model = model
    _name = State(initialValue: row?.name ?? "")
    _members = State(initialValue: Set(row?.securityIds ?? []))
  }

  package var body: some View {
    let choices = WatchlistChoices(
      in: model.document, original: row, members: members, visibility: visibility, query: search)
    SheetLayout(
      title: row == nil ? L10n.text("Add watchlist") : L10n.text("Edit watchlist"),
      error: error, actionTitle: L10n.text("Save"), cancel: { dismiss() }, submit: save,
      submitting: saving, usesForm: false
    ) {
      LabeledContent(L10n.text("Name")) {
        TextField(L10n.text("Name"), text: $name).labelsHidden().textFieldStyle(.roundedBorder)
      }
      VStack(alignment: .leading, spacing: 4) {
        Text(choices.title).font(.headline).accessibilityAddTraits(.isHeader)
        if let note = choices.retentionNote {
          Text(note).fixedSize(horizontal: false, vertical: true)
            .font(.subheadline).foregroundStyle(.secondary)
        }
      }
      SearchField(placeholder: L10n.text("Search for a security"), value: $search, maxWidth: .infinity)
        .lineLimit(1)
      List(choices.rows) { item in
        Toggle(
          assetStatusLabel(item.name, retired: item.retired),
          isOn: Binding(
            get: { members.contains(item.id) },
            set: { selected in
              if selected { members.insert(item.id) } else { members.remove(item.id) }
            })
        ).toggleStyle(.checkbox).padding(.vertical, 4)
      }
      .listStyle(.inset)
      .frame(minHeight: 140, idealHeight: 260, maxHeight: 260)
      .overlay {
        if let emptyTitle = choices.emptyTitle {
          Text(emptyTitle).foregroundStyle(.secondary)
        }
      }
      .clipShape(RoundedRectangle(cornerRadius: 8))
      .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(WorkbenchStyle.panelBorder).allowsHitTesting(false))
      if row != nil {
        Button(L10n.text("Delete watchlist …"), role: .destructive) { deleting = true }
      }
    }
    .disabled(saving)
    .interactiveDismissDisabled(saving)
    .confirmationDialog(L10n.text("Delete watchlist?"), isPresented: $deleting) {
      Button(L10n.text("Delete"), role: .destructive, action: remove)
    }
  }

  private func save() {
    guard !saving, model.databaseReady else { return }
    let expected = DocumentStamp(model)
    let row = row
    let name = name
    let members = members
    saving = true
    Task {
      defer { saving = false }
      guard expected == DocumentStamp(model) else { return }
      let saved = await model.updateDocumentInBackground("Watchlist gespeichert", { document in
        try saveWatchlist(original: row, name: name, members: members, in: &document)
      })
      complete(saved, identity: expected.identity)
    }
  }

  private func remove() {
    guard !saving, model.databaseReady, let row else { return }
    let expected = DocumentStamp(model)
    saving = true
    Task {
      defer { saving = false }
      guard expected == DocumentStamp(model) else { return }
      let saved = await model.updateDocumentInBackground("Watchlist gelöscht", {
        $0.watchlists.removeAll { $0.id == row.id }
      })
      complete(saved, identity: expected.identity)
    }
  }

  private func complete(_ saved: Bool, identity: UUID) {
    guard identity == model.documentIdentity else { return }
    if saved {
      dismiss()
    } else {
      error = model.error
      model.error = nil
    }
  }
}
