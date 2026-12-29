import SwiftUI

struct ThemeWallpaper: View {
    static let names = ["Frutiger Aero", "Persona 3", "Persona 4", "Persona 5"]
    let theme: String
    let animated: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var floating = false

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            ZStack {
                switch theme {
                case "Persona 3":
                    Image("ThemeP3").resizable().scaledToFill().frame(width: w, height: h).clipped()
                    Image("ThemeP3Emblem").resizable().scaledToFit()
                        .frame(width: w * 0.38, height: w * 0.38)
                        .opacity(0.35).rotationEffect(.degrees(floating ? 7 : -7))
                        .position(x: w * 0.82, y: h * 0.16 + (floating ? 8 : -8))
                case "Persona 4":
                    Color(hex: "#322807")
                    Image("ThemeP4").resizable().scaledToFill().frame(width: w, height: h).clipped()
                    Image("ThemeP4Character").resizable().scaledToFit()
                        .frame(width: w * 0.46, height: h * 0.38)
                        .opacity(0.5).rotationEffect(.degrees(floating ? 2 : -2))
                        .position(x: w * 0.82, y: h * 0.83)
                case "Persona 5":
                    Color(hex: "#A30920")
                    Image("ThemeP5").resizable().scaledToFill().frame(width: w, height: h)
                        .clipped().opacity(0.38)
                    LinearGradient(colors: [.clear, .black.opacity(0.35)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    Image("ThemeP5Character").resizable().scaledToFit()
                        .frame(width: w * 0.58, height: h * 0.35)
                        .opacity(0.55).rotationEffect(.degrees(floating ? 3 : -3))
                        .position(x: w * 0.78, y: h * 0.83)
                default:
                    Image("AeroLandscape").resizable().scaledToFill().frame(width: w, height: h).clipped()
                    bubble(size: w * 0.36, x: w * 0.91, y: h * 0.77, travel: 18)
                    bubble(size: w * 0.18, x: w * 0.12, y: h * 0.52, travel: -14)
                    bubble(size: w * 0.12, x: w * 0.79, y: h * 0.27, travel: 12)
                }
            }
            .frame(width: w, height: h)
            .clipped()
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear { updateMotion() }
        .onChange(of: animated) { _, _ in updateMotion() }
        .onChange(of: reduceMotion) { _, _ in updateMotion() }
    }

    private func bubble(size: CGFloat, x: CGFloat, y: CGFloat, travel: CGFloat) -> some View {
        Image("ThemeAeroBubble").resizable().scaledToFit()
            .frame(width: size, height: size)
            .opacity(0.7)
            .position(x: x, y: y + (floating ? travel : -travel))
    }

    private func updateMotion() {
        if animated && !reduceMotion {
            withAnimation(.easeInOut(duration: 5).repeatForever(autoreverses: true)) { floating = true }
        } else {
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) { floating = false }
        }
    }
}
