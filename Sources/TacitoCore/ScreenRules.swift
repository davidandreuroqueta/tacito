import CoreGraphics
import Foundation

public enum ScreenRules {
    public static let fps: Int32 = 5
    public static let maxSide = 1920

    public enum Ending: Equatable, Sendable {
        case empty
        case whole
        case cutShort
    }

    public static func ending(frames: Int, finished: Bool) -> Ending {
        guard frames > 0 else { return .empty }
        return finished ? .whole : .cutShort
    }

    public static func choose(windows: [CGRect], screens: [CGRect]) -> Int? {
        guard !screens.isEmpty else { return nil }
        guard let largest = windows.max(by: { $0.width * $0.height < $1.width * $1.height }) else { return 0 }
        var best = 0
        var bestArea: CGFloat = -1
        for (index, screen) in screens.enumerated() {
            let overlap = screen.intersection(largest)
            let overlapArea = overlap.isNull ? 0 : overlap.width * overlap.height
            if overlapArea > bestArea {
                bestArea = overlapArea
                best = index
            }
        }
        return best
    }

    public static func size(width: Int, height: Int, maxSide: Int = maxSide) -> (width: Int, height: Int) {
        guard width > 0, height > 0 else { return (2, 2) }
        let scale = min(1, Double(maxSide) / Double(max(width, height)))
        func even(_ value: Double) -> Int { max(2, Int(value.rounded()) / 2 * 2) }
        return (even(Double(width) * scale), even(Double(height) * scale))
    }

    public static func bitrate(width: Int, height: Int, fps: Int32 = fps) -> Int {
        let bitsPerSecond = Double(width * height) * Double(fps) * 0.05
        return Int(min(900_000, max(250_000, bitsPerSecond)))
    }
}
