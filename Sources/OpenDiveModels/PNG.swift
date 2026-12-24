import Foundation

/// Writes simple pictures without any image library, so calibration works on Linux and macOS alike.
enum PNG {
    /// `pixel` returns an index into `palette`, which may hold up to four colours.
    static func encode(width: Int, height: Int, palette: [(UInt8, UInt8, UInt8)], pixel: (Int, Int) -> Int) -> Data {
        precondition((1...4).contains(palette.count) && width > 0 && height > 0)
        var rows: [UInt8] = []
        for y in 0..<height {
            rows.append(0) // no filter
            for start in stride(from: 0, to: width, by: 4) {
                rows.append((0..<4).reduce(0) { $0 << 2 | (start + $1 < width ? UInt8(pixel(start + $1, y)) : 0) })
            }
        }
        var out = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        out += chunk("IHDR", big(UInt32(width)) + big(UInt32(height)) + [2, 3, 0, 0, 0])
        out += chunk("PLTE", palette.flatMap { [$0.0, $0.1, $0.2] })
        out += chunk("IDAT", zlib(rows))
        out += chunk("IEND", [])
        return out
    }

    private static func big(_ n: UInt32) -> [UInt8] { (0..<4).map { UInt8(truncatingIfNeeded: n >> (24 - 8 * $0)) } }

    private static func chunk(_ type: String, _ data: [UInt8]) -> [UInt8] {
        let body = Array(type.utf8) + data
        return big(UInt32(data.count)) + body + big(crc(body))
    }

    /// Stored without compression, which the format allows.
    private static func zlib(_ data: [UInt8]) -> [UInt8] {
        var out: [UInt8] = [0x78, 0x01]
        var start = 0
        repeat {
            let end = min(start + 65_535, data.count), n = UInt16(end - start)
            out += [end == data.count ? 1 : 0, UInt8(n & 255), UInt8(n >> 8), UInt8(~n & 255), UInt8(~n >> 8)] + data[start..<end]
            start = end
        } while start < data.count
        var a: UInt32 = 1, b: UInt32 = 0
        for byte in data { a = (a + UInt32(byte)) % 65_521; b = (b + a) % 65_521 }
        return out + big(b << 16 | a)
    }

    private static let table: [UInt32] = (0..<256).map { n in (0..<8).reduce(UInt32(n)) { c, _ in c & 1 == 1 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 } }

    private static func crc(_ bytes: [UInt8]) -> UInt32 {
        ~bytes.reduce(0xFFFF_FFFF) { table[Int(($0 ^ UInt32($1)) & 255)] ^ ($0 >> 8) }
    }
}
