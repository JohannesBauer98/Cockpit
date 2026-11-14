import DesignSystem
import AppContracts
import AppInterface
import SwiftUI

package enum DashboardEditorSpace {
  package static let name = "dashboard-editor"
}

package struct DashboardEditorDrag {
  package enum Item: Equatable {
    case library(DashboardWidgetKind)
    case widget(DashboardPosition)
  }

  package let item: Item
  package let title: String
  package let symbol: String
  package let location: CGPoint

  package init(item: Item, title: String, symbol: String, location: CGPoint) {
    self.item = item
    self.title = title
    self.symbol = symbol
    self.location = location
  }
}

package enum DashboardDropRegion: Hashable {
  case viewport
  case slot(DashboardPosition)
}

package struct DashboardDropFrames: PreferenceKey {
  package static let defaultValue: [DashboardDropRegion: CGRect] = [:]

  package static func reduce(
    value: inout [DashboardDropRegion: CGRect], nextValue: () -> [DashboardDropRegion: CGRect]
  ) {
    value.merge(nextValue(), uniquingKeysWith: { _, new in new })
  }

  package init() {}
}

extension View {
  package func dashboardDropFrame(_ region: DashboardDropRegion) -> some View {
    background {
      GeometryReader { geometry in
        Color.clear.preference(
          key: DashboardDropFrames.self,
          value: [region: geometry.frame(in: .named(DashboardEditorSpace.name))])
      }
    }
  }

  package func dashboardDrag(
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

package struct DashboardDragSource: ViewModifier {
  package let item: DashboardEditorDrag.Item
  package let title: String
  package let symbol: String
  package let changed: (DashboardEditorDrag) -> Void
  package let ended: (DashboardEditorDrag.Item, CGPoint) -> Void
  package let cancelled: (DashboardEditorDrag.Item) -> Void
  @GestureState private var dragging = false

  package func body(content: Content) -> some View {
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

  package init(
    item: DashboardEditorDrag.Item, title: String, symbol: String,
    changed: @escaping (DashboardEditorDrag) -> Void,
    ended: @escaping (DashboardEditorDrag.Item, CGPoint) -> Void,
    cancelled: @escaping (DashboardEditorDrag.Item) -> Void
  ) {
    self.item = item
    self.title = title
    self.symbol = symbol
    self.changed = changed
    self.ended = ended
    self.cancelled = cancelled
  }
}
