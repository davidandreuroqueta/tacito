import XCTest

@testable import TacitoCore

final class TabsTests: XCTestCase {
    func testOnlyTabsWithContentAreShown() {
        XCTAssertEqual(Tabs.visible(recording: false, hasAnswers: false, hasSummary: false), [.notes])
        XCTAssertEqual(Tabs.visible(recording: true, hasAnswers: false, hasSummary: false), [.notes, .live])
        XCTAssertEqual(Tabs.visible(recording: false, hasAnswers: true, hasSummary: false), [.notes, .live])
        XCTAssertEqual(Tabs.visible(recording: false, hasAnswers: true, hasSummary: true), [.notes, .live, .after])
        XCTAssertEqual(Tabs.visible(recording: false, hasAnswers: false, hasSummary: true), [.notes, .after])
    }

    func testInitialAndCorrection() {
        XCTAssertEqual(Tabs.initial(recording: true, hasSummary: true), .notes)
        XCTAssertEqual(Tabs.initial(recording: false, hasSummary: true), .after)
        XCTAssertEqual(Tabs.initial(recording: false, hasSummary: false), .notes)
        XCTAssertEqual(Tabs.correct(.live, visible: [.notes]), .notes)
        XCTAssertEqual(Tabs.correct(.live, visible: [.notes, .live]), .live)
    }
}
