import SwiftUI

struct WatchSchoolArtwork: View {
    let style: WatchSchoolSnapshot.Background
    let motif: WatchSchoolSnapshot.Motif
    let intensity: Double
    let accent: Color
    let base: Color

    var body: some View {
        ZStack {
            base
            if style != .solid {
                LinearGradient(colors: sky, startPoint: .topTrailing, endPoint: .bottomLeading)
            }
            Canvas { context, size in
                let drawing = Drawing(context: context, size: size)
                switch style {
                case .solid, .gradient, .pattern: break
                case .aeroHills: drawHills(drawing)
                case .blueCity: drawCity(drawing)
                case .goldenSun: drawSun(drawing)
                case .redCollage: drawCollage(drawing)
                }
                drawMotif(drawing)
            }
            LinearGradient(colors: [.black.opacity(0.20), .clear, .black.opacity(0.36)],
                           startPoint: .top, endPoint: .bottom)
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    private var sky: [Color] {
        switch style {
        case .solid: return [base, base]
        case .gradient, .pattern: return [accent.opacity(0.23), base, .black]
        case .aeroHills: return [Color(red: 0.13, green: 0.55, blue: 0.69), Color(red: 0.06, green: 0.27, blue: 0.47), base]
        case .blueCity: return [Color(red: 0.17, green: 0.31, blue: 0.69), Color(red: 0.04, green: 0.11, blue: 0.30), base]
        case .goldenSun: return [Color(red: 0.53, green: 0.29, blue: 0.07), Color(red: 0.21, green: 0.08, blue: 0.10), base]
        case .redCollage: return [Color(red: 0.76, green: 0.08, blue: 0.15), Color(red: 0.25, green: 0.02, blue: 0.08), base]
        }
    }

    private func drawHills(_ drawing: Drawing) {
        let cyan = Color(red: 0.51, green: 0.89, blue: 0.96)
        drawing.disc(x: 0.79, y: 0.25, diameter: 0.47, color: cyan.opacity(0.13))
        drawing.disc(x: 0.79, y: 0.25, diameter: 0.25, color: cyan.opacity(0.26))

        drawing.hill(start: (-0.08, 0.78), end: (1.08, 0.68),
                     controls: (0.25, 0.41, 0.73, 0.79), color: Color(red: 0.25, green: 0.61, blue: 0.55))
        drawing.hill(start: (-0.08, 0.79), end: (1.08, 0.74),
                     controls: (0.32, 0.98, 0.68, 0.39), color: Color(red: 0.10, green: 0.40, blue: 0.34))
        drawing.hill(start: (-0.08, 0.87), end: (1.08, 0.86),
                     controls: (0.26, 0.66, 0.57, 0.99), color: Color(red: 0.03, green: 0.21, blue: 0.20))

        for bubble in [(0.16, 0.25, 0.14), (0.30, 0.43, 0.075), (0.89, 0.46, 0.105)] {
            drawing.ring(x: bubble.0, y: bubble.1, diameter: bubble.2, color: cyan.opacity(0.37), width: 1)
            drawing.disc(x: bubble.0 - bubble.2 * 0.15, y: bubble.1 - bubble.2 * 0.16,
                         diameter: bubble.2 * 0.18, color: .white.opacity(0.44))
        }
    }

    private func drawCity(_ drawing: Drawing) {
        drawing.disc(x: 0.72, y: 0.39, diameter: 0.43, color: Color.indigo.opacity(0.55))
        drawing.disc(x: 0.72, y: 0.39, diameter: 0.30, color: Color.cyan.opacity(0.24))
        let skyline: [(Double, Double, Double)] = [
            (0.00, 0.63, 0.12), (0.10, 0.70, 0.08), (0.17, 0.55, 0.14), (0.31, 0.72, 0.09),
            (0.39, 0.61, 0.10), (0.48, 0.49, 0.16), (0.65, 0.70, 0.07), (0.72, 0.58, 0.12),
            (0.85, 0.67, 0.07), (0.92, 0.53, 0.10),
        ]
        let building = Color(red: 0.04, green: 0.10, blue: 0.23)
        for (index, item) in skyline.enumerated() {
            let (left, roof, width) = item
            drawing.box(x: left, y: roof, width: width, height: 1 - roof, color: building)
            for row in 0..<4 {
                let lampY = roof + 0.04 + Double(row) * 0.065
                let lampColor = (index + row).isMultiple(of: 3) ? Color.mint : Color.cyan
                drawing.box(x: left + width * 0.27, y: lampY,
                            width: 0.013, height: 0.020, color: lampColor.opacity(0.45))
                if width > 0.09 && !(index + row).isMultiple(of: 4) {
                    drawing.box(x: left + width * 0.61, y: lampY,
                                width: 0.013, height: 0.020, color: lampColor.opacity(0.29))
                }
            }
        }
        drawing.line(from: (0.557, 0.49), to: (0.557, 0.39), color: building, width: 1.5)
        drawing.disc(x: 0.557, y: 0.39, diameter: 0.016, color: Color.cyan.opacity(0.60))
    }

    private func drawSun(_ drawing: Drawing) {
        let gold = Color(red: 1, green: 0.67, blue: 0.20)
        drawing.disc(x: 0.74, y: 0.36, diameter: 0.63, color: gold.opacity(0.13))
        drawing.ring(x: 0.74, y: 0.36, diameter: 0.55, color: gold.opacity(0.29), width: 1)
        drawing.disc(x: 0.74, y: 0.36, diameter: 0.43, color: gold.opacity(0.67))
        for index in 0..<4 {
            let top = 0.44 + Double(index) * 0.05
            drawing.box(x: 0.43, y: top, width: 0.63, height: 0.014,
                        color: Color(red: 0.24, green: 0.10, blue: 0.12).opacity(0.70))
        }
        drawing.polygon([(0, 0.76), (0.38, 0.60), (0.64, 0.79), (1, 0.65), (1, 1), (0, 1)],
                        color: Color(red: 0.27, green: 0.12, blue: 0.14))
        drawing.polygon([(0, 0.83), (0.30, 0.75), (0.59, 0.87), (1, 0.77), (1, 1), (0, 1)],
                        color: Color(red: 0.14, green: 0.07, blue: 0.12))
    }

    private func drawCollage(_ drawing: Drawing) {
        drawing.polygon([(0, 0.08), (0.87, 0), (0.45, 0.47), (0, 0.62)], color: .black.opacity(0.51))
        drawing.polygon([(0.40, 0.44), (1, 0.17), (1, 0.42), (0.56, 0.70)], color: .pink.opacity(0.24))
        drawing.polygon([(0, 0.69), (0.91, 0.38), (1, 0.69), (0.21, 1), (0, 1)], color: .black.opacity(0.48))
        drawing.polygon([(0.58, 0.74), (1, 0.48), (1, 0.55), (0.63, 0.80)], color: .white.opacity(0.23))
        drawing.line(from: (0.02, 0.75), to: (0.97, 0.45), color: .white.opacity(0.20), width: 1)
        drawing.line(from: (0.06, 0.79), to: (0.42, 0.67), color: .red.opacity(0.76), width: 1.5)
    }

    private func drawMotif(_ drawing: Drawing) {
        let level = intensity.isFinite ? min(max(intensity, 0), 1) : 0
        let color = accent.opacity(level * 0.47)
        guard level > 0 else { return }
        switch motif {
        case .none:
            break
        case .diagonal:
            for index in -6...14 {
                let start = Double(index) * 0.13
                drawing.line(from: (start, -0.02), to: (start - 0.60, 1.02), color: color, width: 1)
            }
        case .dots:
            for row in 0..<9 {
                for column in 0..<8 {
                    let stagger = row.isMultiple(of: 2) ? 0.04 : 0.09
                    drawing.disc(x: stagger + Double(column) * 0.135, y: 0.05 + Double(row) * 0.115,
                                 diameter: 0.014, color: color)
                }
            }
        case .grid:
            for index in 1..<9 {
                let offset = Double(index) / 9
                drawing.line(from: (offset, 0), to: (offset, 1), color: color, width: 0.7)
                drawing.line(from: (0, offset), to: (1, offset), color: color, width: 0.7)
            }
        case .stars:
            let stars: [(Double, Double, Double)] = [(0.17, 0.19, 0.030), (0.42, 0.10, 0.018),
                (0.75, 0.20, 0.028), (0.88, 0.38, 0.018), (0.55, 0.39, 0.030),
                (0.25, 0.53, 0.023), (0.14, 0.77, 0.018), (0.49, 0.72, 0.032),
                (0.82, 0.83, 0.022), (0.62, 0.94, 0.018)]
            for (x, y, radius) in stars {
                drawing.polygon([(x, y - radius), (x + radius * 0.23, y - radius * 0.23),
                                 (x + radius, y), (x + radius * 0.23, y + radius * 0.23),
                                 (x, y + radius), (x - radius * 0.23, y + radius * 0.23),
                                 (x - radius, y), (x - radius * 0.23, y - radius * 0.23)], color: color)
            }
        }
    }
}

private struct Drawing {
    let context: GraphicsContext
    let size: CGSize

    private func point(_ position: (Double, Double)) -> CGPoint {
        CGPoint(x: CGFloat(position.0) * size.width, y: CGFloat(position.1) * size.height)
    }

    private func circle(x: Double, y: Double, diameter: Double) -> Path {
        let center = point((x, y))
        let dimension = CGFloat(diameter) * min(size.width, size.height)
        return Path(ellipseIn: CGRect(x: center.x - dimension / 2, y: center.y - dimension / 2,
                                      width: dimension, height: dimension))
    }

    func disc(x: Double, y: Double, diameter: Double, color: Color) {
        context.fill(circle(x: x, y: y, diameter: diameter), with: .color(color))
    }

    func ring(x: Double, y: Double, diameter: Double, color: Color, width: CGFloat) {
        context.stroke(circle(x: x, y: y, diameter: diameter), with: .color(color), lineWidth: width)
    }

    func box(x: Double, y: Double, width: Double, height: Double, color: Color) {
        let origin = point((x, y))
        context.fill(Path(CGRect(origin: origin, size: CGSize(width: CGFloat(width) * size.width,
                                                            height: CGFloat(height) * size.height))),
                     with: .color(color))
    }

    func polygon(_ points: [(Double, Double)], color: Color) {
        guard let start = points.first else { return }
        var path = Path()
        path.move(to: point(start))
        for corner in points.dropFirst() { path.addLine(to: point(corner)) }
        path.closeSubpath()
        context.fill(path, with: .color(color))
    }

    func hill(start: (Double, Double), end: (Double, Double),
              controls: (Double, Double, Double, Double), color: Color) {
        var path = Path()
        path.move(to: point(start))
        path.addCurve(to: point(end), control1: point((controls.0, controls.1)),
                      control2: point((controls.2, controls.3)))
        path.addLine(to: point((end.0, 1)))
        path.addLine(to: point((start.0, 1)))
        path.closeSubpath()
        context.fill(path, with: .color(color))
    }

    func line(from start: (Double, Double), to end: (Double, Double), color: Color, width: CGFloat) {
        var path = Path()
        path.move(to: point(start))
        path.addLine(to: point(end))
        context.stroke(path, with: .color(color), lineWidth: width)
    }
}
