import SwiftUI

enum HUDTheme {
    static let background = Color(hex: "#070A10")
    static let surface = Color(hex: "#0E1420")
    static let surfaceElevated = Color(hex: "#151D2E")
    static let cyan = Color(hex: "#00F0FF")
    static let amber = Color(hex: "#FFB800")
    static let magenta = Color(hex: "#FF2E93")
    static let acid = Color(hex: "#39FF14")
    static let textPrimary = Color(hex: "#E8F6FF")
    static let textSecondary = Color(hex: "#8AA1B8")
    static let border = cyan.opacity(0.28)
    static let borderMuted = Color.white.opacity(0.12)

    static func accent(for peer: NearbyPeer) -> Color {
        if peer.isStealth {
            return magenta
        }
        return Color(hex: peer.profile?.accentHex ?? "#00F0FF")
    }
}

extension Color {
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r, g, b: UInt64
        switch cleaned.count {
        case 6:
            (r, g, b) = ((int >> 16) & 0xFF, (int >> 8) & 0xFF, int & 0xFF)
        default:
            (r, g, b) = (0, 240, 255)
        }
        self.init(
            .sRGB,
            red: Double(r) / 255,
            green: Double(g) / 255,
            blue: Double(b) / 255,
            opacity: 1
        )
    }
}

struct CornerBrackets: Shape {
    var cornerLength: CGFloat = 14

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let l = min(cornerLength, min(rect.width, rect.height) / 2)

        // Top-left
        path.move(to: CGPoint(x: rect.minX, y: rect.minY + l))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.minX + l, y: rect.minY))

        // Top-right
        path.move(to: CGPoint(x: rect.maxX - l, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + l))

        // Bottom-left
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY - l))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX + l, y: rect.maxY))

        // Bottom-right
        path.move(to: CGPoint(x: rect.maxX - l, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - l))

        return path
    }
}

struct ScanConeShape: Shape {
    var halfAngleDegrees: Double

    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let radius = min(rect.width, rect.height) / 2
        let start = Angle(degrees: -90 - halfAngleDegrees)
        let end = Angle(degrees: -90 + halfAngleDegrees)

        var path = Path()
        path.move(to: center)
        path.addArc(center: center, radius: radius, startAngle: start, endAngle: end, clockwise: false)
        path.closeSubpath()
        return path
    }
}

struct TelemetryBadge: View {
    let text: String
    var color: Color = HUDTheme.cyan

    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .bold, design: .monospaced))
            .foregroundStyle(color)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(color.opacity(0.14), in: RoundedRectangle(cornerRadius: 4))
            .overlay(
                RoundedRectangle(cornerRadius: 4)
                    .stroke(color.opacity(0.45), lineWidth: 0.75)
            )
    }
}
