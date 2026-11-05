import Charts
import Foundation
import PortfolioCore
import SwiftUI

private enum AnalysisTab: String, CaseIterable, Identifiable {
  case returns = "Rendite"
  case income = "Erträge"
  case risk = "Risiko"
  case securities = "Wertpapiere"
  case benchmark = "Benchmark"
  var id: Self { self }
}

struct AnalysisKey: Equatable {
  var options: OverviewOptions
  var revision: Int64
  var count: Int
  var selection: String

  @MainActor init(_ model: AppModel, selection: String = "") {
    options = model.options
    revision = model.documentRevision
    count = model.document.transactions.count
    self.selection = selection
  }
}

func explicitStart(_ options: OverviewOptions, document: PortfolioDocument) -> OverviewOptions {
  var value = options
  if value.from == nil {
    let first = document.transactions.map { String($0.date.prefix(10)) }.filter {
      $0 <= options.date
    }.min()
    let day = WorkbenchFormat.day(first ?? options.date) ?? Date()
    value.from = WorkbenchFormat.calendar.date(byAdding: .day, value: -1, to: day).map(
      WorkbenchFormat.iso)
  }
  return value
}

struct PerformancePage: View {
  @ObservedObject var model: AppModel
  let onSecurity: (String) -> Void
  let edit: (PortfolioCore.Transaction) -> Void
  @State private var tab: AnalysisTab = .returns
  @State private var attribution: PerformanceAttribution?
  @State private var items: [SecurityPerformance] = []
  @State private var benchmark: BenchmarkResult?
  @State private var benchmarkId = ""
  @State private var search = ""
  @State private var pending = false
  @State private var failure: String?

  var body: some View {
    PageTitle(
      title: "Performance", subtitle: "Wertentwicklung, Rendite und Erträge im gewählten Zeitraum."
    ) { PortfolioPicker(model: model) }
    HStack {
      Picker("Analyse", selection: $tab) {
        ForEach(AnalysisTab.allCases) { Text($0.rawValue).tag($0) }
      }.pickerStyle(.segmented).labelsHidden().frame(maxWidth: 385)
      Spacer()
      PeriodPicker(period: $model.period)
    }
    DataWarnings(title: "Bewertungshinweise", messages: valuationWarnings(model.overview))
    if let failure {
      DataWarnings(title: "Kennzahlen konnten nicht berechnet werden", messages: [failure])
    }
    Group {
      switch tab {
      case .returns: returnsPanel
      case .income: incomePanel
      case .risk: riskPanel
      case .securities: securityPanel
      case .benchmark: benchmarkPanel
      }
    }.task(id: AnalysisKey(model, selection: tab.rawValue + benchmarkId)) { await load() }
  }

  private var returnsPanel: some View {
    let overview = model.overview
    return Group {
      LazyVGrid(columns: [GridItem(.adaptive(minimum: 145), spacing: 10)], spacing: 10) {
        MetricCard(
          title: "Interner Zinsfuß", value: WorkbenchFormat.percent(overview?.irr, signed: true),
          detail: "Geldgewichtete Rendite", symbol: "chart.xyaxis.line", featured: true)
        MetricCard(
          title: "Zeitgewichtete Rendite",
          value: WorkbenchFormat.percent(overview?.twr, signed: true),
          detail: "Bereinigt um externe Zahlungsflüsse", symbol: "waveform.path")
        MetricCard(
          title: "Einstandswert",
          value: WorkbenchFormat.money(
            overview?.invested, overview?.baseCurrency ?? model.document.baseCurrency),
          detail: "Offene Positionen zum Stichtag", symbol: "wallet.bifold")
      }
      Panel {
        VStack(alignment: .leading, spacing: 9) {
          PanelTitle("Renditeentwicklung", "Kumulierte zeitgewichtete Rendite")
          WealthChart(
            points: overview?.timeline ?? [],
            currency: overview?.baseCurrency ?? model.document.baseCurrency, returnSeries: true)
        }.padding(14)
      }
      if let attribution { attributionPanel(attribution) }
    }
  }

  private func attributionPanel(_ value: PerformanceAttribution) -> some View {
    Panel {
      VStack(alignment: .leading, spacing: 10) {
        PanelTitle(
          "Beiträge zur Wertentwicklung", "Erträge, Kosten und Marktbewegungen im Zeitraum")
        LazyVGrid(
          columns: [GridItem(.adaptive(minimum: 130), spacing: 10)], alignment: .leading,
          spacing: 11
        ) {
          metricDetail("Anfangswert", WorkbenchFormat.money(value.startValue, value.currency))
          metricDetail("Endwert", WorkbenchFormat.money(value.endValue, value.currency))
          metricDetail(
            "Externe Nettozuflüsse", WorkbenchFormat.money(value.netExternalFlows, value.currency))
          metricDetail("Bruttoerträge", WorkbenchFormat.money(value.earningsGross, value.currency))
          metricDetail("Gebühren", WorkbenchFormat.money(value.fees, value.currency))
          metricDetail("Steuern", WorkbenchFormat.money(value.taxes, value.currency))
          metricDetail(
            "Realisierte Kursgewinne", WorkbenchFormat.money(value.realizedGain, value.currency))
          metricDetail(
            "Unrealisierte Kursgewinne", WorkbenchFormat.money(value.unrealizedGain, value.currency)
          )
          metricDetail("Währungseffekt", WorkbenchFormat.money(value.currencyGain, value.currency))
          metricDetail(
            "Anlage- und Währungseffekt",
            WorkbenchFormat.money(value.investmentAndCurrencyChange, value.currency))
        }
        DataWarnings(title: "Hinweise", messages: value.warnings)
      }.padding(14)
    }
  }

  private var incomePanel: some View {
    let options = model.options
    let account = model.document.portfolios.first { $0.id == options.portfolioId }?
      .referenceAccountId
    let rows = model.document.transactions.filter {
      let date = String($0.date.prefix(10))
      return $0.ownerType == "account"
        && ["DIVIDENDS", "INTEREST", "INTEREST_CHARGE"].contains($0.type)
        && (options.portfolioId == nil || $0.ownerId == account)
        && date <= options.date && options.from.map { date > $0 } != false
    }.sorted { $0.date > $1.date }
    return Panel {
      VStack(alignment: .leading, spacing: 8) {
        PanelTitle("Ertragsbuchungen", "Dividenden, Zinsen und Zinsbelastungen").padding(
          [.horizontal, .top], 14)
        if rows.isEmpty {
          EmptyPanel(
            "Keine Erträge im Zeitraum", "Ändere den Zeitraum oder wähle ein anderes Depot.")
        } else {
          BookingTable(rows: rows, document: model.document, edit: edit)
        }
      }
    }
  }

  private var riskPanel: some View {
    let result = calculateRisk(model.overview?.timeline ?? [])
    return Panel {
      VStack(alignment: .leading, spacing: 12) {
        PanelTitle("Risikokennzahlen", "Schwankung und Rückgänge im gewählten Zeitraum")
        LazyVGrid(
          columns: [GridItem(.adaptive(minimum: 145), spacing: 10)], alignment: .leading,
          spacing: 12
        ) {
          metricDetail(
            "Volatilität (annualisiert)",
            WorkbenchFormat.percent(result.annualizedVolatilityPercent))
          metricDetail(
            "Volatilität im Zeitraum", WorkbenchFormat.percent(result.periodVolatilityPercent))
          metricDetail(
            "Abwärtsabweichung", WorkbenchFormat.percent(result.downsideDeviationPercent))
          metricDetail("Maximaler Drawdown", WorkbenchFormat.percent(result.maxDrawdownPercent))
          metricDetail(
            "Drawdown von / bis",
            "\(WorkbenchFormat.dayLabel(result.maxDrawdownStart)) – \(WorkbenchFormat.dayLabel(result.maxDrawdownEnd))"
          )
          metricDetail("Längster Drawdown", result.longestDrawdownDays.map { "\($0) Tage" } ?? "—")
          metricDetail(
            "Längste Erholungszeit", result.longestRecoveryDays.map { "\($0) Tage" } ?? "—")
          metricDetail("Beobachtete Handelstage", String(result.observations))
        }
        DataWarnings(title: "Hinweise zur Risikobewertung", messages: result.warnings)
      }.padding(14)
    }
  }

  private var securityPanel: some View {
    let rows = items.filter { search.isEmpty || $0.name.localizedStandardContains(search) }.sorted {
      (WorkbenchFormat.decimal($0.endValue) ?? 0) > (WorkbenchFormat.decimal($1.endValue) ?? 0)
    }.map(SecurityResult.init)
    return Panel {
      VStack(alignment: .leading, spacing: 8) {
        PanelTitle(title: "Wertpapierperformance", subtitle: "Rendite und Erträge je Wertpapier") {
          SearchField(placeholder: "Wertpapier suchen", value: $search)
        }.padding([.horizontal, .top], 14)
        if pending {
          ProgressView().frame(maxWidth: .infinity, minHeight: 120)
        } else if rows.isEmpty {
          EmptyPanel(
            "Keine Wertpapierperformance", "Für diese Auswahl liegen keine Kennzahlen vor.")
        } else {
          Table(rows) {
            TableColumn("Wertpapier") { row in
              Button(row.value.name) { onSecurity(row.id) }.buttonStyle(.link).lineLimit(1)
            }.width(min: 140)
            TableColumn("Endwert") { row in
              Text(WorkbenchFormat.money(row.value.endValue, row.value.currency)).monospacedDigit()
            }.width(min: 74, ideal: 100)
            TableColumn("Zeitgew. Rendite") { row in
              Text(WorkbenchFormat.percent(row.value.twr, signed: true)).monospacedDigit()
            }.width(min: 80, ideal: 96)
            TableColumn("Int. Zinsfuß") { row in
              Text(WorkbenchFormat.percent(row.value.irr, signed: true)).monospacedDigit()
            }.width(min: 67, ideal: 85)
            TableColumn("Dividenden") { row in
              Text(WorkbenchFormat.money(row.value.dividends, row.value.currency)).monospacedDigit()
            }.width(min: 71, ideal: 92)
            TableColumn("Gebühren") { row in
              Text(WorkbenchFormat.money(row.value.fees, row.value.currency)).monospacedDigit()
            }.width(min: 62, ideal: 76)
            TableColumn("Steuern") { row in
              Text(WorkbenchFormat.money(row.value.taxes, row.value.currency)).monospacedDigit()
            }.width(min: 56, ideal: 70)
          }.tableStyle(.inset(alternatesRowBackgrounds: true)).frame(
            height: tableHeight(rows.count))
        }
        DataWarnings(
          title: "Hinweise zur Wertpapierperformance",
          messages: items.flatMap { row in row.warnings.map { "\(row.name): \($0)" } }
        )
        .padding(.horizontal, 14).padding(.bottom, 8)
      }
    }
  }

  private var benchmarkPanel: some View {
    Panel {
      VStack(alignment: .leading, spacing: 12) {
        PanelTitle(title: "Benchmark", subtitle: "Vergleich mit dem Kursverlauf eines Wertpapiers")
        {
          Picker("Wertpapier", selection: $benchmarkId) {
            Text("Benchmark wählen").tag("")
            ForEach(model.document.securities) { Text($0.name).tag($0.id) }
          }.labelsHidden().frame(maxWidth: 215)
        }
        if pending {
          ProgressView().frame(maxWidth: .infinity, minHeight: 130)
        } else if let benchmark {
          HStack(spacing: 20) {
            metricDetail(
              "Benchmark im Zeitraum",
              WorkbenchFormat.percent(benchmark.changePercent, signed: true))
            metricDetail(
              "Benchmark annualisiert",
              WorkbenchFormat.percent(benchmark.annualizedReturnPercent, signed: true))
            metricDetail(
              "Portfolio, zeitgewichtet", WorkbenchFormat.percent(model.overview?.twr, signed: true)
            )
          }
          BenchmarkChart(benchmark: benchmark, portfolio: model.overview?.timeline ?? [])
          DataWarnings(title: "Benchmark-Hinweise", messages: benchmark.warnings)
        } else {
          EmptyPanel(
            "Keine Benchmark gewählt", "Wähle ein Wertpapier mit Kurshistorie aus.",
            symbol: "chart.line.uptrend.xyaxis")
        }
      }.padding(14)
    }
  }

  @MainActor private func load() async {
    let document = model.document
    let options = explicitStart(model.options, document: document)
    let selection = tab
    let securityId = benchmarkId
    pending = true
    failure = nil
    do {
      switch selection {
      case .returns:
        let value = try await Task.detached { try calculateAttribution(document, options: options) }
          .value
        if !Task.isCancelled { attribution = value }
      case .securities:
        let value = try await Task.detached {
          try calculateSecurityPerformance(document, options: options)
        }.value
        if !Task.isCancelled { items = value }
      case .benchmark:
        benchmark = nil
        if !securityId.isEmpty, let from = options.from {
          let value = try await Task.detached {
            try calculateBenchmark(document, securityId: securityId, from: from, date: options.date)
          }.value
          if !Task.isCancelled { benchmark = value }
        }
      case .income, .risk: break
      }
    } catch {
      if !Task.isCancelled {
        failure = error.localizedDescription
        attribution = nil
        items = []
      }
    }
    if !Task.isCancelled { pending = false }
  }
}

private struct SecurityResult: Identifiable {
  var id: String { value.securityId }
  let value: SecurityPerformance
}

private struct BenchmarkChart: View {
  let benchmark: BenchmarkResult
  let portfolio: [TimelinePoint]
  var body: some View {
    Chart {
      ForEach(benchmark.timeline, id: \.date) { point in
        if let day = WorkbenchFormat.day(point.date) {
          LineMark(
            x: .value("Datum", day), y: .value("Rendite", point.returnPercent),
            series: .value("Reihe", "Benchmark")
          )
          .foregroundStyle(WorkbenchStyle.gold)
        }
      }
      ForEach(portfolio, id: \.date) { point in
        if let day = WorkbenchFormat.day(point.date), let change = point.returnPercent {
          LineMark(
            x: .value("Datum", day), y: .value("Rendite", change),
            series: .value("Reihe", "Portfolio")
          )
          .foregroundStyle(WorkbenchStyle.teal)
        }
      }
    }.frame(height: 215).accessibilityLabel("Vergleich von Benchmark und Portfolio")
    HStack {
      Label("Benchmark", systemImage: "minus").foregroundStyle(WorkbenchStyle.gold)
      Label("Portfolio", systemImage: "minus").foregroundStyle(WorkbenchStyle.teal)
    }.font(.caption)
  }
}

func metricDetail(_ title: String, _ value: String) -> some View {
  VStack(alignment: .leading, spacing: 4) {
    Text(title).font(.caption).foregroundStyle(.secondary)
    Text(value).font(.subheadline.weight(.semibold)).monospacedDigit()
  }.accessibilityElement(children: .combine)
}

struct TradesPage: View {
  @ObservedObject var model: AppModel
  let onSecurity: (String) -> Void
  @State private var report: TradeCollection?
  @State private var pending = false
  @State private var error: String?

  private struct Trade: Identifiable {
    let id: Int
    let row: ClosedTrade
  }

  var body: some View {
    PageTitle(
      title: "Abgeschlossene Trades",
      subtitle: "Realisierte Ergebnisse und Haltedauer geschlossener Positionen."
    ) {
      PortfolioPicker(model: model)
    }
    PeriodPicker(period: $model.period)
    if let error { DataWarnings(title: "Auswertung fehlgeschlagen", messages: [error]) }
    DataWarnings(title: "Hinweise zu Trades", messages: report?.warnings ?? [])
    Panel {
      VStack(alignment: .leading, spacing: 8) {
        PanelTitle("Handelsabschlüsse", "\(report?.trades.count ?? 0) Trades im gewählten Zeitraum")
          .padding([.horizontal, .top], 14)
        if pending {
          ProgressView().frame(maxWidth: .infinity, minHeight: 135)
        } else if let report, !report.trades.isEmpty {
          table(report.trades)
        } else {
          EmptyPanel(
            "Keine abgeschlossenen Trades",
            "Verkaufte Positionen im gewählten Zeitraum erscheinen hier.")
        }
      }
    }.task(id: AnalysisKey(model)) {
      let document = model.document
      let options = model.options
      pending = true
      error = nil
      do {
        let value = try await Task.detached { try collectClosedTrades(document, options: options) }
          .value
        if !Task.isCancelled { report = value }
      } catch let failure {
        if !Task.isCancelled {
          error = failure.localizedDescription
          report = nil
        }
      }
      if !Task.isCancelled { pending = false }
    }
  }

  private func table(_ trades: [ClosedTrade]) -> some View {
    let names = ledgerNames(model.document)
    let rows = trades.sorted { $0.end > $1.end }.enumerated().map {
      Trade(id: $0.offset, row: $0.element)
    }
    return Table(rows) {
      TableColumn("Wertpapier") { item in
        Button(names[item.row.securityId] ?? "Wertpapier") { onSecurity(item.row.securityId) }
          .buttonStyle(.link).lineLimit(1)
      }.width(min: 125)
      TableColumn("Richtung") { item in Text(item.row.isLong ? "Long" : "Short") }.width(min: 55)
      TableColumn("Eröffnung") { item in
        Text(WorkbenchFormat.dayLabel(item.row.start)).monospacedDigit()
      }.width(min: 72)
      TableColumn("Schließung") { item in
        Text(WorkbenchFormat.dayLabel(item.row.end)).monospacedDigit()
      }.width(min: 72)
      TableColumn("Stück") { item in Text(WorkbenchFormat.number(item.row.shares)).monospacedDigit()
      }.width(min: 50)
      TableColumn("Ergebnis") { item in
        Text(WorkbenchFormat.money(item.row.profitLoss, item.row.currency)).monospacedDigit()
      }.width(min: 72)
      TableColumn("Rendite") { item in
        Text(WorkbenchFormat.percent(item.row.returnPercent, signed: true)).foregroundStyle(
          WorkbenchFormat.percentColor(item.row.returnPercent)
        ).monospacedDigit()
      }.width(min: 71)
      TableColumn("Dauer") { item in Text("\(item.row.holdingDays) Tage") }.width(min: 61)
    }.tableStyle(.inset(alternatesRowBackgrounds: true)).frame(height: tableHeight(rows.count))
  }
}
