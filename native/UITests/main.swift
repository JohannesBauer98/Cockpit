import Foundation

try await runLocalizationLaunchCheck()
let requested = ProcessInfo.processInfo.environment["PP_VIEW_SUITES"]
let selected = requested.map { Set($0.split(separator: ",").map(String.init)) }
let known = Set(ViewSuites.all.map { $0.name })
if let selected, selected.isEmpty || !selected.isSubset(of: known) {
  throw CheckFailure(description: "Unknown or empty view check suites")
}
for suite in ViewSuites.all where selected == nil || selected!.contains(suite.name) {
  try await suite.run()
}
print("\(count) native view and CSV checks passed.")
