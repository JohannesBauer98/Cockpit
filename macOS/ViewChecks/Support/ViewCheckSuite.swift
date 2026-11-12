import Foundation

@MainActor protocol ViewCheckSuite {
  static var name: String { get }
  static func run() async throws
}
