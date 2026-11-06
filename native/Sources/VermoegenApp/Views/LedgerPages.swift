import Foundation
import PortfolioCore
import PortfolioMarketData
import SwiftUI

struct SecuritiesPage: View {
  @ObservedObject var model: AppModel
  @Environment(\.assetVisibility) private var visibility
  @Binding var focusedId: String?
  let edit: (NativeEditor) -> Void
  @State private var search = ""
  @State private var tab = "list"
  @State private var onlyInactive = false
  @State private var watchlist = ""
  @State private var discovering = false
  @State private var selectedIds: Set<String> = []
  @State private var statusChange: SecurityStatusChange?
  @State private var sortOrder = [KeyPathComparator(\Security.name, comparator: .localizedStandard)]

  private struct SecurityStatusChange {
    let ids: Set<String>
    let retired: Bool
    let identity: UUID

    var action: String { retired ? L10n.text("Inaktiv setzen") : L10n.text("Aktivieren") }
  }

  private var selectedWatchlist: Watchlist? {
    model.document.watchlists.first { $0.id == watchlist }
  }

  private var filtered: [Security] {
    let status: AssetVisibility = visibility == .all && onlyInactive ? .inactive : visibility
    let membership = selectedWatchlist.map {
      Set($0.securityIds)
    }
    return model.document.securities.filter { security in
      let match =
        search.isEmpty
        || [security.name, security.isin, security.wkn, security.ticker].compactMap { $0 }.contains
        { $0.localizedStandardContains(search) }
      return match && status.includes(retired: security.retired)
        && (membership?.contains(security.id) ?? true)
    }.sorted(using: sortOrder)
  }

  var body: some View {
    if let focusedId, let security = model.document.securities.first(where: { $0.id == focusedId })
    {
      SecurityDetail(security: security, model: model, back: { self.focusedId = nil }, edit: edit)
    } else {
      PageTitle(
        title: L10n.text("Wertpapiere"), subtitle: L10n.text("Stammdaten, Kurse und Bestände.")
      ) {
        HStack {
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
            Label(L10n.text("Wertpapiere suchen …"), systemImage: "magnifyingglass")
          }
          .sheet(isPresented: $discovering) {
            SecurityDiscoverySheet(model: model, openExisting: { focusedId = $0 })
          }
          Button {
            edit(.security(nil))
          } label: {
            Label(L10n.text("Wertpapier hinzufügen"), systemImage: "plus")
          }
          .buttonStyle(.borderedProminent)
        }
      }
      QuoteUpdateProgress(model: model)
      DataWarnings(title: L10n.text("Hinweise zum Kursabruf"), messages: model.quoteWarnings)
      DividendUpdateStatus(model: model)
      Picker(L10n.text("Ansicht"), selection: $tab) {
        Text(L10n.text("Stammdaten")).tag("list")
        Text(L10n.text("Bestände")).tag("positions")
      }.pickerStyle(.segmented).labelsHidden().frame(maxWidth: 260)
      if tab == "positions" {
        DataWarnings(
          title: L10n.text("Bewertungshinweise"), messages: valuationWarnings(model.overview))
        Panel {
          VStack(alignment: .leading, spacing: 9) {
            PanelTitle(
              title: L10n.text("Offene Positionen"),
              subtitle: L10n.text("Bestände zum Bewertungsstichtag")
            ) {
              ReportScopePicker(model: model)
            }
            .padding([.horizontal, .top], 14)
            HoldingsTable(
              holdings: model.overview?.holdings ?? [], document: model.document,
              onSecurity: { focusedId = $0 })
          }
        }
      } else {
        Panel {
          VStack(alignment: .leading, spacing: 9) {
            let rows = filtered
            PanelTitle(
              L10n.text("Wertpapierverzeichnis"),
              L10n.text(
                "%@ von %@ Wertpapieren", String(rows.count),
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
                  ? L10n.text("Keine Wertpapiere") : L10n.text("Keine passenden Wertpapiere"),
                visibility == .active && !model.document.securities.isEmpty
                  ? L10n.text("Passe die Suche an oder blende inaktive Wertpapiere unter Einstellungen → Allgemein ein.")
                  : L10n.text("Lege ein Wertpapier an oder ändere die Auswahl."))
            } else {
              securityTable(rows)
            }
          }
        }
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
          L10n.text("Wertpapierstatus ändern?"),
          isPresented: Binding(
            get: { statusChange != nil }, set: { if !$0 { statusChange = nil } }),
          titleVisibility: .visible, presenting: statusChange
        ) { change in
          Button(change.action) { applyStatus(change) }
          Button(L10n.text("Abbrechen"), role: .cancel) {}
        } message: { change in
          Text(
            L10n.text("Die Änderung betrifft %@ ausgewählte Wertpapiere.", String(change.ids.count))
          )
        }
      }
    }
  }

  @ViewBuilder private var filters: some View {
    SearchField(placeholder: L10n.text("Name, ISIN oder Ticker"), value: $search)
    if visibility == .all {
      Toggle(L10n.text("Nur inaktive"), isOn: $onlyInactive)
    }
    if !model.document.watchlists.isEmpty {
      Picker("Watchlist", selection: $watchlist) {
        Text(L10n.text("Alle")).tag("")
        ForEach(model.document.watchlists) { Text($0.name).tag($0.id) }
      }.frame(maxWidth: 205)
    }
  }

  private func securityTable(_ rows: [Security]) -> some View {
    Table(rows, selection: $selectedIds, sortOrder: $sortOrder) {
      TableColumn(L10n.text("Wertpapier"), value: \.name) { row in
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
      TableColumn("Ticker") { row in Text(row.ticker ?? "—") }.width(min: 52, ideal: 70)
      TableColumn(L10n.text("Währung"), value: \.currency).width(min: 54, ideal: 65)
      TableColumn(L10n.text("Letzter Kurs")) { row in
        VStack(alignment: .leading, spacing: 2) {
          let price = lastPrice(row)
          FinancialValue(WorkbenchFormat.quote(price?.value, row.currency)).monospacedDigit()
          Text(WorkbenchFormat.dayLabel(price?.date)).font(.caption2).foregroundStyle(.secondary)
        }
      }.width(min: 83, ideal: 105)
      TableColumn("Status") { row in StatusPill(active: row.retired != true) }.width(
        min: 58, ideal: 75)
      TableColumn(" ") { row in
        HStack {
          Button {
            focusedId = row.id
          } label: {
            Image(systemName: "chevron.right")
          }
          .buttonStyle(.borderless).help(L10n.text("Details öffnen"))
          .accessibilityLabel(L10n.text("Details zu %@ öffnen", row.name))
          EditButton(label: L10n.text("%@ bearbeiten", row.name)) { edit(.security(row)) }
        }
      }.width(58)
    }
    .contextMenu(forSelectionType: String.self) { ids in
      let selected = selectedSecurities(ids, visible: rows)
      selectionActions(selected)
    } primaryAction: { ids in
      if ids.count == 1 { focusedId = ids.first }
    }
    .onChange(of: rows.map(\.id)) { _, visible in selectedIds.formIntersection(visible) }
    .accessibilityHint(L10n.text("Mit Umschalt oder Befehl mehrere Wertpapiere auswählen."))
    .tableStyle(.inset(alternatesRowBackgrounds: true))
    .frame(height: tableHeight(rows.count, rowHeight: 38))
  }

  @ViewBuilder private func selectionBar(_ rows: [Security]) -> some View {
    let selected = selectedSecurities(selectedIds, visible: rows)
    if !selected.isEmpty {
      HStack {
        Label(L10n.text("%@ ausgewählt", String(selected.count)), systemImage: "checkmark.circle")
          .font(.caption).foregroundStyle(.secondary)
        Spacer()
        SelectionQuoteUpdateMenu(
          model: model, securities: selected, title: L10n.text("Kurse der Auswahl aktualisieren"))
        Menu(L10n.text("Auswahl bearbeiten")) { selectionActions(selected) }
        Button(L10n.text("Auswahl aufheben")) { selectedIds = [] }.buttonStyle(.link)
      }
    } else if let watchlist = selectedWatchlist {
      let members = selectedSecurities(
        Set(watchlist.securityIds), visible: model.document.securities)
      HStack {
        Text(watchlist.name).font(.caption).foregroundStyle(.secondary)
        Spacer()
        SelectionQuoteUpdateMenu(
          model: model, securities: members, title: L10n.text("Kurse der Watchlist aktualisieren"))
      }
    }
  }

  @ViewBuilder private func selectionActions(_ selected: [Security]) -> some View {
    let ids = Set(selected.map(\.id))
    if let security = selected.first, selected.count == 1 {
      Button(L10n.text("Details öffnen")) { focusedId = security.id }
      SecurityBookingMenu(security: security, model: model, edit: edit)
      SecurityPlanButton(securityId: security.id, model: model, edit: edit)
    }
    if selected.contains(where: { $0.retired == true }) {
      Button(L10n.text("Aktivieren …")) { requestStatus(ids, retired: false) }
    }
    if selected.contains(where: { $0.retired != true }) {
      Button(L10n.text("Inaktiv setzen …")) { requestStatus(ids, retired: true) }
    }
    if !ids.isEmpty && !model.document.watchlists.isEmpty {
      let targets = model.document.watchlists.filter { !ids.isSubset(of: Set($0.securityIds)) }
      if !targets.isEmpty {
        Menu(L10n.text("Zu Watchlist hinzufügen")) {
          ForEach(targets) { list in
            Button(list.name) { updateWatchlist(ids, list: list, adding: true) }
          }
        }
      }
      let containing = model.document.watchlists.filter { !ids.isDisjoint(with: $0.securityIds) }
      if !containing.isEmpty {
        Menu(L10n.text("Aus Watchlist entfernen")) {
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
}

private func lastPrice(_ security: Security) -> Price? {
  let lastHistorical = security.prices.max { $0.date < $1.date }
  if let latest = security.latest, latest.date >= (lastHistorical?.date ?? "") { return latest }
  return lastHistorical
}

struct SearchField: View {
  let placeholder: String
  @Binding var value: String
  var body: some View {
    HStack(spacing: 5) {
      Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
      TextField(placeholder, text: $value).textFieldStyle(.plain)
      if !value.isEmpty {
        Button {
          value = ""
        } label: {
          Image(systemName: "xmark.circle.fill")
        }
        .buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel(
          L10n.text("Suche leeren"))
      }
    }.padding(6).background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 6))
      .frame(minWidth: 135, idealWidth: 220, maxWidth: 290)
  }
}

struct StatusPill: View {
  let active: Bool
  var body: some View {
    Text(active ? L10n.text("Aktiv") : L10n.text("Inaktiv")).font(.caption2.weight(.medium))
      .foregroundStyle(active ? WorkbenchStyle.teal : Color.secondary)
      .padding(.horizontal, 5).padding(.vertical, 2)
      .background(
        (active ? WorkbenchStyle.teal : Color.secondary).opacity(0.11),
        in: RoundedRectangle(cornerRadius: 4))
  }
}

struct EditButton: View {
  let label: String
  let action: () -> Void
  var body: some View {
    Button(action: action) { Image(systemName: "pencil") }.buttonStyle(.borderless).help(label)
      .accessibilityLabel(label)
  }
}

func tableHeight(_ count: Int, rowHeight: CGFloat = 30, maxHeight: CGFloat = 490) -> CGFloat {
  min(maxHeight, max(68, CGFloat(count) * rowHeight + 35))
}

private struct SecurityPlanButton: View {
  let securityId: String
  @ObservedObject var model: AppModel
  let edit: (NativeEditor) -> Void

  var body: some View {
    let project = model.documentIdentity
    Button {
      let launch = SecurityPlanLaunch(securityId: securityId, project: project)
      guard model.databaseReady,
        launch.security(in: model.document, project: model.documentIdentity) != nil
      else { return }
      edit(.securityPlan(launch))
    } label: {
      Label(L10n.text("Sparplan anlegen …"), systemImage: "calendar.badge.plus")
    }
  }
}

private struct SecurityDetail: View {
  @Environment(\.hidesFinancialValues) private var hidesFinancialValues
  let security: Security
  @ObservedObject var model: AppModel
  let back: () -> Void
  let edit: (NativeEditor) -> Void
  @State private var interval = "year"

  private struct Quote: Identifiable {
    var id: String { price.date }
    let price: Price
  }

  private var historicalQuotes: [Quote] {
    let all = Dictionary(
      security.prices.map { ($0.date, $0) }, uniquingKeysWith: { _, latest in latest })
    return all.values.sorted { $0.date > $1.date }.map(Quote.init)
  }

  var body: some View {
    Button(action: back) { Label(L10n.text("Alle Wertpapiere"), systemImage: "chevron.left") }
      .buttonStyle(
        .link)
    PageTitle(
      title: security.name,
      subtitle: [security.isin, security.ticker, security.currency].compactMap { $0 }.joined(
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
          Label(L10n.text("Bearbeiten"), systemImage: "pencil")
        }
      }
    }
    Panel {
      VStack(alignment: .leading, spacing: 10) {
        HStack(spacing: 22) {
          let newest = lastPrice(security)
          LabeledContent(L10n.text("Kursstand")) {
            FinancialValue(WorkbenchFormat.quote(newest?.value, security.currency))
          }.fixedSize(horizontal: true, vertical: false)
          Text(WorkbenchFormat.dayLabel(newest?.date))
          if let wkn = security.wkn { Text("WKN: \(wkn)") }
          StatusPill(active: security.retired != true)
        }.font(.subheadline).monospacedDigit()
        if !hidesFinancialValues, let note = security.note, !note.isEmpty {
          Text(note).foregroundStyle(.secondary).textSelection(.enabled)
        }
      }.padding(13)
    }
    latestPanel
    SecurityPositionsPanel(model: model, security: security)
    QuoteUpdateProgress(model: model)
    Panel {
      VStack(alignment: .leading, spacing: 12) {
        PanelTitle(
          title: L10n.text("Kursverlauf"),
          subtitle: L10n.text("Historische Kurse in %@", security.currency)
        ) {
          Picker(L10n.text("Kurszeitraum"), selection: $interval) {
            Text(L10n.text("1 J")).tag("year")
            Text(L10n.text("Gesamt", key: "period.all")).tag("all")
          }.pickerStyle(.segmented).labelsHidden().frame(width: 110)
        }
        quoteChart
        let feed = security.feed ?? "MANUAL"
        if feed != "MANUAL" {
          HStack {
            Text(quoteProviderTitle(feed)).font(.caption).foregroundStyle(.secondary)
            Spacer()
            if feed != discontinuedPortfolioReportFeed && !canUpdateHistoricalQuotes(security) {
              Text(L10n.text("Online-Abruf hier noch nicht verfügbar")).font(.caption)
                .foregroundStyle(
                  .secondary)
            }
            if feed == "PP" && !model.ppSignedIn {
              Button(L10n.text("PP-Anmeldung")) { model.selection = .settings }
                .buttonStyle(.link)
                .help(
                  L10n.text("Für Kurse außerhalb des freien Angebots ist eine PP-ID erforderlich."))
            }
          }
        }
        DataWarnings(title: L10n.text("Hinweise zum Kursabruf"), messages: model.quoteWarnings)
      }.padding(14)
    }
    Panel {
      VStack(alignment: .leading, spacing: 8) {
        let quotes = historicalQuotes
        PanelTitle(
          title: L10n.text("Historische Kurse"),
          subtitle: L10n.text("%@ Einträge", String(quotes.count))
        ) {
          PriceCSVControls(security: security, model: model)
          Button {
            edit(.price(security, nil, target: .history))
          } label: {
            Label(L10n.text("Kurs erfassen"), systemImage: "plus")
          }.buttonStyle(.borderedProminent)
        }.padding([.top, .horizontal], 14)
        if quotes.isEmpty {
          EmptyPanel(
            L10n.text("Keine Kurse"),
            L10n.text("Erfasse einen Kurs oder importiere Kurshistorien aus Portfolio Performance.")
          )
        } else {
          Table(quotes) {
            TableColumn(L10n.text("Datum")) { row in
              Text(WorkbenchFormat.dayLabel(row.price.date)).monospacedDigit()
            }.width(min: 105, ideal: 150)
            TableColumn(L10n.text("Kurs")) { row in
              FinancialValue(WorkbenchFormat.quote(row.price.value, security.currency)).monospacedDigit()
            }
            TableColumn(" ") { row in
              EditButton(label: L10n.text("Historischen Kurs bearbeiten")) {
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

  private var latestPanel: some View {
    Panel {
      VStack(alignment: .leading, spacing: 8) {
        let feed = latestQuoteFeed(for: security)
        let label = quoteProviderTitle(feed)
        PanelTitle(
          title: L10n.text("Letzter Kurs"),
          subtitle: L10n.text("Separat gespeicherter Kurswert · %@", label)
        ) {
          Button {
            edit(.price(security, security.latest, target: .latest))
          } label: {
            Label(
              security.latest == nil
                ? L10n.text("Letzten Kurs erfassen") : L10n.text("Letzten Kurs bearbeiten"),
              systemImage: security.latest == nil ? "plus" : "pencil")
          }
        }
        if let latest = security.latest {
          HStack(spacing: 10) {
            FinancialValue(WorkbenchFormat.quote(latest.value, security.currency))
              .font(.headline).monospacedDigit()
            Text(WorkbenchFormat.dayLabel(latest.date)).font(.caption).foregroundStyle(.secondary)
          }.accessibilityElement(children: .combine)
          if let details = security.latestDetails {
            HStack(spacing: 16) {
              if let high = details.high {
                LabeledContent(L10n.text("Tageshoch")) {
                  FinancialValue(WorkbenchFormat.quote(high, security.currency))
                }.fixedSize(horizontal: true, vertical: false)
              }
              if let low = details.low {
                LabeledContent(L10n.text("Tagestief")) {
                  FinancialValue(WorkbenchFormat.quote(low, security.currency))
                }.fixedSize(horizontal: true, vertical: false)
              }
              if let volume = details.volume {
                LabeledContent(L10n.text("Volumen")) {
                  FinancialValue(WorkbenchFormat.number(volume))
                }.fixedSize(horizontal: true, vertical: false)
              }
            }.font(.caption).foregroundStyle(.secondary).monospacedDigit()
          }
          if security.prices.contains(where: { $0.date == latest.date }) {
            Text(L10n.text("Für diesen Tag ist zusätzlich ein historischer Kurs gespeichert."))
              .font(.caption).foregroundStyle(.secondary)
          }
        } else {
          Text(L10n.text("Kein separater letzter Kurs vorhanden.")).font(.caption).foregroundStyle(
            .secondary)
        }
        if feed == "PP" && security.feed != "PP" && !model.ppSignedIn {
          Button(L10n.text("PP-Anmeldung")) { model.selection = .settings }
            .buttonStyle(.link)
            .help(L10n.text("Für Kurse außerhalb des freien Angebots ist eine PP-ID erforderlich."))
        }
      }.padding(14)
    }
  }

  private var quoteChart: some View {
    let quotes = historicalQuotes
    let end = WorkbenchFormat.day(quotes.first?.price.date) ?? Date()
    let from =
      WorkbenchFormat.calendar.date(byAdding: .year, value: -1, to: end).map(WorkbenchFormat.iso)
      ?? ""
    let points: [PriceHistoryChart.Point] = quotes.reversed().compactMap { quote in
      guard interval == "all" || quote.price.date >= from,
        let day = WorkbenchFormat.day(quote.price.date),
        let decimal = WorkbenchFormat.decimal(quote.price.value)
      else { return nil }
      let value = NSDecimalNumber(decimal: decimal).doubleValue
      guard value.isFinite else { return nil }
      return PriceHistoryChart.Point(
        date: day, value: value, detail: WorkbenchFormat.quote(quote.price.value, security.currency))
    }
    return PriceHistoryChart(
      points: points, valueLabel: L10n.text("Kurs"),
      chartLabel: L10n.text("Historischer Kursverlauf"), height: 215
    )
    .id(security.id)
    .id(interval)
  }
}

struct AccountsPage: View {
  @ObservedObject var model: AppModel
  @Environment(\.assetVisibility) private var visibility
  let edit: (NativeEditor) -> Void
  let openDetail: (LedgerDetailTarget) -> Void
  let openBookings: (LedgerDetailTarget) -> Void
  @State private var completed: Key?
  @State private var report: LedgerBalancesReport?
  @State private var error: String?

  private struct Key: Equatable {
    let document: DocumentStamp
    let date: String
  }

  private enum LedgerRow<Entry: Identifiable>: Identifiable {
    case entry(Entry)
    case total

    enum ID: Hashable {
      case entry(Entry.ID)
      case total
    }

    var id: ID {
      switch self {
      case .entry(let entry): .entry(entry.id)
      case .total: .total
      }
    }

    var value: Entry? {
      if case .entry(let entry) = self { return entry }
      return nil
    }
  }

  private var key: Key {
    Key(document: DocumentStamp(model), date: AppModel.day(model.valuationDate))
  }

  var body: some View {
    let key = key
    let report = completed == key ? report : nil
    let currency = model.document.baseCurrency
    let accounts = visibility.accounts(in: model.document)
    let portfolios = visibility.portfolios(in: model.document)
    PageTitle(
      L10n.text("Konten & Depots"),
      L10n.text("Kontosalden und Depotwerte zum gewählten Stichtag."))
    if completed == key, let error {
      DataWarnings(title: L10n.text("Salden konnten nicht berechnet werden"), messages: [error])
    }
    Panel {
      VStack(alignment: .leading, spacing: 8) {
        PanelTitle(
          title: L10n.text("Konten"),
          subtitle: L10n.text("Salden in Kontowährung · Gesamtsaldo inklusive inaktiver Konten")
        ) {
          Button {
            edit(.account(nil))
          } label: {
            Label(L10n.text("Konto hinzufügen"), systemImage: "plus")
          }
        }.padding([.top, .horizontal], 14)
        if model.document.accounts.isEmpty {
          EmptyPanel(
            L10n.text("Keine Konten"),
            L10n.text("Lege ein Konto für Einlagen, Erträge oder Wertpapierkäufe an."),
            symbol: "building.columns")
        } else {
          if accounts.isEmpty {
            EmptyPanel(
              L10n.text("Keine aktiven Konten"),
              L10n.text("Inaktive Konten kannst du unter Einstellungen → Allgemein einblenden."),
              symbol: "building.columns")
          }
          if let report, report.cashValue == nil {
            balanceNotice(L10n.text("Für den Gesamtsaldo fehlen Wechselkurse zum Stichtag."))
          }
          accountTable(accounts, report: report, currency: currency, loading: completed != key)
        }
      }
    }
    Panel {
      VStack(alignment: .leading, spacing: 8) {
        PanelTitle(
          title: L10n.text("Depots"),
          subtitle: L10n.text(
            "Wertpapierbestand ohne Verrechnungskonto · Gesamtsaldo inklusive inaktiver Depots")
        ) {
          Button {
            edit(.portfolio(nil))
          } label: {
            Label(L10n.text("Depot hinzufügen"), systemImage: "plus")
          }
        }.padding([.top, .horizontal], 14)
        if model.document.portfolios.isEmpty {
          EmptyPanel(
            L10n.text("Keine Depots"),
            L10n.text("Lege ein Depot an, um Wertpapierpositionen zu verwalten."),
            symbol: "tray.full")
        } else {
          if portfolios.isEmpty {
            EmptyPanel(
              L10n.text("Keine aktiven Depots"),
              L10n.text("Inaktive Depots kannst du unter Einstellungen → Allgemein einblenden."),
              symbol: "tray.full")
          }
          if let report, report.portfolioTotal == nil {
            balanceNotice(
              L10n.text("Für den Gesamtsaldo fehlen Kurse oder Wechselkurse zum Stichtag."))
          }
          portfolioTable(portfolios, report: report, currency: currency, loading: completed != key)
        }
      }
    }
    .task(id: key) { await load(key) }
  }

  private func accountTable(
    _ accounts: [Account], report: LedgerBalancesReport?, currency: String, loading: Bool
  ) -> some View {
    let rows = accounts.map(LedgerRow<Account>.entry) + [.total]
    return Table(rows) {
      TableColumn(L10n.text("Konto")) { row in
        if let account = row.value {
          Button {
            openDetail(.account(account.id))
          } label: {
            Label(account.name, systemImage: "building.columns")
          }.buttonStyle(.plain)
        } else {
          Text(L10n.text("Gesamtsaldo")).fontWeight(.semibold)
        }
      }.width(min: 130, ideal: 220)
      TableColumn(L10n.text("Währung")) { row in
        Text(row.value?.currency ?? currency).fontWeight(row.value == nil ? .semibold : .regular)
      }.width(min: 62, ideal: 82)
      TableColumn(L10n.text("Saldo")) { row in
        if let account = row.value {
          FinancialValue(WorkbenchFormat.money(report?.accountBalances[account.id], account.currency))
            .monospacedDigit()
        } else {
          totalBalance(report?.cashValue, currency: currency, loading: loading)
        }
      }.width(min: 90, ideal: 125)
      TableColumn(L10n.text("Status")) { row in
        if let account = row.value { StatusPill(active: account.retired != true) }
      }.width(min: 65, ideal: 76)
      TableColumn(" ") { row in
        if let account = row.value {
          ledgerActions(.account(account.id), name: account.name, editor: .account(account))
        }
      }.width(min: 51, ideal: 62)
    }.tableStyle(.inset(alternatesRowBackgrounds: true)).frame(height: balanceTableHeight(rows.count))
  }

  private func portfolioTable(
    _ portfolios: [Portfolio], report: LedgerBalancesReport?, currency: String, loading: Bool
  ) -> some View {
    let names = Dictionary(
      model.document.accounts.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
    let rows = portfolios.map(LedgerRow<Portfolio>.entry) + [.total]
    return Table(rows) {
      TableColumn(L10n.text("Depot")) { row in
        if let portfolio = row.value {
          Button {
            openDetail(.portfolio(portfolio.id))
          } label: {
            Label(portfolio.name, systemImage: "tray.full")
          }.buttonStyle(.plain)
        } else {
          Text(L10n.text("Gesamtsaldo")).fontWeight(.semibold)
        }
      }.width(min: 130, ideal: 220)
      TableColumn(L10n.text("Währung")) { row in
        Text(currency).fontWeight(row.value == nil ? .semibold : .regular)
      }.width(min: 62, ideal: 82)
      TableColumn(L10n.text("Saldo")) { row in
        if let portfolio = row.value {
          FinancialValue(WorkbenchFormat.money(report?.portfolioValues[portfolio.id], currency))
            .monospacedDigit()
        } else {
          totalBalance(report?.portfolioTotal, currency: currency, loading: loading)
        }
      }.width(min: 90, ideal: 125)
      TableColumn(L10n.text("Verrechnungskonto")) { row in
        if let portfolio = row.value {
          Text(portfolio.referenceAccountId.flatMap { names[$0] } ?? "—")
        }
      }.width(min: 112, ideal: 174)
      TableColumn(L10n.text("Status")) { row in
        if let portfolio = row.value { StatusPill(active: portfolio.retired != true) }
      }.width(min: 65, ideal: 76)
      TableColumn(" ") { row in
        if let portfolio = row.value {
          ledgerActions(.portfolio(portfolio.id), name: portfolio.name, editor: .portfolio(portfolio))
        }
      }.width(min: 51, ideal: 62)
    }.tableStyle(.inset(alternatesRowBackgrounds: true)).frame(height: balanceTableHeight(rows.count))
  }

  @ViewBuilder private func totalBalance(_ value: String?, currency: String, loading: Bool)
    -> some View
  {
    if loading {
      ProgressView().controlSize(.small).accessibilityLabel(L10n.text("Gesamtsaldo wird berechnet"))
    } else {
      FinancialValue(WorkbenchFormat.money(value, currency)).monospacedDigit().fontWeight(.semibold)
    }
  }

  private func balanceNotice(_ message: String) -> some View {
    Text(message).font(.caption).foregroundStyle(.secondary).padding(.horizontal, 14)
  }

  private func balanceTableHeight(_ rowCount: Int) -> CGFloat {
    // Match the compact rows so the table doesn't draw stripes below the total.
    tableHeight(rowCount, rowHeight: 25)
  }

  private func load(_ key: Key) async {
    let document = model.document
    do {
      let result = try await calculateReport {
        try calculateLedgerBalances(document: document, date: key.date)
      }
      guard !Task.isCancelled, key == self.key else { return }
      report = result
      error = nil
    } catch {
      guard !Task.isCancelled, key == self.key else { return }
      report = nil
      self.error = error.localizedDescription
    }
    completed = key
  }

  private func ledgerActions(
    _ target: LedgerDetailTarget, name: String, editor: NativeEditor
  ) -> some View {
    HStack(spacing: 9) {
      Button {
        openBookings(target)
      } label: {
        Image(systemName: "list.bullet.rectangle")
      }.buttonStyle(.borderless)
        .help(L10n.text("Buchungen öffnen"))
        .accessibilityLabel(L10n.text("Buchungen für %@ öffnen", name))
      EditButton(label: L10n.text("%@ bearbeiten", name)) { edit(editor) }
    }
  }
}

struct BookingTable: View {
  @Environment(\.hidesFinancialValues) private var hidesFinancialValues
  let rows: [PortfolioCore.Transaction]
  let document: PortfolioDocument
  var selection: Binding<Set<String>>? = nil
  var order: Binding<[KeyPathComparator<PortfolioCore.Transaction>]>? = nil
  var counterpartNames: [String: String] = [:]
  var duplicate: ((String) -> Void)? = nil
  let edit: (PortfolioCore.Transaction) -> Void
  @State private var localSelection: Set<String> = []
  @State private var localSortOrder = [
    KeyPathComparator(\PortfolioCore.Transaction.date, order: .reverse)
  ]

  var body: some View {
    let owners = LedgerOwnerNames(document)
    let securities = Dictionary(
      document.securities.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
    let sort = order ?? $localSortOrder
    Table(
      rows.sorted(using: sort.wrappedValue), selection: selection ?? $localSelection,
      sortOrder: sort
    ) {
      TableColumn(L10n.text("Datum"), value: \.date) { row in
        let time = WorkbenchFormat.transactionTime(row.date)
        VStack(alignment: .leading, spacing: 2) {
          Text(WorkbenchFormat.dayLabel(row.date))
          if !time.isEmpty {
            Text(time).font(.caption2).foregroundStyle(.secondary).lineLimit(1).help(time)
          }
        }.monospacedDigit()
      }.width(min: 73, ideal: 90)
      TableColumn(L10n.text("Buchungsart")) { row in Text(bookingLabel(row.type)) }.width(
        min: 80, ideal: 125)
      TableColumn(L10n.text("Konto / Depot")) { row in
        VStack(alignment: .leading, spacing: 2) {
          Text(owners[row] ?? "—").lineLimit(1)
          if let counterpart = counterpartNames[row.id] {
            Text(counterpart).font(.caption2).foregroundStyle(.secondary)
              .lineLimit(1).help(L10n.text("Gegenkonto oder -depot: %@", counterpart))
              .accessibilityLabel(L10n.text("Gegenkonto oder -depot %@", counterpart))
          }
        }
      }.width(min: 90, ideal: 135)
      TableColumn(L10n.text("Wertpapier")) { row in
        VStack(alignment: .leading, spacing: 2) {
          Text(row.securityId.flatMap { securities[$0] } ?? "—").lineLimit(1)
          if !hidesFinancialValues, let note = row.note, !note.isEmpty {
            Text(note).font(.caption2).foregroundStyle(.secondary).lineLimit(1).help(note)
          }
        }
      }.width(min: 112, ideal: 210)
      TableColumn(L10n.text("Stück")) { row in
        FinancialValue(
          WorkbenchFormat.decimal(row.shares) == 0 ? "—" : WorkbenchFormat.number(row.shares)
        ).monospacedDigit()
      }.width(min: 55, ideal: 72)
      TableColumn(L10n.text("Betrag")) { row in
        FinancialValue(WorkbenchFormat.money(row.amount, row.currency))
          .monospacedDigit().fontWeight(.medium)
      }.width(min: 83, ideal: 110)
      TableColumn(" ") { row in EditButton(label: L10n.text("Buchung bearbeiten")) { edit(row) } }
        .width(30)
    }
    .contextMenu(forSelectionType: String.self) { ids in
      if ids.count == 1, let row = rows.first(where: { ids.contains($0.id) }) {
        Button(L10n.text("Buchung bearbeiten")) { edit(row) }
        if let duplicate, BookingCopyDraft.supports(row, in: document) {
          Button(L10n.text("Buchung duplizieren …")) { duplicate(row.id) }
        }
      }
    } primaryAction: { ids in
      if ids.count == 1, let row = rows.first(where: { ids.contains($0.id) }) { edit(row) }
    }
    .tableStyle(.inset(alternatesRowBackgrounds: true))
    .frame(height: tableHeight(rows.count, rowHeight: 36))
  }
}
