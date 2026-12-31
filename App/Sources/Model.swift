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
    /// Why an alarm could not reach this device. Separate reasons: one going away never hides another.
    @Published var permissionNote: String?
    @Published var signupNote: String?
    @Published var planNote: String?
    @Published var registerNote: String?
    @Published var backgroundNote: String?
    var noticeNotes: [String] { [permissionNote, signupNote, registerNote, planNote, backgroundNote].compactMap { $0 } }
    /// On the Mac at home: why its reports do not arrive; nil when they do.
    @Published var homeNote: String?
    /// On the Mac at home: the name of another Mac that already reports.
    @Published var otherHome: String?
    /// When iCloud last answered this device.
    @Published private var answeredAt: Date?
    @Published var loaded = false
    @Published var tab = Launch.tab ?? "now"
    /// A page with Done is open in Settings.
    @Published var sheetOpen = false
    /// `amshomewatch://` leads to Now, where the answer stands. An open page in Settings stays.
    func cameByLink() { if !sheetOpen { tab = "now" } }
    /// Mac only: "home" (this Mac is watched), "viewer", or nil (not asked yet).
    @Published var role: String? { didSet { if !isSample { UserDefaults.standard.set(role, forKey: "role") } } }

    let isSample = Launch.sample
    private var ticker: Timer?
    private var refreshingSince: Date?
    private var lastRefresh = Date.distantPast

    var isHome: Bool { role == "home" }
    /// The Mac at home knows itself. Any other device knows only what iCloud told it in the last 15 minutes:
    /// a report kept from yesterday never makes the card green or red by itself.
    var reachable: Bool {
        if isSample || (isHome && otherHome == nil) { return true }
        return answeredAt.map { now.timeIntervalSince($0) < 900 } ?? false
    }
    var verdict: Verdict {
        if isHome, let other = otherHome {
            return Verdict(level: .alarm, title: "Two Macs at home", detail: "\(other) already reports. This Mac sends nothing.")
        }
        if !reachable, cloudNote == nil {
            return Verdict(level: .unknown, title: "Checking", detail: "Asking iCloud how home is.")
        }
        let v = Rules.verdict(report, limits, now: now, reachable: reachable)
        if isHome, let homeNote, v.level != .alarm { return Verdict(level: .soon, title: "Reports do not arrive", detail: homeNote) }
        return v
    }
    var rows: [Row] { report.map { Rules.rows($0, limits, now: now, reachable: reachable) } ?? [] }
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

    #if os(macOS)
    /// Choosing what this Mac is. What it knew in its old part is dropped.
    func choose(_ new: String) {
        guard new != role else { return }
        role = new
        guard !isSample else { return }
        report = nil; homeNote = nil; otherHome = nil; cache()
        if new == "home" { Probe.shared.start() } else {
            Probe.shared.stop()
            Task { await Probe.shared.release(); await refresh() }
        }
        afterChange()
    }
    #endif

    /// In a task of its own: a panel that closes, or a pull that is let go, never cuts it off half-way.
    func refresh() async { await Task { await self.fetch() }.value }

    private func fetch() async {
        guard !isSample else { return }
        guard Cloud.enabled else { cloudNote = "This is a test copy: it is not connected to iCloud."; loaded = true; return }
        // A refresh that never came back is given up after three minutes.
        if let since = refreshingSince, Date().timeIntervalSince(since) < 180 { return }
        refreshingSince = Date(); lastRefresh = Date()
        defer { refreshingSince = nil; loaded = true }
        if let problem = await Cloud.accountProblem() { cloudNote = problem; afterChange(); return }
        #if os(macOS)
        if !isHome { await Probe.shared.release() }
        #endif
        do {
            if !isHome || otherHome != nil {
                // iCloud holds one report, and that one is the truth. It counts at once, whatever the diary does.
                report = try await Cloud.fetchReport()
                answeredAt = Date()
                cache(); afterChange()
            }
            events = try await Cloud.fetchEvents(since: Date().addingTimeInterval(-Double(Rules.diaryDays) * 86_400))
            cloudNote = nil; answeredAt = Date()
            print("HomeWatch: refreshed, report \(report?.at.description ?? "none"), \(events.count) diary lines")
            cache()
            afterChange()
        } catch {
            cloudNote = Cloud.words(error)
            print("HomeWatch: refresh failed: \(error)")
            afterChange()
        }
    }

    private func cache() {
        let d = UserDefaults.standard
        d.set(report.flatMap { try? Cloud.encoder.encode($0) }, forKey: "cache.report")
        if let data = try? Cloud.encoder.encode(events) { d.set(data, forKey: "cache.events") }
    }
}
