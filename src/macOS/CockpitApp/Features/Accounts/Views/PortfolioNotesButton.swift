import AppContracts
import DesktopComponents
import SwiftUI

struct PortfolioNotesButton: View {
  let notes: [PortfolioDetailNote]
  @State private var showsNotes = false

  var body: some View {
    if !notes.isEmpty {
      Button { showsNotes.toggle() } label: {
        Label(notes.count == 1 ? L10n.text("1 note") : L10n.text("%@ notes", String(notes.count)),
          systemImage: "info.circle")
      }
      .buttonStyle(.bordered)
      .help(L10n.text("Show valuation notes"))
      .popover(isPresented: $showsNotes, arrowEdge: .bottom) {
        PortfolioNotesContent(notes: notes)
      }
    }
  }
}

package struct PortfolioNotesContent: View {
  package let notes: [PortfolioDetailNote]

  package init(notes: [PortfolioDetailNote]) { self.notes = notes }

  package var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text(L10n.text("Valuation Notes")).font(.headline)
      FinancialContent(minHeight: 60) {
        ScrollView {
          VStack(alignment: .leading, spacing: 14) {
            ForEach(notes) { note in
              VStack(alignment: .leading, spacing: 4) {
                Text(note.message).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                Text(note.affectsPortfolio && note.affectsReferenceAccount
                  ? L10n.text("Applies to portfolio and reference account")
                  : note.affectsPortfolio ? L10n.text("Applies to portfolio")
                    : L10n.text("Applies to reference account"))
                  .font(.caption).foregroundStyle(.secondary)
              }.frame(maxWidth: .infinity, alignment: .leading)
            }
          }
        }.frame(maxHeight: 260)
      }
    }.padding(16).frame(width: 360)
  }
}
