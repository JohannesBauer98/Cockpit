import SwiftUI

enum DashboardEditorSpace {
  static let name = "dashboard-editor"
}

struct DashboardEditorDrag {
  enum Item: Equatable {
    case library(DashboardWidgetKind)
    case widget(DashboardPosition)
  }

  let item: Item
  let title: String
  let symbol: String
  let location: CGPoint
}

enum DashboardDropRegion: Hashable {
  case viewport
  case slot(DashboardPosition)
}

struct DashboardDropFrames: PreferenceKey {
  static let defaultValue: [DashboardDropRegion: CGRect] = [:]

  static func reduce(
    value: inout [DashboardDropRegion: CGRect], nextValue: () -> [DashboardDropRegion: CGRect]
  ) {
    value.merge(nextValue(), uniquingKeysWith: { _, new in new })
  }
}

extension View {
  func dashboardDropFrame(_ region: DashboardDropRegion) -> some View {
    background {
      GeometryReader { geometry in
        Color.clear.preference(
          key: DashboardDropFrames.self,
          value: [region: geometry.frame(in: .named(DashboardEditorSpace.name))])
      }
    }
  }

  func dashboardDrag(
    _ item: DashboardEditorDrag.Item,
    title: String,
    symbol: String,
    changed: @escaping (DashboardEditorDrag) -> Void,
    ended: @escaping (DashboardEditorDrag.Item, CGPoint) -> Void,
    cancelled: @escaping (DashboardEditorDrag.Item) -> Void
  ) -> some View {
    modifier(
      DashboardDragSource(
        item: item, title: title, symbol: symbol,
        changed: changed, ended: ended, cancelled: cancelled))
  }
}

private struct DashboardDragSource: ViewModifier {
  let item: DashboardEditorDrag.Item
  let title: String
  let symbol: String
  let changed: (DashboardEditorDrag) -> Void
  let ended: (DashboardEditorDrag.Item, CGPoint) -> Void
  let cancelled: (DashboardEditorDrag.Item) -> Void
  @GestureState private var dragging = false

  func body(content: Content) -> some View {
    content
      .gesture(
        DragGesture(minimumDistance: 5, coordinateSpace: .named(DashboardEditorSpace.name))
          .updating($dragging) { _, active, _ in active = true }
          .onChanged { value in
            changed(
              DashboardEditorDrag(
                item: item, title: title, symbol: symbol, location: value.location))
          }
          .onEnded { ended(item, $0.location) }
      )
      .onChange(of: dragging) { _, active in
        if !active { cancelled(item) }
      }
  }
}
