import Foundation
import CryptoKit
import Darwin

// MARK: - Shell helpers

struct CmdResult {
    var status: Int32
    var out: String
    var err: String
    var ok: Bool { status == 0 }
}

enum Shell {
    static func run(_ path: String, _ args: [String], timeout: TimeInterval = 25) async -> CmdResult {
        await withCheckedContinuation { (cont: CheckedContinuation<CmdResult, Never>) in
            DispatchQueue.global(qos: .userInitiated).async {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: path)
                p.arguments = args
                let outPipe = Pipe()
                let errPipe = Pipe()
                p.standardOutput = outPipe
                p.standardError = errPipe
                do { try p.run() } catch {
                    cont.resume(returning: CmdResult(status: -1, out: "", err: error.localizedDescription))
                    return
                }
                let box = DataBox()
                let group = DispatchGroup()
                group.enter()
                DispatchQueue.global(qos: .utility).async {
                    box.setOut(outPipe.fileHandleForReading.readDataToEndOfFile())
                    group.leave()
                }
                group.enter()
                DispatchQueue.global(qos: .utility).async {
                    box.setErr(errPipe.fileHandleForReading.readDataToEndOfFile())
                    group.leave()
                }
                let watchdog = DispatchWorkItem {
                    if p.isRunning { p.terminate() }
                }
                DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeout, execute: watchdog)
                p.waitUntilExit()
                watchdog.cancel()
                group.wait()
                let out = String(decoding: box.out(), as: UTF8.self)
                let err = String(decoding: box.err(), as: UTF8.self)
                cont.resume(returning: CmdResult(status: p.terminationStatus, out: out, err: err))
            }
        }
    }

    static func runAdmin(_ command: String, timeout: TimeInterval = 120) async -> CmdResult {
        let escaped = command
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let script = "do shell script \"\(escaped)\" with administrator privileges"
        return await run("/usr/bin/osascript", ["-e", script], timeout: timeout)
    }

    static func which(_ binary: String) -> String? {
        let candidates = ["/usr/bin/\(binary)", "/usr/sbin/\(binary)", "/sbin/\(binary)", "/bin/\(binary)", "/opt/homebrew/bin/\(binary)"]
        for c in candidates where FileManager.default.isExecutableFile(atPath: c) { return c }
        return nil
    }
}

private final class DataBox: @unchecked Sendable {
    private let lock = NSLock()
    private var outData = Data()
    private var errData = Data()
    func setOut(_ d: Data) { lock.lock(); outData = d; lock.unlock() }
    func setErr(_ d: Data) { lock.lock(); errData = d; lock.unlock() }
    func out() -> Data { lock.lock(); defer { lock.unlock() }; return outData }
    func err() -> Data { lock.lock(); defer { lock.unlock() }; return errData }
}

// MARK: - Low level network probes

enum NetProbe {
    static func resolveIPv4(_ host: String) -> [String] {
        let trimmed = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        var hints = addrinfo()
        hints.ai_family = AF_INET
        hints.ai_socktype = SOCK_STREAM
        var res: UnsafeMutablePointer<addrinfo>?
        let status = getaddrinfo(trimmed, nil, &hints, &res)
        guard status == 0, let first = res else { return [] }
        defer { freeaddrinfo(first) }
        var ips: [String] = []
        var cur: UnsafeMutablePointer<addrinfo>? = first
        while let info = cur {
            if let sa = info.pointee.ai_addr {
                var addr = sa.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee }
                var buf = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
                if inet_ntop(AF_INET, &addr.sin_addr, &buf, socklen_t(INET_ADDRSTRLEN)) != nil {
                    let ip = String(cString: buf)
                    if !ips.contains(ip) { ips.append(ip) }
                }
            }
            cur = info.pointee.ai_next
        }
        return ips
    }

    static func isSuspiciousDNSIP(_ ip: String) -> Bool {
        if ip == "0.0.0.0" || ip == "127.0.0.1" || ip.hasPrefix("10.") { return true }
        if ip.hasPrefix("192.168.") { return true }
        if ip.hasPrefix("172.") {
            let parts = ip.split(separator: ".")
            if parts.count > 1, let second = Int(parts[1]), (16...31).contains(second) { return true }
        }
        return false
    }

    /// Non-blocking TCP connect to an IPv4 address. Returns latency on success.
    static func tcpConnect(ip: String, port: UInt16, timeout: TimeInterval = 3.0) -> (ok: Bool, ms: Double, detail: String) {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { return (false, 0, "socket error") }
        defer { close(fd) }
        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = port.bigEndian
        guard inet_pton(AF_INET, ip, &addr.sin_addr) == 1 else { return (false, 0, "bad address") }
        let flags = fcntl(fd, F_GETFL, 0)
        _ = fcntl(fd, F_SETFL, flags | O_NONBLOCK)
        var one: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
        let start = DispatchTime.now().uptimeNanoseconds
        let rc = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        if rc == 0 {
            let ms = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000.0
            return (true, ms, "connected")
        }
        if errno != EINPROGRESS {
            let code = errno
            return (false, 0, String(cString: strerror(code)))
        }
        var pfd = pollfd(fd: fd, events: Int16(POLLOUT), revents: 0)
        let pr = poll(&pfd, 1, Int32(timeout * 1000))
        let elapsed = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000.0
        if pr <= 0 {
            return (false, elapsed, "timeout")
        }
        var soErr: Int32 = 0
        var len = socklen_t(MemoryLayout<Int32>.size)
        getsockopt(fd, SOL_SOCKET, SO_ERROR, &soErr, &len)
        if soErr == 0 {
            return (true, elapsed, "connected")
        }
        let desc: String
        switch soErr {
        case ECONNREFUSED: desc = "refused"
        case ETIMEDOUT: desc = "timeout"
        case EHOSTUNREACH, ENETUNREACH: desc = "unreachable"
        case ECONNRESET: desc = "reset"
        default: desc = String(cString: strerror(soErr))
        }
        return (false, elapsed, desc)
    }

    /// Send a UDP datagram and wait for a response. Returns response bytes and RTT.
    static func udpExchange(ip: String, port: UInt16, payload: Data, timeout: TimeInterval = 2.5) -> (data: Data?, ms: Double?, error: String?) {
        let fd = socket(AF_INET, SOCK_DGRAM, 0)
        guard fd >= 0 else { return (nil, nil, "socket error") }
        defer { close(fd) }
        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = port.bigEndian
        guard inet_pton(AF_INET, ip, &addr.sin_addr) == 1 else { return (nil, nil, "bad address") }
        var tv = timeval(tv_sec: Int(timeout), tv_usec: Int32((timeout - floor(timeout)) * 1_000_000))
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        let start = DispatchTime.now().uptimeNanoseconds
        let sent = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sendto(fd, Array(payload), payload.count, 0, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        guard sent >= 0 else { return (nil, nil, String(cString: strerror(errno))) }
        var buf = [UInt8](repeating: 0, count: 2048)
        var from = sockaddr_in()
        var fromLen = socklen_t(MemoryLayout<sockaddr_in>.size)
        let n = withUnsafeMutablePointer(to: &from) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { recvfrom(fd, &buf, 2048, 0, $0, &fromLen) }
        }
        let ms = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000.0
        if n > 0 {
            return (Data(buf[0..<n]), ms, nil)
        }
        let code = errno
        switch code {
        case EAGAIN, EWOULDBLOCK: return (nil, nil, "timeout")
        case ECONNREFUSED: return (nil, nil, "port unreachable")
        default: return (nil, nil, String(cString: strerror(code)))
        }
    }

    static func isPortClosedError(_ error: String?) -> Bool {
        guard let error else { return false }
        return error.contains("refused") || error.contains("unreachable")
    }
}

// MARK: - DNS packet client

struct DNSAnswer {
    var ok: Bool
    var rcode: Int
    var ips: [String]
    var latencyMs: Double?
    var error: String
}

enum DNSClient {
    static func buildQuery(id: UInt16, domain: String) -> Data {
        var data = Data()
        func put16(_ v: UInt16) { data.append(UInt8(v >> 8)); data.append(UInt8(v & 0xff)) }
        put16(id)
        put16(0x0100) // standard query, recursion desired
        put16(1); put16(0); put16(0); put16(0)
        for label in domain.split(separator: ".") {
            let bytes = Array(label.utf8)
            data.append(UInt8(min(bytes.count, 63)))
            data.append(contentsOf: bytes.prefix(63))
        }
        data.append(0)
        put16(1) // A
        put16(1) // IN
        return data
    }

    private static func u16(_ data: Data, _ off: Int) -> Int {
        guard off + 1 < data.count else { return 0 }
        return Int(data[off]) << 8 | Int(data[off + 1])
    }

    private static func skipName(_ data: [UInt8], _ start: Int) -> Int {
        var off = start
        var guardCount = 0
        while off < data.count && guardCount < 128 {
            let len = Int(data[off])
            if len == 0 { return off + 1 }
            if len & 0xC0 == 0xC0 { return off + 2 }
            off += len + 1
            guardCount += 1
        }
        return off
    }

    static func parse(_ data: Data) -> (rcode: Int, ips: [String]) {
        let bytes = [UInt8](data)
        guard bytes.count >= 12 else { return (-1, []) }
        let rcode = Int(bytes[3] & 0x0F)
        let qdCount = u16(data, 4)
        let anCount = u16(data, 6)
        var off = 12
        for _ in 0..<qdCount {
            off = skipName(bytes, off)
            off += 4
        }
        var ips: [String] = []
        for _ in 0..<anCount {
            guard off < bytes.count else { break }
            off = skipName(bytes, off)
            guard off + 10 <= bytes.count else { break }
            let type = u16(data, off)
            let rdLen = u16(data, off + 8)
            off += 10
            guard off + rdLen <= bytes.count else { break }
            if type == 1 && rdLen == 4 {
                let ip = "\(bytes[off]).\(bytes[off+1]).\(bytes[off+2]).\(bytes[off+3])"
                ips.append(ip)
            } else if type == 5 {
                // CNAME: follow is not needed, answers below usually include A records
            }
            off += rdLen
        }
        return (rcode, ips)
    }

    static func query(server: String, domain: String, timeout: TimeInterval = 2.5) async -> DNSAnswer {
        let payload = buildQuery(id: UInt16.random(in: 1...65000), domain: domain)
        let res = NetProbe.udpExchange(ip: server, port: 53, payload: payload, timeout: timeout)
        guard let data = res.data else {
            return DNSAnswer(ok: false, rcode: -1, ips: [], latencyMs: res.ms, error: res.error ?? "no response")
        }
        // Match transaction id
        if data.count >= 2 {
            let expected = payload[0...1]
            let got = data[0...1]
            if expected != got {
                return DNSAnswer(ok: false, rcode: -1, ips: [], latencyMs: res.ms, error: "mismatched reply")
            }
        }
        let parsed = parse(data)
        if parsed.rcode == 0 {
            return DNSAnswer(ok: true, rcode: 0, ips: parsed.ips, latencyMs: res.ms, error: "")
        } else if parsed.rcode == 3 {
            return DNSAnswer(ok: false, rcode: 3, ips: [], latencyMs: res.ms, error: "NXDOMAIN")
        }
        return DNSAnswer(ok: false, rcode: parsed.rcode, ips: parsed.ips, latencyMs: res.ms, error: "DNS error \(parsed.rcode)")
    }
}

// MARK: - WireGuard handshake probe (tests real WireGuard UDP reachability)

struct BLAKE2s {
    private static let iv: [UInt32] = [0x6A09E667, 0xBB67AE85, 0x3C6EF372, 0xA54FF53A, 0x510E527F, 0x9B05688C, 0x1F83D9AB, 0x5BE0CD19]
    private static let sigma: [[Int]] = [
        [0,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15],
        [14,10,4,8,9,15,13,6,1,12,0,2,11,7,5,3],
        [11,8,12,0,5,2,15,13,10,14,3,6,7,1,9,4],
        [7,9,3,1,13,12,11,14,2,6,5,10,4,0,15,8],
        [9,0,5,7,2,4,10,15,14,1,11,12,6,8,3,13],
        [2,12,6,10,0,11,8,3,4,13,7,5,15,14,1,9],
        [12,5,1,15,14,13,4,10,0,7,6,3,9,2,8,11],
        [13,11,7,14,12,1,3,9,5,0,15,4,8,6,2,10],
        [6,15,14,9,11,3,0,8,12,2,13,7,1,4,10,5],
        [10,2,8,4,7,6,1,5,15,11,9,14,3,12,13,0]
    ]

    private static func rotr(_ x: UInt32, _ n: UInt32) -> UInt32 { (x >> n) | (x << (32 - n)) }

    private static func compress(_ h: inout [UInt32], _ block: [UInt8], _ t: UInt64, _ last: Bool) {
        var m = [UInt32](repeating: 0, count: 16)
        for i in 0..<16 {
            m[i] = UInt32(block[i*4]) | (UInt32(block[i*4+1]) << 8) | (UInt32(block[i*4+2]) << 16) | (UInt32(block[i*4+3]) << 24)
        }
        var v = h + iv
        v[12] ^= UInt32(truncatingIfNeeded: t)
        v[13] ^= UInt32(truncatingIfNeeded: t >> 32)
        if last { v[14] = ~v[14] }
        func g(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ x: UInt32, _ y: UInt32) {
            v[a] = v[a] &+ v[b] &+ x
            v[d] = rotr(v[d] ^ v[a], 16)
            v[c] = v[c] &+ v[d]
            v[b] = rotr(v[b] ^ v[c], 12)
            v[a] = v[a] &+ v[b] &+ y
            v[d] = rotr(v[d] ^ v[a], 8)
            v[c] = v[c] &+ v[d]
            v[b] = rotr(v[b] ^ v[c], 7)
        }
        for r in 0..<10 {
            let s = sigma[r]
            g(0,4,8,12,m[s[0]],m[s[1]]); g(1,5,9,13,m[s[2]],m[s[3]]); g(2,6,10,14,m[s[4]],m[s[5]]); g(3,7,11,15,m[s[6]],m[s[7]])
            g(0,5,10,15,m[s[8]],m[s[9]]); g(1,6,11,12,m[s[10]],m[s[11]]); g(2,7,8,13,m[s[12]],m[s[13]]); g(3,4,9,14,m[s[14]],m[s[15]])
        }
        for i in 0..<8 { h[i] ^= v[i] ^ v[i+8] }
    }

    static func hash(_ data: Data, outLen: Int = 32) -> Data {
        var h = iv
        h[0] ^= 0x01010000 ^ UInt32(outLen)
        let bytes = [UInt8](data)
        var t: UInt64 = 0
        var offset = 0
        if bytes.isEmpty {
            compress(&h, [UInt8](repeating: 0, count: 64), 0, true)
        } else {
            while bytes.count - offset > 64 {
                t += 64
                compress(&h, Array(bytes[offset..<offset+64]), t, false)
                offset += 64
            }
            var last = [UInt8](repeating: 0, count: 64)
            let rem = bytes.count - offset
            for i in 0..<rem { last[i] = bytes[offset+i] }
            t += UInt64(rem)
            compress(&h, last, t, true)
        }
        var out = Data()
        for i in 0..<8 {
            let w = h[i].littleEndian
            withUnsafeBytes(of: w) { out.append(contentsOf: $0) }
        }
        return out.prefix(outLen)
    }

    static func keyed(_ data: Data, key: Data, outLen: Int = 16) -> Data {
        var h = iv
        var keyBlock = [UInt8](repeating: 0, count: 64)
        for (i, b) in key.enumerated() where i < 64 { keyBlock[i] = b }
        h[0] ^= 0x01010000 ^ UInt32(key.count << 8) ^ UInt32(outLen)
        var t: UInt64 = 64
        compress(&h, keyBlock, t, false)
        let bytes = [UInt8](data)
        var offset = 0
        while bytes.count - offset > 64 {
            t += 64
            compress(&h, Array(bytes[offset..<offset+64]), t, false)
            offset += 64
        }
        var last = [UInt8](repeating: 0, count: 64)
        let rem = bytes.count - offset
        for i in 0..<rem { last[i] = bytes[offset+i] }
        t += UInt64(rem)
        compress(&h, last, t, true)
        var out = Data()
        for i in 0..<8 {
            let w = h[i].littleEndian
            withUnsafeBytes(of: w) { out.append(contentsOf: $0) }
        }
        return out.prefix(outLen)
    }
}

enum WireGuardProbe {
    static let warpServerPubKey = "bmXOC+F1FxEMF9dyiK2H5/1SUtzH0JuVo51h2wPfgyo="

    private static func hmac(_ key: Data, _ data: Data) -> Data {
        var k = key
        if k.count > 64 { k = BLAKE2s.hash(k) }
        while k.count < 64 { k.append(0) }
        var inner = Data()
        for i in 0..<64 { inner.append(k[k.startIndex + i] ^ 0x36) }
        inner.append(data)
        let ih = BLAKE2s.hash(inner)
        var outer = Data()
        for i in 0..<64 { outer.append(k[k.startIndex + i] ^ 0x5c) }
        outer.append(ih)
        return BLAKE2s.hash(outer)
    }

    private static func kdf1(_ key: Data, _ input: Data) -> Data {
        hmac(hmac(key, input), Data([0x01]))
    }

    private static func dh(_ priv: Curve25519.KeyAgreement.PrivateKey, _ pub: Data) -> Data {
        guard let pk = try? Curve25519.KeyAgreement.PublicKey(rawRepresentation: pub),
              let ss = try? priv.sharedSecretFromKeyAgreement(with: pk) else { return Data(count: 32) }
        return ss.withUnsafeBytes { Data($0) }
    }

    static func buildInitiation(serverPubBase64: String) -> Data {
        guard let serverPub = Data(base64Encoded: serverPubBase64) else { return Data() }
        let construction = Data("Noise_IKpsk2_25519_ChaChaPoly_BLAKE2s".utf8)
        let identifier = Data("WireGuard v1 zx2c4 Jason@zx2c4.com".utf8)
        var ck = BLAKE2s.hash(construction)
        var h = BLAKE2s.hash(ck + identifier)
        h = BLAKE2s.hash(h + serverPub)
        let ePriv = Curve25519.KeyAgreement.PrivateKey()
        let ePub = ePriv.publicKey.rawRepresentation
        let sPriv = Curve25519.KeyAgreement.PrivateKey()
        let sPub = sPriv.publicKey.rawRepresentation
        h = BLAKE2s.hash(h + ePub)
        ck = kdf1(ck, dh(ePriv, serverPub))
        guard let nonce = try? ChaChaPoly.Nonce(data: Data(count: 12)) else { return Data() }
        guard let box1 = try? ChaChaPoly.seal(sPub, using: SymmetricKey(data: ck), nonce: nonce, authenticating: h) else { return Data() }
        let encStatic = box1.ciphertext + box1.tag
        h = BLAKE2s.hash(h + encStatic)
        ck = kdf1(ck, dh(sPriv, serverPub))
        let now = Date().timeIntervalSince1970
        let secs = UInt64(now) + 0x400000000000000a
        let nanos = UInt32((now - floor(now)) * 1_000_000_000)
        var ts = Data()
        withUnsafeBytes(of: secs.bigEndian) { ts.append(contentsOf: $0) }
        withUnsafeBytes(of: nanos.bigEndian) { ts.append(contentsOf: $0) }
        guard let box2 = try? ChaChaPoly.seal(ts, using: SymmetricKey(data: ck), nonce: nonce, authenticating: h) else { return Data() }
        let encTs = box2.ciphertext + box2.tag
        let senderIndex = UInt32.random(in: 1...UInt32.max).littleEndian
        var msg = Data([1, 0, 0, 0])
        withUnsafeBytes(of: senderIndex) { msg.append(contentsOf: $0) }
        msg.append(ePub)
        msg.append(encStatic)
        msg.append(encTs)
        let mac1Key = BLAKE2s.hash(Data("mac1----".utf8) + serverPub)
        let mac1 = BLAKE2s.keyed(msg, key: mac1Key, outLen: 16)
        msg.append(mac1)
        msg.append(Data(count: 16))
        return msg
    }

    /// Sends a real WireGuard handshake initiation to a WARP endpoint and waits for a handshake response.
    static func probe(ip: String, port: UInt16, timeout: TimeInterval = 2.2) -> (ok: Bool, ms: Double?, detail: String) {
        handshake(ip: ip, port: port, serverPubBase64: warpServerPubKey, timeout: timeout)
    }

    /// Sends a real WireGuard handshake initiation to any WireGuard server public key.
    static func handshake(ip: String, port: UInt16, serverPubBase64: String, timeout: TimeInterval = 2.2) -> (ok: Bool, ms: Double?, detail: String) {
        guard serverPubBase64.count >= 40 else { return (false, nil, "missing server public key") }
        let packet = buildInitiation(serverPubBase64: serverPubBase64)
        let res = NetProbe.udpExchange(ip: ip, port: port, payload: packet, timeout: timeout)
        guard let data = res.data else {
            return (false, res.ms, res.error ?? "no response")
        }
        if data.count >= 60 && data[data.startIndex] == 2 {
            return (true, res.ms, "handshake response")
        }
        return (false, res.ms, "unexpected reply")
    }
}

// MARK: - HTTP/TLS probe

struct TLSHTTPResult {
    var reachable: Bool
    var httpStatus: Int?
    var latencyMs: Double?
    var errorCode: Int?
    var errorText: String
}

enum HTTPProbe {
    static let session: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 5.5
        cfg.timeoutIntervalForResource = 8
        cfg.waitsForConnectivity = false
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        cfg.httpCookieStorage = nil
        cfg.urlCache = nil
        return URLSession(configuration: cfg)
    }()

    static func head(urlString: String, timeout: TimeInterval = 6) async -> TLSHTTPResult {
        guard let url = URL(string: urlString) else {
            return TLSHTTPResult(reachable: false, httpStatus: nil, latencyMs: nil, errorCode: nil, errorText: "bad url")
        }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        req.httpMethod = "GET"
        req.setValue("bytes=0-2047", forHTTPHeaderField: "Range")
        req.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.4 Safari/605.1.15", forHTTPHeaderField: "User-Agent")
        req.setValue("text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8", forHTTPHeaderField: "Accept")
        req.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        let start = DispatchTime.now().uptimeNanoseconds
        do {
            let (_, response) = try await session.data(for: req)
            let ms = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000.0
            let status = (response as? HTTPURLResponse)?.statusCode
            return TLSHTTPResult(reachable: true, httpStatus: status, latencyMs: ms, errorCode: nil, errorText: "")
        } catch {
            let ms = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000.0
            let ns = error as NSError
            if ns.domain == NSURLErrorDomain && ns.code == NSURLErrorCancelled {
                return TLSHTTPResult(reachable: false, httpStatus: nil, latencyMs: ms, errorCode: ns.code, errorText: "cancelled")
            }
            return TLSHTTPResult(reachable: false, httpStatus: nil, latencyMs: ms, errorCode: ns.code, errorText: ns.localizedDescription)
        }
    }

    static func getJSON(_ urlString: String, timeout: TimeInterval = 6) async -> Data? {
        guard let url = URL(string: urlString) else { return nil }
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = timeout
        cfg.timeoutIntervalForResource = max(timeout, 10)
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        cfg.urlCache = nil
        cfg.httpCookieStorage = nil
        let localSession = URLSession(configuration: cfg)
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.4 Safari/605.1.15", forHTTPHeaderField: "User-Agent")
        do {
            let (data, resp) = try await localSession.data(for: req)
            guard let http = resp as? HTTPURLResponse, (200..<400).contains(http.statusCode) else { return nil }
            return data
        } catch { return nil }
    }
}

// MARK: - Formatting helpers

func formatBytes(_ bytes: Double) -> String {
    let b = abs(bytes)
    if b < 1024 { return String(format: "%.0f B", bytes) }
    if b < 1024 * 1024 { return String(format: "%.1f KB", bytes / 1024) }
    if b < 1024 * 1024 * 1024 { return String(format: "%.2f MB", bytes / (1024 * 1024)) }
    return String(format: "%.2f GB", bytes / (1024 * 1024 * 1024))
}

func formatRate(_ bytesPerSec: Double) -> String {
    formatBytes(max(0, bytesPerSec)) + "/s"
}

func formatMs(_ ms: Double?) -> String {
    latencyLabel(ms)
}
