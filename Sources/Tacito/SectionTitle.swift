import SwiftUI

struct SectionTitle<Trailing: View>: View {
    let title: String
    var meta: String?
    @ViewBuilder var action: Trailing

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title).font(.text(14, .semibold)).foregroundStyle(Color.ink)
            if let meta { Text(meta).font(.text(12)).foregroundStyle(Color.secondary).lineLimit(1) }
            Spacer(minLength: 4)
            action
        }
        .padding(.bottom, 7)
    }
}

extension SectionTitle where Trailing == EmptyView {
    init(title: String, meta: String? = nil) { self.init(title: title, meta: meta) { EmptyView() } }
}
