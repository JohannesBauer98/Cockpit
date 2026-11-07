import AppContracts
import AppInterface
import DesignSystem
import SwiftUI

package struct {{TYPE}}View: View {
  @ObservedObject private var model: FeatureModel
  package init(model: FeatureModel) { self.model = model }
  package var body: some View {
    let state = {{TYPE}}State(document: model)
    // Add localized product copy and compose this view in AppShell when ready.
    Text(String(state.securityCount))
  }
}
