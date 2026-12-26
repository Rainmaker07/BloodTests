import CommonCrypto
import CryptoKit
import Foundation

/// A password-protected copy of everything in the app (PBKDF2-SHA256, then AES-256-GCM).
enum Backup {
    enum Failure: LocalizedError {
        case notABackup, wrongPassword, newerVersion, keyDerivation
        var errorDescription: String? {
            switch self {
            case .notABackup: return tr("This file is not a Vialog backup.")
            case .wrongPassword: return tr("The password is wrong, or the file is damaged.")
            case .newerVersion: return tr("This backup was made by a newer version of Vialog.")
            case .keyDerivation: return tr("The backup could not be encrypted.")
            }
        }
    }

    private struct Envelope: Codable {
        /// "vialog" for backups. Shared persons have their own word, so neither opens as the other.
        var app: String
        var version = 1
        var iterations: Int
        var salt: Data
        var box: Data
    }

    static let minimumPasswordLength = 8

    static func encrypt(_ data: AppData, password: String, iterations: Int = 600_000) throws -> Data {
        try seal(data, kind: "vialog", password: password, iterations: iterations)
    }

    static func decrypt(_ file: Data, password: String) throws -> AppData {
        let data = try open(AppData.self, from: file, kind: "vialog", password: password)
        guard data.version <= AppData().version else { throw Failure.newerVersion }
        return data
    }

    static func seal<Content: Encodable>(_ content: Content, kind: String, password: String, iterations: Int) throws -> Data {
        let salt = SymmetricKey(size: .bits128).withUnsafeBytes { Data($0) }
        let key = try deriveKey(password, salt: salt, iterations: iterations)
        guard let box = try AES.GCM.seal(JSONEncoder().encode(content), using: key).combined else { throw Failure.keyDerivation }
        return try JSONEncoder().encode(Envelope(app: kind, iterations: iterations, salt: salt, box: box))
    }

    static func open<Content: Decodable>(_ type: Content.Type, from file: Data, kind: String, password: String) throws -> Content {
        guard let envelope = try? JSONDecoder().decode(Envelope.self, from: file), envelope.app == kind,
              (1...10_000_000).contains(envelope.iterations) else { throw Failure.notABackup }
        guard envelope.version == 1 else { throw Failure.newerVersion }
        let key = try deriveKey(password, salt: envelope.salt, iterations: envelope.iterations)
        guard let box = try? AES.GCM.SealedBox(combined: envelope.box),
              let plain = try? AES.GCM.open(box, using: key) else { throw Failure.wrongPassword }
        return try JSONDecoder().decode(type, from: plain)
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
