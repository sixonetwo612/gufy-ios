import XCTest
@testable import GufyPlayer

// WakeAlarmModel with the fake library, the fake alarm service and a throw-away file:
// nothing here schedules a real alarm, touches the network or writes outside a temp folder.
@MainActor
final class WakeAlarmModelTests: XCTestCase {
    private var file: URL!
    private var scheduler: FakeWakeScheduler!
    private var wake: WakeAlarmModel!

    override func setUp() async throws {
        file = FileManager.default.temporaryDirectory
            .appendingPathComponent("gufy-wake-model-test-\(UUID().uuidString)")
            .appendingPathComponent("alarms.json")
        scheduler = FakeWakeScheduler()
        wake = makeModel()
        // The demo starts with one sample alarm; remove it so each test starts empty.
        for alarm in wake.alarms { wake.delete(alarm.id) }
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: file.deletingLastPathComponent())
    }

    // Builds the model the way the demo does, but with our own alarm service and file.
    private func makeModel() -> WakeAlarmModel {
        let app = AppModel(arguments: ["-FakePlex"])
        let listening = ListeningModel(app: app)
        let player = PlayerModel(app: app, listening: listening)
        let mixes = MixesModel(app: app, listening: listening)
        return WakeAlarmModel(app: app, player: player, mixes: mixes,
                              scheduler: scheduler, store: WakeAlarmStore(file: file))
    }

    private func alarm(hour: Int, minute: Int = 0, on: Bool = true) -> WakeAlarm {
        var a = WakeAlarmRules.newAlarm()
        a.hour = hour
        a.minute = minute
        a.isOn = on
        return a
    }

    private func saved() -> [WakeAlarm] { WakeAlarmStore(file: file).load() }

    func testStartsEmptyAfterClearingTheSample() {
        XCTAssertTrue(wake.alarms.isEmpty)
        XCTAssertTrue(saved().isEmpty)
        XCTAssertNil(wake.nextRing())
    }

    func testSavingANewAlarmSchedulesAndStoresIt() async {
        let a = alarm(hour: 7)
        await wake.save(a)
        XCTAssertEqual(wake.alarms.map { $0.id }, [a.id])
        XCTAssertEqual(scheduler.scheduledIDs(), [a.id])
        XCTAssertEqual(saved().map { $0.id }, [a.id])
        XCTAssertNil(wake.message)
    }

    func testAlarmsAreKeptInTimeOrder() async {
        let late = alarm(hour: 9, minute: 30)
        let early = alarm(hour: 6, minute: 15)
        let middle = alarm(hour: 7, minute: 45)
        await wake.save(late)
        await wake.save(early)
        await wake.save(middle)
        XCTAssertEqual(wake.alarms.map { $0.id }, [early.id, middle.id, late.id])
        XCTAssertEqual(saved().map { $0.id }, [early.id, middle.id, late.id])
    }

    func testEditingAnAlarmReplacesItInsteadOfAddingOne() async {
        var a = alarm(hour: 7)
        await wake.save(a)
        a.hour = 8
        a.minute = 20
        await wake.save(a)
        XCTAssertEqual(wake.alarms.count, 1)
        XCTAssertEqual(wake.alarms[0].hour, 8)
        XCTAssertEqual(wake.alarms[0].minute, 20)
        XCTAssertEqual(scheduler.scheduled[a.id]?.hour, 8)
        XCTAssertEqual(saved().first?.hour, 8)
    }

    func testSavingAnAlarmThatIsOffDoesNotSchedule() async {
        let a = alarm(hour: 7, on: false)
        await wake.save(a)
        XCTAssertEqual(wake.alarms.count, 1)
        XCTAssertFalse(wake.alarms[0].isOn)
        XCTAssertTrue(scheduler.scheduledIDs().isEmpty)
    }

    func testTurningAnAlarmOffAndOnAgain() async {
        let a = alarm(hour: 7)
        await wake.save(a)
        await wake.setOn(a.id, false)
        XCTAssertFalse(wake.alarms[0].isOn)
        XCTAssertTrue(scheduler.scheduledIDs().isEmpty)
        XCTAssertEqual(saved().first?.isOn, false)
        await wake.setOn(a.id, true)
        XCTAssertTrue(wake.alarms[0].isOn)
        XCTAssertEqual(scheduler.scheduledIDs(), [a.id])
        XCTAssertEqual(saved().first?.isOn, true)
    }

    func testDeletingRemovesItEverywhere() async {
        let a = alarm(hour: 7)
        let b = alarm(hour: 8)
        await wake.save(a)
        await wake.save(b)
        wake.delete(a.id)
        XCTAssertEqual(wake.alarms.map { $0.id }, [b.id])
        XCTAssertEqual(scheduler.scheduledIDs(), [b.id])
        XCTAssertEqual(saved().map { $0.id }, [b.id])
    }

    func testAtMostSixAlarms() async {
        for hour in 0..<WakeAlarmRules.maxAlarms { await wake.save(alarm(hour: hour)) }
        XCTAssertEqual(wake.alarms.count, WakeAlarmRules.maxAlarms)
        await wake.save(alarm(hour: 20))
        XCTAssertEqual(wake.alarms.count, WakeAlarmRules.maxAlarms)
        XCTAssertEqual(wake.message, WakeAlarmModel.tooManyText)
    }

    func testEditingStillWorksWhenFull() async {
        var first = alarm(hour: 0)
        await wake.save(first)
        for hour in 1..<WakeAlarmRules.maxAlarms { await wake.save(alarm(hour: hour)) }
        first.minute = 30
        await wake.save(first)
        XCTAssertEqual(wake.alarms.count, WakeAlarmRules.maxAlarms)
        XCTAssertNil(wake.message)
        XCTAssertEqual(wake.alarms.first(where: { $0.id == first.id })?.minute, 30)
    }

    func testDeniedPermissionShowsAMessageAndSavesNothing() async {
        scheduler.state = .denied
        await wake.save(alarm(hour: 7))
        XCTAssertTrue(wake.alarms.isEmpty)
        XCTAssertEqual(wake.message, WakeAlarmModel.deniedText)
        wake.clearMessage()
        XCTAssertNil(wake.message)
    }

    func testNextRingIsTheSoonestAlarmThatIsOn() async {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone.current
        let now = Date()
        let soon = cal.date(byAdding: .minute, value: 90, to: now)!
        let parts = cal.dateComponents([.hour, .minute], from: soon)
        var a = alarm(hour: parts.hour!, minute: parts.minute!)
        a.weekdays = [1, 2, 3, 4, 5, 6, 7]   // every day, so it always has a next ring
        await wake.save(a)
        let next = wake.nextRing(now: now)
        XCTAssertNotNil(next)
        // About 90 minutes away (the seconds are cut off, so allow a minute either way).
        XCTAssertEqual(next!.timeIntervalSince(now), 90 * 60, accuracy: 120)
    }

    func testSyncSchedulesAnOnAlarmTheSystemForgot() async {
        let a = alarm(hour: 7)   // repeats on weekdays
        await wake.save(a)
        scheduler.cancel(id: a.id)   // the system lost it
        wake.syncWithSystem()
        // The re-schedule runs in a small task; give it a moment.
        for _ in 0..<20 where scheduler.scheduledIDs().isEmpty {
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        XCTAssertEqual(scheduler.scheduledIDs(), [a.id])
    }

    func testSyncTurnsOffAOneTimeAlarmThatAlreadyRang() async {
        var a = alarm(hour: 7)
        a.weekdays = []   // rings once
        await wake.save(a)
        scheduler.cancel(id: a.id)   // the system dropped it after it rang
        wake.syncWithSystem()
        XCTAssertFalse(wake.alarms[0].isOn)
        XCTAssertEqual(saved().first?.isOn, false)
    }

    func testAlarmsComeBackAfterARestart() async {
        let a = alarm(hour: 7)
        await wake.save(a)
        let again = makeModel()   // a new model reading the same file
        XCTAssertEqual(again.alarms.map { $0.id }, [a.id])
    }
}
