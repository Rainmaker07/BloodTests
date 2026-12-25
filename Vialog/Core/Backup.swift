import CommonCrypto
import CryptoKit
import Foundation

/// A password-protected copy of everything in the app (PBKDF2-SHA256, then AES-256-GCM).
enum Backup {
    enum Failure: LocalizedError {
        case notABackup, wrongPassword, newerVersion, keyDerivation
        var errorDescription: String? {
            switch self {
            case .notABackup: return "This file is not a Vialog backup."
            case .wrongPassword: return "The password is wrong, or the file is damaged."
            case .newerVersion: return "This backup was made by a newer version of Vialog."
            case .keyDerivation: return "The backup could not be encrypted."
            }
        }
    }

    private struct Envelope: Codable {
        var app = "vialog"
        var version = 1
        var iterations: Int
        var salt: Data
        var box: Data
    }

    static let minimumPasswordLength = 8

    static func encrypt(_ data: AppData, password: String, iterations: Int = 600_000) throws -> Data {
        let salt = SymmetricKey(size: .bits128).withUnsafeBytes { Data($0) }
        let key = try deriveKey(password, salt: salt, iterations: iterations)
        guard let box = try AES.GCM.seal(JSONEncoder().encode(data), using: key).combined else { throw Failure.keyDerivation }
        return try JSONEncoder().encode(Envelope(iterations: iterations, salt: salt, box: box))
    }

    static func decrypt(_ file: Data, password: String) throws -> AppData {
        guard let envelope = try? JSONDecoder().decode(Envelope.self, from: file), envelope.app == "vialog",
              (1...10_000_000).contains(envelope.iterations) else { throw Failure.notABackup }
        guard envelope.version == 1 else { throw Failure.newerVersion }
        let key = try deriveKey(password, salt: envelope.salt, iterations: envelope.iterations)
        guard let box = try? AES.GCM.SealedBox(combined: envelope.box),
              let plain = try? AES.GCM.open(box, using: key) else { throw Failure.wrongPassword }
        let data = try JSONDecoder().decode(AppData.self, from: plain)
        guard data.version <= AppData().version else { throw Failure.newerVersion }
        return data
    }

    private static func deriveKey(_ password: String, salt: Data, iterations: Int) throws -> SymmetricKey {
        let saltBytes = [UInt8](salt)
        var derived = [UInt8](repeating: 0, count: 32)
        let status = CCKeyDerivationPBKDF(
            CCPBKDFAlgorithm(kCCPBKDF2), password, password.utf8.count, saltBytes, saltBytes.count,
            CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), UInt32(iterations), &derived, derived.count
        )
        guard status == Int32(kCCSuccess) else { throw Failure.keyDerivation }
        return SymmetricKey(data: derived)
    }
}
