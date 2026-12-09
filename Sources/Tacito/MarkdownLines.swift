import SwiftUI
import TacitoCore

struct MarkdownLines: View {
    let markdown: String
    var size: CGFloat = 13.5
    var color: Color = .ink

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(Live.lines(markdown).enumerated()), id: \.offset) { index, line in
                switch line {
                case .group(let text):
                    Text(text.uppercased()).font(.label).tracking(0.55).foregroundStyle(Color.secondary)
                        .padding(.top, index == 0 ? 2 : 10).padding(.bottom, 3)
                case .bullet(let text, let level):
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Circle().fill(color.opacity(0.55)).frame(width: 4, height: 4).alignmentGuide(.firstTextBaseline)
                        { $0[.bottom] + 3.5 }
                        Text(text).font(.text(size)).foregroundStyle(color).fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.leading, CGFloat(level) * 14 + 2).padding(.vertical, 3)
                case .paragraph(let text):
                    Text(text).font(.text(size)).foregroundStyle(color).fixedSize(horizontal: false, vertical: true)
                        .padding(.vertical, 3)
                }
            }
        }
        .lineSpacing(1.5)
        .textSelection(.enabled)
    }
}
