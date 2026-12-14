#if canImport(Cocoa)
import Cocoa
#else
import Foundation
#endif

extension NSColor {
    /// `NSColor(hex: 0xe2683c)`
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xff) / 255, green: CGFloat((hex >> 8) & 0xff) / 255,
                  blue: CGFloat(hex & 0xff) / 255, alpha: alpha)
    }
}

// MARK: - Vector helpers

enum Draw {
    /// Ellipse centred on (cx, cy), with optional fill and outline.
    static func ellipse(_ g: CGContext, _ cx: CGFloat, _ cy: CGFloat, _ w: CGFloat, _ h: CGFloat,
                        fill: NSColor?, stroke: NSColor? = nil, width: CGFloat = 3) {
        let r = CGRect(x: cx - w / 2, y: cy - h / 2, width: w, height: h)
        if let fill { g.setFillColor(fill.cgColor); g.fillEllipse(in: r) }
        if let stroke { g.setStrokeColor(stroke.cgColor); g.setLineWidth(width); g.strokeEllipse(in: r) }
    }

    /// Text centred on a point.
    static func text(_ s: String, at p: CGPoint, size: CGFloat, color: NSColor, weight: NSFont.Weight = .bold) {
        #if canImport(Cocoa)
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color]
        let str = s as NSString
        let sz = str.size(withAttributes: attrs)
        str.draw(at: CGPoint(x: p.x - sz.width / 2, y: p.y - sz.height / 2), withAttributes: attrs)
        #elseif os(Windows)
        CGContext.current?.drawTextCentered(s, at: p, size: size, color: color, weight: weight)
        #endif
    }

    static func text(in g: CGContext, _ s: String, at p: CGPoint, size: CGFloat, color: NSColor, weight: NSFont.Weight = .bold) {
        #if canImport(Cocoa)
        text(s, at: p, size: size, color: color, weight: weight)
        #elseif os(Windows)
        g.drawTextCentered(s, at: p, size: size, color: color, weight: weight)
        #elseif os(Linux)
        g.showText(s, at: p, size: size, color: color.cgColor, weight: weight)
        #endif
    }

    #if os(Linux)
    static func text(_ s: String, in g: CGContext, at p: CGPoint, size: CGFloat, color: NSColor, weight: NSFont.Weight = .bold) {
        g.showText(s, at: p, size: size, color: color.cgColor, weight: weight)
    }
    #endif
}

// MARK: - Pixel art

/// A 40 x 50 pixel grid that fills the 200 x 250 canvas at 5 points per pixel.
/// y grows upward and (0, 0) is the bottom-left pixel. Build a frame, then call `render`.
struct PixelCanvas {
    static let w = 40, h = 50
    static let pixelSize: CGFloat = 5
    var px = [UInt32](repeating: 0, count: w * h)   // 0 = empty

    mutating func set(_ x: Int, _ y: Int, _ c: UInt32) {
        if x >= 0, x < Self.w, y >= 0, y < Self.h { px[y * Self.w + x] = c | 0xFF00_0000 }
    }

    mutating func hline(_ x0: Int, _ x1: Int, _ y: Int, _ c: UInt32) {
        guard x0 <= x1 else { return }
        for x in x0...x1 { set(x, y, c) }
    }

    /// Filled ellipse limited to the given rows: every pixel whose centre is inside is set.
    mutating func ellipse(cx: Double, cy: Double, rx: Double, ry: Double, rows: ClosedRange<Int>, _ c: UInt32) {
        for y in rows {
            let dy = (Double(y) + 0.5 - cy) / ry
            guard abs(dy) <= 1 else { continue }
            let hw = rx * (1 - dy * dy).squareRoot()
            for x in Int((cx - hw).rounded(.down))...Int((cx + hw).rounded(.up)) {
                let dx = (Double(x) + 0.5 - cx) / rx
                if dx * dx + dy * dy <= 1 { set(x, y, c) }
            }
        }
    }

    /// Stamps a sprite. Rows are listed top to bottom and start at row `top`;
    /// each character is looked up in `palette` (characters not in it are transparent).
    /// `mirror` draws leftward from x.
    mutating func sprite(_ rows: [String], x: Int, top: Int, mirror: Bool = false, palette: [Character: UInt32]) {
        for (i, row) in rows.enumerated() {
            for (j, ch) in row.enumerated() {
                if let c = palette[ch] { set(mirror ? x - j : x + j, top - i, c) }
            }
        }
    }

    func render(in g: CGContext) {
        g.saveGState()
        g.setShouldAntialias(false)
        let ps = Self.pixelSize
        for y in 0..<Self.h {
            for x in 0..<Self.w {
                let c = px[y * Self.w + x]
                guard c != 0 else { continue }
                g.setFillColor(NSColor(hex: c & 0xFF_FFFF).cgColor)
                g.fill(CGRect(x: CGFloat(x) * ps, y: CGFloat(y) * ps, width: ps, height: ps))
            }
        }
        g.restoreGState()
    }

    /// Draws a "#" sprite straight to the context with transparency: good for particles that fade out.
    static func blit(_ g: CGContext, _ rows: [String], x: Int, top: Int, color: UInt32, alpha: CGFloat) {
        g.saveGState()
        g.setShouldAntialias(false)
        g.setFillColor(NSColor(hex: color, alpha: alpha).cgColor)
        for (i, row) in rows.enumerated() {
            for (j, ch) in row.enumerated() where ch == "#" {
                g.fill(CGRect(x: CGFloat(x + j) * pixelSize, y: CGFloat(top - i) * pixelSize, width: pixelSize, height: pixelSize))
            }
        }
        g.restoreGState()
    }
}
