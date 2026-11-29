// SPDX-License-Identifier: MIT

import CommonCrypto
import CoreC
import CryptoKit
import Foundation

/// RAM-only PBKDF2-SHA256 + AES-GCM encrypted session store for camouflaged Session Relay tabs.
/// Never writes plaintext to disk and zeroes all key material via `core_secure_zero` on lock/close.
public actor RelaySessionStore {
    private var derivedKeyBytes: [UInt8] = []
    private var sealedEntries: [String: Data] = [:]
    private var isUnlocked: Bool = false

    public init() {}

    public func status() -> RelayStatus {
        isUnlocked ? .connected : .standby
    }

    public func unlock(passphrase: String, salt: Data = Data("com.prismweb.browser.relay.v1".utf8)) -> Bool {
        let passBytes = Array(passphrase.utf8)
        guard !passBytes.isEmpty else { return false }

        var derived = [UInt8](repeating: 0, count: 32)
        let rc: Int32 = passBytes.withUnsafeBufferPointer { pBuf in
            salt.withUnsafeBytes { sBuf in
                CCKeyDerivationPBKDF(
                    CCPBKDFAlgorithm(kCCPBKDF2),
                    pBuf.baseAddress?.withMemoryRebound(to: Int8.self, capacity: pBuf.count) { $0 },
                    pBuf.count,
                    sBuf.baseAddress?.assumingMemoryBound(to: UInt8.self),
                    salt.count,
                    CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                    100_000,
                    &derived,
                    derived.count
                )
            }
        }
        guard rc == kCCSuccess else {
            derived.withUnsafeMutableBytes { core_secure_zero($0.baseAddress, $0.count) }
            return false
        }
        scrubKey()
        derivedKeyBytes = derived
        isUnlocked = true
        return true
    }

    public func store(key: String, value: String) throws {
        guard isUnlocked, derivedKeyBytes.count == 32 else { return }
        let symKey = SymmetricKey(data: derivedKeyBytes)
        let sealed = try AES.GCM.seal(Data(value.utf8), using: symKey)
        if let combined = sealed.combined {
            sealedEntries[key] = combined
        }
    }

    public func retrieve(key: String) throws -> String? {
        guard isUnlocked, derivedKeyBytes.count == 32, let combined = sealedEntries[key] else { return nil }
        let symKey = SymmetricKey(data: derivedKeyBytes)
        let box = try AES.GCM.SealedBox(combined: combined)
        var plain = try AES.GCM.open(box, using: symKey)
        defer { plain.withUnsafeMutableBytes { core_secure_zero($0.baseAddress, $0.count) } }
        return String(decoding: plain, as: UTF8.self)
    }

    /// Deterministically zeroes RAM key material and drops all sealed relay entries.
    public func lockAndScrub() {
        scrubKey()
        for k in Array(sealedEntries.keys) {
            if var d = sealedEntries.removeValue(forKey: k) {
                d.withUnsafeMutableBytes { core_secure_zero($0.baseAddress, $0.count) }
            }
        }
        isUnlocked = false
    }

    private func scrubKey() {
        if !derivedKeyBytes.isEmpty {
            derivedKeyBytes.withUnsafeMutableBytes { core_secure_zero($0.baseAddress, $0.count) }
            derivedKeyBytes.removeAll(keepingCapacity: false)
        }
    }
}
