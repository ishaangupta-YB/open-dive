import Foundation
#if canImport(CryptoKit)
import CryptoKit
#endif

enum Digest {
    /// SHA-256. macOS does it. Elsewhere, which is only where the tests run, it is written out as in FIPS 180-4.
    static func sha256(_ data: Data) -> Data {
        #if canImport(CryptoKit)
        Data(SHA256.hash(data: data))
        #else
        written(data)
        #endif
    }

    static func written(_ data: Data) -> Data {
        func root(_ n: Int, _ power: Double) -> UInt32 { let r = pow(Double(n), power); return UInt32((r - r.rounded(.down)) * 4_294_967_296) }
        var primes: [Int] = [], n = 2
        while primes.count < 64 { if !primes.contains(where: { n % $0 == 0 }) { primes.append(n) }; n += 1 }
        let k = primes.map { root($0, 1.0 / 3) }
        var h = primes.prefix(8).map { root($0, 0.5) }
        var bytes = [UInt8](data) + [0x80]
        while bytes.count % 64 != 56 { bytes.append(0) }
        bytes += (0..<8).map { UInt8(truncatingIfNeeded: UInt64(data.count * 8) >> (56 - 8 * $0)) }
        func turn(_ x: UInt32, _ by: UInt32) -> UInt32 { x >> by | x << (32 - by) }
        for block in stride(from: 0, to: bytes.count, by: 64) {
            var w = (0..<16).map { i in (0..<4).reduce(UInt32(0)) { $0 << 8 | UInt32(bytes[block + i * 4 + $1]) } }
            for i in 16..<64 {
                let a = w[i - 15], b = w[i - 2], s0 = turn(a, 7) ^ turn(a, 18) ^ a >> 3, s1 = turn(b, 17) ^ turn(b, 19) ^ b >> 10
                w.append(w[i - 16] &+ s0 &+ w[i - 7] &+ s1)
            }
            var v = h
            for i in 0..<64 {
                let s1 = turn(v[4], 6) ^ turn(v[4], 11) ^ turn(v[4], 25), choice = v[4] & v[5] ^ ~v[4] & v[6]
                let one = v[7] &+ s1 &+ choice &+ k[i] &+ w[i]
                let s0 = turn(v[0], 2) ^ turn(v[0], 13) ^ turn(v[0], 22), most = v[0] & v[1] ^ v[0] & v[2] ^ v[1] & v[2]
                v = [one &+ s0 &+ most, v[0], v[1], v[2], v[3] &+ one, v[4], v[5], v[6]]
            }
            for i in 0..<8 { h[i] = h[i] &+ v[i] }
        }
        return Data(h.flatMap { x in (0..<4).map { UInt8(truncatingIfNeeded: x >> (24 - 8 * UInt32($0))) } })
    }
}

extension Data {
    /// As URLs and tokens write it: no "=" at the end.
    var base64URL: String { base64EncodedString().replacing("+", with: "-").replacing("/", with: "_").replacing("=", with: "") }
    init?(base64URL text: some StringProtocol) {
        let plain = String(text).replacing("-", with: "+").replacing("_", with: "/")
        self.init(base64Encoded: plain + String(repeating: "=", count: (4 - plain.count % 4) % 4))
    }
}
