import SwiftUI
import HomeWatchCore

/// The words of "How it works" and "What's new". Every detail beyond these lines lives in Docs/SPEC.md.
enum Guide {
    struct Line { var text: String; var symbol: String? = nil; var tint: Color? = nil }
    struct Part: Identifiable { var title: String; var tint: Color; var lines: [Line]; var id: String { title } }
    typealias P = HomeWatchCore.Part

    static let howItWorks: [Part] = [
        Part(title: "What it is for", tint: P.mac.tint, lines: [
            Line(text: "Home Watch tells you from anywhere whether the Mac mini at home is on and healthy."),
            Line(text: "The app on the Mac mini looks every 5 minutes and reports every 10 minutes through iCloud."),
            Line(text: "It only watches. It changes nothing at home."),
        ]),
        Part(title: "Now", tint: P.internet.tint, lines: [
            Line(text: "The card on top is the answer: green is well, amber is look soon, red needs you."),
            Line(text: "Below it are eight rows, each with its own colour: Mac mini, Internet, Time Machine, Disk, Sam, Photos, Update, Heat."),
            Line(text: "Look again fetches the newest report; on the iPhone you can also pull the page down."),
        ]),
        Part(title: "Silence", tint: P.backup.tint, lines: [
            Line(text: "A Mac that is off cannot say so. So no report for 3 hours is the alarm."),
            Line(text: "The top turns red, and the rows show what was last known with a question mark."),
            Line(text: "Your iPhone keeps a waiting alarm and moves it forward each time it hears from home."),
            Line(text: "The alarm also rings when the iPhone itself heard nothing for 3 hours: open the app to see the truth."),
        ]),
        Part(title: "What you are told", tint: P.sam.tint, lines: [
            Line(text: "At once: an alarm, a restart of the Mac mini, and a break in the internet at home."),
            Line(text: "Each morning: one line, saying all is well or what to look at."),
            Line(text: "On the MacBook the house in the menu bar gets a dot: amber, red, or grey when nothing is known."),
        ]),
        Part(title: "Diary", tint: P.disk.tint, lines: [
            Line(text: "Everything that went wrong in the last 30 days, newest first, and when it was fine again."),
        ]),
        Part(title: "What it cannot see", tint: P.update.tint, lines: [
            Line(text: "Sam: it sees that Claude and Obsidian are open and when a note last changed, not whether Obsidian is in step."),
            Line(text: "Photos: it counts the items. It cannot see whether every original is downloaded."),
            Line(text: "Heat: it reads the Mac's own heat warning, not degrees."),
        ]),
        Part(title: "Signs in this app", tint: P.heat.tint, lines: [
            Line(text: "Green tick: fine.", symbol: Level.fine.symbol, tint: Level.fine.color),
            Line(text: "Amber triangle: look soon. Nothing is broken yet.", symbol: Level.soon.symbol, tint: Level.soon.color),
            Line(text: "Red octagon with a cross: alarm. It needs you.", symbol: Level.alarm.symbol, tint: Level.alarm.color),
            Line(text: "Grey question mark: not known. The Mac mini is silent; the row shows what was last known.", symbol: Level.unknown.symbol, tint: Level.unknown.color),
            Line(text: "House: how home is. Green, amber or red as above.", symbol: "house.fill", tint: Level.fine.color),
            Line(text: "Grey card: this device cannot reach iCloud, so it does not know.", symbol: "house", tint: Level.unknown.cardColor),
            Line(text: "House with a line through it: the Mac mini is silent.", symbol: "house.slash.fill", tint: Level.alarm.color),
            Line(text: "Cloud with a line through it: this device cannot reach iCloud.", symbol: "icloud.slash", tint: Level.soon.color),
            Line(text: "Bell with a line through it: an alarm cannot reach this device.", symbol: "bell.slash", tint: Level.soon.color),
            Line(text: "Red and amber are used for nothing else. Every other colour only names a part."),
        ]),
    ]

    static let whatsNew: [Part] = [
        Part(title: "0.1.1, its own address", tint: P.internet.tint, lines: [
            Line(text: "New: Home Watch has its own address, amshomewatch://. AMS Walk Through opens it as a step, and a Shortcut can too."),
            Line(text: "New: the address leads to Now, where the answer stands. An open page in Settings stays open."),
        ]),
        Part(title: "0.1, the first version", tint: P.mac.tint, lines: [
            Line(text: "New: Home Watch for iPhone, iPad and Mac."),
            Line(text: "New: the Mac at home reports through iCloud every 10 minutes."),
            Line(text: "New: eight checks: Mac mini on, internet, Time Machine, disk space, Sam (Claude and Obsidian), Photos, updates, heat."),
            Line(text: "New: alarm on the iPhone when the Mac mini is silent for 3 hours, or when a check turns red."),
            Line(text: "New: a restart of the Mac mini and a break in the internet at home are told at once."),
            Line(text: "New: one line each morning."),
            Line(text: "New: the house in the MacBook's menu bar, with a dot when something needs a look."),
            Line(text: "New: Diary of the last 30 days."),
            Line(text: "New: limits you can change: silence after 1 hour, 3 hours or 1 day; backup age 1 day, 3 days or 1 week; the morning hour."),
        ]),
    ]
}
