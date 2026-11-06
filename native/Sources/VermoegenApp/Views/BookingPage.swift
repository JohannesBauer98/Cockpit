import AppKit
import Foundation
import PortfolioCore
import SwiftUI
import UniformTypeIdentifiers

struct BookingPage: View {
  @ObservedObject var model: AppModel
  @Binding var scope: BookingJournalScope
  @Binding var type: String
  let create: (BookingContext) -> Void
  let edit: (PortfolioCore.Transaction) -> Void
  let openDetail: (LedgerDetailTarget) -> Void
  let duplicate: (String, DocumentStamp) -> Void
  let onFirstBooking: () -> Void
  let onImport: () -> Void
  @Environment(\.assetVisibility) private var visibility
  @Environment(\.hidesFinancialValues) private var hidesFinancialValues
  @State private var search = ""
  @State private var filterDates = false
  @State private var from = Date.now.addingTimeInterval(-31_536_000)
  @State private var until = Date.now
  @State private var selection: Set<String> = []
  @State private var order = [KeyPathComparator(\PortfolioCore.Transaction.date, order: .reverse)]
  @State private var deletion: PendingDeletion?

  private struct PendingDeletion {
    let ids: Set<String>
    let affectedCount: Int
    let stamp: DocumentStamp

    var counterpartCount: Int { affectedCount - ids.count }
  }

  var body: some View {
    let document = model.document
    let stamp = DocumentStamp(model)
    let journal = BookingJournal(document)
    let dates = filterDates ? WorkbenchFormat.iso(from)...WorkbenchFormat.iso(until) : nil
    let rows = journal.rows(
      scope: scope, kind: type, dates: dates, search: search,
      includeFinancialDetails: !hidesFinancialValues)
    let ordered = rows.sorted(using: order)
    let selected = visibleBookingSelection(selection, rows: ordered)
    PageTitle(
      title: L10n.text("Buchungen"),
      subtitle: L10n.text("Einlagen, Käufe, Verkäufe und weitere Buchungen.")
    ) {
      if let target = scope.target, let owner = target.resolve(in: document) {
        Button(owner.detailLabel) { openDetail(target) }
      }
      if document.accounts.isEmpty && document.portfolios.isEmpty {
        Button(action: onFirstBooking) {
          Label(L10n.text("Konto anlegen"), systemImage: "building.columns")
        }.buttonStyle(.borderedProminent)
      } else {
        Button {
          create(BookingContext(owner: scope.target, type: bookingCreationType(type)))
        } label: {
          Label(L10n.text("Buchung erfassen"), systemImage: "plus")
        }.buttonStyle(.borderedProminent)
      }
    }
    Panel {
      VStack(alignment: .leading, spacing: 9) {
        PanelTitle(
          title: L10n.text("Buchungsjournal"),
          subtitle: L10n.text("%@ sichtbare Buchungen", String(rows.count))
        ) {
          Menu {
            Button(L10n.text("Aktuelle Ansicht als CSV …")) {
              export(ordered, document: document, filename: "Buchungsansicht.csv")
            }.disabled(ordered.isEmpty)
            Button(L10n.text("Auswahl als CSV …")) {
              export(selected, document: document, filename: "Buchungsauswahl.csv")
            }.disabled(selected.isEmpty)
          } label: {
            Label(L10n.text("Exportieren"), systemImage: "square.and.arrow.up")
          }.disabled(rows.isEmpty)
        }.padding([.top, .horizontal], 14)
        ViewThatFits(in: .horizontal) {
          HStack { filters(document) }
          VStack(alignment: .leading) { filters(document) }
        }.padding(.horizontal, 14)
        if filterDates {
          HStack {
            DatePicker(L10n.text("Von"), selection: $from, in: ...until, displayedComponents: .date)
            DatePicker(L10n.text("Bis"), selection: $until, in: from..., displayedComponents: .date)
          }.padding(.horizontal, 14)
        }
        if !selected.isEmpty {
          selectionBar(selected, journal: journal, stamp: stamp).padding(.horizontal, 14)
        }
        if rows.isEmpty {
          if document.transactions.isEmpty {
            EmptyPanel(
              title: L10n.text("Noch keine Buchungen"),
              message: L10n.text("Erfasse eine Buchung oder prüfe deine Abrechnungen im Import."),
              symbol: "list.bullet.rectangle"
            ) {
              Button(L10n.text("Daten importieren"), action: onImport)
            }
          } else {
            EmptyPanel(
              title: L10n.text("Keine passenden Buchungen"),
              message: L10n.text("Ändere die Suche oder setze die Filter zurück."),
              symbol: "list.bullet.rectangle"
            ) {
              Button(L10n.text("Filter zurücksetzen"), action: resetFilters)
            }
          }
        } else {
          BookingTable(
            rows: rows, document: document, selection: $selection, order: $order,
            counterpartNames: journal.counterpartNames(for: rows),
            duplicate: { duplicate($0, stamp) }, edit: edit
          )
          .accessibilityHint(L10n.text("Mit Umschalt oder Befehl mehrere Buchungen auswählen."))
        }
      }
    }
    .onChange(of: hidesFinancialValues) { _, hidden in
      if hidden { search = "" }
    }
    .onChange(of: rows.map(\.id)) { _, visible in selection.formIntersection(visible) }
    .onChange(of: scope.exists(in: document), initial: true) { _, exists in
      if !exists { scope = .all }
    }
    .confirmationDialog(
      L10n.text("Ausgewählte Buchungen löschen?"),
      isPresented: Binding(get: { deletion != nil }, set: { if !$0 { deletion = nil } }),
      titleVisibility: .visible, presenting: deletion
    ) { pending in
      Button(L10n.text("Löschen"), role: .destructive) {
        if model.deleteTransactions(
          pending.ids, expectedIdentity: pending.stamp.identity,
          expectedRevision: pending.stamp.revision)
        {
          selection = []
        }
      }
      Button(L10n.text("Abbrechen"), role: .cancel) {}
    } message: { pending in
      Text(deletionMessage(pending))
    }
  }

  private func resetFilters() {
    search = ""
    scope = .all
    type = ""
    filterDates = false
  }

  @ViewBuilder private func filters(_ document: PortfolioDocument) -> some View {
    let labels = BookingImportLabels(document)
    let retainedPortfolios: Set<String> = if case .portfolio(let id) = scope.target { [id] } else { [] }
    let portfolios = visibility.portfolios(in: document, retaining: retainedPortfolios)
    SearchField(
      placeholder: hidesFinancialValues
        ? L10n.text("Name oder ISIN") : L10n.text("Name, ISIN, Notiz oder Betrag"),
      value: $search)
    Picker(L10n.text("Buchungsbereich"), selection: $scope) {
      Text(L10n.text("Alle Buchungen")).tag(BookingJournalScope.all)
      if let groups = document.portfolioGroups, !groups.isEmpty {
        Section(L10n.text("Kontengruppen")) {
          ForEach(groups) { Text($0.name).tag(BookingJournalScope.group($0.id)) }
        }
      }
      if !document.accounts.isEmpty {
        Section(L10n.text("Konten")) {
          ForEach(document.accounts) {
            Text(L10n.text("Konto · %@", labels.account($0.id)))
              .tag(BookingJournalScope.owner(.account($0.id)))
          }
        }
      }
      if !portfolios.isEmpty {
        Section(L10n.text("Depots")) {
          ForEach(portfolios) {
            Text(
              L10n.text(
                "Depot · %@", assetStatusLabel(labels.portfolio($0.id), retired: $0.retired))
            )
            .tag(BookingJournalScope.owner(.portfolio($0.id)))
          }
        }
      }
    }.frame(maxWidth: 245)
    Picker(L10n.text("Art"), selection: $type) {
      Text(L10n.text("Alle")).tag("")
      Section(L10n.text("Buchungsgruppen")) {
        ForEach(BookingKindGroup.allCases) { group in Text(group.title).tag(group.rawValue) }
      }
      Section(L10n.text("Einzelne Buchungsarten")) {
        let kinds = Set(document.transactions.map(\.type)).sorted {
          bookingLabel($0) < bookingLabel($1)
        }
        if bookingCreationType(type) != nil && !kinds.contains(type) {
          Text(bookingLabel(type)).tag(type)
        }
        ForEach(kinds, id: \.self) { Text(bookingLabel($0)).tag($0) }
      }
    }.frame(maxWidth: 200)
    Toggle(L10n.text("Zeitraum"), isOn: $filterDates)
  }

  private func selectionBar(
    _ rows: [PortfolioCore.Transaction], journal: BookingJournal, stamp: DocumentStamp
  ) -> some View {
    HStack {
      Label(L10n.text("%@ ausgewählt", String(rows.count)), systemImage: "checkmark.circle")
        .font(.caption).foregroundStyle(.secondary)
      Spacer()
      Button(L10n.text("Auswahl aufheben")) { selection = [] }.buttonStyle(.link)
      if let row = rows.first, rows.count == 1 {
        let supported = BookingCopyDraft.supports(row, in: model.document)
        Button(L10n.text("Duplizieren …")) { duplicate(row.id, stamp) }
          .disabled(!supported)
          .help(
            supported
              ? L10n.text("Als neuen Entwurf öffnen")
              : L10n.text(
                "Nur einfache Kontobuchungen ohne Gegenbuchung, Zusatzbeträge oder Sparplan"))
        if row.ownerType == "portfolio", row.crossEntryId == nil,
          ["DELIVERY_INBOUND", "DELIVERY_OUTBOUND"].contains(row.type)
        {
          DeliveryReversalButton(model: model, row: row).id(row.id)
        }
      }
      Button(role: .destructive) {
        let ids = Set(rows.map(\.id))
        deletion = PendingDeletion(
          ids: ids, affectedCount: journal.affectedRows(deleting: ids).count,
          stamp: DocumentStamp(model))
      } label: {
        Label(L10n.text("Auswahl löschen …"), systemImage: "trash")
      }
    }
  }

  private func deletionMessage(_ pending: PendingDeletion) -> String {
    if pending.counterpartCount == 0 {
      return L10n.text("%@ ausgewählte Buchungen werden gelöscht.", String(pending.ids.count))
    }
    return
      L10n.text(
        "%@ ausgewählte Buchungen und %@ zugehörige Gegenbuchungen werden gelöscht.",
        String(pending.ids.count), String(pending.counterpartCount))
  }

  private func export(
    _ rows: [PortfolioCore.Transaction], document: PortfolioDocument, filename: String
  ) {
    guard !rows.isEmpty else { return }
    let panel = NSSavePanel()
    panel.allowedContentTypes = [.commaSeparatedText]
    panel.nameFieldStringValue = filename
    guard panel.runModal() == .OK, let url = panel.url else { return }
    do {
      try exportBookingRows(rows, document: document).write(
        to: url, atomically: true, encoding: .utf8)
      model.status = L10n.text("%@ Buchungen exportiert", String(rows.count))
    } catch { model.error = error.localizedDescription }
  }
}

private extension LedgerDetailOwner {
  var detailLabel: String {
    switch self {
    case .account: L10n.text("Kontodetails")
    case .portfolio: L10n.text("Depotdetails")
    }
  }
}
