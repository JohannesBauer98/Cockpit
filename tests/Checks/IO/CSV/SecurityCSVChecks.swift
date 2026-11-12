import ReferenceCases
import Foundation
import PortfolioCore
import PortfolioIO
func runSecurityCSVChecks() throws -> Int {
 func check(_ c: Bool, _ message: String) throws { try require(c, message) }
  let input = try JSONSerialization.jsonObject(with: Data(contentsOf: ReferenceCase(id: "csv/csv-security-fixtures").file("metadata/csv-security-fixtures.json"))) as! [[String:Any]]
  let output = try JSONSerialization.jsonObject(with: Data(contentsOf: ReferenceCase(id: "csv/csv-security").file("oracle/csv-security"))) as! [String:Any]
  let reference = Dictionary(uniqueKeysWithValues:(output["cases"] as! [[String:Any]]).map { ($0["id"] as! String,$0) })
  let cols=[("isin","ISIN"),("wkn","WKN"),("ticker","Ticker-Symbol"),("name","Wertpapiername"),("currency","Währung"),("note","Notiz"),("date","Kursdatum"),("quote","Kurs")]
  var count=0
  for sample in input {
   let id=sample["id"] as! String, original=reference[id]!, rows=sample["rows"] as! [[String:String]]
   let attrs = sample["attributes"] as? [[String:String]] ?? []
   let columns = cols + attrs.map { ("attribute:" + $0["id"]!, $0["name"]!) }
   let csv=columns.map(\.1).joined(separator:";")+"\n"+rows.map { r in columns.map { r[$0.0] ?? "" }.joined(separator:";") }.joined(separator:"\n")
   var doc=PortfolioDocument()
   if let base = sample["baseCurrency"] as? String { doc.baseCurrency = base }
   doc.securityAttributeDefinitions = attrs.map { SecurityAttributeDefinition(id:$0["id"]!,name:$0["name"]!,kind:$0["kind"]!,target:"name.abuchen.portfolio.model.Security") }
   if let existing=sample["existing"] as? [String:String] {doc.securities=[Security(id:"existing",name:existing["name"]!,currency:existing["currency"]!,isin:existing["isin"]!,ticker:existing["ticker"]!,feed:existing["feed"]!,note:existing["note"]!)]}
   for e in sample["additional"] as? [[String:String]] ?? [] { doc.securities.append(Security(id:"additional",name:e["name"]!,currency:e["currency"]!,isin:e["isin"]!,ticker:e["ticker"]!,feed:e["feed"]!,note:e["note"]!)) }
   let result=parseSecurityCSV(csv,document:doc,mapping:SecurityCSVMapping(decimalSeparator:".",today:"2026-11-06"))
   if ["conflicting-notes", "quote-replace", "attributes-invalid", "attributes-conflict", "duplicate-isin", "empty-row", "invalid-date", "invalid-quote"].contains(id) {try check(!result.errors.isEmpty,"conflicting update rejected \(id)");count+=1;continue}
   let securities=(doc.securities.filter { old in !result.updates.contains { $0.before.id == old.id } } + result.updates.map(\.after) + result.created)
   let expected=original["securities"] as! [[String:Any]]
   try check(result.errors.isEmpty && securities.count == expected.count,"count \(id) \(result.errors)");count+=1
   for e in expected {
    guard let s = securities.first(where: { $0.name == e["name"] as? String }) else { throw NSError(domain:"Missing security \(id)",code:1) }
    let eprices=e["prices"] as! [[String:String]]
    let values=s.prices.map { p in ["date":p.date,"value":NSDecimalNumber(decimal:Decimal(string:p.value)!*100_000_000).stringValue] }
    let expectedAttributes = e["attributes"] as? [String:[String:String]] ?? [:]
    for (key, attr) in expectedAttributes {
     guard let value = s.typedAttributes?[key] else { throw NSError(domain:"Missing attribute \(id)",code:1) }
     let limit = value.limit.map { NSDecimalNumber(decimal:Decimal(string:$0)!*100_000_000).stringValue }
     try check(value.kind == attr["kind"] && value.date == attr["date"] && value.relationalOperator == attr["operator"] && limit == attr["value"],"attribute \(id) \(key)"); count += 1
    }
    try check(s.name == e["name"] as? String && s.isin == e["isin"] as? String && s.wkn == e["wkn"] as? String && s.ticker == e["ticker"] as? String && s.currency == e["currency"] as? String && s.feed == e["feed"] as? String && s.note == e["note"] as? String && values == eprices,"values \(id)");count+=1
   }
  }
  var originalDoc = try parsePortfolioXML(String(contentsOf: ReferenceCase(id: "xml/security-attributes").file("input/security-attributes"),encoding:.utf8))
  let before = originalDoc.securities[0]
  let parsed = parseSecurityCSV("Wertpapiername;Währung;Notiz;Kursdatum;Kurs\nSynthetische Beispielaktie;EUR;Notiz neu;2025-07-01;101.25", document: originalDoc, mapping: SecurityCSVMapping(decimalSeparator:"."))
  try check(parsed.errors.isEmpty && parsed.updates.count == 1 && parsed.updates[0].before == before, "existing security review snapshot"); count += 1
  originalDoc.securities[0] = parsed.updates[0].after
  let restored = try parsePortfolioXML(exportPortfolioXML(originalDoc))
  try check(restored.securities[0].note == "Notiz neu" && restored.securities[0].feed == before.feed && restored.securities[0].typedAttributes == before.typedAttributes && restored.securities[0].prices.contains { $0.date == "2025-07-01" && $0.value == "101.25" }, "update XML round trip retains attributes and feed"); count += 1
  let attributed = parseSecurityCSV("Wertpapiername;Währung;Wiedervorlage;Kurslimit\nSynthetische Beispielaktie;EUR;2025-08-02;>= 150,25", document: originalDoc)
  try check(attributed.errors.isEmpty && attributed.updates.count == 1, "attribute updates produce reviewable change"); count += 1
  originalDoc.securities[0] = attributed.updates[0].after
  let attributedXML = try exportPortfolioXML(originalDoc)
  let attributedRoundtrip = try parsePortfolioXML(attributedXML)
  try check(attributedRoundtrip.securities[0].typedAttributes?["date-field"]?.date == "2025-08-02" && attributedRoundtrip.securities[0].typedAttributes?["limit-field"]?.limit == "150.25" && attributedRoundtrip.securities[0].typedAttributes?["limit-field"]?.relationalOperator == "GREATER_OR_EQUAL" && attributedXML.contains("Unbekannter Typ bleibt erhalten"), "attribute values and unknown XML round trip"); count += 1
  let extra = parseSecurityCSV("Wertpapiername;Währung;Unbekannt\nSynthetische Beispielaktie;EUR;Wert",document:originalDoc)
  try check(!extra.errors.isEmpty && extra.created.isEmpty && extra.updates.isEmpty, "unknown data rejected"); count += 1
  let stale = parseSecurityCSV("Wertpapiername;Ehemaliges Attribut\nSynthetische Beispielaktie;Wert", document: originalDoc, mapping: SecurityCSVMapping(columns: ["attribute:removed-id":"Ehemaliges Attribut"]))
  try check(!stale.errors.isEmpty && stale.created.isEmpty && stale.updates.isEmpty, "removed attribute mapping cannot discard filled data"); count += 1
  let unknown = parseSecurityCSV("Wertpapiername;Geheim\nSynthetische Beispielaktie;Wert", document: originalDoc, mapping: SecurityCSVMapping(columns: ["unknown-field":"Geheim"]))
  try check(!unknown.errors.isEmpty && unknown.created.isEmpty && unknown.updates.isEmpty, "unknown mapping key rejected"); count += 1
  let blankUnknown = parseSecurityCSV("Wertpapiername\nSynthetische Beispielaktie", document: originalDoc, mapping: SecurityCSVMapping(columns: ["attribute:removed-id":"Fehlt"]))
  try check(!blankUnknown.errors.isEmpty, "stale mapping rejected even with absent column"); count += 1
  return count
}

struct SecurityCSVCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.csv.securitycsv"
  static func run() async throws -> Int { try runSecurityCSVChecks() }
}
