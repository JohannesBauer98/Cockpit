import DesignSystem
import AppContracts
import AppInterface
import DesktopPortfolioControls
import Foundation
import PortfolioCore
import PortfolioMarketData
import SwiftUI

package enum NativeEditor {
  case security(Security?, suggested: Security? = nil)
  case account(Account?)
  case portfolio(Portfolio?)
  case transaction(PortfolioCore.Transaction?, context: BookingContext? = nil)
  case bookingCopy(BookingCopyDraft)
  case securityPlan(SecurityPlanLaunch)
  case price(Security, Price?, target: PriceEditTarget)

  package func hasCurrentTarget(in document: PortfolioDocument) -> Bool {
    switch self {
    case .security(let row?, _): document.securities.contains(row)
    case .account(let row?): document.accounts.contains(row)
    case .portfolio(let row?): document.portfolios.contains(row)
    case .transaction(let row?, _): document.transactions.contains(row)
    default: true
    }
  }
}

package struct NativeEditorPresentation: Identifiable {
  package let id = UUID()
  package let editor: NativeEditor
  package let session: EditorSession

  @MainActor package init(_ editor: NativeEditor, model: FeatureModel) {
    self.editor = editor
    self.session = EditorSession(document: DocumentStamp(model))
  }
}

package struct NativeEditorSheet: View {
  package let presentation: NativeEditorPresentation
  @ObservedObject package var model: FeatureModel

  package var body: some View {
    let editor = presentation.editor
    let session = presentation.session
    switch editor {
    case .security, .account, .portfolio:
      EntityEditor(editor: editor, session: session, model: model)
    case .transaction(let row, let context):
      TransactionEditor(row: row, context: context, session: session, model: model)
    case .bookingCopy(let draft):
      TransactionEditor(
        row: nil, context: nil, session: session, model: model, copyDraft: draft)
    case .securityPlan(let launch):
      PlanSheet(row: nil, model: model, launch: launch)
    case .price(let row, let price, let target):
      PriceEditor(security: row, price: price, target: target, model: model)
    }
  }

  package init(presentation: NativeEditorPresentation, model: FeatureModel) {
    self.presentation = presentation
    self.model = model
  }
}
