import SwiftUI
import TacitoCore

struct TopBar: View {
    @ObservedObject var model: MainModel
    var searchFocused: FocusState<Bool>.Binding

    var body: some View {
        HStack(spacing: 12) {
            Spacer(minLength: 0)
            search.frame(maxWidth: 560)
            Spacer(minLength: 0)
            Button {
                model.assistantOpen.toggle()
            } label: {
                Image(systemName: model.assistantOpen ? "bubble.right.fill" : "bubble.right")
                    .font(.system(size: 14)).foregroundStyle(model.assistantOpen ? Color.ink : Color.secondary)
                    .frame(width: 30, height: 30).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(L10n.text("Ask Tácito (⌘J)"))
        }
        .padding(.horizontal, 16).frame(height: 52)
        .background(Color.white)
    }

    private var search: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(Color.secondary)
            TextField(L10n.text("Search meetings, people, phrases…"), text: $model.searchQuery)
                .textFieldStyle(.plain).font(.text(13.5)).foregroundStyle(Color.ink)
                .focused(searchFocused)
                .onSubmit {
                    model.section = .meetings
                    model.opened = nil
                    model.searchText(model.searchQuery.trimmingCharacters(in: .whitespaces))
                }
                .accessibilityLabel(L10n.text("Search"))
            if !model.searchQuery.isEmpty {
                Button {
                    model.searchQuery = ""
                    model.searchText("")
                } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 12)).foregroundStyle(Color.secondary)
                }
                .buttonStyle(.plain)
            } else {
                Text(L10n.text("⌘K")).font(.text(11, .medium)).foregroundStyle(Color.secondary)
                    .padding(.horizontal, 6).frame(height: 20)
                    .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color.white))
                    .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(Color.hairline))
            }
        }
        .padding(.leading, 12).padding(.trailing, 6).frame(height: 34)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.chip))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(searchFocused.wrappedValue ? Color.ink.opacity(0.35) : Color.clear))
    }
}
