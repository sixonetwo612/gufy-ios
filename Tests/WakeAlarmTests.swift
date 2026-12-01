import XCTest
@testable import GufyPlayer

// The wake-up alarm helpers: texts, next ring time, clip maths and the saved list.
final class WakeAlarmTests: XCTestCase {
    private var cal: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }

    // A UTC date; 2026-12-01 is a Tuesday.
    private func date(_ y: Int, _ mo: Int, _ d: Int, _ h: Int = 0, _ mi: Int = 0, _ s: Int = 0) -> Date {
        cal.date(from: DateComponents(year: y, month: mo, day: d, hour: h, minute: mi, second: s))!
    }

    private func alarm(hour: Int, minute: Int, weekdays: [Int], isOn: Bool = true) -> WakeAlarm {
        var a = WakeAlarmRules.newAlarm()
        a.hour = hour
        a.minute = minute
        a.weekdays = weekdays
        a.isOn = isOn
        return a
    }

    // MARK: texts

    func testRepeatText() {
        XCTAssertEqual(WakeAlarmText.repeatText([]), "Once")
        XCTAssertEqual(WakeAlarmText.repeatText([1, 2, 3, 4, 5, 6, 7]), "Every day")
        XCTAssertEqual(WakeAlarmText.repeatText([2, 3, 4, 5, 6]), "Weekdays")
        XCTAssertEqual(WakeAlarmText.repeatText([1, 7]), "Weekends")
        XCTAssertEqual(WakeAlarmText.repeatText([2, 4, 6]), "Mon, Wed, Fri")
        XCTAssertEqual(WakeAlarmText.repeatText([1, 2]), "Mon, Sun")
        XCTAssertEqual(WakeAlarmText.repeatText([7, 3, 3]), "Tue, Sat")
    }

    func testDayLetter() {
        XCTAssertEqual(WakeAlarmText.dayLetter(2), "M")
        XCTAssertEqual(WakeAlarmText.dayLetter(3), "T")
        XCTAssertEqual(WakeAlarmText.dayLetter(4), "W")
        XCTAssertEqual(WakeAlarmText.dayLetter(5), "T")
        XCTAssertEqual(WakeAlarmText.dayLetter(6), "F")
        XCTAssertEqual(WakeAlarmText.dayLetter(7), "S")
        XCTAssertEqual(WakeAlarmText.dayLetter(1), "S")
        XCTAssertEqual(WakeAlarmText.dayLetter(0), "")
        XCTAssertEqual(WakeAlarmText.dayLetter(8), "")
    }

    func testUntilText() {
        let now = date(2026, 12, 1, 6, 0, 0)
        func text(_ seconds: Double) -> String {
            WakeAlarmText.untilText(from: now, to: now.addingTimeInterval(seconds))
        }
        XCTAssertEqual(text(30), "Rings in 1 min")
        XCTAssertEqual(text(45 * 60), "Rings in 45 min")
        XCTAssertEqual(text(7 * 3600), "Rings in 7 h")
        XCTAssertEqual(text(7 * 3600 + 4 * 60 + 10), "Rings in 7 h 5 min")
        XCTAssertEqual(text(23 * 3600 + 59 * 60 + 30), "Rings in 24 h")
        XCTAssertEqual(text(24 * 3600), "Rings in 1 day")
        XCTAssertEqual(text(3 * 86400 + 5 * 3600), "Rings in 3 days")
        XCTAssertEqual(text(0), "Rings now")
        XCTAssertEqual(text(-60), "Rings now")
    }

    // MARK: next ring

    func testNextRingOnceLaterToday() {
        let now = date(2026, 12, 1, 6, 0)
        XCTAssertEqual(WakeAlarmMath.nextRing(after: now, hour: 7, minute: 0, weekdays: [], calendar: cal),
                       date(2026, 12, 1, 7, 0))
    }

    func testNextRingSameMinuteCountsAsPassed() {
        let now = date(2026, 12, 1, 6, 0)
        XCTAssertEqual(WakeAlarmMath.nextRing(after: now, hour: 6, minute: 0, weekdays: [], calendar: cal),
                       date(2026, 12, 2, 6, 0))
    }

    func testNextRingNextMonday() {
        let now = date(2026, 12, 1, 6, 0)
        XCTAssertEqual(WakeAlarmMath.nextRing(after: now, hour: 7, minute: 0, weekdays: [2], calendar: cal),
                       date(2026, 12, 7, 7, 0))
    }

    func testNextRingTuesdayAlreadyPassed() {
        let now = date(2026, 12, 1, 6, 0)
        XCTAssertEqual(WakeAlarmMath.nextRing(after: now, hour: 5, minute: 0, weekdays: [3], calendar: cal),
                       date(2026, 12, 8, 5, 0))
    }

    func testNextRingTodayAmongTwoWeekdays() {
        let now = date(2026, 12, 1, 6, 0)
        XCTAssertEqual(WakeAlarmMath.nextRing(after: now, hour: 23, minute: 30, weekdays: [3, 4], calendar: cal),
                       date(2026, 12, 1, 23, 30))
    }

    func testNextRingOfAlarmsPicksSoonestAndSkipsOff() {
        let now = date(2026, 12, 1, 6, 0)
        let later = alarm(hour: 9, minute: 0, weekdays: [])
        let sooner = alarm(hour: 7, minute: 0, weekdays: [])
        let off = alarm(hour: 6, minute: 30, weekdays: [], isOn: false)
        XCTAssertEqual(WakeAlarmMath.nextRing(of: [later, off, sooner], after: now, calendar: cal),
                       date(2026, 12, 1, 7, 0))
    }

    func testNextRingOfAlarmsNilWhenNoneOn() {
        let now = date(2026, 12, 1, 6, 0)
        XCTAssertNil(WakeAlarmMath.nextRing(of: [], after: now, calendar: cal))
        XCTAssertNil(WakeAlarmMath.nextRing(of: [alarm(hour: 7, minute: 0, weekdays: [], isOn: false)],
                                            after: now, calendar: cal))
    }

    // MARK: clip maths

    func testClipStart() {
        XCTAssertEqual(WakeAlarmMath.clipStart(durationSeconds: 200), 30, accuracy: 0.0001)
        XCTAssertEqual(WakeAlarmMath.clipStart(durationSeconds: 90), 30, accuracy: 0.0001)
        XCTAssertEqual(WakeAlarmMath.clipStart(durationSeconds: 89), 10, accuracy: 0.0001)
        XCTAssertEqual(WakeAlarmMath.clipStart(durationSeconds: 40), 10, accuracy: 0.0001)
        XCTAssertEqual(WakeAlarmMath.clipStart(durationSeconds: 39), 0, accuracy: 0.0001)
        XCTAssertEqual(WakeAlarmMath.clipStart(durationSeconds: 0), 0, accuracy: 0.0001)
    }

    func testClipLength() {
        XCTAssertEqual(WakeAlarmMath.clipLength(durationSeconds: 200, start: 30), 28, accuracy: 0.0001)
        XCTAssertEqual(WakeAlarmMath.clipLength(durationSeconds: 45, start: 10), 28, accuracy: 0.0001)
        XCTAssertEqual(WakeAlarmMath.clipLength(durationSeconds: 20, start: 0), 20, accuracy: 0.0001)
        XCTAssertEqual(WakeAlarmMath.clipLength(durationSeconds: 0, start: 0), 28, accuracy: 0.0001)
        XCTAssertEqual(WakeAlarmMath.clipLength(durationSeconds: 10, start: 30), 0, accuracy: 0.0001)
    }

    func testFadeGain() {
        XCTAssertEqual(WakeAlarmMath.fadeGain(at: 0, length: 28), 0.2, accuracy: 0.0001)
        XCTAssertEqual(WakeAlarmMath.fadeGain(at: 2, length: 28), 0.6, accuracy: 0.0001)
        XCTAssertEqual(WakeAlarmMath.fadeGain(at: 4, length: 28), 1.0, accuracy: 0.0001)
        XCTAssertEqual(WakeAlarmMath.fadeGain(at: 10, length: 28), 1.0, accuracy: 0.0001)
        XCTAssertEqual(WakeAlarmMath.fadeGain(at: 27.25, length: 28), 0.5, accuracy: 0.0001)
        XCTAssertEqual(WakeAlarmMath.fadeGain(at: 28, length: 28), 0.0, accuracy: 0.0001)
        XCTAssertEqual(WakeAlarmMath.fadeGain(at: 1.5, length: 3), 0.5, accuracy: 0.0001)
        // Outside the clip the time is clamped.
        XCTAssertEqual(WakeAlarmMath.fadeGain(at: -5, length: 28), 0.2, accuracy: 0.0001)
        XCTAssertEqual(WakeAlarmMath.fadeGain(at: 99, length: 28), 0.0, accuracy: 0.0001)
    }

    // MARK: store

    private func tempFile() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("wake-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("wake-alarms.json")
    }

    func testStoreRoundTrip() {
        let store = WakeAlarmStore(file: tempFile())
        var a = WakeAlarmRules.newAlarm()
        a.source = .playlist(id: "42")
        a.soundFile = WakeAlarmRules.soundFileName(for: a.id)
        let b = alarm(hour: 6, minute: 15, weekdays: [1, 7])
        store.save([a, b])
        XCTAssertEqual(store.load(), [a, b])
    }

    func testStoreMissingFileGivesEmptyList() {
        XCTAssertEqual(WakeAlarmStore(file: tempFile()).load(), [])
    }

    func testStoreBadJSONGivesEmptyList() throws {
        let file = tempFile()
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: file)
        XCTAssertEqual(WakeAlarmStore(file: file).load(), [])
    }
}
