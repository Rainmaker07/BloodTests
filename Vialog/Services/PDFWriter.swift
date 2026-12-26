import UIKit

/// Draws text down the page of an A4 PDF and starts new pages when needed.
final class PDFWriter {
    private let context: UIGraphicsPDFRendererContext
    private var y: CGFloat = 0
    private var header: ((PDFWriter) -> Void)?

    static let page = CGRect(x: 0, y: 0, width: 595, height: 842)
    static let margin: CGFloat = 48
    static var width: CGFloat { page.width - 2 * margin }

    private init(_ context: UIGraphicsPDFRendererContext) { self.context = context }

    /// Writes a file that other apps can only read while the phone is unlocked.
    static func write(named name: String, _ content: (PDFWriter) -> Void) throws -> URL {
        let data = UIGraphicsPDFRenderer(bounds: page).pdfData { context in
            let writer = PDFWriter(context)
            writer.newPage()
            content(writer)
        }
        let url = URL.temporaryDirectory.appending(path: "\(name).pdf")
        try data.write(to: url, options: [.atomic, .completeFileProtection])
        return url
    }

    private func newPage() {
        context.beginPage()
        y = Self.margin
        header?(self)
    }

    func space(_ height: CGFloat) { y += height }

    /// Starts a new page if the next `height` points do not fit.
    func reserve(_ height: CGFloat) {
        if y + height > Self.page.height - Self.margin - 24 { newPage() }
    }

    func text(_ text: String, size: CGFloat = 10.5, bold: Bool = false, color: UIColor = .black, gap: CGFloat = 3) {
        let look = Self.look(size, bold, color)
        let options: NSStringDrawingOptions = [.usesLineFragmentOrigin, .usesFontLeading]
        let needed = ceil((text as NSString).boundingRect(with: CGSize(width: Self.width, height: .greatestFiniteMagnitude), options: options, attributes: look, context: nil).height)
        reserve(needed)
        (text as NSString).draw(with: CGRect(x: Self.margin, y: y, width: Self.width, height: needed), options: options, attributes: look, context: nil)
        y += needed + gap
    }

    func heading(_ title: String) {
        y += 12
        // Never leaves a heading alone at the bottom.
        reserve(70)
        text(title, size: 14, bold: true, gap: 6)
    }

    /// A table whose first row is repeated on every page. Long texts are cut off at the end.
    func table(columns: [(x: CGFloat, width: CGFloat)], titles: [String], rows: [(cells: [String], bold: Bool)]) {
        func line(_ cells: [String], bold: Bool) {
            var look = Self.look(10.5, bold, .black)
            let style = NSMutableParagraphStyle()
            style.lineBreakMode = .byTruncatingTail
            look[.paragraphStyle] = style
            for (cell, column) in zip(cells, columns) {
                (cell as NSString).draw(in: CGRect(x: column.x, y: y, width: column.width, height: 15), withAttributes: look)
            }
            y += 17
        }
        reserve(40)
        line(titles, bold: true)
        header = { _ in line(titles, bold: true) }
        for row in rows {
            reserve(17)
            line(row.cells, bold: row.bold)
        }
        header = nil
    }

    private static func look(_ size: CGFloat, _ bold: Bool, _ color: UIColor) -> [NSAttributedString.Key: Any] {
        [.font: UIFont.systemFont(ofSize: size, weight: bold ? .semibold : .regular), .foregroundColor: color]
    }
}
