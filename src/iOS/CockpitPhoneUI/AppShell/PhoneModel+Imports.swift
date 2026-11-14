import AnalysisState
import AppContracts
import AppPresentation
import AppSession
import BookingsState
import Combine
import Foundation
import ImportsState
import MarketDataState
import PlanningState
import PortfolioCore
import PortfolioIO
import PortfolioMarketData
import PortfolioPersistence

@MainActor extension PhoneModel {
  private enum ImportPreparation: Sendable {
    case review(PhoneImportReview)
    case flex(PhoneFlexDraft)
  }

  func receiveTransactions(_ urls: [URL], kind: PhoneImportKind, options: PhoneImportOptions) {
    prepareImport { input, expected in
      if kind == .flex {
        guard let url = urls.first else { throw CancellationError() }
        return .flex(try PhoneFlexDraft(url: url, stamp: expected))
      }
      return .review(try PhoneImportReview.load(urls, kind: kind, options: options, stamp: expected, document: input))
    }
  }

  func previewFlex(options: PhoneImportOptions, mapping: [String: PhoneFlexTarget]) {
    guard let draft = flexDraft, session.requireCurrentDocument(draft.stamp) else { return }
    prepareImport { input, _ in
      .review(try draft.review(options: options, mapping: mapping, in: input))
    }
  }

  private func prepareImport(
    _ work: @escaping @Sendable (PortfolioDocument, DocumentStamp) throws -> ImportPreparation
  ) {
    guard isReady, !analyzing else { return }
    let input = document
    let expected = stamp
    analyzing = true
    importTask = Task { [weak self] in
      let worker = Task.detached(priority: .userInitiated) { try work(input, expected) }
      let result = await withTaskCancellationHandler {
        await worker.result
      } onCancel: { worker.cancel() }
      guard let self, !Task.isCancelled else { return }
      analyzing = false
      importTask = nil
      guard isReady, session.requireCurrentDocument(expected) else { return }
      switch result {
      case .success(.review(let review)): importReview = review
      case .success(.flex(let draft)): flexDraft = draft
      case .failure(let error) where error is CancellationError: break
      case .failure(let error): self.error = error.localizedDescription
      }
    }
  }

  func cancelImport(keepingFlex: Bool = false) {
    importTask?.cancel()
    importTask = nil
    analyzing = false
    importReview = nil
    if !keepingFlex { flexDraft = nil }
    xmlRequest = nil
  }

}
