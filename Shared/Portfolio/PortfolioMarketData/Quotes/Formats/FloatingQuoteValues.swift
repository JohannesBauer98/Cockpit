// SPDX-License-Identifier: EPL-1.0
import CoreFoundation
import Foundation

/// Some PP providers deliberately use Values.Quote.factorize(double), unlike
/// YahooHelper's decimal rounding. Preserve that floating-point conversion at this boundary.
func floatingQuoteValue(_ raw: Any?) throws -> String? {
  guard let raw, !(raw is NSNull) else { return nil }
  let number: Double
  if let text = raw as? String,
    let value = Double(text.trimmingCharacters(in: .whitespacesAndNewlines))
  {
    number = value
  } else if let value = raw as? NSNumber, CFGetTypeID(value) != CFBooleanGetTypeID() {
    number = value.doubleValue
  } else {
    throw MarketDataError.invalid("Die Kursantwort enthält einen ungültigen Zahlenwert.")
  }
  guard number.isFinite else {
    throw MarketDataError.invalid("Die Kursantwort enthält keinen endlichen Zahlenwert.")
  }
  // Callers discard negative closing prices; negative OHLC values cannot be persisted.
  guard number >= 0 else { return nil }
  let scaled = (number * 100_000_000).rounded(.toNearestOrAwayFromZero)
  guard scaled.isFinite, scaled < Double(Int64.max) else {
    throw MarketDataError.invalid("Der Kurs überschreitet den darstellbaren Bereich.")
  }
  return NSDecimalNumber(decimal: Decimal(Int64(scaled)) / 100_000_000).stringValue
}

func siftingVolume(_ raw: Any?) throws -> String? {
  guard let raw, !(raw is NSNull) else { return nil }
  let value: Int64
  if let text = raw as? String {
    guard let number = Double(text.trimmingCharacters(in: .whitespacesAndNewlines)), number.isFinite
    else {
      throw MarketDataError.invalid("Sifting liefert ein ungültiges Volumen.")
    }
    // Java casts a parsed double to long with truncation and saturation.
    value =
      number >= Double(Int64.max)
      ? Int64.max : number <= Double(Int64.min) ? Int64.min : Int64(number)
  } else if let number = raw as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() {
    guard let decimal = Decimal(string: number.stringValue), decimal >= Decimal(Int64.min),
      decimal <= Decimal(Int64.max)
    else {
      throw MarketDataError.invalid("Sifting-Volumen liegt außerhalb des Long-Bereichs.")
    }
    value = number.int64Value
  } else {
    throw MarketDataError.invalid("Sifting liefert ein ungültiges Volumen.")
  }
  return value == -1 ? nil : String(value)
}
