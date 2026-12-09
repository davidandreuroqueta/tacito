import SwiftUI
import TacitoCore

struct ConnectAIHeader: View {
    @ObservedObject var model: MainModel
    @State private var showing = false

    var body: some View {
        VStack(spacing: 10) {
            ConnectAIButton(clients: AIClients.all(python: model.pythonPath)) { showing = true }
            Text(L10n.text("Your AI searches your meetings, reads transcripts and sees open tasks. Read-only."))
                .font(.caption).fontWeight(.regular).foregroundStyle(Color.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .textCase(nil)
        .frame(maxWidth: .infinity).padding(.top, 4).padding(.bottom, 26)
        .sheet(isPresented: $showing) {
            ConnectAISheet(clients: AIClients.all(python: model.pythonPath)) { showing = false }
        }
    }
}
