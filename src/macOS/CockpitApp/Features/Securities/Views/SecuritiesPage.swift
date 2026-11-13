import AppContracts
import AppInterface
import DesignSystem
import Foundation
import PortfolioCore
import PortfolioMarketData
import SwiftUI

package struct SecuritiesPage: View {
  @ObservedObject package var model: FeatureModel
  @Environment(\.assetVisibility) private var visibility
  @Binding package var focusedId: String?
  package let edit: (NativeEditor) -> Void
  private let initialQuotePeriod: ReportPeriod
  @State private var search = ""
  @State private var tab = "list"
  @State private var onlyInactive = false
  @State private var watchlist = ""
  @State private var discovering = false
  @State private var selectedIds: Set<String> = []
  @State private var statusChange: SecurityStatusChange?
  @State private var sortOrder = [TableColumnSort<Security>.text("name", { $0.name })]

  private struct SecurityStatusChange {
    let ids: Set<String>
    let retired: Bool
    let identity: UUID

    var action: String { retired ? L10n.text("Set inactive") : L10n.text("Activate") }
  }

  private var selectedWatchlist: Watchlist? {
    model.document.watchlists.first { $0.id == watchlist }
  }

  private var filtered: [Security] {
    let status: AssetVisibility = visibility == .all && onlyInactive ? .inactive : visibility
    let membership = selectedWatchlist.map {
      Set($0.securityIds)
    }
    let filter = SecurityFilter(search: search, visibility: status, members: membership)
    return model.document.securities.filter(filter.includes).sorted(using: sortOrder)
  }

  package var body: some View {
    if let focusedId, let security = model.document.securities.first(where: { $0.id == focusedId })
    {
      SecurityDetail(
        security: security, model: model, back: { self.focusedId = nil }, edit: edit,
        initialPeriod: initialQuotePeriod)
        .id(security.id)
    } else {
      PageTitle(
        title: L10n.text("Securities"),
        subtitle: L10n.text("Security details, quotes and holdings.")
      ) {
        HStack {
          MoreActionsMenu(L10n.text("More actions for %@", L10n.text("Securities"))) {
            let active = model.document.securities.filter { $0.retired != true }
            let historical = active.contains(where: canUpdateHistoricalQuotes)
            let latest = active.contains(where: canUpdateLatestQuote)
            if historical || latest {
              QuoteUpdateMenu(
                historical: historical, latest: latest, disabled: model.busy || model.quoteUpdating
              ) {
                model.updateAllQuotes(mode: $0)
              }
            }
            DividendUpdateMenu(
              model: model,
              selection: tab == "list" ? selectedSecurities(selectedIds, visible: filtered) : [])
            Button {
              discovering = true
            } label: {
              Label(L10n.text("Search for securities …"), systemImage: "magnifyingglass")
            }
          }
          Button {
            edit(.security(nil))
          } label: {
            Label(L10n.text("Add Security"), systemImage: "plus")
          }
          .buttonStyle(.borderedProminent)
        }
      }
      .sheet(isPresented: $discovering) {
        SecurityDiscoverySheet(model: model, openExisting: { focusedId = $0 })
      }
      QuoteUpdateProgress(model: model)
      DividendUpdateStatus(model: model)
      Picker(L10n.text("View"), selection: $tab) {
        Text(L10n.text("Security Details")).tag("list")
        Text(L10n.text("Holdings", key: "report.balances")).tag("positions")
      }.pickerStyle(.segmented).labelsHidden().frame(maxWidth: 260)
      if tab == "positions" {
        DataWarnings(
          title: L10n.text("Valuation Notes"), messages: valuationWarnings(model.overview))
        Panel {
          VStack(alignment: .leading, spacing: 9) {
            PanelTitle(
              title: L10n.text("Open Positions"),
              subtitle: L10n.text("Holdings as of the valuation date")
            ) {
              ReportScopePicker(model: model)
            }
            .padding([.horizontal, .top], 14)
            HoldingsTable(
              holdings: model.overview?.holdings ?? [], document: model.document,
              fillsAvailableHeight: true,
              onSecurity: { focusedId = $0 })
          }
        }
        .clipShape(RoundedRectangle(cornerRadius: WorkbenchStyle.panelCorner))
      } else {
        Panel {
          VStack(alignment: .leading, spacing: 9) {
            let rows = filtered
            PanelTitle(
              L10n.text("Securities Directory"),
              L10n.text(
                "%@ of %@ securities", String(rows.count),
                String(model.document.securities.count))
            ).padding([.horizontal, .top], 14)
            ViewThatFits(in: .horizontal) {
              HStack { filters }
              VStack(alignment: .leading) { filters }
            }.padding(.horizontal, 14)
            selectionBar(rows).padding(.horizontal, 14)
            if rows.isEmpty {
              EmptyPanel(
                model.document.securities.isEmpty
                  ? L10n.text("No securities") : L10n.text("No matching securities"),
                visibility == .active && !model.document.securities.isEmpty
                  ? L10n.text(
                    "Adjust the search or show inactive securities under Settings → General.")
                  : L10n.text("Add a security or change the selection.")
              )
              .frame(maxHeight: .infinity, alignment: .top)
            } else {
              securityTable(rows)
            }
          }
        }
        .clipShape(RoundedRectangle(cornerRadius: WorkbenchStyle.panelCorner))
        .onChange(of: model.document.watchlists.map(\.id)) { _, ids in
          if !ids.contains(watchlist) { watchlist = "" }
        }
        .onChange(of: search) { _, _ in selectedIds = [] }
        .onChange(of: onlyInactive) { _, _ in selectedIds = [] }
        .onChange(of: visibility) { _, current in
          selectedIds = []
          if current != .all { onlyInactive = false }
        }
        .onChange(of: watchlist) { _, _ in selectedIds = [] }
        .confirmationDialog(
          L10n.text("Change security status?"),
          isPresented: Binding(
            get: { statusChange != nil }, set: { if !$0 { statusChange = nil } }),
          titleVisibility: .visible, presenting: statusChange
        ) { change in
          Button(change.action) { applyStatus(change) }
          Button(L10n.text("Cancel"), role: .cancel) {}
        } message: { change in
          Text(
            L10n.text("Selected securities affected: %@", String(change.ids.count))
          )
        }
      }
    }
  }

  @ViewBuilder private var filters: some View {
    SearchField(placeholder: L10n.text("Name, ISIN or ticker"), value: $search)
    if visibility == .all {
      Toggle(L10n.text("Inactive only"), isOn: $onlyInactive)
    }
    if !model.document.watchlists.isEmpty {
      Picker("Watchlist", selection: $watchlist) {
        Text(L10n.text("All")).tag("")
        ForEach(model.document.watchlists) { Text($0.name).tag($0.id) }
      }.frame(maxWidth: 205)
    }
  }

  private func securityTable(_ rows: [Security]) -> some View {
    Table(rows, selection: $selectedIds, sortOrder: $sortOrder) {
      TableColumn(L10n.text("Security"), sortUsing: .text("name", { $0.name })) { row in
        HStack {
          SymbolTile(name: row.name, code: row.ticker)
          VStack(alignment: .leading, spacing: 2) {
            Text(row.name).fontWeight(.medium).lineLimit(1)
            if let identifier = row.isin ?? row.wkn {
              Text(identifier).font(.caption2).foregroundStyle(.secondary)
            }
          }
        }
      }.width(min: 175, ideal: 250)
      TableColumn("Ticker", sortUsing: .text("ticker", { $0.ticker })) { row in
        Text(row.ticker ?? "—")
      }.width(min: 52, ideal: 70)
      TableColumn(L10n.text("Currency"), sortUsing: .text("currency", { $0.currency })) {
        Text($0.currency)
      }.width(min: 54, ideal: 65)
      TableColumn(
        L10n.text("Latest Quote"),
        sortUsing: .decimal("quote", financial: false, { lastPrice($0)?.value })
      ) { row in
        VStack(alignment: .leading, spacing: 2) {
          let price = lastPrice(row)
          Text(WorkbenchFormat.quote(price?.value, row.currency)).monospacedDigit()
          Text(WorkbenchFormat.dayLabel(price?.date)).font(.caption2).foregroundStyle(.secondary)
        }
      }.width(min: 83, ideal: 105)
      TableColumn(
        "Status",
        sortUsing: .text(
          "status", { $0.retired == true ? L10n.text("Inactive") : L10n.text("Active") })
      ) { row in StatusPill(active: row.retired != true) }.width(
        min: 58, ideal: 75)
      TableColumn(" ") { row in
        MoreActionsMenu(L10n.text("More actions for %@", row.name)) {
          Button(L10n.text("Open details")) { focusedId = row.id }
          Button(L10n.text("Edit")) { edit(.security(row)) }
        }
      }.width(34)
    }
    .contextMenu(forSelectionType: String.self) { ids in
      let selected = selectedSecurities(ids, visible: rows)
      selectionActions(selected)
    } primaryAction: { ids in
      if ids.count == 1 { focusedId = ids.first }
    }
    .onChange(of: rows.map(\.id)) { _, visible in selectedIds.formIntersection(visible) }
    .accessibilityHint(L10n.text("Use Shift or Command to select multiple securities."))
    .tableStyle(.inset(alternatesRowBackgrounds: true))
    .frame(minHeight: 120, maxHeight: .infinity)
  }

  @ViewBuilder private func selectionBar(_ rows: [Security]) -> some View {
    let selected = selectedSecurities(selectedIds, visible: rows)
    if !selected.isEmpty {
      HStack {
        Label(L10n.text("%@ selected", String(selected.count)), systemImage: "checkmark.circle")
          .font(.caption).foregroundStyle(.secondary)
        Spacer()
        SelectionQuoteUpdateMenu(
          model: model, securities: selected, title: L10n.text("Update quotes for selection"))
        Menu(L10n.text("Edit selection")) { selectionActions(selected) }
        Button(L10n.text("Clear selection")) { selectedIds = [] }.buttonStyle(.link)
      }
    } else if let watchlist = selectedWatchlist {
      let members = selectedSecurities(
        Set(watchlist.securityIds), visible: model.document.securities)
      HStack {
        Text(watchlist.name).font(.caption).foregroundStyle(.secondary)
        Spacer()
        SelectionQuoteUpdateMenu(
          model: model, securities: members, title: L10n.text("Update watchlist quotes"))
      }
    }
  }

  @ViewBuilder private func selectionActions(_ selected: [Security]) -> some View {
    let ids = Set(selected.map(\.id))
    if let security = selected.first, selected.count == 1 {
      Button(L10n.text("Open details")) { focusedId = security.id }
      SecurityBookingMenu(security: security, model: model, edit: edit)
      SecurityPlanButton(securityId: security.id, model: model, edit: edit)
    }
    if selected.contains(where: { $0.retired == true }) {
      Button(L10n.text("Activate …")) { requestStatus(ids, retired: false) }
    }
    if selected.contains(where: { $0.retired != true }) {
      Button(L10n.text("Set inactive …")) { requestStatus(ids, retired: true) }
    }
    if !ids.isEmpty && !model.document.watchlists.isEmpty {
      let targets = model.document.watchlists.filter { !ids.isSubset(of: Set($0.securityIds)) }
      if !targets.isEmpty {
        Menu(L10n.text("Add to watchlist")) {
          ForEach(targets) { list in
            Button(list.name) { updateWatchlist(ids, list: list, adding: true) }
          }
        }
      }
      let containing = model.document.watchlists.filter { !ids.isDisjoint(with: $0.securityIds) }
      if !containing.isEmpty {
        Menu(L10n.text("Remove from watchlist")) {
          ForEach(containing) { list in
            Button(list.name) { updateWatchlist(ids, list: list, adding: false) }
          }
        }
      }
    }
  }

  private func requestStatus(_ ids: Set<String>, retired: Bool) {
    statusChange = SecurityStatusChange(
      ids: ids, retired: retired, identity: model.documentIdentity)
  }

  private func applyStatus(_ change: SecurityStatusChange) {
    guard change.identity == model.documentIdentity else { return }
    mutateSelection(
      description: change.retired ? "Wertpapiere deaktiviert" : "Wertpapiere aktiviert"
    ) {
      try changeSecurityStatus(change.ids, retired: change.retired, in: &$0)
    }
  }

  private func updateWatchlist(_ ids: Set<String>, list: Watchlist, adding: Bool) {
    mutateSelection(description: "Watchlist \(list.name) geändert") {
      try changeWatchlistMembership(ids, watchlistId: list.id, adding: adding, in: &$0)
    }
  }

  private func mutateSelection(
    description: String, _ mutation: (inout PortfolioDocument) throws -> Int
  ) {
    var document = model.document
    do {
      if try mutation(&document) > 0 { model.saveDocument(document, description: description) }
    } catch { model.error = error.localizedDescription }
  }

  package init(
    model: FeatureModel, focusedId: Binding<String?>, edit: @escaping (NativeEditor) -> Void,
    initialSelection: Set<String> = [], initialQuotePeriod: ReportPeriod = .year
  ) {
    self.model = model
    self._focusedId = focusedId
    self.edit = edit
    _selectedIds = State(initialValue: initialSelection)
    self.initialQuotePeriod = initialQuotePeriod
  }
}

package struct SecurityPlanButton: View {
  package let securityId: String
  @ObservedObject package var model: FeatureModel
  package let edit: (NativeEditor) -> Void

  package var body: some View {
    let project = model.documentIdentity
    Button {
      let launch = SecurityPlanLaunch(securityId: securityId, project: project)
      guard model.databaseReady,
        launch.security(in: model.document, project: model.documentIdentity) != nil
      else { return }
      edit(.securityPlan(launch))
    } label: {
      Label(L10n.text("Create investment plan …"), systemImage: "calendar.badge.plus")
    }
  }

  package init(securityId: String, model: FeatureModel, edit: @escaping (NativeEditor) -> Void) {
    self.securityId = securityId
    self.model = model
    self.edit = edit
  }
}

package struct SecurityDetail: View {
  @Environment(\.hidesFinancialValues) private var hidesFinancialValues
  package let security: Security
  @ObservedObject package var model: FeatureModel
  package let back: () -> Void
  package let edit: (NativeEditor) -> Void
  @State private var interval: ReportPeriod
  @State private var customStartDate: Date
  @State private var customEndDate: Date

  private struct Quote: Identifiable {
    var id: String { price.date }
    let price: Price
  }

  private var historicalQuotes: [Quote] {
    let all = Dictionary(
      security.prices.map { ($0.date, $0) }, uniquingKeysWith: { _, latest in latest })
    return all.values.sorted { $0.date > $1.date }.map(Quote.init)
  }

  package var body: some View {
    Button(action: back) { Label(L10n.text("All securities"), systemImage: "chevron.left") }
      .buttonStyle(
        .link)
    PageTitle(
      title: security.name,
      subtitle: [security.isin, security.ticker, security.currency,
        security.wkn.map { "WKN: \($0)" }].compactMap { $0 }.joined(
        separator: " · ")
    ) {
      HStack {
        SecurityBookingMenu(security: security, model: model, edit: edit)
        SecurityPlanButton(securityId: security.id, model: model, edit: edit)
        let historical = canUpdateHistoricalQuotes(security)
        let latest = canUpdateLatestQuote(security)
        if historical || latest {
          QuoteUpdateMenu(
            historical: historical, latest: latest, disabled: model.busy || model.quoteUpdating
          ) {
            model.updateQuotes(securityId: security.id, mode: $0)
          }
        }
        Button {
          edit(.security(security))
        } label: {
          Label(L10n.text("Edit"), systemImage: "pencil")
        }
      }
    }
    if !hidesFinancialValues, let note = security.note, !note.isEmpty {
      Text(note).font(.subheadline).foregroundStyle(.secondary).textSelection(.enabled)
    }
    QuoteUpdateProgress(model: model)
    Panel {
      VStack(alignment: .leading, spacing: 12) {
        ViewThatFits(in: .horizontal) {
          HStack(alignment: .center, spacing: 22) {
            Text(L10n.text("Quote History")).font(.headline).accessibilityAddTraits(.isHeader)
            latestQuoteSummary
            Spacer(minLength: 12)
            quotePeriodPicker
          }
          VStack(alignment: .leading, spacing: 12) {
            PanelTitle(L10n.text("Quote History"))
            latestQuoteSummary
            quotePeriodPicker
          }
        }
        if interval == .custom {
          customQuoteDates
        }
        Text(security.prices.isEmpty ? L10n.text("No historical quotes")
          : L10n.text("Historical quotes in %@", security.currency))
          .font(.caption).foregroundStyle(.secondary)
        quoteChart
        latestQuoteDetails
        let feed = security.feed ?? "MANUAL"
        if feed != "MANUAL" {
          HStack {
            Text(quoteProviderTitle(feed)).font(.caption).foregroundStyle(.secondary)
            Spacer()
            if feed != discontinuedPortfolioReportFeed && !canUpdateHistoricalQuotes(security) {
              Text(L10n.text("Online updates are unavailable here")).font(.caption)
                .foregroundStyle(
                  .secondary)
            }
            if feed == "PP" && !model.ppSignedIn {
              Button(L10n.text("PP sign-in")) { model.selection = .settings }
                .buttonStyle(.link)
                .help(
                  L10n.text("A PP ID is required for quotes outside the free offering."))
            }
          }
        }
      }.padding(14)
    }
    SecurityPositionsPanel(model: model, security: security)
    Panel {
      VStack(alignment: .leading, spacing: 8) {
        let quotes = historicalQuotes
        PanelTitle(
          title: L10n.text("Historical Quotes"),
          subtitle: L10n.text("Entries: %@", String(quotes.count))
        ) {
          PriceCSVControls(security: security, model: model)
          Button {
            edit(.price(security, nil, target: .history))
          } label: {
            Label(L10n.text("Add quote"), systemImage: "plus")
          }.buttonStyle(.borderedProminent)
        }.padding([.top, .horizontal], 14)
        if quotes.isEmpty {
          EmptyPanel(
            L10n.text("No quotes"),
            L10n.text("Add a quote or import quote history from Portfolio Performance.")
          )
        } else {
          SortableTable(quotes) { sort in
            TableColumn(L10n.text("Date"), sortUsing: sort.text("date", { $0.price.date })) { row in
              Text(WorkbenchFormat.dayLabel(row.price.date)).monospacedDigit()
            }.width(min: 105, ideal: 150)
            TableColumn(
              L10n.text("Quote"),
              sortUsing: sort.decimal("quote", financial: false, { $0.price.value })
            ) { row in
              Text(WorkbenchFormat.quote(row.price.value, security.currency)).monospacedDigit()
            }
            TableColumn(" ") { row in
              EditButton(label: L10n.text("Edit historical quote")) {
                edit(.price(security, row.price, target: .history))
              }
            }.width(34)
          }.tableStyle(.inset(alternatesRowBackgrounds: true)).frame(
            height: tableHeight(quotes.count, maxHeight: 315))
        }
      }
    }
    if !security.prices.isEmpty { QuoteQualityPanel(security: security, model: model) }
    SecurityBookingHistory(model: model, security: security, edit: edit)
    SecurityEventsPanel(security: security, model: model)
  }

  // Display only: a separate latest quote never becomes a historical record.
  private var displayedQuote: Price? {
    security.latest ?? historicalQuotes.first?.price
  }

  private var displayedQuoteLabel: String {
    security.latest == nil ? L10n.text("Last historical quote") : L10n.text("Latest Quote")
  }

  private var latestQuoteSummary: some View {
    VStack(alignment: .leading, spacing: 3) {
      Text(displayedQuoteLabel).font(.caption).foregroundStyle(.secondary)
      if let quote = displayedQuote {
        Text(WorkbenchFormat.quote(quote.value, security.currency))
          .font(.title2.weight(.semibold)).monospacedDigit()
        Text(WorkbenchFormat.dayLabel(quote.date) + " · "
          + quoteProviderTitle(security.latest == nil
            ? security.feed ?? "MANUAL" : latestQuoteFeed(for: security)))
          .font(.caption).foregroundStyle(.secondary)
      } else {
        Text(L10n.text("No quotes")).foregroundStyle(.secondary)
      }
    }.accessibilityElement(children: .combine)
      .accessibilityIdentifier("security.chart-latest-quote")
  }

  private var quotePeriodPicker: some View {
    Picker(L10n.text("Quote period"), selection: $interval) {
      Text(L10n.text("1M")).tag(ReportPeriod.month)
      Text(L10n.text("3M")).tag(ReportPeriod.quarter)
      Text(L10n.text("YTD")).tag(ReportPeriod.yearToDate)
      Text(L10n.text("Year")).tag(ReportPeriod.year)
      Text(L10n.text("All Time", key: "period.all")).tag(ReportPeriod.all)
      Text(L10n.text("Custom")).tag(ReportPeriod.custom)
    }.pickerStyle(.segmented).labelsHidden().frame(width: 380)
      .accessibilityIdentifier("security.chart-period")
  }

  private var customQuoteDates: some View {
    ViewThatFits(in: .horizontal) {
      HStack(spacing: 16) { customStartPicker; customEndPicker }
      VStack(alignment: .leading, spacing: 8) { customStartPicker; customEndPicker }
    }
  }

  private var customStartPicker: some View {
    DatePicker(L10n.text("From"), selection: $customStartDate,
      in: ...customEndDate, displayedComponents: .date)
      .fixedSize()
      .accessibilityIdentifier("security.chart-from")
  }

  private var customEndPicker: some View {
    DatePicker(L10n.text("To"), selection: $customEndDate,
      in: customStartDate..., displayedComponents: .date)
      .fixedSize()
      .accessibilityIdentifier("security.chart-to")
  }

  private var quoteDateRange: ClosedRange<Date>? {
    let calendar = WorkbenchFormat.calendar
    let end = (security.prices + [security.latest].compactMap { $0 })
      .compactMap { WorkbenchFormat.day($0.date) }.max() ?? calendar.startOfDay(for: Date())
    let start: Date
    switch interval {
    case .month:
      start = calendar.date(byAdding: .month, value: -1, to: end) ?? end
    case .quarter:
      start = calendar.date(byAdding: .month, value: -3, to: end) ?? end
    case .yearToDate:
      start = calendar.date(from: calendar.dateComponents([.year], from: end)) ?? end
    case .year:
      start = calendar.date(byAdding: .year, value: -1, to: end) ?? end
    case .all:
      return nil
    case .custom:
      let from = calendar.startOfDay(for: customStartDate)
      let to = calendar.startOfDay(for: customEndDate)
      return min(from, to)...max(from, to)
    }
    return start...end
  }

  @ViewBuilder private var latestQuoteDetails: some View {
    if security.latest != nil, let details = security.latestDetails {
      LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), alignment: .leading)], alignment: .leading) {
        if let high = details.high {
          LabeledContent(L10n.text("Daily high")) {
            Text(WorkbenchFormat.quote(high, security.currency))
          }.fixedSize(horizontal: true, vertical: false)
        }
        if let low = details.low {
          LabeledContent(L10n.text("Daily low")) {
            Text(WorkbenchFormat.quote(low, security.currency))
          }.fixedSize(horizontal: true, vertical: false)
        }
        if let volume = details.volume {
          LabeledContent(L10n.text("Volume")) {
            Text(WorkbenchFormat.number(volume))
          }.fixedSize(horizontal: true, vertical: false)
        }
      }.font(.caption).foregroundStyle(.secondary).monospacedDigit()
    }
    if let latest = security.latest, security.prices.contains(where: { $0.date == latest.date }) {
      Text(L10n.text("A historical quote is also saved for this date."))
        .font(.caption).foregroundStyle(.secondary)
    }
    if latestQuoteFeed(for: security) == "PP", security.feed != "PP", !model.ppSignedIn {
      Button(L10n.text("PP sign-in")) { model.selection = .settings }
        .buttonStyle(.link)
        .help(L10n.text("A PP ID is required for quotes outside the free offering."))
    }
  }

  private func chartPoint(_ price: Price) -> PriceHistoryChart.Point? {
    guard let day = WorkbenchFormat.day(price.date),
      let decimal = WorkbenchFormat.decimal(price.value) else { return nil }
    let value = NSDecimalNumber(decimal: decimal).doubleValue
    guard value.isFinite else { return nil }
    return PriceHistoryChart.Point(date: day, value: value,
      detail: WorkbenchFormat.quote(price.value, security.currency))
  }

  private var quoteChart: some View {
    let range = quoteDateRange
    let points = historicalQuotes.reversed().compactMap { chartPoint($0.price) }
      .filter { range?.contains($0.date) ?? true }
    return PriceHistoryChart(
      points: points, valueLabel: L10n.text("Quote"),
      chartLabel: L10n.text("Quote History"), height: 250
    )
    .id(security.id)
    .id(interval)
    .id(range)
  }

  package init(
    security: Security, model: FeatureModel, back: @escaping () -> Void,
    edit: @escaping (NativeEditor) -> Void, initialPeriod: ReportPeriod = .year
  ) {
    self.security = security
    self.model = model
    self.back = back
    self.edit = edit
    _interval = State(initialValue: initialPeriod)
    let end = (security.prices + [security.latest].compactMap { $0 })
      .compactMap { WorkbenchFormat.day($0.date) }.max()
      ?? WorkbenchFormat.calendar.startOfDay(for: Date())
    _customEndDate = State(initialValue: end)
    _customStartDate = State(initialValue:
      WorkbenchFormat.calendar.date(byAdding: .year, value: -1, to: end) ?? end)
  }
}
