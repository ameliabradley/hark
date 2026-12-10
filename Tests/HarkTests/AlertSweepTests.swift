import XCTest
@testable import Hark

private struct TestAlert: AlertTiming, Equatable {
    let key: String
    let fireDate: Date
    let occurrence: Date
}

/// `AlertSweep.partition` decides what fires and what is silently dropped.
/// Both halves of that are failure modes worth pinning down.
final class AlertSweepTests: XCTestCase {

    private let now = Date(timeIntervalSince1970: 1_000_000)

    private func alert(_ key: String, fireIn: TimeInterval, startsIn: TimeInterval) -> TestAlert {
        TestAlert(key: key,
                  fireDate: now.addingTimeInterval(fireIn),
                  occurrence: now.addingTimeInterval(startsIn))
    }

    /// The bug this was written for.
    ///
    /// Two meetings at the same time produce two alerts at the same instant.
    /// Firing them one at a time meant the second overlay replaced the first
    /// and a meeting vanished without a trace.
    func testSimultaneousAlertsAllComeBackTogether() {
        let plan = [
            alert("weekly-leads", fireIn: 0, startsIn: 60),
            alert("office-hours", fireIn: 0, startsIn: 60),
        ]
        let result = AlertSweep.partition(plan, fired: [], now: now)

        XCTAssertEqual(result.due.count, 2)
        XCTAssertEqual(Set(result.due.map(\.key)), ["weekly-leads", "office-hours"])
    }

    func testDueAlertsAreSortedBySoonestMeeting() {
        let plan = [
            alert("later", fireIn: 0, startsIn: 600),
            alert("sooner", fireIn: 0, startsIn: 60),
            alert("middle", fireIn: 0, startsIn: 300),
        ]
        let result = AlertSweep.partition(plan, fired: [], now: now)

        XCTAssertEqual(result.due.map(\.key), ["sooner", "middle", "later"])
    }

    func testFutureAlertsAreNotDue() {
        let plan = [alert("upcoming", fireIn: 30, startsIn: 90)]
        let result = AlertSweep.partition(plan, fired: [], now: now)

        XCTAssertTrue(result.due.isEmpty)
        XCTAssertTrue(result.expired.isEmpty)
    }

    func testAlreadyFiredAlertsAreSkipped() {
        let plan = [
            alert("done", fireIn: -10, startsIn: 60),
            alert("pending", fireIn: -10, startsIn: 60),
        ]
        let result = AlertSweep.partition(plan, fired: ["done"], now: now)

        XCTAssertEqual(result.due.map(\.key), ["pending"])
    }

    /// Catch-up: the moment passed, but the meeting hasn't started. Being told
    /// late is useful; being told nothing is not.
    func testOverdueAlertForFutureMeetingStillFires() {
        let plan = [alert("late", fireIn: -240, startsIn: 60)]
        let result = AlertSweep.partition(plan, fired: [], now: now)

        XCTAssertEqual(result.due.map(\.key), ["late"])
        XCTAssertTrue(result.expired.isEmpty)
    }

    /// Past the start time there is nothing useful to say, so it is marked
    /// handled rather than shown.
    func testAlertForStartedMeetingExpiresInsteadOfFiring() {
        let plan = [alert("gone", fireIn: -600, startsIn: -60)]
        let result = AlertSweep.partition(plan, fired: [], now: now)

        XCTAssertTrue(result.due.isEmpty)
        XCTAssertEqual(result.expired.map(\.key), ["gone"])
    }

    func testMeetingStartingExactlyNowExpires() {
        let plan = [alert("boundary", fireIn: -60, startsIn: 0)]
        let result = AlertSweep.partition(plan, fired: [], now: now)

        XCTAssertTrue(result.due.isEmpty)
        XCTAssertEqual(result.expired.map(\.key), ["boundary"])
    }

    func testFireDateExactlyNowIsDue() {
        let plan = [alert("onTheDot", fireIn: 0, startsIn: 60)]
        XCTAssertEqual(AlertSweep.partition(plan, fired: [], now: now).due.map(\.key),
                       ["onTheDot"])
    }

    /// A realistic mixed plan: one overdue, one due, one future, one stale,
    /// one already handled.
    func testMixedPlanPartitionsCorrectly() {
        let plan = [
            alert("overdue", fireIn: -120, startsIn: 30),
            alert("due", fireIn: 0, startsIn: 60),
            alert("future", fireIn: 120, startsIn: 180),
            alert("stale", fireIn: -900, startsIn: -300),
            alert("handled", fireIn: -5, startsIn: 55),
        ]
        let result = AlertSweep.partition(plan, fired: ["handled"], now: now)

        XCTAssertEqual(result.due.map(\.key), ["overdue", "due"])
        XCTAssertEqual(result.expired.map(\.key), ["stale"])
    }

    func testEmptyPlanIsSafe() {
        let result = AlertSweep.partition([TestAlert](), fired: [], now: now)
        XCTAssertTrue(result.due.isEmpty)
        XCTAssertTrue(result.expired.isEmpty)
    }
}
