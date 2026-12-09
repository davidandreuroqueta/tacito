import XCTest

@testable import TacitoCore

final class HealthTests: XCTestCase {
    func feed(_ meter: inout RateMeter, real: Double, blockSize: Int = 160, seconds: Double, start: Double = 1000)
        -> RateMeter
        .Verdict?
    {
        var time = start
        while time < start + seconds {
            if let verdict = meter.record(at: time, samples: blockSize) { return verdict }
            time += Double(blockSize) / real
        }
        return nil
    }

    func testTapDeclaring48kDeliveringAt16k() {
        var meter = RateMeter(declared: 48_000)
        XCTAssertEqual(feed(&meter, real: 16_000, seconds: 5), .fix(16_000))
    }

    func testCorrectlyDeclaredRate() {
        var meter = RateMeter(declared: 48_000)
        XCTAssertEqual(feed(&meter, real: 48_000, blockSize: 512, seconds: 5), .correct)
        var driftingMeter = RateMeter(declared: 24_000)
        XCTAssertEqual(feed(&driftingMeter, real: 24_000 * 1.002, seconds: 5), .correct)
    }

    func testDeclaresLessThanArrives() {
        var meter = RateMeter(declared: 16_000)
        XCTAssertEqual(feed(&meter, real: 44_100, blockSize: 441, seconds: 5), .fix(44_100))
    }

    func testOddRateOnlyWarns() {
        var meter = RateMeter(declared: 48_000)
        guard case .suspicious(let measured)? = feed(&meter, real: 30_000, seconds: 5) else { return XCTFail() }
        XCTAssertEqual(measured, 30_000, accuracy: 300)
    }

    func testAGapDoesNotSkewTheMeasurement() {
        var meter = RateMeter(declared: 48_000)
        XCTAssertNil(feed(&meter, real: 48_000, blockSize: 480, seconds: 1, start: 0))
        XCTAssertEqual(feed(&meter, real: 48_000, blockSize: 480, seconds: 5, start: 4), .correct)
    }

    func testDecidesOnlyOnce() {
        var meter = RateMeter(declared: 48_000)
        XCTAssertNotNil(feed(&meter, real: 16_000, seconds: 5))
        XCTAssertNil(meter.record(at: 2000, samples: 160))
        XCTAssertEqual(meter.verdict, .fix(16_000))
    }

    func testFillWatcherDetectsDripping() {
        var watcher = FillWatcher()
        var alarm: Double?
        for step in 0...120 {
            if let proportion = watcher.record(at: Double(step) * 0.1, silence: 0.066) { alarm = proportion }
        }
        XCTAssertNotNil(alarm)
        XCTAssertGreaterThan(alarm!, 0.5)
    }

    func testFillWatcherIgnoresARealGap() {
        var watcher = FillWatcher()
        var alarms = 0
        for step in 0...200 {
            if watcher.record(at: Double(step) * 0.1, silence: step == 50 ? 4 : 0) != nil { alarms += 1 }
        }
        XCTAssertEqual(alarms, 0)
    }

    func testDebouncerStopsTheStorm() {
        var debouncer = Debouncer()
        var notices = 0
        var delays: [Double] = []
        for step in 0..<30 {
            let decision = debouncer.trigger(now: Double(step) * 0.33)
            delays.append(decision.delay)
            if decision.notify { notices += 1 }
        }
        XCTAssertEqual(Array(delays.prefix(3)), [0.3, 0.3, 0.3])
        XCTAssertEqual(delays[3], 1)
        XCTAssertEqual(delays.last, 8)
        XCTAssertEqual(notices, 4)
        XCTAssertEqual(debouncer.trigger(now: 100).delay, 0.3)
    }

    func testRetryDelay() {
        XCTAssertEqual((1...8).map { retryDelay($0) }, [0.5, 1, 2, 4, 8, 16, 30, 30])
        XCTAssertEqual(retryDelay(10, cap: 8), 8)
    }
}
