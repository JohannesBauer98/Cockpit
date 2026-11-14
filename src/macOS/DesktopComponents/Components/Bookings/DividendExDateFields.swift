import DesignSystem
import AppContracts
import AppInterface
import PortfolioCore
import SwiftUI

package struct DividendExDateFields: View {
  @Binding package var draft: DividendExDateDraft
  package let bookingDate: Date
  package let security: Security?
  @State private var proposal: DividendExDateProposal?
  @State private var message: String?

  private var bookingDay: String { WorkbenchFormat.iso(bookingDate) }

  package var body: some View {
    Section(L10n.text("Ex-date")) {
      Toggle(
        L10n.text("Enter ex-date"),
        isOn: Binding(
          get: { draft.value != nil },
          set: { if $0 { draft.choose(bookingDay) } else { draft.clear() } }
        ))
      if draft.value != nil {
        DatePicker(
          L10n.text("Ex-date"),
          selection: Binding(
            get: { WorkbenchFormat.day(draft.day) ?? bookingDate },
            set: { draft.choose(WorkbenchFormat.iso($0)) }
          ), displayedComponents: .date)
      }
      Button(L10n.text("Suggest ex-date"), action: find)
        .disabled(security == nil)
        .help(
          L10n.text(
            "Searches saved dividend events for a matching payment date."))
      if let proposal, proposal.isCurrent(for: security?.id, bookingDay: bookingDay) {
        HStack {
          Text(L10n.text("Suggested date: %@", WorkbenchFormat.dayLabel(proposal.exDate)))
            .monospacedDigit()
          Spacer()
          Button(L10n.text("Use suggestion")) {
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
        message = L10n.text("No dividend event matches the transaction date.")
      }
    } catch {
      message = error.localizedDescription
    }
  }

  private func clearProposal() {
    proposal = nil
    message = nil
  }

  package init(draft: Binding<DividendExDateDraft>, bookingDate: Date, security: Security? = nil) {
    self._draft = draft
    self.bookingDate = bookingDate
    self.security = security
  }
}
