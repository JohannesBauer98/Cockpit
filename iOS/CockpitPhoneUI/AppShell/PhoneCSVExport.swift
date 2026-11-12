import AppCharts
import AppContracts
import AppPresentation
import PaymentsState
import PortfolioCore
import SwiftUI
import UniformTypeIdentifiers

struct PhoneCSVExportRequest: Identifiable {
  let id = UUID()
  let filename: String
  let document: PhoneExport

  init(filename: String, contents: String) {
    self.filename = filename
    document = PhoneExport(Data(contents.utf8))
  }
}

struct PhoneCSVExport: View {
  let title: String
  let filename: String
  let contents: () -> String
  @State private var request: PhoneCSVExportRequest?

  var body: some View {
    PhoneAction(title: title, symbol: "square.and.arrow.up", prominent: false) {
      request = PhoneCSVExportRequest(filename: filename, contents: contents())
    }.phoneCSVExporter($request)
  }
}

private struct PhoneCSVExporter: ViewModifier {
  @EnvironmentObject private var model: PhoneModel
  @Binding var request: PhoneCSVExportRequest?
  @State private var presenting = false
  @State private var savedFilename: String?

  func body(content: Content) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      content
      if let savedFilename {
        FinancialContent(minHeight: 48) {
          PhoneRow(title: L10n.text("Saved in Files"), detail: savedFilename, symbol: "checkmark.circle")
            .accessibilityIdentifier("phone.csv.saved")
        }
      }
    }
    .fileExporter(isPresented: $presenting, document: request?.document,
      contentTypes: [.commaSeparatedText], defaultFilename: request?.filename, onCompletion: { result in
        request = nil
        switch result {
        case .success(let url): savedFilename = url.lastPathComponent
        case .failure(let error): model.error = error.localizedDescription
        }
      }, onCancellation: { request = nil })
    .onChange(of: request?.id) { _, id in
      if id != nil {
        savedFilename = nil
        presenting = true
      }
    }
  }
}

extension View {
  func phoneCSVExporter(_ request: Binding<PhoneCSVExportRequest?>) -> some View {
    modifier(PhoneCSVExporter(request: request))
  }
}
