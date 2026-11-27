import AppCharts
import AppContracts
import AppPresentation
import DesignSystem
import Foundation
import PortfolioCore
import SwiftUI

extension EstateNativePlanning {
  func taxes(_ plan: RealEstateProjection?) -> some View {
    let years = plan?.years ?? []
    let loading = plan == nil
    let selected = years.first { $0.id == taxYear }
      ?? years.first { $0.months.count == 12 && $0.months.allSatisfy { $0.rent > 0 } }
      ?? years.first { $0.id >= String(day.prefix(4)) } ?? years.first
    let configured = modeledProperty.entries.filter { $0.kind == .tax && $0.day <= day }.max { $0.day < $1.day }
    let actualCosts = property.entries.filter { !$0.planned && $0.day <= day && $0.kind == .expense
      && !$0.day.isEmpty && $0.day.hasPrefix(selected?.id ?? "—") }.sorted { $0.day > $1.day }
    let chartYears = Array(years.dropFirst(max(0, (years.firstIndex { $0.id == selected?.id } ?? 0) - 9)).prefix(10))
    return VStack(alignment: .leading, spacing: WorkbenchStyle.pageSpacing) {
      HStack {
        if let selected {
          Picker(L10n.text("Tax year"), selection: Binding(get: { selected.id }, set: { taxYear = $0 })) {
            ForEach(years) { Text($0.id).tag($0.id) }
          }.fixedSize()
        }
        Spacer()
      }
      HStack {
        metric("Depreciable basis", configured?.number("depreciationBasis"), "building", L10n.text("Building share"))
        metric("Depreciation", selected?.depreciation, "doc.text", selected?.id ?? L10n.text("Tax year"), loading: loading)
        metric("Estimated tax effect", selected?.estimatedTaxForYear, "calendar", L10n.text("Estimated for the following year"), loading: loading)
        metric("After estimated taxes", selected?.cashAfterTax, "arrow.left.arrow.right", L10n.text("In the modeled payment year"), loading: loading)
      }
      WorkbenchColumns(minimumPrimaryWidth: 455, secondaryWidth: 320) {
        VStack(alignment: .leading, spacing: 13) {
          if plan?.issues.contains(.unreviewedTax) == true {
            reportPanel(L10n.text("Tax estimate pending"),
              subtitle: L10n.text("Review depreciation and the payment month to include estimated taxes.")) {
              inputButton(.tax, prominent: true)
              Button(L10n.text("Show example tax calculation"), systemImage: "chart.bar") { exampleTax = true }
                .estateActionStyle()
            }
          } else {
            EstateTimeChart(title: L10n.text("Depreciation and estimated taxes"),
              subtitle: L10n.text("Depreciation affects taxable income. Estimated tax payments use their own payment date."),
              currency: currency, points: annualPoints(chartYears, key: \.depreciation, label: "Depreciation") +
                annualPoints(chartYears, key: \.tax, label: "Estimated tax effect"), style: .bars,
              periods: .init(ends: chartYears.map(\.end), selected: selected?.end,
                unavailable: Set(chartYears.filter { $0.tax == nil }.map(\.end)),
                select: { taxYear = String($0.prefix(4)) }), loading: loading, loadingLegendItems: 2)
          }
          if let selected {
            reportPanel(L10n.text("Tax calculation details") + " · " + selected.id) {
              valueLine("Effective rent", selected.rent, currency)
            valueLine("Operating costs for the tax estimate", selected.taxableOperatingCosts.map { -$0 }, currency)
              valueLine("Interest", selected.interest.map { -$0 }, currency)
            valueLine("Construction-period interest", selected.constructionInterest.map { -$0 }, currency)
            valueLine("Commitment interest", selected.commitmentInterest.map { -$0 }, currency)
              valueLine("Depreciation", selected.depreciation.map { -$0 }, currency)
              Divider()
              valueLine("Taxable income", selected.taxableIncome, currency)
            }
          } else if loading {
            reportPanel(L10n.text("Tax calculation details")) {
              EstatePendingValues(["Effective rent", "Operating costs", "Interest", "Depreciation", "Taxable income"])
            }
          }
          deductibleBookings(actualCosts, year: selected?.id, loading: loading)
        }

        VStack(alignment: .leading, spacing: 13) {
          reportPanel(L10n.text("Tax year and payment year")) {
            if let selected { LabeledContent(L10n.text("Tax year"), value: selected.id) }
            assumption("Model tax rate", configured?.number("rate"))
            if let month = configured?.number("taxMonth"), let year = Int(selected?.id ?? "") {
              let payment = String(format: "%04d-%02d-01", year + 1, NSDecimalNumber(decimal: month).intValue)
              LabeledContent(L10n.text("Estimated payment month")) { Text(estateMonthLabel(payment) + " " + String(year + 1)) }
            }
            valueLine("Estimated tax effect", selected?.estimatedTaxForYear, currency, loading: loading)
            valueLine("Estimated tax payment or refund", selected?.tax, currency, loading: loading)
            Button(L10n.text("Liquidity in detail")) {
              if let selected { selectedYear = selected.id }
              tab = .forecast
              showMonths = true
            }.estateActionStyle()
          }
          reportPanel(L10n.text("Booked tax payments")) {
            ForEach(property.confirmed(.taxPayment, through: min(day, WorkbenchFormat.iso(.now))).filter {
              selected == nil || $0.values["taxYear"] == selected?.id || String($0.day.prefix(4)) == selected?.id
            }) { entry in
              HStack {
                Button(WorkbenchFormat.dayLabel(entry.day) + " · " + L10n.text("Tax year") + " " +
                  (entry.values["taxYear"] ?? "—")) {
                  open(EstateRecord(owner: property, entry: entry))
                }.estateActionStyle().disabled(hidden)
                Spacer()
                FinancialValue(estateMoney(entry.hasCurrentLink(in: document, currency: currency) ? entry.cashAmount : nil, currency))
              }
            }
            Button(RealEstateKind.taxPayment.addTitle, systemImage: "plus") {
              let taxYear = selected?.id ?? String(day.prefix(4))
              let entry = RealEstateEntry(kind: .taxPayment, name: RealEstateKind.taxPayment.title,
                day: min(day, WorkbenchFormat.iso(.now)), values: ["taxYear": taxYear, "direction": "payment"])
              open(EstateRecord(owner: property, entry: entry))
            }.estateActionStyle().disabled(hidden)
          }
          reportPanel(L10n.text("Depreciation by component")) {
            valueLine("Depreciable basis", configured?.number("depreciationBasis"), currency)
            valueLine("Parking depreciation basis", configured?.number("parkingBasis"), currency)
            valueLine(configured?.workbookDepreciation == nil ? "Confirmed special depreciation basis" : "Capped basis",
              configured?.number("specialBasis"), currency)
            if configured?.workbookDepreciation?.special != false,
              configured?.values["taxBasisWarning"]?.contains("⚠") == true {
              Label(L10n.text("The workbook flags the special depreciation basis for review."),
                systemImage: "exclamationmark.triangle").foregroundStyle(WorkbenchStyle.gold)
            }
            inputButton(.tax)
          }
        }
      }
    }
  }

  private func deductibleBookings(_ costs: [RealEstateEntry], year: String?, loading: Bool) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      EstateTable(title: L10n.text("Recorded deductible expenses"),
        subtitle: L10n.text("Expense categories and supporting property records."),
        headers: ["Date", "Booking", "Category", "Deductible amount", "Document", ""].map { $0.isEmpty ? "" : L10n.text($0) },
        rows: costs.map { item in EstateTableRow(id: item.id, cells: [
          .init(text: WorkbenchFormat.dayLabel(item.day), sortKey: item.day), .init(text: item.name),
          .init(text: item.values["category"] ?? "—"), .money(item.number("deductible"), currency: currency),
          .init(text: item.values["file"].map { URL(fileURLWithPath: $0).lastPathComponent } ?? "—")
        ]) }, financialColumns: [3], open: { id in
          if !hidden, let item = costs.first(where: { $0.id == id }) { open(EstateRecord(owner: property, entry: item)) }
        }, loading: loading)
      Button(L10n.text("Property journal"), systemImage: "list.bullet.rectangle") { switchPage(.journal) }.estateActionStyle()
      Button(RealEstateKind.expense.addTitle, systemImage: "plus") {
        if let year { addActualExpense(at: year + "-12-31") }
      }
      .estateActionStyle().disabled(hidden || year.map { $0 > String(day.prefix(4)) } ?? true)
    }
  }
}
