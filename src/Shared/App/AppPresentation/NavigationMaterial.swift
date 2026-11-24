import SwiftUI

extension View {
  /// Use on navigation and its controls. Data and editor surfaces keep their own solid fills.
  @ViewBuilder package func cockpitGlass(
    in shape: some InsettableShape, interactive: Bool = false, fallback: some ShapeStyle,
    tint: Color? = nil
  ) -> some View {
    #if compiler(>=6.2)
    if #available(macOS 26, iOS 26, *) {
      glassEffect(.regular.tint(tint).interactive(interactive), in: shape)
    } else {
      background(fallback, in: shape)
    }
    #else
    background(fallback, in: shape)
    #endif
  }

  @ViewBuilder package func cockpitProminentButtonStyle() -> some View {
    #if compiler(>=6.2)
    if #available(macOS 26, iOS 26, *) {
      buttonStyle(.glassProminent)
    } else {
      buttonStyle(.borderedProminent)
    }
    #else
    buttonStyle(.borderedProminent)
    #endif
  }
}
