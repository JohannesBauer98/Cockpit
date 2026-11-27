import AppContracts
import AppInterface
import Foundation
import PortfolioCore
import PortfolioMarketData
import SwiftUI

package struct PriceEditor: View {
  package let security: Security
  package let price: Price?
  package let target: PriceEditTarget
  @ObservedObject package var model: FeatureModel
  @Environment(\.dismiss) private var dismiss
  @Environment(\.hidesFinancialValues) private var hidesFinancialValues
  @State private var saving = false
  @State private var date: Date
  @State private var amount: String
  @State private var error: String?
  @State private var confirmation: Confirmation?
  @State private var confirming = false

  private enum Confirmation {
    case delete
    case replace(Price, previous: Price)

    var title: String {
      switch self {
      case .delete: L10n.text("Delete Quote?")
      case .replace: L10n.text("Replace Existing Historical Quote?")
      }
    }
  }

  package init(security: Security, price: Price?, target: PriceEditTarget, model: FeatureModel) {
    self.security = security
    self.price = price
    self.target = target
    self.model = model
    _date = State(initialValue: WorkbenchFormat.day(price?.date) ?? Date())
    _amount = State(initialValue: price?.value ?? "")
  }

  package var body: some View {
    let title =
      switch (target, price == nil) {
      case (.latest, true): L10n.text("Add latest quote")
      case (.latest, false): L10n.text("Edit latest quote")
      case (.history, true): L10n.text("Enter Historical Quote")
      case (.history, false): L10n.text("Edit historical quote")
      }
    SheetLayout(
      title: title, subtitle: security.name,
      error: error, actionTitle: L10n.text("Save"), cancel: { dismiss() }, submit: submit
    ) {
      DatePicker(L10n.text("Date"), selection: $date, displayedComponents: .date)
      TextField(L10n.text("Quote in %@", security.currency), text: $amount)
      if target == .latest, let details = security.latestDetails,
        details.high != nil || details.low != nil || details.volume != nil
      {
        Text(L10n.text("Changing the quote preserves the daily high, low and volume."))
          .font(.caption).foregroundStyle(.secondary)
      }
      if price != nil { Button(L10n.text("Delete Quote …"), role: .destructive) { ask(.delete) } }
    }
    .onChange(of: hidesFinancialValues) { _, hidden in
      if hidden {
        confirming = false
        confirmation = nil
      }
    }
    .confirmationDialog(
      confirmation?.title ?? L10n.text("Change Quote"), isPresented: $confirming,
      titleVisibility: .visible,
      presenting: confirmation
    ) { action in
      switch action {
      case .delete:
        Button(L10n.text("Delete"), role: .destructive) { save(nil) }
      case .replace(let replacement, let previous):
        Button(L10n.text("Replace Quote"), role: .destructive) {
          save(replacement, replacing: previous)
        }
      }
      Button(L10n.text("Cancel"), role: .cancel) {}
    } message: { action in
      switch action {
      case .delete:
        Text(
          target == .latest
            ? L10n.text("The separately stored latest quote will be deleted.")
            : L10n.text(
              "The historical quote for %@ will be deleted.", WorkbenchFormat.dayLabel(price?.date))
        )
      case .replace(let replacement, let previous):
        if hidesFinancialValues {
          Text(FinancialVisibility.hiddenLabel)
        } else {
          Text(
            L10n.text(
              "Replace %2$@ with %3$@ for %1$@.", WorkbenchFormat.dayLabel(previous.date),
              WorkbenchFormat.quote(previous.value, security.currency),
              WorkbenchFormat.quote(replacement.value, security.currency))
          )
        }
      }
    }
    .disabled(saving)
    .interactiveDismissDisabled(saving)
  }

  private func ask(_ action: Confirmation) {
    error = nil
    confirmation = action
    confirming = true
  }

  private func submit() {
    guard !saving, !hidesFinancialValues else { return }
    do {
      save(try manualPrice(amount: amount, date: date))
    } catch { self.error = error.localizedDescription }
  }

  private func save(_ replacement: Price?, replacing confirmed: Price? = nil) {
    guard !saving else { return }
    saving = true
    let identity = model.documentIdentity
    Task {
      defer { saving = false }
      guard identity == model.documentIdentity else { return }
      guard !hidesFinancialValues, model.databaseReady else { return }
      var collision: Price?
      let kind = target == .latest ? "Letzter Kurs" : "Historischer Kurs"
      if await model.saveEditorChangesInBackground(
        "\(kind) \(replacement == nil ? "gelöscht" : "gespeichert")",
        { document in
          guard let i = document.securities.firstIndex(where: { $0.id == security.id }) else {
            throw ViewInputError(L10n.text("The security is missing."))
          }
          do {
            try applyManualPrice(
              replacement, original: price, target: target, replacing: confirmed,
              originalDetails: security.latestDetails,
              to: &document.securities[i])
          } catch PriceEditError.dateOccupied(let previous) {
            collision = previous
            throw PriceEditError.dateOccupied(previous)
          }
        })
      {
        if identity == model.documentIdentity { dismiss() }
      } else if identity == model.documentIdentity, let collision, let replacement {
        model.error = nil
        ask(.replace(replacement, previous: collision))
      } else {
        guard identity == model.documentIdentity else { return }
        error = model.error
        model.error = nil
      }
    }
  }
}
