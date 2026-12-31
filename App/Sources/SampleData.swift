import Foundation
import HomeWatchCore

/// Invented values for pictures, tests and the guide. Never his real data.
enum SampleData {
    static func make(_ kind: String) -> (report: Report?, events: [Event]) {
        let now = Date()
        let cal = Calendar.current
        func at(daysAgo: Int, _ h: Int, _ m: Int) -> Date {
            cal.date(bySettingHour: h, minute: m, second: 0, of: cal.date(byAdding: .day, value: -daysAgo, to: now)!)!
        }
        var r = Report(at: now.addingTimeInterval(-4 * 60))
        r.machine = "AMS Home"; r.appVersion = "0.1"
        r.bootedAt = now.addingTimeInterval(-12.4 * 86_400)
        r.backupState = "ok"; r.backupAt = min(at(daysAgo: 0, 3, 10), now.addingTimeInterval(-3_600)); r.backupDisk = "Home Backup"
        r.diskFree = 312_000_000_000; r.diskTotal = 1_000_000_000_000
        r.claudeOpen = true; r.obsidianOpen = true; r.samFolderChosen = true; r.samChangedAt = at(daysAgo: 1, 18, 5)
        r.photosState = "ok"; r.photosCount = 48_210; r.photosWeekAgo = 48_174
        r.updateState = "ok"; r.heat = 0
        let events = [
            Event(id: "s1", at: at(daysAgo: 2, 7, 40), part: "silence", level: .alarm, text: "The Mac mini was silent for 5 hours, from 02:14 to 07:40.", push: false),
            Event(id: "s2", at: at(daysAgo: 2, 7, 40), part: "mac", level: .soon, text: "Mac mini: restarted 07:38. A power cut, an update, or you.", push: true),
            Event(id: "s3", at: at(daysAgo: 5, 9, 0), part: "update", level: .soon, text: "Update: macOS 27.2 waits. Waiting.", push: false),
            Event(id: "s4", at: at(daysAgo: 9, 14, 20), part: "sam", level: .alarm, text: "Sam: Obsidian closed. Sam is not running, notes changed yesterday.", push: true),
            Event(id: "s5", at: at(daysAgo: 9, 15, 5), part: "sam", level: .fine, text: "Sam: fine again.", push: false),
            Event(id: "s6", at: at(daysAgo: 16, 3, 0), part: "backup", level: .alarm, text: "Time Machine: 4 days old. Newest 12 Dec 03:10 on Home Backup.", push: true),
            Event(id: "s7", at: at(daysAgo: 15, 3, 30), part: "backup", level: .fine, text: "Time Machine: fine again.", push: false),
        ]
        switch kind {
        case "soon":
            r.updateName = "macOS 27.2"; r.updateSince = now.addingTimeInterval(-3.1 * 86_400)
        case "alarm":
            r.backupAt = now.addingTimeInterval(-4.2 * 86_400); r.obsidianOpen = false
            r.updateName = "macOS 27.2"; r.updateSince = now.addingTimeInterval(-3.1 * 86_400)
        case "silent":
            r.at = now.addingTimeInterval(-5.2 * 3_600)
        case "none":
            return (nil, [])
        case "empty":
            return (r, [])
        default: break
        }
        return (r, events)
    }
}
