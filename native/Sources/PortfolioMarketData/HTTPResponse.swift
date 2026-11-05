import Foundation

/// Bound the response while receiving it, including chunked responses.
func boundedResponse(for request: URLRequest, session: URLSession, limit: Int) async throws -> (
  Data, URLResponse
) {
  let (bytes, response) = try await session.bytes(for: request)
  defer { bytes.task.cancel() }
  guard response.expectedContentLength <= limit else {
    throw MarketDataError.invalid("Die Antwort des Dienstes ist zu groß.")
  }
  var result = Data()
  if response.expectedContentLength > 0 {
    result.reserveCapacity(Int(response.expectedContentLength))
  }
  for try await byte in bytes {
    guard result.count < limit else {
      throw MarketDataError.invalid("Die Antwort des Dienstes ist zu groß.")
    }
    result.append(byte)
  }
  try Task.checkCancellation()
  return (result, response)
}
