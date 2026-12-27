import Foundation

/// Puts the words of a page back into the rows and columns they are printed in.
enum ReportLayout {
    struct Piece {
        var text: String
        var confidence: Float
        /// The origin is bottom left, as in Vision and PDFKit.
        var box: CGRect
    }

    /// Joins the columns of a table back into rows. A lone "<" is short, so the taller box sets the tolerance,
    /// but no more than normal text would, or a logo or barcode would pull several rows together.
    static func rows(from pieces: [Piece]) -> [ScannedLine] {
        grouped(pieces).map { row in
            ScannedLine(text: row.map(\.text).joined(separator: "  "), confidence: row.map(\.confidence).min() ?? 0)
        }
    }

    /// The same for single words, as a PDF gives them. Words that belong together are joined with one space, columns with two.
    static func rows(fromWords words: [Piece]) -> [ScannedLine] {
        grouped(words).map { row in
            var text = ""
            var last: Piece?
            for word in row {
                if let last {
                    // Some PDFs print bold text twice with a tiny shift.
                    if word.text == last.text, abs(word.box.minX - last.box.minX) < word.box.height * 0.3 { continue }
                    text += word.box.minX - last.box.maxX < min(word.box.height, last.box.height) * 0.6 ? " " : "  "
                }
                text += word.text
                last = word
            }
            return ScannedLine(text: text, confidence: row.map(\.confidence).min() ?? 0)
        }
    }

    /// True if the text inside a PDF can be used. Some files hold none, or only signs without meaning.
    static func isReadable(_ lines: [ScannedLine]) -> Bool {
        let text = lines.map(\.text).joined().filter { !$0.isWhitespace }
        guard text.count >= 40 else { return false }
        let strange = text.unicodeScalars.filter { $0.value == 0xFFFD || $0.properties.generalCategory == .privateUse || $0.properties.generalCategory == .control }.count
        let known = text.filter { $0.isLetter || $0.isNumber }.count
        return strange * 50 < text.count && known * 2 > text.count
    }

    private static func grouped(_ pieces: [Piece]) -> [[Piece]] {
        let heights = pieces.map(\.box.height).sorted()
        let limit = heights.isEmpty ? 0 : heights[heights.count / 2] * 1.5
        var rows: [[Piece]] = []
        for piece in pieces.sorted(by: { $0.box.midY > $1.box.midY }) {
            if let first = rows.last?.first, abs(first.box.midY - piece.box.midY) < min(max(first.box.height, piece.box.height), limit) * 0.5 {
                rows[rows.count - 1].append(piece)
            } else {
                rows.append([piece])
            }
        }
        return rows.map { $0.sorted { $0.box.minX < $1.box.minX } }
    }
}
