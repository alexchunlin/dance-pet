#if os(Windows)
import CWinPlatform
import Foundation
import ucrt

typealias CGFloat = Double
typealias CFTimeInterval = Double

func CACurrentMediaTime() -> CFTimeInterval {
    dpw_monotonic_seconds()
}

private enum WinGdiPlus {
    private static let initialized: Bool = dpw_gdiplus_init()
    static func ensureInitialized() {
        _ = initialized
    }
}

// MARK: - Geometry

struct CGPoint: Equatable, Hashable {
    var x: CGFloat
    var y: CGFloat

    static let zero = CGPoint(x: 0, y: 0)

    init(x: CGFloat, y: CGFloat) {
        self.x = x
        self.y = y
    }

    init(x: Int, y: Int) {
        self.x = CGFloat(x)
        self.y = CGFloat(y)
    }

    func applying(_ t: CGAffineTransform) -> CGPoint {
        CGPoint(
            x: t.a * x + t.c * y + t.tx,
            y: t.b * x + t.d * y + t.ty
        )
    }
}

struct CGSize: Equatable, Hashable {
    var width: CGFloat
    var height: CGFloat

    static let zero = CGSize(width: 0, height: 0)

    init(width: CGFloat, height: CGFloat) {
        self.width = width
        self.height = height
    }

    init(width: Int, height: Int) {
        self.width = CGFloat(width)
        self.height = CGFloat(height)
    }
}

struct CGRect: Equatable, Hashable {
    var origin: CGPoint
    var size: CGSize

    static let zero = CGRect(origin: .zero, size: .zero)

    init(origin: CGPoint, size: CGSize) {
        self.origin = origin
        self.size = size
    }

    init(x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat) {
        self.origin = CGPoint(x: x, y: y)
        self.size = CGSize(width: width, height: height)
    }

    init(x: Int, y: Int, width: Int, height: Int) {
        self.origin = CGPoint(x: x, y: y)
        self.size = CGSize(width: width, height: height)
    }

    var width: CGFloat { size.width }
    var height: CGFloat { size.height }
    var minX: CGFloat { min(origin.x, origin.x + size.width) }
    var maxX: CGFloat { max(origin.x, origin.x + size.width) }
    var midX: CGFloat { (minX + maxX) * 0.5 }
    var minY: CGFloat { min(origin.y, origin.y + size.height) }
    var maxY: CGFloat { max(origin.y, origin.y + size.height) }
    var midY: CGFloat { (minY + maxY) * 0.5 }

    func offsetBy(dx: CGFloat, dy: CGFloat) -> CGRect {
        CGRect(x: origin.x + dx, y: origin.y + dy, width: size.width, height: size.height)
    }
}

/// Row-vector 2D affine transform matching CoreGraphics conventions:
/// `x' = a*x + c*y + tx`, `y' = b*x + d*y + ty`.
struct CGAffineTransform: Equatable {
    var a: CGFloat
    var b: CGFloat
    var c: CGFloat
    var d: CGFloat
    var tx: CGFloat
    var ty: CGFloat

    static let identity = CGAffineTransform(a: 1, b: 0, c: 0, d: 1, tx: 0, ty: 0)

    var isIdentity: Bool { self == .identity }

    init(a: CGFloat, b: CGFloat, c: CGFloat, d: CGFloat, tx: CGFloat, ty: CGFloat) {
        self.a = a
        self.b = b
        self.c = c
        self.d = d
        self.tx = tx
        self.ty = ty
    }

    init(translationX tx: CGFloat, y ty: CGFloat) {
        self.init(a: 1, b: 0, c: 0, d: 1, tx: tx, ty: ty)
    }

    init(scaleX sx: CGFloat, y sy: CGFloat) {
        self.init(a: sx, b: 0, c: 0, d: sy, tx: 0, ty: 0)
    }

    init(rotationAngle angle: CGFloat) {
        let cs = cos(angle)
        let sn = sin(angle)
        self.init(a: cs, b: sn, c: -sn, d: cs, tx: 0, ty: 0)
    }

    /// Computes `self * t2`, so `p.applying(self.concatenating(t2)) == p.applying(self).applying(t2)`.
    func concatenating(_ t2: CGAffineTransform) -> CGAffineTransform {
        CGAffineTransform(
            a: a * t2.a + b * t2.c,
            b: a * t2.b + b * t2.d,
            c: c * t2.a + d * t2.c,
            d: c * t2.b + d * t2.d,
            tx: tx * t2.a + ty * t2.c + t2.tx,
            ty: tx * t2.b + ty * t2.d + t2.ty
        )
    }

    func translatedBy(x tx: CGFloat, y ty: CGFloat) -> CGAffineTransform {
        CGAffineTransform(translationX: tx, y: ty).concatenating(self)
    }

    func scaledBy(x sx: CGFloat, y sy: CGFloat) -> CGAffineTransform {
        CGAffineTransform(scaleX: sx, y: sy).concatenating(self)
    }

    func rotated(by angle: CGFloat) -> CGAffineTransform {
        CGAffineTransform(rotationAngle: angle).concatenating(self)
    }

    func inverted() -> CGAffineTransform {
        let det = a * d - b * c
        guard abs(det) > 1e-12 else { return self }
        let invDet = 1.0 / det
        return CGAffineTransform(
            a: d * invDet,
            b: -b * invDet,
            c: -c * invDet,
            d: a * invDet,
            tx: (c * ty - d * tx) * invDet,
            ty: (b * tx - a * ty) * invDet
        )
    }
}

// MARK: - Colors & Typography

struct CGColor: Equatable {
    var r: CGFloat
    var g: CGFloat
    var b: CGFloat
    var a: CGFloat

    func argb(alphaScale: CGFloat = 1) -> UInt32 {
        func byte(_ v: CGFloat) -> UInt32 {
            let clamped = min(1.0, max(0.0, v))
            return UInt32((clamped * 255.0).rounded())
        }
        return (byte(a * alphaScale) << 24)
            | (byte(r) << 16)
            | (byte(g) << 8)
            | byte(b)
    }
}

final class NSColor {
    let cgColor: CGColor

    init(srgbRed red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat) {
        self.cgColor = CGColor(r: red, g: green, b: blue, a: alpha)
    }

    convenience init(white: CGFloat, alpha: CGFloat) {
        self.init(srgbRed: white, green: white, blue: white, alpha: alpha)
    }

    static let white = NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
    static let black = NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 1)
    static let clear = NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 0)
    static let systemPink = NSColor(srgbRed: 1.0, green: 0.176, blue: 0.333, alpha: 1)
    static let systemGreen = NSColor(srgbRed: 0.204, green: 0.780, blue: 0.349, alpha: 1)
}

enum NSFont {
    enum Weight {
        case regular
        case medium
        case semibold
        case bold
    }
}

// MARK: - Graphics Constants

struct CGColorSpace {}

func CGColorSpaceCreateDeviceRGB() -> CGColorSpace {
    CGColorSpace()
}

enum CGImageAlphaInfo: UInt32 {
    case none = 0
    case premultipliedLast = 1
    case premultipliedFirst = 2
    case last = 3
    case first = 4
    case noneSkipLast = 5
    case noneSkipFirst = 6
}

struct CGBitmapInfo: OptionSet {
    let rawValue: UInt32
    static let byteOrder32Big = CGBitmapInfo(rawValue: 2 << 12)
}

enum CGLineCap: Int32 {
    case butt = 0
    case round = 1
    case square = 2
}

enum CGLineJoin: Int32 {
    case miter = 0
    case round = 1
    case bevel = 2
}

enum CGPathDrawingMode {
    case fill
    case stroke
    case fillStroke
}

enum CGInterpolationQuality {
    case `default`
    case none
    case low
    case medium
    case high
}

// MARK: - Image

final class CGImage {
    let raw: OpaquePointer

    init(raw: OpaquePointer) {
        self.raw = raw
    }

    deinit {
        dpw_image_destroy(raw)
    }

    var width: Int { Int(dpw_image_width(raw)) }
    var height: Int { Int(dpw_image_height(raw)) }

    static func fromPNG(url: URL) -> CGImage? {
        WinGdiPlus.ensureInitialized()
        return url.withUnsafeFileSystemRepresentation { ptr in
            guard let ptr else { return nil }
            return dpw_image_from_png_file(ptr).map { CGImage(raw: $0) }
        }
    }

    static func fromRGBA(width: Int, height: Int, data: Data) -> CGImage? {
        WinGdiPlus.ensureInitialized()
        guard width > 0, height > 0, data.count >= width * height * 4 else { return nil }
        return data.withUnsafeBytes { rawBuf in
            guard let base = rawBuf.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return nil }
            return dpw_image_from_rgba(Int32(width), Int32(height), base).map { CGImage(raw: $0) }
        }
    }

    func copyRGBA() -> Data? {
        let count = width * height * 4
        guard count > 0 else { return nil }
        var out = Data(count: count)
        let ok = out.withUnsafeMutableBytes { rawBuf -> Bool in
            guard let base = rawBuf.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return false }
            return dpw_image_copy_rgba(raw, base, Int32(count))
        }
        return ok ? out : nil
    }
}

// MARK: - Graphics Context (Y-Up Premultiplied ARGB backed by GDI+)

final class CGContext {
    private struct GState {
        var gdiState: UInt32 = 0
        var alpha: CGFloat = 1
        var fillColor = CGColor(r: 0, g: 0, b: 0, a: 1)
        var strokeColor = CGColor(r: 0, g: 0, b: 0, a: 1)
        var lineWidth: CGFloat = 1
        var lineCap: CGLineCap = .butt
        var lineJoin: CGLineJoin = .miter
        var antialias: Bool = true
        var interpolation: CGInterpolationQuality = .default
    }

    private static let currentKey = "DancePet.CGContext.current"

    static var current: CGContext? {
        get { Thread.current.threadDictionary[currentKey] as? CGContext }
        set {
            if let newValue {
                Thread.current.threadDictionary[currentKey] = newValue
            } else {
                Thread.current.threadDictionary.removeObject(forKey: currentKey)
            }
        }
    }

    static func withCurrent(_ ctx: CGContext, _ body: () -> Void) {
        let prev = current
        current = ctx
        defer { current = prev }
        body()
    }

    let raw: OpaquePointer
    private var state = GState()
    private var stack = [GState]()
    private var currentPath: OpaquePointer?

    init?(width: Int, height: Int) {
        WinGdiPlus.ensureInitialized()
        guard width > 0, height > 0,
              let canvas = dpw_canvas_create(Int32(width), Int32(height)) else {
            return nil
        }
        self.raw = canvas
        // Root Y-up coordinate flip: (x, y) in CoreGraphics -> (x, height - y) in GDI+.
        dpw_canvas_concat_matrix(raw, 1, 0, 0, -1, 0, Float(height))
    }

    convenience init?(
        data: UnsafeMutableRawPointer?,
        width: Int,
        height: Int,
        bitsPerComponent: Int,
        bytesPerRow: Int,
        space: CGColorSpace,
        bitmapInfo: UInt32
    ) {
        self.init(width: width, height: height)
    }

    deinit {
        if let currentPath { dpw_path_destroy(currentPath) }
        dpw_canvas_destroy(raw)
    }

    var hdc: UnsafeMutableRawPointer? { dpw_canvas_hdc(raw) }
    var pixels: UnsafeMutablePointer<UInt8>? { dpw_canvas_pixels(raw) }
    var width: Int { Int(dpw_canvas_width(raw)) }
    var height: Int { Int(dpw_canvas_height(raw)) }

    var interpolationQuality: CGInterpolationQuality {
        get { state.interpolation }
        set {
            state.interpolation = newValue
            dpw_canvas_set_interpolation_nearest(raw, newValue == .none)
        }
    }

    func clearAll() {
        dpw_canvas_clear(raw)
    }

    func clear(_ rect: CGRect) {
        dpw_canvas_clear_rect(raw, Float(rect.minX), Float(rect.minY), Float(rect.width), Float(rect.height))
    }

    // MARK: State & Transforms

    func saveGState() {
        var saved = state
        saved.gdiState = dpw_canvas_save(raw)
        stack.append(saved)
    }

    func restoreGState() {
        guard let restored = stack.popLast() else { return }
        dpw_canvas_restore(raw, restored.gdiState)
        state = restored
    }

    func concatenate(_ t: CGAffineTransform) {
        dpw_canvas_concat_matrix(
            raw,
            Float(t.a), Float(t.b),
            Float(t.c), Float(t.d),
            Float(t.tx), Float(t.ty)
        )
    }

    func translateBy(x tx: CGFloat, y ty: CGFloat) {
        dpw_canvas_concat_matrix(raw, 1, 0, 0, 1, Float(tx), Float(ty))
    }

    func scaleBy(x sx: CGFloat, y sy: CGFloat) {
        dpw_canvas_concat_matrix(raw, Float(sx), 0, 0, Float(sy), 0, 0)
    }

    func rotate(by angle: CGFloat) {
        let cs = Float(cos(angle))
        let sn = Float(sin(angle))
        dpw_canvas_concat_matrix(raw, cs, sn, -sn, cs, 0, 0)
    }

    func clip(to rect: CGRect) {
        dpw_canvas_clip_rect(raw, Float(rect.minX), Float(rect.minY), Float(rect.width), Float(rect.height))
    }

    func setAlpha(_ alpha: CGFloat) {
        state.alpha = min(1, max(0, alpha))
    }

    func setShouldAntialias(_ shouldAntialias: Bool) {
        state.antialias = shouldAntialias
        dpw_canvas_set_antialias(raw, shouldAntialias)
    }

    // MARK: Paint Attributes

    func setFillColor(_ color: CGColor) {
        state.fillColor = color
    }

    func setStrokeColor(_ color: CGColor) {
        state.strokeColor = color
    }

    func setLineWidth(_ width: CGFloat) {
        state.lineWidth = width
    }

    func setLineCap(_ cap: CGLineCap) {
        state.lineCap = cap
    }

    func setLineJoin(_ join: CGLineJoin) {
        state.lineJoin = join
    }

    // MARK: Primitives

    func fill(_ rect: CGRect) {
        dpw_canvas_fill_rect(
            raw,
            Float(rect.minX), Float(rect.minY),
            Float(rect.width), Float(rect.height),
            state.fillColor.argb(alphaScale: state.alpha)
        )
    }

    func stroke(_ rect: CGRect) {
        dpw_canvas_stroke_rect(
            raw,
            Float(rect.minX), Float(rect.minY),
            Float(rect.width), Float(rect.height),
            state.strokeColor.argb(alphaScale: state.alpha),
            Float(state.lineWidth)
        )
    }

    func fillEllipse(in rect: CGRect) {
        dpw_canvas_fill_ellipse(
            raw,
            Float(rect.minX), Float(rect.minY),
            Float(rect.width), Float(rect.height),
            state.fillColor.argb(alphaScale: state.alpha)
        )
    }

    func strokeEllipse(in rect: CGRect) {
        dpw_canvas_stroke_ellipse(
            raw,
            Float(rect.minX), Float(rect.minY),
            Float(rect.width), Float(rect.height),
            state.strokeColor.argb(alphaScale: state.alpha),
            Float(state.lineWidth)
        )
    }

    // MARK: Paths

    private func ensurePath() -> OpaquePointer? {
        if currentPath == nil {
            currentPath = dpw_path_create()
        }
        return currentPath
    }

    private func clearPath() {
        if let p = currentPath {
            dpw_path_destroy(p)
            currentPath = nil
        }
    }

    func beginPath() {
        clearPath()
        currentPath = dpw_path_create()
    }

    func move(to point: CGPoint) {
        guard let p = ensurePath() else { return }
        dpw_path_move_to(p, Float(point.x), Float(point.y))
    }

    func addLine(to point: CGPoint) {
        guard let p = ensurePath() else { return }
        dpw_path_line_to(p, Float(point.x), Float(point.y))
    }

    func addLines(between points: [CGPoint]) {
        guard let first = points.first else { return }
        move(to: first)
        for pt in points.dropFirst() {
            addLine(to: pt)
        }
    }

    func addQuadCurve(to end: CGPoint, control: CGPoint) {
        guard let p = ensurePath() else { return }
        dpw_path_quad_to(p, Float(control.x), Float(control.y), Float(end.x), Float(end.y))
    }

    func addCurve(to end: CGPoint, control1: CGPoint, control2: CGPoint) {
        guard let p = ensurePath() else { return }
        dpw_path_cubic_to(p, Float(control1.x), Float(control1.y), Float(control2.x), Float(control2.y), Float(end.x), Float(end.y))
    }

    func closePath() {
        guard let p = currentPath else { return }
        dpw_path_close(p)
    }

    func fillPath() {
        if let p = currentPath {
            dpw_canvas_fill_path(raw, p, state.fillColor.argb(alphaScale: state.alpha))
        }
        clearPath()
    }

    func strokePath() {
        if let p = currentPath {
            dpw_canvas_stroke_path(
                raw, p,
                state.strokeColor.argb(alphaScale: state.alpha),
                Float(state.lineWidth),
                state.lineCap.rawValue,
                state.lineJoin.rawValue
            )
        }
        clearPath()
    }

    func drawPath(using mode: CGPathDrawingMode) {
        if let p = currentPath {
            switch mode {
            case .fill:
                dpw_canvas_fill_path(raw, p, state.fillColor.argb(alphaScale: state.alpha))
            case .stroke:
                dpw_canvas_stroke_path(
                    raw, p,
                    state.strokeColor.argb(alphaScale: state.alpha),
                    Float(state.lineWidth),
                    state.lineCap.rawValue,
                    state.lineJoin.rawValue
                )
            case .fillStroke:
                dpw_canvas_fill_path(raw, p, state.fillColor.argb(alphaScale: state.alpha))
                dpw_canvas_stroke_path(
                    raw, p,
                    state.strokeColor.argb(alphaScale: state.alpha),
                    Float(state.lineWidth),
                    state.lineCap.rawValue,
                    state.lineJoin.rawValue
                )
            }
        }
        clearPath()
    }

    // MARK: Images, Text, & Export

    func makeImage() -> CGImage? {
        dpw_image_from_canvas(raw).map { CGImage(raw: $0) }
    }

    func draw(_ image: CGImage, in rect: CGRect) {
        drawSprite(
            image,
            in: rect,
            from: CGRect(x: 0, y: 0, width: image.width, height: image.height),
            alpha: 1
        )
    }

    /// Draws a sub-rect (in top-down source pixels) right-side-up into Y-up `rect`.
    func drawSprite(_ image: CGImage, in rect: CGRect, from source: CGRect, alpha: CGFloat = 1) {
        dpw_canvas_draw_image(
            raw,
            image.raw,
            Float(rect.minX),
            Float(rect.maxY),
            Float(rect.width),
            Float(-rect.height),
            Float(source.minX),
            Float(source.minY),
            Float(source.width),
            Float(source.height),
            Float(alpha * state.alpha)
        )
    }

    func drawTextCentered(_ text: String, at p: CGPoint, size: CGFloat, color: NSColor, weight: NSFont.Weight) {
        saveGState()
        translateBy(x: p.x, y: p.y)
        scaleBy(x: 1, y: -1)
        let bold = (weight == .bold || weight == .semibold)
        let argb = color.cgColor.argb(alphaScale: state.alpha)
        text.withCString { cstr in
            dpw_canvas_draw_text_centered(raw, cstr, 0, 0, Float(size), bold, argb)
        }
        restoreGState()
    }

    func savePNG(to url: URL) -> Bool {
        url.withUnsafeFileSystemRepresentation { ptr in
            guard let ptr else { return false }
            return dpw_canvas_save_png(raw, ptr)
        }
    }
}
#endif
