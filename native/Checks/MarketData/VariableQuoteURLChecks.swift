import ReferenceCases
import Foundation
import PortfolioCore
import PortfolioMarketData

func runVariableQuoteURLChecks() throws -> Int {
  struct Row: Decodable {
    var input: String
    var type: String
    var maxFailedAttempts: Int
    var values: [String]
    var scenario: String?
  }
  struct Fixed: Decodable {
    var input: String
    var start: String
    var stopExclusive: String
    var step: Int
    var values: [String]
  }
  struct Golden: Decodable {
    var localToday: String
    var cases: [Row]
    var historyCases: [Row]
    var patternCases: [Row]
    var fixedDateIterator: [Fixed]
  }
  let gold = try JSONDecoder().decode(
    Golden.self,
    from: Data(contentsOf: ReferenceCase(id: "market/variable-urls").file("oracle/variable-urls")))
  let security = Security(
    id: "s", name: "Test", currency: "EUR", isin: "LU0635178014", wkn: "ETF127", ticker: "E127")
  var checks = 0
  func compare(_ row: Row, _ security: Security) throws {
    let plan = try VariableQuoteURLPlan(
      template: row.input, security: security, today: gold.localToday)
    var iterator = plan.makeIterator()
    var values: [String] = []
    for _ in row.values { if let value = try iterator.next() { values.append(value) } }
    let kind = row.type == "ConstURL" ? "literal" : row.type == "PageURL" ? "page" : "date"
    try require(
      plan.kind.rawValue == kind && plan.maxFailedAttempts == row.maxFailedAttempts
        && values == row.values, "original variable URL: \(row.input) \(row.scenario ?? "")")
    checks += 1
  }
  let rejected = [
    "{DATE:yyyy-MM-dd}", "{DATE:yyyy-MM}/{PAGE}", "{UNKNOWN}", ":PQ}", ":P}", ":P1Q}", ":--P1Y}",
    "{ISIN",
  ]
  for row in gold.cases where !rejected.contains(where: { row.input.contains($0) }) {
    var subject = security
    if row.input == "https://example.org/{DATE:yyyy-MM}" {
      subject.prices = [Price(date: "2024-02-29", value: "1")]
    }
    if row.input == "https://example.org/{ISIN}/{WKN}/{TICKER}" { continue }
    if row.input.contains("MMMM") { continue }
    try compare(row, subject)
  }
  let day = ISO8601DateFormatter().date(from: gold.localToday + "T00:00:00Z")!
  var cal = Calendar(identifier: .gregorian)
  cal.timeZone = TimeZone(secondsFromGMT: 0)!
  let f = DateFormatter()
  f.locale = Locale(identifier: "en_US_POSIX")
  f.timeZone = TimeZone(secondsFromGMT: 0)
  f.dateFormat = "yyyy-MM-dd"
  func shifted(_ months: Int, _ days: Int = 0) -> String {
    f.string(
      from: cal.date(
        byAdding: .day, value: days, to: cal.date(byAdding: .month, value: months, to: day)!)!)
  }
  for row in gold.historyCases {
    var subject = security
    switch row.scenario {
    case "today": subject.prices = [Price(date: gold.localToday, value: "1")]
    case "tomorrow": subject.prices = [Price(date: shifted(0, 1), value: "1")]
    case "future": subject.prices = [Price(date: shifted(0, 3), value: "1")]
    case "latestOnly": subject.latest = Price(date: shifted(-4), value: "1")
    case "unsorted": subject.prices = [-1, -3, -2].map { Price(date: shifted($0), value: "1") }
    default: throw MarketDataError.invalid("Unbekannte Originalfixture")
    }
    try compare(row, subject)
  }
  for row in gold.patternCases
  where ["yyyy-MM", "yyyyMM", "yyyy", "yyyy''MM", "yyyy-'Q'Q"].contains(
    String(row.input.dropFirst("https://example.org/{DATE:".count).dropLast()))
  { try compare(row, security) }
  for row in gold.fixedDateIterator where !row.input.contains("ww") && !row.input.contains("MMM") {
    var subject = security
    let today: String
    if row.step == 1 {
      subject.prices = [Price(date: row.start, value: "1")]
      let stop = ISO8601DateFormatter().date(from: row.stopExclusive + "T00:00:00Z")!
      today = f.string(from: cal.date(byAdding: .day, value: -1, to: stop)!)
    } else {
      today = row.start
    }
    let plan = try VariableQuoteURLPlan(template: row.input, security: subject, today: today)
    var iterator = plan.makeIterator()
    var values: [String] = []
    for _ in row.values { if let value = try iterator.next() { values.append(value) } }
    try require(values == row.values, "original fixed-date iterator \(row.input) \(row.start)")
    checks += 1
  }
  for template in [
    "x/{UNKNOWN}", "x/{DATE:yyyy-MM}/{PAGE}", "x/{DATE:yyyy-MM-dd}", "x/{TODAY:MMMM}", "x/{ISIN",
    "x/{TODAY::P}", "x/{TODAY::-P999999999999999999999999Y}",
  ] {
    var failed = false
    do {
      _ = try VariableQuoteURLPlan(template: template, security: security, today: "2024-02-29")
    } catch { failed = true }
    try require(failed, "unsupported template rejected: \(template)")
    checks += 1
  }
  let leap = try VariableQuoteURLPlan(
    template: "x/{TODAY:yyyy-MM-dd:P1Y}/{TODAY:yyyy-MM-dd:-P1M}", security: security,
    today: "2024-02-29")
  var leapIterator = leap.makeIterator()
  let leapValue = try leapIterator.next()
  try require(leapValue == "x/2025-02-28/2024-01-29", "PP period leap arithmetic")
  checks += 1
  var badHistory = security
  badHistory.prices = [Price(date: "invalid", value: "1")]
  let constant = try VariableQuoteURLPlan(
    template: "x/{ISIN}", security: badHistory, today: "2024-01-01")
  var constantIterator = constant.makeIterator()
  let constantValue = try constantIterator.next()
  try require(
    constantValue == "x/LU0635178014",
    "literal template does not inspect unrelated historical dates")
  checks += 1
  let page = try VariableQuoteURLPlan(
    template: "x/{PAGE}", security: security, today: "2024-01-01", maxRequests: 1)
  var pages = page.makeIterator()
  _ = try pages.next()
  let noPage = try pages.next()
  try require(noPage == nil && pages.exhaustionReason == .requestLimit, "request bound is visible")
  checks += 1
  let date = try VariableQuoteURLPlan(
    template: "x/{DATE:yyyy}", security: security, today: "2024-07-01", maxScannedDays: 2)
  var dates = date.makeIterator()
  _ = try dates.next()
  let noDate = try dates.next()
  try require(noDate == nil && dates.exhaustionReason == .scanLimit, "scan bound is visible")
  checks += 1
  for template in ["x/{TODAY:yyyy-MM-dd:P10000Y}", "x/{TODAY:unixtime:-P10000Y}"] {
    var failed = false
    do {
      _ = try VariableQuoteURLPlan(template: template, security: security, today: "2024-01-01")
    } catch { failed = true }
    try require(failed, "period outside 1...9999 rejected")
    checks += 1
  }
  var historyAtLimit = security
  historyAtLimit.prices = [Price(date: "2024-05-01", value: "1")]
  let finite = try VariableQuoteURLPlan(
    template: "x/{DATE:yyyy-MM}", security: historyAtLimit, today: "2024-05-31", maxRequests: 1)
  var finiteIterator = finite.makeIterator()
  _ = try finiteIterator.next()
  let finiteEnd = try finiteIterator.next()
  try require(
    finiteEnd == nil && finiteIterator.exhaustionReason == .complete,
    "duplicate remaining dates do not report request truncation")
  checks += 1
  let truncated = try VariableQuoteURLPlan(
    template: "x/{DATE:yyyy-MM}", security: historyAtLimit, today: "2024-06-01", maxRequests: 1)
  var truncatedIterator = truncated.makeIterator()
  _ = try truncatedIterator.next()
  let truncatedEnd = try truncatedIterator.next()
  try require(
    truncatedEnd == nil && truncatedIterator.exhaustionReason == .requestLimit,
    "later distinct month reports request truncation")
  checks += 1
  return checks
}

struct VariableQuoteURLCheckSuite: CheckSuite {
  static let module: CheckModule = .market
  static let name = "market.variablequoteurl"
  static func run() async throws -> Int { try runVariableQuoteURLChecks() }
}
