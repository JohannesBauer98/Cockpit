import Foundation

enum CheckModule: String, CaseIterable {
  case core, io, persistence, market, authentication, `private`
}

protocol CheckSuite: Sendable {
  static var module: CheckModule { get }
  static var name: String { get }
  static func run() async throws -> Int
}

struct CheckFailure: Error, CustomStringConvertible {
  let description: String
}

func require(_ condition: @autoclosure () throws -> Bool, _ message: String) throws {
  guard try condition() else { throw CheckFailure(description: message) }
}

func checkSelection(_ value: String?, valid: Set<String>, label: String) throws -> Set<String> {
  guard let value else { return valid }
  let selected = Set(value.split(separator: ",").map(String.init))
  guard !selected.isEmpty, selected.isSubset(of: valid) else {
    throw CheckFailure(description: "Unknown or empty \(label). Allowed values: \(valid.sorted().joined(separator: ","))")
  }
  return selected
}

/// Sum checks over independent inputs, bounding simultaneous fixture loads on large runners.
func concurrentCheckCount<Input: Sendable>(
  _ inputs: [Input], run: @escaping @Sendable (Input) async throws -> Int
) async throws -> Int {
  let workers = min(8, ProcessInfo.processInfo.activeProcessorCount, inputs.count)
  return try await withThrowingTaskGroup(of: Int.self) { group in
    var count = 0
    for (index, input) in inputs.enumerated() {
      if index >= workers, let subtotal = try await group.next() {
        count += subtotal
      }
      group.addTask { try await run(input) }
    }
    for try await subtotal in group { count += subtotal }
    return count
  }
}
