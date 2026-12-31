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
            let rec = try await db.record(for: reportID)
            guard let json = rec["json"] as? String else { return nil }
            return try decoder.decode(Report.self, from: Data(json.utf8))
        } catch let e as CKError where e.code == .unknownItem {
            return nil
        }
    }

    /// The report and what it brought for the diary go up together.
    static func save(_ report: Report, events: [Event]) async throws {
        let rec = CKRecord(recordType: "Report", recordID: reportID)
        rec["json"] = String(decoding: try encoder.encode(report), as: UTF8.self) as CKRecordValue
        rec["at"] = report.at as CKRecordValue
        let all = [rec] + events.map(record)
        let result = try await db.modifyRecords(saving: all, deleting: [], savePolicy: .allKeys, atomically: false)
        for (_, r) in result.saveResults { if case .failure(let e) = r { throw e } }
    }

    static func record(_ e: Event) -> CKRecord {
        let rec = CKRecord(recordType: "Event", recordID: CKRecord.ID(recordName: "event-" + e.id))
        rec["text"] = e.text as CKRecordValue
        rec["at"] = e.at as CKRecordValue
        rec["part"] = e.part as CKRecordValue
        rec["level"] = e.level.rawValue as CKRecordValue
        rec["push"] = (e.push ? 1 : 0) as CKRecordValue
        return rec
    }

    static func fetchEvents(since: Date) async throws -> [Event] {
        let q = CKQuery(recordType: "Event", predicate: NSPredicate(format: "at > %@", since as NSDate))
        q.sortDescriptors = [NSSortDescriptor(key: "at", ascending: false)]
        var out: [Event] = []
        var page = try await db.records(matching: q, resultsLimit: 200)
        while true {
            for (id, r) in page.matchResults {
                guard case .success(let rec) = r, let text = rec["text"] as? String, let at = rec["at"] as? Date else { continue }
                out.append(Event(id: id.recordName, at: at, part: (rec["part"] as? String) ?? "",
                                 level: Level(rawValue: (rec["level"] as? Int) ?? 1) ?? .soon, text: text, push: ((rec["push"] as? Int) ?? 0) == 1))
            }
            guard let cursor = page.queryCursor, out.count < 1_000 else { break }
            page = try await db.records(continuingMatchFrom: cursor, resultsLimit: 200)
        }
        return out
    }

    /// The Mac at home clears diary lines older than 30 days.
    static func prune(before: Date) async {
        let q = CKQuery(recordType: "Event", predicate: NSPredicate(format: "at < %@", before as NSDate))
        guard let page = try? await db.records(matching: q, desiredKeys: [], resultsLimit: 200) else { return }
        let ids = page.matchResults.map(\.0)
        if !ids.isEmpty { _ = try? await db.modifyRecords(saving: [], deleting: ids) }
    }

    #if os(iOS)
    /// The iPhone asks iCloud to tell it: a visible notification for what must be told at once,
    /// and a quiet nudge for every report, so the "silent for 3 hours" alarm can be pushed forward.
    static func subscribe() async throws {
        let alert = CKQuerySubscription(recordType: "Event", predicate: NSPredicate(format: "push == 1"),
                                        subscriptionID: "event-alerts", options: [.firesOnRecordCreation])
        let a = CKSubscription.NotificationInfo()
        a.title = "Home Watch"
        a.alertLocalizationKey = "%1$@"
        a.alertLocalizationArgs = ["text"]
        a.soundName = "default"
        a.shouldSendContentAvailable = true
        alert.notificationInfo = a

        let beat = CKQuerySubscription(recordType: "Report", predicate: NSPredicate(format: "at > %@", Date(timeIntervalSince1970: 0) as NSDate),
                                       subscriptionID: "report-beat", options: [.firesOnRecordCreation, .firesOnRecordUpdate])
        let b = CKSubscription.NotificationInfo()
        b.shouldSendContentAvailable = true
        beat.notificationInfo = b

        let result = try await db.modifySubscriptions(saving: [alert, beat], deleting: [])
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
