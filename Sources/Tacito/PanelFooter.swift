import SwiftUI

struct PanelFooter: View {
    @ObservedObject var model: PanelModel
    var body: some View {
        Text(model.footer).font(.text(12)).foregroundStyle(
            model.footerNotice == nil && model.notesProblem == nil ? Color.secondary : Color(nsColor: .systemOrange)
        )
        .lineLimit(model.notesProblem == nil ? 1 : 3).truncationMode(.tail)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14).padding(.top, 7).padding(.bottom, 9)
    }
}
