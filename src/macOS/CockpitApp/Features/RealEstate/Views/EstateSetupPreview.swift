import AppContracts
import AppPresentation
import DesignSystem
import Foundation
import PortfolioCore
import SwiftUI

struct EstateSetupPreview: View {
  let draft: EstateSetupDraft
  let property: RealEstateProperty
  let document: PortfolioDocument
  let day: String
  let projection: RealEstateProjection?
  var loading = false
  @State private var taxYearOffset = 0

  private var currency: String { property.currency }

  var body: some View {
    let entries = draft.rows.map { try? draft.normalized($0, in: property, document: document) }
    let index = draft.rows.firstIndex(where: { $0.id == draft.selectedID }) ?? 0
    let selected = entries.indices.contains(index) ? entries[index] : nil
    Panel {
      VStack(alignment: .leading, spacing: 0) {
        switch draft.section {
        case .acquisition: purchase(selected)
        case .rent: rent(selected)
        case .loans: loans(entries)
        case .tax:
          if let row = draft.scheduleInput, let preset = row.workbookDepreciation {
            workbookTaxes(row, preset)
          } else { taxes(selected) }
        case .equity: equity(entries)
        case .construction: schedule(entries)
        }
      }
    }
  }

  private func heading(_ title: String, _ amount: String, _ caption: String, pending: Bool = false) -> some View {
    VStack(alignment: .leading, spacing: 5) {
      Label(L10n.text(title), systemImage: draft.section.symbol).foregroundStyle(WorkbenchStyle.teal)
        .font(.subheadline.weight(.semibold))
      if pending { ProgressView(L10n.text("Calculating…")).controlSize(.small) }
      else { FinancialValue(amount).font(.title2.weight(.semibold)).monospacedDigit() }
      Text(L10n.text(caption)).font(.caption).foregroundStyle(.secondary)
    }
    .frame(maxWidth: .infinity, alignment: .leading).padding(15)
    .background(WorkbenchStyle.teal.opacity(0.09))
  }

  private func lines<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
    VStack(alignment: .leading, spacing: 9, content: content).padding(14)
  }

  @ViewBuilder private func purchase(_ row: RealEstateEntry?) -> some View {
    let price = row?.number("amount")
    let fees = row?.number("fees")
    heading("Total investment", estateMoney(price.map { $0 + (fees ?? 0) }, currency), "Purchase including closing costs")
    lines {
      if let home = row?.number("unitPrice") {
        valueLine("Home purchase price", home, currency)
        valueLine("Parking purchase price", row?.number("parkingPrice"), currency)
      } else { valueLine("Purchase price", price, currency) }
      valueLine("Closing costs", fees, currency)
    }
  }

  @ViewBuilder private func rent(_ row: RealEstateEntry?) -> some View {
    let terms: RealEstateRentAssumptions? = row.flatMap { $0.number("amount") == nil ? nil : RealEstateRentAssumptions($0) }
    let annual = terms.map { $0.annualEffectiveRent - $0.annualOwnerCosts - $0.annualReserves }
    heading("Rental surplus", estateMoney(annual, currency), "Per full rental year before financing")
    lines {
      valueLine("Annual rent including parking", terms.map { $0.monthlyRent * 12 }, currency)
      valueLine("Vacancy loss", terms.map { $0.annualEffectiveRent - $0.monthlyRent * 12 }, currency)
      valueLine("Operating costs", terms.map { -$0.annualOwnerCosts }, currency)
      valueLine("Reserve contributions", terms.map { -$0.annualReserves }, currency)
    }
  }

  private func total(_ amounts: [Decimal?]) -> Decimal? {
    guard !amounts.isEmpty, amounts.allSatisfy({ $0 != nil }) else { return nil }
    return amounts.compactMap { $0 }.reduce(0, +)
  }

  @ViewBuilder private func loans(_ entries: [RealEstateEntry?]) -> some View {
    let amounts = entries.map { $0?.number("amount") }
    heading("Loan commitments", estateMoney(total(amounts), currency), "Across all loan agreements")
    lines {
      ForEach(draft.rows.indices, id: \.self) { i in
        LabeledContent(draft.rows[i].name) { FinancialValue(estateMoney(amounts[i], currency)) }
      }
      Divider()
      let payments = entries.map { row in
        row?.scheduledLoanPayment(commitment: row?.number("amount"), interestRate: row?.number("rate"))
      }
      valueLine("Total monthly payments", total(payments), currency)
    }
  }

  @ViewBuilder private func workbookTaxes(_ row: RealEstateEntry, _ preset: RealEstateWorkbookDepreciation) -> some View {
    let startYear = Int((property.acquisitionDate ?? row.day).prefix(4)) ?? 0
    let amounts = preset.annual(row, offset: taxYearOffset)
    heading("Annual depreciation", estateMoney(amounts?.total, currency), "Full model year in the depreciation schedule")
    lines {
      Picker(L10n.text("Schedule year"), selection: $taxYearOffset) {
        ForEach(0..<30, id: \.self) { index in Text(String(startYear + index)).tag(index) }
      }
      valueLine("Building", amounts?.building, currency)
      valueLine("Underground parking", amounts?.parking, currency)
      valueLine("§7b", amounts?.special, currency)
      Divider()
      Text(L10n.text("Full years from purchase. The monthly forecast uses the depreciation start and reviewed terms."))
        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
  }

  @ViewBuilder private func taxes(_ row: RealEstateEntry?) -> some View {
    let building = row?.number("depreciationBasis").flatMap { basis in row?.number("depreciationRate").map { basis * $0 / 100 } }
    let parking = row?.number("parkingBasis").flatMap { basis in row?.number("parkingAfARate").map { basis * $0 / 100 } }
    let parkingSpecified = row?.number("parkingBasis") != nil || row?.number("parkingAfARate") != nil
    let annual = total([building, parkingSpecified ? parking : 0])
    heading("Standard depreciation", estateMoney(annual, currency), "On the initial basis for twelve months")
    lines {
      valueLine("Building", building, currency)
      valueLine("Parking", parking, currency)
      if let rate = row?.number("rate") {
        LabeledContent(L10n.text("Model tax rate (%)")) {
          FinancialValue(WorkbenchFormat.number(NSDecimalNumber(decimal: rate).stringValue) + " %")
        }
      }
      if let row, let month = row.kind.choices(for: "taxMonth")?.first(where: { $0.0 == row.values["taxMonth"] }) {
        estateValueLine("Payment month", month.1)
      }
      if row?.values["taxBasisWarning"]?.contains("⚠") == true {
        Label(L10n.text("The workbook flags the special depreciation basis for review."), systemImage: "exclamationmark.triangle")
          .font(.caption)
      }
    }
  }

  @ViewBuilder private func equity(_ entries: [RealEstateEntry?]) -> some View {
    let index = draft.rows.firstIndex { $0.values["direction"] != "refund" }
    let opening = index.flatMap { entries[$0] }
    let buffer = opening?.number("cashBuffer") ?? 0
    let cost = projection?.purchasePrice.map { $0 + (projection?.closingCosts ?? 0) }
    let gap = opening?.number("amount").flatMap { amount in
      cost.flatMap { cost in projection?.commitments.map { cost + buffer - amount - $0 } }
    }
    heading((gap ?? 0) < 0 ? "Surplus at purchase" : "Still to fund", estateMoney(gap.map { abs($0) }, currency),
      "At purchase including the target cash buffer", pending: loading)
    lines {
      valueLine("Total investment", cost, currency, loading: loading)
      valueLine("Target cash buffer", buffer, currency)
      valueLine("Loan commitments", projection?.commitments, currency, loading: loading)
      valueLine("Initial equity", opening?.number("amount"), currency)
      let later = entries.indices.filter { $0 != index }.map { i in
        entries[i]?.number("amount").map { entries[i]?.values["direction"] == "refund" ? -$0 : $0 }
      }
      valueLine("Subsequent contributions", later.isEmpty ? 0 : total(later), currency)
    }
  }

  @ViewBuilder private func schedule(_ entries: [RealEstateEntry?]) -> some View {
    let schedule = EstateSetupSchedule(property: property, day: day, milestones: entries.compactMap { $0 })
    let valid = !entries.isEmpty && entries.allSatisfy { $0 != nil }
    let share = valid ? schedule.share : nil
    let formatted = share.map { WorkbenchFormat.number(NSDecimalNumber(decimal: $0).stringValue) + " %" } ?? "—"
    heading("Allocated purchase price", formatted, "In scheduled purchase installments")
    lines {
      ForEach(schedule.milestones) { row in
        LabeledContent(row.name) { FinancialValue(estateMoney(row.installmentAmount(purchasePrice: schedule.price), currency)) }
      }
      Divider()
      valueLine("Purchase price", schedule.price, currency)
      valueLine("Scheduled installments", valid ? schedule.scheduled : nil, currency)
      valueLine(schedule.exceedsPrice ? "Overallocated" : "Still to allocate",
        valid ? schedule.price.flatMap { price in schedule.scheduled.map { abs(price - $0) } } : nil, currency)
    }
  }
}
