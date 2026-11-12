#if os(iOS)
import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct PhoneBackupPicker: UIViewControllerRepresentable {
  let isRequested: Bool
  let asCopy: Bool
  let onSelection: ([URL]) -> Void

  func makeUIViewController(context: Context) -> Presenter { Presenter() }

  func updateUIViewController(_ presenter: Presenter, context: Context) {
    presenter.isRequested = isRequested
    presenter.asCopy = asCopy
    presenter.onSelection = onSelection
    guard isRequested else { return }
    Task { @MainActor [weak presenter] in presenter?.presentIfNeeded() }
  }

  // Keep the delegate alive when Files dismisses its own controller.
  final class Presenter: UIViewController, UIDocumentPickerDelegate, UIAdaptivePresentationControllerDelegate {
    var isRequested = false
    var asCopy = true
    var onSelection: (([URL]) -> Void)?
    private var picker: UIDocumentPickerViewController?

    override func viewDidAppear(_ animated: Bool) {
      super.viewDidAppear(animated)
      presentIfNeeded()
    }

    func presentIfNeeded() {
      guard isRequested, picker == nil, viewIfLoaded?.window != nil, presentedViewController == nil else { return }
      // Providers can identify Cockpit files as generic data. The session
      // validates the file before it becomes the active portfolio.
      let controller = UIDocumentPickerViewController(forOpeningContentTypes: [.data], asCopy: asCopy)
      controller.delegate = self
      controller.presentationController?.delegate = self
      picker = controller
      present(controller, animated: true)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
      finish(controller, with: urls)
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
      finish(controller, with: [])
    }

    func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
      finish(presentationController.presentedViewController, with: [])
    }

    private func finish(_ controller: UIViewController, with urls: [URL]) {
      guard controller === picker else { return }
      picker = nil
      isRequested = false
      onSelection?(urls)
    }
  }
}
#endif
