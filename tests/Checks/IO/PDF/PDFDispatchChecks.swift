import Foundation
import CryptoKit
import PortfolioIO
import ReferenceCases

private struct PDFDispatchGolden: Decodable {
  struct Sample: Decodable { let selected: String; let matches: [String]; let inputSha256: String }
  let adapterOrder: [String]
  let adapterCount: Int
  let cases: [String: Sample]
}

struct PDFDispatchCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.dispatch"
  static func run() async throws -> Int {
    let golden = try JSONDecoder().decode(
      PDFDispatchGolden.self,
      from: Data(contentsOf: ReferenceCase(id: "pdf/dispatch").file("oracle/dispatch")))
    let existing = Set(golden.adapterOrder)
    try require(PDFAdapterRegistry.all.filter { existing.contains($0.id) }.map { $0.id } == golden.adapterOrder,
                "Existing PDF adapters retain their relative priority")
    let fixtures = golden.cases.sorted { $0.key < $1.key }
    let fixtureAssertions = try await concurrentCheckCount(fixtures) { entry in
      try autoreleasepool { try checkFixture(entry.key, against: entry.value) }
      return 3
    }
    return 1 + fixtureAssertions
  }

  private static func checkFixture(_ source: String, against sample: PDFDispatchGolden.Sample) throws {
    let data = try Data(contentsOf: ReferenceCase.resolve(source))
    let hash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    try require(hash == sample.inputSha256, "PDF dispatch golden uses the original fixture bytes: \(source)")
    let raw = String(decoding: data, as: UTF8.self)
    let matches = PDFAdapterRegistry.matchingIDs(in: raw)
    try require(matches.first == sample.selected, "PDF dispatch selection preserved: \(source)")
    try require(matches == sample.matches, "PDF dispatch overlaps explicitly match the frozen baseline: \(source)")
  }
}
