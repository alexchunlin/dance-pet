import Dispatch
import Foundation
#if os(Windows)
import WinSDK
#elseif canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

// MARK: - Cross-Platform Socket Primitives

#if os(Windows)
typealias PartyNativeSocket = SOCKET
typealias PartySockLen = Int32
private let partyInvalidSocket: PartyNativeSocket = ~SOCKET(0)
private let partyFIONBIO: Int32 = Int32(bitPattern: 0x8004_667E)
private let partySockStream: Int32 = SOCK_STREAM
private let partySockDgram: Int32 = SOCK_DGRAM
#elseif os(Linux)
typealias PartyNativeSocket = Int32
typealias PartySockLen = socklen_t
private let partyInvalidSocket: PartyNativeSocket = -1
private let partySockStream: Int32 = Int32(SOCK_STREAM.rawValue)
private let partySockDgram: Int32 = Int32(SOCK_DGRAM.rawValue)
#else
typealias PartyNativeSocket = Int32
typealias PartySockLen = socklen_t
private let partyInvalidSocket: PartyNativeSocket = -1
private let partySockStream: Int32 = SOCK_STREAM
private let partySockDgram: Int32 = SOCK_DGRAM
#endif

private enum PartySocketRuntime {
    private static let lock = NSLock()
    private static var initialized = false

    static func ensureInitialized() {
        lock.lock(); defer { lock.unlock() }
        guard !initialized else { return }
        #if os(Windows)
        var wsa = WSADATA()
        _ = WSAStartup(WORD(0x0202), &wsa)
        #else
        signal(SIGPIPE, SIG_IGN)
        #endif
        initialized = true
    }

    static func closeHandle(_ fd: PartyNativeSocket) {
        guard fd != partyInvalidSocket else { return }
        #if os(Windows)
        _ = closesocket(fd)
        #else
        _ = close(fd)
        #endif
    }

    static func shutdownHandle(_ fd: PartyNativeSocket) {
        guard fd != partyInvalidSocket else { return }
        #if os(Windows)
        _ = shutdown(fd, SD_BOTH)
        #else
        _ = shutdown(fd, Int32(SHUT_RDWR))
        #endif
    }

    static func setOption<T>(_ fd: PartyNativeSocket, level: Int32, name: Int32, value: T) -> Bool {
        var copy = value
        return withUnsafePointer(to: &copy) { ptr -> Bool in
            #if os(Windows)
            return ptr.withMemoryRebound(to: CChar.self, capacity: MemoryLayout<T>.size) { cptr in
                setsockopt(fd, level, name, cptr, Int32(MemoryLayout<T>.size)) == 0
            }
            #else
            return setsockopt(fd, level, name, ptr, socklen_t(MemoryLayout<T>.size)) == 0
            #endif
        }
    }

    static func setNonBlocking(_ fd: PartyNativeSocket, enabled: Bool) {
        #if os(Windows)
        var mode: u_long = enabled ? 1 : 0
        _ = ioctlsocket(fd, partyFIONBIO, &mode)
        #else
        let flags = fcntl(fd, F_GETFL, 0)
        if flags >= 0 {
            _ = fcntl(fd, F_SETFL, enabled ? (flags | O_NONBLOCK) : (flags & ~O_NONBLOCK))
        }
        #endif
    }

    static func lastErrorWouldBlock() -> Bool {
        #if os(Windows)
        let err = WSAGetLastError()
        return err == WSAEWOULDBLOCK || err == WSAEINPROGRESS
        #else
        return errno == EAGAIN || errno == EWOULDBLOCK || errno == EINPROGRESS
        #endif
    }

    static func lastErrorInterrupted() -> Bool {
        #if os(Windows)
        return WSAGetLastError() == WSAEINTR
        #else
        return errno == EINTR
        #endif
    }

    static func monotonicNow() -> Double {
        ProcessInfo.processInfo.systemUptime
    }
}

// MARK: - Strict Private / Local IP Validation & Address Utilities

enum PartyAddress {
    /// Allows ONLY private LAN, link-local, or loopback IPv4/IPv6 addresses. Rejects all public internet IPs.
    static func isAllowedLocalIP(_ ip: String) -> Bool {
        let trimmed = ip.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }

        if let v4 = parseIPv4(trimmed) {
            return isAllowedLocalIPv4Bytes(v4)
        }
        if let v6 = parseIPv6(trimmed) {
            return isAllowedLocalIPv6Bytes(v6)
        }
        return false
    }

    static func isAllowedLocalIPv4Bytes(_ b: [UInt8]) -> Bool {
        guard b.count == 4 else { return false }
        // 10.0.0.0/8 (RFC1918)
        if b[0] == 10 { return true }
        // 172.16.0.0/12 (RFC1918)
        if b[0] == 172 && (16...31).contains(b[1]) { return true }
        // 192.168.0.0/16 (RFC1918)
        if b[0] == 192 && b[1] == 168 { return true }
        // 169.254.0.0/16 (IPv4 link-local)
        if b[0] == 169 && b[1] == 254 { return true }
        // 127.0.0.0/8 (loopback)
        if b[0] == 127 { return true }
        return false
    }

    static func isAllowedLocalIPv6Bytes(_ b: [UInt8]) -> Bool {
        guard b.count == 16 else { return false }
        // Check IPv4-mapped IPv6 (::ffff:a.b.c.d) — validate the embedded IPv4!
        let isV4Mapped = b[0..<10].allSatisfy({ $0 == 0 }) && b[10] == 0xff && b[11] == 0xff
        if isV4Mapped {
            return isAllowedLocalIPv4Bytes(Array(b[12..<16]))
        }
        // Loopback ::1
        if b[0..<15].allSatisfy({ $0 == 0 }) && b[15] == 1 { return true }
        // Unique Local Address (ULA) fc00::/7 (fc00:: - fdff::)
        if (b[0] & 0xFE) == 0xFC { return true }
        // Link-local fe80::/10 (fe80:: - febf::)
        if b[0] == 0xFE && (b[1] & 0xC0) == 0x80 { return true }
        return false
    }

    /// Strict dotted-decimal IPv4 parser (rejects octal/hex tricks and out-of-range octets).
    static func parseIPv4(_ input: String) -> [UInt8]? {
        let parts = input.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4 else { return nil }
        var out = [UInt8]()
        out.reserveCapacity(4)
        for part in parts {
            guard !part.isEmpty, part.count <= 3,
                  part.allSatisfy({ $0 >= "0" && $0 <= "9" }) else { return nil }
            if part.count > 1 && part.first == "0" { return nil } // reject octal ambiguity
            guard let val = UInt16(part), val <= 255 else { return nil }
            out.append(UInt8(val))
        }
        return out
    }

    /// Strict RFC 4291 IPv6 parser with optional `%zone` and embedded IPv4 tail.
    static func parseIPv6(_ input: String) -> [UInt8]? {
        var addr = input
        if let pct = addr.firstIndex(of: "%") {
            let zone = addr[addr.index(after: pct)...]
            guard !zone.isEmpty else { return nil }
            addr = String(addr[..<pct])
        }
        guard !addr.isEmpty, addr.contains(":") else { return nil }

        // Split on "::" (at most one allowed)
        let doubleColonParts = addr.components(separatedBy: "::")
        guard doubleColonParts.count <= 2 else { return nil }

        func parseGroups(_ section: String, allowTrailingIPv4: Bool) -> [UInt16]? {
            if section.isEmpty { return [] }
            let tokens = section.split(separator: ":", omittingEmptySubsequences: false)
            var groups = [UInt16]()
            for (idx, token) in tokens.enumerated() {
                if allowTrailingIPv4 && idx == tokens.count - 1 && token.contains(".") {
                    guard let v4 = parseIPv4(String(token)) else { return nil }
                    groups.append((UInt16(v4[0]) << 8) | UInt16(v4[1]))
                    groups.append((UInt16(v4[2]) << 8) | UInt16(v4[3]))
                } else {
                    guard !token.isEmpty, token.count <= 4,
                          token.allSatisfy({ $0.isHexDigit }),
                          let val = UInt16(token, radix: 16) else { return nil }
                    groups.append(val)
                }
            }
            return groups
        }

        let groups: [UInt16]
        if doubleColonParts.count == 1 {
            guard let parsed = parseGroups(doubleColonParts[0], allowTrailingIPv4: true),
                  parsed.count == 8 else { return nil }
            groups = parsed
        } else {
            guard let left = parseGroups(doubleColonParts[0], allowTrailingIPv4: false),
                  let right = parseGroups(doubleColonParts[1], allowTrailingIPv4: true),
                  left.count + right.count < 8 else { return nil }
            let missing = 8 - left.count - right.count
            groups = left + [UInt16](repeating: 0, count: missing) + right
        }

        var bytes = [UInt8]()
        bytes.reserveCapacity(16)
        for g in groups {
            bytes.append(UInt8(truncatingIfNeeded: g >> 8))
            bytes.append(UInt8(truncatingIfNeeded: g))
        }
        return bytes
    }

    /// Parses `"192.168.1.42:54321"` or `"[fe80::1]:54321"` and enforces `isAllowedLocalIP`.
    static func parseHostPort(_ input: String) -> (host: String, port: UInt16)? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let host: String
        let portStr: String
        if trimmed.hasPrefix("[") {
            guard let closeBracket = trimmed.firstIndex(of: "]") else { return nil }
            let afterBracket = trimmed.index(after: closeBracket)
            guard afterBracket < trimmed.endIndex, trimmed[afterBracket] == ":" else { return nil }
            host = String(trimmed[trimmed.index(after: trimmed.startIndex)..<closeBracket])
            portStr = String(trimmed[trimmed.index(after: afterBracket)...])
        } else {
            guard let colon = trimmed.lastIndex(of: ":") else { return nil }
            host = String(trimmed[..<colon])
            portStr = String(trimmed[trimmed.index(after: colon)...])
        }
        guard let port = UInt16(portStr), port > 0, isAllowedLocalIP(host) else { return nil }
        return (host, port)
    }

    /// Returns the best local Wi-Fi / LAN IPv4 address for display to friends on the same network.
    static func localLANIPv4() -> String? {
        PartySocketRuntime.ensureInitialized()
        #if canImport(Darwin) || canImport(Glibc)
        var ifaddrPtr: UnsafeMutablePointer<ifaddrs>?
        if getifaddrs(&ifaddrPtr) == 0, let first = ifaddrPtr {
            defer { freeifaddrs(first) }
            var best: (priority: Int, ip: String)?
            var cur: UnsafeMutablePointer<ifaddrs>? = first
            while let ptr = cur {
                let ifa = ptr.pointee
                let flags = Int(ifa.ifa_flags)
                let isUp = (flags & Int(IFF_UP)) != 0
                let isLoopback = (flags & Int(IFF_LOOPBACK)) != 0
                if isUp, !isLoopback, let sa = ifa.ifa_addr, sa.pointee.sa_family == sa_family_t(AF_INET) {
                    let sin = sa.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee }
                    let ip = ipv4String(from: sin.sin_addr)
                    if let bytes = parseIPv4(ip), isAllowedLocalIPv4Bytes(bytes), bytes[0] != 127 {
                        let name = String(cString: ifa.ifa_name)
                        // Prefer standard Wi-Fi / Ethernet RFC1918 interfaces (en0, en1, wlan0, eth0)
                        var priority = 10
                        if bytes[0] == 169 && bytes[1] == 254 {
                            priority = 1 // link-local fallback
                        } else if name == "en0" || name == "wlan0" {
                            priority = 100
                        } else if name.hasPrefix("en") || name.hasPrefix("eth") || name.hasPrefix("wl") {
                            priority = 80
                        } else {
                            priority = 40
                        }
                        if best == nil || priority > best!.priority {
                            best = (priority, ip)
                        }
                    }
                }
                cur = ifa.ifa_next
            }
            if let best { return best.ip }
        }
        #endif

        // Portable fallback (also primary path on Windows): query OS routing table via non-transmitting UDP connect.
        let fd = socket(AF_INET, partySockDgram, 0)
        guard fd != partyInvalidSocket else { return nil }
        defer { PartySocketRuntime.closeHandle(fd) }
        var probe = makeSockAddrIn(bytes: [10, 255, 255, 254], port: 41234)
        let ok = withUnsafePointer(to: &probe) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                connect(fd, sa, PartySockLen(MemoryLayout<sockaddr_in>.size)) == 0
            }
        }
        guard ok else { return nil }
        var local = sockaddr_in()
        var len = PartySockLen(MemoryLayout<sockaddr_in>.size)
        let got = withUnsafeMutablePointer(to: &local) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                getsockname(fd, sa, &len) == 0
            }
        }
        guard got else { return nil }
        let ip = ipv4String(from: local.sin_addr)
        return isAllowedLocalIP(ip) ? ip : nil
    }

    fileprivate static func makeSockAddrIn(bytes: [UInt8], port: UInt16) -> sockaddr_in {
        var addr = sockaddr_in()
        #if canImport(Darwin)
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        #elseif os(Windows)
        addr.sin_family = ADDRESS_FAMILY(AF_INET)
        #else
        addr.sin_family = sa_family_t(AF_INET)
        #endif
        addr.sin_port = port.bigEndian
        withUnsafeMutableBytes(of: &addr.sin_addr) { raw in
            raw[0] = bytes[0]; raw[1] = bytes[1]; raw[2] = bytes[2]; raw[3] = bytes[3]
        }
        return addr
    }

    fileprivate static func makeSockAddrIn6(bytes: [UInt8], port: UInt16) -> sockaddr_in6 {
        var addr = sockaddr_in6()
        #if canImport(Darwin)
        addr.sin6_len = UInt8(MemoryLayout<sockaddr_in6>.size)
        addr.sin6_family = sa_family_t(AF_INET6)
        #elseif os(Windows)
        addr.sin6_family = ADDRESS_FAMILY(AF_INET6)
        #else
        addr.sin6_family = sa_family_t(AF_INET6)
        #endif
        addr.sin6_port = port.bigEndian
        withUnsafeMutableBytes(of: &addr.sin6_addr) { raw in
            for i in 0..<16 { raw[i] = bytes[i] }
        }
        return addr
    }

    fileprivate static func ipv4String(from addr: in_addr) -> String {
        var copy = addr
        return withUnsafeBytes(of: &copy) { raw in
            "\(raw[0]).\(raw[1]).\(raw[2]).\(raw[3])"
        }
    }

    fileprivate static func ipv6String(from addr: in6_addr) -> String {
        var copy = addr
        return withUnsafeBytes(of: &copy) { raw in
            (0..<8).map { i in
                String(format: "%x", (UInt16(raw[i * 2]) << 8) | UInt16(raw[i * 2 + 1]))
            }.joined(separator: ":")
        }
    }

    fileprivate static func ipString(from storage: sockaddr_storage) -> String? {
        var copy = storage
        let family = Int32(copy.ss_family)
        if family == AF_INET {
            let sin = withUnsafePointer(to: &copy) {
                $0.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee }
            }
            return ipv4String(from: sin.sin_addr)
        } else if family == AF_INET6 {
            let sin6 = withUnsafePointer(to: &copy) {
                $0.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) { $0.pointee }
            }
            return ipv6String(from: sin6.sin6_addr)
        }
        return nil
    }
}

// MARK: - Cross-Platform TCP Socket Wrapper

enum PartyNetworkError: Error, Equatable {
    case nonLocalAddressRejected
    case socketFailed
    case bindFailed
    case listenFailed
    case connectFailed
    case timeout
    case closed
    case frameTooLarge
}

final class PartyTCPSocket {
    enum ReadResult { case read(Int), wouldBlock, closed, error }
    enum WriteResult { case wrote(Int), wouldBlock, closed, error }
    struct PollResult { let readable: Bool; let writable: Bool; let error: Bool }

    private let lock = NSLock()
    private var fd: PartyNativeSocket
    private var closing = false
    private var activeOps = 0

    init(fd: PartyNativeSocket) {
        PartySocketRuntime.ensureInitialized()
        self.fd = fd
        #if canImport(Darwin)
        _ = PartySocketRuntime.setOption(fd, level: SOL_SOCKET, name: SO_NOSIGPIPE, value: Int32(1))
        #endif
    }

    deinit {
        close()
    }

    var isClosed: Bool {
        lock.lock(); defer { lock.unlock() }
        return closing || fd == partyInvalidSocket
    }

    private func acquireFD() -> PartyNativeSocket? {
        lock.lock(); defer { lock.unlock() }
        guard !closing, fd != partyInvalidSocket else { return nil }
        activeOps += 1
        return fd
    }

    private func releaseFD() {
        var fdToClose: PartyNativeSocket = partyInvalidSocket
        lock.lock()
        activeOps -= 1
        if activeOps == 0 && closing && fd != partyInvalidSocket {
            fdToClose = fd
            fd = partyInvalidSocket
        }
        lock.unlock()
        if fdToClose != partyInvalidSocket {
            PartySocketRuntime.closeHandle(fdToClose)
        }
    }

    private func withActiveFD<T>(_ body: (PartyNativeSocket) -> T, ifClosed: () -> T) -> T {
        guard let current = acquireFD() else { return ifClosed() }
        defer { releaseFD() }
        return body(current)
    }

    func close() {
        var fdToShutdown: PartyNativeSocket = partyInvalidSocket
        var fdToClose: PartyNativeSocket = partyInvalidSocket
        lock.lock()
        if !closing {
            closing = true
            if fd != partyInvalidSocket {
                if activeOps == 0 {
                    fdToClose = fd
                    fd = partyInvalidSocket
                } else {
                    activeOps += 1
                    fdToShutdown = fd
                }
            }
        }
        lock.unlock()
        if fdToShutdown != partyInvalidSocket {
            PartySocketRuntime.shutdownHandle(fdToShutdown)
            releaseFD()
        }
        if fdToClose != partyInvalidSocket {
            PartySocketRuntime.closeHandle(fdToClose)
        }
    }

    func setNonBlocking(_ enabled: Bool) {
        withActiveFD({ current in
            PartySocketRuntime.setNonBlocking(current, enabled: enabled)
        }, ifClosed: {})
    }

    func setNoDelay(_ enabled: Bool) {
        withActiveFD({ current in
            #if os(Windows)
            let tcpLevel = IPPROTO_TCP.rawValue
            #else
            let tcpLevel = Int32(IPPROTO_TCP)
            #endif
            _ = PartySocketRuntime.setOption(current, level: tcpLevel, name: TCP_NODELAY, value: Int32(enabled ? 1 : 0))
        }, ifClosed: {})
    }

    static func listen(bindAddress: String = "0.0.0.0", port: UInt16 = 0) throws -> (socket: PartyTCPSocket, port: UInt16) {
        PartySocketRuntime.ensureInitialized()
        guard let v4Bytes = PartyAddress.parseIPv4(bindAddress) else {
            throw PartyNetworkError.bindFailed
        }
        let rawFD = socket(AF_INET, partySockStream, 0)
        guard rawFD != partyInvalidSocket else { throw PartyNetworkError.socketFailed }
        let wrapped = PartyTCPSocket(fd: rawFD)
        #if !os(Windows)
        _ = PartySocketRuntime.setOption(rawFD, level: SOL_SOCKET, name: SO_REUSEADDR, value: Int32(1))
        #endif

        var addr = PartyAddress.makeSockAddrIn(bytes: v4Bytes, port: port)
        let bound = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                bind(rawFD, sa, PartySockLen(MemoryLayout<sockaddr_in>.size)) == 0
            }
        }
        guard bound else {
            wrapped.close()
            throw PartyNetworkError.bindFailed
        }
        guard DarwinOrWinListen(rawFD, 8) == 0 else {
            wrapped.close()
            throw PartyNetworkError.listenFailed
        }

        var assigned = sockaddr_in()
        var len = PartySockLen(MemoryLayout<sockaddr_in>.size)
        let got = withUnsafeMutablePointer(to: &assigned) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                getsockname(rawFD, sa, &len) == 0
            }
        }
        guard got else {
            wrapped.close()
            throw PartyNetworkError.bindFailed
        }
        wrapped.setNonBlocking(true)
        return (wrapped, UInt16(bigEndian: assigned.sin_port))
    }

    private static func DarwinOrWinListen(_ fd: PartyNativeSocket, _ backlog: Int32) -> Int32 {
        #if os(Windows)
        return WinSDK.listen(fd, backlog)
        #elseif canImport(Darwin)
        return Darwin.listen(fd, backlog)
        #else
        return Glibc.listen(fd, backlog)
        #endif
    }

    func acceptConnection(timeoutMs: Int32) -> (socket: PartyTCPSocket, peerIP: String)? {
        let ready = pollEvents(wantRead: true, wantWrite: false, timeoutMs: timeoutMs)
        guard ready.readable && !ready.error else { return nil }

        return withActiveFD({ current -> (socket: PartyTCPSocket, peerIP: String)? in
            var storage = sockaddr_storage()
            var len = PartySockLen(MemoryLayout<sockaddr_storage>.size)
            let clientFD = withUnsafeMutablePointer(to: &storage) { ptr in
                ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                    #if os(Windows)
                    return WinSDK.accept(current, sa, &len)
                    #elseif canImport(Darwin)
                    return Darwin.accept(current, sa, &len)
                    #else
                    return Glibc.accept(current, sa, &len)
                    #endif
                }
            }
            guard clientFD != partyInvalidSocket else { return nil }
            let clientSocket = PartyTCPSocket(fd: clientFD)
            guard let ip = PartyAddress.ipString(from: storage) else {
                clientSocket.close()
                return nil
            }
            return (clientSocket, ip)
        }, ifClosed: { nil })
    }

    static func connect(host: String, port: UInt16, timeoutSeconds: Double) throws -> PartyTCPSocket {
        PartySocketRuntime.ensureInitialized()
        guard port > 0, PartyAddress.isAllowedLocalIP(host) else {
            throw PartyNetworkError.nonLocalAddressRejected
        }

        let isV6 = PartyAddress.parseIPv4(host) == nil
        let rawFD = socket(isV6 ? AF_INET6 : AF_INET, partySockStream, 0)
        guard rawFD != partyInvalidSocket else { throw PartyNetworkError.socketFailed }
        let wrapped = PartyTCPSocket(fd: rawFD)
        wrapped.setNonBlocking(true)
        wrapped.setNoDelay(true)

        let res: Int32
        if let v4 = PartyAddress.parseIPv4(host) {
            var addr = PartyAddress.makeSockAddrIn(bytes: v4, port: port)
            res = withUnsafePointer(to: &addr) { ptr in
                ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                    #if os(Windows)
                    return WinSDK.connect(rawFD, sa, Int32(MemoryLayout<sockaddr_in>.size))
                    #elseif canImport(Darwin)
                    return Darwin.connect(rawFD, sa, socklen_t(MemoryLayout<sockaddr_in>.size))
                    #else
                    return Glibc.connect(rawFD, sa, socklen_t(MemoryLayout<sockaddr_in>.size))
                    #endif
                }
            }
        } else if let v6 = PartyAddress.parseIPv6(host) {
            var addr = PartyAddress.makeSockAddrIn6(bytes: v6, port: port)
            res = withUnsafePointer(to: &addr) { ptr in
                ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                    #if os(Windows)
                    return WinSDK.connect(rawFD, sa, Int32(MemoryLayout<sockaddr_in6>.size))
                    #elseif canImport(Darwin)
                    return Darwin.connect(rawFD, sa, socklen_t(MemoryLayout<sockaddr_in6>.size))
                    #else
                    return Glibc.connect(rawFD, sa, socklen_t(MemoryLayout<sockaddr_in6>.size))
                    #endif
                }
            }
        } else {
            wrapped.close()
            throw PartyNetworkError.nonLocalAddressRejected
        }

        if res != 0 {
            guard PartySocketRuntime.lastErrorWouldBlock() else {
                wrapped.close()
                throw PartyNetworkError.connectFailed
            }
            let deadline = PartySocketRuntime.monotonicNow() + timeoutSeconds
            while true {
                let remaining = deadline - PartySocketRuntime.monotonicNow()
                if remaining <= 0 {
                    wrapped.close()
                    throw PartyNetworkError.timeout
                }
                let poll = wrapped.pollEvents(wantRead: false, wantWrite: true, timeoutMs: max(1, Int32(min(remaining * 1000, 100))))
                if poll.error {
                    wrapped.close()
                    throw PartyNetworkError.connectFailed
                }
                if poll.writable {
                    var soError: Int32 = 0
                    var errLen = PartySockLen(MemoryLayout<Int32>.size)
                    let ok = withUnsafeMutablePointer(to: &soError) { ptr -> Bool in
                        #if os(Windows)
                        return ptr.withMemoryRebound(to: CChar.self, capacity: MemoryLayout<Int32>.size) { cptr in
                            getsockopt(rawFD, SOL_SOCKET, SO_ERROR, cptr, &errLen) == 0
                        }
                        #else
                        return getsockopt(rawFD, SOL_SOCKET, SO_ERROR, ptr, &errLen) == 0
                        #endif
                    }
                    if ok && soError == 0 { break }
                    wrapped.close()
                    throw PartyNetworkError.connectFailed
                }
            }
        }
        return wrapped
    }

    func pollEvents(wantRead: Bool, wantWrite: Bool, timeoutMs: Int32) -> PollResult {
        withActiveFD({ current -> PollResult in
            #if os(Windows)
            var pfd = WSAPOLLFD()
            pfd.fd = current
            pfd.events = Int16((wantRead ? POLLRDNORM : 0) | (wantWrite ? POLLWRNORM : 0))
            let rc = WSAPoll(&pfd, 1, timeoutMs)
            if rc < 0 {
                return PollResult(readable: false, writable: false, error: !PartySocketRuntime.lastErrorInterrupted())
            }
            if rc == 0 {
                return PollResult(readable: false, writable: false, error: false)
            }
            let revents = Int32(pfd.revents)
            let err = (revents & (POLLERR | POLLNVAL)) != 0
            let readable = (revents & (POLLRDNORM | POLLHUP)) != 0
            let writable = (revents & POLLWRNORM) != 0
            return PollResult(readable: readable, writable: writable, error: err)
            #else
            var pfd = pollfd(fd: current,
                             events: Int16((wantRead ? POLLIN : 0) | (wantWrite ? POLLOUT : 0)),
                             revents: 0)
            let rc = poll(&pfd, 1, timeoutMs)
            if rc < 0 {
                return PollResult(readable: false, writable: false, error: !PartySocketRuntime.lastErrorInterrupted())
            }
            if rc == 0 {
                return PollResult(readable: false, writable: false, error: false)
            }
            let revents = Int32(pfd.revents)
            let err = (revents & (POLLERR | POLLNVAL)) != 0
            let readable = (revents & (POLLIN | POLLHUP)) != 0
            let writable = (revents & POLLOUT) != 0
            return PollResult(readable: readable, writable: writable, error: err)
            #endif
        }, ifClosed: {
            PollResult(readable: false, writable: false, error: true)
        })
    }

    func tryRead(into buffer: inout [UInt8]) -> ReadResult {
        guard let current = acquireFD() else { return .closed }
        defer { releaseFD() }
        let n: Int = buffer.withUnsafeMutableBytes { raw in
            guard let base = raw.baseAddress else { return -1 }
            #if os(Windows)
            return Int(recv(current, base.assumingMemoryBound(to: CChar.self), Int32(raw.count), 0))
            #else
            return recv(current, base, raw.count, 0)
            #endif
        }
        if n > 0 { return .read(n) }
        if n == 0 { return .closed }
        if PartySocketRuntime.lastErrorWouldBlock() || PartySocketRuntime.lastErrorInterrupted() { return .wouldBlock }
        return .error
    }

    func tryWrite(_ data: Data) -> WriteResult {
        withActiveFD({ current -> WriteResult in
            if data.isEmpty { return .wrote(0) }
            let n: Int = data.withUnsafeBytes { raw in
                guard let base = raw.baseAddress else { return -1 }
                #if os(Windows)
                return Int(send(current, base.assumingMemoryBound(to: CChar.self), Int32(raw.count), 0))
                #elseif os(Linux)
                return send(current, base, raw.count, Int32(MSG_NOSIGNAL))
                #else
                return send(current, base, raw.count, 0)
                #endif
            }
            if n > 0 { return .wrote(n) }
            if n == 0 { return .wouldBlock }
            if PartySocketRuntime.lastErrorWouldBlock() || PartySocketRuntime.lastErrorInterrupted() { return .wouldBlock }
            return .error
        }, ifClosed: { .closed })
    }

    /// Detects whether the peer has closed the TCP socket while waiting (e.g., during host approval).
    func isPeerClosed() -> Bool {
        withActiveFD({ current -> Bool in
            var byte: UInt8 = 0
            let n: Int = withUnsafeMutableBytes(of: &byte) { raw in
                #if os(Windows)
                return Int(recv(current, raw.baseAddress!.assumingMemoryBound(to: CChar.self), 1, MSG_PEEK))
                #else
                return recv(current, raw.baseAddress!, 1, Int32(MSG_PEEK))
                #endif
            }
            if n == 0 { return true }
            if n < 0 {
                return !(PartySocketRuntime.lastErrorWouldBlock() || PartySocketRuntime.lastErrorInterrupted())
            }
            return false
        }, ifClosed: { true })
    }

    // MARK: - Blocking Framed Helpers with Deadlines (used during Handshake)

    func readExact(_ count: Int, deadline: Double) throws -> Data {
        setNonBlocking(true)
        var result = Data()
        result.reserveCapacity(count)
        let maxChunk = min(max(count, 1), 4096)
        while result.count < count {
            let remaining = deadline - PartySocketRuntime.monotonicNow()
            if remaining <= 0 { throw PartyNetworkError.timeout }
            let need = min(count - result.count, maxChunk)
            var chunk = [UInt8](repeating: 0, count: need)
            switch tryRead(into: &chunk) {
            case .read(let n):
                result.append(contentsOf: chunk.prefix(n))
            case .wouldBlock:
                let p = pollEvents(wantRead: true, wantWrite: false, timeoutMs: max(1, Int32(min(remaining * 1000, 100))))
                if p.error { throw PartyNetworkError.closed }
            case .closed, .error:
                throw PartyNetworkError.closed
            }
        }
        return result
    }

    func writeAll(_ data: Data, deadline: Double) throws {
        setNonBlocking(true)
        var offset = 0
        while offset < data.count {
            let remaining = deadline - PartySocketRuntime.monotonicNow()
            if remaining <= 0 { throw PartyNetworkError.timeout }
            let slice = data.subdata(in: offset..<data.count)
            switch tryWrite(slice) {
            case .wrote(let n):
                offset += n
            case .wouldBlock:
                let p = pollEvents(wantRead: false, wantWrite: true, timeoutMs: max(1, Int32(min(remaining * 1000, 100))))
                if p.error { throw PartyNetworkError.closed }
            case .closed, .error:
                throw PartyNetworkError.closed
            }
        }
    }

    func readFramedMessage(maxSize: Int, deadline: Double) throws -> Data {
        let header = try readExact(4, deadline: deadline)
        let length = header.reduce(0) { ($0 << 8) | Int($1) }
        guard length >= 1 && length <= maxSize else { throw PartyNetworkError.frameTooLarge }
        return try readExact(length, deadline: deadline)
    }

    func writeFramedMessage(_ payload: Data, deadline: Double) throws {
        var frame = Data(capacity: 4 + payload.count)
        var lenBE = UInt32(payload.count).bigEndian
        withUnsafeBytes(of: &lenBE) { frame.append(contentsOf: $0) }
        frame.append(payload)
        try writeAll(frame, deadline: deadline)
    }
}

// MARK: - Local Wi-Fi UDP Multicast Discovery (239.255.77.77:41234, TTL = 1)

struct DiscoveredPartyHost: Equatable {
    let id: Foundation.UUID
    let name: String
    let ip: String
    let port: UInt16
    var lastSeen: Double
}

struct PartyDiscoveryPayload: Codable {
    let v: Int
    let id: Foundation.UUID
    let name: String
    let port: UInt16
}

enum PartyDiscoveryConstants {
    static let multicastGroup = "239.255.77.77"
    static let multicastBytes: [UInt8] = [239, 255, 77, 77]
    static let port: UInt16 = 41234
    static let staleTimeout: Double = 5.0
    static let beaconInterval: Double = 1.0
}

private final class PartyDiscoveryBeacon {
    private let queue = DispatchQueue(label: "dancepet.party.beacon", qos: .utility)
    private let payload: Data
    private var running = false
    private var fd: PartyNativeSocket = partyInvalidSocket

    init?(id: Foundation.UUID, name: String, port: UInt16) {
        let packet = PartyDiscoveryPayload(
            v: PartyHandshakeCore.protocolVersion,
            id: id,
            name: PartyHandshakeCore.sanitizeName(name, fallback: "Dance Pet Host"),
            port: port
        )
        guard let encoded = try? JSONEncoder().encode(packet) else { return nil }
        self.payload = encoded
    }

    func start() {
        PartySocketRuntime.ensureInitialized()
        queue.async { [weak self] in
            guard let self, !self.running else { return }
            self.running = true
            let sock = socket(AF_INET, partySockDgram, 0)
            guard sock != partyInvalidSocket else { return }
            self.fd = sock
            // IP_MULTICAST_TTL = 1 keeps beacons strictly on the local Wi-Fi subnet.
            #if os(Windows) || os(Linux)
            _ = PartySocketRuntime.setOption(sock, level: Int32(IPPROTO_IP), name: IP_MULTICAST_TTL, value: Int32(1))
            #else
            _ = PartySocketRuntime.setOption(sock, level: Int32(IPPROTO_IP), name: IP_MULTICAST_TTL, value: UInt8(1))
            #endif
            self.sendLoop()
        }
    }

    deinit {
        PartySocketRuntime.closeHandle(fd)
    }

    func stop() {
        queue.async { [weak self] in
            guard let self else { return }
            self.running = false
            PartySocketRuntime.closeHandle(self.fd)
            self.fd = partyInvalidSocket
        }
    }

    private func sendLoop() {
        guard running, fd != partyInvalidSocket else { return }
        var dest = PartyAddress.makeSockAddrIn(bytes: PartyDiscoveryConstants.multicastBytes,
                                               port: PartyDiscoveryConstants.port)
        let currentFD = fd
        payload.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            withUnsafePointer(to: &dest) { ptr in
                ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                    #if os(Windows)
                    _ = sendto(currentFD, base.assumingMemoryBound(to: CChar.self), Int32(raw.count), 0,
                               sa, Int32(MemoryLayout<sockaddr_in>.size))
                    #elseif os(Linux)
                    _ = sendto(currentFD, base, raw.count, Int32(MSG_NOSIGNAL), sa, socklen_t(MemoryLayout<sockaddr_in>.size))
                    #else
                    _ = sendto(currentFD, base, raw.count, 0, sa, socklen_t(MemoryLayout<sockaddr_in>.size))
                    #endif
                }
            }
        }
        queue.asyncAfter(deadline: .now() + PartyDiscoveryConstants.beaconInterval) { [weak self] in
            self?.sendLoop()
        }
    }
}

final class PartyDiscoveryBrowser {
    static let maxDiscoveredHosts = 32
    static let maxHostsPerIP = 2
    static let callbackThrottleInterval: Double = 0.2

    private let queue = DispatchQueue(label: "dancepet.party.browser", qos: .utility)
    private let callbackQueue: DispatchQueue
    private let lock = NSLock()
    private var running = false
    private var fd: PartyNativeSocket = partyInvalidSocket
    private var closingFD = false
    private var activeOps = 0
    private var hosts = [Foundation.UUID: DiscoveredPartyHost]()
    var onUpdated: (([DiscoveredPartyHost]) -> Void)?

    init(callbackQueue: DispatchQueue = .main) {
        self.callbackQueue = callbackQueue
    }

    deinit {
        closeFD()
    }

    func start() {
        PartySocketRuntime.ensureInitialized()
        lock.lock()
        guard !running else { lock.unlock(); return }
        running = true
        closingFD = false
        lock.unlock()

        queue.async { [weak self] in
            self?.runLoop()
        }
    }

    func stop() {
        lock.lock()
        running = false
        hosts.removeAll()
        lock.unlock()
        closeFD()
    }

    private func isRunning() -> Bool {
        lock.lock(); defer { lock.unlock() }
        return running
    }

    private func acquireFD() -> PartyNativeSocket? {
        lock.lock(); defer { lock.unlock() }
        guard !closingFD, fd != partyInvalidSocket else { return nil }
        activeOps += 1
        return fd
    }

    private func releaseFD() {
        var fdToClose: PartyNativeSocket = partyInvalidSocket
        lock.lock()
        activeOps -= 1
        if activeOps == 0 && closingFD && fd != partyInvalidSocket {
            fdToClose = fd
            fd = partyInvalidSocket
        }
        lock.unlock()
        if fdToClose != partyInvalidSocket {
            PartySocketRuntime.closeHandle(fdToClose)
        }
    }

    private func withActiveFD<T>(_ body: (PartyNativeSocket) -> T, ifClosed: () -> T) -> T {
        guard let current = acquireFD() else { return ifClosed() }
        defer { releaseFD() }
        return body(current)
    }

    private func closeFD() {
        var fdToShutdown: PartyNativeSocket = partyInvalidSocket
        var fdToClose: PartyNativeSocket = partyInvalidSocket
        lock.lock()
        if !closingFD && fd != partyInvalidSocket {
            closingFD = true
            if activeOps == 0 {
                fdToClose = fd
                fd = partyInvalidSocket
            } else {
                activeOps += 1
                fdToShutdown = fd
            }
        }
        lock.unlock()
        if fdToShutdown != partyInvalidSocket {
            PartySocketRuntime.shutdownHandle(fdToShutdown)
            releaseFD()
        }
        if fdToClose != partyInvalidSocket {
            PartySocketRuntime.closeHandle(fdToClose)
        }
    }

    /// Processes a single discovery datagram, enforcing total and per-IP caps.
    /// Returns whether the host table changed and whether an immediate callback is warranted.
    @discardableResult
    func ingestDatagram(_ data: Data, from sourceIP: String, now: Double) -> (changed: Bool, urgent: Bool) {
        guard PartyAddress.isAllowedLocalIP(sourceIP),
              let payload = try? JSONDecoder().decode(PartyDiscoveryPayload.self, from: data),
              payload.v == PartyHandshakeCore.protocolVersion,
              payload.port > 0 else {
            return (false, false)
        }
        // Always use the authenticated kernel recvfrom source IP, never trust any IP in payload.
        let cleanName = PartyHandshakeCore.sanitizeName(payload.name, fallback: "Dance Pet Host")
        let entry = DiscoveredPartyHost(id: payload.id, name: cleanName, ip: sourceIP,
                                        port: payload.port, lastSeen: now)
        lock.lock()
        defer { lock.unlock() }
        if let old = hosts[payload.id] {
            if old.ip != sourceIP {
                let perIP = hosts.values.reduce(0) { $0 + ($1.ip == sourceIP ? 1 : 0) }
                guard perIP < Self.maxHostsPerIP else { return (false, false) }
            }
            hosts[payload.id] = entry
            let modified = old.name != entry.name || old.ip != entry.ip || old.port != entry.port
            return (modified, false)
        } else {
            guard hosts.count < Self.maxDiscoveredHosts else { return (false, false) }
            let perIP = hosts.values.reduce(0) { $0 + ($1.ip == sourceIP ? 1 : 0) }
            guard perIP < Self.maxHostsPerIP else { return (false, false) }
            hosts[payload.id] = entry
            return (true, true)
        }
    }

    @discardableResult
    func expireStale(now: Double) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        let before = hosts.count
        hosts = hosts.filter { now - $0.value.lastSeen <= PartyDiscoveryConstants.staleTimeout }
        return hosts.count != before
    }

    func currentHostsSnapshot() -> [DiscoveredPartyHost] {
        lock.lock()
        defer { lock.unlock() }
        return hosts.values.sorted { ($0.name, $0.id.uuidString) < ($1.name, $1.id.uuidString) }
    }

    private func runLoop() {
        let sock = socket(AF_INET, partySockDgram, 0)
        guard sock != partyInvalidSocket else { return }

        _ = PartySocketRuntime.setOption(sock, level: SOL_SOCKET, name: SO_REUSEADDR, value: Int32(1))
        #if canImport(Darwin) || os(Linux)
        _ = PartySocketRuntime.setOption(sock, level: SOL_SOCKET, name: SO_REUSEPORT, value: Int32(1))
        #endif

        var bindAddr = PartyAddress.makeSockAddrIn(bytes: [0, 0, 0, 0], port: PartyDiscoveryConstants.port)
        let bound = withUnsafePointer(to: &bindAddr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                bind(sock, sa, PartySockLen(MemoryLayout<sockaddr_in>.size)) == 0
            }
        }
        guard bound else {
            lock.lock()
            if fd == sock { fd = partyInvalidSocket }
            lock.unlock()
            PartySocketRuntime.closeHandle(sock)
            return
        }

        // Join local Wi-Fi multicast group 239.255.77.77
        var mreq = ip_mreq()
        withUnsafeMutableBytes(of: &mreq.imr_multiaddr) { raw in
            for i in 0..<4 { raw[i] = PartyDiscoveryConstants.multicastBytes[i] }
        }
        withUnsafeMutableBytes(of: &mreq.imr_interface) { raw in
            for i in 0..<4 { raw[i] = 0 }
        }
        #if os(Windows)
        _ = PartySocketRuntime.setOption(sock, level: Int32(IPPROTO_IP), name: IP_ADD_MEMBERSHIP, value: mreq)
        #else
        _ = PartySocketRuntime.setOption(sock, level: Int32(IPPROTO_IP), name: IP_ADD_MEMBERSHIP, value: mreq)
        #endif
        PartySocketRuntime.setNonBlocking(sock, enabled: true)

        lock.lock()
        if !running {
            lock.unlock()
            PartySocketRuntime.closeHandle(sock)
            return
        }
        fd = sock
        closingFD = false
        lock.unlock()
        defer { closeFD() }

        var pendingUpdate = false
        var lastNotifyTime = -Double.infinity
        var buf = [UInt8](repeating: 0, count: 1024)
        while isRunning() {
            // Poll with 250ms timeout (100ms when a coalesced update is pending) so stale hosts expire promptly.
            let pollTimeoutMs: Int32 = pendingUpdate ? 100 : 250
            let readable: Bool = withActiveFD({ currentFD in
                #if os(Windows)
                var pfd = WSAPOLLFD(fd: currentFD, events: Int16(POLLRDNORM), revents: 0)
                return WSAPoll(&pfd, 1, pollTimeoutMs) > 0 && (Int32(pfd.revents) & POLLRDNORM) != 0
                #else
                var pfd = pollfd(fd: currentFD, events: Int16(POLLIN), revents: 0)
                return poll(&pfd, 1, pollTimeoutMs) > 0 && (Int32(pfd.revents) & POLLIN) != 0
                #endif
            }, ifClosed: { false })

            if !isRunning() { break }

            let now = PartySocketRuntime.monotonicNow()
            var changed = false
            var urgent = false

            if readable {
                for _ in 0..<16 {
                    var sender = sockaddr_storage()
                    var senderLen = PartySockLen(MemoryLayout<sockaddr_storage>.size)
                    let count: Int = withActiveFD({ currentFD in
                        buf.withUnsafeMutableBytes { raw in
                            withUnsafeMutablePointer(to: &sender) { ptr in
                                ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                                    #if os(Windows)
                                    return Int(recvfrom(currentFD, raw.baseAddress!.assumingMemoryBound(to: CChar.self),
                                                        Int32(raw.count), 0, sa, &senderLen))
                                    #else
                                    return recvfrom(currentFD, raw.baseAddress!, raw.count, 0, sa, &senderLen)
                                    #endif
                                }
                            }
                        }
                    }, ifClosed: { -1 })
                    if count <= 0 { break }
                    if let sourceIP = PartyAddress.ipString(from: sender) {
                        let outcome = ingestDatagram(Data(buf.prefix(count)), from: sourceIP, now: now)
                        if outcome.changed { changed = true }
                        if outcome.urgent { urgent = true }
                    }
                }
            }

            // Expire stale entries after 5 seconds.
            if expireStale(now: now) {
                changed = true
                urgent = true
            }

            if changed { pendingUpdate = true }

            if pendingUpdate && (urgent || now - lastNotifyTime >= Self.callbackThrottleInterval) {
                pendingUpdate = false
                lastNotifyTime = now
                let snapshot = currentHostsSnapshot()
                callbackQueue.async { [weak self] in
                    self?.onUpdated?(snapshot)
                }
            }
        }
    }
}

// MARK: - Host Approval Request

/// Represents a cryptographically authenticated guest waiting for explicit host approval.
final class PartyPendingRequest {
    let id: Foundation.UUID
    let guestName: String
    let peerIP: String

    private let lock = NSLock()
    private let semaphore = DispatchSemaphore(value: 0)
    private var _decision: Bool?

    init(id: Foundation.UUID, guestName: String, peerIP: String) {
        self.id = id
        self.guestName = guestName
        self.peerIP = peerIP
    }

    var decision: Bool? {
        lock.lock(); defer { lock.unlock() }
        return _decision
    }

    func approve() { resolve(true) }
    func deny() { resolve(false) }

    fileprivate func resolve(_ approved: Bool) {
        lock.lock()
        guard _decision == nil else { lock.unlock(); return }
        _decision = approved
        lock.unlock()
        semaphore.signal()
    }

    fileprivate func waitDecision(timeoutSeconds: Double) -> Bool? {
        if let d = decision { return d }
        _ = semaphore.wait(timeout: .now() + timeoutSeconds)
        return decision
    }
}

// MARK: - Wi-Fi Party Host Server

final class PartyHostServer {
    static let maxActiveGuests = 4
    static let maxPendingConnections = 4
    static let maxPendingPerIP = 2
    static let defaultClientHelloTimeout: Double = 3.0
    static let defaultHandshakeTimeout: Double = 10.0
    static let defaultApprovalTimeout: Double = 30.0

    let hostID = Foundation.UUID()
    let hostName: String
    let bindAddress: String
    let enableDiscovery: Bool
    let clientHelloTimeout: Double
    let handshakeTimeout: Double
    let approvalTimeout: Double
    let pbkdf2Iterations: Int
    let rateLimiter = PartyRateLimiter()

    private let callbackQueue: DispatchQueue
    private let acceptQueue = DispatchQueue(label: "dancepet.party.host.accept", qos: .userInitiated)
    private let workerQueue = DispatchQueue(label: "dancepet.party.host.workers", qos: .userInitiated, attributes: .concurrent)
    private let lock = NSLock()

    private var _roomCode: String
    private var roomCodeEpoch: UInt64 = 0
    private var _port: UInt16 = 0
    private var running = false
    private var listener: PartyTCPSocket?
    private var beacon: PartyDiscoveryBeacon?
    private var activeGuests = Set<Foundation.UUID>()
    private var pendingCount = 0
    private var pendingPerIP = [String: Int]()
    private var pendingRequests = [Foundation.UUID: PartyPendingRequest]()

    var roomCode: String {
        lock.lock(); defer { lock.unlock() }
        return _roomCode
    }

    var port: UInt16 {
        lock.lock(); defer { lock.unlock() }
        return _port
    }

    var onStarted: ((UInt16, String) -> Void)?
    var onRoomCodeRotated: ((String, Bool) -> Void)?
    var onApprovalRequested: ((PartyPendingRequest) -> Void)?
    var onApprovalExpired: ((Foundation.UUID) -> Void)?
    var onGuestConnected: ((Foundation.UUID, String, PartyConnection) -> Void)?
    var onAuthFailed: ((String, String) -> Void)?
    var onError: ((String) -> Void)?

    init(hostName: String,
         roomCode: String? = nil,
         bindAddress: String = "0.0.0.0",
         enableDiscovery: Bool = true,
         clientHelloTimeout: Double = defaultClientHelloTimeout,
         handshakeTimeout: Double = defaultHandshakeTimeout,
         approvalTimeout: Double = defaultApprovalTimeout,
         pbkdf2Iterations: Int = PartyHandshakeCore.pbkdf2Iterations,
         callbackQueue: DispatchQueue = .main) throws {
        self.hostName = PartyHandshakeCore.sanitizeName(hostName, fallback: "Dance Pet Host")
        if let roomCode {
            guard let formatted = PartyRoomCode.format(roomCode) else {
                throw PartyHandshakeError.invalidRoomCode
            }
            self._roomCode = formatted
        } else {
            self._roomCode = try PartyRoomCode.generate()
        }
        self.bindAddress = bindAddress
        self.enableDiscovery = enableDiscovery
        self.clientHelloTimeout = clientHelloTimeout
        self.handshakeTimeout = handshakeTimeout
        self.approvalTimeout = approvalTimeout
        self.pbkdf2Iterations = pbkdf2Iterations
        self.callbackQueue = callbackQueue
    }

    func start() throws {
        lock.lock()
        guard !running else { lock.unlock(); return }
        lock.unlock()

        let (sock, assignedPort) = try PartyTCPSocket.listen(bindAddress: bindAddress, port: 0)
        lock.lock()
        running = true
        listener = sock
        _port = assignedPort
        let code = _roomCode
        lock.unlock()

        if enableDiscovery {
            let b = PartyDiscoveryBeacon(id: hostID, name: hostName, port: assignedPort)
            lock.lock()
            beacon = b
            lock.unlock()
            b?.start()
        }

        callbackQueue.async { [weak self] in
            self?.onStarted?(assignedPort, code)
        }

        acceptQueue.async { [weak self] in
            self?.acceptLoop(sock)
        }
    }

    @discardableResult
    func rotateRoomCode(automatic: Bool = false) -> String? {
        guard let next = try? PartyRoomCode.generate() else { return nil }
        lock.lock()
        _roomCode = next
        roomCodeEpoch &+= 1
        let pending = Array(pendingRequests.values)
        pendingRequests.removeAll()
        lock.unlock()
        for req in pending { req.deny() }
        rateLimiter.resetForNewRoomCode()
        callbackQueue.async { [weak self] in
            self?.onRoomCodeRotated?(next, automatic)
        }
        return next
    }

    func stop() {
        lock.lock()
        running = false
        let sock = listener
        listener = nil
        let b = beacon
        beacon = nil
        let pending = Array(pendingRequests.values)
        pendingRequests.removeAll()
        lock.unlock()

        b?.stop()
        sock?.close()
        for req in pending { req.deny() }
    }

    private func isRunning() -> Bool {
        lock.lock(); defer { lock.unlock() }
        return running
    }

    private func isCurrentEpoch(_ epoch: UInt64) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return running && roomCodeEpoch == epoch
    }

    private func acceptLoop(_ sock: PartyTCPSocket) {
        while isRunning() {
            guard let (clientSocket, peerIP) = sock.acceptConnection(timeoutMs: 100) else {
                continue
            }
            // Enforce strict local/private IP only!
            guard PartyAddress.isAllowedLocalIP(peerIP) else {
                clientSocket.close()
                continue
            }
            let now = PartySocketRuntime.monotonicNow()
            guard rateLimiter.canAttempt(from: peerIP, now: now) else {
                clientSocket.close()
                continue
            }

            lock.lock()
            let perIPCount = pendingPerIP[peerIP, default: 0]
            let canAccept = running
                && activeGuests.count < Self.maxActiveGuests
                && pendingCount < Self.maxPendingConnections
                && perIPCount < Self.maxPendingPerIP
            if canAccept {
                pendingCount += 1
                pendingPerIP[peerIP] = perIPCount + 1
            }
            let codeSnapshot = _roomCode
            let epochSnapshot = roomCodeEpoch
            lock.unlock()

            guard canAccept else {
                clientSocket.close()
                continue
            }

            workerQueue.async { [weak self] in
                self?.handleIncomingClient(socket: clientSocket, peerIP: peerIP, roomCode: codeSnapshot, epoch: epochSnapshot)
            }
        }
    }

    private func handleIncomingClient(socket: PartyTCPSocket, peerIP: String, roomCode: String, epoch: UInt64) {
        let peerID = Foundation.UUID()
        var handedOffToStream = false
        defer {
            lock.lock()
            pendingCount = max(0, pendingCount - 1)
            if let current = pendingPerIP[peerIP] {
                if current <= 1 {
                    pendingPerIP.removeValue(forKey: peerIP)
                } else {
                    pendingPerIP[peerIP] = current - 1
                }
            }
            pendingRequests.removeValue(forKey: peerID)
            lock.unlock()
            if !handedOffToStream {
                socket.close()
            }
        }

        let startNow = PartySocketRuntime.monotonicNow()
        let helloDeadline = startNow + min(clientHelloTimeout, handshakeTimeout)
        let deadline = startNow + handshakeTimeout
        let handshake: PartyHostHandshake
        do {
            handshake = try PartyHostHandshake(roomCode: roomCode, hostName: hostName, iterations: pbkdf2Iterations)
        } catch {
            return
        }

        // 1. Read ClientHello (short 3s timeout) -> respond ServerHello
        let serverHello: PartyHandshakeMessage
        do {
            let helloData = try socket.readFramedMessage(maxSize: PartyHandshakeMessage.maxEncodedSize, deadline: helloDeadline)
            let helloMsg = try PartyHandshakeMessage.decode(helloData)
            guard isCurrentEpoch(epoch) else {
                if let rejectBytes = try? handshake.deny(reason: "Room code expired.").encode() {
                    try? socket.writeFramedMessage(rejectBytes, deadline: PartySocketRuntime.monotonicNow() + 1.0)
                }
                return
            }
            serverHello = try handshake.handleClientHello(helloMsg)
            try socket.writeFramedMessage(try serverHello.encode(), deadline: deadline)
        } catch {
            rateLimiter.recordPreAuthFailure(from: peerIP, now: PartySocketRuntime.monotonicNow())
            return
        }

        // 2. Read ClientAuth -> verify in constant time
        let guestName: String
        do {
            let authData = try socket.readFramedMessage(maxSize: PartyHandshakeMessage.maxEncodedSize, deadline: deadline)
            let authMsg = try PartyHandshakeMessage.decode(authData)
            guard isCurrentEpoch(epoch) else {
                if let rejectBytes = try? handshake.deny(reason: "Room code expired.").encode() {
                    try? socket.writeFramedMessage(rejectBytes, deadline: PartySocketRuntime.monotonicNow() + 1.0)
                }
                return
            }
            guestName = try handshake.handleClientAuth(authMsg)
        } catch PartyHandshakeError.authenticationFailed {
            let shouldRotate = rateLimiter.recordFailure(from: peerIP, now: PartySocketRuntime.monotonicNow())
            if let rejectBytes = try? PartyHandshakeMessage.reject(reason: "Invalid room code.").encode() {
                try? socket.writeFramedMessage(rejectBytes, deadline: PartySocketRuntime.monotonicNow() + 1.0)
            }
            callbackQueue.async { [weak self] in
                self?.onAuthFailed?(peerIP, "Invalid room code.")
            }
            if shouldRotate {
                _ = rotateRoomCode(automatic: true)
            }
            return
        } catch {
            rateLimiter.recordPreAuthFailure(from: peerIP, now: PartySocketRuntime.monotonicNow())
            return
        }

        // 3. Cryptographic auth succeeded -> verify room-code epoch and require explicit host approval!
        let request = PartyPendingRequest(id: peerID, guestName: guestName, peerIP: peerIP)
        lock.lock()
        guard running, roomCodeEpoch == epoch else {
            lock.unlock()
            if let rejectBytes = try? handshake.deny(reason: "Room code expired.").encode() {
                try? socket.writeFramedMessage(rejectBytes, deadline: PartySocketRuntime.monotonicNow() + 1.0)
            }
            return
        }
        pendingRequests[peerID] = request
        lock.unlock()

        rateLimiter.recordSuccess(from: peerIP)
        callbackQueue.async { [weak self] in
            self?.onApprovalRequested?(request)
        }

        let approvalDeadline = PartySocketRuntime.monotonicNow() + approvalTimeout
        var approved = false
        var timedOutOrDisconnected = false

        while isCurrentEpoch(epoch) {
            if let decision = request.decision {
                approved = decision
                break
            }
            let remaining = approvalDeadline - PartySocketRuntime.monotonicNow()
            if remaining <= 0 {
                timedOutOrDisconnected = true
                break
            }
            if socket.isPeerClosed() {
                timedOutOrDisconnected = true
                break
            }
            _ = request.waitDecision(timeoutSeconds: min(0.05, remaining))
        }

        let epochValid = isCurrentEpoch(epoch)
        if !approved || !epochValid {
            let reason: String
            if !epochValid {
                reason = "Room code expired."
            } else if timedOutOrDisconnected {
                reason = "Host approval timed out."
            } else {
                reason = "Host declined the request."
            }
            if let rejectBytes = try? handshake.deny(reason: reason).encode() {
                try? socket.writeFramedMessage(rejectBytes, deadline: PartySocketRuntime.monotonicNow() + 1.0)
            }
            if timedOutOrDisconnected || !epochValid {
                callbackQueue.async { [weak self] in
                    self?.onApprovalExpired?(peerID)
                }
            }
            return
        }

        // Re-check room-code epoch and active guest capacity under lock before approving.
        lock.lock()
        let epochStillValid = roomCodeEpoch == epoch
        let hasCapacity = running && epochStillValid && activeGuests.count < Self.maxActiveGuests
        if hasCapacity { activeGuests.insert(peerID) }
        lock.unlock()

        guard hasCapacity else {
            let reason = epochStillValid ? "Party is full." : "Room code expired."
            if let rejectBytes = try? handshake.deny(reason: reason).encode() {
                try? socket.writeFramedMessage(rejectBytes, deadline: PartySocketRuntime.monotonicNow() + 1.0)
            }
            if !epochStillValid {
                callbackQueue.async { [weak self] in
                    self?.onApprovalExpired?(peerID)
                }
            }
            return
        }

        // 4. Emit ServerAuth and hand off encrypted PartyStream
        do {
            let (serverAuth, cipher) = try handshake.approve()
            try socket.writeFramedMessage(try serverAuth.encode(), deadline: PartySocketRuntime.monotonicNow() + 5.0)
            let stream = PartyStream(socket: socket, cipher: cipher, callbackQueue: callbackQueue) { [weak self] in
                self?.releaseGuestSlot(peerID)
            }
            handedOffToStream = true
            callbackQueue.async { [weak self] in
                self?.onGuestConnected?(peerID, guestName, stream)
            }
        } catch {
            releaseGuestSlot(peerID)
        }
    }

    private func releaseGuestSlot(_ peerID: Foundation.UUID) {
        lock.lock()
        activeGuests.remove(peerID)
        lock.unlock()
    }
}

// MARK: - Wi-Fi Party Guest Client

final class PartyGuestClient {
    private let callbackQueue: DispatchQueue
    private let connectQueue = DispatchQueue(label: "dancepet.party.guest.connect", qos: .userInitiated)
    private let lock = NSLock()
    private var browser: PartyDiscoveryBrowser?
    private var connectingSocket: PartyTCPSocket?
    private var cancelled = false

    let handshakeTimeout: Double
    let approvalWaitTimeout: Double
    let pbkdf2Iterations: Int

    var onHostsUpdated: (([DiscoveredPartyHost]) -> Void)?
    var onStatusChanged: ((String) -> Void)?
    var onConnected: ((Foundation.UUID, String, PartyConnection) -> Void)?
    var onFailed: ((String) -> Void)?

    init(handshakeTimeout: Double = 10.0,
         approvalWaitTimeout: Double = 35.0,
         pbkdf2Iterations: Int = PartyHandshakeCore.pbkdf2Iterations,
         callbackQueue: DispatchQueue = .main) {
        self.handshakeTimeout = handshakeTimeout
        self.approvalWaitTimeout = approvalWaitTimeout
        self.pbkdf2Iterations = pbkdf2Iterations
        self.callbackQueue = callbackQueue
    }

    func startBrowsing() {
        stopBrowsing()
        let b = PartyDiscoveryBrowser(callbackQueue: callbackQueue)
        b.onUpdated = { [weak self] hosts in
            self?.onHostsUpdated?(hosts)
        }
        lock.lock()
        browser = b
        lock.unlock()
        b.start()
    }

    func stopBrowsing() {
        lock.lock()
        let b = browser
        browser = nil
        lock.unlock()
        b?.stop()
    }

    func connect(host: String, port: UInt16, roomCode: String, guestName: String) {
        stopBrowsing()
        guard PartyAddress.isAllowedLocalIP(host) else {
            notifyFailed("Only local Wi-Fi addresses are allowed.")
            return
        }
        guard PartyRoomCode.isValid(roomCode) else {
            notifyFailed("Enter a valid 8-character room code (XXXX-XXXX).")
            return
        }

        lock.lock()
        cancelled = false
        lock.unlock()

        connectQueue.async { [weak self] in
            self?.performConnect(host: host, port: port, roomCode: roomCode, guestName: guestName)
        }
    }

    func stop() {
        stopBrowsing()
        lock.lock()
        cancelled = true
        let sock = connectingSocket
        connectingSocket = nil
        lock.unlock()
        sock?.close()
    }

    private func isCancelled() -> Bool {
        lock.lock(); defer { lock.unlock() }
        return cancelled
    }

    private func notifyStatus(_ message: String) {
        callbackQueue.async { [weak self] in
            guard let self, !self.isCancelled() else { return }
            self.onStatusChanged?(message)
        }
    }

    private func notifyFailed(_ message: String) {
        callbackQueue.async { [weak self] in
            guard let self, !self.isCancelled() else { return }
            self.onFailed?(message)
        }
    }

    private func performConnect(host: String, port: UInt16, roomCode: String, guestName: String) {
        let socket: PartyTCPSocket
        do {
            socket = try PartyTCPSocket.connect(host: host, port: port, timeoutSeconds: handshakeTimeout)
        } catch PartyNetworkError.nonLocalAddressRejected {
            notifyFailed("Only local Wi-Fi addresses are allowed.")
            return
        } catch {
            notifyFailed("Could not reach \(host):\(port). Check Wi-Fi and port.")
            return
        }

        lock.lock()
        if cancelled {
            lock.unlock()
            socket.close()
            return
        }
        connectingSocket = socket
        lock.unlock()

        var handedOff = false
        defer {
            lock.lock()
            if connectingSocket === socket { connectingSocket = nil }
            lock.unlock()
            if !handedOff { socket.close() }
        }

        do {
            let handshake = try PartyGuestHandshake(roomCode: roomCode, guestName: guestName, iterations: pbkdf2Iterations)
            let deadline = PartySocketRuntime.monotonicNow() + handshakeTimeout

            // 1. Send ClientHello
            let clientHello = try handshake.start()
            try socket.writeFramedMessage(try clientHello.encode(), deadline: deadline)

            // 2. Receive ServerHello -> derive keys & send ClientAuth
            let serverHelloData = try socket.readFramedMessage(maxSize: PartyHandshakeMessage.maxEncodedSize, deadline: deadline)
            let serverHelloMsg = try PartyHandshakeMessage.decode(serverHelloData)
            let (clientAuth, hostName) = try handshake.handleServerHello(serverHelloMsg)
            try socket.writeFramedMessage(try clientAuth.encode(), deadline: deadline)

            notifyStatus("Waiting for \(hostName) to approve…")

            // 3. Receive ServerAuth (wait for host to approve) and verify in constant time!
            let approvalDeadline = PartySocketRuntime.monotonicNow() + approvalWaitTimeout
            let serverAuthData = try socket.readFramedMessage(maxSize: PartyHandshakeMessage.maxEncodedSize, deadline: approvalDeadline)
            let serverAuthMsg = try PartyHandshakeMessage.decode(serverAuthData)
            let cipher = try handshake.handleServerAuth(serverAuthMsg)

            guard !isCancelled() else { return }
            let stream = PartyStream(socket: socket, cipher: cipher, callbackQueue: callbackQueue)
            handedOff = true
            let sessionID = Foundation.UUID()
            callbackQueue.async { [weak self] in
                guard let self, !self.isCancelled() else { stream.close(); return }
                self.onConnected?(sessionID, hostName, stream)
            }
        } catch PartyHandshakeError.deniedByHost(let reason) {
            notifyFailed(reason)
        } catch PartyHandshakeError.serverAuthenticationFailed {
            notifyFailed("Host authentication failed. Connection aborted for your safety.")
        } catch PartyNetworkError.timeout {
            notifyFailed("Timed out waiting for the host.")
        } catch {
            notifyFailed("Could not authenticate with the party host.")
        }
    }
}
