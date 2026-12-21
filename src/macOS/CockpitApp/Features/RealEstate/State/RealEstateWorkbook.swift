import AppContracts
import AppPresentation
import Foundation
import PortfolioCore

package enum RealEstateWorkbook {
  package static func load(_ url: URL) throws -> RealEstateProperty {
    let scoped = url.startAccessingSecurityScopedResource()
    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
    let archive = try WorkbookArchive(url: url)
    var budget = WorkbookBudget()
    let book = try archive.xml("xl/workbook.xml", budget: &budget)
    let relations = try archive.xml("xl/_rels/workbook.xml.rels", budget: &budget)
    let relationElements = relations.rootElement()?.elements("Relationship") ?? []
    try budget.consumeMetadata(relationElements.count)
    var paths: [String: String] = [:]
    for element in relationElements {
      guard let id = element.attribute("Id"), let target = element.attribute("Target") else { continue }
      let path = target.hasPrefix("/") ? String(target.dropFirst()) : "xl/" + target
      try budget.consumeRetainedText(id)
      try budget.consumeRetainedText(path)
      if paths[id] == nil { paths[id] = path }
    }
    let strings = try archive.optionalXML("xl/sharedStrings.xml", budget: &budget)?
      .rootElement()?.elements("si") ?? []
    try budget.consumeSharedStrings(strings.count)
    var shared: [String] = []
    shared.reserveCapacity(strings.count)
    for string in strings {
      let value = string.textValues
      try budget.consumeRetainedText(value)
      shared.append(value)
    }
    let sheets = book.rootElement()?.elements("sheets").first?.elements("sheet") ?? []
    guard !sheets.isEmpty else { throw invalid() }
    try budget.consumeSheets(sheets.count)

    let originals = try sheets.map { sheet -> RealEstateSourceSheet in
      guard let title = sheet.attribute("name"), let id = sheet.attribute("r:id"),
        let path = paths[id], path.hasPrefix("xl/worksheets/"),
        path.range(of: #"^xl/worksheets/[A-Za-z0-9_.-]+\.xml$"#, options: .regularExpression) != nil
      else { throw invalid() }
      try budget.consumeRetainedText(title)
      let xml = try archive.xml(path, budget: &budget)
      let rows = xml.rootElement()?.elements("sheetData").first?.elements("row") ?? []
      guard rows.count <= 20_000 else { throw invalid() }
      try budget.consumeRows(rows.count)
      return RealEstateSourceSheet(id: title, rows: try rows.compactMap { row in
        let elements = row.elements("c")
        try budget.consumeCells(elements.count)
        guard let id = row.attribute("r").flatMap(Int.init) else { return nil }
        var cells: [String: String] = [:]
        for cell in elements {
          guard let address = cell.attribute("r") else { continue }
          let value = cell.elements("v").first?.stringValue
          let retained: String?
          switch cell.attribute("t") {
          case "s":
            retained = value.flatMap(Int.init).flatMap { shared.indices.contains($0) ? shared[$0] : nil }
          case "inlineStr": retained = cell.elements("is").first?.textValues
          case "e": retained = nil
          default: retained = value
          }
          if let retained {
            try budget.consumeRetainedText(address)
            try budget.consumeRetainedText(retained)
            cells[address] = retained
          }
        }
        return cells.isEmpty ? nil : RealEstateSourceRow(id: id, cells: cells)
      })
    }
    return try map(sheets: originals, filename: url.lastPathComponent)
  }

  static let mappedKinds: Set<RealEstateKind> = [.acquisition, .unit, .loan, .milestone]

  package static func map(sheets originals: [RealEstateSourceSheet], filename: String,
    legacy: Bool = false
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
      if !legacy && [.acquisition, .loan].contains(kind) {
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
      "drawMethod": legacy ? nil : drawMethod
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
    return property
  }

  static func invalid() -> EstateInputError {
    EstateInputError(L10n.text("The workbook could not be read or contains incomplete template data."))
  }
}

struct WorkbookBudget {
  // The product control uses 13 sheets. These cumulative limits retain broad
  // structural headroom without multiplying the former per-member allowances.
  static let maximumExpandedBytes = 24_000_000
  static let maximumMetadataRecords = 512
  static let maximumSharedStrings = 100_000
  static let maximumSheets = 64
  static let maximumRows = 100_000
  static let maximumCells = 300_000
  static let maximumRetainedTextBytes = 16_000_000
  static let maximumObjects = 400_000

  private var expandedBytes = 0
  private var metadataRecords = 0
  private var sharedStrings = 0
  private var sheets = 0
  private var rows = 0
  private var cells = 0
  private var retainedTextBytes = 0
  private var objects = 0
  private var exceeded = false

  init() {}

  mutating func consumeExpandedBytes(_ count: Int) throws {
    try consume(count, counter: \.expandedBytes, maximum: Self.maximumExpandedBytes)
  }

  mutating func consumeMetadata(_ count: Int) throws {
    try consume(count, counter: \.metadataRecords, maximum: Self.maximumMetadataRecords)
    try consumeObjects(count)
  }

  mutating func consumeSharedStrings(_ count: Int) throws {
    try consume(count, counter: \.sharedStrings, maximum: Self.maximumSharedStrings)
    try consumeObjects(count)
  }

  mutating func consumeSheets(_ count: Int) throws {
    try consume(count, counter: \.sheets, maximum: Self.maximumSheets)
    try consumeObjects(count)
  }

  mutating func consumeRows(_ count: Int) throws {
    try consume(count, counter: \.rows, maximum: Self.maximumRows)
    try consumeObjects(count)
  }

  mutating func consumeCells(_ count: Int) throws {
    try consume(count, counter: \.cells, maximum: Self.maximumCells)
    try consumeObjects(count)
  }

  mutating func consumeRetainedText(_ value: String) throws {
    try consumeRetainedTextBytes(value.utf8.count)
  }

  mutating func consumeRetainedTextBytes(_ count: Int) throws {
    try consume(count, counter: \.retainedTextBytes, maximum: Self.maximumRetainedTextBytes)
  }

  private mutating func consumeObjects(_ count: Int) throws {
    try consume(count, counter: \.objects, maximum: Self.maximumObjects)
  }

  private mutating func consume(_ count: Int, counter: WritableKeyPath<Self, Int>, maximum: Int) throws {
    guard !exceeded, count >= 0, count <= maximum,
      self[keyPath: counter] <= maximum - count
    else {
      exceeded = true
      throw RealEstateWorkbook.invalid()
    }
    self[keyPath: counter] += count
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

  func xml(_ path: String, budget: inout WorkbookBudget) throws -> XMLDocument {
    guard let document = try extractedXML(path, budget: &budget, optional: false) else {
      throw RealEstateWorkbook.invalid()
    }
    return document
  }

  func optionalXML(_ path: String, budget: inout WorkbookBudget) throws -> XMLDocument? {
    try extractedXML(path, budget: &budget, optional: true)
  }

  private func extractedXML(_ path: String, budget: inout WorkbookBudget,
    optional: Bool
  ) throws -> XMLDocument? {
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
      do {
        try budget.consumeExpandedBytes(chunk.count)
      } catch {
        if process.isRunning { process.terminate() }
        process.waitUntilExit()
        throw error
      }
      data.append(chunk)
    }
    process.waitUntilExit()
    if optional, process.terminationStatus != 0, data.isEmpty { return nil }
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


extension RealEstateProperty {
  private var needsWorkbookTerms: Bool {
    sourceSheets != nil && entries.contains {
      $0.values["nativeInputs"] == nil && [.acquisition, .loan].contains($0.kind)
    }
  }

  /// Backfill new editable inputs on portfolios created with earlier importers.
  /// Preserve the stored ID, user edits and any existing archived results.
  var withWorkbookTerms: RealEstateProperty {
    guard needsWorkbookTerms, let sheets = sourceSheets,
      let mapped = try? RealEstateWorkbook.map(sheets: sheets, filename: sourceName ?? "")
    else { return self }
    var result = self
    let inputs: [RealEstateKind: Set<String>] = [
      .acquisition: ["unitPrice", "parkingPrice", "transferTax", "notary", "registry",
        "broker", "otherClosing", "drawMethod"],
      .loan: ["fixedYears", "commitmentFreeMonths", "commitmentRate"]
    ]
    result.entries = entries.map { current in
      guard current.values["nativeInputs"] == nil, let keys = inputs[current.kind],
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
      result.values["nativeInputs"] = "1"
      return result
    }
    return result
  }

  func projection(in document: PortfolioDocument, at day: String, horizon: Int = 30, useActual: Bool = true) -> RealEstateProjection
  {
    RealEstateProjection(property: withWorkbookTerms, document: document, at: day,
      horizon: horizon, useActual: useActual)
  }
}
