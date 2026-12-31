import SwiftUI
import HomeWatchCore

struct RootView: View {
    @EnvironmentObject var m: Model
    @Environment(\.scenePhase) private var phase

    var body: some View {
        TabView(selection: $m.tab) {
            page { NowView() }.tabItem { Label("Now", systemImage: "house.fill") }.tag("now")
            page { DiaryView() }.tabItem { Label("Diary", systemImage: "list.bullet.rectangle") }.tag("diary")
            page { SettingsView() }.tabItem { Label("Settings", systemImage: "gearshape") }.tag("settings")
        }
        .tint(Paint.main)
        #if os(macOS)
        .frame(minWidth: 380, idealWidth: 420, minHeight: 560, idealHeight: 700)
        .sheet(isPresented: Binding(get: { m.role == nil && !m.isSample }, set: { _ in })) { MacSetupSheet(first: true) }
        .onAppear { if Launch.dark { NSApp.appearance = NSAppearance(named: .darkAqua) } }
        #endif
        .onOpenURL { _ in m.cameByLink() }
        .task { await start() }
        .onChange(of: phase) { _, p in
            if p == .active, !m.isSample { Task { await m.refresh() }; checkNotices(ask: false) }
            #if os(iOS)
            if p == .active, Cloud.enabled { Task { await Notices.signUp() } }
            if p == .background { AppDelegate.planRefresh() }
            #endif
        }
    }

    @ViewBuilder private func page<V: View>(@ViewBuilder _ content: () -> V) -> some View {
        #if os(iOS)
        NavigationStack { content() }
        #else
        content()
        #endif
    }

    private func start() async {
        guard !m.isSample else { return }
        checkNotices(ask: true)
        await m.refresh()
        #if os(iOS)
        if Cloud.enabled { await Notices.signUp() }
        #endif
    }
    private func checkNotices(ask: Bool) {
        #if os(iOS)
        if Cloud.enabled { Notices.check(ask: ask) }
        #endif
    }
}

/// A page's content: scrolls, stays readable on an iPad or a wide Mac window.
struct PageScroll<V: View>: View {
    @ViewBuilder var content: V
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) { content }
                .padding(.horizontal, 14).padding(.vertical, 10)
                .frame(maxWidth: 620)
                .frame(maxWidth: .infinity)
        }
        .background(Paint.backdrop)
    }
}

struct NowView: View {
    @EnvironmentObject var m: Model
    var body: some View {
        PageScroll {
            if let n = m.cloudNote { NoteLine(icon: "icloud.slash", text: n).accessibilityIdentifier("note-cloud") }
            ForEach(m.noticeNotes, id: \.self) { n in
                NoteLine(icon: "bell.slash", text: n, button: n == m.permissionNote || n == m.backgroundNote ? Self.settingsButton : nil)
                    .accessibilityIdentifier("note-notice")
            }
            VerdictCard(v: m.verdict)
            if !m.rows.isEmpty {
                VStack(spacing: 0) {
                    ForEach(Array(m.rows.enumerated()), id: \.element.id) { i, row in
                        RowView(row: row)
                        if i < m.rows.count - 1 { Divider().opacity(0.6) }
                    }
                }.card()
            }
            #if os(macOS)
            if m.isHome {
                if m.otherHome != nil {
                    Button("Make this the Mac at home") { Probe.shared.takeOver() }.buttonStyle(MainButtonStyle())
                }
                Text(m.homeNote ?? (m.otherHome != nil ? "Only one Mac can be the one at home. The rows show what the other one reports."
                                    : "This Mac is the one at home. It looks every 5 minutes and tells your other devices."))
                    .font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 4)
            }
            #endif
            Button { Task { await again() } } label: { Label("Look again", systemImage: "arrow.clockwise") }
                .buttonStyle(QuietButtonStyle()).accessibilityIdentifier("look-again").padding(.top, 2)
        }
        .refreshable { await again() }
        #if os(iOS)
        .navigationTitle("Home Watch")
        #endif
    }

    private func again() async {
        #if os(macOS)
        if m.isHome { await Task { await Probe.shared.look() }.value }
        #endif
        await m.refresh()
        m.now = Date()
    }

    static var settingsButton: (String, () -> Void)? {
        #if os(iOS)
        return ("Open Settings", { if let u = URL(string: UIApplication.openNotificationSettingsURLString) { UIApplication.shared.open(u) } })
        #else
        return nil
        #endif
    }
}

struct NoteLine: View {
    var icon: String
    var text: String
    var button: (String, () -> Void)? = nil
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: icon).font(.system(size: 20)).foregroundStyle(Level.soon.color)
                Text(text).font(.subheadline).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            if let button { Button(button.0, action: button.1).buttonStyle(MainButtonStyle()) }
        }
        .padding(10).background(Paint.card, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Level.soon.color, lineWidth: 1.5))
    }
}

struct VerdictCard: View {
    var v: Verdict
    var body: some View {
        HStack(spacing: 11) {
            Image(systemName: v.level == .fine ? "house.fill" : v.silent ? "house.slash.fill" : v.level == .unknown ? "house" : "house.fill")
                .font(.system(size: 30)).foregroundStyle(.white)
            VStack(alignment: .leading, spacing: 2) {
                Text(v.title).font(.title3.weight(.bold)).foregroundStyle(.white).fixedSize(horizontal: false, vertical: true)
                Text(v.detail).font(.footnote).foregroundStyle(.white.opacity(0.92)).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(12).background(v.level.cardColor, in: RoundedRectangle(cornerRadius: 14))
        .accessibilityElement(children: .combine).accessibilityIdentifier("verdict")
    }
}

struct RowView: View {
    var row: Row
    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: row.part.icon).font(.system(size: 17, weight: .medium)).foregroundStyle(.white)
                .frame(width: 32, height: 32).background(row.part.fill, in: RoundedRectangle(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 1) {
                (Text(row.part.name).fontWeight(.semibold).foregroundColor(row.part.tint) + Text("  " + row.value).foregroundColor(.primary))
                    .font(.callout).fixedSize(horizontal: false, vertical: true)
                Text(row.detail).font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 4)
            Image(systemName: row.level.symbol).font(.system(size: 20)).foregroundStyle(row.level.color)
                .accessibilityLabel(row.level.word)
        }
        .padding(.vertical, 5)
        .accessibilityElement(children: .combine).accessibilityIdentifier("row-" + row.part.rawValue)
    }
}

struct DiaryView: View {
    @EnvironmentObject var m: Model
    private var days: [(String, [Event])] {
        let cal = Calendar.current
        var out: [(String, [Event])] = []
        for e in m.diary {
            let name = Rules.dayName(e.at, now: m.now, cal)
            if out.last?.0 == name { out[out.count - 1].1.append(e) } else { out.append((name, [e])) }
        }
        return out
    }
    var body: some View {
        PageScroll {
            if let n = m.cloudNote { NoteLine(icon: "icloud.slash", text: n) }
            if m.diary.isEmpty, m.cloudNote != nil || !m.loaded {
                Text(m.loaded ? "The diary could not be fetched." : "Fetching the diary").font(.callout).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 8).card()
            } else if m.diary.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Nothing went wrong").font(.headline)
                    Text("The diary keeps what the Mac at home noticed in the last 30 days.").font(.footnote).foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 8).card().accessibilityIdentifier("diary-empty")
            }
            ForEach(days, id: \.0) { day, list in
                Text(day).font(.subheadline.weight(.semibold)).foregroundStyle(Part.backup.tint).padding(.top, 6).padding(.horizontal, 4)
                VStack(spacing: 0) {
                    ForEach(Array(list.enumerated()), id: \.element.id) { i, e in
                        HStack(alignment: .top, spacing: 9) {
                            Image(systemName: e.level.symbol).font(.system(size: 20)).foregroundStyle(e.level.color)
                                .accessibilityLabel(e.level.word)
                            Text(e.text).font(.callout).fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 4)
                            Text(Rules.clock(e.at, .current)).font(.footnote).foregroundStyle(.secondary).monospacedDigit()
                        }.padding(.vertical, 6)
                        if i < list.count - 1 { Divider().opacity(0.6) }
                    }
                }.card()
            }
        }
        .refreshable { await m.refresh() }
        #if os(iOS)
        .navigationTitle("Diary")
        #endif
    }
}
