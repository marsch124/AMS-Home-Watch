import Foundation

public enum Rules {
    /// The Mac at home looks every 5 minutes and reports at least every 10.
    public static let lookEvery: TimeInterval = 300
    public static let reportEvery: TimeInterval = 600
    public static let diaryDays = 30

    // MARK: Words

    public static func grouped(_ n: Int) -> String {
        let s = String(abs(n)); var out = ""
        for (i, ch) in s.reversed().enumerated() { if i > 0 && i % 3 == 0 { out.append(" ") }; out.append(ch) }
        return (n < 0 ? "-" : "") + String(out.reversed())
    }
    public static func gb(_ bytes: Int64) -> String { grouped(Int((Double(bytes) / 1_000_000_000).rounded())) + " GB" }

    public static func clock(_ d: Date, _ cal: Calendar) -> String {
        let c = cal.dateComponents([.hour, .minute], from: d)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }
    static let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
    public static func dayName(_ d: Date, now: Date, _ cal: Calendar) -> String {
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: d), to: cal.startOfDay(for: now)).day ?? 0
        if days == 0 { return "Today" }
        if days == 1 { return "Yesterday" }
        let c = cal.dateComponents([.day, .month, .year], from: d)
        let sameYear = c.year == cal.component(.year, from: now)
        return "\(c.day ?? 0) \(months[max(0, min(11, (c.month ?? 1) - 1))])" + (sameYear ? "" : " \(c.year ?? 0)")
    }
    public static func when(_ d: Date, now: Date, _ cal: Calendar) -> String { dayName(d, now: now, cal) + " " + clock(d, cal) }
    /// "today 03:10" inside a sentence.
    static func whenLower(_ d: Date, now: Date, _ cal: Calendar) -> String {
        let s = when(d, now: now, cal)
        return s.hasPrefix("Today") || s.hasPrefix("Yesterday") ? s.prefix(1).lowercased() + s.dropFirst() : s
    }

    /// "today", "yesterday", "on 28 Dec".
    static func dayLower(_ d: Date, now: Date, _ cal: Calendar) -> String {
        let s = dayName(d, now: now, cal)
        return s == "Today" || s == "Yesterday" ? s.lowercased() : "on " + s
    }

    /// "4 minutes ago", "2 hours ago", "3 days ago". A clock that is ahead never gives a negative age.
    public static func ago(_ d: Date, now: Date) -> String {
        let s = max(0, now.timeIntervalSince(d))
        if s < 90 { return "just now" }
        if s < 3_600 { return "\(Int(s / 60)) minutes ago" }
        if s < 2 * 3_600 { return "1 hour ago" }
        if s < 48 * 3_600 { return "\(Int(s / 3_600)) hours ago" }
        return "\(Int(s / 86_400)) days ago"
    }
    static func span(_ s: TimeInterval) -> String {
        let s = max(0, s)
        if s < 120 { return "1 minute" }
        if s < 3_600 { return "\(Int(s / 60)) minutes" }
        if s < 2 * 3_600 { return "1 hour" }
        if s < 48 * 3_600 { return "\(Int(s / 3_600)) hours" }
        return "\(Int(s / 86_400)) days"
    }
    static func days(_ n: Int) -> String { n == 1 ? "1 day" : "\(n) days" }

    // MARK: Silence

    public static func isSilent(_ r: Report, _ l: Limits, now: Date) -> Bool {
        now.timeIntervalSince(r.heard) > Double(l.silenceHours) * 3_600
    }
    /// When a device that has seen this report should start to worry.
    public static func silenceAlarmDate(_ r: Report, _ l: Limits) -> Date { r.heard.addingTimeInterval(Double(l.silenceHours) * 3_600) }
    public static func silenceAlarmText(_ r: Report, _ l: Limits, _ cal: Calendar) -> String {
        "No word from the Mac mini since \(clock(r.heard, cal)). Open Home Watch to check."
    }
    /// How often the iPhone is nudged. iOS lets only a few quiet nudges an hour through, so not with every report.
    public static func nudgeEvery(_ l: Limits) -> TimeInterval { l.silenceHours == 1 ? 1_200 : l.silenceHours == 3 ? 2_700 : 3 * 3_600 }

    // MARK: The eight rows

    public static func rows(_ r: Report, _ l: Limits, now: Date, reachable: Bool = true, cal: Calendar = .current) -> [Row] {
        if !reachable || isSilent(r, l, now: now) {
            let known = "Last known, " + whenLower(r.heard, now: now, cal)
            return live(r, l, now: r.at, cal: cal).map { Row(part: $0.part, value: $0.value, detail: known, level: .unknown) }
        }
        return live(r, l, now: now, cal: cal)
    }

    static func live(_ r: Report, _ l: Limits, now: Date, cal: Calendar) -> [Row] {
        Part.allCases.map { row($0, r, l, now: now, cal: cal) }
    }

    static func row(_ p: Part, _ r: Report, _ l: Limits, now: Date, cal: Calendar) -> Row {
        switch p {
        case .mac:
            guard let b = r.bootedAt else { return Row(part: p, value: "On", detail: "Reported " + ago(r.heard, now: now), level: .fine) }
            let up = now.timeIntervalSince(b)
            if up < 86_400 {
                return Row(part: p, value: "Restarted " + whenLower(b, now: now, cal), detail: "A power cut, an update, or you", level: .soon)
            }
            if r.opensAtLogin == false {
                return Row(part: p, value: "Won't report after a restart", detail: "Open at start is off for Home Watch there", level: .soon)
            }
            if let built = r.builtAt, now.timeIntervalSince(built) > 75 * 86_400 {
                return Row(part: p, value: "Needs a new Home Watch", detail: "Update it there: a test version stops after 90 days", level: .soon)
            }
            return Row(part: p, value: "On", detail: "Running \(days(Int(up / 86_400))) without a restart", level: .fine)
        case .internet:
            if r.online == false {
                return Row(part: p, value: "Away", detail: "The Mac at home cannot reach the internet now", level: .alarm)
            }
            if let from = r.outageFrom, let to = r.outageTo, now.timeIntervalSince(to) < 86_400, to > from {
                return Row(part: p, value: "Was away \(span(to.timeIntervalSince(from)))",
                           detail: "\(when(from, now: now, cal)) to \(clock(to, cal))", level: .soon)
            }
            return Row(part: p, value: "Works", detail: "Checked " + ago(r.heard, now: now), level: .fine)
        case .backup:
            switch r.backupState ?? "unreadable" {
            case "notPermitted":
                return Row(part: p, value: "Can't read", detail: "One switch on the Mac mini is off", level: .soon)
            case "none":
                return Row(part: p, value: "Not set up", detail: "The Mac mini has no backup disk", level: .alarm)
            case "ok":
                guard let at = r.backupAt else { return Row(part: p, value: "Never", detail: "No backup has finished yet", level: .alarm) }
                let age = now.timeIntervalSince(at)
                let disk = (r.backupDisk ?? "").isEmpty ? "" : " on \(r.backupDisk!)"
                if age > Double(l.backupDays) * 86_400 {
                    return Row(part: p, value: "\(days(Int(age / 86_400))) old", detail: "Newest \(whenLower(at, now: now, cal))\(disk)", level: .alarm)
                }
                return Row(part: p, value: when(at, now: now, cal), detail: "Newest backup\(disk), limit \(days(l.backupDays))", level: .fine)
            default:
                return Row(part: p, value: "Can't read", detail: "The backup record could not be read", level: .soon)
            }
        case .disk:
            guard let free = r.diskFree, let total = r.diskTotal, total > 0 else {
                return Row(part: p, value: "Can't read", detail: "The disk did not answer", level: .soon)
            }
            let share = Double(free) / Double(total)
            let level = r.diskLevel.flatMap(Level.init) ?? diskLevel(share: share, before: nil)
            return Row(part: p, value: gb(free) + " free", detail: "Of " + gb(total) + (level == .fine ? "" : ", nearly full"), level: level)
        case .sam:
            var closed: [String] = []
            if r.claudeOpen == false { closed.append("Claude") }
            if r.obsidianOpen == false { closed.append("Obsidian") }
            let notes: String
            if r.samFolderChosen != true { notes = "notes folder not chosen" }
            else if let c = r.samChangedAt { notes = "notes changed " + dayLower(c, now: now, cal) }
            else { notes = "no notes found" }
            if r.claudeOpen == nil && r.obsidianOpen == nil {
                return Row(part: p, value: "Can't read", detail: "The running apps could not be read", level: .soon)
            }
            if !closed.isEmpty {
                return Row(part: p, value: closed.joined(separator: " and ") + " closed", detail: "Sam is not running, " + notes, level: .alarm)
            }
            if r.samFolderChosen != true || r.samChangedAt == nil {
                return Row(part: p, value: r.samFolderChosen == true ? "Notes not found" : "Notes not chosen",
                           detail: "Claude and Obsidian are open", level: .soon)
            }
            return Row(part: p, value: "Running", detail: "Claude and Obsidian open, " + notes, level: .fine)
        case .photos:
            guard r.photosState == "ok", let n = r.photosCount else {
                return Row(part: p, value: "Can't read", detail: r.photosState == "notAllowed" ? "Photos access is off on the Mac mini" : r.photosState == "unknown" ? "Photos access not given yet on the Mac mini" : "The library did not answer", level: .soon)
            }
            if n == 0 { return Row(part: p, value: "Empty", detail: "The Photos library has no items", level: .soon) }
            if let w = r.photosWeekAgo, w >= 50, Double(n) < Double(w) * 0.9 {
                return Row(part: p, value: grouped(w - n) + " items fewer", detail: "\(grouped(n)) now, \(grouped(w)) a week ago", level: .soon)
            }
            var d = "Counted only"
            if let w = r.photosWeekAgo { d += n > w ? ", grew by \(grouped(n - w)) this week" : n < w ? ", \(grouped(w - n)) fewer than a week ago" : ", no new ones this week" }
            return Row(part: p, value: grouped(n) + " items", detail: d, level: .fine)
        case .update:
            guard r.updateState == "ok" else { return Row(part: p, value: "Can't read", detail: "The update record could not be read", level: .soon) }
            guard let name = r.updateName, !name.isEmpty else { return Row(part: p, value: "Up to date", detail: "Nothing waits", level: .fine) }
            var d = r.updateSince.map { "Since " + span(now.timeIntervalSince($0)) } ?? "Waiting"
            if let m = r.updateMore, m > 0 { d += ", and \(m) more" }
            return Row(part: p, value: name + " waits", detail: d, level: .soon)
        case .heat:
            switch r.heat ?? -1 {
            case 0: return Row(part: p, value: "Cool", detail: "No heat warning", level: .fine)
            case 1: return Row(part: p, value: "Warm", detail: "No heat warning", level: .fine)
            case 2: return Row(part: p, value: "Hot", detail: "The Mac warned about heat", level: .soon)
            case 3: return Row(part: p, value: "Too hot", detail: "The Mac is slowing itself down", level: .alarm)
            default: return Row(part: p, value: "Can't read", detail: "No heat reading", level: .soon)
            }
        }
    }

    /// Under 10 % is amber, under 5 % red. It gets better again only one point above the limit.
    public static func diskLevel(share: Double, before: Level?) -> Level {
        if share < 0.05 || (before == .alarm && share < 0.06) { return .alarm }
        if share < 0.10 || ((before == .soon || before == .alarm) && share < 0.11) { return .soon }
        return .fine
    }

    // MARK: The top card

    public static func verdict(_ r: Report?, _ l: Limits, now: Date, reachable: Bool = true, cal: Calendar = .current) -> Verdict {
        if !reachable {
            return Verdict(level: .unknown, title: "Can't reach iCloud", detail: "So this device does not know how home is."
                           + (r.map { " Last report \(whenLower($0.heard, now: now, cal))." } ?? ""))
        }
        guard let r else {
            return Verdict(level: .unknown, title: "No report yet", detail: "Open Home Watch once on the Mac at home.")
        }
        if isSilent(r, l, now: now) {
            return Verdict(level: .alarm, title: "Silent for " + span(now.timeIntervalSince(r.heard)),
                           detail: "Last report \(whenLower(r.heard, now: now, cal)). The Mac mini is off, waits for a login, or has no internet.", silent: true)
        }
        let rows = live(r, l, now: now, cal: cal)
        let who = (r.machine ?? "The Mac mini") + " reported " + ago(r.heard, now: now)
        let alarms = rows.filter { $0.level == .alarm }, soons = rows.filter { $0.level == .soon }
        if !alarms.isEmpty { return Verdict(level: .alarm, title: "Needs you: " + names(alarms), detail: who) }
        if !soons.isEmpty { return Verdict(level: .soon, title: "Look soon: " + names(soons), detail: who) }
        return Verdict(level: .fine, title: "All is well at home", detail: who)
    }
    static func names(_ rows: [Row]) -> String {
        rows.count > 2 ? "\(rows.count) things" : rows.map(\.part.name).joined(separator: " and ")
    }

    // MARK: Diary and notifications (made on the Mac at home)

    /// What changed between two looks. A step up (worse) is told; back to fine goes in the diary only.
    public static func events(old: Report?, new: Report, _ l: Limits, cal: Calendar = .current) -> [Event] {
        // A break in the internet is told once, when it is over and its length is known.
        var old = old, new = new
        old?.online = nil; new.online = nil
        var out: [Event] = []
        let now = new.at
        if let old, new.at.timeIntervalSince(old.at) > Double(l.silenceHours) * 3_600 {
            out.append(Event(at: now, part: "silence", level: .alarm,
                             text: "The Mac mini was silent for \(span(new.at.timeIntervalSince(old.at))), from \(whenLower(old.at, now: now, cal)) to \(clock(new.at, cal)).", push: false))
        }
        let before = Dictionary(uniqueKeysWithValues: (old.map { live($0, l, now: $0.at, cal: cal) } ?? []).map { ($0.part, $0) })
        for row in live(new, l, now: now, cal: cal) {
            let was = before[row.part]
            let wasLevel = was?.level ?? .fine
            if row.level > wasLevel || (row.level >= .soon && row.level == wasLevel && isNewTrouble(row.part, old, new)) {
                // An alarm, a restart and an internet break reach the iPhone at once; the rest waits for the morning line.
                let push = row.level == .alarm || row.part == .mac || row.part == .internet
                out.append(Event(at: now, part: row.part.rawValue, level: row.level, text: eventText(row), push: push))
            } else if row.level == .fine && wasLevel >= .soon && old != nil {
                out.append(Event(at: now, part: row.part.rawValue, level: .fine, text: "\(row.part.name): fine again.", push: false))
            }
        }
        return out
    }
    /// The line stands under its own day in the diary, so "today" before a time is left out.
    static func eventText(_ row: Row) -> String {
        let s = "\(row.part.name): \(lowerFirst(row.value))." + (row.part == .update ? "" : " \(row.detail).")
        return s.replacingOccurrences(of: "[Tt]oday (?=[0-9])", with: "", options: .regularExpression)
    }
    /// A second restart or a second break while the first still shows is news too.
    static func isNewTrouble(_ p: Part, _ old: Report?, _ new: Report) -> Bool {
        guard let old else { return false }
        switch p {
        case .mac: return new.bootedAt != nil && old.bootedAt != nil && abs(new.bootedAt!.timeIntervalSince(old.bootedAt!)) > 120
        case .internet:
            guard let to = new.outageTo else { return false }
            // Saved dates lose their fractions of a second: compare with a margin.
            return old.outageTo.map { abs(to.timeIntervalSince($0)) > 120 } ?? true
        case .sam: return (old.claudeOpen != false && new.claudeOpen == false) || (old.obsidianOpen != false && new.obsidianOpen == false)
        default: return false
        }
    }
    /// "Restarted today" reads "restarted today" inside a sentence; a name (Claude, macOS 27.2) keeps its letters.
    static let plainStarts: Set<String> = ["Restarted", "Was", "Away", "Empty", "Notes", "Won't", "Needs", "Can't", "Not", "Never", "Hot", "Too", "No"]
    static func lowerFirst(_ s: String) -> String {
        guard let first = s.split(separator: " ").first, plainStarts.contains(String(first)) else { return s }
        return s.prefix(1).lowercased() + s.dropFirst()
    }

    /// The one line each morning.
    public static func morningLine(_ r: Report, _ l: Limits, cal: Calendar = .current) -> String {
        let rows = live(r, l, now: r.at, cal: cal)
        let bad = rows.filter { $0.level >= .soon }
        if bad.isEmpty {
            var bits: [String] = []
            if let b = r.backupAt { bits.append("backup " + whenLower(b, now: r.at, cal)) }
            bits.append("Sam running")
            if let f = r.diskFree { bits.append(gb(f) + " free") }
            return "Good morning. All is well at home: " + bits.joined(separator: ", ") + "."
        }
        let words = bad.map { "\($0.part.name) \(lowerFirst($0.value))" }.joined(separator: "; ")
        return "Good morning. " + (bad.contains { $0.level == .alarm } ? "Home needs you: " : "Look soon: ") + words + "."
    }

    /// Is the morning line due? Once a day, at or after the chosen minute, by the Mac at home's clock.
    public static func morningDue(_ l: Limits, now: Date, lastSent: Date?, cal: Calendar = .current) -> Bool {
        guard l.morningOn else { return false }
        let c = cal.dateComponents([.hour, .minute], from: now)
        guard (c.hour ?? 0) * 60 + (c.minute ?? 0) >= l.morningMinutes else { return false }
        if let lastSent, cal.isDate(lastSent, inSameDayAs: now) { return false }
        return true
    }
}
