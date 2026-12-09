import SwiftUI
import TacitoCore

struct BeforeView: View {
    @ObservedObject var model: PanelModel
    @State private var newGoal = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let timing = model.timing { band(timing) }
                if model.goalsNotice { notice }
                goals
                if let message = model.goalsError {
                    Text(message).font(.text(12.5)).foregroundStyle(Color.pinkText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if model.briefLoading && model.brief == nil { loading }
                if let message = model.briefError, model.brief == nil { errorBrief(message) }
                if let brief = model.brief { BriefSection(model: model, brief: brief) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14).padding(.top, 14).padding(.bottom, 16)
        }
        .background(Color.white)
    }

    private func band(_ timing: EventTiming) -> some View {
        HStack(spacing: 10) {
            (Text("\(timing.minutesRemaining(model.now))").font(.system(size: 22, weight: .semibold)).monospacedDigit()
                + Text(L10n.text(" min")).font(.system(size: 14, weight: .semibold)))
                .foregroundStyle(Color.ink)
            VStack(alignment: .leading, spacing: 1) {
                Text(L10n.text("Time left in the event")).font(.text(12.5, .semibold)).foregroundStyle(Color.ink)
                Text(
                    L10n.text(
                        "%@ to %@", timing.start.formatted(date: .omitted, time: .shortened),
                        timing.end.formatted(date: .omitted, time: .shortened))
                        + (model.now >= timing.noticeMoment ? L10n.text(" · at 2/3") : "")
                )
                .font(.text(12.5)).foregroundStyle(Color.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: Brand.Radius.card, style: .continuous).fill(Color.white))
        .overlay(RoundedRectangle(cornerRadius: Brand.Radius.card, style: .continuous).strokeBorder(Color.border))
    }

    private var notice: some View {
        HStack(alignment: .top, spacing: 9) {
            Circle().fill(Color.pink).frame(width: 7, height: 7).padding(.top, 5)
            VStack(alignment: .leading, spacing: 2) {
                Text(L10n.text("You are 2/3 of the way through")).font(.text(13, .semibold)).foregroundStyle(Color.ink)
                Text(
                    L10n.text("Still to cover: ")
                        + model.goals.filter { !$0.covered && !$0.text.isEmpty }.map(\.text).joined(separator: " · ")
                )
                .font(.text(12.5)).foregroundStyle(Color.pinkText).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            IconButton(symbol: "xmark", help: L10n.text("Dismiss the notice"), action: model.onCloseNotice)
        }
        .padding(.leading, 12).padding(.trailing, 4).padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: Brand.Radius.button, style: .continuous).fill(Color.soft))
    }

    private var goals: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionTitle(title: L10n.text("Today's goal"), meta: L10n.text("editable"))
            VStack(spacing: 0) {
                ForEach(Array(model.goals.enumerated()), id: \.offset) { index, goal in
                    goalRow(index, goal)
                    Rectangle().fill(Color.border).frame(height: 1)
                }
                HStack(alignment: .firstTextBaseline, spacing: 9) {
                    Image(systemName: "plus").font(.system(size: 11, weight: .semibold)).foregroundStyle(
                        Color.secondary
                    )
                    .frame(width: 16)
                    TextField(
                        model.goals.isEmpty
                            ? L10n.text("What do you want out of this meeting?") : L10n.text("Add goal"),
                        text: $newGoal
                    )
                    .textFieldStyle(.plain).font(.text(13.5)).foregroundStyle(Color.ink)
                    .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                    .onSubmit {
                        let text = newGoal.trimmingCharacters(in: .whitespaces)
                        guard !text.isEmpty else { return }
                        model.goals.append(Goal(text: text))
                        newGoal = ""
                        model.onGoalsChanged(model.goals)
                    }
                    .accessibilityLabel(L10n.text("Add goal"))
                }
                .padding(.vertical, 9)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .background(RoundedRectangle(cornerRadius: goalsRadius, style: .continuous).fill(Color.white))
            .overlay(RoundedRectangle(cornerRadius: goalsRadius, style: .continuous).strokeBorder(Color.border))
        }
    }

    private var goalsRadius: CGFloat { model.goals.isEmpty ? Brand.Radius.button : Brand.Radius.card }

    private func goalRow(_ index: Int, _ goal: Goal) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 9) {
            Checkbox(checked: goal.covered, help: L10n.text("Goal covered")) {
                guard model.goals.indices.contains(index) else { return }
                model.goals[index].covered.toggle()
                model.onGoalsChanged(model.goals)
            }
            .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 3 }
            TextField(
                L10n.text("Goal"),
                text: Binding(
                    get: { model.goals.indices.contains(index) ? model.goals[index].text : "" },
                    set: { if model.goals.indices.contains(index) { model.goals[index].text = $0 } })
            )
            .textFieldStyle(.plain).font(.text(13.5))
            .foregroundStyle(goal.covered ? Color.secondary : Color.ink)
            .onSubmit { model.onGoalsChanged(model.goals) }
            if !goal.covered && model.timing.map({ model.now >= $0.noticeMoment }) == true {
                Text(L10n.text("untouched")).font(.text(12, .semibold)).foregroundStyle(Color.pinkText)
            }
        }
        .padding(.vertical, 9)
    }

    private var loading: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 9) {
                Bars(height: 11, width: 2)
                Text(L10n.text("Preparing the brief…")).font(.text(13, .semibold)).foregroundStyle(Color.ink)
            }
            ForEach([0.92, 0.7, 0.5], id: \.self) { fraction in
                GeometryReader { geometry in
                    RoundedRectangle(cornerRadius: 5).fill(Color.muted)
                        .frame(width: geometry.size.width * fraction, height: 10)
                }
                .frame(height: 10).padding(.top, 9)
            }
            Text(L10n.text("Looking up your earlier meetings with these people")).font(.text(12)).foregroundStyle(
                Color.secondary
            ).padding(.top, 10)
        }
    }

    private func errorBrief(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 7) {
            Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 12)).foregroundStyle(Color.brandError)
            Text(L10n.text("No brief: %@", message)).font(.text(12.5)).foregroundStyle(Color.secondary).fixedSize(
                horizontal: false, vertical: true)
        }
    }
}
