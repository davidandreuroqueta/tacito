import CoreAudio
import Foundation

enum Clock {
    static func seconds(host: UInt64) -> Double { Double(AudioConvertHostTimeToNanos(host)) / 1e9 }
    static var now: Double { seconds(host: AudioGetCurrentHostTime()) }
}
