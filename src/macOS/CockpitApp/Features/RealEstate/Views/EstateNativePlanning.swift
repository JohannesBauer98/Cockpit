import AppCharts
import AppContracts
import AppPresentation
import DesignSystem
import Foundation
import PortfolioCore
import SwiftUI

struct EstateNativePlanning: View {
  let property: RealEstateProperty
  let properties: [RealEstateProperty]
  let document: PortfolioDocument
  let day: String
  let stamp: DocumentStamp
  let preparing: Bool
  let open: (EstateRecord) -> Void
  let add: (RealEstateKind, RealEstateProperty, UUID?) -> Void
  let switchPage: (RealEstateSection) -> Void
  let save: (RealEstateProperty) -> Void
  @Binding var objectID: UUID?
  @Binding var tab: RealEstatePlanningTab
  @StateObject private var comparisonLoader = EstateReportLoader<EstateComparisonRequest, EstateComparisonReport>()
  @StateObject private var projectionLoader = EstateReportLoader<EstateProjectionRequest, RealEstateProjection>()
  @State private var horizon = 10
  let preview: RealEstatePlanningPreview?
  @State var selectedYear = ""
  @State var showMonths = false
  @State private var monthEnd = ""
  @State private var comparisonMonth = ""
  @State private var cashBasis = EstateCashBasis.before
  @State var capitalAfterTax = false
  @State var showScenarios = false
  @State var taxYear = ""
  @State var exampleTax = false
  @State var exampleScenarios = false
  @State var scenarioA: UUID?
  @State var scenarioB: UUID?
  @State var scenarioSelection: String?
  @State private var throughYear = ""
  @State private var selectedCategory = RealEstatePlanActual.Category.rent
  @State var drawMethod = ""
  @State var refinancing = ""
  @State private var baselineIndex = -1
  @State private var replaceBaseline = false
  @State private var closeMonth = false
  @State private var closingReview: RealEstateClosingReview?
  @Environment(\.hidesFinancialValues) var hidden
  @Environment(\.previewsReportLoading) var previewsLoading

  var currency: String { property.currency }
  private var availableDay: String { min(day, WorkbenchFormat.iso(.now)) }

  private var projectionRequest: EstateProjectionRequest? {
    let key = EstateReportKey(document: stamp, day: day, propertyID: property.id)
    if preparing || tab == .annualCashFlow || (tab == .capital && showScenarios) { return nil }
    if tab == .comparison { return .init(report: key, horizon: 31, useActual: false) }
    let currentYear = Int(day.prefix(4)) ?? 0
    let firstRentYear = property.entries.filter { $0.kind == .rentPlan }.map(\.day).min()
      .flatMap { Int($0.prefix(4)) } ?? currentYear
    let years = max(31, horizon + max(0, firstRentYear - currentYear) + 1)
    return .init(report: key, horizon: years, exampleTax: exampleTax,
      drawMethod: drawMethod.isEmpty ? nil : drawMethod, refinancing: WorkbenchFormat.decimal(refinancing))
  }

  var body: some View {
    let request = projectionRequest
    let phase: EstateReportPhase<RealEstateProjection>? = previewsLoading ? .loading : request.map { projectionLoader.phase(for: $0) }
    let hasOpenRefinancing = phase?.value.flatMap(refinancingDate) != nil
    VStack(alignment: .leading, spacing: 13) {
      planningHeader
      if tab == .annualCashFlow {
        planningPicker
      } else if tab == .taxes {
        HStack {
          planningPicker
          Spacer()
          taxExampleBadge
        }
      } else {
        ViewThatFits(in: .horizontal) {
          HStack(spacing: 10) {
            primaryTabs.fixedSize()
            Spacer(minLength: 10)
            if tab == .forecast && !showMonths { forecastControls(hasOpenRefinancing: hasOpenRefinancing) }
          }
          VStack(alignment: .leading, spacing: 8) {
            planningPicker
            if tab == .forecast && !showMonths { forecastControls(hasOpenRefinancing: hasOpenRefinancing) }
          }
        }
      }
      if tab == .annualCashFlow {
        annualCashFlow
      } else if tab == .capital && showScenarios {
        scenarios()
      } else if let error = phase?.error {
        EstateReportError(message: error)
      } else {
        let plan = phase?.value
        switch tab {
        case .forecast: forecast(plan)
        case .annualCashFlow: EmptyView()
        case .comparison: comparison(plan)
        case .inputs: inputs(plan)
        case .capital: capital(plan)
        case .taxes: taxes(plan)
        }
      }
    }
    .task(id: request) { [property, document] in
      if let request {
        await projectionLoader.load(request, document: request.report.document, interval: "Planning forecast") {
          request.calculate(property: property, document: document)
        }
      }
    }
    .labeledContentStyle(EstateReportValueStyle())
    .onAppear {
      switch preview {
      case .liquidity: showMonths = true
      case .scenarios: showScenarios = true
      case .exampleTax: exampleTax = true
      case .annualStatement, .annualRecorded: break
      case nil: break
      }
    }
    .onChange(of: tab) { _, current in
      if current != .forecast { showMonths = false }
      if current != .capital { showScenarios = false }
    }
  }

  var modeledProperty: RealEstateProperty {
    guard exampleTax else { return property }
    return property.withIllustrativeTax(at: day)
  }

  @ViewBuilder var taxExampleBadge: some View {
    if exampleTax {
      Button(L10n.text("Example tax calculation"), systemImage: "xmark.circle") { exampleTax = false }
        .estateActionStyle()
        .help(L10n.text("Close example calculation"))
    }
  }

  private var visibleTitle: String {
    if tab == .forecast && showMonths { return L10n.text("Liquidity in detail") }
    if tab == .capital && showScenarios { return L10n.text("Compare scenarios") }
    return tab.title
  }

  private var visibleSubtitle: String {
    switch tab {
    case .forecast:
      return L10n.text(showMonths ? "Monthly cash flows and their calculation" :
        "Market value, debt and cash flow calculated by month")
    case .annualCashFlow: return L10n.text("Whole property · %@", currency)
    case .comparison: return L10n.text("Compare recorded payments and the plan for identical months")
    case .capital: return L10n.text(showScenarios ? "Compare holding periods, refinancing and property values" :
      "Track funding needs and equity contributions over time")
    case .inputs: return L10n.text("Edit the inputs that drive the monthly calculation.")
    case .taxes: return L10n.text("Depreciation, taxable income and estimated payments")
    }
  }

  private var planningHeader: some View {
    VStack(alignment: .leading, spacing: 6) {
      if properties.count > 1 {
        Menu {
          ForEach(properties) { item in
            Button(item.name) { objectID = item.id }
          }
          Divider()
          Button(L10n.text("All properties")) { objectID = nil }
        } label: {
          Text(L10n.text("Properties › %@", property.name))
            .lineLimit(1).foregroundStyle(WorkbenchStyle.teal)
        }
        .menuStyle(.borderlessButton)
        .help(L10n.text("Property"))
        .accessibilityLabel(L10n.text("Property"))
        .accessibilityValue(property.name)
      } else {
        Text(L10n.text("Properties › %@", property.name))
          .font(.subheadline).foregroundStyle(WorkbenchStyle.teal)
      }
      PageTitle(title: visibleTitle, subtitle: visibleSubtitle) {
        switch tab {
        case .forecast:
          if showMonths {
            Button(L10n.text("Back to forecast"), systemImage: "chevron.left") { showMonths = false }
          } else {
            Button(L10n.text("Edit planning inputs"), systemImage: "slider.horizontal.3") { tab = .inputs }
              .estatePrimaryActionStyle()
          }
        case .annualCashFlow:
          inputButton(.rentPlan)
        case .capital:
          if showScenarios {
            Button(L10n.text("Back to capital requirement"), systemImage: "chevron.left") { showScenarios = false }
          } else {
            Button(L10n.text("Compare scenarios"), systemImage: "chart.bar.xaxis") { showScenarios = true }
            inputButton(.capital, prominent: true)
          }
        case .taxes:
          inputButton(.tax, prominent: true)
        case .comparison, .inputs:
          EmptyView()
        }
      }
    }
  }

  private var planningPicker: some View {
    Picker(L10n.text("Planning view"), selection: $tab) {
      ForEach(RealEstatePlanningTab.allCases, id: \.self) { item in
        Text(item.navigationTitle).tag(item)
      }
    }.pickerStyle(.menu).fixedSize()
  }

  private var primaryTabs: some View {
    let primary: [RealEstatePlanningTab] = [.forecast, .annualCashFlow, .comparison, .capital, .inputs]
    return EstatePlanningSegments(title: L10n.text("Planning view"), selection: $tab, values: primary) {
      $0.navigationTitle
    }
  }

  private var annualCashFlow: some View {
    EstateAnnualCashFlowPage(property: property, document: document, day: day, bookingDay: availableDay, stamp: stamp,
      initialView: preview, selectedYear: $selectedYear, onTax: { edit(.tax) },
      onLoans: { switchPage(.financing) }, onJournal: { switchPage(.journal) }) { year, years, recordedOnly in
      monthlyLiquidity(year, allYears: years, recordedOnly: recordedOnly)
    }
  }

  private func forecastControls(hasOpenRefinancing: Bool) -> some View {
    ViewThatFits(in: .horizontal) {
      HStack(spacing: 8) {
        refinancingSelector(hasOpenRefinancing: hasOpenRefinancing)
        horizonPicker.fixedSize()
      }
      VStack(alignment: .leading, spacing: 8) {
        refinancingSelector(hasOpenRefinancing: hasOpenRefinancing)
        horizonPicker
      }
    }
  }

  @ViewBuilder private func forecast(_ plan: RealEstateProjection?) -> some View {
    let allYears = plan?.years ?? []
    let start = allYears.firstIndex {
      $0.id >= String(day.prefix(4)) && $0.months.count == 12 && $0.months.allSatisfy { $0.rent > 0 }
    } ?? allYears.firstIndex { $0.id >= String(day.prefix(4)) } ?? 0
    let selected = allYears.firstIndex { $0.id == selectedYear } ?? start
    let first = min(start, selected) + max(0, selected - start - horizon + 1)
    let years = Array(allYears.dropFirst(first).prefix(horizon))
    let year = allYears.indices.contains(selected) ? allYears[selected] : nil
    let modelStart = plan?.months.first.map { String($0.end.prefix(7)) + "-01" }
    let domain = pointDomain(years)
    if !refinancing.isEmpty {
      Text(L10n.text("The scenario keeps the monthly installment and assumes this rate after the fixed period."))
        .font(.caption).foregroundStyle(.secondary)
    }
    if showMonths && (year != nil || plan == nil) {
      monthlyLiquidity(year, allYears: allYears)
    } else {
      if year != nil || plan == nil { forecastMetrics(year, loading: plan == nil) }
      forecastPanels(plan, years: years, year: year, allYears: allYears, modelStart: modelStart, domain: domain)
    }
  }

  private func forecastPanels(_ plan: RealEstateProjection?, years: [RealEstatePlanYear], year: RealEstatePlanYear?,
    allYears: [RealEstatePlanYear], modelStart: String?, domain: ClosedRange<Date>?
  ) -> some View {
    WorkbenchColumns(minimumPrimaryWidth: 460, secondaryWidth: 350, spacing: 13) {
      VStack(alignment: .leading, spacing: 13) {
        EstateTimeChart(title: L10n.text("Value and debt"),
          subtitle: L10n.text("Year-end values in thousands of %@", currency),
          currency: currency, points: estateNativeForecast(years), yearDates: true, dateDomain: domain,
          periods: .init(ends: years.map(\.end), selected: year?.end,
            badge: modelStart.map { L10n.text("Model starts %@", WorkbenchFormat.dayLabel($0)) },
            series: ["Expected market value", "Calculated remaining debt", "Net property value"].map { L10n.text($0) },
            unavailable: Set(years.filter { $0.debt == nil || $0.value == nil }.map(\.end)),
            note: L10n.text("Market value less outstanding debt"), select: selectYear), loading: plan == nil)
        liquidityBasisControls
        if cashBasis == .after && plan?.issues.contains(.unreviewedTax) == true {
          taxPending()
        } else {
          EstateTimeChart(title: L10n.text("Liquidity by year"),
            subtitle: L10n.text("After operating costs, reserves, interest and principal"),
            currency: currency, points: years.flatMap { y in
              estatePoints(day: y.end, values: cashBasis.values(before: y.cashFlow, after: y.cashAfterTax))
            }, style: .bars, dateDomain: domain,
            periods: .init(ends: years.map(\.end), selected: year?.end, series: cashBasis.series,
              unavailable: Set(years.filter { cashBasis.isMissing(before: $0.cashFlow, after: $0.cashAfterTax) }.map(\.end)),
              select: selectYear), loading: plan == nil)
        }
        if year != nil || plan == nil {
          EstateForecastYears(years: years, selectedYear: year?.id ?? selectedYear,
            currency: currency, basis: cashBasis, loading: plan == nil) {
            selectedYear = $0
          }
        }
      }

      VStack(alignment: .leading, spacing: 13) {
        if let year, let plan {
          yearInspector(year, allYears: allYears, modelStart: modelStart)
          if let date = refinancingDate(plan) { refinancingNotice(date) }
          assumptions(year, plan: plan)
        } else if plan == nil {
          reportPanel(L10n.text("Calculation details")) {
            EstatePendingValues(["Effective rent", "Operating costs", "Reserve contributions", "Interest", "Principal", "Cash flow before tax"])
          }
          reportPanel(L10n.text("Assumptions used")) {
            EstatePendingValues(["Annual rent growth", "Vacancy", "Market value growth"])
          }
        } else if let date = plan.flatMap(refinancingDate) { refinancingNotice(date) }
      }
    }
  }

  private func forecastMetrics(_ year: RealEstatePlanYear?, loading: Bool) -> some View {
    ViewThatFits(in: .horizontal) {
      HStack(spacing: 10) { forecastCards(year, loading: loading) }
      LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 10) {
        forecastCards(year, loading: loading)
      }
    }
  }

  @ViewBuilder private func forecastCards(_ year: RealEstatePlanYear?, loading: Bool) -> some View {
    forecastMetric("Property market value", year: year?.id, amount: year?.value, symbol: "house",
      detail: L10n.text("Valuation and growth assumption"), loading: loading)
    forecastMetric("Outstanding debt", year: year?.id, amount: year?.debt, symbol: "building.columns",
      detail: L10n.text("Calculated from loan movements"), loading: loading)
    forecastMetric("Net property value", year: year?.id, amount: year?.equity, symbol: "chart.line.uptrend.xyaxis",
      detail: L10n.text("Market value less outstanding debt"), loading: loading)
    forecastMetric("Cash flow", year: year?.id, amount: year?.cashFlow, symbol: "arrow.left.arrow.right",
      detail: L10n.text("Before tax, after principal and reserves"), showsLoss: true, loading: loading)
  }

  private func forecastMetric(_ key: String, year: String?, amount: Decimal?, symbol: String,
    detail: String, showsLoss: Bool = false, loading: Bool) -> some View
  {
    MetricCard(title: year.map { L10n.text(key) + " · " + $0 } ?? L10n.text(key), value: estateForecastMoney(amount, currency), detail: detail,
      symbol: symbol, isLoading: loading, valueColor: showsLoss && (amount ?? 0) < 0 ? WorkbenchStyle.negative : .primary)
      .frame(minWidth: 150)
  }

  func refinancingDate(_ plan: RealEstateProjection) -> String? {
    plan.issues.compactMap { issue -> String? in
      if case .refinancing(_, let date) = issue { return date }
      return nil
    }.min()
  }

  func refinancingNotice(_ date: String) -> some View {
    let begins = WorkbenchFormat.day(date).flatMap {
      WorkbenchFormat.calendar.date(byAdding: .day, value: 1, to: $0)
    }.map(WorkbenchFormat.iso)
    return HStack(alignment: .top, spacing: 9) {
      Image(systemName: "exclamationmark.triangle").accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 4) {
        Text(L10n.text("Refinancing open from %@", WorkbenchFormat.dayLabel(begins ?? date)))
          .font(.subheadline.weight(.semibold))
        Text(L10n.text("Debt and cash flow remain open from that date in the base forecast."))
          .fixedSize(horizontal: false, vertical: true)
        Button(L10n.text("Review loans")) { switchPage(.financing) }
          .estateActionStyle()
      }
      Spacer(minLength: 0)
    }
    .padding(12)
    .foregroundStyle(WorkbenchStyle.gold)
    .background(WorkbenchStyle.gold.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
    .overlay {
      RoundedRectangle(cornerRadius: 8).strokeBorder(WorkbenchStyle.gold.opacity(0.20))
        .allowsHitTesting(false).accessibilityHidden(true)
    }
  }

  func assumptions(_ year: RealEstatePlanYear, plan: RealEstateProjection) -> some View {
    let rent = property.entries.filter { $0.kind == .rentPlan && $0.day <= year.end }.max { $0.day < $1.day }
    let acquisitions = property.entries.filter { $0.kind == .acquisition }
    let purchase = acquisitions.filter { !$0.planned && $0.day <= day }.max { $0.day < $1.day }
      ?? acquisitions.filter(\.planned).min { $0.day < $1.day }
    return Panel {
      VStack(alignment: .leading, spacing: 10) {
        PanelTitle(L10n.text("Assumptions used"))
        VStack(alignment: .leading, spacing: 7) {
          assumption("Annual rent growth", rent?.number("growth") ?? (rent == nil ? nil : 0), annual: true)
          Divider()
          assumption("Vacancy", rent?.number("vacancy") ?? (rent == nil ? nil : 0))
          Divider()
          assumption("Market value growth", purchase?.number("valueGrowth") ?? 0, annual: true)
        }
        HStack {
          Button(L10n.text("View planning inputs")) { tab = .inputs }.estateActionStyle()
          Spacer(minLength: 4)
          Button(L10n.text("Estimated taxes")) { tab = .taxes }.estateActionStyle()
        }
        if plan.issues.contains(where: { issue in
          if case .refinancing = issue { return false }
          return true
        }) {
          Button(L10n.text("Review planning checks")) { tab = .inputs }.estateActionStyle()
        }
      }.padding(WorkbenchStyle.panelInset)
    }
  }

  func assumption(_ key: String, _ amount: Decimal?, annual: Bool = false) -> some View {
    let formatted = WorkbenchFormat.percent(amount.map { NSDecimalNumber(decimal: $0).doubleValue },
      fractionDigits: 0...2)
    return LabeledContent(L10n.text(key)) {
      FinancialValue(annual && amount != nil ? L10n.text("%@ per year", formatted) : formatted)
        .monospacedDigit()
    }
  }

  private var horizonPicker: some View {
    EstatePlanningSegments(title: L10n.text("Forecast horizon"), selection: $horizon, values: [5, 10, 30]) {
      L10n.text("%lld years", $0)
    }
  }

  func yearPicker(_ years: [RealEstatePlanYear], chosen: RealEstatePlanYear) -> some View {
    Picker(L10n.text("Year"), selection: Binding(
      get: { chosen.id }, set: { selectedYear = $0 })) {
        ForEach(years) { Text($0.id).tag($0.id) }
      }
      .labelsHidden().fixedSize()
  }

  func refinancingSelector(hasOpenRefinancing: Bool) -> some View {
    Picker(L10n.text("Variant refinancing rate"), selection: $refinancing) {
      Text(L10n.text(hasOpenRefinancing ? "Base forecast · refinancing open" : "Base forecast · contract terms")).tag("")
      Text(L10n.text("Example: %@", WorkbenchFormat.number("3.50") + " %")).tag("3.50")
      Text(L10n.text("Example: %@", WorkbenchFormat.number("4.50") + " %")).tag("4.50")
    }.labelsHidden().fixedSize()
  }

  var drawSelector: some View {
    Picker(L10n.text("Disbursement scenario"), selection: $drawMethod) {
      Text(L10n.text("Saved assumptions")).tag("")
      Text(L10n.text("By milestone")).tag("milestones")
      Text(L10n.text("Monthly in equal parts")).tag("linear")
      Text(L10n.text("At completion")).tag("atCompletion")
    }.fixedSize()
  }

  private func yearInspector(_ year: RealEstatePlanYear, allYears: [RealEstatePlanYear], modelStart: String?) -> some View {
    Panel {
      VStack(alignment: .leading, spacing: 11) {
        PanelTitle(title: L10n.text("Calculation details") + " · " + year.id,
          subtitle: modelStart.map { L10n.text("Monthly calculation from %@", WorkbenchFormat.dayLabel($0)) }) {
          yearPicker(allYears, chosen: year)
        }
        VStack(alignment: .leading, spacing: 7) {
          valueLine("Effective rent", year.rent, currency)
          Divider()
          valueLine("Operating costs", -year.operatingCosts, currency)
          Divider()
          valueLine("Reserve contributions", -year.reserves, currency)
          Divider()
          valueLine("Interest", year.interest.map { -$0 }, currency)
          Divider()
          valueLine("Principal", year.principal.map { -$0 }, currency)
          if year.constructionInterest != 0 || year.commitmentInterest != 0 {
            Divider()
            valueLine("Construction-period interest", year.constructionInterest.map { -$0 }, currency)
            valueLine("Commitment interest", year.commitmentInterest.map { -$0 }, currency)
          }
          Divider()
          LabeledContent(L10n.text("Cash flow before tax")) {
            FinancialValue(estateMoney(year.cashFlow, currency)).monospacedDigit()
              .foregroundStyle((year.cashFlow ?? 0) < 0 ? WorkbenchStyle.negative : Color.primary)
          }.fontWeight(.semibold)
          valueLine("Estimated tax payment or refund", year.tax, currency)
          valueLine("After estimated taxes", year.cashAfterTax, currency)
        }
        Button {
          showMonths = true
        } label: {
          HStack(spacing: 4) {
            Text(L10n.text("Show monthly values"))
            Image(systemName: "chevron.right").font(.caption.weight(.semibold)).accessibilityHidden(true)
          }
        }.estateActionStyle()
      }.padding(WorkbenchStyle.panelInset)
    }
  }


  func selectYear(_ end: String) { selectedYear = String(end.prefix(4)) }

  private var liquidityBasisControls: some View {
    HStack {
      EstatePlanningSegments(title: L10n.text("Cash flow basis"), selection: $cashBasis, values: EstateCashBasis.allCases) {
        $0.title
      }
      Spacer()
      taxExampleBadge
    }
  }

  func taxPending() -> some View {
    reportPanel(L10n.text("Tax estimate pending"),
      subtitle: L10n.text("Review depreciation and the payment month to include estimated taxes.")) {
      Button(L10n.text("Estimated taxes"), systemImage: "doc.text") { tab = .taxes }.estateActionStyle()
    }
  }

  private func monthlyLiquidity(_ year: RealEstatePlanYear?, allYears: [RealEstatePlanYear], recordedOnly: Bool = false) -> some View {
    let months = year?.months ?? []
    let month = months.first(where: { $0.end == monthEnd }) ?? months.first
    let loading = year == nil
    let basis = recordedOnly ? EstateCashBasis.before : cashBasis
    return VStack(alignment: .leading, spacing: 13) {
      HStack {
        if !recordedOnly { liquidityBasisControls }
        if let year { yearPicker(allYears, chosen: year) }
      }
      HStack {
        metric("Cash flow before tax", year?.cashFlow, "arrow.left.arrow.right", L10n.text("Before tax, after principal and reserves"), loading: loading)
        if !recordedOnly {
          metric("Estimated tax payment or refund", year?.tax, "doc.text", L10n.text("In the modeled payment year"), loading: loading)
          metric("After estimated taxes", year?.cashAfterTax, "chart.bar", L10n.text(!loading && year?.cashAfterTax == nil
            ? "Tax or financing inputs pending" : "Includes estimated tax cash flows"), loading: loading)
        }
      }
      WorkbenchColumns(minimumPrimaryWidth: 470, secondaryWidth: 320) {
        VStack(alignment: .leading, spacing: 13) {
          if !loading && basis == .after && months.allSatisfy({ $0.taxPayment == nil }) { taxPending() }
          else {
            EstateTimeChart(title: L10n.text("Payments by month"),
              subtitle: L10n.text("Choose a month to inspect its payment breakdown."),
              currency: currency, points: months.flatMap { m in
                estatePoints(day: m.end, values: basis.values(before: m.operatingCash, after: m.cashAfterTax))
              }, style: .bars, periods: .init(ends: months.map(\.end), selected: month?.end,
                monthly: true, series: basis.series,
                unavailable: Set(months.filter { basis.isMissing(before: $0.operatingCash, after: $0.cashAfterTax) }.map(\.end)),
                select: { monthEnd = $0 }), loading: loading)
          }
          monthsTable(months, selected: month?.end, loading: loading)
        }

        if loading {
          reportPanel(L10n.text("Calculation details")) {
            EstatePendingValues(["Effective rent", "Operating costs", "Interest", "Principal", "Cash flow before tax"])
          }
        } else if let month {
          VStack(alignment: .leading, spacing: 13) {
            reportPanel(L10n.text("Calculation details") + " · " + estateMonthLabel(month.end)) {
              if month.hasUnavailableBookings {
                Label(L10n.text("Check the linked property payments."), systemImage: "exclamationmark.triangle")
                  .foregroundStyle(.secondary)
              }
              valueLine("Effective rent", month.hasUnavailableBookings ? nil : month.rent, currency)
              valueLine("Operating costs", month.hasUnavailableBookings ? nil : -month.operatingCosts, currency)
              valueLine("Reserve contributions", month.hasUnavailableBookings ? nil : -month.reserves, currency)
              valueLine("Interest", month.interest.map { -$0 }, currency)
              valueLine("Principal", month.principal.map { -$0 }, currency)
              valueLine("Construction-period interest", month.constructionInterest.map { -$0 }, currency)
              valueLine("Commitment interest", month.commitmentInterest.map { -$0 }, currency)
              Divider()
              valueLine("Cash flow before tax", month.operatingCash, currency)
              if recordedOnly {
                valueLine("Booked tax payment or refund", month.taxPayment, currency)
                valueLine("Cash flow after booked taxes", month.cashAfterTax, currency)
              } else {
                valueLine("Estimated tax payment or refund", month.taxPayment, currency)
                valueLine("After estimated taxes", month.cashAfterTax, currency)
                Divider()
                valueLine("Purchase payments", month.purchasePayments.map { -$0 }, currency)
                valueLine("Disbursements", month.drawdowns, currency)
                Button(RealEstatePlanningTab.capital.title) { tab = .capital }.estateActionStyle()
              }
            }
            if !recordedOnly {
              reportPanel(L10n.text("Purchase and loan drawdowns"),
                subtitle: L10n.text("Purchase payments and drawdowns are included in capital requirements.")) {
                Button(RealEstatePlanningTab.taxes.title) { tab = .taxes }.estateActionStyle()
              }
            }
          }
        }
      }
    }
  }

  private func monthsTable(_ months: [RealEstatePlanMonth], selected: String?, loading: Bool) -> some View {
    EstateTable(title: L10n.text("Monthly calculation"),
      subtitle: L10n.text("Cash amounts during the month and balance at month end."),
      headers: ["Month", "Effective rent", "Interest", "Principal", "Cash flow before tax",
        "Estimated tax effect", "After estimated taxes"].map { L10n.text($0) },
      rows: months.map { m in
        let financingInterest: Decimal? = if let interest = m.interest,
          let construction = m.constructionInterest, let commitment = m.commitmentInterest { interest + construction + commitment }
          else { nil }
        return EstateTableRow(id: planRowID(m.end), cells: [
          .init(text: estateMonthLabel(m.end), sortKey: m.end),
          .money(m.hasUnavailableBookings ? nil : m.rent, currency: currency),
          .money(financingInterest.map { -$0 }, currency: currency), .money(m.principal.map { -$0 }, currency: currency),
          .money(m.operatingCash, currency: currency, label: L10n.text(m.isRecorded ? "Recorded" : "Forecast")),
          .money(m.taxPayment, currency: currency), .money(m.cashAfterTax, currency: currency)
        ])
      }, financialColumns: [1,2,3,4,5,6], selection: Binding(
        get: { selected.map(planRowID) },
        set: { id in if let month = months.first(where: { planRowID($0.end) == id }) { monthEnd = month.end } }), loading: loading)
  }

  @ViewBuilder private func comparison(_ plan: RealEstateProjection?) -> some View {
    let history = property.planningHistory ?? []
    let source = history.indices.contains(baselineIndex) ? history[baselineIndex] : property.planningBaseline
    var comparisonProperty: RealEstateProperty {
      var copy = property
      copy.planningBaseline = source
      return copy
    }
    let available = (plan?.years ?? []).filter { $0.id <= String(availableDay.prefix(4)) }
    let selected = available.first { $0.id == throughYear } ?? available.last
    let cutoff = selected?.months.last(where: { $0.end <= availableDay })?.end
    let request = cutoff.map {
      EstateComparisonRequest(report: .init(document: stamp, day: $0, propertyID: property.id),
        baselineIndex: baselineIndex)
    }
    let phase: EstateReportPhase<EstateComparisonReport>? = previewsLoading ? .loading : request.map { comparisonLoader.phase(for: $0) }
    let values = phase?.value
    let comparison = values?.total
    let planTotal = comparison.flatMap { comparableTotal($0.plan) }
    let actualTotal = comparison?.actual.flatMap(comparableTotal)
    let delta = actualTotal.flatMap { actual in planTotal.map { actual - $0 } }
    HStack {
      if selected != nil {
        Picker(L10n.text("Year"), selection: Binding(get: { selected?.id ?? "" }, set: { throughYear = $0 })) {
          ForEach(available) { Text($0.id).tag($0.id) }
        }.fixedSize()
      }
      if let cutoff {
        Text(L10n.text("Through %@", WorkbenchFormat.dayLabel(cutoff))).foregroundStyle(.secondary)
      }
      Spacer()
      if !history.isEmpty {
        Picker(L10n.text("Comparison plan"), selection: $baselineIndex) {
          Text(L10n.text("Current comparison plan")).tag(-1)
          ForEach(history.indices, id: \.self) { i in
            Text(L10n.text("Version %lld · %@", i+1, WorkbenchFormat.dayLabel(history[i].approvedOn))).tag(i)
          }
        }.fixedSize()
      }
      Button(L10n.text("Approve comparison plan"), systemImage: "checkmark.seal") { replaceBaseline = true }
        .disabled(hidden || plan?.months.isEmpty != false)
      Button(L10n.text("Close reporting months"), systemImage: "calendar.badge.checkmark") {
        guard let cutoff, let first = plan?.months.first else { return }
        closingReview = RealEstateClosingReview(property: property, from: String(first.end.prefix(7)) + "-01",
          through: cutoff, in: document)
        closeMonth = true
      }
        .disabled(hidden || cutoff == nil || plan?.months.isEmpty != false ||
          (property.planningClosedThrough.map { $0 >= (cutoff ?? "") } ?? false))
    }
    .task(id: request) { [document, comparisonProperty] in
      if let request, let selected {
        await comparisonLoader.load(request, document: request.report.document, interval: "Plan and actual") {
          try EstateComparisonReport(property: comparisonProperty, document: document,
            year: selected, through: request.report.day)
        }
      }
    }
    .confirmationDialog(L10n.text("Save this calculation as the comparison plan?"), isPresented: $replaceBaseline) {
      Button(L10n.text("Approve comparison plan")) {
        guard let plan else { return }
        var updated = property
        if let previous = updated.planningBaseline { updated.planningHistory = history + [previous] }
        baselineIndex = -1
        updated.planningBaseline = RealEstatePlanningBaseline(approvedOn: WorkbenchFormat.iso(.now), plan: plan)
        save(updated)
      }
    } message: {
      Text(L10n.text("This replaces the previous comparison plan. Later edits only update the working forecast."))
    }
    .confirmationDialog(L10n.text("Close the reporting period?"), isPresented: $closeMonth) {
      if closingReview?.brokenLinks.isEmpty == true {
        Button(L10n.text("Close reporting months")) {
          guard let cutoff else { return }
          var updated = property
          updated.planningClosedThrough = cutoff
          save(updated)
        }
      } else {
        ForEach(Array((closingReview?.brokenLinks ?? []).prefix(3))) { entry in
          Button(L10n.text("Repair %@", entry.name)) {
            open(EstateRecord(owner: property, entry: entry))
          }
        }
        Button(RealEstateSection.journal.title) { switchPage(.journal) }
      }
    } message: {
      if let review = closingReview {
        Text(L10n.text("%lld months without postings · %lld open rent items · %lld broken links",
          review.emptyMonths.count, review.unpaidRents, review.brokenLinks.count)
          + "\n" + L10n.text("Months without postings count as zero. Repair broken links before closing."))
      }
    }
    if let values, let comparison, let cutoff, let selected {
      HStack {
        metric("Forecast before tax", planTotal, "flag", source.map {
          L10n.text("Approved %@", WorkbenchFormat.dayLabel($0.approvedOn))
        } ?? L10n.text("Working assumptions"))
        metric("Recorded before tax", actualTotal, "list.bullet.rectangle", WorkbenchFormat.dayLabel(cutoff))
        metric("Actual minus plan", delta, "arrow.left.arrow.right", L10n.text("Same reporting months"))
        metric("Outstanding debt", values.debt, "building.columns", L10n.text("Confirmed balances"))
      }
      if !(property.planningClosedThrough.map { $0 >= cutoff } ?? false) {
        Label(L10n.text("Current postings are provisional until the reporting months are closed."),
          systemImage: "clock").foregroundStyle(.secondary)
      }
      let committedMonths = selected.months.filter { $0.end <= cutoff }
      if comparison.actual == nil {
        reportPanel(L10n.text(comparison.entries.isEmpty ? "No confirmed bookings" : "Check the linked property payments."),
          subtitle: L10n.text("Booked amounts will appear once matching property payments are recorded.")) {
          Button(L10n.text("Property journal"), systemImage: "list.bullet.rectangle") { switchPage(.journal) }
            .estateActionStyle()
          Button(RealEstateKind.expense.addTitle, systemImage: "plus") { addActualExpense(at: cutoff) }
            .disabled(hidden).estateActionStyle()
        }
      } else {
        let month = committedMonths.first(where: { $0.end == comparisonMonth })
        let detail = month.flatMap { values.months[$0.end] } ?? comparison
        comparisonChart(months: committedMonths, points: comparisonPoints(committedMonths, values: values.months),
          selected: month?.end, loading: false)
        HStack {
          if let month {
            Button(L10n.text("Show full reporting period"), systemImage: "calendar") { comparisonMonth = "" }
              .estateActionStyle()
            Text(estateMonthLabel(month.end)).foregroundStyle(.secondary)
          }
          Spacer()
          Button(L10n.text("Property journal"), systemImage: "list.bullet.rectangle") { switchPage(.journal) }
            .estateActionStyle()
        }
        WorkbenchColumns(minimumPrimaryWidth: 425, secondaryWidth: 310) {
          categoryTable(detail)

          actualInspector(detail)
        }
      }
    } else if plan == nil || phase?.isLoading == true {
      HStack {
        metric("Forecast before tax", nil, "flag", L10n.text("Working assumptions"), loading: true)
        metric("Recorded before tax", nil, "list.bullet.rectangle", WorkbenchFormat.dayLabel(cutoff ?? day), loading: true)
        metric("Actual minus plan", nil, "arrow.left.arrow.right", L10n.text("Same reporting months"), loading: true)
        metric("Outstanding debt", nil, "building.columns", L10n.text("Confirmed balances"), loading: true)
      }
      comparisonChart(months: [], points: [], selected: nil, loading: true)
      WorkbenchColumns(minimumPrimaryWidth: 425, secondaryWidth: 310) {
        categoryTable(nil)
        reportPanel(L10n.text("Recorded payments"), subtitle: categoryTitle(selectedCategory)) {
          ReportTableLoading(titles: [L10n.text("Date"), L10n.text("Amount")], rowCount: 3, rowHeight: 28)
        }
      }
    } else if let error = phase?.error {
      EstateReportError(message: error)
    } else {
      reportPanel(L10n.text("Plan and actual")) {
        Text(L10n.text("Select a reporting year with completed calendar months."))
          .foregroundStyle(.secondary)
      }
    }
    if let day = property.planningClosedThrough {
      Text(L10n.text("Months closed through %@", WorkbenchFormat.dayLabel(day))).font(.caption)
      Button(L10n.text("Reopen reporting months")) {
        var updated = property
        updated.planningClosedThrough = nil
        save(updated)
      }.disabled(hidden)
    }
  }

  func addActualExpense(at end: String) {
    guard !hidden else { return }
    let entry = RealEstateEntry(kind: .expense, name: RealEstateKind.expense.title, day: min(end, availableDay))
    open(EstateRecord(owner: property, entry: entry))
  }

  private func comparisonChart(months: [RealEstatePlanMonth], points: [EstatePoint],
    selected: String?, loading: Bool
  ) -> some View {
    EstateTimeChart(title: L10n.text("Cash flow within the same period"),
      subtitle: L10n.text("Recorded payments versus the plan before personal taxes."),
      currency: currency, points: points, style: .bars,
      periods: .init(ends: months.map(\.end), selected: selected, monthly: true,
        series: [L10n.text("Planned"), L10n.text("Confirmed")], select: { comparisonMonth = $0 }), loading: loading)
  }

  private func comparisonPoints(_ months: [RealEstatePlanMonth], values: [String: RealEstatePlanActual]) -> [EstatePoint] {
    months.flatMap { month -> [EstatePoint] in
      guard let data = values[month.end] else { return [] }
      return estatePoints(day: month.end, values: [
        (L10n.text("Planned"), comparableTotal(data.plan)),
        (L10n.text("Confirmed"), data.actual.flatMap(comparableTotal))
      ])
    }
  }

  private func comparableTotal(_ values: [RealEstatePlanActual.Category: Decimal]) -> Decimal? {
    values.count == RealEstatePlanActual.categories.count ? values.values.reduce(0,+) : nil
  }

  private func categoryTable(_ data: RealEstatePlanActual?) -> some View {
    let categories = RealEstatePlanActual.categories
    let ordered = categories.indices.sorted { lhs, rhs in
      func magnitude(_ index: Int) -> Decimal {
        let category = categories[index]
        guard let expected = data?.plan[category], let actual = data?.actual?[category] else { return -1 }
        return abs(actual - expected)
      }
      let larger = magnitude(lhs)
      let smaller = magnitude(rhs)
      return larger == smaller ? lhs < rhs : larger > smaller
    }
    return EstateTable(title: L10n.text("Difference by category"), subtitle: L10n.text("Open a category to view recorded payments."),
      headers: ["Category", "Planned", "Confirmed", "Actual minus plan"].map { L10n.text($0) },
      rows: (data == nil ? [] : ordered).map { index in
        let category = categories[index]
        let expected = data?.plan[category]
        let actual = data?.actual?[category]
        return EstateTableRow(id: planRowID("2026-01-0" + String(index + 1)), cells: [
          .init(text: categoryTitle(category)), .money(expected, currency: currency),
          .money(actual, currency: currency), .money(actual.flatMap { a in expected.map { a - $0 } }, currency: currency)
        ])
      }, financialColumns: [1,2,3], open: { id in
        if let index = categories.indices.first(where: { planRowID("2026-01-0" + String($0+1)) == id }) {
          selectedCategory = categories[index]
        }
      }, loading: data == nil)
  }

  private func actualInspector(_ data: RealEstatePlanActual) -> some View {
    reportPanel(L10n.text("Recorded payments"), subtitle: categoryTitle(selectedCategory)) {
      let entries = data.entries.filter { entry in
        switch selectedCategory {
        case .rent: entry.kind == .rent
        case .costs: [.rent, .expense, .refund, .settlement].contains(entry.kind)
        case .reserve: entry.kind == .reserve
        case .interest, .principal: [.payment, .payoff].contains(entry.kind)
        case .constructionInterest, .commitmentInterest:
          entry.kind == .constructionInterest &&
            (entry.values["category"] == "commitment") == (selectedCategory == .commitmentInterest)
        }
      }
      if entries.isEmpty { Text(L10n.text("No payments in this period")).foregroundStyle(.secondary) }
      ForEach(entries) { entry in
        Button { open(EstateRecord(owner: property, entry: entry)) } label: {
          Label(entry.name + " · " + WorkbenchFormat.dayLabel(entry.day), systemImage: "doc.text")
        }.disabled(hidden).estateActionStyle()
      }
    }
  }

  private func categoryTitle(_ category: RealEstatePlanActual.Category) -> String {
    let key = switch category {
    case .rent: "Effective rent"
    case .costs: "Operating costs"
    case .reserve: "Reserve contributions"
    case .interest: "Interest"
    case .principal: "Principal"
    case .constructionInterest: "Construction-period interest"
    case .commitmentInterest: "Commitment interest"
    }
    return L10n.text(key)
  }

  private func inputs(_ plan: RealEstateProjection?) -> some View {
    VStack(alignment: .leading, spacing: WorkbenchStyle.pageSpacing) {
      HStack {
        metric("Total investment", plan?.investment, "house", L10n.text("Acquisition"), loading: plan == nil)
        metric("Loan commitments", plan?.commitments, "building.columns", L10n.text("Planned financing"), loading: plan == nil)
        metric("Capital contribution", plan?.initialCapital, "wallet.bifold", L10n.text("Initial equity"), loading: plan == nil)
        metric("Funding buffer", plan?.purchaseFundingBuffer, "arrow.left.arrow.right", L10n.text("Before construction and operating costs"), loading: plan == nil)
      }
      WorkbenchColumns(minimumPrimaryWidth: 460, secondaryWidth: 320) {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 225), spacing: 12)], alignment: .leading, spacing: 12) {
          inputTile("Acquisition", "Price, closing costs and completion", "house", amount: plan?.investment, loading: plan == nil) { edit(.acquisition) }
          inputTile("Rent forecast", "Rent, vacancy and operating costs", "key") { edit(.rentPlan) }
          inputTile("Property financing", "Commitments, interest and repayments", "building.columns", amount: plan?.commitments, loading: plan == nil) {
            switchPage(.financing)
          }
          inputTile("Construction phase", "Milestones, drawdowns and construction interest", "hammer") {
            switchPage(.construction)
          }
          inputTile("Capital contribution", "Opening equity and additional contributions", "wallet.bifold", amount: plan?.initialCapital, loading: plan == nil) {
            tab = .capital
          }
          inputTile("Taxes and depreciation", "Tax year, depreciation and payment month", "doc.text") { tab = .taxes }
        }

        if let plan { issues(plan) }
        else {
          reportPanel(L10n.text("Planning checks")) {
            ReportTableLoading(titles: [L10n.text("Details")], rowCount: 3, rowHeight: 28)
          }
        }
      }
    }
  }

  private func inputTile(_ title: String, _ description: String, _ symbol: String, amount: Decimal? = nil, loading: Bool = false,
    action: @escaping () -> Void
  ) -> some View {
    reportPanel(L10n.text(title), subtitle: L10n.text(description)) {
      if loading || amount != nil {
        LoadingValueLabel(isLoading: loading && !hidden, width: 78, height: 9, loadingLabel: L10n.text("Calculating…")) {
          FinancialValue(estateMoney(amount, currency)).font(.headline.monospacedDigit())
        }
      }
      Button(action: action) {
        Label(L10n.text("Open %@", L10n.text(title)), systemImage: symbol)
      }.estateActionStyle()
    }
  }

  func edit(_ kind: RealEstateKind) {
    guard !hidden else { return }
    if let existing = property.entries.filter({ $0.kind == kind }).min(by: { $0.day < $1.day }) {
      open(EstateRecord(owner: property, entry: existing))
    } else { add(kind, property, nil) }
  }

  func inputButton(_ kind: RealEstateKind, prominent: Bool = false) -> some View {
    let exists = property.entries.contains { $0.kind == kind }
    let title = exists ? L10n.text("Edit %@", kind.title) : kind.addTitle
    return Group {
      if prominent {
        Button(title, systemImage: "pencil") { edit(kind) }.estatePrimaryActionStyle()
      } else {
        Button(title, systemImage: "pencil") { edit(kind) }.estateActionStyle()
      }
    }.disabled(hidden)
  }

  private func issues(_ plan: RealEstateProjection) -> some View {
    reportPanel(L10n.text("Planning checks")) {
      if plan.issues.isEmpty {
        Label(L10n.text("No open planning inputs"), systemImage: "checkmark.circle")
      }
      ForEach(plan.issues, id: \.self) { issue in
        issueRow(issue)
      }
    }
  }

  private func issueRow(_ issue: RealEstateProjection.Issue) -> some View {
    let text: String
    let target: RealEstateSection?
    let loan: UUID?
    switch issue {
    case .constructionAfterHandover(let day):
      text = L10n.text("Construction milestone after completion · %@", WorkbenchFormat.dayLabel(day))
      target = .construction; loan = nil
    case .incompletePurchaseSchedule:
      text = L10n.text("Check the purchase payment schedule."); target = .construction; loan = nil
    case .debtBalance(let id):
      text = L10n.text("Confirmed balance pending"); target = .financing; loan = id
    case .loanTerms(let id):
      text = L10n.text("Loan terms or repayment are incomplete."); target = .financing; loan = id
    case .refinancing(let id, let end):
      text = L10n.text("Refinancing open after %@", WorkbenchFormat.dayLabel(end)); target = .financing; loan = id
    case .unreviewedTax:
      text = L10n.text("Tax assumptions require review."); target = nil; loan = nil
    case .insufficientFunding:
      text = L10n.text("Part of the purchase requires additional equity."); target = nil; loan = nil
    case .brokenPaymentLink:
      text = L10n.text("Check the linked property payments."); target = .journal; loan = nil
    }
    return Button {
      if let target { switchPage(target) }
      else if issue == .unreviewedTax { tab = .taxes }
      else { tab = .capital }
    } label: {
      let name = loan.flatMap { id in property.entries.first { $0.id == id }?.name }
      Label(name.map { $0 + " · " + text } ?? text, systemImage: "exclamationmark.triangle")
        .fixedSize(horizontal: false, vertical: true)
    }.estateActionStyle()
  }

  func metric(_ key: String, _ amount: Decimal?, _ symbol: String, _ detail: String, loading: Bool = false) -> some View {
    MetricCard(title: L10n.text(key), value: estateMoney(amount, currency), detail: detail, symbol: symbol, isLoading: loading)
  }
}

func estateNativeForecast(_ years: [RealEstatePlanYear]) -> [EstatePoint] {
  annualPoints(years, key: \.value, label: "Expected market value") +
    annualPoints(years, key: \.debt, label: "Calculated remaining debt") +
    annualPoints(years, key: \.equity, label: "Net property value")
}

func annualPoints(_ years: [RealEstatePlanYear], key: KeyPath<RealEstatePlanYear, Decimal?>,
  label: String
) -> [EstatePoint] {
  var segment = 0
  return years.flatMap { year in
    guard let amount = year[keyPath: key] else { segment += 1; return [EstatePoint]() }
    return estatePoints(day: year.end, values: [(L10n.text(label), amount)], segment: segment)
  }
}

private func pointDomain(_ years: [RealEstatePlanYear]) -> ClosedRange<Date>? {
  guard let first = years.first.flatMap({ WorkbenchFormat.day($0.end) }),
    let last = years.last.flatMap({ WorkbenchFormat.day($0.end) }),
    let start = WorkbenchFormat.calendar.date(byAdding: .month, value: -6, to: first),
    let end = WorkbenchFormat.calendar.date(byAdding: .month, value: 6, to: last),
    start < end else { return nil }
  return start...end
}

private func planRowID(_ day: String) -> UUID {
  let digits = day.filter(\.isNumber)
  return UUID(uuidString: "00000000-0000-0000-0000-0000" + digits) ?? UUID()
}
