// The part of CoreGraphics and AppKit that the pets and choreography draw with, rebuilt on cairo,
// so the same drawing code runs on Linux. Only what the shared code uses is here: add to it when a
// pet needs something new. Coordinates match CoreGraphics: origin at the bottom left, y up.

#if os(Linux)
import CGtk
import Foundation
import Glibc

typealias CFTimeInterval = Double

/// Seconds on a monotonic clock, like QuartzCore's.
func CACurrentMediaTime() -> CFTimeInterval {
    var now = timespec()
    clock_gettime(CLOCK_MONOTONIC, &now)
    return Double(now.tv_sec) + Double(now.tv_nsec) / 1e9
}

// MARK: - Geometry

struct CGAffineTransform: Equatable {
    var a, b, c, d, tx, ty: CGFloat

    init(a: CGFloat, b: CGFloat, c: CGFloat, d: CGFloat, tx: CGFloat, ty: CGFloat) {
        (self.a, self.b, self.c, self.d, self.tx, self.ty) = (a, b, c, d, tx, ty)
    }

    static let identity = CGAffineTransform(a: 1, b: 0, c: 0, d: 1, tx: 0, ty: 0)
    var isIdentity: Bool { self == .identity }

    init(translationX x: CGFloat, y: CGFloat) { self.init(a: 1, b: 0, c: 0, d: 1, tx: x, ty: y) }
    init(scaleX x: CGFloat, y: CGFloat) { self.init(a: x, b: 0, c: 0, d: y, tx: 0, ty: 0) }
    init(rotationAngle angle: CGFloat) {
        self.init(a: cos(angle), b: sin(angle), c: -sin(angle), d: cos(angle), tx: 0, ty: 0)
    }

    /// `self` first, then `t`.
    func concatenating(_ t: CGAffineTransform) -> CGAffineTransform {
        CGAffineTransform(a: a * t.a + b * t.c, b: a * t.b + b * t.d,
                          c: c * t.a + d * t.c, d: c * t.b + d * t.d,
                          tx: tx * t.a + ty * t.c + t.tx, ty: tx * t.b + ty * t.d + t.ty)
    }

    func translatedBy(x: CGFloat, y: CGFloat) -> CGAffineTransform {
        CGAffineTransform(translationX: x, y: y).concatenating(self)
    }

    func scaledBy(x: CGFloat, y: CGFloat) -> CGAffineTransform {
        CGAffineTransform(scaleX: x, y: y).concatenating(self)
    }

    func rotated(by angle: CGFloat) -> CGAffineTransform {
        CGAffineTransform(rotationAngle: angle).concatenating(self)
    }

    func inverted() -> CGAffineTransform {
        let det = a * d - b * c
        guard det != 0 else { return self }
        return CGAffineTransform(a: d / det, b: -b / det, c: -c / det, d: a / det,
                                 tx: (c * ty - d * tx) / det, ty: (b * tx - a * ty) / det)
    }
}

extension CGPoint {
    func applying(_ t: CGAffineTransform) -> CGPoint {
        CGPoint(x: t.a * x + t.c * y + t.tx, y: t.b * x + t.d * y + t.ty)
    }
}

// MARK: - Colour

final class CGColor {
    let red, green, blue, alpha: CGFloat
    init(red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat) {
        (self.red, self.green, self.blue, self.alpha) = (red, green, blue, alpha)
    }
}

class NSColor {
    let cgColor: CGColor

    init(srgbRed red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat) {
        cgColor = CGColor(red: red, green: green, blue: blue, alpha: alpha)
    }

    convenience init(white: CGFloat, alpha: CGFloat) {
        self.init(srgbRed: white, green: white, blue: white, alpha: alpha)
    }

    static let white = NSColor(white: 1, alpha: 1)
    static let black = NSColor(white: 0, alpha: 1)
    static let clear = NSColor(white: 0, alpha: 0)
    static let systemPink = NSColor(srgbRed: 1.0, green: 0.176, blue: 0.333, alpha: 1)
    static let systemGreen = NSColor(srgbRed: 0.204, green: 0.780, blue: 0.349, alpha: 1)
}

/// Font weights accepted by `Draw.text`.
enum NSFont {
    enum Weight { case regular, medium, semibold, bold }
}

// MARK: - Drawing context

enum CGLineCap { case butt, round, square }
enum CGLineJoin { case miter, round, bevel }
enum CGPathDrawingMode { case fill, stroke, fillStroke }
enum CGInterpolationQuality { case none, low, medium, high, `default` }
enum CGColorSpace {}
enum CGImageAlphaInfo: UInt32 { case premultipliedLast = 1 }
func CGColorSpaceCreateDeviceRGB() -> CGColorSpace? { nil }

/// A finished bitmap from `CGContext.makeImage()`, PNG file, or RGBA pixel buffer.
final class CGImage {
    let surface: OpaquePointer
    let width: Int, height: Int
    init(surface: OpaquePointer, width: Int, height: Int) {
        (self.surface, self.width, self.height) = (surface, width, height)
    }
    deinit { cairo_surface_destroy(surface) }

    /// Loads a PNG file into a Cairo image surface.
    static func fromPNG(url: URL) -> CGImage? {
        guard let surface = cairo_image_surface_create_from_png(url.path) else { return nil }
        guard cairo_surface_status(surface) == CAIRO_STATUS_SUCCESS else {
            cairo_surface_destroy(surface)
            return nil
        }
        let width = Int(cairo_image_surface_get_width(surface))
        let height = Int(cairo_image_surface_get_height(surface))
        guard width > 0, height > 0 else {
            cairo_surface_destroy(surface)
            return nil
        }
        return CGImage(surface: surface, width: width, height: height)
    }

    /// Creates a Cairo `CAIRO_FORMAT_ARGB32` image from tightly-packed premultiplied RGBA8 wire bytes.
    static func fromRGBA(width: Int, height: Int, data: Data) -> CGImage? {
        guard width > 0, height > 0, data.count == width * height * 4 else { return nil }
        guard let surface = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, Int32(width), Int32(height)) else {
            return nil
        }
        guard cairo_surface_status(surface) == CAIRO_STATUS_SUCCESS else {
            cairo_surface_destroy(surface)
            return nil
        }
        cairo_surface_flush(surface)
        guard let dstPtr = cairo_image_surface_get_data(surface) else {
            cairo_surface_destroy(surface)
            return nil
        }
        let stride = Int(cairo_image_surface_get_stride(surface))
        data.withUnsafeBytes { raw in
            guard let src = raw.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return }
            for y in 0..<height {
                let dstRow = UnsafeMutableRawPointer(dstPtr)
                    .advanced(by: y * stride)
                    .assumingMemoryBound(to: UInt32.self)
                let srcRowOffset = y * width * 4
                for x in 0..<width {
                    let i = srcRowOffset + x * 4
                    let r = UInt32(src[i])
                    let g = UInt32(src[i + 1])
                    let b = UInt32(src[i + 2])
                    let a = UInt32(src[i + 3])
                    // Cairo ARGB32 stores each pixel as a native-endian 32-bit 0xAARRGGBB word (BGRA on little-endian).
                    dstRow[x] = (a << 24) | (r << 16) | (g << 8) | b
                }
            }
        }
        cairo_surface_mark_dirty(surface)
        return CGImage(surface: surface, width: width, height: height)
    }

    /// Exports this Cairo image surface as tightly-packed premultiplied RGBA8 bytes.
    func copyRGBA() -> Data? {
        CGContext.copyRGBA(from: surface, width: width, height: height)
    }
}

/// A CoreGraphics-style context drawing through cairo.
final class CGContext {
    let cairo: OpaquePointer
    private let surface: OpaquePointer?   // set for offscreen bitmaps this context owns
    private let size: (width: Int, height: Int)
    private var fill = CGColor(red: 0, green: 0, blue: 0, alpha: 1)
    private var stroke = CGColor(red: 0, green: 0, blue: 0, alpha: 1)
    private var alpha: CGFloat = 1
    private var saved: [(CGColor, CGColor, CGInterpolationQuality, CGFloat)] = []
    var interpolationQuality = CGInterpolationQuality.default
    var width: Int { size.width }
    var height: Int { size.height }

    /// Wraps a cairo context whose device space is `height` pixels tall, flipping it so y points up.
    init(cairo: OpaquePointer, height: Double) {
        self.cairo = cairo
        surface = nil
        size = (0, Int(height))
        cairo_reference(cairo)
        cairo_translate(cairo, 0, height)
        cairo_scale(cairo, 1, -1)
    }

    /// An offscreen RGBA bitmap, like CoreGraphics' bitmap contexts. The arguments after the size are ignored.
    init?(data: UnsafeMutableRawPointer?, width: Int, height: Int, bitsPerComponent: Int, bytesPerRow: Int,
          space: CGColorSpace?, bitmapInfo: UInt32) {
        guard width > 0, height > 0,
              let s = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, Int32(width), Int32(height)) else { return nil }
        guard cairo_surface_status(s) == CAIRO_STATUS_SUCCESS else {
            cairo_surface_destroy(s)
            return nil
        }
        surface = s
        size = (width, height)
        cairo = cairo_create(s)
        cairo_translate(cairo, 0, Double(height))
        cairo_scale(cairo, 1, -1)
    }

    deinit {
        cairo_destroy(cairo)
        if let surface { cairo_surface_destroy(surface) }
    }

    func saveGState() {
        cairo_save(cairo)
        saved.append((fill, stroke, interpolationQuality, alpha))
    }

    func restoreGState() {
        cairo_restore(cairo)
        if let last = saved.popLast() { (fill, stroke, interpolationQuality, alpha) = last }
    }

    func setFillColor(_ color: CGColor) { fill = color }
    func setStrokeColor(_ color: CGColor) { stroke = color }
    func setAlpha(_ value: CGFloat) { alpha = max(0, min(1, value)) }
    func setLineWidth(_ width: CGFloat) { cairo_set_line_width(cairo, width) }

    func clip(to rect: CGRect) {
        cairo_new_path(cairo)
        cairo_rectangle(cairo, rect.minX, rect.minY, rect.width, rect.height)
        cairo_clip(cairo)
    }

    func setLineCap(_ cap: CGLineCap) {
        cairo_set_line_cap(cairo, cap == .round ? CAIRO_LINE_CAP_ROUND : cap == .square ? CAIRO_LINE_CAP_SQUARE : CAIRO_LINE_CAP_BUTT)
    }

    func setLineJoin(_ join: CGLineJoin) {
        cairo_set_line_join(cairo, join == .round ? CAIRO_LINE_JOIN_ROUND : join == .bevel ? CAIRO_LINE_JOIN_BEVEL : CAIRO_LINE_JOIN_MITER)
    }

    func setShouldAntialias(_ on: Bool) {
        cairo_set_antialias(cairo, on ? CAIRO_ANTIALIAS_DEFAULT : CAIRO_ANTIALIAS_NONE)
    }

    // Transforms

    func translateBy(x: CGFloat, y: CGFloat) { cairo_translate(cairo, x, y) }
    func scaleBy(x: CGFloat, y: CGFloat) { cairo_scale(cairo, x, y) }
    func rotate(by angle: CGFloat) { cairo_rotate(cairo, angle) }

    func concatenate(_ t: CGAffineTransform) {
        var m = cairo_matrix_t(xx: t.a, yx: t.b, xy: t.c, yy: t.d, x0: t.tx, y0: t.ty)
        cairo_transform(cairo, &m)
    }

    // Paths

    func beginPath() { cairo_new_path(cairo) }
    func move(to p: CGPoint) { cairo_move_to(cairo, p.x, p.y) }
    func addLine(to p: CGPoint) { cairo_line_to(cairo, p.x, p.y) }
    func closePath() { cairo_close_path(cairo) }

    func addLines(between points: [CGPoint]) {
        guard let first = points.first else { return }
        cairo_move_to(cairo, first.x, first.y)
        for p in points.dropFirst() { cairo_line_to(cairo, p.x, p.y) }
    }

    func addQuadCurve(to end: CGPoint, control: CGPoint) {
        var x = 0.0, y = 0.0
        cairo_get_current_point(cairo, &x, &y)
        cairo_curve_to(cairo, x + 2 / 3 * (control.x - x), y + 2 / 3 * (control.y - y),
                       end.x + 2 / 3 * (control.x - end.x), end.y + 2 / 3 * (control.y - end.y), end.x, end.y)
    }

    func addCurve(to end: CGPoint, control1: CGPoint, control2: CGPoint) {
        cairo_curve_to(cairo, control1.x, control1.y, control2.x, control2.y, end.x, end.y)
    }

    func addRect(_ r: CGRect) { cairo_rectangle(cairo, r.minX, r.minY, r.width, r.height) }

    func addEllipse(in r: CGRect) {
        guard r.width > 0, r.height > 0 else { return }
        cairo_save(cairo)
        cairo_translate(cairo, r.midX, r.midY)
        cairo_scale(cairo, r.width / 2, r.height / 2)
        cairo_new_sub_path(cairo)
        cairo_arc(cairo, 0, 0, 1, 0, 2 * .pi)
        cairo_close_path(cairo)
        cairo_restore(cairo)
    }

    private func use(_ c: CGColor) { cairo_set_source_rgba(cairo, c.red, c.green, c.blue, c.alpha * alpha) }

    func fillPath() { use(fill); cairo_fill(cairo) }
    func strokePath() { use(stroke); cairo_stroke(cairo) }

    func drawPath(using mode: CGPathDrawingMode) {
        switch mode {
        case .fill: fillPath()
        case .stroke: strokePath()
        case .fillStroke: use(fill); cairo_fill_preserve(cairo); strokePath()
        }
    }

    // Shapes

    func fill(_ r: CGRect) { cairo_new_path(cairo); addRect(r); fillPath() }
    func stroke(_ r: CGRect) { cairo_new_path(cairo); addRect(r); strokePath() }
    func fillEllipse(in r: CGRect) { cairo_new_path(cairo); addEllipse(in: r); fillPath() }
    func strokeEllipse(in r: CGRect) { cairo_new_path(cairo); addEllipse(in: r); strokePath() }

    func clear(_ r: CGRect) {
        cairo_save(cairo)
        cairo_set_operator(cairo, CAIRO_OPERATOR_CLEAR)
        cairo_new_path(cairo)
        addRect(r)
        cairo_fill(cairo)
        cairo_restore(cairo)
    }

    // Bitmaps

    func makeImage() -> CGImage? {
        guard let surface,
              let copy = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, Int32(size.width), Int32(size.height)) else { return nil }
        cairo_surface_flush(surface)
        let cr = cairo_create(copy)
        cairo_set_source_surface(cr, surface, 0, 0)
        cairo_paint(cr)
        cairo_destroy(cr)
        return CGImage(surface: copy, width: size.width, height: size.height)
    }

    /// Exports an offscreen bitmap context as tightly-packed premultiplied RGBA8 bytes.
    func copyRGBA() -> Data? {
        guard let surface else { return nil }
        return Self.copyRGBA(from: surface, width: size.width, height: size.height)
    }

    fileprivate static func copyRGBA(from surface: OpaquePointer, width: Int, height: Int) -> Data? {
        guard width > 0, height > 0 else { return nil }
        cairo_surface_flush(surface)
        guard let srcPtr = cairo_image_surface_get_data(surface) else { return nil }
        let stride = Int(cairo_image_surface_get_stride(surface))
        var out = [UInt8](repeating: 0, count: width * height * 4)
        for y in 0..<height {
            let row = UnsafeRawPointer(srcPtr)
                .advanced(by: y * stride)
                .assumingMemoryBound(to: UInt32.self)
            let rowOffset = y * width * 4
            for x in 0..<width {
                let px = row[x]
                let idx = rowOffset + x * 4
                out[idx] = UInt8((px >> 16) & 0xFF)
                out[idx + 1] = UInt8((px >> 8) & 0xFF)
                out[idx + 2] = UInt8(px & 0xFF)
                out[idx + 3] = UInt8((px >> 24) & 0xFF)
            }
        }
        return Data(out)
    }

    /// Draws a bitmap upright into `rect`.
    func draw(_ image: CGImage, in rect: CGRect) {
        guard image.width > 0, image.height > 0, rect.width > 0, rect.height > 0, alpha > 0 else { return }
        cairo_save(cairo)
        cairo_translate(cairo, rect.minX, rect.maxY)
        cairo_scale(cairo, rect.width / CGFloat(image.width), -rect.height / CGFloat(image.height))
        cairo_set_source_surface(cairo, image.surface, 0, 0)
        if interpolationQuality == .none {
            cairo_pattern_set_filter(cairo_get_source(cairo), CAIRO_FILTER_NEAREST)
        }
        cairo_new_path(cairo)
        cairo_rectangle(cairo, 0, 0, Double(image.width), Double(image.height))
        cairo_clip(cairo)
        cairo_paint_with_alpha(cairo, alpha)
        cairo_restore(cairo)
    }

    /// Draws a sub-rectangle (in top-down image pixel coordinates) upright into `dst` (Y-up canvas coordinates).
    func drawSprite(_ image: CGImage, in dst: CGRect, from srcTopDown: CGRect, alpha spriteAlpha: CGFloat) {
        let effectiveAlpha = max(0, min(1, spriteAlpha * alpha))
        guard effectiveAlpha > 0,
              srcTopDown.width > 0, srcTopDown.height > 0,
              dst.width > 0, dst.height > 0 else { return }
        cairo_save(cairo)
        cairo_new_path(cairo)
        cairo_rectangle(cairo, dst.minX, dst.minY, dst.width, dst.height)
        cairo_clip(cairo)
        cairo_translate(cairo, dst.minX, dst.maxY)
        cairo_scale(cairo, dst.width / srcTopDown.width, -dst.height / srcTopDown.height)
        cairo_set_source_surface(cairo, image.surface, -srcTopDown.minX, -srcTopDown.minY)
        if interpolationQuality == .none {
            cairo_pattern_set_filter(cairo_get_source(cairo), CAIRO_FILTER_NEAREST)
        }
        cairo_paint_with_alpha(cairo, effectiveAlpha)
        cairo_restore(cairo)
    }

    /// Writes an offscreen bitmap to a PNG file.
    func writePNG(to path: String) -> Bool {
        guard let surface else { return false }
        cairo_surface_flush(surface)
        return cairo_surface_write_to_png(surface, path) == CAIRO_STATUS_SUCCESS
    }

    /// Centred text. Used by `Draw.text`.
    func showText(_ s: String, at p: CGPoint, size: CGFloat, color: CGColor, weight: NSFont.Weight) {
        cairo_save(cairo)
        cairo_select_font_face(cairo, "Sans", CAIRO_FONT_SLANT_NORMAL,
                               weight == .regular ? CAIRO_FONT_WEIGHT_NORMAL : CAIRO_FONT_WEIGHT_BOLD)
        cairo_set_font_size(cairo, size)
        var extents = cairo_text_extents_t()
        cairo_text_extents(cairo, s, &extents)
        cairo_translate(cairo, p.x, p.y)
        cairo_scale(cairo, 1, -1)   // text reads upright in the flipped space
        cairo_move_to(cairo, -extents.width / 2 - extents.x_bearing, -extents.height / 2 - extents.y_bearing)
        use(color)
        cairo_show_text(cairo, s)
        cairo_restore(cairo)
    }
}
#endif
