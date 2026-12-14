// Small helpers for calling GTK from Swift: pointer casts and signal handlers written as closures.

#if os(Linux)
import CGtk

typealias Widget = UnsafeMutablePointer<GtkWidget>

/// Reinterprets a GTK object pointer as another type in its class hierarchy, e.g. `cast(window) as GtkContainer`.
func cast<T>(_ pointer: UnsafeMutableRawPointer?) -> UnsafeMutablePointer<T> {
    pointer!.assumingMemoryBound(to: T.self)
}

func cast<T, U>(_ pointer: UnsafeMutablePointer<U>?) -> UnsafeMutablePointer<T> {
    cast(UnsafeMutableRawPointer(pointer))
}

/// Keeps signal closures alive for as long as the app runs.
private var handlers: [AnyObject] = []

private final class Handler<Arguments> {
    let body: (Arguments) -> Int32
    init(_ body: @escaping (Arguments) -> Int32) { self.body = body }
}

private func connect<Arguments>(_ object: UnsafeMutableRawPointer?, _ signal: String,
                                _ trampoline: GCallback, _ body: @escaping (Arguments) -> Int32) {
    let handler = Handler(body)
    handlers.append(handler)
    // Older GLib headers import GConnectFlags as a plain integer and newer ones as an option set; both are
    // four bytes, so reinterpreting zero (no flags) compiles against either.
    let noFlags = unsafeBitCast(UInt32(0), to: GConnectFlags.self)
    g_signal_connect_data(object, signal, trampoline, Unmanaged.passUnretained(handler).toOpaque(), nil, noFlags)
}

/// A signal with no arguments besides the sender, such as "clicked", "activate" or "changed".
func onSignal<T>(_ object: UnsafeMutablePointer<T>?, _ signal: String, _ body: @escaping () -> Void) {
    let trampoline: @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?) -> Void = { _, data in
        Unmanaged<Handler<Void>>.fromOpaque(data!).takeUnretainedValue().body(())
    }
    connect(UnsafeMutableRawPointer(object), signal, unsafeBitCast(trampoline, to: GCallback.self)) { (_: Void) in body(); return 0 }
}

/// A signal with one pointer argument that returns a gboolean, such as "draw" or "button-press-event".
func onEvent<T>(_ object: UnsafeMutablePointer<T>?, _ signal: String,
                _ body: @escaping (UnsafeMutableRawPointer?) -> Bool) {
    let trampoline: @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?) -> Int32 = { _, argument, data in
        Unmanaged<Handler<UnsafeMutableRawPointer?>>.fromOpaque(data!).takeUnretainedValue().body(argument)
    }
    connect(UnsafeMutableRawPointer(object), signal, unsafeBitCast(trampoline, to: GCallback.self)) { argument in body(argument) ? 1 : 0 }
}

/// Calls `body` every `milliseconds` on the GTK main loop.
func every(milliseconds: UInt32, _ body: @escaping () -> Void) {
    let handler = Handler<Void> { body(); return 1 }
    handlers.append(handler)
    let trampoline: @convention(c) (UnsafeMutableRawPointer?) -> Int32 = { data in
        Unmanaged<Handler<Void>>.fromOpaque(data!).takeUnretainedValue().body(())
    }
    g_timeout_add(milliseconds, unsafeBitCast(trampoline, to: GSourceFunc.self), Unmanaged.passUnretained(handler).toOpaque())
}

/// Calls `body` when the process gets SIGINT or SIGTERM, on the GTK main loop.
func onTerminate(_ body: @escaping () -> Void) {
    for signal in [SIGINT, SIGTERM] {
        let handler = Handler<Void> { body(); return 0 }
        handlers.append(handler)
        let trampoline: @convention(c) (UnsafeMutableRawPointer?) -> Int32 = { data in
            Unmanaged<Handler<Void>>.fromOpaque(data!).takeUnretainedValue().body(())
        }
        g_unix_signal_add(signal, unsafeBitCast(trampoline, to: GSourceFunc.self), Unmanaged.passUnretained(handler).toOpaque())
    }
}

/// Escapes text for GTK markup.
func markupEscaped(_ s: String) -> String {
    guard let escaped = g_markup_escape_text(s, -1) else { return s }
    defer { g_free(escaped) }
    return String(cString: escaped)
}
#endif
