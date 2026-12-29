import SwiftUI
import UIKit
import ImageIO

enum AppTheme: String, CaseIterable, Identifiable {
    case aero, royal, midnight
    var id: String { rawValue }
    var title: String {
        switch self {
        case .aero: return "Frutiger Aero"
        case .royal: return "Royal"
        case .midnight: return "Nuit polaire"
        }
    }
    var accent: Color {
        switch self {
        case .aero: return Color(red: 0.02, green: 0.52, blue: 0.68)
        case .royal: return Color(red: 0.87, green: 0.04, blue: 0.12)
        case .midnight: return Color(red: 0.39, green: 0.36, blue: 0.91)
        }
    }
}

@MainActor
final class AppearanceStore: ObservableObject {
    @Published var theme: AppTheme {
        didSet { UserDefaults.standard.set(theme.rawValue, forKey: "appearance.theme") }
    }
    @Published var customAccent: Color? {
        didSet {
            guard let color = customAccent else {
                UserDefaults.standard.removeObject(forKey: "appearance.accent")
                return
            }
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            UIColor(color).getRed(&r, green: &g, blue: &b, alpha: &a)
            UserDefaults.standard.set([Double(r), Double(g), Double(b)], forKey: "appearance.accent")
        }
    }
    @Published var animations: Bool {
        didSet { UserDefaults.standard.set(animations, forKey: "appearance.animations") }
    }
    @Published private(set) var wallpaper: UIImage?
    var accent: Color { customAccent ?? theme.accent }

    private static var wallpaperURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("appearance-wallpaper.jpg")
    }

    func setWallpaper(_ data: Data?) throws {
        let url = Self.wallpaperURL
        guard let data else {
            if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
            wallpaper = nil
            return
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 1800
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              let jpeg = UIImage(cgImage: image).jpegData(compressionQuality: 0.88) else {
            throw PronoteFailure("Image de fond invalide.")
        }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try jpeg.write(to: url, options: [.atomic, .completeFileProtection])
        wallpaper = UIImage(cgImage: image)
    }

    init() {
        let d = UserDefaults.standard
        theme = AppTheme(rawValue: d.string(forKey: "appearance.theme") ?? "") ?? .aero
        animations = d.object(forKey: "appearance.animations") as? Bool ?? true
        wallpaper = UIImage(contentsOfFile: Self.wallpaperURL.path)
        if let rgb = d.array(forKey: "appearance.accent") as? [Double], rgb.count == 3 {
            customAccent = Color(red: rgb[0], green: rgb[1], blue: rgb[2])
        } else {
            customAccent = nil
        }
    }
}

private struct Slash: Shape {
    var amount: CGFloat = 18
    func path(in r: CGRect) -> Path {
        Path { p in
            p.move(to: CGPoint(x: r.minX + amount, y: r.minY))
            p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
            p.addLine(to: CGPoint(x: r.maxX - amount, y: r.maxY))
            p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
            p.closeSubpath()
        }
    }
}

private struct GlassBubble: View {
    var body: some View {
        Circle()
            .fill(.white.opacity(0.055))
            .overlay {
                Circle().strokeBorder(
                    AngularGradient(colors: [.white.opacity(0.8), .cyan.opacity(0.15), .indigo.opacity(0.45), .pink.opacity(0.3), .white.opacity(0.8)], center: .center),
                    lineWidth: 1.5
                )
            }
            .overlay(alignment: .topLeading) {
                Capsule()
                    .fill(.white.opacity(0.63))
                    .frame(width: 15, height: 4)
                    .rotationEffect(.degrees(-35))
                    .padding(9)
            }
    }
}

struct AppBackdrop: View {
    @EnvironmentObject private var appearance: AppearanceStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        GeometryReader { geo in
            ZStack {
                if let wallpaper = appearance.wallpaper {
                    Image(uiImage: wallpaper).resizable().scaledToFill()
                        .frame(width: geo.size.width, height: geo.size.height).clipped()
                    Color.black.opacity(0.25)
                } else if appearance.theme == .aero {
                    Image("AeroLandscape")
                        .resizable().scaledToFill()
                        .frame(width: geo.size.width, height: geo.size.height)
                        .clipped()
                    LinearGradient(colors: [.black.opacity(0.12), .clear, .black.opacity(0.31)], startPoint: .top, endPoint: .bottom)
                } else if appearance.theme == .royal {
                    Color(red: 0.77, green: 0.02, blue: 0.07)
                    Canvas { context, size in
                        for i in 0..<13 {
                            let y = CGFloat(i) * size.height / 10 - size.height * 0.15
                            var p = Path()
                            p.move(to: CGPoint(x: 0, y: y))
                            p.addLine(to: CGPoint(x: size.width, y: y - 100))
                            p.addLine(to: CGPoint(x: size.width, y: y - 65))
                            p.addLine(to: CGPoint(x: 0, y: y + 18))
                            p.closeSubpath()
                            context.fill(p, with: .color(i % 3 == 0 ? .black.opacity(0.78) : .white.opacity(0.065)))
                        }
                        for x in stride(from: 0, to: Int(size.width), by: 9) {
                            for y in stride(from: 0, to: Int(size.height), by: 9) where x > Int(size.width * 0.55) {
                                let rect = CGRect(x: x, y: y, width: 2, height: 2)
                                context.fill(Path(ellipseIn: rect), with: .color(.black.opacity(0.20)))
                            }
                        }
                    }
                } else {
                    LinearGradient(colors: [Color(red: 0.06, green: 0.08, blue: 0.22), Color(red: 0.21, green: 0.17, blue: 0.47), .black], startPoint: .topLeading, endPoint: .bottomTrailing)
                    ForEach(0..<24) { i in
                        Circle().fill(.white.opacity(0.45))
                            .frame(width: i % 3 == 0 ? 3 : 1.5)
                            .position(x: geo.size.width * Double((i * 47) % 100) / 100, y: geo.size.height * Double((i * 31) % 100) / 100)
                    }
                }
                if appearance.theme == .aero {
                    TimelineView(.animation(minimumInterval: 1 / 24, paused: reduceMotion || !appearance.animations)) { timeline in
                        let t = timeline.date.timeIntervalSinceReferenceDate
                        ForEach(0..<9) { i in
                            let phase = Double(i) * 1.71
                            let y = Double(i % 5) / 5.0
                            GlassBubble()
                                .frame(width: CGFloat(14 + (i * 13) % 40), height: CGFloat(14 + (i * 13) % 40))
                                .position(
                                    x: geo.size.width * (0.08 + Double((i * 37) % 90) / 100) + sin(t * 0.32 + phase) * 9,
                                    y: geo.size.height * (0.12 + y * 0.85) + cos(t * 0.25 + phase) * 15
                                )
                        }
                    }
                    .allowsHitTesting(false)
                }
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

struct GlassPanel<Content: View>: View {
    @EnvironmentObject private var appearance: AppearanceStore
    @ViewBuilder var content: Content
    var body: some View {
        if appearance.theme == .royal {
            content
                .padding(18)
                .background(.black, in: Slash(amount: 11))
                .overlay(Slash(amount: 11).stroke(.white.opacity(0.88), lineWidth: 1.5))
                .foregroundStyle(.white)
        } else {
            content
                .padding(18)
                .foregroundStyle(appearance.theme == .aero ? Color(red: 0.02, green: 0.15, blue: 0.22) : .white)
                .modifier(PanelGlass(light: appearance.theme == .aero))
                .overlay {
                    RoundedRectangle(cornerRadius: 26, style: .continuous)
                        .strokeBorder(LinearGradient(colors: [.white, .white.opacity(0.2), .white.opacity(0.72)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1.4)
                }
                .shadow(color: .black.opacity(0.16), radius: 12, x: 0, y: 6)
        }
    }
}

private struct PanelGlass: ViewModifier {
    let light: Bool
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
                .environment(\.colorScheme, light ? .light : .dark)
                .glassEffect(.regular.tint(light ? .white.opacity(0.35) : .indigo.opacity(0.18)), in: .rect(cornerRadius: 26))
        } else {
            content.background {
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .fill(light ? Color.white.opacity(0.79) : Color.white.opacity(0.10))
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            }
        }
    }
}

struct GlossButtonStyle: ButtonStyle {
    @EnvironmentObject private var appearance: AppearanceStore
    func makeBody(configuration: Configuration) -> some View {
        Group {
            if appearance.theme == .royal {
                configuration.label
                    .font(.system(.headline, design: .default).italic().weight(.black))
                    .padding(.horizontal, 20).padding(.vertical, 12)
                    .foregroundStyle(.white)
                    .background(appearance.accent, in: Slash(amount: 12))
            } else {
                configuration.label
                    .font(.headline)
                    .padding(.horizontal, 20).padding(.vertical, 12)
                    .foregroundStyle(.white)
                    .background {
                        Capsule().fill(LinearGradient(colors: [appearance.accent.opacity(0.68), appearance.accent, appearance.accent.opacity(0.9)], startPoint: .top, endPoint: .bottom))
                    }
                    .overlay { Capsule().strokeBorder(.white.opacity(0.7), lineWidth: 1) }
            }
        }
        .scaleEffect(configuration.isPressed ? 0.96 : 1)
        .animation(.easeOut(duration: 0.16), value: configuration.isPressed)
    }
}
