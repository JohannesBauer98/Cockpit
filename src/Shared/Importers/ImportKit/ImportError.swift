import Foundation

public enum PortfolioIOError: Error, LocalizedError {
    case invalid(String)
    public var errorDescription: String? { switch self { case .invalid(let message): return message } }
}

package func required(_ value: String?, _ label: String) throws -> String {
    guard let value, !value.isEmpty else { throw PortfolioIOError.invalid("\(label) fehlt") }; return value
}
