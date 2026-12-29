import SwiftUI
import UIKit
import ImageIO

struct ClassicPreferences: Codable {
    var header = "#008779"
    var background = "#292A2A"
    var surface = "#1E1F1F"
    var accent = "#C5F1EC"
    var border = "#008779"
    var radius = 4.0
    var borderWidth = 1.0
    var glass = false
    var opacity = 0.85
    var blur = 12.0
    var animations = true
    var charts = false
    var compact = false
    var textSize = 17.0
    var wallpaper = false
    var personalWallpaper = false
    var wallpaperTheme: String? = nil
    var animatedWallpaper: Bool? = nil
    var headerPattern: Bool? = true
    var subjectColors: [String: String] = [:]
    var preset = "Classique"
}

@MainActor
final class ClassicStyle: ObservableObject {
    @Published private(set) var profileImage: UIImage?
    private static var profileURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("classic-profile.jpg")
    }
    func setProfileImage(_ data: Data?) throws {
        let url = Self.profileURL
        guard let data else {
            if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
            profileImage = nil
            return
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 512
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              let jpeg = UIImage(cgImage: image).jpegData(compressionQuality: 0.9) else {
            throw PronoteFailure("Photo de profil invalide.")
        }
        try jpeg.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        profileImage = UIImage(cgImage: image)
    }
    func font(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        let name: String
        switch weight {
        case .bold, .heavy, .black: name = "Bold"
        case .semibold: name = "SemiBold"
        case .medium: name = "Medium"
        default: name = "Regular"
        }
        return .custom("Montserrat-" + name, size: size * CGFloat(preferences.textSize / 17))
    }
    @Published var preferences: ClassicPreferences {
        didSet {
            if let data = try? JSONEncoder().encode(preferences) {
                UserDefaults.standard.set(data, forKey: "classic.preferences")
            }
        }
    }

    init() {
        profileImage = UIImage(contentsOfFile: Self.profileURL.path)
        if let data = UserDefaults.standard.data(forKey: "classic.preferences"),
           let saved = try? JSONDecoder().decode(ClassicPreferences.self, from: data) {
            preferences = saved
        } else {
            preferences = ClassicPreferences()
        }
    }

    func apply(_ preset: String) {
        var p = ClassicPreferences()
        p.preset = preset
        p.charts = preferences.charts
        p.compact = preferences.compact
        p.animations = preferences.animations
        p.textSize = preferences.textSize
        p.subjectColors = preferences.subjectColors
        switch preset {
        case "Liquid Glass":
            p.header = "#147E94"; p.background = "#122B40"; p.surface = "#244055"
            p.border = "#72C9D8"; p.accent = "#D2F5FF"; p.radius = 22; p.glass = true
        case "Frutiger Aero":
            p.header = "#007F9B"; p.background = "#075887"; p.surface = "#164766"
            p.border = "#82DBE9"; p.accent = "#D2F9FF"; p.radius = 18
            p.glass = true; p.wallpaper = true; p.wallpaperTheme = "Frutiger Aero"; p.blur = 0
        case "Persona 3":
            p.header = "#0755A3"; p.background = "#082B56"; p.surface = "#103B69"
            p.border = "#4AA9F5"; p.accent = "#C4EDFF"; p.radius = 5
            p.wallpaper = true; p.wallpaperTheme = preset; p.blur = 0
        case "Persona 4":
            p.header = "#9A7200"; p.background = "#292208"; p.surface = "#302A16"
            p.border = "#E1B82B"; p.accent = "#FFE77A"; p.radius = 4
            p.wallpaper = true; p.wallpaperTheme = preset; p.blur = 0
        case "Persona 5":
            p.header = "#A90920"; p.background = "#261017"; p.surface = "#241C20"
            p.border = "#E5374C"; p.accent = "#FFCDD2"; p.radius = 2
            p.wallpaper = true; p.wallpaperTheme = preset; p.blur = 0
        case "Royal":
            p.header = "#A90920"; p.background = "#151515"; p.surface = "#242124"
            p.border = "#E5374C"; p.accent = "#FFCDD2"; p.radius = 2
        case "Clair":
            p.header = "#008779"; p.background = "#E8EEEE"; p.surface = "#FFFFFF"
            p.accent = "#00665E"; p.border = "#008779"; p.radius = 5
        default: break
        }
        preferences = p
    }

    var header: Color { Color(hex: preferences.header) }
    var background: Color { Color(hex: preferences.background) }
    var surface: Color { Color(hex: preferences.surface) }
    var accent: Color { Color(hex: preferences.accent) }
    var border: Color { Color(hex: preferences.border) }
    var ink: Color { Color(hex: preferences.surface).isLight ? .black : .white }
    var muted: Color { ink.opacity(0.68) }
    var radius: CGFloat { CGFloat(preferences.radius) }
    var fontSize: CGFloat { CGFloat(preferences.textSize) }
    var shape: RoundedRectangle { RoundedRectangle(cornerRadius: radius, style: .continuous) }
    func subjectColor(_ subject: String) -> Color {
        if let custom = preferences.subjectColors[subject] { return Color(hex: custom) }
        let name = subject.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
        let colors: [(String, String)] = [
            ("math", "#469EDB"), ("francais", "#F36972"), ("physique", "#A9DFFF"),
            ("anglais", "#D4BC7E"), ("espagnol", "#D4BC7E"), ("histoire", "#DF8055"),
            ("sport", "#48B86B"), ("svt", "#76B58B"), ("sciences vie", "#76B58B"),
            ("numeriq", "#A6A175"), ("ingenieur", "#B6B6B6"), ("repas", "#111111")
        ]
        if let match = colors.first(where: { name.contains($0.0) }) { return Color(hex: match.1) }
        let palette = ["#D4BC7E", "#469EDB", "#F36972", "#A9DFFF", "#A6A175", "#48B86B", "#DF8055", "#9B86DB"]
        let hash = subject.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0x7fffffff }
        return Color(hex: palette[hash % palette.count])
    }
}

extension Color {
    init(hex: String) {
        let n = UInt32(hex.trimmingCharacters(in: CharacterSet(charactersIn: "#")), radix: 16) ?? 0
        self.init(red: Double((n >> 16) & 255) / 255, green: Double((n >> 8) & 255) / 255, blue: Double(n & 255) / 255)
    }
    var isLight: Bool {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(self).getRed(&r, green: &g, blue: &b, alpha: &a)
        return r * 0.299 + g * 0.587 + b * 0.114 > 0.62
    }
    var hexString: String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(self).getRed(&r, green: &g, blue: &b, alpha: &a)
        return String(format: "#%02X%02X%02X", Int(r * 255), Int(g * 255), Int(b * 255))
    }
}

struct ClassicBackground: View {
    @EnvironmentObject var style: ClassicStyle
    @EnvironmentObject var appearance: AppearanceStore
    var body: some View {
        ZStack {
            style.background
            if style.preferences.wallpaper {
                GeometryReader { geo in
                    Group {
                        if style.preferences.personalWallpaper, let image = appearance.wallpaper {
                            Image(uiImage: image).resizable().scaledToFill()
                        } else {
                            ThemeWallpaper(theme: style.preferences.wallpaperTheme ?? "Frutiger Aero",
                                         animated: style.preferences.animatedWallpaper != false && style.preferences.animations)
                        }
                    }
                        .frame(width: geo.size.width, height: geo.size.height).clipped()
                        .blur(radius: CGFloat(style.preferences.blur) / 2)
                }
                .overlay(.black.opacity(0.20))
            }
        }.ignoresSafeArea().allowsHitTesting(false)
    }
}

struct ClassicSurface: ViewModifier {
    @EnvironmentObject var style: ClassicStyle
    func body(content: Content) -> some View {
        content
            .background {
                if style.preferences.glass {
                    if #available(iOS 26.0, *) {
                        style.shape.fill(style.surface.opacity(style.preferences.opacity))
                            .glassEffect(.regular, in: .rect(cornerRadius: style.radius))
                    } else {
                        style.shape.fill(.regularMaterial)
                            .overlay(style.shape.fill(style.surface.opacity(style.preferences.opacity)))
                    }
                } else {
                    style.shape.fill(style.surface)
                }
            }
            .foregroundStyle(style.ink)
    }
}

struct ClassicDivider: View {
    @EnvironmentObject var style: ClassicStyle
    var body: some View { Rectangle().fill(style.ink.opacity(0.18)).frame(height: 1) }
}

struct SubjectStripe: View {
    @EnvironmentObject var style: ClassicStyle
    let subject: String
    var colorHex: String? = nil
    private var color: Color {
        if style.preferences.subjectColors[subject] == nil, let colorHex {
            let hex = colorHex.trimmingCharacters(in: CharacterSet(charactersIn: "# "))
            if hex.count == 6, UInt32(hex, radix: 16) != nil,
               hex.uppercased() != "FFFFFF", hex.uppercased() != "000000" {
                return Color(hex: hex)
            }
        }
        return style.subjectColor(subject)
    }
    var body: some View {
        RoundedRectangle(cornerRadius: min(4, style.radius))
            .fill(color).frame(width: 6)
            .accessibilityHidden(true)
    }
}

struct PeriodSelector: View {
    @EnvironmentObject var style: ClassicStyle
    let title: String
    let previous: () -> Void
    let next: () -> Void
    var canPrevious = true
    var canNext = true
    var body: some View {
        HStack {
            Button(action: previous) { Image(systemName: "chevron.left").frame(width: 44, height: 44) }
                .disabled(!canPrevious).accessibilityLabel("Précédent")
            Spacer(minLength: 0)
            Text(title).font(.system(size: style.fontSize, weight: .semibold))
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button(action: next) { Image(systemName: "chevron.right").frame(width: 44, height: 44) }
                .disabled(!canNext).accessibilityLabel("Suivant")
        }
        .foregroundStyle(style.ink)
        .overlay(style.shape.strokeBorder(style.border, lineWidth: style.preferences.borderWidth))
        .padding(.horizontal, 8)
    }
}
