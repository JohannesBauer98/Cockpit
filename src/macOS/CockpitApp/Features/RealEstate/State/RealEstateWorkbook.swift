import AppContracts
import AppPresentation
import Foundation
import PortfolioCore

enum RealEstateWorkbook {
  static func load(_ url: URL) throws -> RealEstateProperty {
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

    let originals = try sheets.map { sheet -> RealEstateSourceSheet in
      guard let title = sheet.attribute("name"), let id = sheet.attribute("r:id"),
        let path = paths[id], path.hasPrefix("xl/worksheets/"),
        path.range(of: #"^xl/worksheets/[A-Za-z0-9_.-]+\.xml$"#, options: .regularExpression) != nil
      else { throw invalid() }
      let xml = try archive.xml(path)
      let rows = xml.rootElement()?.elements("sheetData").first?.elements("row") ?? []
      guard rows.count <= 20_000 else { throw invalid() }
      return RealEstateSourceSheet(id: title, rows: rows.compactMap { row in
        guard let id = row.attribute("r").flatMap(Int.init) else { return nil }
        var cells: [String: String] = [:]
        for cell in row.elements("c") {
          guard let address = cell.attribute("r") else { continue }
          let value = cell.elements("v").first?.stringValue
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
    guard let input = originals.first(where: { $0.id == "Eingaben" }),
      input.rows.first?.cells["B1"]?.contains("Immobilien-Rentabilitätsrechner") == true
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

    guard let name = cells["C4"], let purchase = date("C6"), let completion = date("C7"),
      let price = amount(cells["C13"])
    else { throw invalid() }
    var property = RealEstateProperty(name: name, address: cells["C5"] ?? "", currency: "EUR", status: .planning)
    property.sourceName = url.lastPathComponent
    property.sourceSheets = originals
    func append(_ kind: RealEstateKind, _ name: String, _ day: String, _ values: [String: String?]) {
      property.entries.append(RealEstateEntry(kind: kind, name: name, day: day, planned: true,
        values: values.compactMapValues { $0 }))
    }
    append(.acquisition, L10n.text("Acquisition"), purchase, ["amount": price, "fees": amount(cells["C22"]), "source": "Eingaben"])
    append(.unit, L10n.text("Unit"), completion, ["area": amount(cells["C16"])])
    append(.loan, L10n.text("Bank loan"), purchase, ["amount": amount(cells["C30"]),
      "rate": amount(cells["C31"], scale: 100), "initial": amount(cells["C32"], scale: 100),
      "years": amount(cells["C35"]), "interestOnly": amount(cells["C34"]), "monthly": amount(cells["C36"])])
    append(.loan, "KfW 297/298", purchase, ["amount": amount(cells["C42"]),
      "rate": amount(cells["C43"], scale: 100), "initial": amount(cells["C44"], scale: 100),
      "years": amount(cells["C47"]), "interestOnly": amount(cells["C46"]), "monthly": amount(cells["C48"])])
    append(.rentPlan, L10n.text("Rent forecast"), completion, ["amount": amount(cells["C61"]),
      "parking": amount(cells["C62"]), "growth": amount(cells["C64"], scale: 100), "vacancy": amount(cells["C65"], scale: 100)])
    append(.capital, L10n.text("Capital contribution"), purchase, ["amount": amount(cells["C26"]), "source": "Eingaben"])
    append(.tax, L10n.text("Tax and depreciation"), purchase, ["rate": amount(cells["C77"], scale: 100),
      "method": cells["C79"], "source": "Eingaben"])
    if let start = WorkbenchFormat.day(purchase) {
      for row in 89...94 {
        guard let name = cells["B\(row)"], let offset = cells["C\(row)"].flatMap(Int.init),
          (0...240).contains(offset), let due = WorkbenchFormat.calendar.date(byAdding: .month, value: offset, to: start)
        else { continue }
        append(.milestone, name, WorkbenchFormat.iso(due), [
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
          append(.scenario, L10n.text("Scenario after %lld years", years), WorkbenchFormat.iso(end), [
            "amount": marketValue, "balance": amount(scenarioCell(debt)),
            "capital": amount(scenarioCell(capital)), "source": "Szenarien"
          ])
        }
      }
    }
    let cash = originals.first(where: { $0.id == "Jahres-Cashflow" })
    func row(_ n: Int) -> [String: String] { cash?.rows.first(where: { $0.id == n })?.cells ?? [:] }
    for (address, year) in row(3).sorted(by: { $0.value < $1.value }) {
      guard year.count == 4, year.allSatisfy(\.isNumber) else { continue }
      let column = String(address.dropLast())
      append(.annualPlan, year, year + "-12-31", [
        "amount": amount(row(31)[column + "31"]), "rent": amount(row(7)[column + "7"]),
        "value": amount(row(37)[column + "37"]), "balance": amount(row(36)[column + "36"]),
        "source": "Jahres-Cashflow"
      ])
    }
    return property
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

