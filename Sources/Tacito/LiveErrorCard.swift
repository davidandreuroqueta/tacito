import SwiftUI

struct LiveErrorCard: View {
    let notice: PanelModel.Notice

    var body: some View {
        CardContainer {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 7) {
                    Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 12)).foregroundStyle(
                        Color.brandError)
                    Text(notice.title).font(.text(14, .semibold)).foregroundStyle(Color.ink)
                }
                Text(notice.text).font(.text(12.5)).foregroundStyle(Color.brandError).fixedSize(
                    horizontal: false, vertical: true
                )
                .textSelection(.enabled)
            }
        }
    }
}
