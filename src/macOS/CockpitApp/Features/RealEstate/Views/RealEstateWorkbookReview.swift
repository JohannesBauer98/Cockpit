import AppContracts
import AppPresentation
import DesignSystem
import PortfolioCore
import SwiftUI

struct EstateWorkbookReview: View {
  let property: RealEstateProperty
  let save: (RealEstateProperty) async throws -> Bool
  @Environment(\.dismiss) private var dismiss
  @Environment(\.hidesFinancialValues) private var hidden
  @State private var error: String?
  @State private var saving = false
  @State private var includeMapped = true
  @State private var financingYears: Set<String> = []

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      if hidden {
        FinancialPrivacyNotice()
      } else {
        Text(L10n.text("Review workbook")).font(.title2.weight(.semibold))
        Text(property.name).foregroundStyle(.secondary)
        Text(L10n.text("Workbook formulas are stored as cached values. All sheets are retained as source data."))
        Toggle(L10n.text("Add mapped records as planning data"), isOn: $includeMapped)
        if let sheets = property.sourceSheets {
          EstateWorkbookSource(sheets: sheets, source: property.sourceName ?? "")
        }
        if includeMapped, !conflicts.isEmpty {
          ScrollView {
            VStack(alignment: .leading, spacing: 6) {
              Text(L10n.text("Different loan balances in the workbook")).font(.headline)
              ForEach(conflicts, id: \.year) { conflict in
                Toggle(isOn: Binding(get: { financingYears.contains(conflict.year) }, set: {
                  if $0 { financingYears.insert(conflict.year) } else { financingYears.remove(conflict.year) }
                })) {
                  Text(conflict.year + " · Finanzierungsplan " + estateMoney(conflict.financing, "EUR")
                    + " · Jahres-Cashflow " + estateMoney(conflict.cash, "EUR"))
                }
              }
              Text(L10n.text("Selected years use the financing sheet. All balances remain planned."))
                .font(.caption).foregroundStyle(.secondary)
            }.frame(maxWidth: .infinity, alignment: .leading)
          }.frame(maxHeight: 116)
        }
        if let error { Label(error, systemImage: "exclamationmark.circle").foregroundStyle(.red) }
      }
      HStack {
        Spacer()
        Button(L10n.text("Cancel"), role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
        Button(L10n.text("Import plan")) { Task { await submit() } }.cockpitProminentButtonStyle()
          .keyboardShortcut(.defaultAction).disabled(saving || hidden)
      }
    }.padding(18).frame(width: 730)
  }

  private struct Conflict {
    let year: String
    let financing: Decimal
    let cash: Decimal
  }

  private var conflicts: [Conflict] {
    let rows = property.sourceSheets?.first { $0.id == "Finanzierungsplan" }?.rows ?? []
    let plan = property.entries.filter { $0.kind == .annualPlan }
    return rows.compactMap { row in
      guard let year = row.cells["A\(row.id)"], let amount = WorkbenchFormat.decimal(row.cells["P\(row.id)"]),
        let forecast = plan.first(where: { $0.day == year + "-12-31" }),
        let cash = forecast.number("balance"), abs(amount - cash) >= Decimal(1) / 100
      else { return nil }
      return Conflict(year: year, financing: amount, cash: cash)
    }
  }

  private func submit() async {
    guard !saving, !hidden else { return }
    saving = true
    defer { saving = false }
    var draft = property
    if !includeMapped { draft.entries = [] }
    else {
      for conflict in conflicts where financingYears.contains(conflict.year) {
        if let index = draft.entries.firstIndex(where: {
          $0.kind == .annualPlan && $0.day == conflict.year + "-12-31"
        }) {
          draft.entries[index].values["balance"] = NSDecimalNumber(decimal: conflict.financing).stringValue
          draft.entries[index].values["note"] = L10n.text("Loan balance from the financing sheet.")
        }
      }
    }
    do {
      if try await save(draft) { dismiss() }
      else { error = L10n.text("Could not save the property.") }
    } catch { self.error = error.localizedDescription }
  }
}

struct EstateWorkbookSource: View {
  let sheets: [RealEstateSourceSheet]
  let source: String
  @State private var sheetID: String? = nil
  @State private var search = ""

  var body: some View {
    Panel {
      VStack(alignment: .leading, spacing: 10) {
        PanelTitle(L10n.text("Workbook source"), source)
        FinancialContent {
          HStack {
            Picker(L10n.text("Worksheet"), selection: $sheetID) {
              Text(L10n.text("Choose worksheet")).tag(String?.none)
              ForEach(sheets) { Text($0.id).tag(Optional($0.id)) }
            }
            TextField(L10n.text("Search cells"), text: $search)
          }
          if let selected = sheets.first(where: { $0.id == sheetID }) {
            ScrollView {
              LazyVStack(alignment: .leading, spacing: 6) {
                ForEach(selected.rows.filter(matches)) { row in
                  Text(row.cells.sorted(by: { $0.key < $1.key }).map { $0.key + ": " + $0.value }
                    .joined(separator: "   ·   "))
                    .textSelection(.enabled)
                  Divider()
                }
              }.frame(maxWidth: .infinity, alignment: .leading)
            }.frame(height: 220)
          }
          if sheets.contains(where: { $0.id == "Finanzierungsplan" })
            && sheets.contains(where: { $0.id == "Jahres-Cashflow" }) {
            Label(L10n.text("Compare loan balances across the two source sheets. Cash-flow balances enter the forecast only."),
              systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.secondary)
          }
        }
      }.padding(WorkbenchStyle.panelInset)
    }
  }

  private func matches(_ row: RealEstateSourceRow) -> Bool {
    search.isEmpty || row.cells.contains { $0.key.localizedCaseInsensitiveContains(search)
      || $0.value.localizedCaseInsensitiveContains(search) }
  }
}

