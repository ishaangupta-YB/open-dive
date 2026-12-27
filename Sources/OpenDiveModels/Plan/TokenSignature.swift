import Foundation
#if canImport(Security)
import Security
#endif

/// Whether OpenAI signed a token, with one of the keys that it publishes. RS256 is the only way it uses.
enum TokenSignature {
    static func isGood(_ token: String, _ keys: JSON) -> Bool {
        let parts = token.split(separator: ".")
        guard parts.count == 3, let head = Data(base64URL: parts[0]).flatMap(JSON.init(parsing:)), head["alg"]?.string == "RS256", let id = head["kid"]?.string,
              let key = keys["keys"]?.array?.first(where: { $0["kid"]?.string == id && $0["kty"]?.string == "RSA" }),
              let n = key["n"]?.string.flatMap({ Data(base64URL: $0) }), let e = key["e"]?.string.flatMap({ Data(base64URL: $0) }), let signature = Data(base64URL: parts[2]) else { return false }
        #if canImport(Security)
        guard let made = SecKeyCreateWithData(der(n, e) as CFData, [kSecAttrKeyType: kSecAttrKeyTypeRSA, kSecAttrKeyClass: kSecAttrKeyClassPublic] as CFDictionary, nil) else { return false }
        return SecKeyVerifySignature(made, .rsaSignatureMessagePKCS1v15SHA256, Data("\(parts[0]).\(parts[1])".utf8) as CFData, signature as CFData, nil)
        #else
        _ = (n, e, signature)
        return false // nobody signs in on Linux
        #endif
    }

    /// The two numbers of a public key as Security wants them: a sequence of two integers.
    static func der(_ n: Data, _ e: Data) -> Data {
        func part(_ tag: UInt8, _ body: Data) -> Data {
            var size: [UInt8] = [], rest = body.count
            while rest > 0 { size.insert(UInt8(rest & 255), at: 0); rest >>= 8 }
            return Data([tag]) + (body.count < 128 ? Data([UInt8(body.count)]) : Data([0x80 | UInt8(size.count)] + size)) + body
        }
        func number(_ bytes: Data) -> Data { part(2, (bytes.first ?? 0) > 127 ? Data([0]) + bytes : Data(bytes)) }
        return part(0x30, number(n) + number(e))
    }
}
