@testable import FarscreenVNC
import Foundation
import Testing

func hexBytes(_ s: String) -> [UInt8] {
    var hex = s.hasPrefix("0x") ? String(s.dropFirst(2)) : s
    if hex.count % 2 == 1 { hex = "0" + hex }
    var out: [UInt8] = []
    var i = hex.startIndex
    while i < hex.endIndex {
        let j = hex.index(i, offsetBy: 2)
        out.append(UInt8(hex[i..<j], radix: 16)!)
        i = j
    }
    return out
}

struct CryptoTests {
    /// Vector made with `openssl enc -des-ecb` and the bit-reversed key for "password".
    @Test func vncDESResponse() {
        let response = RFBCrypto.vncResponse(challenge: Array("0123456789abcdef".utf8), password: "password")
        #expect(response == hexBytes("5645abeb5f1e6475e8feb11beb66ea19"))
    }

    @Test func passwordsLongerThanEightCharactersUseTheFirstEight() {
        let c = Array("0123456789abcdef".utf8)
        #expect(RFBCrypto.vncResponse(challenge: c, password: "password-and-more") == RFBCrypto.vncResponse(challenge: c, password: "password"))
    }

    @Test func reverseBits() {
        #expect(RFBCrypto.reverseBits(0b0000_0001) == 0b1000_0000)
        #expect(RFBCrypto.reverseBits(0x70) == 0x0E)
    }

    /// Vectors computed with Python's pow().
    @Test func modPowSmall() {
        let r = BigNumber.modPow(base: [2], exponent: hexBytes("651327269e0d37f2a74de452e6b438"), modulus: hexBytes("7fffffffffffffffffffffffffffffff"))
        #expect(r == hexBytes("0800"))
    }

    @Test func modPow1024() {
        let p = hexBytes("FFFFFFFFFFFFFFFFC90FDAA22168C234C4C6628B80DC1CD129024E088A67CC74020BBEA63B139B22514A08798E3404DDEF9519B3CD3A431B302B0A6DF25F14374FE1356D6D51C245E485B576625E7EC6F44C42E9A637ED6B0BFF5CB6F406B7EDEE386BFB5A899FA5AE9F24117C4B1FE649286651ECE65381FFFFFFFFFFFFFFFF")
        let y = hexBytes("ff29d0da9953f48f1a09f76b5a170b33839263059f28c105d1fb17c2390c192cfd3ac94af0f21ddb66cad4a268d116ece1738f7d93d9c172411e20b8f6b0d549b6f03675a1600a35a099950d836f675cc81e74ef5e8e25d940ed904759531985d5d9dc9f81818e811892f902bd23f0824128b2f330c5c7fd0a6a3a450")
        let b = hexBytes("901012f037b64ce4228c38fb2918f135d25f557203301850c5a38fd547923a736994e3bf911a61dbe22e44158bae97ba94d0eda82f8f6d05584ef8aa38922766581e27a1c08a6a63ec24ede6a46b4cb2424a23d5962217beaddbc496cb8e81973e0becd7b03898d190f9ebdacc0cb1e29c658cda1495e60af593bd04cf")
        let expected = hexBytes("de2925642ef365655c1ca7f3de448e08faf8b457da88ca36a284d168bca14eb3c16a914ee365685373f2b7e44fce7c30dab66bae97de393ae71a547f2a0a0b0801713d14b6979f982a7e75e79e20290ea40637a82be60f329ee0bc30b56a64b8a08fce717034c57ca4682d307f0f9b115fd4b0aa55fd0163c5a4e756387ae4cc")
        #expect(BigNumber.modPow(base: b, exponent: y, modulus: p) == expected)
    }

    @Test func evenModulusIsRefused() {
        #expect(BigNumber.modPow(base: [3], exponent: [5], modulus: [8]) == nil)
    }
}
