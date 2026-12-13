import CoreGraphics
import XCTest
@testable import Gesture

final class MouseWheelTests: XCTestCase {
    func testCaptureKeepsPreferencesAndSuppressesRightDragGestures() {
        XCTAssertTrue(usesMouseWheelPreferences(captureActive: true, tracking: false))
        XCTAssertTrue(usesMouseWheelPreferences(captureActive: true, tracking: true))
        XCTAssertTrue(usesMouseWheelPreferences(captureActive: false, tracking: false))
        XCTAssertFalse(usesMouseWheelPreferences(captureActive: false, tracking: true))
    }

    private func wheel() throws -> CGEvent {
        let event = try XCTUnwrap(CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 2,
                                          wheel1: 2, wheel2: 3, wheel3: 0))
        event.setIntegerValueField(.scrollWheelEventPointDeltaAxis1, value: 20)
        return event
    }

    func testMouseDirectionAndSpeed() throws {
        let event = try wheel()
        let fixed = event.getIntegerValueField(.scrollWheelEventFixedPtDeltaAxis1)
        applyMouseWheelPreferences(event, reverse: true, speed: 1)
        XCTAssertEqual(event.getIntegerValueField(.scrollWheelEventDeltaAxis1), -2)
        XCTAssertEqual(event.getIntegerValueField(.scrollWheelEventPointDeltaAxis1), -20)
        XCTAssertEqual(event.getIntegerValueField(.scrollWheelEventFixedPtDeltaAxis1), -fixed)
        XCTAssertEqual(event.getIntegerValueField(.scrollWheelEventDeltaAxis2), 3)
        applyMouseWheelPreferences(event, reverse: false, speed: 1.5)
        XCTAssertEqual(event.getIntegerValueField(.scrollWheelEventDeltaAxis1), -3)
    }

    func testContinuousAndAutomaticScrollAreUnchanged() throws {
        for (field, value): (CGEventField, Int64) in [(.scrollWheelEventIsContinuous, 1),
                                                      (.eventSourceUserData, 0x5441434B)] {
            let event = try wheel()
            event.setIntegerValueField(field, value: value)
            applyMouseWheelPreferences(event, reverse: true, speed: 2)
            XCTAssertEqual(event.getIntegerValueField(.scrollWheelEventDeltaAxis1), 2)
            XCTAssertEqual(event.getIntegerValueField(.scrollWheelEventPointDeltaAxis1), 20)
        }
    }
}
