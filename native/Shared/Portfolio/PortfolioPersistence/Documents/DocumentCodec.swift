import Compression
import Foundation
import PortfolioCore

// SQLite stores independent, atomic document snapshots. LZFSE keeps large raw
// XML and historical FX series compact without introducing a runtime package.
// Existing uncompressed JSON snapshots remain readable without conversion.
private let documentMagic = Data([0x56, 0x50, 0x50, 0x5A, 0x31])  // VPPZ1
private let maximumDocumentBytes = 256 * 1024 * 1024

func encodePortfolioDocument(_ document: PortfolioDocument) throws -> Data {
  let json = try JSONEncoder().encode(document)
  guard json.count <= maximumDocumentBytes else { throw StoreError.invalidData }
  guard json.count >= 1024 else { return json }
  var output = [UInt8](repeating: 0, count: json.count + json.count / 8 + 1024)
  let compressed = json.withUnsafeBytes { input in
    output.withUnsafeMutableBufferPointer { buffer in
      compression_encode_buffer(
        buffer.baseAddress!, buffer.count,
        input.bindMemory(to: UInt8.self).baseAddress!, json.count, nil, COMPRESSION_LZFSE)
    }
  }
  guard compressed > 0, compressed + 13 < json.count else { return json }
  var result = documentMagic
  let count = UInt64(json.count)
  for shift in stride(from: 56, through: 0, by: -8) {
    result.append(UInt8((count >> shift) & 0xFF))
  }
  result.append(contentsOf: output.prefix(compressed))
  return result
}

func decodePortfolioDocument(_ data: Data) throws -> PortfolioDocument {
  guard data.count <= maximumDocumentBytes else { throw StoreError.invalidData }
  let json: Data
  if data.starts(with: documentMagic) {
    guard data.count > 13 else { throw StoreError.invalidData }
    let count = data[5..<13].reduce(UInt64(0)) { ($0 << 8) | UInt64($1) }
    guard count > 0, count <= maximumDocumentBytes else { throw StoreError.invalidData }
    // The API returns the buffer size when output is truncated. One spare byte
    // distinguishes that case from a stream matching the declared length.
    var output = [UInt8](repeating: 0, count: Int(count) + 1)
    let decoded = data.withUnsafeBytes { input in
      output.withUnsafeMutableBufferPointer { buffer in
        compression_decode_buffer(
          buffer.baseAddress!, buffer.count,
          input.bindMemory(to: UInt8.self).baseAddress!.advanced(by: 13), data.count - 13, nil,
          COMPRESSION_LZFSE)
      }
    }
    guard decoded == count else { throw StoreError.invalidData }
    json = Data(output.prefix(Int(count)))
  } else {
    json = data
  }
  do { return try JSONDecoder().decode(PortfolioDocument.self, from: json) } catch {
    throw StoreError.invalidData
  }
}
