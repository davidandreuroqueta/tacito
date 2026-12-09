import SwiftUI

struct Bars: View {
    var color: Color = .pink
    var height: CGFloat = 14
    var width: CGFloat = 3
    var animate = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let heights: [CGFloat] = [0.57, 1.0, 0.36]
    private static let phaseOffsets: [Double] = [0.2, 0.55, 0.9]

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !animate || reduceMotion)) { timeline in
            let seconds = timeline.date.timeIntervalSinceReferenceDate
            HStack(alignment: .center, spacing: width * 0.85) {
                ForEach(0..<3, id: \.self) { index in
                    let phase = (seconds + Bars.phaseOffsets[index]) / 1.15 * 2 * .pi
                    let scale = (animate && !reduceMotion) ? 0.9 + 0.3 * sin(phase) : 1
                    Capsule().fill(color)
                        .frame(width: width, height: height * Bars.heights[index])
                        .scaleEffect(x: 1, y: scale)
                }
            }
            .frame(height: height)
        }
        .accessibilityHidden(true)
    }
}
