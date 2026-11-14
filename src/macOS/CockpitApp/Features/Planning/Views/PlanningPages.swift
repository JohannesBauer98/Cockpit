import PlanningState
import AppContracts
import AnalysisState
import AppPresentation
import DesignSystem
import DesktopPortfolioControls
import MarketDataState
import Foundation
import PortfolioCore
import SwiftUI

package struct WatchlistsPage<Document: ObservableObject & DocumentEditing>: View {
  @ObservedObject private var model: Document
  @ObservedObject private var quotes: MarketDataCoordinator
  @ObservedObject private var overview: OverviewCalculator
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
        }.buttonStyle(.borderedProminent)
      }
      QuoteUpdateProgress(updating: quotes.quoteUpdating, progress: quotes.quoteProgress,
        total: quotes.quoteTotal, cancel: quotes.cancelQuoteUpdate)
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
    let allTitle = L10n.text("All")
    let membership = WatchlistMembership(
      lists: lists, securities: visibility.securities(in: model.document))
    let selected = lists.first { $0.id == selectedID }
    let members = selected.map { membership.byList[$0.id, default: []] } ?? membership.all
    return Panel {
      HStack(spacing: 0) {
        VStack(alignment: .leading, spacing: 12) {
          Text(L10n.text("My Watchlists")).font(.headline).accessibilityAddTraits(.isHeader)
            .padding(.horizontal, 8)
          ScrollView {
            LazyVStack(alignment: .leading, spacing: 3) {
              selectorRow(allTitle, icon: "list.bullet", id: nil, count: membership.all.count)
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
        Divider()
        VStack(alignment: .leading, spacing: 16) {
          detailHeader(title: selected?.name ?? allTitle, list: selected, members: members)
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
      .clipShape(RoundedRectangle(cornerRadius: WorkbenchStyle.panelCorner))
    }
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

  private func detailHeader(title: String, list: Watchlist?, members: [Security]) -> some View {
    let heading = VStack(alignment: .leading, spacing: 4) {
      Text(title).font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
      Text(L10n.text("Visible securities: %@", String(members.count)))
        .font(.subheadline).foregroundStyle(.secondary)
    }
    let actions = HStack(spacing: 8) {
      SelectionQuoteUpdateMenu(securities: members, title: L10n.text("Update quotes"),
        disabled: overview.busy || quotes.quoteUpdating, update: quotes.updateQuotes(securityIds:mode:))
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

  package init(document: Document, quotes: MarketDataCoordinator, overview: OverviewCalculator,
    onSecurity: @escaping (String) -> Void)
  {
    self.model = document
    self.quotes = quotes
    self.overview = overview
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

package struct WatchlistSheet<Document: ObservableObject & DocumentEditing>: View {
  package let row: Watchlist?
  @ObservedObject private var model: Document
  @Environment(\.dismiss) private var dismiss
  @Environment(\.assetVisibility) private var visibility
  @State private var name: String
  @State private var members: Set<String>
  @State private var search = ""
  @State private var error: String?
  @State private var deleting = false

  package init(row: Watchlist?, model: Document) {
    self.row = row
    self.model = model
    _name = State(initialValue: row?.name ?? "")
    _members = State(initialValue: Set(row?.securityIds ?? []))
  }

  package var body: some View {
    SheetLayout(
      title: row == nil ? L10n.text("Add watchlist") : L10n.text("Edit watchlist"),
      subtitle: nil,
      error: error, actionTitle: L10n.text("Save"), cancel: { dismiss() }, submit: save
    ) {
      TextField("Name", text: $name)
      Section(L10n.text("%@ selected", String(members.count))) {
        SearchField(placeholder: L10n.text("Search for a security"), value: $search)
        ForEach(
          watchlistCandidates(in: model.document, visibility: visibility, query: search)
        ) { item in
          Toggle(
            assetStatusLabel(item.name, retired: item.retired),
            isOn: Binding(
              get: { members.contains(item.id) },
              set: { selected in
                if selected { members.insert(item.id) } else { members.remove(item.id) }
              })
          ).toggleStyle(.checkbox)
        }
      }
      if row != nil {
        Button(L10n.text("Delete watchlist …"), role: .destructive) { deleting = true }
      }
    }
    .confirmationDialog(L10n.text("Delete watchlist?"), isPresented: $deleting) {
      Button(L10n.text("Delete"), role: .destructive, action: remove)
    }
  }

  private func save() {
    if model.updateDocument(
      "Watchlist gespeichert", statusMessage: nil,
      { document in
        try saveWatchlist(original: row, name: name, members: members, in: &document)
      })
    {
      dismiss()
    } else {
      error = model.error
      model.error = nil
    }
  }

  private func remove() {
    guard let row else { return }
    if model.updateDocument("Watchlist gelöscht", statusMessage: nil, { $0.watchlists.removeAll { $0.id == row.id } }) {
      dismiss()
    } else {
      error = model.error
      model.error = nil
    }
  }
}

package struct PlansPage<Document: ObservableObject & DocumentEditing>: View {
  @ObservedObject private var model: Document
  @State private var editor: EditableItem<InvestmentPlan>?
  @State private var schedule: InvestmentPlan?

  package var body: some View {
    PageTitle(
      title: L10n.text("Investment Plans"),
      subtitle: L10n.text("Manage recurring purchases and account transactions.")
    ) {
      if !model.document.plans.isEmpty { addPlan }
    }
    Panel {
      VStack(alignment: .leading, spacing: 8) {
        if model.document.plans.isEmpty {
          EmptyPanel(
            title: L10n.text("No investment plans"),
            message: L10n.text("Create an investment plan to record recurring transactions."),
            symbol: "calendar.badge.clock"
          ) { addPlan }
        } else {
          PanelTitle(
            L10n.text("Investment Plans"), L10n.text("Review dates and generate due transactions")
          ).padding([.top, .horizontal], 14)
          WorkbenchColumns(minimumPrimaryWidth: 470, secondaryWidth: 360) {
            table
            if let selected = schedule.flatMap({ value in model.document.plans.first { $0.id == value.id } }) {
              ScheduleSheet(row: selected, model: model, embedded: true)
                .id(selected.id)
            } else {
              EmptyPanel(L10n.text("Select an investment plan"),
                L10n.text("Review due dates beside the selected plan."), symbol: "calendar")
            }
          }
        }
      }
    }
    .sheet(item: $editor) { item in PlanSheet(row: item.row, model: model) }

  }

  private var addPlan: some View {
    Button {
      editor = EditableItem(row: nil)
    } label: {
      Label(L10n.text("Add investment plan"), systemImage: "plus")
    }.buttonStyle(.borderedProminent)
  }

  private var table: some View {
    SortableTable(model.document.plans, selection: Binding<String?>(
      get: { schedule?.id },
      set: { id in schedule = model.document.plans.first { $0.id == id } }
    )) { sort in
      TableColumn(L10n.text("Investment plan"), sortUsing: sort.text("plan", { $0.name })) { row in
        Button {
          schedule = row
        } label: {
          VStack(alignment: .leading, spacing: 2) {
            Text(row.name).fontWeight(.medium).lineLimit(1)
            Text(
              planTypes.first { $0.0 == (row.type ?? "PURCHASE_OR_DELIVERY") }?.1
                ?? row.type ?? "—"
            ).font(.caption2).foregroundStyle(.secondary)
          }
        }.buttonStyle(.plain)
      }.width(min: 130, ideal: 210)
      TableColumn(L10n.text("Start date"), sortUsing: sort.text("start", { $0.start })) { row in
        Text(WorkbenchFormat.dayLabel(row.start))
      }.width(
        min: 74, ideal: 92)
      TableColumn(
        L10n.text("Interval"),
        sortUsing: sort.number(
          "interval",
          { $0.interval > 100 ? Double($0.interval - 100) * 7 : Double($0.interval) * 365.25 / 12 })
      ) { row in
        Text(
          row.interval > 100
            ? L10n.text("Every %@ wk.", String(row.interval - 100))
            : L10n.text("Every %@ mo.", String(row.interval)))
      }.width(min: 69, ideal: 89)
      TableColumn(L10n.text("Amount"), sortUsing: sort.decimal("amount", { $0.amount })) { row in
        FinancialValue(WorkbenchFormat.money(row.amount, currency(row))).monospacedDigit()
      }.width(min: 72)
      TableColumn(
        L10n.text("Executions"),
        sortUsing: sort.number("executions", { Double($0.transactionIds.count) })
      ) { row in
        Text(String(row.transactionIds.count)).monospacedDigit()
      }.width(min: 69)
      TableColumn(" ") { row in
        HStack {
          Button {
            schedule = row
          } label: {
            Image(systemName: "calendar")
          }.buttonStyle(.borderless).help(L10n.text("Check due dates"))
          EditButton(label: L10n.text("Edit investment plan")) { editor = EditableItem(row: row) }
        }
      }.width(52)
    }.tableStyle(.inset(alternatesRowBackgrounds: true)).frame(
      height: tableHeight(model.document.plans.count, rowHeight: 36))
  }

  private func currency(_ row: InvestmentPlan) -> String {
    let account =
      row.accountId
      ?? model.document.portfolios.first { $0.id == row.portfolioId }?.referenceAccountId
    return model.document.accounts.first { $0.id == account }?.currency
      ?? model.document.baseCurrency
  }

  package init(model: Document, initialSelection: String? = nil) {
    self.model = model
    _schedule = State(initialValue: model.document.plans.first { $0.id == initialSelection })
  }
}

package struct ScheduleSheet<Document: ObservableObject & DocumentEditing>: View {
  package let row: InvestmentPlan
  @ObservedObject private var model: Document
  @Environment(\.dismiss) private var dismiss
  @State private var until = Date()
  @State private var dates: [String] = []
  @State private var checked = false
  @State private var snapshot: PlanPreviewSnapshot?
  @State private var openedIdentity: UUID
  @State private var error: String?
  private let embedded: Bool

  package init(row: InvestmentPlan, model: Document, embedded: Bool = false) {
    self.row = row
    self.model = model
    self.embedded = embedded
    _openedIdentity = State(initialValue: model.documentIdentity)
  }

  package var body: some View {
    Group {
      if embedded {
        Panel {
          VStack(alignment: .leading, spacing: 14) {
            PanelTitle(row.name, L10n.text("Review dates and generate due transactions"))
            FinancialContent {
              fields
              if let error {
                Text(error).font(.caption).foregroundStyle(WorkbenchStyle.negative)
              }
              Button(L10n.text("Generate transactions"), action: save)
                .buttonStyle(.borderedProminent)
                .disabled(!checked || dates.isEmpty)
            }
          }.padding(14)
        }
      } else {
        SheetLayout(title: L10n.text("Run investment plan"), subtitle: row.name, error: error,
          actionTitle: L10n.text("Generate transactions"), cancel: { dismiss() }, submit: save) {
          fields
        }
      }
    }
    .onChange(of: until) { _, _ in invalidate() }
    .onChange(of: model.documentRevision) { _, _ in invalidate() }
  }

  private var fields: some View {
    VStack(alignment: .leading, spacing: 12) {
      DatePicker(L10n.text("Dates through"), selection: $until, displayedComponents: .date)
      Button(L10n.text("Check due dates"), action: preview)
      if checked {
        if dates.isEmpty {
          Text(L10n.text("No executions are due.")).foregroundStyle(.secondary)
        } else {
          Text(L10n.text("Due dates: %@", String(dates.count))).font(.headline)
          ScrollView {
            VStack(alignment: .leading, spacing: 8) {
              ForEach(dates, id: \.self) { Text(WorkbenchFormat.dayLabel($0)).monospacedDigit() }
            }.frame(maxWidth: .infinity, alignment: .leading)
          }.frame(maxHeight: 200)
        }
      }
    }
  }

  private func invalidate() {
    checked = false
    snapshot = nil
    dates = []
    error = nil
  }

  private func preview() {
    do {
      guard model.databaseReady else {
        throw ViewInputError(L10n.text("The database is unavailable."))
      }
      guard openedIdentity == model.documentIdentity,
        model.document.plans.first(where: { $0.id == row.id }) == row
      else {
        throw ViewInputError(
          L10n.text(
            "The portfolio or investment plan changed. Reopen this window."))
      }
      let captured = try PlanPreviewSnapshot.create(
        document: model.document,
        identity: model.documentIdentity, revision: model.documentRevision,
        planId: row.id, until: WorkbenchFormat.iso(until))
      snapshot = captured
      dates = captured.dates
      checked = true
      error = nil
    } catch let failure {
      snapshot = nil
      checked = false
      dates = []
      error = failure.localizedDescription
    }
  }

  private func save() {
    guard checked, let snapshot, !dates.isEmpty else {
      error = L10n.text("Check the due dates first.")
      return
    }
    guard snapshot.until == WorkbenchFormat.iso(until),
      snapshot.isCurrent(
        document: model.document,
        identity: model.documentIdentity, revision: model.documentRevision,
        databaseReady: model.databaseReady)
    else {
      error = L10n.text(
        "The portfolio or investment plan changed since the preview. Check again.")
      return
    }
    if model.updateDocument(
      "Sparplanbuchungen erzeugt", statusMessage: nil,
      { document in
        guard
          snapshot.isCurrent(
            document: document, identity: model.documentIdentity,
            revision: model.documentRevision, databaseReady: model.databaseReady)
        else {
          throw ViewInputError(
            L10n.text(
              "The portfolio or investment plan changed since the preview. Check again."
            ))
        }
        try snapshot.apply(to: &document)
      })
    {
      if embedded { invalidate() } else { dismiss() }
    } else {
      error = model.error
      model.error = nil
    }
  }
}
