import AppKit
import PortfolioCore
import PortfolioIO
import PortfolioMarketData
import PortfolioPersistence
import SwiftUI
import UniformTypeIdentifiers

enum AppSection: String, CaseIterable, Identifiable {
  case overview, securities, accounts, transactions, performance, allocation, plans, dashboards,
    watchlists, trades, transfer, settings
  var id: String { rawValue }
  var title: String {
    switch self {
    case .overview: "Übersicht"
    case .securities: "Wertpapiere"
    case .accounts: "Konten & Depots"
    case .transactions: "Buchungen"
    case .performance: "Performance"
    case .allocation: "Allokation"
    case .plans: "Sparpläne"
    case .dashboards: "Dashboards"
    case .watchlists: "Watchlists"
    case .trades: "Abgeschlossene Trades"
    case .transfer: "Import & Export"
    case .settings: "Einstellungen"
    }
  }
  var icon: String {
    switch self {
    case .overview: "square.grid.2x2"
    case .securities: "chart.line.uptrend.xyaxis"
    case .accounts: "building.columns"
    case .transactions: "list.bullet.rectangle"
    case .performance: "chart.xyaxis.line"
    case .allocation: "chart.pie"
    case .plans: "calendar.badge.clock"
    case .dashboards: "rectangle.3.group"
    case .watchlists: "star"
    case .trades: "arrow.left.arrow.right"
    case .transfer: "arrow.up.arrow.down.document"
    case .settings: "slider.horizontal.3"
    }
  }
}
enum ReportPeriod: String, CaseIterable, Identifiable {
  case month, quarter, yearToDate, year, all
  var id: String { rawValue }
  var title: String {
    switch self {
    case .month: "1 Monat"
    case .quarter: "3 Monate"
    case .yearToDate: "Laufendes Jahr"
    case .year: "1 Jahr"
    case .all: "Gesamt"
    }
  }
  func startDate(ending date: Date) -> Date? {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .current
    switch self {
    case .month: return calendar.date(byAdding: .month, value: -1, to: date)
    case .quarter: return calendar.date(byAdding: .month, value: -3, to: date)
    case .year: return calendar.date(byAdding: .year, value: -1, to: date)
    case .yearToDate:
      return calendar.date(
        byAdding: .day, value: -1,
        to: calendar.date(from: calendar.dateComponents([.year], from: date))!)
    case .all: return nil
    }
  }
}

@MainActor final class AppModel: ObservableObject {
  @Published var document = PortfolioDocument()
  @Published var overview: Overview?
  @Published var selection: AppSection = .overview
  @Published var error: String?
  @Published var busy = false
  @Published var status = "Bereit"
  @Published var valuationDate = Date() { didSet { refresh() } }
  @Published var period: ReportPeriod = .year { didSet { refresh() } }
  @Published var selectedPortfolioId: String? { didSet { refresh() } }
  @Published var costMethod = UserDefaults.standard.string(forKey: "costMethod") ?? "fifo" {
    didSet {
      UserDefaults.standard.set(costMethod, forKey: "costMethod")
      refresh()
    }
  }
  @Published var projectName = "Mein Vermögen"
  @Published var history: [HistoryEntry] = []
  @Published var quoteWarnings: [String] = []
  @Published var quoteUpdating = false
  @Published var quoteProgress = 0
  @Published var quoteTotal = 0
  private var quoteTask: Task<Void, Never>?
  @Published var ppSignedIn = false
  @Published var ppSigningIn = false
  private let ppAuthentication = PPAuthentication()
  private var ppLoginTask: Task<Void, Never>?
  private var store: PortfolioStore?
  private var revision: Int64 = 0
  private var calculation: Task<Void, Never>?
  private var planClock: Task<Void, Never>?
  let dataDirectory: URL

  init() {
    ppSignedIn = ppAuthentication.hasSession
    if let path = ProcessInfo.processInfo.environment["VERMOEGEN_DATA_DIR"] ?? Bundle.main.object(
      forInfoDictionaryKey: "VermoegenDataDirectory") as? String
    {
      dataDirectory = URL(fileURLWithPath: path, isDirectory: true)
    } else {
      dataDirectory = FileManager.default.urls(
        for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent(
          "Vermoegen", isDirectory: true)
    }
    do {
      store = try PortfolioStore(url: dataDirectory.appendingPathComponent("portfolio.sqlite"))
      reload()
      runDuePlans()
      planClock = Task { [weak self] in
        var previousDay = Self.day(Date())
        while !Task.isCancelled {
          try? await Task.sleep(for: .seconds(60))
          let currentDay = Self.day(Date())
          if currentDay != previousDay {
            previousDay = currentDay
            self?.runDuePlans()
          }
        }
      }
    } catch {
      self.error = error.localizedDescription
      status = "Datenbank konnte nicht geöffnet werden"
    }
  }
  static func day(_ value: Date) -> String {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.calendar = Calendar(identifier: .gregorian)
    f.dateFormat = "yyyy-MM-dd"
    return f.string(from: value)
  }
  var options: OverviewOptions {
    OverviewOptions(
      date: Self.day(valuationDate), from: period.startDate(ending: valuationDate).map(Self.day),
      portfolioId: selectedPortfolioId, costMethod: costMethod)
  }
  var documentRevision: Int64 { revision }
  func reload() {
    guard let store else { return }
    do {
      let snapshot = try store.snapshot()
      document = snapshot.document
      if let selectedPortfolioId,
        !document.portfolios.contains(where: { $0.id == selectedPortfolioId })
      {
        self.selectedPortfolioId = nil
      }
      let info = snapshot.info
      revision = info.revision
      projectName = info.name
      history = try store.history()
      refresh()
    } catch { self.error = error.localizedDescription }
  }
  func refresh() {
    calculation?.cancel()
    let snapshot = document
    let request = options
    calculation = Task {
      busy = true
      let result = await Task.detached(priority: .userInitiated) {
        Result { try calculateOverview(snapshot, options: request) }
      }.value
      guard !Task.isCancelled else { return }
      switch result {
      case .success(let value): overview = value
      case .failure(let failure): error = failure.localizedDescription
      }
      busy = false
    }
  }
  @discardableResult func saveDocument(
    _ updated: PortfolioDocument, description: String = "Änderung"
  ) -> Bool {
    guard let store else {
      error = "Die Datenbank ist nicht verfügbar."
      return false
    }
    do {
      try LedgerCommands.validate(updated)
      let savedRevision = try store.save(
        updated, name: projectName, description: description, expectedRevision: revision)
      document = updated
      revision = savedRevision
      history = try store.history()
      error = nil
      status = description
      refresh()
      return true
    } catch {
      self.error = error.localizedDescription
      return false
    }
  }
  @discardableResult func updateDocument(
    _ description: String = "Änderung", _ edit: (inout PortfolioDocument) throws -> Void
  ) -> Bool {
    var updated = document
    do {
      try edit(&updated)
      return saveDocument(updated, description: description)
    } catch {
      self.error = error.localizedDescription
      return false
    }
  }
  @discardableResult func saveTransaction(
    _ transaction: PortfolioCore.Transaction, peerAccountId: String? = nil,
    targetOwnerId: String? = nil, targetAmount: String? = nil
  ) -> Bool {
    updateDocument("Buchung gespeichert") {
      try LedgerCommands.upsert(
        transaction, in: &$0, peerAccountId: peerAccountId, targetOwnerId: targetOwnerId,
        targetAmount: targetAmount)
    }
  }
  @discardableResult func deleteTransaction(_ id: String) -> Bool {
    updateDocument("Buchung gelöscht") { LedgerCommands.deleteTransaction(id, in: &$0) }
  }
  func undo() {
    do {
      try store?.undo(expectedRevision: revision)
      reload()
      status = "Letzte Änderung rückgängig gemacht"
    } catch { self.error = error.localizedDescription }
  }
  func importXML(_ url: URL) {
    guard let store else { return }
    do {
      guard (try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) <= 64 * 1024 * 1024
      else { throw LedgerError.invalid("Die Importdatei ist größer als 64 MB.") }
      let xml = try String(contentsOf: url, encoding: .utf8)
      var imported = try parsePortfolioXML(xml)
      imported.exchangeRates = document.exchangeRates
      try LedgerCommands.validate(imported)
      try store.save(
        imported, name: url.deletingPathExtension().lastPathComponent,
        description: "PP-XML importiert", expectedRevision: revision)
      reload()
      error = nil
      status = "\(imported.transactions.count) Buchungen importiert"
      if imported.exchangeRates?.isEmpty != false
        && (imported.securities.contains { $0.currency != imported.baseCurrency }
          || imported.accounts.contains { $0.currency != imported.baseCurrency })
      {
        updateExchangeRates()
      }
    } catch { self.error = error.localizedDescription }
  }
  func exportXML(_ url: URL) {
    do {
      try exportPortfolioXML(document).write(to: url, atomically: true, encoding: .utf8)
      status = "PP-XML exportiert"
    } catch { self.error = error.localizedDescription }
  }
  func chooseImport() {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.xml]
    panel.canChooseDirectories = false
    panel.allowsMultipleSelection = false
    panel.message = "Portfolio-Performance-XML auswählen"
    if panel.runModal() == .OK, let url = panel.url { importXML(url) }
  }
  func chooseExport() {
    let panel = NSSavePanel()
    panel.allowedContentTypes = [.xml]
    panel.nameFieldStringValue = "Vermoegen.xml"
    if panel.runModal() == .OK, let url = panel.url { exportXML(url) }
  }
  func chooseBackup() {
    let panel = NSSavePanel()
    panel.nameFieldStringValue = "Vermoegen-\(Self.day(Date())).sqlite"
    if panel.runModal() == .OK, let url = panel.url {
      do {
        try store?.backup(to: url)
        status = "Datenbanksicherung erstellt"
      } catch { self.error = error.localizedDescription }
    }
  }
  func chooseRestore() {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = false
    panel.allowsMultipleSelection = false
    panel.allowedContentTypes = [UTType(filenameExtension: "sqlite") ?? .data]
    panel.message =
      "Eine Vermögen-Datenbanksicherung auswählen. Der aktuelle Stand bleibt über Rückgängig erreichbar."
    if panel.runModal() == .OK, let url = panel.url {
      do {
        let restored = try PortfolioStore.readBackup(url)
        guard let store else { return }
        try store.save(
          restored.document, name: restored.name,
          description: "Datenbanksicherung wiederhergestellt", expectedRevision: revision)
        reload()
        status = "Sicherung wiederhergestellt"
      } catch { self.error = error.localizedDescription }
    }
  }
  func updateExchangeRates() {
    let currencies = Set(
      document.securities.map(\.currency) + document.accounts.map(\.currency) + [
        document.baseCurrency
      ])
    Task {
      busy = true
      do {
        let rates = try await downloadECBRates(currencies: currencies)
        updateDocument("EZB-Wechselkurse aktualisiert") { document in
          let current = Set(
            document.securities.map(\.currency) + document.accounts.map(\.currency) + [
              document.baseCurrency
            ])
          guard current.isSubset(of: currencies) else {
            throw MarketDataError.invalid(
              "Während des Abrufs sind neue Währungen hinzugekommen. Bitte erneut aktualisieren.")
          }
          document.exchangeRates = rates
        }
      } catch { self.error = error.localizedDescription }
      busy = false
    }
  }
  func updateQuotes(securityId: String) {
    startQuoteUpdate(document.securities.filter { $0.id == securityId })
  }
  func updateAllQuotes() {
    startQuoteUpdate(
      document.securities.filter { ($0.feed ?? "MANUAL") != "MANUAL" && $0.retired != true })
  }
  func cancelQuoteUpdate() { quoteTask?.cancel() }
  private func startQuoteUpdate(_ securities: [Security]) {
    guard !quoteUpdating else { return }
    guard !securities.isEmpty else {
      error = "Keine aktiven Wertpapiere mit Kursquelle vorhanden."
      return
    }
    quoteUpdating = true
    quoteProgress = 0
    quoteTotal = securities.count
    quoteWarnings = []
    quoteTask = Task {
      defer { quoteUpdating = false }
      var downloaded: [(Security, QuoteResult)] = []
      var messages: [String] = []
      for security in securities {
        do {
          try Task.checkCancellation()
          let ppToken =
            security.feed == "PP" && ppQuoteRequiresAuthentication(security.ticker ?? "")
            ? try await ppAuthentication.apiAccessToken() : nil
          let result = try await downloadQuotes(
            for: security,
            from: security.prices.last?.date ?? "2000-01-01", ppAccessToken: ppToken)
          downloaded.append((security, result))
          messages += result.warnings.map { "\(security.name): \($0)" }
        } catch is CancellationError {
          status = "Kursabruf abgebrochen"
          return
        } catch { messages.append("\(security.name): \(error.localizedDescription)") }
        quoteProgress += 1
      }
      guard !Task.isCancelled else {
        status = "Kursabruf abgebrochen"
        return
      }
      var updated = document
      var accepted = 0
      var priceCount = 0
      for (security, result) in downloaded where !result.prices.isEmpty {
        do {
          guard let index = updated.securities.firstIndex(where: { $0.id == security.id }) else {
            throw MarketDataError.invalid("Das Wertpapier wurde inzwischen entfernt.")
          }
          try mergeDownloadedQuotes(result, snapshot: security, into: &updated.securities[index])
          accepted += 1
          priceCount += result.prices.count
        } catch { messages.append("\(security.name): \(error.localizedDescription)") }
      }
      quoteWarnings = messages
      if accepted > 0 {
        saveDocument(
          updated, description: "\(priceCount) Kurse für \(accepted) Wertpapiere aktualisiert")
      } else {
        status = "Keine Kurse übernommen"
        if !messages.isEmpty { error = messages.prefix(12).joined(separator: "\n") }
      }
    }
  }
  func signInToPP() {
    guard !ppSigningIn else { return }
    ppSigningIn = true
    ppLoginTask = Task {
      defer {
        ppSigningIn = false
        ppSignedIn = ppAuthentication.hasSession
      }
      do {
        try await ppAuthentication.signIn { NSWorkspace.shared.open($0) }
        status = "Mit Portfolio Performance ID angemeldet"
      } catch is CancellationError { status = "Anmeldung abgebrochen" } catch {
        self.error = error.localizedDescription
      }
    }
  }
  func cancelPPSignIn() {
    ppLoginTask?.cancel()
    ppAuthentication.cancelSignIn()
  }
  func signOutOfPP() {
    Task {
      do {
        try await ppAuthentication.signOut()
        status = "Vom PP-Kursdienst abgemeldet"
      } catch { self.error = error.localizedDescription }
      ppSignedIn = ppAuthentication.hasSession
    }
  }
  func runDuePlans() {
    var updated = document
    var added = 0
    var failures: [String] = []
    for plan in document.plans where plan.autoGenerate {
      do {
        let generated = try generatePlanTransactions(
          updated, planId: plan.id, until: Self.day(Date()), allocateId: { UUID().uuidString })
        if !generated.transactions.isEmpty,
          let index = updated.plans.firstIndex(where: { $0.id == plan.id })
        {
          updated.transactions += generated.transactions
          updated.plans[index].transactionIds = generated.planTransactionIds
          added += generated.dates.count
        }
      } catch { failures.append("\(plan.name): \(error.localizedDescription)") }
    }
    if added > 0 {
      saveDocument(updated, description: "\(added) fällige Sparplanausführungen erzeugt")
    }
    if !failures.isEmpty { error = failures.joined(separator: "\n") }
  }
  func duplicateImportIds(_ preview: ImportPreview) -> Set<String> {
    func identity(_ t: PortfolioCore.Transaction) -> String {
      let amount =
        Decimal(string: t.amount).map { NSDecimalNumber(decimal: $0).stringValue } ?? t.amount
      let shares =
        Decimal(string: t.shares).map { NSDecimalNumber(decimal: $0).stringValue } ?? t.shares
      let date =
        t.date.count == 10 ? t.date + "T00:00:00" : t.date.count == 16 ? t.date + ":00" : t.date
      return [t.ownerType, t.ownerId, t.type, date, amount, t.currency, shares, t.securityId ?? ""]
        .joined(separator: "\u{001f}")
    }
    var seen = Set(document.transactions.map(identity))
    var duplicates: Set<String> = []
    for transaction in preview.transactions {
      if !seen.insert(identity(transaction)).inserted { duplicates.insert(transaction.id) }
    }
    let groups = Set(
      preview.transactions.filter { duplicates.contains($0.id) }.compactMap(\.crossEntryId))
    for transaction in preview.transactions
    where transaction.crossEntryId.map(groups.contains) == true {
      duplicates.insert(transaction.id)
    }
    return duplicates
  }
  @discardableResult func commitImport(
    _ preview: ImportPreview, includingDuplicates: Set<String> = [], expectedRevision: Int64
  ) -> Bool {
    guard preview.errors.isEmpty else {
      error = "Der Import enthält Fehler. Bitte zuerst alle Fehler beheben."
      return false
    }
    guard expectedRevision == revision else {
      error = "Das Portfolio wurde seit der Vorschau geändert. Bitte erneut einlesen."
      return false
    }
    let duplicates = duplicateImportIds(preview)
    let includedGroups = Set(
      preview.transactions.filter { includingDuplicates.contains($0.id) }.compactMap(\.crossEntryId)
    )
    let transactions = preview.transactions.filter {
      !duplicates.contains($0.id) || includingDuplicates.contains($0.id)
        || $0.crossEntryId.map(includedGroups.contains) == true
    }
    guard !transactions.isEmpty else {
      error = "Keine neuen Buchungen zur Übernahme ausgewählt."
      return false
    }
    let securities = Set(transactions.compactMap(\.securityId))
    return updateDocument("\(preview.source): \(transactions.count) Buchungen importiert") {
      document in
      document.securities += preview.securities.filter { securities.contains($0.id) }
      document.transactions += transactions
    }
  }
}
