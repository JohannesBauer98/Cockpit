import AppContracts
import AppPresentation
import PortfolioCore
import PortfolioIO
import PortfolioMarketData
import SwiftUI

struct PhoneSecurityEvents: View {
  @EnvironmentObject private var model: PhoneModel
  @Environment(\.hidesFinancialValues) private var hidden
  let securityID: String
  let push: (PhoneRoute) -> Void

  var body: some View {
    if let security = model.security(securityID) {
      PhoneAction(title: L10n.text("Add note"), symbol: "note.text.badge.plus", prominent: false) {
        push(.securityNote(securityID, nil))
      }
      PhoneAction(title: L10n.text("Record stock split"), symbol: "arrow.branch", prominent: false) {
        push(.stockSplit(securityID))
      }
      PhoneDividendRefresh(securityID: securityID)
      let distributions = DividendEventRow.rows(security.events ?? [])
      let events = (security.events ?? []).enumerated().filter { $0.element.type != "DIVIDEND_PAYMENT" }
        .sorted { $0.element.date == $1.element.date ? $0.offset < $1.offset : $0.element.date > $1.element.date }
      if !distributions.isEmpty {
        PhoneSection(L10n.text("Distributions")) {
          PhoneCard {
            ForEach(distributions) { item in
              let ex = L10n.text("Ex-date") + ": " + (item.exDate.map(WorkbenchFormat.dayLabel) ?? "—")
              let payment = L10n.text("Payment date") + ": " + (item.paymentDate.map(WorkbenchFormat.dayLabel) ?? "—")
              PhoneRow(title: ex, detail: payment + " · " + item.sourceLabel,
                symbol: "calendar", value: item.amountLabel)
                .accessibilityIdentifier("phone.dividends.event")
              Divider().padding(.leading, 54)
            }
          }
        }
      }
      if !events.isEmpty {
        PhoneCard {
          ForEach(events, id: \.offset) { index, event in
            if isEditableSecurityNote(event) {
              Button { push(.securityNote(securityID, index)) } label: {
                eventRow(event, currency: security.currency, next: true)
              }.buttonStyle(.plain).accessibilityIdentifier("phone.security.note.\(index)")
            } else {
              eventRow(event, currency: security.currency, next: false)
            }
            Divider().padding(.leading, 54)
          }
        }
      } else if distributions.isEmpty {
        PhoneEmpty(title: L10n.text("No events recorded for this security."), symbol: "calendar")
      }
    }
  }

  private func eventRow(_ event: SecurityEvent, currency: String, next: Bool) -> some View {
    let title = switch event.type {
    case "STOCK_SPLIT": L10n.text("Stock split")
    case "NOTE": L10n.text("Note")
    default: event.type
    }
    let day = WorkbenchFormat.dayLabel(event.date)
    let detail = !hidden && event.details?.isEmpty == false ? day + " · " + (event.details ?? "") : day
    return PhoneRow(title: title, detail: detail, symbol: event.type == "NOTE" ? "note.text" : "calendar",
      value: event.amount.map { WorkbenchFormat.money($0, event.currency ?? currency) }, next: next)
  }
}

struct PhoneSecurityNote: View {
  @EnvironmentObject private var model: PhoneModel
  @Environment(\.hidesFinancialValues) private var hidden
  @State private var stamp: DocumentStamp
  @State private var date: Date
  @State private var message: String
  @State private var validation: Task<Void, Never>?
  @State private var deleting = false
  let securityID: String
  let original: SecurityNoteReference?
  let close: () -> Void

  init(securityID: String, original: SecurityNoteReference?, stamp: DocumentStamp, close: @escaping () -> Void) {
    self.securityID = securityID
    self.original = original
    self.close = close
    _stamp = State(initialValue: stamp)
    _date = State(initialValue: WorkbenchFormat.day(original?.event.date) ?? Date())
    _message = State(initialValue: original?.event.details ?? "")
  }

  var body: some View {
    FinancialContent(minHeight: 110) {
      PhoneCard {
        VStack(alignment: .leading, spacing: 6) {
          Text(L10n.text("Note")).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
          TextField(L10n.text("Note"), text: $message, axis: .vertical)
            .lineLimit(3...8).padding(10)
            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 9))
        }.padding(13)
        DatePicker(L10n.text("Date"), selection: $date, displayedComponents: .date).phoneControlRow()
      }.disabled(validation != nil)
      PhoneAction(title: L10n.text("Save"), symbol: "checkmark") {
        save(.save(date: WorkbenchFormat.iso(date), message: message), description: "Wertpapiernotiz gespeichert")
      }.disabled(WorkbenchFormat.trimmed(message).isEmpty || validation != nil || model.stamp != stamp)
      if original != nil {
        PhoneAction(title: L10n.text("Delete note …"), symbol: "trash", prominent: false) { deleting = true }
          .disabled(validation != nil || model.stamp != stamp)
          .confirmationDialog(L10n.text("Delete security note?"), isPresented: $deleting, titleVisibility: .visible) {
            Button(L10n.text("Delete"), role: .destructive) {
              save(.remove, description: "Wertpapiernotiz gelöscht")
            }
          }
      }
      if validation != nil { ProgressView() }
    }
    PhoneAction(title: L10n.text("Cancel"), symbol: "xmark", prominent: false, action: close)
      .onDisappear { validation?.cancel() }
      .onChange(of: hidden) { if hidden { validation?.cancel(); deleting = false } }
  }

  private func save(_ mutation: SecurityNoteMutation, description: String) {
    guard !hidden, validation == nil, model.session.requireCurrentDocument(stamp) else { return }
    do {
      var draft = model.document
      try changeSecurityNote(mutation, securityId: securityID, original: original, in: &draft)
      let candidate = draft
      validation = Task {
        defer { validation = nil }
        do {
          try await calculateReport { try validatePortfolioXMLMutation(candidate) }
          guard !Task.isCancelled, !hidden, model.session.requireCurrentDocument(stamp) else { return }
          if await model.session.saveDocumentInBackground(candidate, description: description, expected: stamp),
            !Task.isCancelled { close() }
        } catch is CancellationError {
          return
        } catch { model.error = error.localizedDescription }
      }
    } catch { model.error = error.localizedDescription }
  }
}
