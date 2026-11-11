#if os(iOS)
import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct PhoneBackupPicker: UIViewControllerRepresentable {
  let isRequested: Bool
  let onSelection: ([URL]) -> Void

  func makeUIViewController(context: Context) -> Presenter { Presenter() }

  func updateUIViewController(_ presenter: Presenter, context: Context) {
    presenter.isRequested = isRequested
    presenter.onSelection = onSelection
    guard isRequested else { return }
    Task { @MainActor [weak presenter] in presenter?.presentIfNeeded() }
  }

  // Keep the delegate alive when Files dismisses its own controller.
  final class Presenter: UIViewController, UIDocumentPickerDelegate, UIAdaptivePresentationControllerDelegate {
    var isRequested = false
    var onSelection: (([URL]) -> Void)?
    private var picker: UIDocumentPickerViewController?

    override func viewDidAppear(_ animated: Bool) {
      super.viewDidAppear(animated)
      presentIfNeeded()
    }

    func presentIfNeeded() {
      guard isRequested, picker == nil, viewIfLoaded?.window != nil, presentedViewController == nil else { return }
      // Providers can identify backups as generic data. Validate the format
      // after Files has downloaded and copied the selection.
      let controller = UIDocumentPickerViewController(forOpeningContentTypes: [.data], asCopy: true)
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
