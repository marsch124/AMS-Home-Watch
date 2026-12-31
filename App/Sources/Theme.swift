import SwiftUI
import HomeWatchCore

extension Color {
    /// One colour for day and one for night.
    init(day: (Double, Double, Double), night: (Double, Double, Double)) {
        #if os(macOS)
        self.init(nsColor: NSColor(name: nil) { a in
            let n = a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? night : day
            return NSColor(srgbRed: n.0, green: n.1, blue: n.2, alpha: 1)
        })
        #else
        self.init(uiColor: UIColor { t in
            let n = t.userInterfaceStyle == .dark ? night : day
            return UIColor(red: n.0, green: n.1, blue: n.2, alpha: 1)
        })
        #endif
    }
}

enum Paint {
    static let backdrop = Color(day: (0.94, 0.94, 0.95), night: (0.04, 0.04, 0.05))
    static let card = Color(day: (1, 1, 1), night: (0.13, 0.13, 0.14))
    static let main = Color(day: (0.18, 0.38, 0.79), night: (0.42, 0.60, 0.97))
    /// The filled main button: the same blue by day and by night, white words on it.
    static let button = Color(red: 0.18, green: 0.38, blue: 0.79)
}

extension Part {
    /// Each part has its own colour, for its name and its icon. Red and coral are kept for alarm.
    var tint: Color {
        switch self {
        case .mac: Color(day: (0.18, 0.38, 0.79), night: (0.45, 0.62, 0.98))
        case .internet: Color(day: (0.29, 0.31, 0.75), night: (0.58, 0.60, 0.98))
        case .backup: Color(day: (0.46, 0.29, 0.77), night: (0.72, 0.56, 0.98))
        case .disk: Color(day: (0.54, 0.35, 0.08), night: (0.85, 0.63, 0.30))
        case .sam: Color(day: (0.80, 0.25, 0.55), night: (0.96, 0.50, 0.75))
        case .photos: Color(day: (0.62, 0.47, 0.02), night: (0.90, 0.75, 0.25))
        case .update: Color(day: (0.36, 0.39, 0.45), night: (0.66, 0.70, 0.78))
        case .heat: Color(day: (0.36, 0.46, 0.10), night: (0.66, 0.78, 0.35))
        }
    }
    /// The filled square behind the white icon: the same by day and by night.
    var fill: Color {
        switch self {
        case .mac: Color(red: 0.18, green: 0.38, blue: 0.79)
        case .internet: Color(red: 0.29, green: 0.31, blue: 0.75)
        case .backup: Color(red: 0.46, green: 0.29, blue: 0.77)
        case .disk: Color(red: 0.54, green: 0.35, blue: 0.08)
        case .sam: Color(red: 0.80, green: 0.25, blue: 0.55)
        case .photos: Color(red: 0.66, green: 0.50, blue: 0.04)
        case .update: Color(red: 0.36, green: 0.39, blue: 0.45)
        case .heat: Color(red: 0.40, green: 0.50, blue: 0.12)
        }
    }
    var icon: String {
        switch self {
        case .mac: "desktopcomputer"; case .internet: "wifi"; case .backup: "clock.arrow.circlepath"; case .disk: "internaldrive"
        case .sam: "sparkles"; case .photos: "photo.on.rectangle"; case .update: "arrow.down.circle"; case .heat: "thermometer.medium"
        }
    }
}

extension Level {
    var color: Color {
        switch self {
        case .fine: Color(red: 0.16, green: 0.62, blue: 0.28)
        case .soon: Color(red: 0.87, green: 0.56, blue: 0.02)
        case .alarm: Color(red: 0.86, green: 0.16, blue: 0.16)
        case .unknown: Color.gray
        }
    }
    /// The card behind white words needs a deeper amber and grey to stay readable.
    var cardColor: Color {
        switch self {
        case .soon: Color(red: 0.72, green: 0.44, blue: 0.0)
        case .unknown: Color(red: 0.36, green: 0.39, blue: 0.45)
        default: color
        }
    }
    var symbol: String {
        switch self {
        case .fine: "checkmark.circle.fill"; case .soon: "exclamationmark.triangle.fill"
        case .alarm: "xmark.octagon.fill"; case .unknown: "questionmark.circle"
        }
    }
    var word: String {
        switch self { case .fine: "Fine"; case .soon: "Look soon"; case .alarm: "Alarm"; case .unknown: "Not known" }
    }
}

/// The main button: always full colour, never grey.
struct MainButtonStyle: ButtonStyle {
    var tint: Color = Paint.button
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.body.weight(.semibold)).foregroundStyle(.white)
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(tint.opacity(configuration.isPressed ? 0.75 : 1), in: RoundedRectangle(cornerRadius: 9))
            .contentShape(RoundedRectangle(cornerRadius: 9))
    }
}
struct QuietButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.body).foregroundStyle(Paint.main)
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(Paint.main.opacity(configuration.isPressed ? 0.22 : 0.12), in: RoundedRectangle(cornerRadius: 9))
            .contentShape(RoundedRectangle(cornerRadius: 9))
    }
}

extension View {
    func card() -> some View {
        padding(.horizontal, 10).padding(.vertical, 3).background(Paint.card, in: RoundedRectangle(cornerRadius: 14))
    }
}
