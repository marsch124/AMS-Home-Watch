import Foundation

/// What the Mac at home found at one look. Every field but `at` may be missing: an older or newer
/// version of the app on the other side must never make a report unreadable.
public struct Report: Codable, Equatable, Sendable {
    public var format: Int? = 1
    public var machine: String?
    /// Which Mac wrote it, so that two Macs can never pass for one.
    public var machineID: String?
    /// iCloud's own time for the report. Filled in when a device reads it; it does not depend on the home Mac's clock.
    public var receivedAt: Date?
    /// False: the Mac at home has no internet just now (only it can see this itself).
    public var online: Bool?
    /// Does the app open by itself when the Mac starts?
    public var opensAtLogin: Bool?
    /// When this copy of the app was built: a TestFlight copy stops opening after 90 days.
    public var builtAt: Date?
    public var appVersion: String?
    /// When the Mac looked.
    public var at: Date
    public var bootedAt: Date?
    /// The last time the Mac could not reach the internet (it reports this once it is back).
    public var outageFrom: Date?
    public var outageTo: Date?

    /// "ok", "notPermitted" (the switch is off), "none" (no backup disk set up), "unreadable".
    public var backupState: String?
    public var backupAt: Date?
    public var backupDisk: String?

    public var diskFree: Int64?
    public var diskTotal: Int64?
    /// The level with a margin, so that a disk right at a limit does not ring again and again.
    public var diskLevel: Int?

    public var claudeOpen: Bool?
    public var obsidianOpen: Bool?
    public var samFolderChosen: Bool?
    public var samChangedAt: Date?

    /// "ok", "notAllowed", "unknown".
    public var photosState: String?
    public var photosCount: Int?
    public var photosWeekAgo: Int?

    /// "ok", "unreadable".
    public var updateState: String?
    public var updateName: String?
    public var updateMore: Int?
    public var updateSince: Date?

    /// The Mac's own heat warning, worst since the report before: 0 cool, 1 warm, 2 hot, 3 too hot.
    public var heat: Int?

    public init(at: Date) { self.at = at }

    /// When the report was last heard, by iCloud's clock if known.
    public var heard: Date { receivedAt ?? at }
}

/// What the Mac at home noticed and has not delivered yet. Saved before sending; a line keeps its id through every retry,
/// so nothing is told twice and nothing that came and went while iCloud was away is lost.
public struct Outbox: Codable, Equatable, Sendable {
    public var seen: Report?
    public var pending: [Event] = []
    public init() {}

    public mutating func look(_ new: Report, _ limits: Limits, morning: Bool, cal: Calendar = .current) {
        let fresh = Rules.events(old: seen, new: new, limits, cal: cal)
        // Trouble that is already over when it can at last be told goes in the diary only: no alarm for it.
        for over in fresh where over.level == .fine {
            for i in pending.indices where pending[i].part == over.part { pending[i].push = false }
        }
        pending += fresh
        if morning {
            let worst = Rules.live(new, limits, now: new.at, cal: cal).map(\.level).max() ?? .fine
            pending.append(Event(at: new.at, part: "morning", level: worst, text: Rules.morningLine(new, limits, cal: cal), push: true))
        }
        // A "Good morning" that could not leave for three hours is no longer worth sending.
        pending.removeAll { $0.part == "morning" && new.at.timeIntervalSince($0.at) > 3 * 3_600 }
        if pending.count > 200 { pending.removeFirst(pending.count - 200) }
        seen = new
    }
    public mutating func delivered(_ ids: Set<String>) { pending.removeAll { ids.contains($0.id) } }
}

/// The limits he chose. They travel between his devices in iCloud's small settings store.
public struct Limits: Codable, Equatable, Sendable {
    public var silenceHours: Int = 3
    public var backupDays: Int = 3
    public var morningOn: Bool = true
    /// Minutes after midnight, the Mac at home's clock.
    public var morningMinutes: Int = 8 * 60
    public init() {}
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        silenceHours = (try? c.decode(Int.self, forKey: .silenceHours)) ?? 3
        backupDays = (try? c.decode(Int.self, forKey: .backupDays)) ?? 3
        morningOn = (try? c.decode(Bool.self, forKey: .morningOn)) ?? true
        morningMinutes = (try? c.decode(Int.self, forKey: .morningMinutes)) ?? 480
        if ![1, 3, 24].contains(silenceHours) { silenceHours = 3 }
        if ![1, 3, 7].contains(backupDays) { backupDays = 3 }
        morningMinutes = min(max(morningMinutes, 0), 24 * 60 - 1)
    }
    public static let silenceChoices = [1, 3, 24]
    public static let backupChoices = [1, 3, 7]
}

public enum Level: Int, Codable, Comparable, Sendable {
    case fine = 0, soon = 1, alarm = 2
    /// Nothing known: the Mac is silent, or it has never reported.
    case unknown = 3
    public static func < (a: Level, b: Level) -> Bool { a.rawValue < b.rawValue }
}

public enum Part: String, CaseIterable, Codable, Sendable {
    case mac, internet, backup, disk, sam, photos, update, heat
    public var name: String {
        switch self {
        case .mac: "Mac mini"; case .internet: "Internet"; case .backup: "Time Machine"; case .disk: "Disk"
        case .sam: "Sam"; case .photos: "Photos"; case .update: "Update"; case .heat: "Heat"
        }
    }
}

public struct Row: Equatable, Sendable, Identifiable {
    public var part: Part
    public var value: String
    public var detail: String
    public var level: Level
    public var id: String { part.rawValue }
    public init(part: Part, value: String, detail: String, level: Level) {
        self.part = part; self.value = value; self.detail = detail; self.level = level
    }
}

public struct Verdict: Equatable, Sendable {
    public var level: Level
    public var title: String
    public var detail: String
    public var silent: Bool = false
    public init(level: Level, title: String, detail: String, silent: Bool = false) {
        self.level = level; self.title = title; self.detail = detail; self.silent = silent
    }
}

/// One line for the diary, and for a notification when `push` is set.
public struct Event: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var at: Date
    /// A `Part`, or "silence" or "morning".
    public var part: String
    public var level: Level
    public var text: String
    public var push: Bool
    public init(id: String = UUID().uuidString, at: Date, part: String, level: Level, text: String, push: Bool) {
        self.id = id; self.at = at; self.part = part; self.level = level; self.text = text; self.push = push
    }
}
