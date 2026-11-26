import AppCharts
import AppContracts
import AppPresentation
import DesignSystem
import Foundation
import PortfolioCore
import SwiftUI

struct EstateAnnualStatement: View {
  typealias Year = RealEstateAnnualCashFlow.Year

  let years: [Year]
  let selected: String?
  let currency: String
  let recordedOnly: Bool
  let attribution: RealEstateAnnualCashFlow.TaxAttribution
  let property: RealEstateProperty
  let loading: Bool
  let choose: (String) -> Void

  @State private var expanded: Set<Section> = [.operations, .tax]

  private enum Section: String, Hashable {
    case operations, financing, tax, assets
  }

  private struct Row: Identifiable {
    let id: String
    let title: String
    let amounts: [Decimal?]
    var section: Section?
    var emphasized = false
    var indented = false
  }

  private let rowHeight: CGFloat = 40
  private let valueWidth: CGFloat = 121

  var body: some View {
    reportPanel(L10n.text("Annual statement"), subtitle: L10n.text("Positions by year · %@", currency)) {
      if loading {
        ReportTableLoading(titles: [L10n.text("Position")] + Array(repeating: "", count: 5), rowCount: 9, rowHeight: 33)
      } else {
        let rows = statementRows
        HStack(alignment: .top, spacing: 0) {
          // Keep the position labels beside their values when the year columns scroll.
          VStack(spacing: 0) {
            Text(L10n.text("Position")).font(.caption.weight(.medium)).foregroundStyle(.secondary)
              .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 8)
              .frame(height: rowHeight)
            ForEach(rows) { row in position(row) }
          }
          .frame(width: 218)
          Divider()
          ScrollViewReader { scroll in
            ScrollView(.horizontal) {
              LazyHStack(alignment: .top, spacing: 0) {
                ForEach(Array(years.enumerated()), id: \.element.id) { index, year in
                  column(year, index: index, rows: rows).id(year.id)
                }
              }
            }
            .frame(height: CGFloat(rows.count + 1) * rowHeight)
            .onChange(of: selected, initial: true) { _, year in
              if let year { scroll.scrollTo(year, anchor: .center) }
            }
          }
        }
      }
    }
  }

  private func position(_ row: Row) -> some View {
    Group {
      if let section = row.section {
        Button {
          if expanded.contains(section) { expanded.remove(section) }
          else { expanded.insert(section) }
        } label: {
          HStack(spacing: 6) {
            Image(systemName: expanded.contains(section) ? "chevron.down" : "chevron.right")
              .font(.caption2.weight(.semibold)).accessibilityHidden(true)
            Text(row.title).lineLimit(2)
          }
        }
        .estateActionStyle()
        .accessibilityValue(L10n.text(expanded.contains(section) ? "Expanded" : "Collapsed"))
      } else {
        Text(row.title).fontWeight(row.emphasized ? .semibold : .regular).lineLimit(2)
      }
    }
    .font(.subheadline)
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.leading, row.indented ? 22 : 8).padding(.trailing, 5)
    .frame(height: rowHeight)
    .background(background(row))
    .overlay(alignment: .bottom) { Divider().accessibilityHidden(true) }
  }

  private func column(_ year: Year, index: Int, rows: [Row]) -> some View {
    VStack(spacing: 0) {
      Button(year.id) { choose(year.id) }.estateActionStyle()
        .fontWeight(selected == year.id ? .semibold : .regular)
        .accessibilityAddTraits(selected == year.id ? [.isSelected] : [])
        .frame(maxWidth: .infinity, alignment: .trailing)
        .padding(.horizontal, 10).frame(height: rowHeight)
      ForEach(rows) { row in
        EstateAnnualAmount(value: row.amounts[index], currency: currency,
          label: row.title + " · " + year.id, signed: row.emphasized)
          .font(.subheadline.weight(row.emphasized ? .semibold : .regular))
          .padding(.horizontal, 10).frame(height: rowHeight)
          .background(background(row))
          .overlay(alignment: .bottom) { Divider().accessibilityHidden(true) }
      }
    }
    .frame(width: valueWidth)
    .background(selected == year.id ? WorkbenchStyle.teal.opacity(0.12) : Color.clear)
  }

  private func background(_ row: Row) -> Color {
    if row.emphasized { return WorkbenchStyle.teal.opacity(0.08) }
    if row.section != nil { return WorkbenchStyle.background.opacity(0.65) }
    return .clear
  }

  private var statementRows: [Row] {
    var rows = [row("Cash flow before tax", emphasized: true, value: { $0.beforeTax })]
    if recordedOnly {
      rows += [
        row("Booked tax payment or refund") { $0.bookedTax(attribution) },
        row("Cash flow after booked taxes", emphasized: true) { $0.afterBookedTax(attribution) }
      ]
    } else {
      rows += [
        row(attribution == .paymentYear ? "Estimated payment or refund" : "Estimated tax effect") { $0.taxEffect(attribution) },
        row(attribution == .paymentYear ? "Cash flow after tax and principal" : "Cash flow with attributed tax effect",
          emphasized: true) { $0.afterTax(attribution) },
        row("Cumulative cash flow") { $0.cumulative(attribution) },
        row("Average per month · annual amount ÷ 12") { $0.afterTax(attribution).map { $0 / 12 } }
      ]
    }
    rows.append(row("Rent and operating costs", section: .operations) { $0.beforeInterest })
    if expanded.contains(.operations) {
      rows += [
        row("Gross rent including parking", indented: true) { $0.grossRent },
        row("Vacancy loss", indented: true) { $0.vacancyLoss.map { -$0 } },
        row("Effective rent", indented: true) { $0.rent },
        row("Operating cost recoveries", indented: true) { $0.recoveries },
        row("Operating costs before recoveries", indented: true) { $0.grossOperatingCosts.map { -$0 } },
        row("Net operating costs", indented: true) { $0.operatingCosts.map { -$0 } },
        row("Reserve contributions", indented: true) { $0.reserves.map { -$0 } }
      ]
    }
    rows.append(row("Interest and principal", section: .financing) { year in
      guard let interest = year.plan.interest, let construction = year.plan.constructionInterest,
        let commitment = year.plan.commitmentInterest, let principal = year.plan.principal else { return nil }
      return -(interest + construction + commitment + principal)
    })
    if expanded.contains(.financing) { rows += financingRows }
    if !recordedOnly {
      rows.append(row("Tax calculation details", section: .tax) { $0.plan.estimatedTaxForYear })
      if expanded.contains(.tax) {
        rows += [
          row("Taxable income before depreciation", indented: true) { $0.taxBasisBeforeDepreciation },
          row("Depreciation", indented: true) { $0.plan.depreciation.map { -$0 } },
          row("Taxable income", indented: true) { $0.plan.taxableIncome },
          row("Estimated tax effect of the year", indented: true) { $0.plan.estimatedTaxForYear },
          row("Estimated payment during the year", indented: true) { $0.plan.tax }
        ]
      }
    }
    rows.append(row(recordedOnly ? "Property equity at the reporting date" : "Property equity at year end",
      section: .assets) { $0.plan.equity })
    if expanded.contains(.assets) {
      rows += [
        row("Property market value", indented: true) { $0.plan.value },
        row("Outstanding debt", indented: true) { $0.plan.debt }
      ]
    }
    return rows
  }

  private var financingRows: [Row] {
    let components: [(String, KeyPath<RealEstatePlanYear, Decimal?>, KeyPath<RealEstateLoanCashFlow, Decimal?>)] = [
      ("Interest", \.interest, \.interest), ("Construction-period interest", \.constructionInterest, \.constructionInterest),
      ("Commitment interest", \.commitmentInterest, \.commitmentInterest), ("Principal", \.principal, \.principal)
    ]
    let availableIDs = years.reduce(into: Set<UUID?>()) { $0.formUnion($1.loanIDs) }
    let loans = property.entries.filter { $0.kind == .loan && availableIDs.contains($0.id) }
      .sorted { ($0.day, $0.name) < ($1.day, $1.name) }
    let unmatched = availableIDs.subtracting(Set(loans.map { Optional($0.id) }))
    return components.flatMap { title, key, loanKey in
      var rows = [row(title, indented: true) { $0.plan[keyPath: key].map { -$0 } }]
      rows += loans.map { loan in
        row(title, suffix: loan.name, identifier: title + loan.id.uuidString, indented: true) {
          $0.loanTotal(loan.id, loanKey).map { -$0 }
        }
      }
      if !unmatched.isEmpty {
        rows.append(row(title, suffix: L10n.text("Unassigned"), identifier: title + ".unassigned", indented: true) { year in
          let amounts = unmatched.compactMap { year.loanTotal($0, loanKey) }
          return amounts.count == unmatched.count ? -amounts.reduce(0, +) : nil
        })
      }
      return rows
    }
  }

  private func row(_ title: String, suffix: String? = nil, identifier: String? = nil, section: Section? = nil,
    emphasized: Bool = false, indented: Bool = false, value: (Year) -> Decimal?
  ) -> Row {
    Row(id: identifier ?? title, title: L10n.text(title) + (suffix.map { " · " + $0 } ?? ""),
      amounts: years.map(value), section: section, emphasized: emphasized, indented: indented)
  }
}
