import CommonCrypto
import CryptoKit
import Foundation
import Security

/// The crypto the RFB security types need.
enum RFBCrypto {
    /// Classic VNC authentication: the 16-byte challenge encrypted with DES, keyed by the password with each
    /// byte's bits reversed (a quirk of the original implementation).
    static func vncResponse(challenge: [UInt8], password: String) -> [UInt8] {
        var key = [UInt8](repeating: 0, count: 8)
        for (i, b) in Array(password.utf8.prefix(8)).enumerated() { key[i] = reverseBits(b) }
        return crypt(algorithm: CCAlgorithm(kCCAlgorithmDES), key: key, input: challenge) ?? []
    }

    static func reverseBits(_ b: UInt8) -> UInt8 {
        var v = b, r: UInt8 = 0
        for _ in 0..<8 {
            r = (r << 1) | (v & 1)
            v >>= 1
        }
        return r
    }

    static func aes128ECB(key: [UInt8], input: [UInt8]) -> [UInt8]? {
        crypt(algorithm: CCAlgorithm(kCCAlgorithmAES128), key: key, input: input)
    }

    private static func crypt(algorithm: CCAlgorithm, key: [UInt8], input: [UInt8]) -> [UInt8]? {
        var out = [UInt8](repeating: 0, count: input.count + 16)
        var moved = 0
        let status = CCCrypt(CCOperation(kCCEncrypt), algorithm, CCOptions(kCCOptionECBMode), key, key.count, nil,
                             input, input.count, &out, out.count, &moved)
        guard status == kCCSuccess else { return nil }
        return Array(out.prefix(moved))
    }

    static func md5(_ bytes: [UInt8]) -> [UInt8] { Array(Insecure.MD5.hash(data: Data(bytes))) }

    static func random(_ n: Int) -> [UInt8] {
        var out = [UInt8](repeating: 0, count: n)
        _ = SecRandomCopyBytes(kSecRandomDefault, n, &out)
        return out
    }

    /// Apple Remote Desktop sign-in (security type 30): Diffie-Hellman with the server's prime and generator,
    /// then the user name and password (64 bytes each, padded with random bytes) encrypted with AES-128-ECB
    /// under MD5 of the shared secret. Returns the ciphertext and the client's public key.
    static func ardResponse(generator: [UInt8], prime: [UInt8], serverPublicKey: [UInt8], username: String, password: String,
                            privateKey: [UInt8]? = nil, padding: [UInt8]? = nil) -> (cipher: [UInt8], publicKey: [UInt8])? {
        let keyLength = prime.count
        guard keyLength > 0, serverPublicKey.count == keyLength else { return nil }
        let priv = privateKey ?? random(keyLength)
        guard let pub = BigNumber.modPow(base: generator, exponent: priv, modulus: prime),
              let shared = BigNumber.modPow(base: serverPublicKey, exponent: priv, modulus: prime) else { return nil }
        let key = md5(BigNumber.fixed(shared, length: keyLength))
        var creds = padding ?? random(128)
        let user = Array(username.utf8.prefix(63)), pass = Array(password.utf8.prefix(63))
        for (i, b) in user.enumerated() { creds[i] = b }
        creds[user.count] = 0
        for (i, b) in pass.enumerated() { creds[64 + i] = b }
        creds[64 + pass.count] = 0
        guard let cipher = aes128ECB(key: key, input: creds) else { return nil }
        return (Array(cipher.prefix(128)), BigNumber.fixed(pub, length: keyLength))
    }
}

/// Unsigned big integers as big-endian bytes, with just modular exponentiation (Montgomery multiplication).
enum BigNumber {
    static func fixed(_ bytes: [UInt8], length: Int) -> [UInt8] {
        let trimmed = Array(bytes.drop(while: { $0 == 0 }))
        if trimmed.count >= length { return Array(trimmed.suffix(length)) }
        return [UInt8](repeating: 0, count: length - trimmed.count) + trimmed
    }

    static func limbs(_ bytes: [UInt8], count k: Int) -> [UInt32] {
        var out = [UInt32](repeating: 0, count: k)
        for (i, b) in bytes.reversed().enumerated() where i / 4 < k {
            out[i / 4] |= UInt32(b) << (8 * UInt32(i % 4))
        }
        return out
    }

    static func bytes(_ limbs: [UInt32]) -> [UInt8] {
        var out: [UInt8] = []
        for limb in limbs.reversed() {
            out += [UInt8(limb >> 24), UInt8((limb >> 16) & 0xFF), UInt8((limb >> 8) & 0xFF), UInt8(limb & 0xFF)]
        }
        return Array(out.drop(while: { $0 == 0 }))
    }

    static func compare(_ a: [UInt32], _ b: [UInt32]) -> Int {
        let n = max(a.count, b.count)
        for i in stride(from: n - 1, through: 0, by: -1) {
            let x = i < a.count ? a[i] : 0, y = i < b.count ? b[i] : 0
            if x != y { return x < y ? -1 : 1 }
        }
        return 0
    }

    /// a -= b (a >= b), in place.
    static func subtract(_ a: inout [UInt32], _ b: [UInt32]) {
        var borrow: Int64 = 0
        for i in 0..<a.count {
            var d = Int64(a[i]) - Int64(i < b.count ? b[i] : 0) - borrow
            borrow = 0
            if d < 0 {
                d += 1 << 32
                borrow = 1
            }
            a[i] = UInt32(d)
        }
    }

    static func modPow(base: [UInt8], exponent: [UInt8], modulus: [UInt8]) -> [UInt8]? {
        let mod = Array(modulus.drop(while: { $0 == 0 }))
        guard let last = mod.last, last & 1 == 1 else { return nil } // Montgomery needs an odd modulus
        let k = (mod.count + 3) / 4
        let n = limbs(mod, count: k)

        // -n^-1 mod 2^32
        var inv: UInt32 = 1
        for _ in 0..<5 { inv = inv &* (2 &- n[0] &* inv) }
        let n0inv = 0 &- inv

        func monMul(_ a: [UInt32], _ b: [UInt32]) -> [UInt32] {
            var t = [UInt32](repeating: 0, count: k + 2)
            for i in 0..<k {
                var c: UInt64 = 0
                let bi = UInt64(b[i])
                for j in 0..<k {
                    let s = UInt64(t[j]) + UInt64(a[j]) * bi + c
                    t[j] = UInt32(truncatingIfNeeded: s)
                    c = s >> 32
                }
                var s = UInt64(t[k]) + c
                t[k] = UInt32(truncatingIfNeeded: s)
                t[k + 1] = UInt32(s >> 32)
                let m = UInt64(t[0] &* n0inv)
                s = UInt64(t[0]) + m * UInt64(n[0])
                c = s >> 32
                for j in 1..<k {
                    s = UInt64(t[j]) + m * UInt64(n[j]) + c
                    t[j - 1] = UInt32(truncatingIfNeeded: s)
                    c = s >> 32
                }
                s = UInt64(t[k]) + c
                t[k - 1] = UInt32(truncatingIfNeeded: s)
                t[k] = t[k + 1] &+ UInt32(s >> 32)
                t[k + 1] = 0
            }
            var r = Array(t[0...k])
            if compare(r, n) >= 0 { subtract(&r, n) }
            return Array(r[0..<k])
        }

        // R^2 mod n by doubling 1, 2·32·k times.
        var r2 = [UInt32](repeating: 0, count: k + 1)
        r2[0] = 1
        for _ in 0..<(64 * k) {
            var carry: UInt32 = 0
            for i in 0..<(k + 1) {
                let v = r2[i]
                r2[i] = (v << 1) | carry
                carry = v >> 31
            }
            if compare(r2, n) >= 0 { subtract(&r2, n) }
        }
        let rr = Array(r2[0..<k])

        // Reduce the base below n first.
        var b = limbs(Array(base.drop(while: { $0 == 0 })), count: max(k, (base.count + 3) / 4))
        if b.count > k {
            // Rare for DH (values are < p); reduce by repeated subtraction of shifted n is overkill here.
            var reduced = Array(b[0..<k])
            while compare(reduced, n) >= 0 { subtract(&reduced, n) }
            b = reduced
        }
        while compare(b, n) >= 0 { subtract(&b, n) }

        let one = [UInt32](repeating: 0, count: k).enumerated().map { $0.offset == 0 ? UInt32(1) : 0 }
        var result = monMul(one, rr) // 1 in Montgomery form
        let bm = monMul(b, rr)
        for byte in exponent {
            for bit in stride(from: 7, through: 0, by: -1) {
                result = monMul(result, result)
                if (byte >> UInt8(bit)) & 1 == 1 { result = monMul(result, bm) }
            }
        }
        result = monMul(result, one)
        return bytes(result)
    }
}
