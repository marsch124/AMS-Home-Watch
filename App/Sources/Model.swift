import SwiftUI
import HomeWatchCore

/// The small object the Mac's menu bar icon reads. It publishes only when the level really changes.
@MainActor final class BarState: ObservableObject {
    static let shared = BarState()
    @Published private(set) var level: Level = .unknown
    func set(_ l: Level) { if l != level { level = l } }
}

@MainActor final class Model: ObservableObject {
    static let shared = Model()

    @Published var report: Report?
    @Published var events: [Event] = []
    @Published var limits = Limits()
    @Published var now = Date()
    /// What stops iCloud, in plain words; nil when it works.
    @Published var cloudNote: String?
    /// Why an alarm could not reach this device; nil when it can.
    @Published var noticeNote: String?
    @Published var loaded = false
    @Published var tab = Launch.tab ?? "now"
    /// Mac only: "home" (this Mac is watched), "viewer", or nil (not asked yet).
    @Published var role: String? { didSet { if !isSample { UserDefaults.standard.set(role, forKey: "role") } } }

    let isSample = Launch.sample
    private var ticker: Timer?
    private var refreshing = false
    private var lastRefresh = Date.distantPast

    var isHome: Bool { role == "home" }
    var verdict: Verdict { Rules.verdict(report, limits, now: now) }
    var rows: [Row] { report.map { Rules.rows($0, limits, now: now) } ?? [] }
    var diary: [Event] { events.filter { $0.part != "morning" }.sorted { $0.at > $1.at } }

    private init() {
        if isSample {
            let s = SampleData.make(Launch.sampleKind ?? "well")
            report = s.report; events = s.events; loaded = true
            role = Launch.role ?? "viewer"
        } else {
            let d = UserDefaults.standard
            role = Launch.role ?? d.string(forKey: "role")
            if let data = d.data(forKey: "cache.report") { report = try? Cloud.decoder.decode(Report.self, from: data) }
            if let data = d.data(forKey: "cache.events") { events = (try? Cloud.decoder.decode([Event].self, from: data)) ?? [] }
            readLimits()
            NotificationCenter.default.addObserver(forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
                                                   object: NSUbiquitousKeyValueStore.default, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.readLimits(); self?.afterChange() }
            }
            NSUbiquitousKeyValueStore.default.synchronize()
        }
        BarState.shared.set(verdict.level)
        ticker = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
    }

    private func tick() {
        now = Date()
        BarState.shared.set(verdict.level)
        // A Mac that only shows has no push: it asks again every two minutes.
        if !isSample, now.timeIntervalSince(lastRefresh) > 115 { Task { await refresh() } }
    }

    private func readLimits() {
        guard let data = NSUbiquitousKeyValueStore.default.data(forKey: "limits") ?? UserDefaults.standard.data(forKey: "limits"),
              let l = try? JSONDecoder().decode(Limits.self, from: data) else { return }
        if l != limits { limits = l }
    }

    func saveLimits(_ l: Limits) {
        limits = l
        guard !isSample, let data = try? JSONEncoder().encode(l) else { return }
        UserDefaults.standard.set(data, forKey: "limits")
        NSUbiquitousKeyValueStore.default.set(data, forKey: "limits")
        NSUbiquitousKeyValueStore.default.synchronize()
        afterChange()
    }

    /// The report or the limits changed: the bar icon and the waiting alarm follow.
    private func afterChange() {
        now = Date()
        BarState.shared.set(verdict.level)
        #if os(iOS)
        if let report, !isSample { Notices.armSilence(report, limits) }
        #endif
    }

    /// The Mac at home hands over what it just found (it is its own truth).
    func took(_ r: Report) {
        report = r
        cache()
        afterChange()
    }

    func refresh() async {
        guard !isSample else { return }
        guard Cloud.enabled else { cloudNote = "This is a test copy: it is not connected to iCloud."; loaded = true; return }
        guard !refreshing else { return }
        refreshing = true; lastRefresh = Date()
        defer { refreshing = false; loaded = true }
        if let problem = await Cloud.accountProblem() { cloudNote = problem; return }
        do {
            if !isHome, let r = try await Cloud.fetchReport(), r.at >= (report?.at ?? .distantPast) { report = r }
            events = try await Cloud.fetchEvents(since: Date().addingTimeInterval(-Double(Rules.diaryDays) * 86_400))
            cloudNote = nil
            print("HomeWatch: refreshed, report \(report?.at.description ?? "none"), \(events.count) diary lines")
            cache()
            afterChange()
        } catch {
            cloudNote = Cloud.words(error)
            print("HomeWatch: refresh failed: \(error)")
        }
    }

    private func cache() {
        let d = UserDefaults.standard
        if let report, let data = try? Cloud.encoder.encode(report) { d.set(data, forKey: "cache.report") }
        if let data = try? Cloud.encoder.encode(events) { d.set(data, forKey: "cache.events") }
    }
}
