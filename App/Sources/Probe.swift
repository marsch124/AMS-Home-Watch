#if os(macOS)
import AppKit
import Photos
import ServiceManagement
import HomeWatchCore

/// Runs only on the Mac at home: looks every 5 minutes, reports to iCloud, writes the diary and the morning line.
/// It only reads. It changes nothing on the Mac.
@MainActor final class Probe: ObservableObject {
    static let shared = Probe()

    @Published var backupState = "unreadable"
    @Published var samFolderName: String?
    @Published var photosState = "unknown"
    @Published var lastSent: Date?

    nonisolated static let backupRecord = "/Library/Preferences/com.apple.TimeMachine.plist"
    nonisolated static let updateRecord = "/Library/Preferences/com.apple.SoftwareUpdate.plist"

    private var timer: Timer?
    private var activity: NSObjectProtocol?
    private var lookingSince: Date?
    private var force = false
    private var worstHeat = 0
    private var outageFrom: Date?
    private var samURL: URL?
    private let d = UserDefaults.standard

    private var box: Outbox {
        get { d.data(forKey: "probe.outbox").flatMap { try? Cloud.decoder.decode(Outbox.self, from: $0) } ?? Outbox() }
        set { d.set(try? Cloud.encoder.encode(newValue), forKey: "probe.outbox") }
    }
    /// This Mac's own mark. It is the Mac's, not the app's, so it stays the same when the app is installed again.
    private lazy var machineID: String = {
        if let id = d.string(forKey: "probe.machineID") { return id }
        var bytes = uuid_t(0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
        var wait = timespec(tv_sec: 2, tv_nsec: 0)
        let ok = withUnsafeMutablePointer(to: &bytes) { $0.withMemoryRebound(to: UInt8.self, capacity: 16) { gethostuuid($0, &wait) } } == 0
        let id = ok ? UUID(uuid: bytes).uuidString : UUID().uuidString
        d.set(id, forKey: "probe.machineID"); return id
    }()
    /// Asked for a look while one was running: another follows at once.
    private var again = false

    func start() {
        guard timer == nil, !Launch.sample else { return }
        // Keeps the Mac from putting the app to rest while nobody looks at it.
        activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiatedAllowingIdleSystemSleep], reason: "Home Watch looks every 5 minutes")
        NotificationCenter.default.addObserver(forName: ProcessInfo.thermalStateDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.noteHeat() }
        }
        resolveSamFolder()
        outageFrom = d.object(forKey: "probe.outageFrom") as? Date
        let t = Timer.scheduledTimer(withTimeInterval: Rules.lookEvery, repeats: true) { [weak self] _ in Task { @MainActor in await self?.look() } }
        t.tolerance = 20
        timer = t
        d.removeObject(forKey: "probe.release")
        Task { await look() }
    }

    func stop() {
        timer?.invalidate(); timer = nil
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        activity = nil
        force = false; again = false; lastSent = nil
        if Cloud.enabled { d.set(true, forKey: "probe.release") }
        d.removeObject(forKey: "probe.outbox")
    }

    /// Takes this Mac's last report out of iCloud after it stopped being the one at home. Tried again until it worked.
    func release() async {
        guard timer == nil, Cloud.enabled, d.bool(forKey: "probe.release") else { return }
        do { try await Cloud.removeReport(of: machineID); if timer == nil { d.removeObject(forKey: "probe.release") } }
        catch { print("HomeWatch: old report not taken away yet: \(error)") }
    }

    /// Another Mac reported before; he says this one is the Mac at home now.
    func takeOver() { force = true; Model.shared.otherHome = nil; Task { await look() } }

    private func noteHeat() { worstHeat = max(worstHeat, ProcessInfo.processInfo.thermalState.rawValue) }

    // MARK: One look

    func look() async {
        // A look that never came back is given up after ten minutes.
        if let since = lookingSince, Date().timeIntervalSince(since) < 600 { again = true; return }
        let mine = Date(); lookingSince = mine
        defer {
            if lookingSince == mine {
                lookingSince = nil
                if again { again = false; if timer != nil { Task { await look() } } }
            }
        }
        noteHeat()
        var now = Date()
        var r = Report(at: now)
        r.machine = Host.current().localizedName ?? "The Mac at home"
        r.appVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        r.machineID = machineID
        r.opensAtLogin = Self.canOpenAtLogin ? Self.opensAtLogin : nil
        r.builtAt = Self.builtAt
        r.bootedAt = Self.bootTime()
        r.heat = worstHeat

        let folder = samURL
        var found = await Task.detached(priority: .utility) { () -> Found in
            var f = Found()
            (f.backupState, f.backupAt, f.backupDisk) = Self.readBackup()
            (f.updateState, f.updateNames) = Self.readUpdate()
            let home = URL(fileURLWithPath: NSHomeDirectory())
            if let v = try? home.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey]) {
                f.diskFree = v.volumeAvailableCapacityForImportantUsage; f.diskTotal = v.volumeTotalCapacity.map(Int64.init)
            }
            if let folder { f.samChangedAt = Self.newestNote(in: folder) }
            (f.photosState, f.photosCount) = Self.countPhotos()
            f.online = await Self.internetWorks()
            return f
        }.value

        r.backupState = found.backupState; r.backupAt = found.backupAt; r.backupDisk = found.backupDisk
        r.diskFree = found.diskFree; r.diskTotal = found.diskTotal
        if let free = r.diskFree, let total = r.diskTotal, total > 0 {
            r.diskLevel = Rules.diskLevel(share: Double(free) / Double(total), before: box.seen?.diskLevel.flatMap(Level.init)).rawValue
        }
        var (claude, obsidian) = Self.samApps()
        // Something new looks wrong: look a second time before saying so. An app that updates itself, or a short hiccup, is no news.
        let newlyClosed = (!claude && box.seen?.claudeOpen != false) || (!obsidian && box.seen?.obsidianOpen != false)
        if newlyClosed || (!found.online && outageFrom == nil) {
            try? await Task.sleep(for: .seconds(45))
            (claude, obsidian) = Self.samApps()
            if !found.online { found.online = await Self.internetWorks() }
            now = Date(); r.at = now
        }
        r.claudeOpen = claude; r.obsidianOpen = obsidian
        r.online = found.online
        r.samFolderChosen = folder != nil || d.data(forKey: "probe.samFolder") != nil; r.samChangedAt = found.samChangedAt
        r.photosState = found.photosState; r.photosCount = found.photosCount
        r.photosWeekAgo = found.photosCount.flatMap { weekAgo(count: $0, now: now) }
        r.updateState = found.updateState
        if let first = found.updateNames.first(where: { $0.hasPrefix("macOS") }) ?? found.updateNames.first {
            r.updateName = first; r.updateMore = found.updateNames.count - 1
            r.updateSince = firstSeen(update: first, now: now)
        } else { d.removeObject(forKey: "probe.updateSeen") }
        backupState = found.backupState; photosState = found.photosState

        // The internet: a break is written down when it starts and reported when it is over.
        if found.online {
            if let from = outageFrom, now.timeIntervalSince(from) > 240 {
                d.set(from, forKey: "probe.lastOutageFrom"); d.set(now, forKey: "probe.lastOutageTo")
            }
            outageFrom = nil; d.removeObject(forKey: "probe.outageFrom")
        } else if outageFrom == nil {
            outageFrom = now; d.set(now, forKey: "probe.outageFrom")
        }
        r.outageFrom = d.object(forKey: "probe.lastOutageFrom") as? Date
        r.outageTo = d.object(forKey: "probe.lastOutageTo") as? Date

        guard timer != nil || Launch.sample else { return }   // no longer the Mac at home
        let m = Model.shared
        if m.otherHome == nil { m.took(r) }
        guard Cloud.enabled else { m.homeNote = "This is a test copy: nothing is sent."; return }

        // Kept on the disk before anything is sent.
        var b = box
        // Written when it can also leave: one from the middle of a break would tell of a break already over.
        let morning = found.online && Rules.morningDue(m.limits, now: now, lastSent: d.object(forKey: "probe.morning") as? Date)
        b.look(r, m.limits, morning: morning)
        box = b
        if morning { d.set(now, forKey: "probe.morning") }

        let due = now.timeIntervalSince(lastSent ?? .distantPast) >= Rules.reportEvery - 30
        guard due || !b.pending.isEmpty || force || m.homeNote != nil || m.otherHome != nil else { return }
        if let problem = await Cloud.accountProblem() { m.homeNote = problem; return }
        do {
            // Two Macs that both think they are the one at home would hide each other's silence.
            if !force, let there = try await Cloud.fetchReport(), let id = there.machineID, id != machineID {
                m.otherHome = there.machine ?? "Another Mac"
                box = Outbox()
                await m.refresh()
                return
            }
            let nudged = d.object(forKey: "probe.nudged") as? Date ?? .distantPast
            let nudge = now.timeIntervalSince(nudged) >= Rules.nudgeEvery(m.limits) - 30
            guard timer != nil else { return }   // he changed his mind meanwhile
            r.online = true   // it is, if this arrives
            try await Cloud.save(r, events: b.pending, nudge: nudge)
            var left = box; left.delivered(Set(b.pending.map(\.id))); box = left
            guard timer != nil else { d.set(true, forKey: "probe.release"); await release(); return }
            lastSent = now; force = false
            m.homeNote = nil; m.otherHome = nil
            if nudge { d.set(now, forKey: "probe.nudged") }
            print("HomeWatch: report sent, \(b.pending.count) diary lines, nudge \(nudge)")
            worstHeat = ProcessInfo.processInfo.thermalState.rawValue
            if !b.pending.isEmpty { await m.refresh() }
            let pruned = d.object(forKey: "probe.pruned") as? Date ?? .distantPast
            if now.timeIntervalSince(pruned) > 86_400 {
                d.set(now, forKey: "probe.pruned")
                await Cloud.prune(before: now.addingTimeInterval(-Double(Rules.diaryDays) * 86_400))
            }
        } catch {
            // The diary lines stay on the disk with their ids: the next look sends the same ones again.
            print("HomeWatch: report NOT sent: \(error)")
            m.homeNote = Cloud.words(error)
        }
    }

    static func samApps() -> (Bool, Bool) {
        let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        return (running.contains("com.anthropic.claudefordesktop"), running.contains("md.obsidian"))
    }
    /// Stamped into the app by Tools/release.sh; a copy built any other way has none.
    static let builtAt: Date? = (Bundle.main.object(forInfoDictionaryKey: "HomeWatchBuiltAt") as? String).flatMap(Double.init).map(Date.init(timeIntervalSince1970:))

    private struct Found: Sendable {
        var backupState = "unreadable"; var backupAt: Date?; var backupDisk: String?
        var updateState = "unreadable"; var updateNames: [String] = []
        var diskFree: Int64?; var diskTotal: Int64?
        var samChangedAt: Date?
        var photosState = "unknown"; var photosCount: Int?
        var online = false
    }

    // MARK: The single readings

    nonisolated static func bootTime() -> Date? {
        var tv = timeval(); var size = MemoryLayout<timeval>.stride
        var mib: [Int32] = [CTL_KERN, KERN_BOOTTIME]
        guard sysctl(&mib, 2, &tv, &size, nil, 0) == 0, tv.tv_sec > 0 else { return nil }
        return Date(timeIntervalSince1970: Double(tv.tv_sec))
    }

    nonisolated static func readBackup() -> (String, Date?, String?) {
        let url = URL(fileURLWithPath: backupRecord)
        let data: Data
        do { data = try Data(contentsOf: url) } catch {
            let code = (error as NSError).code
            if code == NSFileReadNoSuchFileError { return ("none", nil, nil) }
            if code == NSFileReadNoPermissionError { return ("notPermitted", nil, nil) }
            return ("unreadable", nil, nil)
        }
        guard let root = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else { return ("unreadable", nil, nil) }
        let list = (root["Destinations"] as? [[String: Any]]) ?? []
        if list.isEmpty { return ("none", nil, nil) }
        var best: (Date, String)?
        for dest in list {
            guard let newest = ((dest["SnapshotDates"] as? [Date]) ?? []).max() else { continue }
            if newest > (best?.0 ?? .distantPast) { best = (newest, ((dest["LastKnownVolumeName"] as? String) ?? "").trimmingCharacters(in: .whitespaces)) }
        }
        return ("ok", best?.0, best?.1)
    }

    nonisolated static func readUpdate() -> (String, [String]) {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: updateRecord)),
              let root = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else { return ("unreadable", []) }
        let list = (root["RecommendedUpdates"] as? [[String: Any]]) ?? []
        return ("ok", list.compactMap { $0["Display Name"] as? String }.filter { !$0.isEmpty })
    }

    /// The newest change among the notes (.md) in Sam's folder.
    nonisolated static func newestNote(in folder: URL) -> Date? {
        let scoped = folder.startAccessingSecurityScopedResource()
        defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
        guard let walk = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.contentModificationDateKey],
                                                        options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return nil }
        var newest: Date?
        var seen = 0
        for case let url as URL in walk {
            guard url.pathExtension.lowercased() == "md" else { continue }
            seen += 1; if seen > 50_000 { break }
            if let m = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate, m > (newest ?? .distantPast) { newest = m }
        }
        return newest
    }

    nonisolated static func countPhotos() -> (String, Int?) {
        switch PHPhotoLibrary.authorizationStatus(for: .readWrite) {
        case .authorized, .limited: return ("ok", PHAsset.fetchAssets(with: nil).count)
        case .denied, .restricted: return ("notAllowed", nil)
        default: return ("unknown", nil)
        }
    }

    nonisolated static func internetWorks() async -> Bool {
        // Two of Apple's own pages made for this: one of them failing is not a break.
        for page in ["https://www.apple.com/library/test/success.html", "https://captive.apple.com/hotspot-detect.html"] {
            var req = URLRequest(url: URL(string: page)!)
            req.httpMethod = "HEAD"; req.timeoutInterval = 10; req.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
            if let (_, resp) = try? await URLSession.shared.data(for: req), (resp as? HTTPURLResponse)?.statusCode == 200 { return true }
        }
        return false
    }

    /// One count a day is kept, to say how much the library grew in a week.
    private func weekAgo(count: Int, now: Date) -> Int? {
        var history = (d.array(forKey: "probe.photos") as? [[Double]]) ?? []
        if (history.last?.first).map({ now.timeIntervalSince1970 - $0 > 86_400 }) ?? true {
            history.append([now.timeIntervalSince1970, Double(count)])
            d.set(Array(history.suffix(60)), forKey: "probe.photos")
        }
        let cut = now.timeIntervalSince1970 - 7 * 86_400
        return history.last { $0[0] <= cut }.map { Int($0[1]) }
    }

    private func firstSeen(update name: String, now: Date) -> Date {
        if let seen = d.dictionary(forKey: "probe.updateSeen"), seen["name"] as? String == name, let at = seen["at"] as? Date { return at }
        d.set(["name": name, "at": now], forKey: "probe.updateSeen")
        return now
    }

    // MARK: Set-up on the Mac at home

    private func resolveSamFolder() {
        guard let data = d.data(forKey: "probe.samFolder") else { return }
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: data, options: [.withSecurityScope], bookmarkDataIsStale: &stale) else {
            samFolderName = nil; return
        }
        samURL = url; samFolderName = url.lastPathComponent
        if stale, url.startAccessingSecurityScopedResource() {
            if let fresh = try? url.bookmarkData(options: [.withSecurityScope]) { d.set(fresh, forKey: "probe.samFolder") }
            url.stopAccessingSecurityScopedResource()
        }
    }

    func chooseSamFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true; panel.canChooseFiles = false; panel.allowsMultipleSelection = false
        panel.message = "Choose the folder with Sam's notes (the Obsidian vault)."
        panel.prompt = "Choose"
        guard panel.runModal() == .OK, let url = panel.url,
              let data = try? url.bookmarkData(options: [.withSecurityScope]) else { return }
        d.set(data, forKey: "probe.samFolder")
        samURL = url; samFolderName = url.lastPathComponent
        Task { await look() }
    }

    func askPhotos() {
        PHPhotoLibrary.requestAuthorization(for: .readWrite) { _ in Task { @MainActor in await Probe.shared.look() } }
    }

    func openBackupSwitch() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") { NSWorkspace.shared.open(url) }
    }

    /// Open at login works only for the installed copy, never for a test copy.
    static var canOpenAtLogin: Bool { Bundle.main.bundlePath.hasPrefix("/Applications/") && Cloud.enabled }
    static var opensAtLogin: Bool { SMAppService.mainApp.status == .enabled }
    static func setOpenAtLogin(_ on: Bool) -> String? {
        guard canOpenAtLogin else { return "Only the installed app can open at login." }
        do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }; return nil }
        catch { return "The Mac refused: \(error.localizedDescription)" }
    }
}
#endif
