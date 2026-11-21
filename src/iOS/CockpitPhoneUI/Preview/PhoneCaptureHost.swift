#if DEBUG && os(iOS)
import SwiftUI

/// Drives only the debug screenshot session in a dedicated simulator container.
@MainActor public struct PhoneCaptureHost: View {
  private struct Scene {
    let token: UUID
    let id: String
    let model: PhoneModel
    let route: PhoneRoute
    let kind: PhoneImportKind
    let scheme: ColorScheme
    let directory: URL
  }

  private let fixture: URL
  @State private var scene: Scene?
  @State private var failure: String?

  public init(fixture: URL) { self.fixture = fixture }

  public var body: some View {
    Group {
      if let scene {
        PhoneRootView(preview: scene.model, route: scene.route, kind: scene.kind, sceneID: scene.id)
          .id(scene.token)
          .preferredColorScheme(scene.scheme)
      } else if let failure {
        Text(failure).padding()
      } else {
        ProgressView()
      }
    }
    .transaction { $0.animation = nil; $0.disablesAnimations = true }
    .task { await run() }
  }

  private func run() async {
    let temp = FileManager.default.temporaryDirectory
    let command = temp.appendingPathComponent("cockpit-capture-command")
    let ready = temp.appendingPathComponent("cockpit-capture-ready")
    var last: UUID?
    while !Task.isCancelled {
      if let contents = try? String(contentsOf: command, encoding: .utf8) {
        let fields = contents.split(separator: " ")
        if fields.count == 2, let token = UUID(uuidString: String(fields[0])), token != last {
          last = token
          let id = String(fields[1])
          if let scene {
            scene.model.session.endDatabaseSession()
            try? FileManager.default.removeItem(at: scene.directory)
            self.scene = nil
          }
          var response = token.uuidString.lowercased()
          do {
            let path = temp.appendingPathComponent("cockpit-preview-" + response, isDirectory: true)
            let (model, route, kind) = try PhonePreviewScenes.make(id, fixture: fixture, directory: path)
            scene = Scene(token: token, id: id, model: model, route: route, kind: kind,
                          scheme: id.hasSuffix("-dark") ? .dark : .light, directory: path)
            try await Task.sleep(for: .milliseconds(430))
          } catch {
            failure = error.localizedDescription
            response += " " + (failure ?? "Capture failed.")
          }
          try? response.write(to: ready, atomically: true, encoding: .utf8)
        }
      }
      try? await Task.sleep(for: .milliseconds(100))
    }
  }
}
#endif
