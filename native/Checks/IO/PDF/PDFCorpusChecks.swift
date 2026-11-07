import ReferenceCases
import Foundation
import PortfolioCore
import PortfolioIO

func runNativePDFCorpusChecks() throws -> Int {
    guard ProcessInfo.processInfo.environment["PP_PDF_CORPUS"] == "1" else { return 0 }
    let root = CheckPaths.repository
    let reports = try JSONSerialization.jsonObject(with: Data(contentsOf: root.appendingPathComponent(".local/oracle/native-pdf-corpus-values.json"))) as! [[String: Any]]
    let context = ImportContext(accountId: "a", portfolioId: "p", baseCurrency: "EUR")
    var checked = 0, skipped = 0, corrected = 0, total = 0, mismatches: [String] = [], results: [[String: Any]] = []
    func decimal(_ s: String) -> Decimal { Decimal(string: s, locale: Locale(identifier: "en_US_POSIX"))! }
    func str(_ n: Decimal) -> String { NSDecimalNumber(decimal: n).stringValue }
    func normalized(_ row: [String: Any], strict: Bool = false, roundRate: Bool = false, compareName: Bool = false) -> [String: String] {
        func rateString(_ raw: String) -> String {
            var value = decimal(raw)
            if roundRate {
                var rounded = Decimal.zero
                NSDecimalRound(&rounded, &value, 12, .plain)
                return str(rounded)
            }
            return str(value)
        }
        var value: [String: String] = [:]
        if compareName { value["securityName"] = row["securityName"] as? String ?? "" }
        for key in ["type", "currency", "amount", "shares", "fees", "taxes", "isin", "securityCurrency", "grossValue", "forexGrossValue", "forexCurrency", "exchangeRate"] { value[key] = row[key] as? String ?? "" }
        if value["isin"] == "" { value["wkn"] = row["wkn"] as? String ?? "" }
        if let rate = value["exchangeRate"], !rate.isEmpty { value["exchangeRate"] = rateString(rate) }
        if let units = row["units"] as? [[String: Any]] {
            value["units"] = canonicalImportUnits(units.map { unit in
                guard let rate = unit["exchangeRate"] as? String, !rate.isEmpty else { return unit }
                var normalizedUnit = unit
                normalizedUnit["exchangeRate"] = rateString(rate)
                return normalizedUnit
            })
        }
        if strict {
            value["note"] = row["note"] as? String ?? ""
            let ex = row["exDate"] as? String ?? ""; value["exDate"] = ex.count == 16 ? ex + ":00" : ex
            if let units = row["units"] as? [[String: Any]] {
                value["units"] = units.map { unit in
                    ["type", "currency", "amount", "forexCurrency", "forexAmount", "exchangeRate"].map { key in
                        let raw = unit[key] as? String ?? ""
                        return key == "exchangeRate" && !raw.isEmpty ? rateString(raw) : raw
                    }.joined(separator: "|")
                }.joined(separator: "/")
            }
        }
        let date = row["date"] as? String ?? ""; value["date"] = date.count == 16 ? date + ":00" : date
        return value
    }
    for report in reports {
        let bank = report["bank"] as! String; var cases: [[String: Any]] = [], matched = 0
        let correctionPaths = [
            "cetesdirecto": "reference/cetesdirecto/corrected.upstream.json",
            "fintechgroupbank": "reference/fintechgroupbank-redemptions/corrected.incoming.json",
            "saxobank": "reference/saxobank/corrected.commission-refund.json",
            "tigerbrokerspteltd": "reference/tigerbrokerspteltd/corrected.wrapped-purchase.json",
            "dekabank": "reference/dekabank/corrected.contracts.json",
        ]
        let correctedReference: [String: Any]?
        if let path = correctionPaths[bank] {
            let data = try Data(contentsOf: ReferenceCase.resolve(path))
            correctedReference = try JSONSerialization.jsonObject(with: data) as? [String: Any]
            try require(correctedReference != nil, "Independent corrected reference for \(bank)")
        } else {
            correctedReference = nil
        }
        for item in report["cases"] as! [[String: Any]] {
            total += 1
            let file = item["file"] as! String, input = String(decoding: try Data(contentsOf: root.appendingPathComponent("work/pp-0.90.0/name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/\(bank)/\(file)")), as: UTF8.self)
            let originalRows = item["transactions"] as! [[String: Any]]
            let originalErrors = item["errors"] as! [String]
            let originalSkips = item["skippedItems"] as? [[String: Any]] ?? []
            let failed = originalRows.contains { $0["failure"] as? String != nil }
            // Original output is evidence for triage; it does not establish that the statement reconciles.
            let originalOutcome: String
            if !originalErrors.isEmpty { originalOutcome = "parser-error" }
            else if failed { originalOutcome = "failed-item" }
            else if !originalRows.isEmpty { originalOutcome = "financial-output" }
            else if !originalSkips.isEmpty { originalOutcome = "skip-only" }
            else { originalOutcome = "no-output" }
            var fixtureContext = context
            if ["orangebank", "nordaxbankab"].contains(bank) {
                fixtureContext.accountCurrency = "EUR"
                fixtureContext.pdfTransferAccount = Account(id: "b", name: "Gegenkonto", currency: "EUR")
            }
            if ["robinhood", "fidelityinternational", "schwab", "etrade", "firstradesecuritiesinc", "computershare"].contains(bank) { fixtureContext.accountCurrency = "USD" }
            if ["relai", "freiburgerkantonalbank", "thurgauerkantonalbank", "basellandschaftlichekantonalbank", "swisscardaecs", "vzvermoegenszentrumag"].contains(bank) { fixtureContext.accountCurrency = "CHF" }
            if ["avivaplc", "hargreaveslansdownplc", "ajbellsecuritieslimited"].contains(bank) { fixtureContext.accountCurrency = "GBP" }
            if bank == "wealthsimpleInvestmentsInc" { fixtureContext.accountCurrency = "CAD" }
            if ["stakeshopptyltd", "selfwealth", "commsec"].contains(bank) { fixtureContext.accountCurrency = "AUD" }
            if bank == "kfintech" { fixtureContext.accountCurrency = "INR" }
            if ["dekabank", "dzbankgruppe", "sutorbankgmbh"].contains(bank) { fixtureContext.accountCurrency = "EUR" }
            if bank == "sydbankas" { fixtureContext.accountCurrency = "DKK" }
            if bank == "ebase" {
                fixtureContext.accountCurrency = "EUR"
                fixtureContext.currencyAccountIds = ["GBP": "cash-gbp", "USD": "cash-usd"]
            }
            if bank == "raiffeisenbankgruppe" {
                fixtureContext.accountCurrency = ["Dividende13.txt", "Gebuehrenbelastung01.txt", "Kauf07.txt", "Kauf10.txt"].contains(file) ? "CHF" : "EUR"
            }
            if bank == "easybankag" { fixtureContext.accountCurrency = file == "Kauf35.txt" ? "USD" : "EUR" }
            if bank == "postfinance" {
                fixtureContext.accountCurrency = ["Dividende01.txt", "Kauf01.txt"].contains(file) ? "EUR" : "CHF"
            }
            if ["quirinbankag", "erstebank", "targobank", "bison", "bsdex", "arkeadirectbank", "direkt1822bank"].contains(bank) { fixtureContext.accountCurrency = "EUR" }
            if bank == "swissquote" {
                fixtureContext.accountCurrency = "CHF"
                fixtureContext.currencyAccountIds = ["CHF": "a", "USD": "cash-usd", "EUR": "cash-eur"]
            }
            if bank == "saxobank" { fixtureContext.accountCurrency = originalRows.first?["currency"] as? String ?? "EUR" }
            if bank == "alpian" { fixtureContext.accountCurrency = "CHF" }
            if ["liechtensteinischelb", "ubsag", "zuercherkantonalbank", "creditsuisseag", "keytradebank", "hypothekarbanklenzburgag", "bankslm"].contains(bank) {
                let originalSkips = item["skippedItems"] as? [[String: Any]]
                fixtureContext.accountCurrency = (originalRows.first?["currency"] ?? originalSkips?.first?["currency"]) as? String ?? "EUR"
            }
            if ["filfondbank", "kbcgroupnv"].contains(bank) {
                fixtureContext.accountCurrency = "EUR"
                fixtureContext.currencyAccountIds = ["USD": "cash-usd"]
            }
            if bank == "fondsdepotbank" { fixtureContext.accountCurrency = "EUR" }
            if bank == "neonswitzerlandag" { fixtureContext.accountCurrency = "CHF" }
            if bank == "tigerbrokerspteltd" { fixtureContext.accountCurrency = "USD" }
            if ["santanderconsumerbank", "mlpbank"].contains(bank) { fixtureContext.accountCurrency = "EUR" }
            if ["dadatbankenhaus", "sbroker", "dzbankgruppe"].contains(bank) {
                fixtureContext.accountCurrency = "EUR"
                fixtureContext.pdfTransferAccount = Account(id: "b", name: "Gegenkonto", currency: "EUR")
            }
            if bank == "genobroker" { fixtureContext.accountCurrency = "EUR" }
            if bank == "findependentag" { fixtureContext.accountCurrency = "CHF" }
            if bank == "morganstanley" { fixtureContext.accountCurrency = "USD" }
            if bank == "pictetciegruppesa" { fixtureContext.accountCurrency = originalRows.first?["currency"] as? String ?? "EUR" }
            if bank == "stgallerkantonalbank" { fixtureContext.accountCurrency = originalRows.first?["currency"] as? String ?? "EUR" }
            if bank == "lgtbank" { fixtureContext.accountCurrency = originalRows.first?["currency"] as? String ?? "CHF" }
            if bank == "questradegroup" { fixtureContext.accountCurrency = originalRows.first?["currency"] as? String ?? "CAD" }
            if bank == "trading212" { fixtureContext.accountCurrency = "EUR" }
            if bank == "wirbank" { fixtureContext.accountCurrency = "CHF" }
            if bank == "revolutltd" { fixtureContext.accountCurrency = originalRows.first?["currency"] as? String ?? "EUR" }
            if bank == "limetradingcorp" { fixtureContext.accountCurrency = "USD" }
            if bank == "libertyvorsorgeag" { fixtureContext.accountCurrency = "CHF" }
            if ["weberbank", "merkurprivatbank", "vdkbanknv"].contains(bank) { fixtureContext.accountCurrency = "EUR" }
            if ["apobank", "sunrise", "dreibankenedv", "vanguardgroupeurope", "schelhammercapitalbankag", "boursedirect", "umweltbankag", "bancobilbaovizcayaargentaria", "boursobank", "directasim", "gladbacherbankag", "renaultbankdirekt", "hellobank"].contains(bank) {
                fixtureContext.accountCurrency = "EUR"
            }
            if bank == "scorepriorityinc" { fixtureContext.accountCurrency = "USD" }
            if bank == "cetesdirecto" { fixtureContext.accountCurrency = "MXN" }
            if bank == "oldenburgischelandesbankag" { fixtureContext.accountCurrency = "EUR" }
            if bank == "unicredit" {
                fixtureContext.accountCurrency = "EUR"
                fixtureContext.currencyAccountIds = ["USD": "cash-usd"]
            }
            let result = parsePDFText(input, context: fixtureContext)
            if !result.errors.isEmpty {
                cases.append(["file": file, "status": "unsupported", "errors": result.errors, "originalOutcome": originalOutcome])
                continue
            }
            let strict = ["fintechgroupbank", "deutschebank", "traderepublic", "dekabank"].contains(bank)
            // Native Swissquote FX units store exchange rates to twelve decimal places.
            let roundRate = bank == "swissquote"
            let expected = originalRows.map { normalized($0, strict: strict, roundRate: roundRate, compareName: bank == "dekabank") }
            let actual = result.transactions.filter {
                $0.ownerType == "portfolio" || $0.crossEntryId == nil
                    || $0.type == "TRANSFER_IN" || $0.type == "TRANSFER_OUT"
            }.map { tx -> [String: String] in
                let sec = result.securities.first { $0.id == tx.securityId }, gross = tx.units.first { $0.type == "GROSS_VALUE" }
                var row: [String: Any] = ["type": tx.type, "date": tx.date, "currency": tx.currency, "amount": str(decimal(tx.amount) * 100), "shares": str(decimal(tx.shares) * 100000000), "isin": sec?.isin ?? "", "wkn": sec?.wkn ?? "", "securityCurrency": sec?.currency ?? "", "fees": str(tx.units.filter { $0.type == "FEE" }.reduce(Decimal.zero) { $0 + decimal($1.amount) } * 100), "taxes": str(tx.units.filter { $0.type == "TAX" }.reduce(Decimal.zero) { $0 + decimal($1.amount) } * 100)]
                row["units"] = originalScaleImportUnits(tx); row["note"] = tx.note; row["exDate"] = tx.exDate
                row["securityName"] = sec?.name
                if let gross { row["grossValue"] = str(decimal(gross.amount) * 100); row["forexGrossValue"] = gross.forexAmount.map { str(decimal($0) * 100) }; row["forexCurrency"] = gross.forexCurrency; row["exchangeRate"] = gross.exchangeRate }
                return normalized(row, strict: strict, roundRate: roundRate, compareName: bank == "dekabank")
            }
            let nativeSkips = result.skippedItems ?? []
            if let correction = (correctedReference?["cases"] as? [[String: Any]])?.first(where: { $0["file"] as? String == file }) {
                let correctedRows = correction["transactions"] as! [[String: Any]]
                let expectedCorrection = correctedRows.map { normalized($0, strict: strict, roundRate: roundRate, compareName: bank == "dekabank") }
                try require(originalErrors.isEmpty && !failed && expected != expectedCorrection
                    && (correction["errors"] as! [String]).isEmpty && nativeSkips.isEmpty,
                    "Documented deviation and independent corrected reference for \(bank)")
                if actual == expectedCorrection {
                    corrected += 1
                    cases.append(["file": file, "status": "corrected", "reason": correction["reason"] as? String ?? "Correction from the recorded independent reference."])
                } else {
                    mismatches.append(bank + "/" + file)
                    cases.append(["file": file, "status": "mismatch", "actual": actual, "expected": expectedCorrection])
                }
                continue
            }
            func sameSkippedValues(_ originals: [[String: Any]]) -> Bool {
                originals.count == nativeSkips.count && zip(originals, nativeSkips).allSatisfy { original, native in
                    let date = original["date"] as? String ?? ""
                    return native.date == (date.count == 16 ? date + ":00" : date)
                        && native.currency == original["currency"] as? String
                        && native.isin == original["isin"] as? String
                        && str(decimal(native.amount) * 100) == original["amount"] as? String
                        && str(decimal(native.shares) * 100000000) == original["shares"] as? String
                }
            }
            if bank == "targobank", originalErrors.isEmpty, !originalRows.isEmpty, result.transactions.isEmpty,
               !result.warnings.isEmpty, sameSkippedValues(originalRows),
               originalRows.allSatisfy({ $0["failure"] is String && $0["type"] as? String == "TAXES" && $0["amount"] as? String == "0" }) {
                cases.append(["file": file, "status": "unsupported", "originalOutcome": originalOutcome, "reason": "Steuerbeilage ohne Buchungsbetrag. Kann im Stapel einer Hauptabrechnung zugeordnet werden."])
                continue
            }
            if actual != expected || !originalErrors.isEmpty || failed { mismatches.append(bank + "/" + file); cases.append(["file": file, "status": "mismatch", "actual": actual, "expected": expected]); continue }
            if !originalSkips.isEmpty || !nativeSkips.isEmpty {
                guard sameSkippedValues(originalSkips), !nativeSkips.isEmpty, !result.warnings.isEmpty else {
                    mismatches.append(bank + "/" + file); cases.append(["file": file, "status": "mismatch", "reason": "Explicit original skipped items differ"]); continue
                }
                if actual.isEmpty {
                    skipped += 1; cases.append(["file": file, "status": "skipped", "reason": nativeSkips[0].reason]); continue
                }
            }
            matched += 1; checked += 1
            var matchedCase: [String: Any] = ["file": file, "status": "matched"]
            if !nativeSkips.isEmpty { matchedCase["skippedItems"] = nativeSkips.count }
            cases.append(matchedCase)
        }
        var result: [String: Any] = ["bank": bank, "matched": matched, "skipped": cases.filter { $0["status"] as? String == "skipped" }.count, "total": cases.count, "cases": cases, "originalProvenance": report["provenance"]!]
        if let correction = correctedReference?["provenance"] {
            result["corrected"] = cases.filter { $0["status"] as? String == "corrected" }.count
            result["correctedProvenance"] = correction
        }
        results.append(result)
    }
    let prior = try JSONSerialization.jsonObject(with: Data(contentsOf: ReferenceCase(id: "evidence/pdf-corpus").file("comparison/native-pdf-corpus"))) as! [String: Any]
    let accepted = ["matched", "skipped", "corrected"]
    let supported = Set(results.flatMap { report -> [String] in let bank = report["bank"] as! String; return (report["cases"] as! [[String: Any]]).filter { accepted.contains($0["status"] as? String ?? "") }.map { bank + "/" + ($0["file"] as! String) } })
    let previouslySupported = Set((prior["reports"] as! [[String: Any]]).flatMap { report -> [String] in let bank = report["bank"] as! String; return (report["cases"] as! [[String: Any]]).filter { accepted.contains($0["status"] as? String ?? "") }.map { bank + "/" + ($0["file"] as! String) } })
    let regressions = previouslySupported.subtracting(supported).sorted()
    let originalOutcomes = results.flatMap { report in
        (report["cases"] as! [[String: Any]]).compactMap { $0["originalOutcome"] as? String }
    }.reduce(into: [String: Int]()) { $0[$1, default: 0] += 1 }
    let summary: [String: Any] = ["passed": mismatches.isEmpty && regressions.isEmpty, "regressions": regressions, "implementation": "Native Swift PortfolioIO", "sourceCommit": "789cbb149c2d891d9c353dbac467a15f91e5890b", "total": total, "matched": checked, "skipped": skipped, "corrected": corrected, "unsupported": total - checked - skipped - corrected - mismatches.count, "protectedOriginalOutcomes": originalOutcomes, "mismatches": mismatches, "reports": results, "checkedAt": ISO8601DateFormatter().string(from: Date())]
    let data = try JSONSerialization.data(withJSONObject: summary, options: [.prettyPrinted, .sortedKeys])
    try data.write(to: root.appendingPathComponent(".local/oracle/native-pdf-corpus.comparison.json"), options: .atomic)
    try require(mismatches.isEmpty, "Native PDF original mismatches: \(mismatches)")
    try require(regressions.isEmpty, "Native PDF accepted-case regression: \(regressions)")
    try require(checked >= 280, "Native PDF coverage regression: \(checked)/\(total)")
    return checked + skipped + corrected
}

struct NativePDFCorpusCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.nativepdfcorpus"
  static func run() async throws -> Int { try runNativePDFCorpusChecks() }
}
