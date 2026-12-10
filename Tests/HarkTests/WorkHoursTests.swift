import XCTest
@testable import Hark

/// The work-hours filter is the highest-risk rule in the app: when it is wrong
/// it suppresses alerts silently, which is the one failure mode Hark exists to
/// prevent. These tests pin its behaviour, especially around time zones.
final class WorkHoursTests: XCTestCase {

    private func calendar(_ zone: String) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: zone)!
        return calendar
    }

    /// Thursday 2026-12-10 at the given local time in the given zone.
    private func date(hour: Int, minute: Int = 0, zone: String) -> Date {
        calendar(zone).date(from: DateComponents(
            year: 2026, month: 12, day: 10, hour: hour, minute: minute
        ))!
    }

    private let nineToFive = RuleSet(
        workHoursEnabled: true,
        workHoursStartMinute: 9 * 60,
        workHoursEndMinute: 17 * 60,
        workHoursDays: [2, 3, 4, 5, 6] // Mon–Fri
    )

    /// Regression test for the whole reason this app exists.
    ///
    /// A noon meeting in Chicago is 18:00 UTC. If the work-hours window is
    /// ever compared against UTC rather than local wall-clock time, this
    /// afternoon meeting falls outside 9–17 and is silently suppressed.
    func testNoonInChicagoIsInsideNineToFive() {
        let noon = date(hour: 12, zone: "America/Chicago")
        XCTAssertTrue(RulesEngine.isWithinWorkHours(
            noon, rules: nineToFive, calendar: calendar("America/Chicago")))
    }

    func testLateAfternoonInChicagoIsStillInside() {
        let afternoon = date(hour: 16, minute: 30, zone: "America/Chicago")
        XCTAssertTrue(RulesEngine.isWithinWorkHours(
            afternoon, rules: nineToFive, calendar: calendar("America/Chicago")))
    }

    /// The same instant is inside the window in one zone and outside in another.
    func testSameInstantEvaluatesPerZone() {
        let instant = date(hour: 12, zone: "America/Chicago") // 18:00 UTC
        XCTAssertTrue(RulesEngine.isWithinWorkHours(
            instant, rules: nineToFive, calendar: calendar("America/Chicago")))
        XCTAssertFalse(RulesEngine.isWithinWorkHours(
            instant, rules: nineToFive, calendar: calendar("Europe/Berlin")))
    }

    func testBeforeStartIsOutside() {
        let early = date(hour: 8, minute: 59, zone: "America/Chicago")
        XCTAssertFalse(RulesEngine.isWithinWorkHours(
            early, rules: nineToFive, calendar: calendar("America/Chicago")))
    }

    func testEndIsExclusive() {
        let onTheHour = date(hour: 17, zone: "America/Chicago")
        XCTAssertFalse(RulesEngine.isWithinWorkHours(
            onTheHour, rules: nineToFive, calendar: calendar("America/Chicago")))
    }

    func testWeekendIsOutside() {
        let cal = calendar("America/Chicago")
        // 2026-12-12 is a Saturday.
        let saturday = cal.date(from: DateComponents(
            year: 2026, month: 12, day: 12, hour: 12))!
        XCTAssertFalse(RulesEngine.isWithinWorkHours(
            saturday, rules: nineToFive, calendar: cal))
    }

    func testWindowWrappingMidnightIncludesLateNight() {
        let nightShift = RuleSet(
            workHoursEnabled: true,
            workHoursStartMinute: 22 * 60,
            workHoursEndMinute: 6 * 60,
            workHoursDays: [1, 2, 3, 4, 5, 6, 7]
        )
        let cal = calendar("America/Chicago")
        XCTAssertTrue(RulesEngine.isWithinWorkHours(
            date(hour: 23, zone: "America/Chicago"), rules: nightShift, calendar: cal))
        XCTAssertTrue(RulesEngine.isWithinWorkHours(
            date(hour: 2, zone: "America/Chicago"), rules: nightShift, calendar: cal))
        XCTAssertFalse(RulesEngine.isWithinWorkHours(
            date(hour: 14, zone: "America/Chicago"), rules: nightShift, calendar: cal))
    }

    /// The shipped default must not suppress anything.
    func testDefaultRuleSetDoesNotEnableWorkHours() {
        XCTAssertFalse(RuleSet().workHoursEnabled)
    }
}
