import Foundation
import CloudKit
import HomeWatchCore

/// Everything that travels: the newest report (one record) and the diary lines, in his private iCloud database.
enum Cloud {
    static let containerID = "iCloud.com.schabbauer.AMSHomeWatch"
    static let realBundleID = "com.schabbauer.AMSHomeWatch"

    /// A test copy (another bundle id, a Debug build, sample values) never touches iCloud:
    /// it has no pass for it, and it must never write into his real data.
    static var enabled: Bool {
        #if DEBUG
        return false
        #else
        return Bundle.main.bundleIdentifier == realBundleID && !Launch.sample
        #endif
    }
    static var db: CKDatabase { CKContainer(identifier: containerID).privateCloudDatabase }
    /// Every call gives up after a minute, so one that hangs never stops the watching.
    private static func timed<T>(_ body: (CKDatabase) async throws -> T) async throws -> T {
        let c = CKOperation.Configuration()
        c.timeoutIntervalForRequest = 30; c.timeoutIntervalForResource = 60; c.qualityOfService = .userInitiated
        return try await db.configuredWith(configuration: c) { try await body($0) }
    }
    static let reportID = CKRecord.ID(recordName: "report")

    static let encoder: JSONEncoder = { let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; return e }()
    static let decoder: JSONDecoder = { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d }()

    /// Nil when iCloud is ready; else what is wrong, in plain words.
    static func accountProblem() async -> String? {
        guard enabled else { return nil }
        do {
            switch try await CKContainer(identifier: containerID).accountStatus() {
            case .available: return nil
            case .noAccount: return "This device is not signed in to iCloud."
            case .restricted: return "iCloud is restricted on this device."
            case .temporarilyUnavailable: return "iCloud is not ready yet. Trying again."
            default: return "iCloud did not say whether it is ready."
            }
        } catch { return words(error) }
    }

    static func words(_ error: Error) -> String {
        if let ck = error as? CKError {
            switch ck.code {
            case .networkUnavailable, .networkFailure: return "No internet: iCloud could not be reached."
            case .notAuthenticated: return "This device is not signed in to iCloud."
            case .quotaExceeded: return "Your iCloud storage is full."
            case .serviceUnavailable, .requestRateLimited, .zoneBusy: return "iCloud is busy. Trying again."
            default: return "iCloud answered with a fault (\(ck.code.rawValue))."
            }
        }
        return "iCloud could not be reached: \(error.localizedDescription)"
    }

    static func fetchReport() async throws -> Report? {
        do {
            let rec = try await timed { try await $0.record(for: reportID) }
            guard let json = rec["json"] as? String else { return nil }
            var r = try decoder.decode(Report.self, from: Data(json.utf8))
            r.receivedAt = rec.modificationDate
            return r
        } catch let e as CKError where e.code == .unknownItem {
            return nil
        }
    }

    /// The report and what it brought for the diary go up together.
    /// `nudge`: also move the quiet nudge the iPhone listens for.
    static func save(_ report: Report, events: [Event], nudge: Bool) async throws {
        let rec = CKRecord(recordType: "Report", recordID: reportID)
        rec["json"] = String(decoding: try encoder.encode(report), as: UTF8.self) as CKRecordValue
        rec["at"] = report.at as CKRecordValue
        var all = [rec] + events.map { record($0) }
        if nudge { all.append(record(Event(id: "nudge", at: report.at, part: "nudge", level: .fine, text: "", push: false), push: 2)) }
        let result = try await timed { [all] in try await $0.modifyRecords(saving: all, deleting: [], savePolicy: .allKeys, atomically: false) }
        for (_, r) in result.saveResults { if case .failure(let e) = r { throw e } }
    }

    /// A Mac that is no longer the one at home takes its own report away, never another Mac's.
    static func removeReport(of machineID: String) async throws {
        guard let there = try await fetchReport(), there.machineID == machineID else { return }
        let result = try await timed { try await $0.modifyRecords(saving: [], deleting: [reportID]) }
        for (_, r) in result.deleteResults { if case .failure(let e) = r { throw e } }
    }

    static func record(_ e: Event, push: Int? = nil) -> CKRecord {
        let rec = CKRecord(recordType: "Event", recordID: CKRecord.ID(recordName: "event-" + e.id))
        rec["text"] = e.text as CKRecordValue
        rec["at"] = e.at as CKRecordValue
        rec["part"] = e.part as CKRecordValue
        rec["level"] = e.level.rawValue as CKRecordValue
        rec["push"] = (push ?? (e.push ? 1 : 0)) as CKRecordValue
        return rec
    }

    static func fetchEvents(since: Date) async throws -> [Event] {
        let q = CKQuery(recordType: "Event", predicate: NSPredicate(format: "at > %@", since as NSDate))
        q.sortDescriptors = [NSSortDescriptor(key: "at", ascending: false)]
        var out: [Event] = []
        var page = try await timed { try await $0.records(matching: q, resultsLimit: 200) }
        while true {
            for (id, r) in page.matchResults {
                guard case .success(let rec) = r, let text = rec["text"] as? String, let at = rec["at"] as? Date,
                      (rec["part"] as? String) != "nudge" else { continue }
                out.append(Event(id: id.recordName, at: at, part: (rec["part"] as? String) ?? "",
                                 level: Level(rawValue: (rec["level"] as? Int) ?? 1) ?? .soon, text: text, push: ((rec["push"] as? Int) ?? 0) == 1))
            }
            guard let cursor = page.queryCursor, out.count < 1_000 else { break }
            page = try await timed { try await $0.records(continuingMatchFrom: cursor, resultsLimit: 200) }
        }
        return out
    }

    /// The Mac at home clears diary lines older than 30 days.
    static func prune(before: Date) async {
        let q = CKQuery(recordType: "Event", predicate: NSPredicate(format: "at < %@", before as NSDate))
        guard let page = try? await timed({ try await $0.records(matching: q, desiredKeys: [], resultsLimit: 200) }) else { return }
        let ids = page.matchResults.map(\.0)
        if !ids.isEmpty { _ = try? await timed { try await $0.modifyRecords(saving: [], deleting: ids) } }
    }

    #if os(iOS)
    /// The iPhone asks iCloud to tell it: a visible notification for what must be told at once,
    /// and a quiet nudge now and then, so the "silent for 3 hours" alarm can be pushed forward.
    static func subscribe() async throws {
        let alert = CKQuerySubscription(recordType: "Event", predicate: NSPredicate(format: "push == 1"),
                                        subscriptionID: "event-alerts", options: [.firesOnRecordCreation])
        let a = CKSubscription.NotificationInfo()
        a.title = "Home Watch"
        a.alertLocalizationKey = "EVENT_TEXT"
        a.alertLocalizationArgs = ["text"]
        a.soundName = "default"
        a.shouldSendContentAvailable = true
        alert.notificationInfo = a

        let beat = CKQuerySubscription(recordType: "Event", predicate: NSPredicate(format: "push == 2"),
                                       subscriptionID: "report-nudge", options: [.firesOnRecordCreation, .firesOnRecordUpdate])
        let b = CKSubscription.NotificationInfo()
        b.shouldSendContentAvailable = true
        beat.notificationInfo = b

        let result = try await timed { try await $0.modifySubscriptions(saving: [alert, beat], deleting: []) }
        for (_, r) in result.saveResults { if case .failure(let e) = r { throw e } }
    }
    #endif
}

/// Launch words for pictures and tests. Only dashed words: a bare word reaches a Mac app as a file to open.
enum Launch {
    static let args = ProcessInfo.processInfo.arguments
    static func value(_ key: String) -> String? {
        args.first { $0.hasPrefix("-\(key):") }.map { String($0.dropFirst(key.count + 2)) }
    }
    static var sampleKind: String? { value("sample") }
    static var sample: Bool { sampleKind != nil }
    static var tab: String? { value("tab") }
    static var sheet: String? { value("sheet") }
    static var dark: Bool { args.contains("-dark") }
    static var role: String? { value("role") }
}
