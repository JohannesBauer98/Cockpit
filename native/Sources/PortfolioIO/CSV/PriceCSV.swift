import ImportKit
import Foundation
import PortfolioCore

public struct PriceCSVMapping: Sendable {
    public var dateColumn: String
    public var closeColumn: String
    public var delimiter: Character?
    public var decimalSeparator: Character?
    public init(dateColumn: String = "Datum", closeColumn: String = "Kurs", delimiter: Character? = nil, decimalSeparator: Character? = nil) { self.dateColumn = dateColumn; self.closeColumn = closeColumn; self.delimiter = delimiter; self.decimalSeparator = decimalSeparator }
}
public struct PriceCSVPreview: Sendable {
    public var prices: [Price]
    public var warnings: [String]
    public var errors: [String]
    public init(prices: [Price] = [], warnings: [String] = [], errors: [String] = []) { self.prices = prices; self.warnings = warnings; self.errors = errors }
}

public func parsePriceCSV(_ text: String, mapping: PriceCSVMapping = PriceCSVMapping()) -> PriceCSVPreview {
    var result = PriceCSVPreview()
    do {
        let first = text.components(separatedBy: .newlines).first ?? ""
        let delimiter = mapping.delimiter ?? (first.contains(";") ? ";" : first.contains("\t") ? "\t" : ",")
        var rows = try readCSV(text, delimiter: delimiter)
        guard rows.count > 1 else { throw PortfolioIOError.invalid("Kursdatei enthält keine Kurszeilen") }
        let headers = rows.removeFirst().map { $0.trimmingCharacters(in: .whitespaces) }
        guard Set(headers).count == headers.count else { throw PortfolioIOError.invalid("Doppelte Spaltenüberschrift") }
        guard let dateIndex = headers.firstIndex(of: mapping.dateColumn), let closeIndex = headers.firstIndex(of: mapping.closeColumn), dateIndex != closeIndex else { throw PortfolioIOError.invalid("Datum- oder Kursspalte fehlt bzw. ist doppelt zugeordnet") }
        var prices: [String: String] = [:]
        for (index, row) in rows.enumerated() {
            do {
                guard row.count == headers.count else { throw PortfolioIOError.invalid("Falsche Spaltenanzahl") }
                let rawDate = row[dateIndex].trimmingCharacters(in: .whitespaces)
                guard rawDate.count == 10 || rawDate.count == 8 else { throw PortfolioIOError.invalid("Kursdatum muss ein Kalendertag ohne Uhrzeit sein") }
                let day = String(try importDate(rawDate).prefix(10))
                let locale = mapping.decimalSeparator == "," ? "de" : mapping.decimalSeparator == "." ? "en" : "auto"
                let value = try importNumber(row[closeIndex], locale: locale, precision: 8)
                guard decimalValue(value) >= 0 else { throw PortfolioIOError.invalid("Kurs darf nicht negativ sein") }
                if let previous = prices[day] {
                    guard previous == value else { throw PortfolioIOError.invalid("Abweichende Kurse für denselben Tag: \(day)") }
                    result.warnings.append("Zeile \(index + 2): Identischer Kurs für \(day) nur einmal übernommen")
                } else { prices[day] = value }
            } catch { result.errors.append("Zeile \(index + 2): \(error.localizedDescription)") }
        }
        result.prices = prices.map { Price(date: $0.key, value: $0.value) }.sorted { $0.date < $1.date }
    } catch { result.errors.append(error.localizedDescription) }
    return result
}

public func exportPriceCSV(_ prices: [Price]) -> String {
    func quote(_ s: String) -> String { "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }
    return "\u{feff}Datum;Kurs\r\n" + prices.sorted { $0.date < $1.date }.map { quote($0.date) + ";" + quote($0.value) }.joined(separator: "\r\n")
}
