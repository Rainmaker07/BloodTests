import PDFKit
import SwiftUI

/// The scanned report, to zoom and scroll while checking the values below it.
struct ReportPreview: UIViewRepresentable {
    let pages: [Data]

    /// Remembers what is shown, so typing a value does not load it again.
    final class Coordinator { var shown = 0 }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.backgroundColor = .clear
        view.displayMode = .singlePageContinuous
        return view
    }

    func updateUIView(_ view: PDFView, context: Context) {
        guard context.coordinator.shown != pages.count else { return }
        context.coordinator.shown = pages.count
        let all = PDFDocument()
        for data in pages {
            if let image = UIImage(data: data), let page = PDFPage(image: image) {
                all.insert(page, at: all.pageCount)
            } else if let document = PDFDocument(data: data) {
                for index in 0..<document.pageCount {
                    if let page = document.page(at: index) { all.insert(page, at: all.pageCount) }
                }
            }
        }
        view.document = all
    }
}
