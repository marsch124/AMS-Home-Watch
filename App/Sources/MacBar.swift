#if os(macOS)
import SwiftUI
import HomeWatchCore

/// The menu bar icon: a house, with a coloured dot when something needs a look. The pictures are drawn once.
enum BarIcon {
    static let fine = make(nil)
    static let soon = make(NSColor(srgbRed: 0.93, green: 0.62, blue: 0.05, alpha: 1))
    static let alarm = make(NSColor(srgbRed: 0.90, green: 0.18, blue: 0.18, alpha: 1))
    static let unknown = make(NSColor.systemGray)

    static func image(_ l: Level) -> NSImage {
        switch l { case .fine: fine; case .soon: soon; case .alarm: alarm; case .unknown: unknown }
    }

    private static func make(_ dot: NSColor?) -> NSImage {
        let config = NSImage.SymbolConfiguration(pointSize: 15, weight: .regular)
        let house = NSImage(systemSymbolName: "house.fill", accessibilityDescription: "Home Watch")?.withSymbolConfiguration(config) ?? NSImage()
        guard let dot else { house.isTemplate = true; return house }
        let size = NSSize(width: house.size.width + 5, height: max(house.size.height, 16))
        let ink = NSColor(name: nil) { $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? .white : .black }
        let img = NSImage(size: size, flipped: false) { rect in
            let frame = NSRect(x: 0, y: (rect.height - house.size.height) / 2, width: house.size.width, height: house.size.height)
            house.draw(in: frame)
            ink.set(); frame.fill(using: .sourceAtop)
            dot.setFill()
            NSBezierPath(ovalIn: NSRect(x: rect.width - 8, y: rect.height - 8, width: 8, height: 8)).fill()
            return true
        }
        img.isTemplate = false
        return img
    }
}

/// Reads only the level, so the bar is redrawn only when the level changes.
struct BarLabel: View {
    @ObservedObject private var bar = BarState.shared
    var body: some View { Image(nsImage: BarIcon.image(bar.level)) }
}

struct MenuPanel: View {
    @EnvironmentObject var m: Model
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        let v = m.verdict
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Image(systemName: v.silent ? "house.slash.fill" : "house.fill").foregroundStyle(v.level.color)
                Text(v.title).font(.system(size: 14, weight: .bold)).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 6)
                if let r = m.report { Text(Rules.ago(r.at, now: m.now).replacingOccurrences(of: "minutes", with: "min")).font(.system(size: 12)).foregroundStyle(.secondary) }
            }
            if let n = m.cloudNote { Text(n).font(.system(size: 12)).foregroundStyle(Level.soon.color).fixedSize(horizontal: false, vertical: true) }
            ForEach(m.rows) { row in
                HStack(spacing: 7) {
                    Image(systemName: row.part.icon).font(.system(size: 12)).foregroundStyle(row.part.tint).frame(width: 18)
                    Text(row.part.name).font(.system(size: 13, weight: .semibold)).foregroundStyle(row.part.tint)
                    Text(row.value).font(.system(size: 13)).lineLimit(1)
                    Spacer(minLength: 6)
                    Image(systemName: row.level.symbol).font(.system(size: 13)).foregroundStyle(row.level.color)
                }
            }
            Divider()
            HStack {
                Button("Open Home Watch") {
                    openWindow(id: "main"); NSApp.activate(ignoringOtherApps: true)
                }.buttonStyle(MainButtonStyle())
                Spacer()
                Button("Quit Home Watch") { NSApp.terminate(nil) }.buttonStyle(QuietButtonStyle())
            }
        }
        .padding(11).frame(width: 300)
        .onAppear { Task { await m.refresh() } }
    }
}
#endif
