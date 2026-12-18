import AppKit
import CoreText

/// Only visible changes should trigger a redraw of the Dock tile.
struct DockFace: Equatable {
    enum Tone { case upcoming, live, pending, stale }
    let label: String?
    let tone: Tone
    let supply: PowerSupply

    init(state: DockState, supply: PowerSupply) {
        self.supply = supply
        label = state.countdown?.label
        if state.stale { tone = .stale }
        else if state.countdown?.live == true { tone = .live }
        else if state.countdown?.unconfirmed == true { tone = .pending }
        else { tone = .upcoming }
    }

    private var phosphor: NSColor {
        switch tone {
        case .upcoming: return NSColor(srgbRed: 0.25, green: 0.94, blue: 1, alpha: 1)
        case .live: return NSColor(srgbRed: 0.65, green: 1, blue: 0.38, alpha: 1)
        case .pending: return NSColor(srgbRed: 1, green: 0.62, blue: 0.87, alpha: 1)
        case .stale: return NSColor(srgbRed: 1, green: 0.54, blue: 0.35, alpha: 1)
        }
    }

    func image() -> CGImage? {
        guard let rgb = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: 512, height: 512, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: rgb, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.scaleBy(x: 2, y: 2)
        let face = CGRect(x: 11, y: 11, width: 234, height: 234)
        context.saveGState()
        context.addPath(CGPath(roundedRect: face, cornerWidth: 54, cornerHeight: 54, transform: nil))
        context.clip()
        let battery = supply == .battery
        let glass = battery ? NSColor(srgbRed: 0.06, green: 0.10, blue: 0.15, alpha: 1)
                            : NSColor(srgbRed: 0.004, green: 0.024, blue: 0.067, alpha: 1)
        context.setFillColor(glass.cgColor)
        context.fill(face)

        let glyphs = DockGlyphs(label: label, warning: tone == .stale)
        func light(_ path: CGPath, color: NSColor) {
            guard !path.isEmpty else { return }
            let ink = battery ? color.blended(withFraction: 0.27, of: glass) ?? color : color
            context.saveGState()
            context.setShadow(offset: .zero, blur: battery ? 9 : 16,
                              color: ink.withAlphaComponent(battery ? 0.26 : 0.67).cgColor)
            context.setFillColor(ink.cgColor)
            context.addPath(path)
            context.fillPath()
            context.restoreGState()
        }
        light(glyphs.digits, color: phosphor)
        light(glyphs.separator, color: NSColor(srgbRed: 1, green: 0.40, blue: 0.73, alpha: 1))

        // Fine static lines curve with the glass and blend together at small Dock sizes.
        context.setLineWidth(1.25)
        context.setStrokeColor(CGColor(gray: 0, alpha: battery ? 0.16 : 0.25))
        for row in -29...29 {
            let y = CGFloat(row) * 4.5
            context.move(to: CGPoint(x: 11, y: 128 + 0.9 * y))
            context.addQuadCurve(to: CGPoint(x: 245, y: 128 + 0.9 * y),
                                 control: CGPoint(x: 128, y: 128 + 1.1 * y))
        }
        context.strokePath()
        let origin = CGPoint(x: 72, y: 240)
        if let glare = CGGradient(colorsSpace: rgb, colors: [CGColor(gray: 1, alpha: 0.11),
                                                           CGColor(gray: 1, alpha: 0)] as CFArray, locations: nil) {
            context.drawRadialGradient(glare, startCenter: origin, startRadius: 0, endCenter: origin,
                                       endRadius: 155, options: [])
        }
        context.restoreGState()
        if supply == .charging { drawBolt(in: context) }
        return context.makeImage()
    }

    private func drawBolt(in context: CGContext) {
        // A dark keyline keeps the bolt readable over bright digits and the wallpaper.
        let bolt = CGMutablePath()
        bolt.addLines(between: [
            CGPoint(x: 235, y: 77), CGPoint(x: 197, y: 34), CGPoint(x: 217, y: 34),
            CGPoint(x: 207, y: 4), CGPoint(x: 247, y: 49), CGPoint(x: 226, y: 49)
        ])
        bolt.closeSubpath()
        context.setLineJoin(.round)
        context.setStrokeColor(CGColor(srgbRed: 0.02, green: 0.04, blue: 0.09, alpha: 1))
        context.setFillColor(CGColor(srgbRed: 1, green: 0.88, blue: 0.21, alpha: 1))
        context.setLineWidth(8)
        context.addPath(bolt)
        context.strokePath()
        context.addPath(bolt)
        context.fillPath()
    }
}

/// Work with visible outlines instead of typographic advances so even a narrow "1"
/// reaches the edge. Core Graphics uses a bottom-left origin throughout.
private struct DockGlyphs {
    let digits: CGPath
    let separator: CGPath

    init(label: String?, warning: Bool) {
        let main = CGMutablePath(), accent = CGMutablePath()
        guard let label else {
            if warning {
                main.addRoundedRect(in: CGRect(x: 109, y: 100, width: 38, height: 116),
                                    cornerWidth: 16, cornerHeight: 16)
                main.addEllipse(in: CGRect(x: 107, y: 41, width: 42, height: 42))
                digits = main
            } else {
                main.addLines(between: [CGPoint(x: 50, y: 128), CGPoint(x: 103, y: 75), CGPoint(x: 204, y: 184)])
                digits = main.copy(strokingWithWidth: 32, lineCap: .round, lineJoin: .round, miterLimit: 1)
            }
            separator = accent
            return
        }

        // Lay out the ink on a 216 x 200 grid before bending it around the center.
        if let unit = label.firstIndex(of: "H") {
            let whole = unit == label.index(before: label.endIndex)
            Self.fit(label[..<unit], in: CGRect(x: 0, y: 0, width: whole ? 160 : 65, height: 200), into: main)
            Self.fit("H", in: CGRect(x: whole ? 178 : 71, y: 65, width: whole ? 38 : 23, height: 70), into: accent)
            if !whole {
                Self.fit(label[label.index(after: unit)...], in: CGRect(x: 100, y: 0, width: 116, height: 200), into: main)
            }
        } else if let colon = label.firstIndex(of: ":") {
            Self.fit(label[..<colon], in: CGRect(x: 0, y: 0, width: 60, height: 200), into: main)
            for y in [49, 119] { accent.addEllipse(in: CGRect(x: 67, y: y, width: 19, height: 32)) }
            Self.fit(label[label.index(after: colon)...], in: CGRect(x: 92, y: 0, width: 124, height: 200), into: main)
        } else {
            Self.fit(label[...], in: CGRect(x: 0, y: 0, width: 216, height: 200), into: main)
        }
        let numbers = Self.bent(main), unit = Self.bent(accent)
        let bounds = numbers.boundingBoxOfPath.union(unit.boundingBoxOfPath)
        // Overscan a couple of points, then clip once to the rounded glass.
        var fit = CGAffineTransform(translationX: 128, y: 128)
            .scaledBy(x: 239 / bounds.width, y: 238 / bounds.height)
            .translatedBy(x: -bounds.midX, y: -bounds.midY)
        digits = numbers.copy(using: &fit) ?? numbers
        separator = unit.copy(using: &fit) ?? unit
    }

    private static func fit(_ text: Substring, in rect: CGRect, into path: CGMutablePath) {
        let font = NSFont.systemFont(ofSize: 200, weight: .heavy) as CTFont
        let shapes = text.utf16.compactMap { code -> CGPath? in
            var character = code, glyph: CGGlyph = 0
            guard CTFontGetGlyphsForCharacters(font, &character, &glyph, 1) else { return nil }
            return CTFontCreatePathForGlyph(font, glyph, nil)
        }
        let gap: CGFloat = rect.width > 150 ? 9 : 6
        let width = shapes.reduce(0) { $0 + $1.boundingBoxOfPath.width }
        guard width > 0 else { return }
        let scale = (rect.width - CGFloat(shapes.count - 1) * gap) / width
        var x = rect.minX
        for shape in shapes {
            let box = shape.boundingBoxOfPath
            let transform = CGAffineTransform(translationX: x, y: rect.minY)
                .scaledBy(x: scale, y: rect.height / box.height)
                .translatedBy(x: -box.minX, y: -box.minY)
            path.addPath(shape, transform: transform)
            x += box.width * scale + gap
        }
    }

    private static func bent(_ path: CGPath) -> CGPath {
        let result = CGMutablePath()
        func warp(_ point: CGPoint) -> CGPoint {
            let x = (point.x - 108) / 108, y = (point.y - 100) / 100
            return CGPoint(x: 108 * x / (1 + 0.074 * y * y), y: 100 * y / (1 + 0.165 * x * x))
        }
        var last = CGPoint.zero, start = CGPoint.zero
        // Subdivide straight stems too, otherwise only the curved glyphs would bend.
        func line(to end: CGPoint) {
            let dx = end.x - last.x, dy = end.y - last.y
            let count = max(1, Int(ceil(hypot(dx, dy) / 7)))
            for step in 1...count {
                let t = CGFloat(step) / CGFloat(count)
                result.addLine(to: warp(CGPoint(x: last.x + t * dx, y: last.y + t * dy)))
            }
            last = end
        }
        path.flattened(threshold: 0.12).applyWithBlock { element in
            switch element.pointee.type {
            case .moveToPoint:
                start = element.pointee.points[0]
                last = start
                result.move(to: warp(start))
            case .addLineToPoint: line(to: element.pointee.points[0])
            case .closeSubpath:
                line(to: start)
                result.closeSubpath()
            default: break // Flattening has already converted curves to lines.
            }
        }
        return result
    }
}
