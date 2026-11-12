import Foundation

package func scaled(_ text: String?, exponent: Int16) throws -> String {
    let input = text ?? "0"
    guard input.range(of: "^[+-]?[0-9]+(?:\\.[0-9]+)?$", options: .regularExpression) != nil, var number = Decimal(string: input, locale: Locale(identifier: "en_US_POSIX")) else { throw PortfolioIOError.invalid("Ungültige Dezimalzahl: \(input)") }
    var result = Decimal()
    guard NSDecimalMultiplyByPowerOf10(&result, &number, exponent, .plain) == .noError else { throw PortfolioIOError.invalid("Dezimalzahl außerhalb des exakten Wertebereichs") }
    return NSDecimalNumber(decimal: result).stringValue
}
package func scaledInteger(_ text: String, exponent: Int16) throws -> String {
    let value = try scaled(text, exponent: exponent)
    guard !value.contains(".") else { throw PortfolioIOError.invalid("Zahl nicht im PP-Maßstab darstellbar: \(text)") }; return value
}
