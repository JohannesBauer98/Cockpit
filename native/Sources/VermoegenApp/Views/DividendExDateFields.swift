import PortfolioCore
import SwiftUI

struct DividendExDateFields: View {
  @Binding var draft: DividendExDateDraft
  let bookingDate: Date
  let security: Security?
  @State private var proposal: DividendExDateProposal?
  @State private var message: String?

  private var bookingDay: String { WorkbenchFormat.iso(bookingDate) }

  var body: some View {
    Section(L10n.text("Ex-Datum")) {
      Toggle(
        L10n.text("Ex-Datum erfassen"),
        isOn: Binding(
          get: { draft.value != nil },
          set: { if $0 { draft.choose(bookingDay) } else { draft.clear() } }
        ))
      if draft.value != nil {
        DatePicker(
          L10n.text("Ex-Datum"),
          selection: Binding(
            get: { WorkbenchFormat.day(draft.day) ?? bookingDate },
            set: { draft.choose(WorkbenchFormat.iso($0)) }
          ), displayedComponents: .date)
      }
      Button(L10n.text("Ex-Datum vorschlagen"), action: find)
        .disabled(security == nil)
        .help(
          L10n.text(
            "Sucht in den gespeicherten Dividendenereignissen nach einem passenden Zahlungstag."))
      if let proposal, proposal.isCurrent(for: security?.id, bookingDay: bookingDay) {
        HStack {
          Text(L10n.text("Vorschlag %@", WorkbenchFormat.dayLabel(proposal.exDate)))
            .monospacedDigit()
          Spacer()
          Button(L10n.text("Vorschlag übernehmen")) {
            draft.choose(proposal.exDate)
            clearProposal()
          }
        }
      }
      if let message { Text(message).font(.caption).foregroundStyle(.secondary) }
    }
    .onChange(of: bookingDay) { _, _ in clearProposal() }
    .onChange(of: security?.id) { _, _ in clearProposal() }
    .onChange(of: security?.events) { _, _ in clearProposal() }
  }

  private func find() {
    clearProposal()
    guard let security else { return }
    do {
      proposal = try DividendExDateProposal.find(for: security, bookingDay: bookingDay)
      if proposal == nil {
        message = L10n.text("Kein passendes Dividendenereignis zum Buchungsdatum gefunden.")
      }
    } catch {
      message = error.localizedDescription
    }
  }

  private func clearProposal() {
    proposal = nil
    message = nil
  }
}
