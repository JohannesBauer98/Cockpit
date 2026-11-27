import AppCharts
import AppContracts
import AppPresentation
import DesignSystem
import Foundation
import PortfolioCore
import SwiftUI

private enum EstateAnnualView: CaseIterable, Hashable {
  case overview, statement

  var title: String {
    L10n.text(self == .overview ? "Overview" : "Annual statement")
  }
}

private enum EstateAnnualSource: CaseIterable, Hashable, Sendable {
  case forecast, recorded

  var title: String {
    L10n.text(self == .forecast ? "Forecast" : "Recorded payments")
  }
}

private struct EstateAnnualRequest: Hashable, Sendable {
  let report: EstateReportKey
  let source: EstateAnnualSource
}

struct EstateAnnualCashFlowPage<MonthlyContent: View>: View {
  let property: RealEstateProperty
  let document: PortfolioDocument
  let day: String
  let bookingDay: String
  let stamp: DocumentStamp
  @Binding var selectedYear: String
  let onTax: () -> Void
  let onLoans: () -> Void
  let onJournal: () -> Void
  @ViewBuilder let monthlyContent: (RealEstatePlanYear, [RealEstatePlanYear], Bool) -> MonthlyContent

  @Environment(\.hidesFinancialValues) private var hidden
  @Environment(\.previewsReportLoading) private var previewsLoading
  @StateObject private var loader = EstateReportLoader<EstateAnnualRequest, RealEstateAnnualCashFlow>()
  @State private var view: EstateAnnualView
  @State private var source: EstateAnnualSource
  @State private var attribution = RealEstateAnnualCashFlow.TaxAttribution.paymentYear
  @State private var showMonths = false

  init(property: RealEstateProperty, document: PortfolioDocument, day: String, bookingDay: String,
    stamp: DocumentStamp, initialView: RealEstatePlanningPreview?, selectedYear: Binding<String>,
    onTax: @escaping () -> Void, onLoans: @escaping () -> Void, onJournal: @escaping () -> Void,
    @ViewBuilder monthlyContent: @escaping (RealEstatePlanYear, [RealEstatePlanYear], Bool) -> MonthlyContent
  ) {
    self.property = property
    self.document = document
    self.day = day
    self.bookingDay = bookingDay
    self.stamp = stamp
    self._selectedYear = selectedYear
    self.onTax = onTax
    self.onLoans = onLoans
    self.onJournal = onJournal
    self.monthlyContent = monthlyContent
    self._view = State(initialValue: initialView == .annualStatement ? .statement : .overview)
    self._source = State(initialValue: initialView == .annualRecorded ? .recorded : .forecast)
  }

  typealias Year = RealEstateAnnualCashFlow.Year
  private var currency: String { property.currency }
  private var isRecorded: Bool { source == .recorded }
  private var taxLabel: String {
    if isRecorded { return "Booked tax payment or refund" }
    return attribution == .paymentYear ? "Estimated payment or refund" : "Estimated tax effect"
  }
  private var afterTaxLabel: String {
    if isRecorded { return "Cash flow after booked taxes" }
    return attribution == .paymentYear ? "Cash flow after tax and principal" : "Cash flow with attributed tax effect"
  }
  private var taxSubtitle: String {
    if isRecorded { return L10n.text(attribution == .paymentYear ? "Payment year" : "Tax year") }
    return L10n.text(attribution == .paymentYear ? "In the modeled payment year" : "Attributed to the tax year")
  }

  private func afterTax(_ year: Year?) -> Decimal? {
    isRecorded ? year?.afterBookedTax(attribution) : year?.afterTax(attribution)
  }

  var body: some View {
    let request = EstateAnnualRequest(
      report: .init(document: stamp, day: isRecorded ? bookingDay : day, propertyID: property.id),
      source: source)
    let phase = previewsLoading ? .loading : loader.phase(for: request)
    let years = phase.value?.years ?? []
    let chosen = selected(in: years)
    return VStack(alignment: .leading, spacing: WorkbenchStyle.pageSpacing) {
      if showMonths, let chosen {
        Button(L10n.text("Back to annual cash flow"), systemImage: "chevron.left") { showMonths = false }
          .estateActionStyle()
        if !isRecorded {
          Text(L10n.text("The monthly view uses the modeled payment dates."))
            .font(.caption).foregroundStyle(.secondary)
        }
        monthlyContent(chosen.plan, years.map(\.plan), isRecorded)
      } else {
        controls(years: years, chosen: chosen)
        if let error = phase.error {
          EstateReportError(message: error)
        } else if phase.isLoading || chosen != nil {
          if !isRecorded, let report = phase.value {
            if let payoff = report.payoffMonth {
              Text(L10n.text("Projected loan payoff in %@", String(payoff.prefix(4))))
                .font(.caption).foregroundStyle(.secondary)
            } else if property.entries.contains(where: { $0.kind == .loan }) {
              Text(L10n.text("The payoff date is open with the current assumptions."))
                .font(.caption).foregroundStyle(.secondary)
            }
          }
          reportBody(chosen, years: years, loading: phase.isLoading)
        } else {
          reportPanel(L10n.text(isRecorded ? "No confirmed bookings" : "No cash flow to project")) {
            Text(L10n.text(isRecorded ? "Confirmed property payments will appear here."
              : "Enter an acquisition, lease, or rent forecast to start the annual calculation."))
              .foregroundStyle(.secondary)
            if isRecorded {
              Button(RealEstateSection.journal.title, action: onJournal).estateActionStyle()
            }
          }
        }
      }
    }
    .task(id: request) { [property, document] in
      await loader.load(request, document: stamp, interval: "Annual property cash flow") {
        try Task.checkCancellation()
        return RealEstateAnnualCashFlow(property: property, document: document, at: request.report.day,
          recordedOnly: request.source == .recorded)
      }
    }
    .onChange(of: source) { _, _ in showMonths = false }
  }

  private func selected(in years: [Year]) -> Year? {
    if let preferred = years.first(where: { $0.id == selectedYear }) { return preferred }
    if isRecorded { return years.last }
    let current = String(day.prefix(4))
    return years.first { $0.id >= current && $0.plan.months.count == 12 && $0.plan.months.allSatisfy { $0.rent > 0 } }
      ?? years.first { $0.id >= current } ?? years.last
  }

  private func controls(years: [Year], chosen: Year?) -> some View {
    ViewThatFits(in: .horizontal) {
      HStack(alignment: .center, spacing: 10) {
        viewPicker
        Spacer(minLength: 0)
        sourcePicker
        taxPicker
        yearPicker(years: years, chosen: chosen)
      }
      VStack(alignment: .leading, spacing: 8) {
        viewPicker
        HStack {
          sourcePicker
          taxPicker
        }
        yearPicker(years: years, chosen: chosen)
      }
    }
  }

  private var viewPicker: some View {
    EstatePlanningSegments(title: L10n.text("Annual cash-flow view"), selection: $view,
      values: EstateAnnualView.allCases) { $0.title }
  }

  private var sourcePicker: some View {
    Picker(L10n.text("Data basis"), selection: $source) {
      ForEach(EstateAnnualSource.allCases, id: \.self) { Text($0.title).tag($0) }
    }.fixedSize()
  }

  private var taxPicker: some View {
    Picker(L10n.text("Tax attribution"), selection: $attribution) {
      Text(L10n.text("Payment year")).tag(RealEstateAnnualCashFlow.TaxAttribution.paymentYear)
      Text(L10n.text("Tax year")).tag(RealEstateAnnualCashFlow.TaxAttribution.taxYear)
    }.fixedSize()
  }

  @ViewBuilder private func yearPicker(years: [Year], chosen: Year?) -> some View {
    if let chosen {
      Picker(L10n.text("Year"), selection: Binding(get: { chosen.id }, set: { selectedYear = $0 })) {
        ForEach(years) { year in Text(year.id).tag(year.id) }
      }.fixedSize()
    }
  }

  @ViewBuilder private func reportBody(_ chosen: Year?, years: [Year], loading: Bool) -> some View {
    if isRecorded {
      Text(L10n.text("Confirmed payments through %@. After-tax values require a booked tax payment or refund.",
        WorkbenchFormat.dayLabel(bookingDay))).font(.caption).foregroundStyle(.secondary)
    }
    if view == .overview {
      metrics(chosen, loading: loading)
      WorkbenchColumns(minimumPrimaryWidth: 435, secondaryWidth: 347) {
        VStack(alignment: .leading, spacing: 12) {
          chart(years, chosen: chosen, loading: loading)
          summary(years, chosen: chosen, loading: loading)
        }
        inspector(chosen, loading: loading)
      }
    } else {
      EstateAnnualStatement(years: years, selected: chosen?.id, currency: currency, recordedOnly: isRecorded,
        attribution: attribution, property: property, loading: loading, choose: { selectedYear = $0 })
      inspector(chosen, loading: loading)
    }
  }

  private func metrics(_ year: Year?, loading: Bool) -> some View {
    HStack(spacing: 10) {
      annualMetric("Cash flow before tax", year?.beforeTax, "arrow.left.arrow.right",
        L10n.text("Before tax, after principal and reserves"), loading: loading)
      annualMetric(afterTaxLabel, afterTax(year), "chart.bar", taxSubtitle, loading: loading)
      if !isRecorded {
        annualMetric("Cumulative cash flow", year?.cumulative(attribution), "chart.line.uptrend.xyaxis",
          L10n.text("Since the model began · after estimated taxes"), loading: loading)
      }
    }
  }

  private func annualMetric(_ name: String, _ value: Decimal?, _ icon: String, _ detail: String, loading: Bool) -> some View {
    MetricCard(title: L10n.text(name), value: estateMoney(value, currency), detail: detail, symbol: icon,
      isLoading: loading, valueColor: !hidden && (value ?? 0) < 0 ? WorkbenchStyle.negative : .primary)
  }

  private func chart(_ years: [Year], chosen: Year?, loading: Bool) -> some View {
    let before = L10n.text("Cash flow before tax")
    let after = L10n.text(afterTaxLabel)
    return EstateTimeChart(title: L10n.text("Cash flow by year"),
      subtitle: L10n.text(isRecorded ? "Before and after booked tax · both after principal and reserves"
        : "Before and after estimated tax · both after principal and reserves"),
      currency: currency, points: years.flatMap { year in
        estatePoints(day: year.plan.end, values: [(before, year.beforeTax), (after, afterTax(year))])
      }, style: .bars, periods: .init(ends: years.map(\.plan.end), selected: chosen?.plan.end,
        series: [before, after],
        unavailable: Set(years.filter { $0.beforeTax == nil || (!isRecorded && $0.afterTax(attribution) == nil) }.map(\.plan.end)),
        select: { selectedYear = String($0.prefix(4)) }), loading: loading)
  }

  private func summary(_ years: [Year], chosen: Year?, loading: Bool) -> some View {
    let headers = ["Year", "Effective rent", "Cash flow before tax", afterTaxLabel]
      .map { L10n.text($0) }
    return reportPanel(L10n.text("Annual values"), subtitle: L10n.text("Choose a year to inspect its calculation.")) {
      if loading {
        ReportTableLoading(titles: headers, rowCount: 5, rowHeight: 29, maxHeight: 200)
      } else {
        VStack(spacing: 0) {
          HStack(spacing: 8) {
            Text(headers[0]).frame(width: 61, alignment: .leading)
            ForEach(headers.dropFirst().indices, id: \.self) { index in
              Text(headers[index]).frame(maxWidth: .infinity, alignment: .trailing)
            }
          }
          .font(.caption.weight(.medium)).foregroundStyle(.secondary).padding(.vertical, 6)
          ScrollViewReader { scroll in
            ScrollView(.vertical) {
              LazyVStack(spacing: 0) {
                ForEach(years) { year in
                  HStack(spacing: 8) {
                    yearButton(year.id, selected: chosen?.id == year.id).frame(width: 61, alignment: .leading)
                    EstateAnnualAmount(value: year.rent, currency: currency, label: headers[1])
                    EstateAnnualAmount(value: year.beforeTax, currency: currency, label: headers[2], signed: true)
                    EstateAnnualAmount(value: afterTax(year), currency: currency, label: headers[3], signed: true)
                  }
                  .frame(minHeight: 34)
                  .background(chosen?.id == year.id ? WorkbenchStyle.teal.opacity(0.10) : Color.clear,
                    in: RoundedRectangle(cornerRadius: 5))
                  .id(year.id)
                }
              }
            }
            .frame(height: min(CGFloat(years.count) * 34, 340))
            .onChange(of: chosen?.id, initial: true) { _, year in
              if let year { scroll.scrollTo(year, anchor: .center) }
            }
          }
        }
      }
    }
  }

  private func yearButton(_ year: String, selected: Bool) -> some View {
    Button(year) { selectedYear = year }
      .estateActionStyle()
      .accessibilityAddTraits(selected ? [.isSelected] : [])
  }

  private func inspector(_ year: Year?, loading: Bool) -> some View {
    let title = L10n.text("Calculation details") + (year.map { " · " + $0.id } ?? "")
    return reportPanel(title, subtitle: year.map(yearBasis)) {
      valueLine("Effective rent", year?.rent, currency, loading: loading)
      valueLine("Net operating costs", year?.operatingCosts.map { -$0 }, currency, loading: loading)
      valueLine("Reserve contributions", year?.reserves.map { -$0 }, currency, loading: loading)
      valueLine("Interest including construction and commitment interest",
        year.flatMap { row in
          guard let interest = row.plan.interest, let construction = row.plan.constructionInterest,
            let commitment = row.plan.commitmentInterest else { return nil }
          return -(interest + construction + commitment)
        }, currency, loading: loading)
      valueLine("Cash flow before principal and tax", year?.beforePrincipalAndTax, currency, loading: loading).fontWeight(.semibold)
      valueLine("Principal", year?.plan.principal.map { -$0 }, currency, loading: loading)
      Divider()
      valueLine("Cash flow before tax", year?.beforeTax, currency, loading: loading).fontWeight(.semibold)
      if isRecorded {
        valueLine(taxLabel, year?.bookedTax(attribution), currency, loading: loading)
        valueLine(afterTaxLabel, afterTax(year), currency, loading: loading).fontWeight(.semibold)
      } else {
        valueLine(taxLabel, year?.taxEffect(attribution), currency, loading: loading)
        valueLine(afterTaxLabel, year?.afterTax(attribution), currency, loading: loading).fontWeight(.semibold)
        DisclosureGroup(L10n.text("Tax calculation details")) {
          VStack(alignment: .leading, spacing: 7) {
            valueLine("Taxable income before depreciation", year?.taxBasisBeforeDepreciation, currency, loading: loading)
            valueLine("Depreciation", year?.plan.depreciation.map { -$0 }, currency, loading: loading)
            valueLine("Taxable income", year?.plan.taxableIncome, currency, loading: loading)
            valueLine("Estimated tax effect", year?.plan.estimatedTaxForYear, currency, loading: loading)
            valueLine("Estimated payment or refund", year?.plan.tax, currency, loading: loading)
            if let year, let paid = year.plan.tax, paid != 0, let previous = Int(year.id).map({ $0 - 1 }) {
              LabeledContent(L10n.text("Tax year for this payment"), value: String(previous))
            }
            if let year, year.plan.estimatedTaxForYear != nil, let paymentDate = paymentDate(for: year) {
              LabeledContent(L10n.text("Estimated payment month"), value: paymentDate)
            }
            Button(RealEstateKind.tax.title, systemImage: "pencil", action: onTax).estateActionStyle().disabled(hidden)
          }.padding(.top, 6)
        }
      }
      if let year {
        if year.hasUnavailableBookings {
          annualWarning("Check the linked property payments.", title: RealEstateSection.journal.title, action: onJournal)
        } else if !isRecorded && (year.beforeTax == nil || year.plan.debt == nil) {
          annualWarning("Financing values are unavailable for this year.",
            title: RealEstateSection.financing.title, action: onLoans)
        } else if !isRecorded && year.taxEffect(attribution) == nil {
          annualWarning("Tax estimate pending", title: RealEstateKind.tax.title, action: onTax)
        }
        Button(L10n.text("Show monthly values"), systemImage: "chevron.right") {
          selectedYear = year.id
          showMonths = true
        }.estateActionStyle()
      }
    }
  }

  private func annualWarning(_ text: String, title: String, action: @escaping () -> Void) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      Label(L10n.text(text), systemImage: "exclamationmark.triangle").foregroundStyle(WorkbenchStyle.gold)
      Button(title, action: action).estateActionStyle().disabled(hidden)
    }.font(.caption)
  }

  private func yearBasis(_ year: Year) -> String {
    if isRecorded { return L10n.text("Through %@", WorkbenchFormat.dayLabel(year.plan.end)) + " · " + taxSubtitle }
    let basis = year.recordedMonths == 0 ? L10n.text("Forecast") : L10n.text("%lld recorded months", year.recordedMonths)
    if year.plan.months.count < 12, let first = year.plan.months.first {
      return basis + " · " + estateMonthLabel(first.end) + "–" + estateMonthLabel(year.plan.end) + " · " + taxSubtitle
    }
    return basis + " · " + taxSubtitle
  }

  private func paymentDate(for year: Year) -> String? {
    guard let tax = property.entries.filter({ $0.kind == .tax && $0.day <= day && $0.values["taxReviewed"] == "yes" })
      .max(by: { ($0.day, $0.id.uuidString) < ($1.day, $1.id.uuidString) }),
      let month = tax.number("taxMonth").map({ NSDecimalNumber(decimal: $0).intValue }),
      (1...12).contains(month), let annual = Int(year.id), annual < 9999
    else { return nil }
    return estateMonthLabel(String(format: "%04d-%02d-01", annual + 1, month)) + " " + String(annual + 1)
  }
}

struct EstateAnnualAmount: View {
  let value: Decimal?
  let currency: String
  let label: String
  var signed = false
  @Environment(\.hidesFinancialValues) private var hidden

  var body: some View {
    FinancialValue(estateMoney(value, currency))
      .monospacedDigit()
      .foregroundStyle(!hidden && signed && (value ?? 0) < 0 ? WorkbenchStyle.negative : Color.primary)
      .lineLimit(1).minimumScaleFactor(0.75)
      .frame(maxWidth: .infinity, alignment: .trailing)
      .accessibilityLabel(label + ": " + (hidden ? FinancialVisibility.hiddenLabel : estateMoney(value, currency)))
  }
}
