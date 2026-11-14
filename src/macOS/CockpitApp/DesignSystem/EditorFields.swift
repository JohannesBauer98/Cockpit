import AppPresentation

package func optional(_ value: String) -> String? {
  let value = WorkbenchFormat.trimmed(value)
  return value.isEmpty ? nil : value
}
