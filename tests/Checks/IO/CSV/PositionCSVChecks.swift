import ReferenceCases
import Foundation
import PortfolioCore
import PortfolioIO
func runPositionCSVChecks() throws -> Int {
  let cases = try JSONSerialization.jsonObject(with: Data(contentsOf: ReferenceCase(id: "csv/csv-position-fixtures").file("metadata/csv-position-fixtures.json"))) as! [[String:Any]]
  let oracle = try JSONSerialization.jsonObject(with: Data(contentsOf: ReferenceCase(id: "csv/csv-position").file("oracle/csv-position"))) as! [String:Any]
  let records=Dictionary(uniqueKeysWithValues:(oracle["cases"] as! [[String:Any]]).map { ($0["id"] as! String,$0) })
  let today = String((records["missing-date"]!["transactions"] as! [[String: Any]])[0]["date"].flatMap { $0 as? String }!.prefix(10))
  let cols=[("date","Datum"),("time","Uhrzeit"),("isin","ISIN"),("ticker","Ticker-Symbol"),("wkn","WKN"),("name","Wertpapiername"),("value","Wert"),("currency","Währung"),("shares","Stück"),("note","Notiz"),("date-quote","Kursdatum"),("quote","Kurs")]
  var count=0
  for sample in cases {
   let id=sample["id"] as! String, values=sample["values"] as! [String:String], expected=records[id]!
   let csv=cols.map(\.1).joined(separator:";")+"\n"+cols.map { values[$0.0] ?? "" }.joined(separator:";")
   let account=Account(id:"account-primary",name:"Primary",currency:"USD"), portfolio=Portfolio(id:"portfolio-primary",name:"Primary portfolio",referenceAccountId:account.id)
   var doc=PortfolioDocument(accounts:[account],portfolios:[portfolio])
   if let currency=sample["existingCurrency"] as? String { doc.securities=[Security(id:"security-existing",name:"Existing",currency:currency,isin:"US0378331005")] }
   let preview=parsePositionCSV(csv,document:doc,account:account,portfolio:portfolio,mapping:PositionCSVMapping(decimalSeparator:".",today:today))
   if ["wrong-existing","zero-shares","missing-shares","invalid-quote"].contains(id) {try require(!preview.errors.isEmpty && preview.transactions.isEmpty && preview.securities.isEmpty,"protected case \(id)");count+=1;continue}
   let entries=expected["transactions"] as! [[String:Any]]
   try require(preview.errors.isEmpty && preview.transactions.count == 2 && entries.count == 2,"rows \(id): \(preview.errors)");count+=1
   func scaled(_ value:String,_ factor:Decimal)->String {NSDecimalNumber(decimal:Decimal(string:value)!*factor).stringValue}
   for row in entries {
    guard let tx=preview.transactions.first(where:{$0.ownerId == row["ownerId"] as? String}) else {throw NSError(domain:"missing owner",code:1)}
    let date=row["date"] as! String, normalized=date.count == 16 ? date+":00" : date
    try require(tx.type == row["type"] as? String && tx.date == normalized && tx.currency == row["currency"] as? String && scaled(tx.amount,100) == row["amount"] as? String && scaled(tx.shares,100_000_000) == row["shares"] as? String && tx.note == row["note"] as? String,"transaction values \(id)");count+=1
   }
   let expectedSecurity=(expected["securities"] as! [[String:Any]])[0]
   let sec=preview.securities.first ?? preview.securityUpdates.first?.after ?? doc.securities.first!
   let prices=(expectedSecurity["prices"] as! [[String:String]])
   let actual=sec.prices.map { ["date":$0.date,"value":scaled($0.value,100_000_000)] }
   try require(sec.name == expectedSecurity["name"] as? String && sec.isin == expectedSecurity["isin"] as? String && sec.ticker == expectedSecurity["ticker"] as? String && sec.currency == expectedSecurity["currency"] as? String && sec.feed == expectedSecurity["feed"] as? String && actual == prices,"security and prices \(id)");count+=1
   let updated = try applyPositionCSV(preview,to:doc)
   let restored=try parsePortfolioXML(exportPortfolioXML(updated))
   try require(restored.transactions.count==2 && restored.transactions[0].crossEntryId != nil && restored.transactions[0].crossEntryId == restored.transactions[1].crossEntryId,"position XML roundtrip \(id)");count+=1
  }
  let account = Account(id:"a",name:"Account",currency:"EUR")
  let portfolio = Portfolio(id:"p",name:"Depot",referenceAccountId:account.id)
  let context = PortfolioDocument(accounts:[account],portfolios:[portfolio])
  let seconds = parsePositionCSV("Datum;Uhrzeit;ISIN;Wert;Währung;Stück\n2025-01-02;10:11:12;US0378331005;100;EUR;1",document:context,account:account,portfolio:portfolio,mapping:PositionCSVMapping(decimalSeparator:"."))
  try require(!seconds.errors.isEmpty && seconds.transactions.isEmpty && seconds.securities.isEmpty, "Unsupported seconds do not get silently truncated"); count += 1
  let unknown = parsePositionCSV("ISIN;Wert;Stück;Extra\nUS0378331005;100;1;unbekannt",document:context,account:account,portfolio:portfolio,mapping:PositionCSVMapping(columns:["invalid":"Extra"]))
  try require(!unknown.errors.isEmpty && unknown.transactions.isEmpty, "Unknown mapping cannot conceal data"); count += 1
  let valid = parsePositionCSV("Datum;ISIN;Wert;Währung;Stück\n2025-01-02;US0378331005;100;EUR;1",document:context,account:account,portfolio:portfolio,mapping:PositionCSVMapping(decimalSeparator:"."))
  let applied = try applyPositionCSV(valid,to:context)
  try require(applied.transactions.count == 2 && context.transactions.isEmpty, "Pure apply materializes both sides without mutating source"); count += 1
  let partial = parsePositionCSV(
    "Datum;ISIN;Wert;Währung;Stück\n2025-01-02;US0378331005;100;EUR;1\n2025-01-02;US5949181045;invalid;EUR;1",
    document: context, account: account, portfolio: portfolio)
  try require(partial.transactions.count == 2 && partial.securities.count == 1 && partial.errors.count == 1,
    "Teilweise lesbare Vorschau enthält nur vollständig gültige Zeilen"); count += 1
  var rejected = false
  do { _ = try applyPositionCSV(partial, to: context) } catch { rejected = true }
  try require(rejected && context.transactions.isEmpty, "Teilfehler sperrt die gesamte Bestandsliste"); count += 1
  rejected = false; do { _ = try applyPositionCSV(valid,to:applied) } catch { rejected=true }
  try require(rejected, "Repeated preview cannot duplicate IDs"); count += 1
  var owned = context
  owned.securities = [Security(id:"existing", name:"Apple", currency:"EUR", isin:"US0378331005", feed:"MANUAL", prices:[Price(date:"2024-01-01",value:"90")])]
  let pricePreview = parsePositionCSV("Datum;ISIN;Wert;Währung;Stück;Kursdatum;Kurs\n2025-01-02;US0378331005;100;EUR;1;2025-01-02;100",document:owned,account:account,portfolio:portfolio,mapping:PositionCSVMapping(decimalSeparator:"."))
  try require(pricePreview.errors.isEmpty && pricePreview.securityUpdates.count == 1, "Existing security yields price-before snapshot"); count += 1
  var stale = owned; stale.securities[0].note="Changed after preview"
  rejected = false; do { _ = try applyPositionCSV(pricePreview,to:stale) } catch { rejected=true }
  try require(rejected && stale.transactions.isEmpty, "Stale security snapshot rejects all buys"); count += 1
  let sameSecurity = parsePositionCSV(
    "Datum;ISIN;Wert;Währung;Stück;Kursdatum;Kurs\n2025-01-02;US0378331005;100;EUR;1;2025-01-02;100\n2025-01-03;US0378331005;200;EUR;2;2025-01-03;101",
    document: context, account: account, portfolio: portfolio)
  try require(sameSecurity.errors.isEmpty && sameSecurity.securities.count == 1
    && sameSecurity.securities[0].prices.count == 2 && sameSecurity.transactions.count == 4,
    "Ein Wertpapier wird in mehreren Käufen mit eigenen Kursen wiederverwendet"); count += 1
  let conflict = parsePositionCSV(
    "Datum;ISIN;Wert;Währung;Stück;Kursdatum;Kurs\n2025-01-02;US0378331005;100;EUR;1;2025-01-02;100\n2025-01-03;US0378331005;200;EUR;2;2025-01-02;101",
    document: context, account: account, portfolio: portfolio)
  try require(conflict.errors.count == 1 && conflict.transactions.count == 2
    && conflict.securities.first?.prices == [Price(date: "2025-01-02", value: "100")],
    "Widersprüchlicher Tageskurs verwirft die gesamte zweite Zeile"); count += 1
  var changed = context
  changed.accounts[0].name = "Anderes Konto"
  rejected = false
  do { _ = try applyPositionCSV(valid, to: changed) } catch { rejected = true }
  try require(rejected, "Geändertes Zielkonto sperrt die ursprüngliche Vorschau"); count += 1
  let tooLarge = parsePositionCSV(
    "ISIN;Wert;Währung;Stück\nUS0378331005;92233720368547758.08;EUR;1",
    document: context, account: account, portfolio: portfolio, mapping: .init(decimalSeparator: "."))
  try require(tooLarge.transactions.isEmpty && tooLarge.errors.count == 1,
    "Überschrittener PP-Long-Maßstab wird abgewiesen"); count += 1
  let dateWithoutPrice = parsePositionCSV(
    "ISIN;Wert;Währung;Stück;Kursdatum\nUS0378331005;100;EUR;1;2025-01-02",
    document: context, account: account, portfolio: portfolio)
  try require(dateWithoutPrice.transactions.isEmpty && dateWithoutPrice.errors.count == 1,
    "Ein befülltes Kursdatum ohne Kurs wird nicht still verworfen"); count += 1
  let formatted = parsePositionCSV(
    "Datum;Wertpapiername;Kaufwert;Stück;Konto;Depot\r\n02.01.2025;\"A; B\";1.200,50;2,25;Account;Depot",
    document: context, account: account, portfolio: portfolio,
    mapping: .init(columns: ["value": "Kaufwert"], delimiter: ";", decimalSeparator: ","))
  try require(formatted.errors.isEmpty && formatted.securities.first?.name == "A; B"
    && formatted.transactions.first?.amount == "1200.5" && formatted.transactions.first?.shares == "2.25",
    "Spaltenzuordnung, CRLF, Anführungszeichen und deutsche Dezimalzahlen"); count += 1
  let aliases = parsePositionCSV(
    "Datum Wert;ISIN;Wert;Währung;Stück;Schlusskurs\n02.01.2025;US0378331005;100;EUR;1;100",
    document: context, account: account, portfolio: portfolio, mapping: .init(today: "2025-01-03"))
  try require(aliases.errors.isEmpty && aliases.transactions.first?.date == "2025-01-02T00:00:00"
    && aliases.securities.first?.prices == [Price(date: "2025-01-03", value: "100")],
    "Originale Spaltentitel Datum Wert und Schlusskurs werden erkannt"); count += 1
  print("CSV-Bestandsliste: \(count) Prüfungen")
  return count + (try runPositionCSVFXChecks())
}

struct PositionCSVCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.csv.positioncsv"
  static func run() async throws -> Int { try runPositionCSVChecks() }
}
