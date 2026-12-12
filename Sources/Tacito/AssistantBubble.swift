import AppKit
import SwiftUI
import TacitoCore

struct AssistantBubble: View {
    let message: ChatMessage
    let open: (AskSource) -> Void

    @ViewBuilder var body: some View {
        switch message.role {
        case .user:
            HStack {
                Spacer(minLength: 40)
                Text(message.text).font(.text(13.5)).foregroundStyle(Color.ink)
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.selection))
                    .textSelection(.enabled)
            }
        case .assistant:
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Image(nsImage: Bundle.main.image(forResource: "AppIcon") ?? NSApp.applicationIconImage)
                        .resizable().frame(width: 16, height: 16)
                    Text("Tácito").font(.text(12.5, .medium)).foregroundStyle(Color.ink)
                }
                MarkdownLines(markdown: message.text, size: 13.5)
                if !message.sources.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(message.sources, id: \.self) { source in
                            Button {
                                open(source)
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: "text.bubble").font(.system(size: 10))
                                    Text(source.title).font(.text(12)).lineLimit(1)
                                    Text(ShortDate.of(source.date) ?? "").font(.text(11.5)).foregroundStyle(
                                        Color.secondary)
                                }
                                .foregroundStyle(Color.ink).padding(.horizontal, 8).frame(height: 24)
                                .background(Capsule().fill(Color.white))
                                .overlay(Capsule(style: .circular).strokeBorder(Color.hairline))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.hairline))
        case .failure:
            HStack(alignment: .top, spacing: 7) {
                Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 11)).foregroundStyle(
                    Color.brandError)
                Text(message.text).font(.text(12.5)).foregroundStyle(Color.brandError).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
