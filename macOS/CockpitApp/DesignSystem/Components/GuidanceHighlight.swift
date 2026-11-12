import SwiftUI

private struct GuidanceTargetKey: EnvironmentKey {
  static let defaultValue: String? = nil
}
private struct GuidanceInteractionKey: EnvironmentKey {
  static let defaultValue: @MainActor @Sendable (String) -> Void = { _ in }
}

extension EnvironmentValues {
  package var guidanceTarget: String? {
    get { self[GuidanceTargetKey.self] }
    set { self[GuidanceTargetKey.self] = newValue }
  }
  package var guidanceInteraction: @MainActor @Sendable (String) -> Void {
    get { self[GuidanceInteractionKey.self] }
    set { self[GuidanceInteractionKey.self] = newValue }
  }
}

package struct GuidanceBounds: PreferenceKey {
  package static let defaultValue: [String: Anchor<CGRect>] = [:]
  package static func reduce(value: inout [String: Anchor<CGRect>], nextValue: () -> [String: Anchor<CGRect>]) {
    value.merge(nextValue(), uniquingKeysWith: { _, new in new })
  }
}

private struct GuidanceHighlight: ViewModifier {
  @Environment(\.guidanceTarget) private var activeTarget
  let target: String

  func body(content: Content) -> some View {
    content
      .anchorPreference(key: GuidanceBounds.self, value: .bounds) {
        activeTarget == target ? [target: $0] : [:]
      }
      .overlay {
        if activeTarget == target {
          RoundedRectangle(cornerRadius: 7)
            .strokeBorder(WorkbenchStyle.teal.opacity(0.85), lineWidth: 2)
            .padding(-4)
            .background {
              RoundedRectangle(cornerRadius: 9)
                .stroke(WorkbenchStyle.teal.opacity(0.12), lineWidth: 7).blur(radius: 3)
            }
            .allowsHitTesting(false).accessibilityHidden(true)
        }
      }
  }
}

extension View {
  /// Layout-neutral anchors and decoration. Original controls retain all input handling.
  package func guidanceTarget(_ target: String) -> some View {
    modifier(GuidanceHighlight(target: target))
  }
}
