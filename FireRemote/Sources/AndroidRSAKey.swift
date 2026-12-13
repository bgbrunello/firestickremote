import Foundation
import Security

/// Manages a persistent 2048-bit RSA keypair in the iOS Keychain and encodes
/// the public key into Android's 524-byte `RSAPublicKey` ADB binary format.
final class AndroidRSAKey {
    private static let keyTag = "com.fireremote.adbkey.rsa2048".data(using: .utf8)!

    let privateKey: SecKey
    let publicKey: SecKey
    let adbPublicKeyBase64: String

    init() throws {
        if let existing = Self.loadPrivateKey() {
            self.privateKey = existing
        } else {
            self.privateKey = try Self.generateAndStorePrivateKey()
        }

        guard let pub = SecKeyCopyPublicKey(self.privateKey) else {
            throw NSError(domain: "AndroidRSAKey", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "Não foi possível extrair a chave pública RSA."
            ])
        }
        self.publicKey = pub
        self.adbPublicKeyBase64 = try Self.encodeAndroidPublicKey(pub)
    }

    /// Signs a 20-byte ADB AUTH token using PKCS#1 v1.5 SHA-1 digest signing
    /// (matches OpenSSL's `RSA_sign(NID_sha1, token, 20, ...)` without double-hashing).
    func signToken(_ token: Data) throws -> Data {
        var error: Unmanaged<CFError>?
        guard let sig = SecKeyCreateSignature(
            privateKey,
            .rsaSignatureDigestPKCS1v15SHA1,
            token as CFData,
            &error
        ) else {
            throw error?.takeRetainedValue() as Error? ?? NSError(domain: "AndroidRSAKey", code: 2)
        }
        return sig as Data
    }

    // MARK: - Keychain

    private static func loadPrivateKey() -> SecKey? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassKey,
            kSecAttrApplicationTag as String: keyTag,
            kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
            kSecReturnRef as String: true
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let ref = item else { return nil }
        return (ref as! SecKey)
    }

    private static func generateAndStorePrivateKey() throws -> SecKey {
        let attributes: [String: Any] = [
            kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
            kSecAttrKeySizeInBits as String: 2048,
            kSecPrivateKeyAttrs as String: [
                kSecAttrIsPermanent as String: true,
                kSecAttrApplicationTag as String: keyTag,
                kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock
            ]
        ]
        var error: Unmanaged<CFError>?
        guard let key = SecKeyCreateRandomKey(attributes as CFDictionary, &error) else {
            throw error?.takeRetainedValue() as Error? ?? NSError(domain: "AndroidRSAKey", code: 3)
        }
        return key
    }

    // MARK: - Android RSAPublicKey (524 bytes)

    private static func encodeAndroidPublicKey(_ publicKey: SecKey) throws -> String {
        var error: Unmanaged<CFError>?
        guard let derData = SecKeyCopyExternalRepresentation(publicKey, &error) as Data? else {
            throw error?.takeRetainedValue() as Error? ?? NSError(domain: "AndroidRSAKey", code: 4)
        }

        let (modulusBytes, exponent) = try parsePKCS1PublicKey(derData)
        guard modulusBytes.count == 256 else {
            throw NSError(domain: "AndroidRSAKey", code: 5, userInfo: [
                NSLocalizedDescriptionKey: "Módulo RSA inesperado (\(modulusBytes.count) bytes)."
            ])
        }

        // Convert big-endian 256-byte modulus into 64 little-endian UInt32 words
        let numWords = 64
        var nWords = [UInt32](repeating: 0, count: numWords)
        for i in 0..<numWords {
            let offset = 256 - (i + 1) * 4
            let b0 = UInt32(modulusBytes[offset])
            let b1 = UInt32(modulusBytes[offset + 1])
            let b2 = UInt32(modulusBytes[offset + 2])
            let b3 = UInt32(modulusBytes[offset + 3])
            nWords[i] = (b0 << 24) | (b1 << 16) | (b2 << 8) | b3
        }

        // Compute n0inv = -n[0]^-1 mod 2^32 via Newton-Raphson
        let n0 = nWords[0]
        var inv: UInt32 = 1
        for _ in 0..<5 {
            inv = inv &* (2 &- n0 &* inv)
        }
        let n0inv: UInt32 = 0 &- inv

        // Compute rr = (2^2048)^2 mod n = 2^4096 mod n via shift-and-subtract
        var rem = [UInt32](repeating: 0, count: numWords)
        rem[0] = 1
        for _ in 0..<4096 {
            var carry: UInt32 = 0
            for i in 0..<numWords {
                let nextCarry = rem[i] >> 31
                rem[i] = (rem[i] << 1) | carry
                carry = nextCarry
            }
            if carry != 0 || compareWords(rem, nWords) >= 0 {
                subtractWords(&rem, nWords)
            }
        }

        // Pack 524-byte struct: len(4) + n0inv(4) + n(256) + rr(256) + exponent(4)
        var out = Data(capacity: 524)
        out.appendLittleEndian(UInt32(numWords))
        out.appendLittleEndian(n0inv)
        for w in nWords { out.appendLittleEndian(w) }
        for w in rem { out.appendLittleEndian(w) }
        out.appendLittleEndian(exponent)

        return out.base64EncodedString()
    }

    private static func compareWords(_ a: [UInt32], _ b: [UInt32]) -> Int {
        for i in stride(from: a.count - 1, through: 0, by: -1) {
            if a[i] != b[i] {
                return a[i] > b[i] ? 1 : -1
            }
        }
        return 0
    }

    private static func subtractWords(_ a: inout [UInt32], _ b: [UInt32]) {
        var borrow: Int64 = 0
        for i in 0..<a.count {
            let diff = Int64(a[i]) - Int64(b[i]) - borrow
            if diff < 0 {
                a[i] = UInt32(diff + (1 << 32))
                borrow = 1
            } else {
                a[i] = UInt32(diff)
                borrow = 0
            }
        }
    }

    /// Parses ASN.1 DER PKCS#1 `RSAPublicKey ::= SEQUENCE { modulus INTEGER, publicExponent INTEGER }`.
    private static func parsePKCS1PublicKey(_ data: Data) throws -> ([UInt8], UInt32) {
        let bytes = [UInt8](data)
        var idx = 0

        func readLength() throws -> Int {
            guard idx < bytes.count else { throw NSError(domain: "ASN1", code: 1) }
            let first = bytes[idx]
            idx += 1
            if first & 0x80 == 0 {
                return Int(first)
            }
            let count = Int(first & 0x7f)
            guard idx + count <= bytes.count else { throw NSError(domain: "ASN1", code: 2) }
            var length = 0
            for _ in 0..<count {
                length = (length << 8) | Int(bytes[idx])
                idx += 1
            }
            return length
        }

        // SEQUENCE
        guard idx < bytes.count, bytes[idx] == 0x30 else { throw NSError(domain: "ASN1", code: 3) }
        idx += 1
        _ = try readLength()

        // INTEGER (modulus)
        guard idx < bytes.count, bytes[idx] == 0x02 else { throw NSError(domain: "ASN1", code: 4) }
        idx += 1
        let modLen = try readLength()
        guard idx + modLen <= bytes.count else { throw NSError(domain: "ASN1", code: 5) }
        var modBytes = Array(bytes[idx..<(idx + modLen)])
        idx += modLen
        while modBytes.count > 256 && modBytes.first == 0x00 {
            modBytes.removeFirst()
        }

        // INTEGER (exponent)
        guard idx < bytes.count, bytes[idx] == 0x02 else { throw NSError(domain: "ASN1", code: 6) }
        idx += 1
        let expLen = try readLength()
        guard idx + expLen <= bytes.count else { throw NSError(domain: "ASN1", code: 7) }
        var exp: UInt32 = 0
        for i in 0..<expLen {
            exp = (exp << 8) | UInt32(bytes[idx + i])
        }

        return (modBytes, exp)
    }
}

extension Data {
    mutating func appendLittleEndian(_ value: UInt32) {
        var le = value.littleEndian
        Swift.withUnsafeBytes(of: &le) { buf in
            append(contentsOf: buf)
        }
    }
}
