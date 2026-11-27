import AppCharts
import AppContracts
import AppPresentation
import DesignSystem
import PortfolioCore
import SwiftUI

package enum EstateLoanDetailTab: String, CaseIterable, Sendable {
  case terms, history, activity

  var title: String {
    switch self {
    case .terms: L10n.text("Loan terms")
    case .history: L10n.text("Outstanding debt history")
    case .activity: L10n.text("Loan activity")
    }
  }
}

private struct EstateLoanDetailPreviewKey: EnvironmentKey {
  static let defaultValue: EstateLoanDetailTab? = nil
}

extension EnvironmentValues {
  package var previewsEstateLoanDetail: EstateLoanDetailTab? {
    get { self[EstateLoanDetailPreviewKey.self] }
    set { self[EstateLoanDetailPreviewKey.self] = newValue }
  }
}

struct EstateLoanContracts: View {
  let phase: EstateReportPhase<EstateFinancingValues>
  let document: PortfolioDocument
  let report: EstateReportKey
  let showProperty: Bool
  @Binding var search: String
  @Binding var selectedID: UUID?
  var clearPropertyScope: (() -> Void)?
  let open: (EstateRecord) -> Void
  let add: (RealEstateKind, RealEstateProperty, UUID?) -> Void
  let confirmLoan: (EstateRecord) -> Void
  let confirmBalance: (EstateRecord) -> Void
  let requestRemoval: (EstateRecord) -> Void
  let actions: (EstateRecord) -> AnyView
  @State private var tab: EstateLoanDetailTab = .terms
  @State private var kind: RealEstateKind?
  @State private var status: String?
  @Environment(\.hidesFinancialValues) private var hidden
  @Environment(\.previewsEstateLoanDetail) private var previewTab

  private var day: String { report.day }
  private var contracts: [EstateLoanContract] {
    let query = WorkbenchFormat.trimmed(search)
    return (phase.value?.contracts ?? []).filter {
      query.isEmpty || $0.loan.name.localizedStandardContains(query) || $0.owner.name.localizedStandardContains(query)
    }
  }

  var body: some View {
    let contracts = contracts
    let selected = contracts.first { $0.id == selectedID } ?? contracts.first
    let selection = Binding(get: { selected?.id }, set: { if let id = $0 { selectedID = id } })
    Group {
      if let error = phase.error {
        EstateReportError(message: error)
        if let clearPropertyScope {
          Button(L10n.text("Clear property filter"), action: clearPropertyScope).estateActionStyle()
        }
      } else {
        EstateTable(title: L10n.text("Loan agreements"),
          subtitle: phase.isLoading ? nil : L10n.text("%lld contracts", contracts.count),
          headers: ["Loan", "Commitment", "Outstanding debt", "Credit drawdown"].map { L10n.text($0) },
          rows: contracts.map(row), financialColumns: [1, 2, 3],
          selection: selection, open: { selectedID = $0 }, loading: phase.isLoading,
          search: $search, clearPropertyScope: clearPropertyScope)
        if let selected { details(selected) }
      }
    }
    .onChange(of: selected?.id, initial: true) { _, id in
      if let id { selectedID = id }
    }
  }

  private func row(_ contract: EstateLoanContract) -> EstateTableRow {
    let currency = contract.owner.currency
    let planned = contract.loan.planned || contract.loan.day > day
    let label = [showProperty ? contract.owner.name : nil, planned ? L10n.text("Planned") : nil]
      .compactMap { $0 }.joined(separator: " · ")
    var credit = EstateCell.money(planned ? nil : contract.drawn, currency: currency,
      label: hidden ? nil : contract.remaining.map { L10n.text("%@ still available", estateMoney($0, currency)) })
    credit.progress = planned || hidden ? nil : contract.drawnShare
    credit.progressLabel = credit.progress.map { WorkbenchFormat.percent($0 * 100, fractionDigits: 0...1) }
    return EstateTableRow(id: contract.id, cells: [
      .init(text: contract.loan.name, label: label.isEmpty ? nil : label),
      .money(contract.commitment, currency: currency), .money(contract.balance, currency: currency), credit
    ], icon: "building.columns")
  }

  private func details(_ contract: EstateLoanContract) -> some View {
    let record = EstateRecord(owner: contract.owner, entry: contract.loan)
    return Panel {
      VStack(alignment: .leading, spacing: 0) {
        VStack(alignment: .leading, spacing: 12) {
          PanelTitle(title: contract.loan.name, subtitle: contract.owner.name) {
            HStack {
              Button(L10n.text("Edit agreement")) { open(record) }.estateActionStyle()
              contractActions(contract, record: record)
            }.disabled(hidden)
          }
          Picker(L10n.text("Loan details"), selection: $tab) {
            ForEach(EstateLoanDetailTab.allCases, id: \.self) { Text($0.title).tag($0) }
          }.pickerStyle(.segmented).labelsHidden()
          .frame(maxWidth: 550).fixedSize(horizontal: false, vertical: true)
        }.padding(WorkbenchStyle.panelInset)
        Divider()
        switch tab {
        case .terms: terms(contract)
        case .history: history(contract)
        case .activity: activity(contract)
        }
      }
    }
    .onAppear {
      if let previewTab { tab = previewTab }
    }
    .onChange(of: contract.id) { _, _ in
      kind = nil
      status = nil
    }
  }

  private func contractActions(_ contract: EstateLoanContract, record: EstateRecord) -> some View {
    let owner = contract.owner
    let planned = contract.loan.planned || contract.loan.day > day
    let next: RealEstateKind = !planned && (contract.drawn ?? 0) > 0 ? .payment : .draw
    return HStack(spacing: 8) {
      Button(next.loanEditorTitle) { add(next, owner, contract.id) }.fixedSize()
      Menu {
        if next != .draw { Button(RealEstateKind.draw.loanEditorTitle) { add(.draw, owner, contract.id) } }
        if contract.loan.planned { Button(L10n.text("Confirm loan")) { confirmLoan(record) } }
        if !planned {
          if next != .payment { Button(RealEstateKind.payment.loanEditorTitle) { add(.payment, owner, contract.id) } }
          Button(RealEstateKind.payoff.loanEditorTitle) { add(.payoff, owner, contract.id) }
          Button(RealEstateKind.refinance.addTitle) { add(.refinance, owner, contract.id) }
        }
        Button(RealEstateKind.balance.addTitle) { confirmBalance(record) }
        Button(L10n.text("Remove"), role: .destructive) { requestRemoval(record) }
      } label: {
        Image(systemName: "ellipsis.circle")
      }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
      .accessibilityLabel(L10n.text("Actions"))
    }
  }

  private func terms(_ contract: EstateLoanContract) -> some View {
    let loan = contract.owner.confirmed(.refinance, through: day).last {
      $0.relatedID == contract.id && $0.day >= contract.loan.day
    } ?? contract.loan
    let currency = contract.owner.currency
    let fixedUntil = loan.kind == .refinance ? loan.projectedFixedRateEnd : contract.fixedRateEnd
    return VStack(alignment: .leading, spacing: 12) {
      HStack(spacing: 10) {
        term("Borrowing rate", WorkbenchFormat.percent(loan.number("rate").map { NSDecimalNumber(decimal: $0).doubleValue }))
        term("Fixed rate until", WorkbenchFormat.dayLabel(fixedUntil), sensitive: false)
        term("Monthly payment", estateMoney(loan.number("monthly"), currency))
      }
      if !hidden {
        if let statement = contract.statementDay {
          Text(L10n.text("Reconciled as of %@", WorkbenchFormat.dayLabel(statement)))
            .font(.caption).foregroundStyle(.secondary)
        } else if contract.balance != nil {
          Text(L10n.text("Calculated from disbursements and principal repayments"))
            .font(.caption).foregroundStyle(.secondary)
        }
      }
    }.padding(WorkbenchStyle.panelInset)
  }

  private func term(_ title: String, _ value: String, sensitive: Bool = true) -> some View {
    VStack(alignment: .leading, spacing: 5) {
      Text(L10n.text(title)).font(.caption).foregroundStyle(.secondary)
      Group {
        if sensitive { FinancialValue(value) }
        else { Text(value) }
      }.font(.headline).monospacedDigit()
    }.frame(maxWidth: .infinity, alignment: .leading)
      .padding(12).background(WorkbenchStyle.background, in: RoundedRectangle(cornerRadius: 8))
      .accessibilityElement(children: .combine)
  }

  private struct HistoryKey: Hashable, Sendable {
    let report: EstateReportKey
    let loanID: UUID
  }

  private func history(_ contract: EstateLoanContract) -> some View {
    EstateCalculatedReport(key: HistoryKey(report: report, loanID: contract.id), document: report.document,
      interval: "Loan balance history", enabled: !hidden, calculate: { [day, document] in
        try EstateLoanHistory(contract: contract, day: day, document: document)
      }) { phase in
      if hidden {
        FinancialPrivacyNotice(minHeight: 96).padding(WorkbenchStyle.panelInset)
      } else if let error = phase.error {
        EstateReportError(message: error).padding(WorkbenchStyle.panelInset)
      } else if phase.isLoading {
        EstateTimeChart(title: "", subtitle: "", currency: contract.owner.currency, points: [],
          style: .step, loading: true, embedded: true)
          .padding(.top, WorkbenchStyle.panelInset)
      } else if let history = phase.value {
        historyContent(history, contract: contract)
      }
    }
  }

  @ViewBuilder private func historyContent(_ history: EstateLoanHistory, contract: EstateLoanContract) -> some View {
    let currency = contract.owner.currency
    let points = history.points
    if history.changes {
      PanelTitle(title: L10n.text("Recorded outstanding debt"), subtitle: L10n.text("Confirmed balances and capital movements")) {
        FinancialValue(estateMoney(contract.balance, currency)).font(.headline).monospacedDigit()
      }.padding(WorkbenchStyle.panelInset)
      EstateTimeChart(title: "", subtitle: "", currency: currency, points: points, style: .step,
        shortDates: true, incomplete: contract.balance == nil || history.hasGap, embedded: true)
      if let statement = contract.statementDay {
        Text(L10n.text("Reconciled as of %@", WorkbenchFormat.dayLabel(statement)))
          .font(.caption).foregroundStyle(.secondary).padding([.horizontal, .bottom], WorkbenchStyle.panelInset)
      }
    } else {
      VStack(alignment: .leading, spacing: 5) {
        Text(L10n.text("Outstanding debt")).font(.headline)
        FinancialValue(estateMoney(contract.balance, currency)).font(.title3).monospacedDigit()
        Text(L10n.text(contract.balance == nil ? "Loan balance unavailable" :
          points.filter(\.showsMarker).count < 2 ? "Only one balance is available" : "Outstanding debt is unchanged"))
          .font(.subheadline).foregroundStyle(.secondary)
      }.padding(WorkbenchStyle.panelInset)
    }
  }

  private func activity(_ contract: EstateLoanContract) -> some View {
    let kinds = RealEstateSection.financing.kinds.filter { $0 != .loan } + [.constructionInterest]
    let all = contract.owner.entries.filter { $0.relatedID == contract.id && kinds.contains($0.kind) }
    let entries = all.filter {
      (kind == nil || $0.kind == kind) && (status == nil || status == activityStatus($0))
    }.sorted { ($0.day, $0.id.uuidString) > ($1.day, $1.id.uuidString) }
    let rows = entries.map { EstateRecord(owner: contract.owner, entry: $0) }
    let month = String(day.prefix(7))
    let totals = RealEstateCashTotals.financingPayments([contract.owner], from: month + "-01",
      through: day, loanID: contract.id, in: document)
    let labels = ["Date", "Loan event", "Status", "Amount"].map { L10n.text($0) }
    return VStack(alignment: .leading, spacing: 8) {
      ViewThatFits(in: .horizontal) {
        HStack { activitySummary(month, totals); Spacer(); activityFilters(kinds) }
        VStack(alignment: .leading, spacing: 8) { activitySummary(month, totals); activityFilters(kinds) }
      }.padding([.horizontal, .top], WorkbenchStyle.panelInset)
      EstateTable(title: L10n.text("Loan activity"), headers: labels,
        rows: rows.map(activityRow), financialColumns: [3],
        actions: { id in
          guard let row = rows.first(where: { $0.id == id }) else { return AnyView(EmptyView()) }
          return actions(row)
        }, emptyMessage: L10n.text(all.isEmpty ? "No loan activity recorded" : "No matching records"), actionWidth: 114,
        embedded: true)
    }
  }

  private func activitySummary(_ month: String, _ totals: RealEstateCashTotals?) -> some View {
    VStack(alignment: .leading, spacing: 3) {
      let label = WorkbenchFormat.day(month + "-01")?
        .formatted(.dateTime.month(.wide).year().locale(AppLanguage.current.locale)) ?? month
      Text(label).font(.subheadline.weight(.semibold))
      if let totals {
        HStack(spacing: 12) {
          LabeledContent(L10n.text("Interest paid")) {
            FinancialValue(estateMoney(totals.interest, document.baseCurrency))
          }
          LabeledContent(L10n.text("Principal paid")) {
            FinancialValue(estateMoney(totals.principal, document.baseCurrency))
          }
        }.font(.caption).fixedSize(horizontal: true, vertical: false)
      }
    }
  }

  private func activityFilters(_ kinds: [RealEstateKind]) -> some View {
    HStack(spacing: 12) {
      EstateChoice(title: L10n.text("Type"), symbol: "line.3.horizontal.decrease",
        selection: $kind, values: [nil] + kinds.map(Optional.some)) {
        $0?.title ?? L10n.text("All record types")
      }
      EstateChoice(title: L10n.text("Status"), symbol: "line.3.horizontal.decrease",
        selection: $status, values: [nil, "confirmed", "planned"]) {
        $0.map(estateRecordStatusTitle) ?? L10n.text("All statuses")
      }
    }.fixedSize(horizontal: true, vertical: false)
  }

  private func activityStatus(_ entry: RealEstateEntry) -> String {
    entry.planned || entry.day > day ? "planned" : "confirmed"
  }

  private func activityRow(_ row: EstateRecord) -> EstateTableRow {
    let entry = row.entry
    let valid = entry.hasCurrentLink(in: document, currency: row.owner.currency)
    let planned = activityStatus(entry) == "planned"
    let label = valid ? (entry.name == entry.kind.title ? entry.values["source"] : entry.kind.title)
      : L10n.text("Review payment link")
    let amount = entry.kind.isCashFlow ? entry.cashAmount.map { abs($0) } : entry.number("amount")
    return EstateTableRow(id: entry.id, cells: [
      .init(text: WorkbenchFormat.dayLabel(entry.day), sortKey: entry.day),
      .init(text: entry.name, label: label),
      .init(text: estateRecordStatusTitle(activityStatus(entry)), pill: !planned),
      .money(valid ? amount : nil, currency: row.owner.currency)
    ])
  }
}

private struct EstateLoanHistory: Sendable {
  let points: [EstatePoint]
  let changes: Bool
  let hasGap: Bool

  init(contract: EstateLoanContract, day: String, document: PortfolioDocument) throws {
    let owner = contract.owner
    let loan = contract.loan
    let linked = owner.entries.filter {
      !$0.planned && $0.relatedID == loan.id && $0.day >= loan.day && $0.day <= day
        && ($0.kind == .balance || $0.kind.isDebtMovement)
    }
    let recordedDays = Set(linked.map(\.day) + [loan.day]).filter { $0 <= day }
    var observations: [EstatePoint] = []
    var segment = 0
    var gap = false
    for date in Set(recordedDays + [day]).sorted() {
      try Task.checkCancellation()
      if let balance = owner.observedLoanBalance(for: loan, through: date, in: document),
        let calendarDay = WorkbenchFormat.day(date) {
        observations.append(EstatePoint(date: calendarDay, series: L10n.text("Outstanding debt"),
          value: balance, segment: segment, showsMarker: recordedDays.contains(date)))
      } else if !observations.isEmpty {
        segment += 1
        gap = true
      }
    }
    points = observations
    changes = Set(observations.map(\.value)).count > 1
    hasGap = gap
  }
}
