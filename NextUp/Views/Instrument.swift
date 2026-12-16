import SwiftUI

extension AmbientLight {
    var digitColor: Color? {
        rgb.map { Color(.sRGB, red: $0.x, green: $0.y, blue: $0.z) }
    }
}

enum Instrument {
    static let ivory = Color(hex: "FFF4DF")
    static let muted = Color(hex: "C6C3B9")
    static let amber = Color(hex: "FFB248")
    static let mint = Color(hex: "78FFCE")
    static let caseColor = Color(hex: "0A0C0C")
}

/// A segmented display drawn in a 68 × 100 design grid per digit.
/// Chamfered ends leave a narrow, consistent insulating gap at the junctions.
struct Counter: View {
    let text: String
    let color: Color
    let effects: Bool
    var compactOnes = false
    var outlined = false

    static func numberWidth(_ text: String) -> Double {
        text.reduce(0.0) { $0 + ($1 == "1" ? 0.27 : 0.70) }
    }

    private static let masks: [Int] = [
        0x3F, 0x06, 0x5B, 0x4F, 0x66, 0x6D, 0x7D, 0x07, 0x7F, 0x6F
    ]

    private static let segments: [Path] = {
        func polygon(_ points: [(Double, Double)]) -> Path {
            var path = Path()
            path.addLines(points.map { CGPoint(x: $0.0, y: $0.1) })
            path.closeSubpath()
            return path
        }
        let top = polygon([(3,2),(5,0),(57,0),(59,2),(49,12),(13,12)])
        let upperLeft = polygon([(0,5),(2,3),(12,13),(12,42),(5,49),(0,44)])
        let bottom = CGAffineTransform(a: 1,b: 0,c: 0,d: -1,tx: 0,ty: 100)
        let right = CGAffineTransform(a: -1,b: 0,c: 0,d: 1,tx: 62,ty: 0)
        let upperRight = upperLeft.applying(right)
        return [
            top, upperRight, upperRight.applying(bottom), top.applying(bottom),
            upperLeft.applying(bottom), upperLeft,
            polygon([(6,50),(12,44),(50,44),(56,50),(50,56),(12,56)])
        ]
    }()

    var body: some View {
        Canvas { context, size in
            let width = compactOnes ? Self.numberWidth(text) * 100 - 2 : text.reduce(-2.0) { $0 + ($1 == ":" ? 27.0 : 70.0) }
            let scale = min(size.width / width, size.height / 100)
            guard scale > 0 else { return }
            context.translateBy(x: (size.width - width * scale) / 2, y: (size.height - 100 * scale) / 2)
            context.scaleBy(x: scale, y: scale)
            context.concatenate(CGAffineTransform(a: 1, b: 0, c: -0.06, d: 1, tx: 6, ty: 0))
            var lit = Path()
            var unlit = Path()
            var x = 0.0
            for char in text {
                if char == ":" {
                    for y in [24.0, 63.0] {
                        lit.addRoundedRect(in: CGRect(x: x + 3, y: y, width: 13, height: 13), cornerSize: CGSize(width: 2, height: 2))
                    }
                    x += 27
                } else if let number = char.wholeNumberValue {
                    let narrow = compactOnes && number == 1
                    if narrow { x -= 43 }
                    let transform = CGAffineTransform(translationX: x, y: 0)
                    for (i, segment) in Self.segments.enumerated() {
                        if Self.masks[number] & (1 << i) != 0 {
                            lit.addPath(segment, transform: transform)
                        } else if !narrow {
                            unlit.addPath(segment, transform: transform)
                        }
                    }
                    x += 70
                }
            }
            func drawSegments(_ canvas: inout GraphicsContext) {
                if outlined {
                    // Stroke inside the segment to keep the gaps between digits open.
                    canvas.clip(to: lit)
                    canvas.stroke(lit, with: .color(color), style: StrokeStyle(lineWidth: 5, lineJoin: .round))
                } else {
                    canvas.fill(lit, with: .color(color))
                }
            }
            if effects {
                context.fill(unlit, with: .color(color.opacity(0.055)))
                context.drawLayer { layer in
                    layer.addFilter(.shadow(color: color.opacity(0.45), radius: 5 * scale, options: .shadowOnly))
                    drawSegments(&layer)
                }
            }
            drawSegments(&context)
        }
        .accessibilityHidden(true)
    }
}

struct Scanlines: View {
    @Environment(\.colorSchemeContrast) private var contrast
    var body: some View {
        if contrast != .increased {
            Canvas { context, size in
                var lines = Path()
                for y in stride(from: 0.0, to: size.height, by: 3.0) {
                    lines.addRect(CGRect(x: 0, y: y, width: size.width, height: 0.75))
                }
                context.fill(lines, with: .color(.black.opacity(0.15)))
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}


/// Unit labels stay smaller than the segmented numbers and share their baseline.
struct DurationDisplay: View {
    let reading: CounterReading
    let color: Color
    let effects: Bool
    var outlined = false

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            switch reading {
            case .precise:
                Counter(text: reading.label, color: color, effects: effects, outlined: outlined)
            case let .coarse(hours, minutes):
                let parts = [(hours, "h"), (minutes, "min")].filter { $0.0 > 0 }
                let ratio = parts.reduce(0.0) { sum, part in
                    sum + Counter.numberWidth(String(part.0)) + (part.1 == "h" ? 0.34 : 0.76)
                } + (parts.count == 2 ? 0.21 : 0)
                let height = min(size.height, size.width / ratio)
                HStack(alignment: .bottom, spacing: height * 0.21) {
                    ForEach(parts, id: \.1) { value, unit in
                        HStack(alignment: .bottom, spacing: height * 0.08) {
                            Counter(text: String(value), color: color, effects: effects, compactOnes: true, outlined: outlined)
                                .frame(width: height * Counter.numberWidth(String(value)), height: height)
                            Text(unit)
                                .font(.system(size: height * 0.34, weight: .semibold, design: .rounded))
                                .foregroundStyle(color)
                                .lineLimit(1)
                                .fixedSize()
                                .padding(.bottom, -height * 0.065)
                        }
                    }
                }
                .frame(width: size.width, height: size.height)
            }
        }
    }
}
