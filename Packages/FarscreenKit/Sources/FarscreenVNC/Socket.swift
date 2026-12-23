import Darwin
import FarscreenCore
import Foundation

/// A blocking TCP socket with a read buffer, for one session's reader thread. Writes may come from any thread.
final class BufferedSocket: @unchecked Sendable {
    private let fd: Int32
    private var buffer: UnsafeMutableRawPointer
    private let capacity = 512 * 1024
    private var start = 0
    private var end = 0
    private let writeLock = NSLock()
    private let closeLock = NSLock()
    private var isClosed = false
    /// Bytes read so far (for measuring throughput).
    private(set) var bytesRead = 0

    private init(fd: Int32) {
        self.fd = fd
        buffer = UnsafeMutableRawPointer.allocate(byteCount: capacity, alignment: 16)
    }

    deinit {
        close()
        buffer.deallocate()
    }

    /// Connects with a timeout, trying every address the name resolves to.
    static func connect(host: String, port: Int, timeout: TimeInterval) throws(SessionError) -> BufferedSocket {
        var hints = addrinfo()
        hints.ai_family = AF_UNSPEC
        hints.ai_socktype = SOCK_STREAM
        hints.ai_protocol = IPPROTO_TCP
        hints.ai_flags = AI_ADDRCONFIG
        var info: UnsafeMutablePointer<addrinfo>?
        let rc = getaddrinfo(host, String(port), &hints, &info)
        guard rc == 0, let first = info else { throw .hostNotFound }
        defer { freeaddrinfo(info) }

        var lastError = SessionError.hostNotFound
        var cursor: UnsafeMutablePointer<addrinfo>? = first
        while let ai = cursor {
            cursor = ai.pointee.ai_next
            let fd = socket(ai.pointee.ai_family, ai.pointee.ai_socktype, ai.pointee.ai_protocol)
            guard fd >= 0 else { continue }
            var one: Int32 = 1
            setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
            let flags = fcntl(fd, F_GETFL)
            _ = fcntl(fd, F_SETFL, flags | O_NONBLOCK)
            let result = Darwin.connect(fd, ai.pointee.ai_addr, ai.pointee.ai_addrlen)
            if result != 0 && errno != EINPROGRESS {
                lastError = Self.error(for: errno)
                Darwin.close(fd)
                continue
            }
            var pfd = pollfd(fd: fd, events: Int16(POLLOUT), revents: 0)
            let ready = poll(&pfd, 1, Int32(timeout * 1000))
            if ready <= 0 {
                lastError = .timedOut
                Darwin.close(fd)
                continue
            }
            var soError: Int32 = 0
            var len = socklen_t(MemoryLayout<Int32>.size)
            getsockopt(fd, SOL_SOCKET, SO_ERROR, &soError, &len)
            if soError != 0 {
                lastError = Self.error(for: soError)
                Darwin.close(fd)
                continue
            }
            _ = fcntl(fd, F_SETFL, flags & ~O_NONBLOCK)
            setsockopt(fd, IPPROTO_TCP, TCP_NODELAY, &one, socklen_t(MemoryLayout<Int32>.size))
            // Notice a dead peer (sleep, Wi-Fi gone) within about 15 seconds.
            setsockopt(fd, SOL_SOCKET, SO_KEEPALIVE, &one, socklen_t(MemoryLayout<Int32>.size))
            var idle: Int32 = 6, interval: Int32 = 3, count: Int32 = 3
            setsockopt(fd, IPPROTO_TCP, TCP_KEEPALIVE, &idle, socklen_t(MemoryLayout<Int32>.size))
            setsockopt(fd, IPPROTO_TCP, TCP_KEEPINTVL, &interval, socklen_t(MemoryLayout<Int32>.size))
            setsockopt(fd, IPPROTO_TCP, TCP_KEEPCNT, &count, socklen_t(MemoryLayout<Int32>.size))
            var rcv: Int32 = 4 * 1024 * 1024
            setsockopt(fd, SOL_SOCKET, SO_RCVBUF, &rcv, socklen_t(MemoryLayout<Int32>.size))
            return BufferedSocket(fd: fd)
        }
        throw lastError
    }

    static func error(for code: Int32) -> SessionError {
        switch code {
        case ECONNREFUSED: .connectionRefused
        case ETIMEDOUT: .timedOut
        case ENETUNREACH, EHOSTUNREACH, ENETDOWN, EHOSTDOWN: .hostNotFound
        case ECONNRESET, EPIPE, ENOTCONN, ECONNABORTED: .networkLost
        default: .networkLost
        }
    }

    /// Shuts the connection down; a blocked read returns at once.
    func close() {
        closeLock.withLock {
            guard !isClosed else { return }
            isClosed = true
            Darwin.shutdown(fd, SHUT_RDWR)
            Darwin.close(fd)
        }
    }

    private func fill(atLeast n: Int) throws(SessionError) {
        if end - start >= n { return }
        if start > 0 {
            let remaining = end - start
            if remaining > 0 { memmove(buffer, buffer + start, remaining) }
            start = 0
            end = remaining
        }
        while end - start < n {
            let got = Darwin.read(fd, buffer + end, capacity - end)
            if got > 0 {
                end += got
                bytesRead += got
            } else if got == 0 {
                throw .serverClosed
            } else if errno == EINTR {
                continue
            } else {
                throw Self.error(for: errno)
            }
        }
    }

    func readU8() throws(SessionError) -> UInt8 {
        try fill(atLeast: 1)
        let v = buffer.load(fromByteOffset: start, as: UInt8.self)
        start += 1
        return v
    }

    func readU16() throws(SessionError) -> UInt16 {
        try fill(atLeast: 2)
        let v = UInt16(buffer.load(fromByteOffset: start, as: UInt8.self)) << 8 | UInt16(buffer.load(fromByteOffset: start + 1, as: UInt8.self))
        start += 2
        return v
    }

    func readU32() throws(SessionError) -> UInt32 {
        try fill(atLeast: 4)
        var v: UInt32 = 0
        for i in 0..<4 { v = v << 8 | UInt32(buffer.load(fromByteOffset: start + i, as: UInt8.self)) }
        start += 4
        return v
    }

    func readS32() throws(SessionError) -> Int32 { Int32(bitPattern: try readU32()) }

    func readBytes(_ n: Int) throws(SessionError) -> [UInt8] {
        guard n > 0 else { return [] }
        var out = [UInt8](repeating: 0, count: n)
        let result: Result<Void, SessionError> = out.withUnsafeMutableBytes { raw in
            do throws(SessionError) {
                try read(into: raw.baseAddress!, count: n)
                return .success(())
            } catch {
                return .failure(error)
            }
        }
        try result.get()
        return out
    }

    /// Reads exactly `count` bytes into `destination`, copying straight from the socket for large reads.
    func read(into destination: UnsafeMutableRawPointer, count: Int) throws(SessionError) {
        var copied = 0
        let buffered = min(end - start, count)
        if buffered > 0 {
            destination.copyMemory(from: buffer + start, byteCount: buffered)
            start += buffered
            copied = buffered
        }
        while copied < count {
            if count - copied < capacity / 2 {
                try fill(atLeast: count - copied)
                let n = count - copied
                (destination + copied).copyMemory(from: buffer + start, byteCount: n)
                start += n
                copied += n
            } else {
                let got = Darwin.read(fd, destination + copied, count - copied)
                if got > 0 {
                    copied += got
                    bytesRead += got
                } else if got == 0 {
                    throw .serverClosed
                } else if errno != EINTR {
                    throw Self.error(for: errno)
                }
            }
        }
    }

    func skip(_ n: Int) throws(SessionError) {
        var left = n
        while left > 0 {
            try fill(atLeast: 1)
            let take = min(left, end - start)
            start += take
            left -= take
        }
    }

    func readString(_ n: Int) throws(SessionError) -> String {
        let bytes = try readBytes(min(n, 1 << 20))
        if n > 1 << 20 { try skip(n - (1 << 20)) }
        return String(decoding: bytes, as: UTF8.self)
    }

    func write(_ bytes: [UInt8]) throws(SessionError) {
        writeLock.lock()
        defer { writeLock.unlock() }
        var sent = 0
        while sent < bytes.count {
            let n = bytes.withUnsafeBytes { Darwin.write(fd, $0.baseAddress! + sent, bytes.count - sent) }
            if n > 0 {
                sent += n
            } else if n < 0 && errno == EINTR {
                continue
            } else {
                throw Self.error(for: errno)
            }
        }
    }
}

/// Building big-endian messages.
struct MessageWriter {
    var bytes: [UInt8] = []

    mutating func u8(_ v: UInt8) { bytes.append(v) }
    mutating func u16(_ v: UInt16) { bytes += [UInt8(v >> 8), UInt8(v & 0xFF)] }
    mutating func u32(_ v: UInt32) { bytes += [UInt8(v >> 24), UInt8((v >> 16) & 0xFF), UInt8((v >> 8) & 0xFF), UInt8(v & 0xFF)] }
    mutating func s32(_ v: Int32) { u32(UInt32(bitPattern: v)) }
    mutating func pad(_ n: Int) { bytes += [UInt8](repeating: 0, count: n) }
    mutating func append(_ data: [UInt8]) { bytes += data }
}
