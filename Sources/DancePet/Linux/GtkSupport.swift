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

/// Non-generic base so C destroy-notify callbacks can release any signal handler box without leaking.
private class HandlerBox {}

private final class Handler<Arguments>: HandlerBox {
    let body: (Arguments) -> Int32
    init(_ body: @escaping (Arguments) -> Int32) { self.body = body }
}

private let releaseClosureBox: GClosureNotify = { data, _ in
    guard let data else { return }
    Unmanaged<HandlerBox>.fromOpaque(data).release()
}

private let releaseDestroyBox: GDestroyNotify = { data in
    guard let data else { return }
    Unmanaged<HandlerBox>.fromOpaque(data).release()
}

private func connect<Arguments>(_ object: UnsafeMutableRawPointer?, _ signal: String,
                                _ trampoline: GCallback, _ body: @escaping (Arguments) -> Int32) {
    let handler: HandlerBox = Handler(body)
    // Older GLib headers import GConnectFlags as a plain integer and newer ones as an option set; both are
    // four bytes, so reinterpreting zero (no flags) compiles against either.
    let noFlags = unsafeBitCast(UInt32(0), to: GConnectFlags.self)
    let retained = Unmanaged.passRetained(handler).toOpaque()
    let id = g_signal_connect_data(
        object, signal, trampoline,
        retained,
        releaseClosureBox,
        noFlags
    )
    if id == 0 {
        Unmanaged<HandlerBox>.fromOpaque(retained).release()
    }
}

/// A signal with no arguments besides the sender, such as "clicked", "activate" or "changed".
func onSignal<T>(_ object: UnsafeMutablePointer<T>?, _ signal: String, _ body: @escaping () -> Void) {
    let trampoline: @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?) -> Void = { _, data in
        _ = (Unmanaged<HandlerBox>.fromOpaque(data!).takeUnretainedValue() as! Handler<Void>).body(())
    }
    connect(UnsafeMutableRawPointer(object), signal, unsafeBitCast(trampoline, to: GCallback.self)) { (_: Void) in body(); return 0 }
}

/// A signal with one pointer argument that returns a gboolean, such as "draw" or "button-press-event".
func onEvent<T>(_ object: UnsafeMutablePointer<T>?, _ signal: String,
                _ body: @escaping (UnsafeMutableRawPointer?) -> Bool) {
    let trampoline: @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?) -> Int32 = { _, argument, data in
        (Unmanaged<HandlerBox>.fromOpaque(data!).takeUnretainedValue() as! Handler<UnsafeMutableRawPointer?>).body(argument)
    }
    connect(UnsafeMutableRawPointer(object), signal, unsafeBitCast(trampoline, to: GCallback.self)) { argument in body(argument) ? 1 : 0 }
}

/// Calls `body` every `milliseconds` on the GTK main loop.
func every(milliseconds: UInt32, _ body: @escaping () -> Void) {
    let handler: HandlerBox = Handler<Void> { body(); return 1 }
    let trampoline: GSourceFunc = { data in
        (Unmanaged<HandlerBox>.fromOpaque(data!).takeUnretainedValue() as! Handler<Void>).body(())
    }
    g_timeout_add_full(
        G_PRIORITY_DEFAULT, milliseconds,
        trampoline,
        Unmanaged.passRetained(handler).toOpaque(),
        releaseDestroyBox
    )
}

/// Calls `body` when the process gets SIGINT or SIGTERM, on the GTK main loop.
func onTerminate(_ body: @escaping () -> Void) {
    for signal in [SIGINT, SIGTERM] {
        let handler: HandlerBox = Handler<Void> { body(); return 0 }
        let trampoline: GSourceFunc = { data in
            (Unmanaged<HandlerBox>.fromOpaque(data!).takeUnretainedValue() as! Handler<Void>).body(())
        }
        g_unix_signal_add_full(
            G_PRIORITY_DEFAULT, signal,
            trampoline,
            Unmanaged.passRetained(handler).toOpaque(),
            releaseDestroyBox
        )
    }
}

/// Escapes text for GTK markup.
func markupEscaped(_ s: String) -> String {
    guard let escaped = g_markup_escape_text(s, -1) else { return s }
    defer { g_free(escaped) }
    return String(cString: escaped)
}
#endif
