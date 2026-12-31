import XCTest
@testable import HomeWatchCore

final class RulesTests: XCTestCase {
    let cal: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Europe/Stockholm")!; return c }()
    func date(_ s: String) -> Date {
        let f = DateFormatter(); f.calendar = cal; f.timeZone = cal.timeZone; f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd HH:mm"
        return f.date(from: s)!
    }
    /// Everything fine on 31 Dec 2026 at 09:37 (invented values).
    func good() -> Report {
        var r = Report(at: date("2026-12-31 09:37"))
        r.machine = "AMS Home"; r.bootedAt = date("2026-12-19 08:00")
        r.backupState = "ok"; r.backupAt = date("2026-12-31 03:10"); r.backupDisk = "Home Backup"
        r.diskFree = 312_000_000_000; r.diskTotal = 1_000_000_000_000
        r.claudeOpen = true; r.obsidianOpen = true; r.samFolderChosen = true; r.samChangedAt = date("2026-12-30 18:00")
        r.photosState = "ok"; r.photosCount = 48_210; r.photosWeekAgo = 48_174
        r.updateState = "ok"; r.heat = 0
        return r
    }
    var now: Date { date("2026-12-31 09:41") }
    func row(_ p: Part, _ r: Report, _ l: Limits = Limits(), at: Date? = nil) -> Row {
        Rules.rows(r, l, now: at ?? now, cal: cal).first { $0.part == p }!
    }

    func testAllWell() {
        let v = Rules.verdict(good(), Limits(), now: now, cal: cal)
        XCTAssertEqual(v.level, .fine); XCTAssertEqual(v.title, "All is well at home")
        XCTAssertEqual(v.detail, "AMS Home reported 4 minutes ago")
        XCTAssertTrue(Rules.rows(good(), Limits(), now: now, cal: cal).allSatisfy { $0.level == .fine })
        XCTAssertEqual(row(.backup, good()).value, "Today 03:10")
        XCTAssertEqual(row(.disk, good()).value, "312 GB free")
        XCTAssertEqual(row(.photos, good()).value, "48 210 items")
        XCTAssertEqual(row(.photos, good()).detail, "Counted only, grew by 36 this week")
        XCTAssertEqual(row(.sam, good()).detail, "Claude and Obsidian open, notes changed yesterday")
        XCTAssertEqual(row(.mac, good()).detail, "Running 12 days without a restart")
    }
    func testNoReport() {
        XCTAssertEqual(Rules.verdict(nil, Limits(), now: now, cal: cal).level, .unknown)
    }
    func testSilence() {
        let late = date("2026-12-31 14:40")
        let v = Rules.verdict(good(), Limits(), now: late, cal: cal)
        XCTAssertTrue(v.silent); XCTAssertEqual(v.level, .alarm); XCTAssertEqual(v.title, "Silent for 5 hours")
        let rows = Rules.rows(good(), Limits(), now: late, cal: cal)
        XCTAssertTrue(rows.allSatisfy { $0.level == .unknown && $0.detail == "Last known, today 09:37" })
        // Exactly at the limit it is not silent yet; his limit of 1 hour makes it silent sooner.
        XCTAssertFalse(Rules.isSilent(good(), Limits(), now: date("2026-12-31 12:37")))
        var one = Limits(); one.silenceHours = 1
        XCTAssertTrue(Rules.isSilent(good(), one, now: date("2026-12-31 10:38")))
        XCTAssertEqual(Rules.silenceAlarmDate(good(), Limits()), date("2026-12-31 12:37"))
        XCTAssertEqual(Rules.silenceAlarmText(good(), Limits(), cal), "No word from the Mac mini since 09:37. Open Home Watch to check.")
    }
    func testBackupLimit() {
        var r = good(); r.backupAt = date("2026-12-27 03:10")
        XCTAssertEqual(row(.backup, r).level, .alarm); XCTAssertEqual(row(.backup, r).value, "4 days old")
        var week = Limits(); week.backupDays = 7
        XCTAssertEqual(row(.backup, r, week).level, .fine); XCTAssertEqual(row(.backup, r, week).value, "27 Dec 03:10")
        r.backupState = "notPermitted"; XCTAssertEqual(row(.backup, r).level, .soon)
        r.backupState = "none"; XCTAssertEqual(row(.backup, r).level, .alarm)
        r.backupState = nil; XCTAssertEqual(row(.backup, r).value, "Can't read")
        XCTAssertEqual(Rules.verdict(r, Limits(), now: now, cal: cal).title, "Look soon: Time Machine")
    }
    func testDisk() {
        var r = good(); r.diskFree = 90_000_000_000
        XCTAssertEqual(row(.disk, r).level, .soon)
        r.diskFree = 40_000_000_000; XCTAssertEqual(row(.disk, r).level, .alarm)
        r.diskTotal = nil; XCTAssertEqual(row(.disk, r).value, "Can't read")
    }
    func testSam() {
        var r = good(); r.claudeOpen = false
        XCTAssertEqual(row(.sam, r).level, .alarm); XCTAssertEqual(row(.sam, r).value, "Claude closed")
        r.obsidianOpen = false; XCTAssertEqual(row(.sam, r).value, "Claude and Obsidian closed")
        r = good(); r.samFolderChosen = false
        XCTAssertEqual(row(.sam, r).level, .soon); XCTAssertEqual(row(.sam, r).value, "Notes not chosen")
        r = good(); r.samChangedAt = nil; XCTAssertEqual(row(.sam, r).value, "Notes not found")
        r = good(); r.samChangedAt = date("2026-10-12 10:00")
        XCTAssertEqual(row(.sam, r).detail, "Claude and Obsidian open, notes changed on 12 Oct")
    }
    func testRestartInternetUpdateHeat() {
        var r = good(); r.bootedAt = date("2026-12-31 02:14")
        XCTAssertEqual(row(.mac, r).level, .soon); XCTAssertEqual(row(.mac, r).value, "Restarted today 02:14")
        r = good(); r.outageFrom = date("2026-12-31 02:14"); r.outageTo = date("2026-12-31 03:40")
        XCTAssertEqual(row(.internet, r).value, "Was away 1 hour"); XCTAssertEqual(row(.internet, r).detail, "Today 02:14 to 03:40")
        XCTAssertEqual(row(.internet, r, at: date("2027-01-02 09:00")).level, .unknown)   // silent by then
        r = good(); r.updateName = "macOS 27.2"; r.updateSince = date("2026-12-28 09:00"); r.updateMore = 1
        XCTAssertEqual(row(.update, r).value, "macOS 27.2 waits"); XCTAssertEqual(row(.update, r).detail, "Since 3 days, and 1 more")
        r = good(); r.heat = 2; XCTAssertEqual(row(.heat, r).level, .soon)
        r.heat = 3; XCTAssertEqual(row(.heat, r).level, .alarm)
        r.heat = nil; XCTAssertEqual(row(.heat, r).value, "Can't read")
        var two = good(); two.heat = 3; two.claudeOpen = false; two.diskFree = 1
        XCTAssertEqual(Rules.verdict(two, Limits(), now: now, cal: cal).title, "Needs you: 3 things")
    }
    func testEvents() {
        let old = good()
        var new = good(); new.at = date("2026-12-31 09:47")
        XCTAssertEqual(Rules.events(old: old, new: new, Limits(), cal: cal), [])
        new.claudeOpen = false; new.updateName = "macOS 27.2"
        var e = Rules.events(old: old, new: new, Limits(), cal: cal)
        XCTAssertEqual(e.map(\.part), ["sam", "update"])
        XCTAssertEqual(e.map(\.push), [true, false])          // an alarm is told at once, "look soon" waits
        XCTAssertEqual(e[0].text, "Sam: Claude closed. Sam is not running, notes changed yesterday.")
        // Back to fine: diary only.
        var back = good(); back.at = date("2026-12-31 09:57")
        e = Rules.events(old: new, new: back, Limits(), cal: cal)
        XCTAssertEqual(e.map(\.text), ["Sam: fine again.", "Update: fine again."]); XCTAssertTrue(e.allSatisfy { !$0.push })
        // The same trouble is not told twice.
        var still = new; still.at = date("2026-12-31 09:57")
        XCTAssertEqual(Rules.events(old: new, new: still, Limits(), cal: cal), [])
        // A long gap is written down when the Mac is back; a restart is told at once.
        var after = good(); after.at = date("2026-12-31 15:00"); after.bootedAt = date("2026-12-31 14:58")
        e = Rules.events(old: old, new: after, Limits(), cal: cal)
        XCTAssertEqual(e.map(\.part), ["silence", "mac"]); XCTAssertEqual(e.map(\.push), [false, true])
        XCTAssertEqual(e[0].text, "The Mac mini was silent for 5 hours, from today 09:37 to 15:00.")
        // The very first report: only what is wrong.
        XCTAssertEqual(Rules.events(old: nil, new: good(), Limits(), cal: cal), [])
    }
    /// The way the Mac at home really works: what was seen goes through the saved file between two looks.
    func testOutboxTellsOnceAndKeepsUndelivered() throws {
        let enc = JSONEncoder(), dec = JSONDecoder(); enc.dateEncodingStrategy = .iso8601; dec.dateDecodingStrategy = .iso8601
        func saved(_ b: Outbox) throws -> Outbox { try dec.decode(Outbox.self, from: enc.encode(b)) }
        var box = Outbox(); box.look(good(), Limits(), morning: false, cal: cal)
        XCTAssertEqual(box.pending, [])
        // Offline: nothing is told yet, then one line when it is over, not one at every look.
        var r = good(); r.at += 300; r.online = false
        box = try saved(box); box.look(r, Limits(), morning: false, cal: cal); XCTAssertEqual(box.pending.count, 0)
        r.online = true; r.outageFrom = r.at.addingTimeInterval(0.37); r.outageTo = r.at.addingTimeInterval(900.73)
        for _ in 0..<5 { r.at += 300; box = try saved(box); box.look(r, Limits(), morning: false, cal: cal) }
        XCTAssertEqual(box.pending.map(\.part), ["internet"])
        // Trouble that came and went while iCloud was away is kept, with the same id through a retry.
        r.at += 300; r.claudeOpen = false; box.look(r, Limits(), morning: false, cal: cal)
        r.at += 300; r.claudeOpen = true; box.look(r, Limits(), morning: false, cal: cal)
        XCTAssertEqual(box.pending.map(\.part), ["internet", "sam", "sam"])
        XCTAssertEqual(try saved(box).pending.map(\.id), box.pending.map(\.id))
        XCTAssertEqual(box.pending.map(\.push), [true, false, false], "an alarm already over does not ring late")
        box.delivered(Set(box.pending.prefix(2).map(\.id))); XCTAssertEqual(box.pending.map(\.level), [.fine])
        // An old "Good morning" is dropped.
        box = Outbox(); box.look(good(), Limits(), morning: true, cal: cal); XCTAssertEqual(box.pending.count, 1)
        r = good(); r.at += 4 * 3_600; box.look(r, Limits(), morning: false, cal: cal)
        XCTAssertFalse(box.pending.contains { $0.part == "morning" })
    }
    func testNeverGreenWhenNotKnownOrWrong() {
        XCTAssertEqual(Rules.verdict(good(), Limits(), now: now, reachable: false, cal: cal).level, .unknown)
        XCTAssertTrue(Rules.rows(good(), Limits(), now: now, reachable: false, cal: cal).allSatisfy { $0.level == .unknown })
        var r = good(); r.online = false; XCTAssertEqual(row(.internet, r).level, .alarm)
        r = good(); r.photosCount = 0; XCTAssertEqual(row(.photos, r).level, .soon)
        r.photosCount = 40_000; XCTAssertEqual(row(.photos, r).level, .soon)
        r = good(); r.opensAtLogin = false; XCTAssertEqual(row(.mac, r).level, .soon)
        XCTAssertEqual(Rules.morningLine(r, Limits(), cal: cal), "Good morning. Look soon: Mac mini won't report after a restart.")
        r = good(); r.builtAt = date("2026-10-01 09:00"); XCTAssertEqual(row(.mac, r).level, .soon)
        // iCloud's time counts, not a home clock that runs two hours ahead.
        r = good(); r.at = date("2026-12-31 11:37"); r.receivedAt = date("2026-12-31 09:37")
        XCTAssertTrue(Rules.isSilent(r, Limits(), now: date("2026-12-31 12:40")))
    }
    func testDiskMarginAndSecondApp() {
        XCTAssertEqual(Rules.diskLevel(share: 0.049, before: .soon), .alarm)
        XCTAssertEqual(Rules.diskLevel(share: 0.052, before: .alarm), .alarm)
        XCTAssertEqual(Rules.diskLevel(share: 0.061, before: .alarm), .soon)
        XCTAssertEqual(Rules.diskLevel(share: 0.105, before: .soon), .soon)
        XCTAssertEqual(Rules.diskLevel(share: 0.105, before: .fine), .fine)
        var one = good(); one.claudeOpen = false
        var two = one; two.at += 300; two.obsidianOpen = false
        XCTAssertEqual(Rules.events(old: one, new: two, Limits(), cal: cal).map(\.push), [true])
    }
    func testMorning() {
        XCTAssertEqual(Rules.morningLine(good(), Limits(), cal: cal), "Good morning. All is well at home: backup today 03:10, Sam running, 312 GB free.")
        var r = good(); r.updateName = "macOS 27.2"
        XCTAssertEqual(Rules.morningLine(r, Limits(), cal: cal), "Good morning. Look soon: Update macOS 27.2 waits.")
        r.obsidianOpen = false
        XCTAssertEqual(Rules.morningLine(r, Limits(), cal: cal), "Good morning. Home needs you: Sam Obsidian closed; Update macOS 27.2 waits.")
        let l = Limits()
        XCTAssertFalse(Rules.morningDue(l, now: date("2026-12-31 07:59"), lastSent: nil, cal: cal))
        XCTAssertTrue(Rules.morningDue(l, now: date("2026-12-31 08:00"), lastSent: date("2026-12-30 08:00"), cal: cal))
        XCTAssertFalse(Rules.morningDue(l, now: date("2026-12-31 11:00"), lastSent: date("2026-12-31 08:00"), cal: cal))
        var off = l; off.morningOn = false
        XCTAssertFalse(Rules.morningDue(off, now: date("2026-12-31 09:00"), lastSent: nil, cal: cal))
    }
    func testOldAndNewFilesStillRead() throws {
        // A report from a later version (unknown keys) and one with almost nothing in it must both read.
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
        let r = try dec.decode(Report.self, from: Data(#"{"at":"2026-12-31T08:37:00Z","future":{"x":1},"heat":1}"#.utf8))
        XCTAssertEqual(r.heat, 1); XCTAssertNil(r.backupState)
        XCTAssertEqual(Rules.rows(r, Limits(), now: r.at, cal: cal).count, 8)
        let l = try JSONDecoder().decode(Limits.self, from: Data(#"{"silenceHours":5,"backupDays":"x","morningMinutes":9999}"#.utf8))
        XCTAssertEqual(l.silenceHours, 3); XCTAssertEqual(l.backupDays, 3); XCTAssertEqual(l.morningMinutes, 1439)
        // A clock that is ahead never shows a negative age.
        XCTAssertEqual(Rules.ago(date("2026-12-31 10:00"), now: date("2026-12-31 09:00")), "just now")
        XCTAssertEqual(Rules.grouped(1_234_567), "1 234 567")
    }
}
