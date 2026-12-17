import SwiftUI

extension Color {
    init(hex rgb: UInt32) {
        self.init(.sRGB, red: Double((rgb >> 16) & 255) / 255.0, green: Double((rgb >> 8) & 255) / 255.0, blue: Double(rgb & 255) / 255.0)
    }
    static let ink = Color(hex: 0x10161D)
    static let sheet = Color(hex: 0x171F29)
    static let canvas = Color(hex: 0x111820)
    static let raised = Color(hex: 0x24303C)
    static let line = Color(hex: 0x303C49)
    static let strong = Color(hex: 0xF1F5F9)
    static let muted = Color(hex: 0xA6B6C5)
    static let leaf = Color(hex: 0x72E7BD)
    static let amber = Color(hex: 0xF3C66F)
    static let blueGrey = Color(hex: 0x90B6FF)
    static let failure = Color(hex: 0xFFAD98)
}

/// Original geometric mark. The same paths are used in the application icon.
struct ExchangeMark: View {
    var body: some View {
        Canvas { ctx, size in
            let k = size.width / 100
            ctx.scaleBy(x: k, y: k)
            for index in [2, 1, 0] {
                let y = 10 + CGFloat(index) * 17
                var wall = Path()
                wall.move(to: CGPoint(x: 9, y: y + 16))
                wall.addLine(to: CGPoint(x: 9, y: y + 27))
                wall.addCurve(to: CGPoint(x: 91, y: y + 27), control1: CGPoint(x: 9, y: y + 50), control2: CGPoint(x: 91, y: y + 50))
                wall.addLine(to: CGPoint(x: 91, y: y + 16))
                wall.closeSubpath()
                ctx.fill(wall, with: .linearGradient(Gradient(colors: [Color(hex: 0xBD732E), Color(hex: 0xFFD682), Color(hex: 0x925424)]), startPoint: .init(x: 9, y: y), endPoint: .init(x: 91, y: y)))
                let rim = Path(ellipseIn: CGRect(x: 9, y: y, width: 82, height: 32))
                ctx.fill(rim, with: .linearGradient(Gradient(colors: [Color(hex: 0xFFE3A8), .amber]), startPoint: .init(x: 14, y: y), endPoint: .init(x: 61, y: y+30)))
                ctx.stroke(rim, with: .color(Color(hex: 0x744418)), lineWidth: 2)
            }
            let middle = Path(ellipseIn: CGRect(x: 26, y: 17, width: 48, height: 17))
            ctx.stroke(middle, with: .color(Color(hex: 0xB8752B)), lineWidth: 3)
            var line = Path()
            line.move(to: CGPoint(x: 25, y: 89))
            line.addLine(to: CGPoint(x: 46, y: 70))
            line.addLine(to: CGPoint(x: 60, y: 80))
            line.addLine(to: CGPoint(x: 90, y: 49))
            line.move(to: CGPoint(x: 70, y: 49))
            line.addLine(to: CGPoint(x: 90, y: 49))
            line.addLine(to: CGPoint(x: 90, y: 69))
            for (w, c) in [(CGFloat(17),Color.ink),(CGFloat(8),Color.leaf)] {
                ctx.stroke(line, with: .color(c), style: StrokeStyle(lineWidth: w, lineCap: .round, lineJoin: .round))
            }
        }.aspectRatio(1, contentMode: .fit).environment(\.layoutDirection, .leftToRight).accessibilityHidden(true)
    }
}
