import AppContracts
import AppPresentation
import Charts
import DesignSystem
import Foundation
import PortfolioCore
import SwiftUI

func estateMoney(_ value: Decimal?, _ currency: String) -> String {
  value.map { $0.formatted(.currency(code: currency).locale(WorkbenchFormat.locale)) } ?? "—"
}

struct EstateHoldingMetrics: View {
  let document: PortfolioDocument
  let day: String

  var body: some View {
    let totals = RealEstateSummary(document: document, at: day, from: String(day.prefix(7)) + "-01")
    let equity = totals.equity
    HStack {
      MetricCard(title: L10n.text("Property value"), value: estateMoney(totals.value, document.baseCurrency),
        detail: WorkbenchFormat.dayLabel(day), symbol: "house")
      MetricCard(title: L10n.text("Outstanding debt"), value: estateMoney(totals.debt, document.baseCurrency),
        detail: L10n.text("Confirmed balances"), symbol: "building.columns")
      MetricCard(title: L10n.text("Property equity"), value: estateMoney(equity, document.baseCurrency),
        detail: WorkbenchFormat.dayLabel(day), symbol: "chart.line.uptrend.xyaxis")
    }
    if equity == nil {
      Label(L10n.text("One or more property values, loan balances or FX rates are missing."),
        systemImage: "exclamationmark.triangle").foregroundStyle(.secondary)
    }
  }
}

package struct EstateCombinedOverview: View {
  let document: PortfolioDocument
  let day: String
  let revision: Int64
  let openProperties: () -> Void
  @State private var overview: Overview?
  @State private var failure = false

  package init(document: PortfolioDocument, day: String, revision: Int64, openProperties: @escaping () -> Void) {
    self.document = document
    self.day = day
    self.revision = revision
    self.openProperties = openProperties
  }

  package var body: some View {
    let totals = RealEstateSummary(document: document, at: day, from: String(day.prefix(7)) + "-01")
    let equity = totals.equity
    let assets = WorkbenchFormat.decimal(overview?.totalValue)
    let net = assets.flatMap { nonProperty in equity.map { nonProperty + $0 } }
    VStack(alignment: .leading, spacing: WorkbenchStyle.pageSpacing) {
      PageTitle(title: L10n.text("Combined overview"), subtitle: WorkbenchFormat.dayLabel(day)) {
        Button(L10n.text("Open real estate"), systemImage: "house", action: openProperties)
          .cockpitProminentButtonStyle()
      }
      if overview == nil && !failure {
        ProgressView(L10n.text("Calculating…"))
      } else if failure {
        Label(L10n.text("The portfolio valuation is unavailable."), systemImage: "exclamationmark.triangle")
      }
      Panel {
        VStack(alignment: .leading, spacing: 12) {
          PanelTitle(L10n.text("Net worth"), L10n.text("Securities and cash plus property value, less property debt."))
          FinancialValue(estateMoney(net, document.baseCurrency)).font(.system(size: 34, weight: .semibold))
          Divider()
          line(L10n.text("Securities"), WorkbenchFormat.decimal(overview?.securitiesValue))
          line(L10n.text("Cash"), WorkbenchFormat.decimal(overview?.cashValue))
          line(L10n.text("Property value"), totals.value)
          line(L10n.text("Outstanding debt"), totals.debt.map { -$0 })
          line(L10n.text("Month-to-date property cash flow"), totals.cashFlow)
        }.padding(WorkbenchStyle.panelInset)
      }
      EstateHoldingMetrics(document: document, day: day)
    }
    .task(id: Request(day: day, revision: revision)) {
      overview = nil
      failure = false
      let document = document
      let day = day
      let worker = Task.detached(priority: .userInitiated) {
        try calculateOverview(document, options: OverviewOptions(date: day, from: day))
      }
      do {
        let result = try await withTaskCancellationHandler { try await worker.value } onCancel: { worker.cancel() }
        if !Task.isCancelled { overview = result }
      } catch { if !Task.isCancelled { failure = true } }
    }
  }

  private struct Request: Hashable {
    let day: String
    let revision: Int64
  }

  private func line(_ title: String, _ value: Decimal?) -> some View {
    LabeledContent(title) { FinancialValue(estateMoney(value, document.baseCurrency)) }
  }
}

struct EstateValuationHistory: View {
  let property: RealEstateProperty
  let through: String

  var body: some View {
    let rows = property.confirmed(.valuation, through: through)
    let dates = Set(property.entries.filter {
      !$0.planned && $0.day <= through && [.balance, .draw, .payment, .payoff, .valuation].contains($0.kind)
    }.map(\.day)).sorted()
    let valueLabel = L10n.text("Property value")
    let debtLabel = L10n.text("Outstanding debt")
    Panel {
      VStack(alignment: .leading, spacing: 12) {
        PanelTitle(L10n.text("Value history"), WorkbenchFormat.dayLabel(through))
        if rows.isEmpty {
          Text(L10n.text("No confirmed valuations")).foregroundStyle(.secondary)
        } else {
          FinancialContent(minHeight: 130) {
            Chart {
              ForEach(dates, id: \.self) { day in
                if let date = WorkbenchFormat.day(day), let amount = property.value(at: day) {
                  mark(day: date, amount: amount, label: valueLabel)
                }
              }
              ForEach(dates, id: \.self) { day in
                if let date = WorkbenchFormat.day(day), let amount = property.debt(at: day) {
                  mark(day: date, amount: amount, label: debtLabel)
                }
              }
            }
            .chartForegroundStyleScale(domain: [valueLabel, debtLabel],
              range: [WorkbenchStyle.teal, WorkbenchStyle.blue])
            .chartYAxisLabel(property.currency)
            .frame(height: 160)
          }
        }
      }.padding(WorkbenchStyle.panelInset)
    }
  }

  @ChartContentBuilder private func mark(day: Date, amount: Decimal, label: String) -> some ChartContent {
    let y = NSDecimalNumber(decimal: amount).doubleValue
    LineMark(x: .value(L10n.text("Date"), day), y: .value(label, y), series: .value(L10n.text("Type"), label))
      .interpolationMethod(.stepEnd)
      .foregroundStyle(by: .value(L10n.text("Type"), label))
    PointMark(x: .value(L10n.text("Date"), day), y: .value(label, y))
      .foregroundStyle(by: .value(L10n.text("Type"), label))
  }
}

struct EstateCashFlow: View {
  let properties: [RealEstateProperty]
  let document: PortfolioDocument
  let through: String
  let from: String
  var showsRental = true

  var body: some View {
    Panel {
      VStack(alignment: .leading, spacing: 10) {
        PanelTitle(L10n.text("Recorded cash flow"),
          WorkbenchFormat.dayLabel(from) + " – " + WorkbenchFormat.dayLabel(through))
        ForEach(properties) { property in
          let entries = property.entries.filter {
            !$0.planned && $0.kind.isCashFlow && $0.day >= from && $0.day <= through
          }
          if !entries.isEmpty {
            Divider()
            Text(property.name).font(.headline)
            amount(L10n.text("Rental receipts"), total(.rent, entries, property), property)
            amount(L10n.text("Property expense"), total(.expense, entries, property), property)
            amount(L10n.text("Principal paid"), principal(entries, property), property)
            amount(L10n.text("Interest paid"), interest(entries, property), property)
            LabeledContent(L10n.text("Gross rental yield")) {
              FinancialValue(WorkbenchFormat.percent(property.grossRentalYield(at: through).map {
                NSDecimalNumber(decimal: $0).doubleValue
              }))
            }
            amount(L10n.text("Cash flow"), property.cashFlow(from: from, through: through, in: document), property)
          }
        }
        if properties.allSatisfy({ property in
          !property.entries.contains { !$0.planned && $0.kind.isCashFlow && $0.day >= from && $0.day <= through }
        }) {
          Text(L10n.text("No payments recorded in this period")).foregroundStyle(.secondary)
        }
      }.padding(WorkbenchStyle.panelInset)
    }
    if showsRental {
      EstateRentalReport(properties: properties, document: document, day: through, month: String(through.prefix(7)))
    }
  }

  private func amount(_ title: String, _ value: Decimal?, _ property: RealEstateProperty) -> some View {
    LabeledContent(title) { FinancialValue(estateMoney(value, property.currency)) }
  }

  private func total(_ kind: RealEstateKind, _ entries: [RealEstateEntry], _ property: RealEstateProperty) -> Decimal {
    entries.filter { $0.kind == kind }.compactMap(\.cashAmount).reduce(0, +) * property.fraction
  }

  private func principal(_ entries: [RealEstateEntry], _ property: RealEstateProperty) -> Decimal {
    entries.filter { [.payment, .payoff].contains($0.kind) }.compactMap { $0.number("amount") }.reduce(0, +)
      * property.fraction
  }

  private func interest(_ entries: [RealEstateEntry], _ property: RealEstateProperty) -> Decimal {
    entries.filter { [.payment, .payoff, .constructionInterest].contains($0.kind) }
      .compactMap { $0.number($0.kind == .constructionInterest ? "amount" : "interest") }.reduce(0, +)
      * property.fraction
  }
}

struct EstateRentalReport: View {
  let properties: [RealEstateProperty]
  let document: PortfolioDocument
  let day: String
  let month: String

  var body: some View {
    Panel {
      VStack(alignment: .leading, spacing: 10) {
        PanelTitle(L10n.text("Contract rent and receipts"), month)
        Text(L10n.text("Monthly contract amounts. Partial months and arrears can be checked against the lease."))
          .font(.caption).foregroundStyle(.secondary)
        ForEach(properties) { property in
          ForEach(property.confirmed(.lease, through: day).filter { $0.values["until"].map { $0 >= month + "-01" } ?? true }) { lease in
            let current = property.confirmed(.rentChange, through: day).last { $0.relatedID == lease.id } ?? lease
            let due = (current.number("amount") ?? 0) + (current.number("parking") ?? 0) + (current.number("utilities") ?? 0)
            let receipts = property.confirmed(.rent, through: day).filter {
              $0.relatedID == lease.id && ($0.values["period"] ?? String($0.day.prefix(7))) == month
            }
            let received = receipts.allSatisfy { $0.hasCurrentLink(in: document, currency: property.currency) }
              ? receipts.compactMap(\.cashAmount).reduce(0, +) : nil
            Divider()
            Text(property.name + " · " + lease.name).font(.headline)
            line(L10n.text("Scheduled rent"), due, property.currency)
            line(L10n.text("Received"), received, property.currency)
            line(L10n.text("Remaining"), received.map { max(0, due - $0) }, property.currency)
          }
        }
      }.padding(WorkbenchStyle.panelInset)
    }
  }

  private func line(_ title: String, _ value: Decimal?, _ currency: String) -> some View {
    LabeledContent(title) { FinancialValue(estateMoney(value, currency)) }
  }
}

