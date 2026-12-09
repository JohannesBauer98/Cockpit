import Foundation

try await runLocalizationLaunchCheck()
let requested = ProcessInfo.processInfo.environment["PP_VIEW_SUITES"]
if let requested { print("Selected view check suites: " + requested) }
let selected = requested.map { Set($0.split(separator: ",").map(String.init)) }
let known = Set(ViewSuites.all.map { $0.name })
if let selected, selected.isEmpty || !selected.isSubset(of: known) {
  throw CheckFailure(description: "Unknown or empty view check suites")
}
for suite in ViewSuites.all where selected == nil || selected!.contains(suite.name) {
  do {
    try await suite.run()
  } catch {
    FileHandle.standardError.write(Data("View check failed (\(suite.name)): \(error)\n".utf8))
    exit(EXIT_FAILURE)
  }
}
print("\(count) native view and CSV checks passed.")
