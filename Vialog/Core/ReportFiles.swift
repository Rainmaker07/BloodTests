import Foundation

/// The original report kept with a test. The file itself lies next to the app's data.
struct Attachment: Identifiable, Codable, Hashable {
    enum Kind: String, Codable { case jpg, pdf }
    var id = UUID()
    var kind: Kind

    var label: String { kind == .pdf ? "PDF" : tr("Page") }
    var symbol: String { kind == .pdf ? "doc" : "photo" }

    /// Made only from the id, so a received file can never choose its own path.
    var fileName: String { "\(id.uuidString).\(kind.rawValue)" }
}

extension Data {
    /// Reads a file another app offers.
    init(picked url: URL) throws {
        let isScoped = url.startAccessingSecurityScopedResource()
        defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
        self = try Data(contentsOf: url)
    }
}

/// Reads and writes original reports, protected like the other data while the phone is locked.
struct ReportFiles {
    let folder: URL

    func url(_ attachment: Attachment) -> URL { folder.appending(path: attachment.fileName) }

    func write(_ data: Data, for attachment: Attachment) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try data.write(to: url(attachment), options: [.atomic, .completeFileProtection])
    }

    func delete(_ attachments: [Attachment]) {
        for attachment in attachments { try? FileManager.default.removeItem(at: url(attachment)) }
    }

    /// File contents by name, for a backup or a shared person. Missing files are left out.
    func contents(of attachments: [Attachment]) -> [String: Data] {
        var found: [String: Data] = [:]
        for attachment in attachments { found[attachment.fileName] = try? Data(contentsOf: url(attachment)) }
        return found
    }

    func size(of attachments: [Attachment]) -> Int {
        attachments.reduce(0) { $0 + ((try? url($1).resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
    }

    /// Writes only files that a test really refers to.
    func restore(_ files: [String: Data], for attachments: [Attachment]) throws {
        for attachment in attachments {
            if let data = files[attachment.fileName] { try write(data, for: attachment) }
        }
    }

    /// Removes files no test refers to any more.
    func clean(keeping attachments: [Attachment]) {
        let known = Set(attachments.map(\.fileName))
        for name in (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [] where !known.contains(name) {
            try? FileManager.default.removeItem(at: folder.appending(path: name))
        }
    }
}
