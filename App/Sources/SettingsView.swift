import SwiftUI
import HomeWatchCore

struct SettingsView: View {
    @EnvironmentObject var m: Model
    @State private var sheet: String? = Launch.sheet
    #if os(macOS)
    @ObservedObject private var probe = Probe.shared
    #endif

    var body: some View {
        PageScroll {
            group("Limits", Part.internet.tint) {
                line("Silence is a problem after", Self.silence(m.limits.silenceHours))
                Divider().opacity(0.6)
                line("The newest backup may be", Self.backup(m.limits.backupDays) + " old")
                Divider().opacity(0.6)
                line("Morning line", m.limits.morningOn ? "Each day at " + Self.clock(m.limits.morningMinutes) : "Off")
                Button { sheet = "limits" } label: { Label("Change limits", systemImage: "slider.horizontal.3") }
                    .buttonStyle(MainButtonStyle(tint: Part.internet.fill)).padding(.vertical, 6).accessibilityIdentifier("change-limits")
            }
            #if os(iOS)
            group("Notifications", Part.sam.tint) {
                line("Alarms on this device", m.permissionNote != nil ? "Off" : m.noticeNotes.isEmpty ? "On" : "Not ready, see Now")
                if m.permissionNote != nil, let b = NowView.settingsButton {
                    Button(b.0, action: b.1).buttonStyle(MainButtonStyle(tint: Part.sam.fill)).padding(.vertical, 6)
                }
            }
            #else
            group("This Mac", Part.mac.tint) {
                line("What it does", m.isHome ? "It is the Mac at home: watched" : "It only shows")
                if m.isHome {
                    Divider().opacity(0.6)
                    line("Last report sent", probe.lastSent.map { Rules.when($0, now: m.now, .current) } ?? "Not yet")
                }
                Button { sheet = "mac" } label: { Label("Set up this Mac", systemImage: "desktopcomputer") }
                    .buttonStyle(MainButtonStyle(tint: Part.mac.fill)).padding(.vertical, 6).accessibilityIdentifier("setup-mac")
            }
            #endif
            group("About", Part.backup.tint) {
                link("How it works", "book") { sheet = "guide" }
                Divider().opacity(0.6)
                link("What's new", "sparkles") { sheet = "news" }
                Divider().opacity(0.6)
                line("Version", Self.version)
            }
        }
        #if os(iOS)
        .navigationTitle("Settings")
        #endif
        .onChange(of: sheet, initial: true) { _, open in m.sheetOpen = open != nil }
        .sheet(isPresented: Binding(get: { sheet != nil }, set: { if !$0 { sheet = nil } })) {
            switch sheet {
            case "limits": LimitsSheet(draft: m.limits)
            case "guide": TextSheet(title: "How it works", parts: Guide.howItWorks)
            case "news": TextSheet(title: "What's new", parts: Guide.whatsNew)
            #if os(macOS)
            case "mac": MacSetupSheet(first: false)
            #endif
            default: EmptyView()
            }
        }
    }

    static var version: String {
        let i = Bundle.main.infoDictionary
        return "\(i?["CFBundleShortVersionString"] as? String ?? "?") (\(i?["CFBundleVersion"] as? String ?? "?"))"
    }
    static func silence(_ h: Int) -> String { h == 24 ? "1 day" : h == 1 ? "1 hour" : "\(h) hours" }
    static func backup(_ d: Int) -> String { d == 7 ? "1 week" : d == 1 ? "1 day" : "\(d) days" }
    static func clock(_ minutes: Int) -> String { String(format: "%02d:%02d", minutes / 60, minutes % 60) }

    @ViewBuilder private func group<V: View>(_ title: String, _ tint: Color, @ViewBuilder _ content: () -> V) -> some View {
        Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(tint).padding(.top, 6).padding(.horizontal, 4)
        VStack(alignment: .leading, spacing: 0) { content() }.card()
    }
    private func line(_ name: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(name).font(.callout)
            Spacer(minLength: 8)
            Text(value).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.trailing)
        }.padding(.vertical, 7)
    }
    private func link(_ name: String, _ icon: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Image(systemName: icon).font(.system(size: 20)).foregroundStyle(Part.backup.tint).frame(width: 28)
                Text(name).font(.callout).foregroundStyle(Color.primary)
                Spacer()
                Image(systemName: "chevron.right").font(.footnote).foregroundStyle(.secondary)
            }.padding(.vertical, 7).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityIdentifier("open-" + name)
    }
}

/// Cancel and Save on every page where something is changed; on the Mac, Escape is Cancel.
struct SheetBar: View {
    var title: String
    var cancel: (() -> Void)?
    var doneWord: String
    var done: () -> Void
    var body: some View {
        HStack {
            if let cancel { Button("Cancel", action: cancel).buttonStyle(QuietButtonStyle()).keyboardShortcut(.cancelAction).accessibilityIdentifier("cancel") }
            Spacer()
            Text(title).font(.headline)
            Spacer()
            Button(doneWord, action: done).buttonStyle(MainButtonStyle()).keyboardShortcut(.defaultAction).accessibilityIdentifier("done")
        }.padding(.horizontal, 14).padding(.vertical, 10)
    }
}

struct LimitsSheet: View {
    @EnvironmentObject var m: Model
    @Environment(\.dismiss) private var dismiss
    @State var draft: Limits

    private var morning: Binding<Date> {
        Binding(get: { Calendar.current.date(bySettingHour: draft.morningMinutes / 60, minute: draft.morningMinutes % 60, second: 0, of: Date()) ?? Date() },
                set: { let c = Calendar.current.dateComponents([.hour, .minute], from: $0); draft.morningMinutes = (c.hour ?? 8) * 60 + (c.minute ?? 0) })
    }
    var body: some View {
        VStack(spacing: 0) {
            SheetBar(title: "Limits", cancel: { dismiss() }, doneWord: "Save") { m.saveLimits(draft); dismiss() }
            PageScroll {
                Text("Silence is a problem after").font(.subheadline.weight(.semibold)).foregroundStyle(Part.mac.tint)
                Picker("Silence", selection: $draft.silenceHours) {
                    ForEach(Limits.silenceChoices, id: \.self) { Text(SettingsView.silence($0)).tag($0) }
                }.pickerStyle(.segmented).labelsHidden().accessibilityIdentifier("pick-silence")
                Text("The Mac mini reports every 10 minutes. With no report for this long, the top turns red and the iPhone is told.")
                    .font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)

                Text("The newest backup may be this old").font(.subheadline.weight(.semibold)).foregroundStyle(Part.backup.tint).padding(.top, 8)
                Picker("Backup", selection: $draft.backupDays) {
                    ForEach(Limits.backupChoices, id: \.self) { Text(SettingsView.backup($0)).tag($0) }
                }.pickerStyle(.segmented).labelsHidden().accessibilityIdentifier("pick-backup")

                Text("Morning line").font(.subheadline.weight(.semibold)).foregroundStyle(Part.sam.tint).padding(.top, 8)
                Toggle("One notification each morning", isOn: $draft.morningOn).tint(Part.sam.fill)
                if draft.morningOn {
                    DatePicker("At", selection: morning, displayedComponents: .hourAndMinute)
                    Text("By the Mac mini's clock. The line says what is well, or what to look at.")
                        .font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        #if os(macOS)
        .frame(width: 400, height: 430)
        #endif
        .presentationDetents([.large])
    }
}

struct TextSheet: View {
    @Environment(\.dismiss) private var dismiss
    var title: String
    var parts: [Guide.Part]
    var body: some View {
        VStack(spacing: 0) {
            SheetBar(title: title, cancel: nil, doneWord: "Done") { dismiss() }
            PageScroll {
                ForEach(parts) { p in
                    Text(p.title).font(.subheadline.weight(.semibold)).foregroundStyle(p.tint).padding(.top, 6).padding(.horizontal, 4)
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(Array(p.lines.enumerated()), id: \.offset) { _, l in
                            HStack(alignment: .top, spacing: 9) {
                                if let s = l.symbol {
                                    Image(systemName: s).font(.system(size: 20)).foregroundStyle(l.tint ?? p.tint).frame(width: 26)
                                } else {
                                    Circle().fill(p.tint).frame(width: 6, height: 6).padding(.top, 7).frame(width: 26)
                                }
                                Text(l.text).font(.callout).fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 0)
                            }
                        }
                    }.padding(.vertical, 7).card()
                }
            }
        }
        #if os(macOS)
        .frame(width: 440, height: 600)
        #endif
    }
}

#if os(macOS)
/// The set-up of a Mac: is it the one at home, and what may it read there.
struct MacSetupSheet: View {
    @EnvironmentObject var m: Model
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var probe = Probe.shared
    var first: Bool
    @State private var atLogin = Probe.opensAtLogin
    @State private var loginNote: String?
    /// Open at start was switched on here by choosing "The Mac at home": choosing "Another Mac" takes it back.
    @State private var switchedOn = false

    var body: some View {
        VStack(spacing: 0) {
            SheetBar(title: "This Mac", cancel: nil, doneWord: "Done") {
                if m.role == nil { m.choose("viewer") }
                dismiss()
            }
            PageScroll {
                Text("What is this Mac?").font(.subheadline.weight(.semibold)).foregroundStyle(Part.mac.tint)
                HStack(spacing: 8) {
                    choice("The Mac at home", "It is watched and reports", "house.fill", "home")
                    choice("Another Mac", "It only shows", "eye", "viewer")
                }
                if m.isHome {
                    Text("What it may read").font(.subheadline.weight(.semibold)).foregroundStyle(Part.backup.tint).padding(.top, 8)
                    VStack(alignment: .leading, spacing: 0) {
                        step(.backup, probe.backupState == "ok" ? "Readable" : probe.backupState == "none" ? "No backup disk set up" : "Switch is off",
                             probe.backupState == "ok" || probe.backupState == "none",
                             "Open the switch", "In the list that opens, switch on AMS Home Watch, then open the app again.") { probe.openBackupSwitch() }
                        Divider().opacity(0.6)
                        step(.sam, probe.samFolderName ?? "Folder not chosen", probe.samFolderName != nil,
                             "Choose folder", "The folder with Sam's notes.") { probe.chooseSamFolder() }
                        Divider().opacity(0.6)
                        step(.photos, probe.photosState == "ok" ? "Allowed" : probe.photosState == "notAllowed" ? "Refused: allow it in System Settings, Privacy, Photos" : "Not asked yet",
                             probe.photosState == "ok", "Allow Photos", "Only the number of items is read.") { probe.askPhotos() }
                    }.card()
                }
                if m.role != nil {
                    Text("Start").font(.subheadline.weight(.semibold)).foregroundStyle(Part.heat.tint).padding(.top, 8)
                    VStack(alignment: .leading, spacing: 4) {
                        Toggle("Open Home Watch when this Mac starts", isOn: Binding(get: { atLogin }, set: { on in
                            loginNote = Probe.setOpenAtLogin(on); atLogin = Probe.opensAtLogin
                        })).tint(Part.heat.fill).disabled(!Probe.canOpenAtLogin)
                        Text(loginNote ?? (Probe.canOpenAtLogin ? m.isHome ? "After a power cut the Mac must report again by itself." : "The house is then always in the menu bar." : "Only the installed app can open at login."))
                            .font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }.padding(.vertical, 7).card()
                }
            }
        }
        .frame(width: 440, height: m.isHome ? 620 : 340)
        .interactiveDismissDisabled(first)
    }

    private func choice(_ title: String, _ detail: String, _ icon: String, _ role: String) -> some View {
        let on = m.role == role
        return Button {
            guard role != m.role else { return }
            m.choose(role)
            // A Mac that is watched must open the app by itself after a power cut: on from the start, he can switch it off.
            if role == "home", Probe.canOpenAtLogin, !Probe.opensAtLogin {
                loginNote = Probe.setOpenAtLogin(true); switchedOn = Probe.opensAtLogin
            } else if role == "viewer", switchedOn { loginNote = Probe.setOpenAtLogin(false); switchedOn = false }
            atLogin = Probe.opensAtLogin
        } label: {
            VStack(spacing: 3) {
                Image(systemName: icon).font(.system(size: 22)).frame(height: 26)
                Text(title).font(.callout.weight(.semibold))
                Text(detail).font(.footnote).opacity(0.9)
            }
            .foregroundStyle(on ? Color.white : Paint.main).frame(maxWidth: .infinity).padding(.vertical, 10)
            .background(on ? Paint.button : Paint.main.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
            .contentShape(RoundedRectangle(cornerRadius: 10))
        }.buttonStyle(.plain).accessibilityIdentifier("role-" + role)
    }

    private func step(_ part: HomeWatchCore.Part, _ state: String, _ ok: Bool, _ button: String, _ help: String, _ action: @escaping () -> Void) -> some View {
        HStack(spacing: 9) {
            Image(systemName: part.icon).font(.system(size: 17, weight: .medium)).foregroundStyle(.white)
                .frame(width: 32, height: 32).background(part.fill, in: RoundedRectangle(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 1) {
                (Text(part.name).fontWeight(.semibold).foregroundColor(part.tint) + Text("  " + state)).font(.callout).fixedSize(horizontal: false, vertical: true)
                Text(help).font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 4)
            if ok { Image(systemName: Level.fine.symbol).font(.system(size: 20)).foregroundStyle(Level.fine.color) }
            else { Button(button, action: action).buttonStyle(MainButtonStyle(tint: part.fill)) }
        }.padding(.vertical, 6)
    }
}
#endif
