import Compression
import Foundation
import PortfolioCore

// The same LZFSE envelope is used for legacy documents and individual blocks.
private let documentMagic = Data([0x56, 0x50, 0x50, 0x5A, 0x31])  // VPPZ1
let maximumDocumentBytes = 256 * 1024 * 1024

func encodeSnapshotJSON(_ document: PortfolioDocument) throws -> Data {
  let encoder = JSONEncoder()
  // Equal values must have the same representation across revisions and launches.
  encoder.outputFormatting = [.sortedKeys]
  let json = try encoder.encode(document)
  guard json.count <= maximumDocumentBytes else { throw StoreError.invalidData }
  return json
}

func packSnapshotBlock(_ json: Data, minimumBytes: Int = 1024) -> Data {
  guard json.count >= minimumBytes else { return Data([0]) + json }
  var output = [UInt8](repeating: 0, count: json.count + json.count / 8 + 1024)
  let compressed = json.withUnsafeBytes { input in
    output.withUnsafeMutableBufferPointer { buffer in
      compression_encode_buffer(
        buffer.baseAddress!, buffer.count,
        input.bindMemory(to: UInt8.self).baseAddress!, json.count, nil, COMPRESSION_LZFSE)
    }
  }
  guard compressed > 0, compressed + 13 < json.count else { return Data([0]) + json }
  var result = documentMagic
  let count = UInt64(json.count)
  for shift in stride(from: 56, through: 0, by: -8) {
    result.append(UInt8((count >> shift) & 0xFF))
  }
  result.append(contentsOf: output.prefix(compressed))
  return result
}

func unpackSnapshotBlock(_ data: Data, limit: Int) throws -> Data {
  if data.first == 0 {
    guard data.count <= limit + 1 else { throw StoreError.invalidData }
    return Data(data.dropFirst())
  }
  guard data.starts(with: documentMagic) else { throw StoreError.invalidData }
  return try unpackSnapshotBytes(data, limit: limit)
}

/// Reads the declared output size without copying or decompressing a SQLite cell.
func unpackedSnapshotBlockSize(_ bytes: UnsafeRawBufferPointer, limit: Int) throws -> Int {
  guard let base = bytes.bindMemory(to: UInt8.self).baseAddress, !bytes.isEmpty else {
    throw StoreError.invalidData
  }
  if base[0] == 0 {
    guard bytes.count - 1 <= limit else { throw StoreError.invalidData }
    return bytes.count - 1
  }
  guard bytes.count > 13,
    Data(bytes: base, count: documentMagic.count) == documentMagic
  else { throw StoreError.invalidData }
  var count: UInt64 = 0
  for index in 5..<13 { count = (count << 8) | UInt64(base[index]) }
  guard count > 0, count <= UInt64(limit), count <= UInt64(Int.max) else {
    throw StoreError.invalidData
  }
  return Int(count)
}

func unpackSnapshotBytes(_ data: Data, limit: Int = maximumDocumentBytes) throws -> Data {
  guard data.count <= limit else { throw StoreError.invalidData }
  if data.starts(with: documentMagic) {
    guard data.count > 13 else { throw StoreError.invalidData }
    let count = data[5..<13].reduce(UInt64(0)) { ($0 << 8) | UInt64($1) }
    guard count > 0, count <= limit else { throw StoreError.invalidData }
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
    return Data(output.prefix(Int(count)))
  }
  return data
}

func decodePortfolioDocument(_ data: Data) throws -> PortfolioDocument {
  let json = try unpackSnapshotBytes(data)
  do { return try JSONDecoder().decode(PortfolioDocument.self, from: json) } catch {
    throw StoreError.invalidData
  }
}
