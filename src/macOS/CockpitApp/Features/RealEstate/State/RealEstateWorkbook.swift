import AppContracts
import AppPresentation
import Foundation
import PortfolioCore

package enum RealEstateWorkbook {
  package static func load(_ url: URL) throws -> RealEstateProperty {
    let scoped = url.startAccessingSecurityScopedResource()
    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
    let archive = try WorkbookArchive(url: url)
    let book = try archive.xml("xl/workbook.xml")
    let relations = try archive.xml("xl/_rels/workbook.xml.rels")
    let paths = Dictionary((relations.rootElement()?.elements("Relationship") ?? []).compactMap {
      element -> (String, String)? in
      guard let id = element.attribute("Id"), let target = element.attribute("Target") else { return nil }
      return (id, target.hasPrefix("/") ? String(target.dropFirst()) : "xl/" + target)
    }, uniquingKeysWith: { first, _ in first })
    let strings = (try? archive.xml("xl/sharedStrings.xml").rootElement()?.elements("si")) ?? []
    let shared = strings.map { $0.textValues }
    let sheets = book.rootElement()?.elements("sheets").first?.elements("sheet") ?? []
    guard !sheets.isEmpty, sheets.count <= 64 else { throw invalid() }

    var debtFormulas: [String: String] = [:]
    let originals = try sheets.map { sheet -> RealEstateSourceSheet in
      guard let title = sheet.attribute("name"), let id = sheet.attribute("r:id"),
        let path = paths[id], path.hasPrefix("xl/worksheets/"),
        path.range(of: #"^xl/worksheets/[A-Za-z0-9_.-]+\.xml$"#, options: .regularExpression) != nil
      else { throw invalid() }
      let xml = try archive.xml(path)
      let rows = xml.rootElement()?.elements("sheetData").first?.elements("row") ?? []
      guard rows.count <= 20_000 else { throw invalid() }
      var sharedDebtFormulas: [String: String] = [:]
      return RealEstateSourceSheet(id: title, rows: rows.compactMap { row in
        guard let id = row.attribute("r").flatMap(Int.init) else { return nil }
        var cells: [String: String] = [:]
        for cell in row.elements("c") {
          guard let address = cell.attribute("r") else { continue }
          let value = cell.elements("v").first?.stringValue
          if title == "Jahres-Cashflow", id == 36, let formula = cell.elements("f").first {
            let sharedID = formula.attribute("si")
            if let expression = formula.stringValue, !expression.isEmpty {
              debtFormulas[address] = expression
              if let sharedID { sharedDebtFormulas[sharedID] = expression }
            } else if let sharedID {
              debtFormulas[address] = sharedDebtFormulas[sharedID]
            }
          }
          switch cell.attribute("t") {
          case "s":
            if let index = value.flatMap(Int.init), shared.indices.contains(index) { cells[address] = shared[index] }
          case "inlineStr": cells[address] = cell.elements("is").first?.textValues
          case "e": continue
          default: cells[address] = value
          }
        }
        return cells.isEmpty ? nil : RealEstateSourceRow(id: id, cells: cells)
      })
    }
    return try map(sheets: originals, filename: url.lastPathComponent, debtFormulas: debtFormulas)
  }

  package static func map(sheets originals: [RealEstateSourceSheet], filename: String,
    debtFormulas: [String: String] = [:], legacy: Bool = false
  ) throws -> RealEstateProperty {
    guard let input = originals.first(where: { $0.id == "Eingaben" }),
      input.rows.first(where: { $0.id == 1 })?.cells["B1"]?.contains("Immobilien-Rentabilitätsrechner") == true
    else { throw EstateInputError(L10n.text("Choose a workbook in the LUMA9 real estate template format.")) }
    let cells = Dictionary(input.rows.flatMap { $0.cells.map { ($0.key, $0.value) } },
      uniquingKeysWith: { first, _ in first })

    func date(_ key: String) -> String? {
      guard let raw = cells[key], let serial = Int(raw), (61...100_000).contains(serial) else { return nil }
      var calendar = Calendar(identifier: .gregorian)
      calendar.timeZone = TimeZone(secondsFromGMT: 0)!
      guard let epoch = calendar.date(from: DateComponents(year: 1899, month: 12, day: 30)),
        let day = calendar.date(byAdding: .day, value: serial, to: epoch)
      else { return nil }
      let parts = calendar.dateComponents([.year, .month, .day], from: day)
      return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    func amount(_ raw: String?, scale: Decimal = 1) -> String? {
      guard let raw, let value = Decimal(string: raw, locale: WorkbenchFormat.posix) else { return nil }
      var source = value * scale
      var result = Decimal()
      NSDecimalRound(&result, &source, 2, .plain)
      return NSDecimalString(&result, WorkbenchFormat.posix)
    }

    guard let name = cells["C4"], !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
      let purchase = date("C6"), let completion = date("C7"), purchase <= completion,
      let price = amount(cells["C13"]), let purchaseValue = WorkbenchFormat.decimal(price), purchaseValue > 0
    else { throw invalid() }
    var property = RealEstateProperty(name: name, address: cells["C5"] ?? "", currency: "EUR",
      status: .planning, constructionCompletionDay: completion)
    property.sourceName = filename
    property.sourceSheets = originals
    func append(_ kind: RealEstateKind, _ key: String, _ name: String, _ day: String,
      _ values: [String: String?]
    ) {
      var values = values.compactMapValues { $0 }
      values["workbookKey"] = key
      if !legacy && [.acquisition, .loan, .rentPlan, .tax, .scenario].contains(kind) {
        values["nativeInputs"] = "1"
      }
      property.entries.append(RealEstateEntry(kind: kind, name: name, day: day, planned: true,
        values: values))
    }
    let drawMethod: String? = switch cells["C85"] {
    case "Linear": "linear"
    case "Schluss-Auszahlung": "atCompletion"
    case "MaBV-Staffel": "milestones"
    default: nil
    }
    append(.acquisition, "acquisition", L10n.text("Acquisition"), purchase, [
      "amount": price, "fees": amount(cells["C22"]), "source": "Eingaben",
      "unitPrice": legacy ? nil : amount(cells["C11"]), "parkingPrice": legacy ? nil : amount(cells["C12"]),
      "transferTax": legacy ? nil : amount(cells["D17"]), "notary": legacy ? nil : amount(cells["D18"]),
      "registry": legacy ? nil : amount(cells["D19"]), "broker": legacy ? nil : amount(cells["D20"]),
      "otherClosing": legacy ? nil : amount(cells["C21"]),
      "buildingShare": legacy ? nil : amount(cells["C14"], scale: 100),
      "valueGrowth": legacy ? nil : amount(cells["C82"], scale: 100), "drawMethod": legacy ? nil : drawMethod
    ])
    append(.unit, "unit", L10n.text("Unit"), completion, ["area": amount(cells["C16"])])
    append(.loan, "bank", L10n.text("Bank loan"), purchase, ["amount": amount(cells["C30"]),
      "rate": amount(cells["C31"], scale: 100), "initial": amount(cells["C32"], scale: 100),
      "years": amount(cells["C35"]), "interestOnly": amount(cells["C34"]), "monthly": amount(cells["C36"]),
      "fixedYears": legacy ? nil : amount(cells["C33"]), "commitmentFreeMonths": legacy ? nil : amount(cells["C37"]),
      "commitmentRate": legacy ? nil : amount(cells["C38"], scale: 100)])
    append(.loan, "kfw", "KfW 297/298", purchase, ["amount": amount(cells["C42"]),
      "rate": amount(cells["C43"], scale: 100), "initial": amount(cells["C44"], scale: 100),
      "years": amount(cells["C47"]), "interestOnly": amount(cells["C46"]), "monthly": amount(cells["C48"]),
      "fixedYears": legacy ? nil : amount(cells["C45"]), "commitmentFreeMonths": legacy ? nil : amount(cells["C49"]),
      "commitmentRate": legacy ? nil : amount(cells["C50"], scale: 100)])
    append(.rentPlan, "rent", L10n.text("Rent forecast"), completion, ["amount": amount(cells["C61"]),
      "parking": amount(cells["C62"]), "growth": amount(cells["C64"], scale: 100), "vacancy": amount(cells["C65"], scale: 100),
      "recoverableAnnual": legacy ? nil : amount(cells["C69"]), "operatingAnnual": legacy ? nil : amount(cells["C70"]),
      "reservesAnnual": legacy ? nil : amount(cells["C71"])])
    append(.capital, "capital", L10n.text("Capital contribution"), purchase, ["amount": amount(cells["C26"]), "source": "Eingaben"])
    append(.tax, "tax", L10n.text("Tax and depreciation"), purchase, ["rate": amount(cells["C77"], scale: 100),
      "method": cells["C79"], "source": "Eingaben", "depreciationBasis": legacy ? nil : amount(cells["D14"]),
      "taxBasisWarning": legacy ? nil : cells["D81"]])
    if !legacy, let index = property.entries.indices.last {
      var tax = property.entries[index]
      tax.values["nativeInputs"] = "2"
      if let preset = RealEstateWorkbookDepreciation(templateLabel: cells["C79"]) {
        tax.values["depreciationArea"] = amount(cells["C16"])
        tax.values["parkingBasis"] = amount(cells["C12"])
        tax.values["depreciationStart"] = completion
        preset.apply(to: &tax)
      }
      property.entries[index] = tax
    }
    if let start = WorkbenchFormat.day(purchase) {
      for row in 89...94 {
        guard let name = cells["B\(row)"], let offset = cells["C\(row)"].flatMap(Int.init),
          (0...240).contains(offset), let due = WorkbenchFormat.calendar.date(byAdding: .month, value: offset, to: start)
        else { continue }
        append(.milestone, "milestone-\(row)", name, WorkbenchFormat.iso(due), [
          "amount": amount(cells["F\(row)"]), "rate": amount(cells["D\(row)"], scale: 100), "source": "Eingaben"
        ])
      }
    }
    let scenarios = originals.first(where: { $0.id == "Szenarien" })
    func scenarioCell(_ row: Int) -> String? {
      scenarios?.rows.first(where: { $0.id == row })?.cells["C\(row)"]
    }
    if let start = WorkbenchFormat.day(purchase) {
      for (years, value, debt, capital) in [(10, 7, 8, 4), (30, 22, 23, 16)] {
        if let end = WorkbenchFormat.calendar.date(byAdding: .year, value: years, to: start),
          let marketValue = amount(scenarioCell(value)) {
          append(.scenario, "scenario-\(years)", L10n.text("Scenario after %lld years", years), WorkbenchFormat.iso(end), [
            "amount": marketValue, "balance": amount(scenarioCell(debt)),
            "capital": amount(scenarioCell(capital)), "source": "Szenarien",
            "financeRate": legacy ? nil : amount(scenarioCell(30), scale: 100),
            "reinvestRate": legacy ? nil : amount(scenarioCell(31), scale: 100)
          ])
        }
      }
    }
    let cash = originals.first(where: { $0.id == "Jahres-Cashflow" })
    let finance = originals.first(where: { $0.id == "Finanzierungsplan" })
    let rentYears = originals.first(where: { $0.id == "Mietverlauf" })?.rows.compactMap {
      $0.cells["B\($0.id)"].flatMap(Int.init)
    }.filter { (1900...9999).contains($0) } ?? []
    let completionYear = Int(completion.prefix(4))
    func row(_ n: Int) -> [String: String] { cash?.rows.first(where: { $0.id == n })?.cells ?? [:] }
    var years: Set<String> = []
    for (address, year) in row(3).sorted(by: { ($0.value, $0.key) < ($1.value, $1.key) }) {
      guard year.count == 4, let calendarYear = Int(year), years.insert(year).inserted else { continue }
      let column = String(address.dropLast())
      var values: [String: String?] = [
        "amount": amount(row(31)[column + "31"]), "rent": amount(row(7)[column + "7"]),
        "value": amount(row(37)[column + "37"]), "balance": amount(row(36)[column + "36"]),
        "source": "Jahres-Cashflow"
      ]
      if !legacy {
        if row(31)["B31"]?.contains("nach Steuern & Tilgung") == true {
          values["cashFlowBasis"] = RealEstateCashFlowBasis.afterTaxes.rawValue
          values["principalBasis"] = RealEstatePrincipalBasis.included.rawValue
          if row(26)["B26"]?.contains("vor Steuern") == true,
            let operating = WorkbenchFormat.decimal(row(26)[column + "26"]),
            let bank = WorkbenchFormat.decimal(row(29)[column + "29"]),
            let kfw = WorkbenchFormat.decimal(row(30)[column + "30"]) {
            values["beforeTaxForecast"] = amount(NSDecimalNumber(decimal: operating + bank + kfw).stringValue)
          }
        }
        if let expression = debtFormulas[column + "36"], let completionYear,
          let lookup = debtLookup(expression, year: calendarYear, completionYear: completionYear, sheet: finance) {
          if let lookupYear = lookup.year, lookup.hasAmount {
            values["balanceLookupYear"] = lookupYear
          } else {
            values["balance"] = nil
            values["balanceOutsideSchedule"] = "true"
            values["amount"] = nil
            values["beforeTaxForecast"] = nil
            if let lastRentYear = rentYears.max(), calendarYear > lastRentYear, values["rent"] == "0" {
              values["rent"] = nil
            }
          }
        }
        // The template starts projecting market value at the first stabilized year.
        if let completionYear, calendarYear <= completionYear, values["value"] == "0" { values["value"] = nil }
      }
      append(.annualPlan, "annual-\(year)", year, year + "-12-31", values)
    }
    return property
  }

  private static func debtLookup(_ expression: String, year: Int, completionYear: Int,
    sheet: RealEstateSourceSheet?
  ) -> (year: String?, hasAmount: Bool)? {
    // Recognize the template's reference only. Read the cached value separately.
    let formula = expression.replacingOccurrences(of: "$", with: "").replacingOccurrences(of: " ", with: "")
    let pattern = #"^IFERROR\(INDEX\('?(?:Finanzierungsplan)'?!P([0-9]+):P([0-9]+),[A-Z]+3-YEAR\('?(?:Eingaben)'?!C7\)\+1\),0\)$"#
    guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
      let match = regex.firstMatch(in: formula, range: NSRange(formula.startIndex..., in: formula)),
      let lower = Range(match.range(at: 1), in: formula).flatMap({ Int(formula[$0]) }),
      let upper = Range(match.range(at: 2), in: formula).flatMap({ Int(formula[$0]) }),
      (1...20_000).contains(lower), (lower...20_000).contains(upper)
    else { return nil }
    let row = lower + year - completionYear
    guard row >= lower, row <= upper,
      let cells = sheet?.rows.first(where: { $0.id == row })?.cells else { return (nil, false) }
    return (cells["A\(row)"], WorkbenchFormat.decimal(cells["P\(row)"]) != nil)
  }

  static func invalid() -> EstateInputError {
    EstateInputError(L10n.text("The workbook could not be read or contains incomplete template data."))
  }
}

private struct WorkbookArchive {
  let url: URL
  init(url: URL) throws {
    self.url = url
    let values = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
    guard values.isRegularFile == true, let size = values.fileSize, size <= 25_000_000 else {
      throw RealEstateWorkbook.invalid()
    }
  }

  func xml(_ path: String) throws -> XMLDocument {
    try Task.checkCancellation()
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
    process.arguments = ["-p", url.path, path]
    let pipe = Pipe()
    process.standardOutput = pipe
    process.standardError = FileHandle.nullDevice
    try process.run()
    var data = Data()
    let reader = pipe.fileHandleForReading
    defer { try? reader.close() }
    while let chunk = try reader.read(upToCount: 64 * 1024), !chunk.isEmpty {
      guard data.count + chunk.count <= 8_000_000, !Task.isCancelled else {
        if process.isRunning { process.terminate() }
        process.waitUntilExit()
        throw RealEstateWorkbook.invalid()
      }
      data.append(chunk)
    }
    process.waitUntilExit()
    guard process.terminationStatus == 0, !data.isEmpty else { throw RealEstateWorkbook.invalid() }
    return try XMLDocument(data: data, options: [.nodeLoadExternalEntitiesNever])
  }
}

private extension XMLElement {
  func elements(_ name: String) -> [XMLElement] {
    (children ?? []).compactMap { $0 as? XMLElement }.filter { $0.localName == name }
  }
  func attribute(_ name: String) -> String? { attribute(forName: name)?.stringValue }
  var textValues: String { (elements("t") + elements("r").flatMap { $0.elements("t") }).compactMap(\.stringValue).joined() }
}


extension RealEstateWorkbookDepreciation {
  init?(templateLabel: String?) {
    switch templateLabel?.replacingOccurrences(of: " ", with: "").lowercased() {
    case "linear3%": self = .linear3
    case "degressiv5%": self = .declining5
    case "kombination:linear+§7b": self = .linear3Special
    case "kombination:degressiv+§7b": self = .declining5Special
    default: return nil
    }
  }

  var title: String {
    switch self {
    case .linear3: L10n.text("Linear 3%")
    case .declining5: L10n.text("Declining 5%")
    case .linear3Special: L10n.text("Linear 3% + §7b")
    case .declining5Special: L10n.text("Declining 5% + §7b")
    }
  }
}

private extension RealEstateEntry {
  var needsTaxTemplateTerms: Bool {
    kind == .tax && values["workbookKey"] == "tax" && values["nativeInputs"] != "2"
  }
}

extension RealEstateProperty {
  var needsPlanningMigration: Bool {
    sourceSheets != nil && entries.contains {
      $0.needsTaxTemplateTerms ||
        ($0.values["nativeInputs"] == nil && [.acquisition, .loan, .rentPlan, .tax, .scenario].contains($0.kind))
    }
  }

  /// Backfill new editable inputs on portfolios created with earlier importers.
  /// Preserve the stored ID, user edits and any existing archived results.
  var withNativePlanningInputs: RealEstateProperty {
    guard needsPlanningMigration, let sheets = sourceSheets,
      let mapped = try? RealEstateWorkbook.map(sheets: sheets, filename: sourceName ?? "")
    else { return self }
    var result = self
    let inputs: [RealEstateKind: Set<String>] = [
      .acquisition: ["unitPrice", "parkingPrice", "transferTax", "notary", "registry",
        "broker", "otherClosing", "buildingShare", "valueGrowth", "drawMethod"],
      .loan: ["fixedYears", "commitmentFreeMonths", "commitmentRate"],
      .rentPlan: ["recoverableAnnual", "operatingAnnual", "reservesAnnual"],
      .tax: ["depreciationBasis", "taxBasisWarning"],
      .scenario: ["financeRate", "reinvestRate"]
    ]
    result.entries = entries.map { current in
      guard current.values["nativeInputs"] == nil || current.needsTaxTemplateTerms, let keys = inputs[current.kind],
        let source = mapped.entries.first(where: {
          if let key = current.values["workbookKey"] { return $0.values["workbookKey"] == key }
          return $0.kind == current.kind && $0.day == current.day && $0.name == current.name &&
            $0.number("amount") == current.number("amount")
        })
      else { return current }
      var result = current
      let purchaseEdited = current.number("amount") != source.number("amount")
      let feesEdited = current.number("fees") != source.number("fees")
      for key in keys where current.values[key] == nil {
        if purchaseEdited && ["unitPrice", "parkingPrice"].contains(key) { continue }
        if feesEdited && ["transferTax", "notary", "registry", "broker", "otherClosing"].contains(key) { continue }
        result.values[key] = source.values[key]
      }
      if current.kind == .tax {
        // Earlier imports supplied only the label, building basis and source warning.
        // A configured custom schedule must retain its own terms and review state.
        let configured = ["depreciationMode", "depreciationRate", "parkingAfARate", "specialBasis", "specialRate", "specialYears"]
          .contains { current.values[$0] != nil }
        if !configured, current.values["taxReviewed"] != "yes", let preset = source.workbookDepreciation {
          for key in ["parkingBasis", "depreciationArea", "depreciationStart"] where result.values[key] == nil {
            result.values[key] = source.values[key]
          }
          preset.apply(to: &result)
        }
        result.values["nativeInputs"] = "2"
      } else { result.values["nativeInputs"] = "1" }
      return result
    }
    return result
  }

  func projection(in document: PortfolioDocument, at day: String, horizon: Int = 30,
    useActual: Bool = true, drawMethod: String? = nil, refinancingRate: Decimal? = nil,
    marketGrowth: Decimal? = nil) -> RealEstateProjection
  {
    RealEstateProjection(property: withNativePlanningInputs, document: document, at: day,
      horizon: horizon, useActual: useActual, drawMethod: drawMethod, refinancingRate: refinancingRate,
      marketGrowth: marketGrowth, includesActivityHistory: true)
  }
}
