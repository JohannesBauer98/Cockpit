import AppContracts
import AppPresentation
import DesignSystem
import PortfolioCore
import SwiftUI

struct EstateActivationSheet: View {
  @State var draft: EstateActivation
  let document: PortfolioDocument
  let save: (RealEstateProperty) async throws -> Bool

  @Environment(\.dismiss) private var dismiss
  @Environment(\.hidesFinancialValues) private var hidden
  @State private var error: String?
  @State private var saving = false

  private var today: String { WorkbenchFormat.iso(.now) }
  private var property: RealEstateProperty { draft.original }

  var body: some View {
    let prepared = Result { try draft.prepare(through: today, in: document) }
    let validation = switch prepared {
    case .success: saving ? L10n.text("Saving…") : nil as String?
    case .failure(let failure): failure.localizedDescription
    }
    BookingEditorLayout(title: L10n.text("Add to property holdings"), subtitle: property.name, symbol: "house",
      validation: validation, error: error, actionTitle: L10n.text("Confirm holdings"),
      cancel: { dismiss() }, submit: { Task { await submit() } }, submitAndNew: nil,
      showsValidationSuccess: false, contentHeight: 550, width: 840) {
        VStack(alignment: .leading, spacing: 14) {
          WorkbenchColumns(minimumPrimaryWidth: 330, secondaryWidth: 330) {
            acquisition
            financing
          }
          occupancy
          if case .success(let next) = prepared { preview(next) }
        }.disabled(saving)
    }.interactiveDismissDisabled(saving)
  }

  private var acquisition: some View {
    BookingCard(L10n.text("Acquisition and handover")) {
      field("Acquisition date", $draft.acquisitionDay, prompt: "YYYY-MM-DD")
      field("Handover date", $draft.handoverDay, prompt: "YYYY-MM-DD")
      field("Purchase price", $draft.price)
      field("Market value at handover", $draft.marketValue)
    }
  }

  private var financing: some View {
    BookingCard(L10n.text("Financing at handover")) {
      Toggle(L10n.text("Debt-free confirmed"), isOn: $draft.debtFree)
      if !draft.debtFree {
        ForEach(draft.loans) { loan in
          if let balance = draft.balanceAtHandover(for: loan, in: document), (draft.balances[loan.id] ?? "").isEmpty {
            LabeledContent(loan.name) { FinancialValue(estateMoney(balance, property.currency)).monospacedDigit() }
          } else {
            BookingField(loan.name + " · " + L10n.text("Confirmed loan balance")) {
              TextField(L10n.text("Confirmed loan balance"), text: Binding(
                get: { draft.balances[loan.id] ?? "" }, set: { draft.balances[loan.id] = $0 }))
                .accessibilityLabel(loan.name + " · " + L10n.text("Confirmed loan balance"))
            }
          }
        }
        if draft.loans.isEmpty {
          Text(L10n.text("Add the loan in the financing area before continuing."))
            .font(.caption).foregroundStyle(.secondary)
        }
      }
    }
  }

  private var occupancy: some View {
    BookingCard(L10n.text("Units and lease")) {
      ForEach(property.entries.filter { $0.kind == .unit && $0.planned }) { unit in
        Toggle(L10n.text("Activate %@ at handover", unit.name), isOn: Binding(
          get: { draft.selectedUnits.contains(unit.id) }, set: { value in
            if value { draft.selectedUnits.insert(unit.id) }
            else {
              draft.selectedUnits.remove(unit.id)
              if draft.leaseUnit == unit.id { draft.leaseUnit = nil }
            }
          }))
      }
      Picker(L10n.text("Lease for unit"), selection: $draft.leaseUnit) {
        Text(L10n.text("Record lease later")).tag(UUID?.none)
        ForEach(property.entries.filter { $0.kind == .unit && (!$0.planned || draft.selectedUnits.contains($0.id)) }) {
          Text($0.name).tag(Optional($0.id))
        }
      }
      if draft.leaseUnit != nil {
        field("Start date", $draft.leaseDay, prompt: "YYYY-MM-DD")
        field("Base rent", $draft.leaseRent)
        field("Parking rent", $draft.leaseParking)
      }
    }
  }

  private func field(_ title: String, _ value: Binding<String>, prompt: String = "") -> some View {
    BookingField(L10n.text(title)) {
      TextField(L10n.text(title), text: value, prompt: Text(prompt))
        .accessibilityLabel(L10n.text(title))
    }
  }

  private func preview(_ next: RealEstateProperty) -> some View {
    var scope = document
    scope.realEstate = [next]
    let totals = RealEstateSummary(document: scope, at: draft.handoverDay, from: draft.handoverDay)
    return BookingCard(L10n.text("Impact on the combined overview")) {
      LabeledContent(L10n.text("Handover date"), value: WorkbenchFormat.dayLabel(draft.handoverDay))
      valueLine("Change in property debt", totals.debt, document.baseCurrency)
      valueLine("Change in net worth", totals.equity, document.baseCurrency)
      if totals.equity == nil {
        Text(L10n.text("A reporting-currency estimate requires an exchange rate."))
          .font(.caption).foregroundStyle(.secondary)
      }
      Text(L10n.text("Record actual bank payments separately. The property, values and selected records are saved together."))
        .font(.caption).foregroundStyle(.secondary)
    }
  }

  private func submit() async {
    guard !hidden, !saving else { return }
    saving = true
    defer { saving = false }
    do {
      if try await save(draft.prepare(through: today, in: document)) { dismiss() }
      else { error = L10n.text("Could not save the property.") }
    } catch { self.error = error.localizedDescription }
  }
}
