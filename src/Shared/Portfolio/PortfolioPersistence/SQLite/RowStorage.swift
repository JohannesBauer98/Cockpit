import CSQLite
import CryptoKit
import Foundation
import PortfolioCore

// Versioned rows share unchanged values across current, undo and redo states.
struct RowStorage {
  let db: OpaquePointer?
  static let magic = Data("VPPR1".utf8)

  static func reference(to json: Data) -> Data { magic + Data(SHA256.hash(data: json)) }

  static let schema = """
    CREATE TABLE row_states(id INTEGER PRIMARY KEY AUTOINCREMENT, reference BLOB NOT NULL UNIQUE);
    CREATE TABLE document_fields(
      field TEXT NOT NULL, item TEXT NOT NULL, since INTEGER NOT NULL, until INTEGER,
      position INTEGER NOT NULL, payload BLOB NOT NULL,
      PRIMARY KEY(field,item,since), CHECK(until IS NULL OR until>since)
    ) WITHOUT ROWID;
    CREATE UNIQUE INDEX document_fields_current ON document_fields(field,item) WHERE until IS NULL;
    CREATE TABLE quote_series(id INTEGER PRIMARY KEY, kind TEXT NOT NULL, owner TEXT NOT NULL,
      UNIQUE(kind,owner));
    CREATE TABLE quote_days(id INTEGER PRIMARY KEY, day TEXT NOT NULL UNIQUE);
    CREATE TABLE quote_values(
      series INTEGER NOT NULL REFERENCES quote_series(id), day INTEGER NOT NULL REFERENCES quote_days(id),
      occurrence INTEGER NOT NULL, since INTEGER NOT NULL, until INTEGER,
      position INTEGER NOT NULL, value TEXT NOT NULL,
      PRIMARY KEY(series,day,occurrence,since), CHECK(until IS NULL OR until>since)
    ) WITHOUT ROWID;
    """

  fileprivate struct Field: Equatable {
    let position: Int
    let data: Data
  }
  fileprivate struct FieldKey: Hashable {
    let field: String
    let item: String
  }
  private struct Quote: Equatable {
    let position: Int
    let value: String
  }
  private struct QuoteKey: Hashable {
    let day: String
    let occurrence: Int
  }
  private struct SeriesKey: Hashable {
    let kind: String
    let owner: String
  }

  struct State {
    let reference: Data
    let document: PortfolioDocument
    fileprivate var fields: [FieldKey: Field]?

    init(reference: Data, document: PortfolioDocument) {
      self.reference = reference
      self.document = document
    }
  }

  private func itemIdentity(_ element: Any, position: Int, occurrences: inout [String: Int]) throws -> String {
    let identity = (element as? [String: Any])?["id"] as? String
    let key = identity.map { "id:" + $0 } ?? "index:\(position)"
    let occurrence = occurrences[key, default: 0]
    occurrences[key] = occurrence + 1
    let data = try JSONSerialization.data(withJSONObject: [key, String(occurrence)], options: [.sortedKeys])
    return String(decoding: data, as: UTF8.self)
  }

  private func requireOccurrence(_ day: String, _ occurrence: Int, seen: inout [String: Int]) throws {
    guard occurrence == seen[day, default: 0] else { throw StoreError.invalidData }
    seen[day] = occurrence + 1
  }

  // Encode small metadata independently. Large time series never enter these
  // payloads. The original XML is one compressed field shared by all revisions.
  private func fields(_ document: PortfolioDocument) throws -> [FieldKey: Field] {
    var shell = document
    for index in shell.securities.indices {
      shell.securities[index].prices = []
      shell.securities[index].latest = nil
      shell.securities[index].latestDetails = nil
    }
    if shell.exchangeRates != nil { shell.exchangeRates = [] }
    let object = try JSONSerialization.jsonObject(with: encodeSnapshotJSON(shell))
    guard let root = object as? [String: Any] else { throw StoreError.invalidData }
    var result: [FieldKey: Field] = [:]
    func encode(_ value: Any) throws -> Data {
      try JSONSerialization.data(withJSONObject: value, options: [.sortedKeys, .fragmentsAllowed])
    }
    for (field, value) in root {
      if let array = value as? [Any] {
        result[FieldKey(field: field, item: "")] = Field(position: -1, data: Data("[]".utf8))
        var occurrences: [String: Int] = [:]
        for (position, element) in array.enumerated() {
          let item = try itemIdentity(element, position: position, occurrences: &occurrences)
          result[FieldKey(field: field, item: item)] = Field(position: position, data: try encode(element))
        }
      } else {
        result[FieldKey(field: field, item: "")] = Field(position: -1, data: try encode(value))
      }
    }
    for security in document.securities {
      let quote = Latest(price: security.latest, details: security.latestDetails)
      let encoder = JSONEncoder()
      encoder.outputFormatting = [.sortedKeys]
      result[FieldKey(field: "$latest", item: security.id)] = Field(position: -1, data: try encoder.encode(quote))
    }
    return result
  }

  private struct Latest: Codable {
    let price: Price?
    let details: LatestQuoteDetails?
  }

  private func series(_ document: PortfolioDocument) throws -> [SeriesKey: [(String, Quote)]] {
    var result: [SeriesKey: [(String, Quote)]] = [:]
    for security in document.securities {
      result[SeriesKey(kind: "security", owner: security.id)] = security.prices.enumerated().map {
        ($0.element.date, Quote(position: $0.offset, value: $0.element.value))
      }
    }
    for (position, rate) in (document.exchangeRates ?? []).enumerated() {
      let owner = String(decoding: try JSONEncoder().encode([rate.baseCurrency, rate.currency]), as: UTF8.self)
      result[SeriesKey(kind: "fx", owner: owner), default: []].append(
        (rate.date, Quote(position: position, value: rate.rate)))
    }
    return result
  }

  private func indexed(_ values: [(String, Quote)]) -> [QuoteKey: Quote] {
    var occurrences: [String: Int] = [:]
    var result: [QuoteKey: Quote] = [:]
    for (day, quote) in values {
      let occurrence = occurrences[day, default: 0]
      occurrences[day] = occurrence + 1
      result[QuoteKey(day: day, occurrence: occurrence)] = quote
    }
    return result
  }

  private func validateCurrentState(
    fields: [FieldKey: Field], document: PortfolioDocument
  ) throws {
    var budget = SQLiteResourcePolicy.ReadBudget()
    for (key, value) in fields {
      try requireStorageText(key.field)
      try requireStorageText(key.item)
      try budget.consume(
        rowBytes: key.field.utf8.count + key.item.utf8.count + value.data.count + 1)
    }
    for security in document.securities where !security.prices.isEmpty {
      try requireStorageText(security.id)
      try budget.consume(rowBytes: "security".utf8.count + security.id.utf8.count)
      for price in security.prices {
        try requireStorageText(price.date)
        try requireStorageText(price.value)
        try budget.consume(rowBytes: price.date.utf8.count + price.value.utf8.count)
      }
    }
    var rateOwners: Set<String> = []
    for rate in document.exchangeRates ?? [] {
      let owner = String(
        decoding: try JSONEncoder().encode([rate.baseCurrency, rate.currency]), as: UTF8.self)
      try requireStorageText(owner)
      if rateOwners.insert(owner).inserted {
        try budget.consume(rowBytes: "fx".utf8.count + owner.utf8.count)
      }
      try requireStorageText(rate.date)
      try requireStorageText(rate.rate)
      try budget.consume(rowBytes: rate.date.utf8.count + rate.rate.utf8.count)
    }
  }

  private func requireStorageText(_ value: String) throws {
    guard value.utf8.count <= SQLiteResourcePolicy.maximumStorageTextBytes
    else { throw StoreError.invalidData }
  }

  func store(_ document: PortfolioDocument, reference: Data,
    cached: State?) throws -> State? {
    let sql = RowSQL(db)
    if try sql.integer("SELECT id FROM row_states WHERE reference=? LIMIT 2", [.blob(reference)]) != nil {
      return nil
    }
    // Diff against the last physical state, which can differ from the visible
    // state after undo. Interval versions remain valid when a new branch is saved.
    var previous: State?
    try sql.rows("SELECT reference FROM row_states ORDER BY id DESC LIMIT 1") { statement in
      let last = try SQLiteResourcePolicy.blob(statement, 0, maximum: 37)
      if let cached, cached.reference == last { previous = cached }
      else { previous = try State(reference: last, document: read(last)) }
    }
    var saved = State(reference: reference, document: document)
    let new = try fields(document)
    try validateCurrentState(fields: new, document: document)
    saved.fields = new
    let old = try previous.map { try $0.fields ?? fields($0.document) } ?? [:]
    try sql.run("INSERT INTO row_states(reference) VALUES(?)", [.blob(reference)])
    let state = sqlite3_last_insert_rowid(db)
    try sql.prepared("UPDATE document_fields SET until=? WHERE field=? AND item=? AND until IS NULL") { close in
      try sql.prepared("INSERT INTO document_fields VALUES(?,?,?,NULL,?,?)") { insert in
        for key in Set(old.keys).union(new.keys) where old[key] != new[key] {
          if old[key] != nil {
            try sql.step(close, [.integer(state), .text(key.field), .text(key.item)])
          }
          if let value = new[key] {
            try sql.step(insert, [.text(key.field), .text(key.item), .integer(state),
              .integer(Int64(value.position)), .blob(packSnapshotBlock(value.data, minimumBytes: 256))])
          }
        }
      }
    }
    var oldQuotes = previous?.document ?? PortfolioDocument(), newQuotes = document
    let beforeByID = Dictionary(uniqueKeysWithValues: oldQuotes.securities.map { ($0.id, $0.prices) })
    let afterByID = Dictionary(uniqueKeysWithValues: newQuotes.securities.map { ($0.id, $0.prices) })
    oldQuotes.securities.removeAll { afterByID[$0.id] == $0.prices }
    newQuotes.securities.removeAll { beforeByID[$0.id] == $0.prices }
    if oldQuotes.exchangeRates == newQuotes.exchangeRates {
      oldQuotes.exchangeRates = nil
      newQuotes.exchangeRates = nil
    }
    let oldSeries = try series(oldQuotes)
    let newSeries = try series(newQuotes)
    if oldSeries.isEmpty, newSeries.isEmpty { return saved }
    var days: [String: Int64] = [:]
    try sql.prepared("UPDATE quote_values SET until=? WHERE series=? AND day=? AND occurrence=? AND until IS NULL") { close in
      try sql.prepared("INSERT INTO quote_values VALUES(?,?,?,?,NULL,?,?)") { insert in
        for key in Set(oldSeries.keys).union(newSeries.keys) {
          let before = oldSeries[key] ?? []
          let after = newSeries[key] ?? []
          if before.elementsEqual(after, by: { $0.0 == $1.0 && $0.1 == $1.1 }) { continue }
          try sql.run("INSERT OR IGNORE INTO quote_series(kind,owner) VALUES(?,?)", [.text(key.kind), .text(key.owner)])
          guard let id = try sql.integer(
            "SELECT id FROM quote_series WHERE kind=? AND owner=? LIMIT 2",
            [.text(key.kind), .text(key.owner)])
          else { throw StoreError.invalidData }
          let oldValues = indexed(before), newValues = indexed(after)
          for day in Set(oldValues.keys).union(newValues.keys) where oldValues[day] != newValues[day] {
            let dayID: Int64
            if let saved = days[day.day] {
              dayID = saved
            } else if let saved = try sql.integer(
              "SELECT id FROM quote_days WHERE day=? LIMIT 2", [.text(day.day)]) {
              dayID = saved
              days[day.day] = saved
            } else {
              try sql.run("INSERT INTO quote_days(day) VALUES(?)", [.text(day.day)])
              dayID = sqlite3_last_insert_rowid(db)
              days[day.day] = dayID
            }
            if oldValues[day] != nil {
              try sql.step(close, [.integer(state), .integer(id), .integer(dayID), .integer(Int64(day.occurrence))])
            }
            if let value = newValues[day] {
              try sql.step(insert, [.integer(id), .integer(dayID), .integer(Int64(day.occurrence)),
                .integer(state), .integer(Int64(value.position)), .text(value.value)])
            }
          }
        }
      }
    }
    return saved
  }

  func read(_ reference: Data) throws -> PortfolioDocument {
    guard reference.starts(with: Self.magic), reference.count == 37 else { throw StoreError.invalidData }
    let sql = RowSQL(db)
    guard let state = try sql.integer(
      "SELECT id FROM row_states WHERE reference=? LIMIT 2", [.blob(reference)])
    else { throw StoreError.invalidData }
    var root: [String: Any] = [:]
    var arrays: [String: [(Int, Any, String)]] = [:]
    var latest: [String: Latest] = [:]
    var budget = SQLiteResourcePolicy.ReadBudget()
    let rowLimit = Int64(SQLiteResourcePolicy.maximumStorageRows + 1)
    try sql.rows("""
      SELECT field,item,position,payload FROM document_fields
      WHERE since<=? AND (until IS NULL OR until>?) LIMIT ?
      """, [.integer(state), .integer(state), .integer(rowLimit)]) { statement in
      let fieldBytes = try SQLiteResourcePolicy.textByteCount(statement, 0)
      let itemBytes = try SQLiteResourcePolicy.textByteCount(statement, 1)
      let storedBytes = try SQLiteResourcePolicy.blobByteCount(statement, 3)
      guard storedBytes > 0, let payload = sqlite3_column_blob(statement, 3) else {
        throw StoreError.invalidData
      }
      let decodedBytes = try unpackedSnapshotBlockSize(
        UnsafeRawBufferPointer(start: payload, count: storedBytes), limit: maximumDocumentBytes)
      try budget.consume(
        rowBytes: fieldBytes + itemBytes + max(storedBytes, decodedBytes))
      let field = try SQLiteResourcePolicy.text(statement, 0)
      let item = try SQLiteResourcePolicy.text(statement, 1)
      let position = Int(sqlite3_column_int64(statement, 2))
      let data = try unpackSnapshotBlock(
        SQLiteResourcePolicy.blob(statement, 3), limit: decodedBytes)
      guard data.count == decodedBytes else { throw StoreError.invalidData }
      if field == "$latest" {
        guard position == -1, latest[item] == nil else { throw StoreError.invalidData }
        latest[item] = try JSONDecoder().decode(Latest.self, from: data)
      } else {
        let value = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
        if item.isEmpty {
          guard position == -1, root[field] == nil else { throw StoreError.invalidData }
          root[field] = value
        } else {
          arrays[field, default: []].append((position, value, item))
        }
      }
    }
    for (field, values) in arrays {
      guard let header = root[field] as? [Any], header.isEmpty else { throw StoreError.invalidData }
      let sorted = values.sorted { $0.0 < $1.0 }
      guard sorted.enumerated().allSatisfy({ $0.offset == $0.element.0 }) else { throw StoreError.invalidData }
      // The document hash authenticates values and order, but not SQL keys.
      // A malformed key would otherwise be read successfully and missed by the
      // next diff's UPDATE, leaving duplicate or stale versions behind.
      var occurrences: [String: Int] = [:]
      for (position, value, item) in sorted {
        guard try item == itemIdentity(value, position: position, occurrences: &occurrences)
        else { throw StoreError.invalidData }
      }
      root[field] = sorted.map(\.1)
    }
    let json = try JSONSerialization.data(withJSONObject: root, options: [.sortedKeys])
    var document = try decodePortfolioDocument(json)
    var securities: [String: Int] = [:]
    for index in document.securities.indices {
      let id = document.securities[index].id
      guard securities[id] == nil, let quote = latest.removeValue(forKey: id) else { throw StoreError.invalidData }
      securities[id] = index
      document.securities[index].latest = quote.price
      document.securities[index].latestDetails = quote.details
    }
    guard latest.isEmpty else { throw StoreError.invalidData }
    var prices: [String: [(Int, Price, Int)]] = [:]
    var rates: [(Int, ExchangeRate, Int, Int64)] = []
    var owners: [Int64: (String, String, [String]?)] = [:]
    try sql.rows("""
      SELECT quote_values.series,quote_days.day,quote_values.position,quote_values.value,
        quote_values.occurrence,quote_series.kind,quote_series.owner
      FROM quote_values
      JOIN quote_days ON quote_days.id=quote_values.day
      JOIN quote_series ON quote_series.id=quote_values.series
      WHERE quote_values.since<=? AND (quote_values.until IS NULL OR quote_values.until>?)
      LIMIT ?
      """, [.integer(state), .integer(state), .integer(rowLimit)]) { statement in
      let series = sqlite3_column_int64(statement, 0)
      let metadata: (String, String, [String]?)
      if let saved = owners[series] { metadata = saved }
      else {
        let kindBytes = try SQLiteResourcePolicy.textByteCount(statement, 5, maximum: 16)
        let ownerBytes = try SQLiteResourcePolicy.textByteCount(statement, 6)
        try budget.consume(rowBytes: kindBytes + ownerBytes)
        let kind = try SQLiteResourcePolicy.text(statement, 5, maximum: 16)
        let owner = try SQLiteResourcePolicy.text(statement, 6)
        guard kind == "security" || kind == "fx" else { throw StoreError.invalidData }
        let pair = kind == "fx"
          ? try JSONDecoder().decode([String].self, from: Data(owner.utf8)) : nil
        if let pair {
          guard pair.count == 2,
            owner == String(decoding: try JSONEncoder().encode(pair), as: UTF8.self)
          else { throw StoreError.invalidData }
        }
        metadata = (kind, owner, pair)
        owners[series] = metadata
      }
      let dayBytes = try SQLiteResourcePolicy.textByteCount(statement, 1)
      let valueBytes = try SQLiteResourcePolicy.textByteCount(statement, 3)
      try budget.consume(rowBytes: dayBytes + valueBytes)
      let day = try SQLiteResourcePolicy.text(statement, 1)
      let value = try SQLiteResourcePolicy.text(statement, 3)
      let (kind, owner, pair) = metadata
      let position = Int(sqlite3_column_int64(statement, 2))
      let occurrence = Int(sqlite3_column_int64(statement, 4))
      if kind == "security" {
        guard securities[owner] != nil else { throw StoreError.invalidData }
        prices[owner, default: []].append((position, Price(date: day, value: value), occurrence))
      } else if let pair {
        rates.append((position, ExchangeRate(date: day, baseCurrency: pair[0], currency: pair[1], rate: value),
          occurrence, series))
      }
    }
    for (owner, values) in prices {
      let sorted = values.sorted { $0.0 < $1.0 }
      guard sorted.enumerated().allSatisfy({ $0.offset == $0.element.0 }), let index = securities[owner]
      else { throw StoreError.invalidData }
      var occurrences: [String: Int] = [:]
      for (_, price, occurrence) in sorted {
        try requireOccurrence(price.date, occurrence, seen: &occurrences)
      }
      document.securities[index].prices = sorted.map(\.1)
    }
    if document.exchangeRates != nil {
      rates.sort { $0.0 < $1.0 }
      guard rates.enumerated().allSatisfy({ $0.offset == $0.element.0 }) else { throw StoreError.invalidData }
      var occurrences: [Int64: [String: Int]] = [:]
      for (_, rate, occurrence, series) in rates {
        try requireOccurrence(rate.date, occurrence, seen: &occurrences[series, default: [:]])
      }
      document.exchangeRates = rates.map(\.1)
    } else if !rates.isEmpty { throw StoreError.invalidData }
    guard Self.reference(to: try encodeSnapshotJSON(document)) == reference else { throw StoreError.invalidData }
    return document
  }

  func collect() throws {
    let sql = RowSQL(db)
    try sql.run("""
      DELETE FROM row_states WHERE reference NOT IN (
        SELECT document FROM project UNION SELECT document FROM history UNION SELECT document FROM redo_history);
      """)
    // Without an expired state, every row interval still has the same set
    // of retained states. In particular, a new ledger entry does not need
    // to scan all the stored quotes while its previous revision stays in undo.
    guard sqlite3_changes(db) > 0 else { return }
    for table in ["document_fields", "quote_values"] {
      // A save can reuse an earlier identical state and discard the physical
      // tip with the redo stack. Rebase open intervals to the last retained
      // state before the next diff; AUTOINCREMENT never reuses state numbers.
      try sql.run("DELETE FROM \(table) WHERE since>(SELECT max(id) FROM row_states)")
      try sql.run("UPDATE \(table) SET until=NULL WHERE until>(SELECT max(id) FROM row_states)")
      try sql.run("""
        DELETE FROM \(table) WHERE until IS NOT NULL AND NOT EXISTS (
          SELECT 1 FROM row_states WHERE id>=\(table).since AND id<\(table).until);
        """)
    }
    try sql.run("DELETE FROM quote_series WHERE NOT EXISTS (SELECT 1 FROM quote_values WHERE series=quote_series.id)")
    try sql.run("DELETE FROM quote_days WHERE id NOT IN (SELECT day FROM quote_values)")
  }
}

/// Prepared statements are reused for series imports; all mutations belong to
/// PortfolioStore's transaction, including pruning and migration.
struct RowSQL {
  let db: OpaquePointer?
  init(_ db: OpaquePointer?) { self.db = db }
  enum Value { case integer(Int64), text(String), blob(Data) }
  func prepared<T>(_ query: String, _ body: (OpaquePointer) throws -> T) throws -> T {
    var statement: OpaquePointer?
    guard sqlite3_prepare_v2(db, query, -1, &statement, nil) == SQLITE_OK, let statement else { throw failure() }
    defer { sqlite3_finalize(statement) }
    return try body(statement)
  }
  func bind(_ statement: OpaquePointer, _ values: [Value]) throws {
    let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
    for (offset, value) in values.enumerated() {
      let index = Int32(offset + 1)
      let status: Int32
      switch value {
      case .integer(let number): status = sqlite3_bind_int64(statement, index, number)
      case .text(let text):
        status = text.utf8CString.withUnsafeBufferPointer {
          sqlite3_bind_text(statement, index, $0.baseAddress, Int32($0.count - 1), transient)
        }
      case .blob(let data):
        status = data.withUnsafeBytes { sqlite3_bind_blob(statement, index, $0.baseAddress, Int32(data.count), transient) }
      }
      guard status == SQLITE_OK else { throw failure() }
    }
  }
  func step(_ statement: OpaquePointer, _ values: [Value]) throws {
    try bind(statement, values)
    guard sqlite3_step(statement) == SQLITE_DONE else { throw failure() }
    guard sqlite3_reset(statement) == SQLITE_OK, sqlite3_clear_bindings(statement) == SQLITE_OK else { throw failure() }
  }
  func run(_ query: String, _ values: [Value] = []) throws {
    try prepared(query) { try step($0, values) }
  }
  func rows(_ query: String, _ values: [Value] = [], _ body: (OpaquePointer) throws -> Void) throws {
    try prepared(query) { statement in
      try bind(statement, values)
      var status = sqlite3_step(statement)
      while status == SQLITE_ROW { try body(statement); status = sqlite3_step(statement) }
      guard status == SQLITE_DONE else { throw failure() }
    }
  }
  func integer(_ query: String, _ values: [Value] = []) throws -> Int64? {
    var result: Int64?
    try rows(query, values) {
      guard result == nil else { throw StoreError.invalidData }
      result = sqlite3_column_int64($0, 0)
    }
    return result
  }
  func failure() -> StoreError { .sqlite(db.map { String(cString: sqlite3_errmsg($0)) } ?? "Database is closed") }
}
