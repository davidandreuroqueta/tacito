import SwiftUI
import TacitoCore

struct DictionaryView: View {
    @ObservedObject var model: DictionaryModel

    var body: some View {
        Page(
            title: MainSection.dictionary.title,
            subtitle: L10n.text(
                "Names, products, acronyms and jargon that the transcription must spell correctly.")
        ) {
            VStack(alignment: .leading, spacing: 22) {
                HStack(spacing: 8) {
                    TextField(L10n.text("Add a word or a name, e.g. IBKR"), text: $model.newTerm)
                        .textFieldStyle(.plain).font(.text(14))
                        .padding(.horizontal, 12).frame(height: 36)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.chip))
                        .onSubmit { model.submit() }
                    Button {
                        model.submit()
                    } label: {
                        Text(L10n.text("Add")).font(.text(13, .medium)).foregroundStyle(.white)
                            .padding(.horizontal, 16).frame(height: 36)
                            .background(Capsule().fill(Color.ink))
                    }
                    .buttonStyle(.plain)
                    .disabled(model.newTerm.trimmingCharacters(in: .whitespaces).isEmpty || model.busy)
                }
                if !model.error.isEmpty {
                    Text(model.error).font(.text(12.5)).foregroundStyle(Color.brandError)
                }
                VStack(alignment: .leading, spacing: 10) {
                    SectionHeading(title: L10n.text("Your words"), trailing: String(model.terms.count))
                    if model.terms.isEmpty && model.loaded {
                        Text(L10n.text("No words yet. Add the ones the transcription gets wrong."))
                            .font(.text(13)).foregroundStyle(Color.secondary)
                    }
                    FlowLayout(spacing: 8) {
                        ForEach(model.terms, id: \.self) { term in
                            HStack(spacing: 6) {
                                Text(term).font(.text(13)).foregroundStyle(Color.ink)
                                Button {
                                    model.onRemove(term)
                                } label: {
                                    Image(systemName: "xmark").font(.system(size: 9, weight: .bold))
                                        .foregroundStyle(Color.secondary)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(L10n.text("Remove %@", term))
                            }
                            .padding(.leading, 11).padding(.trailing, 9).frame(height: 30)
                            .background(Capsule().fill(Color.white))
                            .overlay(Capsule(style: .circular).strokeBorder(Color.hairline))
                        }
                    }
                }
                if !model.base.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        SectionHeading(title: L10n.text("From the configuration"), trailing: String(model.base.count))
                        FlowLayout(spacing: 8) {
                            ForEach(model.base, id: \.self) { term in
                                Text(term).font(.text(13)).foregroundStyle(Color.secondary)
                                    .padding(.horizontal, 11).frame(height: 30)
                                    .background(Capsule().fill(Color.chip))
                            }
                        }
                    }
                }
                Text(
                    L10n.text(
                        "The words help whisper on the next meetings you transcribe. Engines without a glossary ignore them."
                    )
                )
                .font(.text(12)).foregroundStyle(Color.secondary)
            }
        }
        .onAppear { if !model.loaded { model.onLoad() } }
    }
}

struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        let height = rows.last.map { $0.y + $0.height } ?? 0
        let width = rows.map { $0.width }.max() ?? 0
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for row in arrange(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: bounds.minY + row.y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
        }
    }

    private struct Row {
        var indices: [Int] = []
        var y: CGFloat = 0
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = [Row()]
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            var row = rows[rows.count - 1]
            if !row.indices.isEmpty && row.width + spacing + size.width > width {
                let y = row.y + row.height + spacing
                rows.append(Row(y: y))
                row = rows[rows.count - 1]
            }
            row.width += (row.indices.isEmpty ? 0 : spacing) + size.width
            row.height = max(row.height, size.height)
            row.indices.append(index)
            rows[rows.count - 1] = row
        }
        return rows.filter { !$0.indices.isEmpty }
    }
}
