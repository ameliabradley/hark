import XCTest
@testable import Hark

@MainActor
final class AlertStageTests: XCTestCase {
    private var suiteName = ""
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        suiteName = "hark.tests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        super.tearDown()
    }

    /// The shipped default is deliberately a single interruption.
    func testDefaultIsOneFullScreenStageAtOneMinute() {
        let prefs = Preferences(defaults: defaults)
        let stages = prefs.alertStages

        XCTAssertEqual(stages.count, 1)
        XCTAssertEqual(stages.first?.leadSeconds, 60)
        XCTAssertEqual(stages.first?.style, .fullScreen)
    }

    func testDefaultProducesExactlyOneInterruptingStage() {
        let prefs = Preferences(defaults: defaults)
        XCTAssertEqual(prefs.alertStages.filter(\.style.isInterrupting).count, 1)
    }

    /// Older flat lead lists keep their timings, but only the nearest
    /// one is allowed to take over the screen.
    func testMigrationFromLeadListMakesOnlyNearestFullScreen() {
        defaults.set([1800, 300, 60], forKey: Preferences.Key.leadTimesSeconds)
        let prefs = Preferences(defaults: defaults)
        let stages = prefs.alertStages

        XCTAssertEqual(stages.map(\.leadSeconds), [1800, 300, 60])
        XCTAssertEqual(stages.map(\.style), [.notification, .notification, .fullScreen])
    }

    func testMigrationOfSingleLeadIsFullScreen() {
        defaults.set([120], forKey: Preferences.Key.leadTimesSeconds)
        let prefs = Preferences(defaults: defaults)

        XCTAssertEqual(prefs.alertStages.map(\.leadSeconds), [120])
        XCTAssertEqual(prefs.alertStages.first?.style, .fullScreen)
    }

    func testStagesSortEarliestWarningFirst() {
        let prefs = Preferences(defaults: defaults)
        prefs.alertStages = [
            AlertStage(leadSeconds: 60, style: .fullScreen),
            AlertStage(leadSeconds: 900, style: .menuBar),
            AlertStage(leadSeconds: 300, style: .notification),
        ]
        XCTAssertEqual(prefs.alertStages.map(\.leadSeconds), [900, 300, 60])
    }

    /// The scheduler de-duplicates fired alerts by lead time, so two stages
    /// at the same offset would silently collide.
    func testDuplicateLeadTimesAreCollapsed() {
        let prefs = Preferences(defaults: defaults)
        prefs.alertStages = [
            AlertStage(leadSeconds: 300, style: .notification),
            AlertStage(leadSeconds: 300, style: .fullScreen),
            AlertStage(leadSeconds: 60, style: .fullScreen),
        ]
        XCTAssertEqual(prefs.alertStages.map(\.leadSeconds), [300, 60])
    }

    func testNonPositiveLeadsAreRejected() {
        let prefs = Preferences(defaults: defaults)
        prefs.alertStages = [
            AlertStage(leadSeconds: 0, style: .fullScreen),
            AlertStage(leadSeconds: -60, style: .notification),
            AlertStage(leadSeconds: 60, style: .fullScreen),
        ]
        XCTAssertEqual(prefs.alertStages.map(\.leadSeconds), [60])
    }

    func testAddStagePicksAnUnusedLead() {
        let prefs = Preferences(defaults: defaults)
        let before = Set(prefs.alertStages.map(\.leadSeconds))
        prefs.addStage()
        let after = prefs.alertStages.map(\.leadSeconds)

        XCTAssertEqual(after.count, before.count + 1)
        XCTAssertEqual(Set(after).count, after.count, "leads must stay unique")
    }

    /// Adding to an existing config shouldn't quietly add another takeover.
    func testAddedStageDefaultsToNotification() {
        let prefs = Preferences(defaults: defaults)
        prefs.addStage()
        let added = prefs.alertStages.first { $0.leadSeconds != 60 }
        XCTAssertEqual(added?.style, .notification)
    }

    func testRemoveStage() {
        let prefs = Preferences(defaults: defaults)
        prefs.addStage()
        let target = prefs.alertStages[0]
        prefs.removeStage(target.id)

        XCTAssertFalse(prefs.alertStages.contains { $0.id == target.id })
    }

    func testUpdateStageChangesStyleOnly() {
        let prefs = Preferences(defaults: defaults)
        let original = prefs.alertStages[0]
        prefs.updateStage(original.id, style: .menuBar)

        let updated = prefs.alertStages.first { $0.id == original.id }
        XCTAssertEqual(updated?.style, .menuBar)
        XCTAssertEqual(updated?.leadSeconds, original.leadSeconds)
    }

    func testExplicitStagesSurviveARoundTrip() {
        let written = [
            AlertStage(leadSeconds: 600, style: .menuBar),
            AlertStage(leadSeconds: 60, style: .fullScreen),
        ]
        let prefs = Preferences(defaults: defaults)
        prefs.alertStages = written

        // A fresh instance reads the same persisted value, not the migration.
        let reloaded = Preferences(defaults: defaults)
        XCTAssertEqual(reloaded.alertStages.map(\.leadSeconds), [600, 60])
        XCTAssertEqual(reloaded.alertStages.map(\.style), [.menuBar, .fullScreen])
    }

    /// Regression: migrated stages are rebuilt on every read, so their
    /// identity has to survive that. When it didn't, updateStage and
    /// removeStage silently no-opped on a fresh install.
    func testMigratedStageIdentityIsStableAcrossReads() {
        let prefs = Preferences(defaults: defaults)
        XCTAssertEqual(prefs.alertStages.map(\.id), prefs.alertStages.map(\.id))
    }

    func testRemoveStageWorksOnAMigratedConfiguration() {
        defaults.set([600, 60], forKey: Preferences.Key.leadTimesSeconds)
        let prefs = Preferences(defaults: defaults)
        let target = prefs.alertStages[0]
        prefs.removeStage(target.id)
        XCTAssertEqual(prefs.alertStages.map(\.leadSeconds), [60])
    }
}
