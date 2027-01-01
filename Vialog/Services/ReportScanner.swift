import PDFKit
import SwiftUI
import UIKit
import Vision
import VisionKit

/// Something to read values from.
enum ReportSource {
    /// A photo or PDF as it lies in a file.
    case file(Data)
    case picture(UIImage)
}

struct ScanResult {
    var lines: [ScannedLine] = []
    /// The pages themselves, to compare with and to keep.
    var originals: [(kind: Attachment.Kind, data: Data)] = []
    /// Pages of very long documents that were not read.
    var skippedPages = 0
    /// Where the rows came from, in order.
    var sources: [ImportReport.Source] = []

    mutating func append(_ rows: [ScannedLine], from note: String) {
        lines += rows
        sources.append(.init(note: note, rows: rows.count))
    }
}

/// Reads text from photos and PDFs on the phone. Nothing is uploaded.
enum ReportScanner {
    enum Failure: LocalizedError {
        case unreadable
        var errorDescription: String? { tr("This file could not be opened. If the PDF has a password, save a copy without it first.") }
    }

    static let maximumPages = 60

    /// Works away from the screen, and one page at a time to save memory.
    /// `progress` hears which page is being read and how many there are. Cancelling stops between pages.
    static func read(_ sources: [ReportSource], progress: @escaping @Sendable (Int, Int) -> Void = { _, _ in }) async throws -> ScanResult {
        let work = Task.detached(priority: .userInitiated) {
            var result = ScanResult()
            let total = sources.reduce(0) { $0 + pageCount($1) }
            var page = 0
            func next() throws {
                try Task.checkCancellation()
                page += 1
                progress(page, max(page, total))
            }
            for source in sources {
                switch source {
                case .picture(let image):
                    try next()
                    try add(image, to: &result)
                case .file(let data):
                    if let image = UIImage(data: data) {
                        try next()
                        try add(image, to: &result)
                    } else {
                        try add(pdf: data, to: &result, next: next)
                        result.originals.append((.pdf, data))
                    }
                }
            }
            return result
        }
        return try await withTaskCancellationHandler { try await work.value } onCancel: { work.cancel() }
    }

    private static func pageCount(_ source: ReportSource) -> Int {
        guard case .file(let data) = source, let document = PDFDocument(data: data) else { return 1 }
        return max(1, min(document.pageCount, maximumPages))
    }

    static func lines(in images: [CGImage]) async throws -> [ScannedLine] {
        try await Task.detached(priority: .userInitiated) {
            try images.flatMap(recognize)
        }.value
    }

    private static func add(_ image: UIImage, to result: inout ScanResult) throws {
        try autoreleasepool {
            guard let upright = image.uprightCGImage else { throw Failure.unreadable }
            result.append(try recognize(upright), from: "photo or picture")
            // Drawn as a new picture, which also drops the place and time a photo carries.
            if let data = UIImage(cgImage: upright).smaller(than: 2400).jpegData(compressionQuality: 0.7) {
                result.originals.append((.jpg, data))
            }
        }
    }

    private static func add(pdf data: Data, to result: inout ScanResult, next: () throws -> Void) throws {
        guard let document = PDFDocument(data: data), !document.isLocked, document.pageCount > 0 else { throw Failure.unreadable }
        result.skippedPages += max(0, document.pageCount - maximumPages)
        for index in 0..<min(document.pageCount, maximumPages) {
            try next()
            try autoreleasepool {
                guard let page = document.page(at: index) else { return }
                // Letters stored in the file are exact. Only pages without them, such as scans, are read from their picture.
                let (text, problem) = pdfText(of: page)
                if problem == nil, ReportLayout.isReadable(text) {
                    result.append(text, from: "page \(index + 1), text stored in the PDF")
                    return
                }
                let size = page.bounds(for: .mediaBox).size
                let scale = 2400 / max(size.width, size.height, 1)
                let picture = page.thumbnail(of: CGSize(width: size.width * scale, height: size.height * scale), for: .mediaBox)
                if let image = picture.cgImage {
                    result.append(try recognize(image), from: "page \(index + 1), read from its picture because \(problem ?? "the stored text is not usable")")
                }
            }
        }
    }

    /// The rows of a page from the text inside the PDF. Empty if there is none, or its places cannot be trusted.
    static func textRows(of page: PDFPage) -> [ScannedLine] { pdfText(of: page).rows }

    private static func pdfText(of page: PDFPage) -> (rows: [ScannedLine], problem: String?) {
        guard page.rotation % 360 == 0 else { return ([], "the page is turned") }
        guard let text = page.string, !text.isEmpty else { return ([], "it holds no text") }
        var words: [Piece] = [], misplaced = 0
        for match in text.matches(of: #/\S+/#) {
            let word = String(match.output)
            guard let selection = page.selection(for: NSRange(match.range, in: text)) else { misplaced += 1; continue }
            let box = selection.bounds(for: page)
            guard box.width > 0, box.height > 0, box.origin.x.isFinite, box.origin.y.isFinite,
                  selection.string?.trimmingCharacters(in: .whitespacesAndNewlines) == word else { misplaced += 1; continue }
            words.append(Piece(text: word, confidence: 1, box: box))
        }
        // A missing word could be a result, so the picture is read instead.
        guard misplaced * 50 <= words.count else { return ([], "\(misplaced) of \(words.count + misplaced) words could not be placed") }
        return (ReportLayout.rows(fromWords: words), nil)
    }

    private static func recognize(_ image: CGImage) throws -> [ScannedLine] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["de-DE", "en-US"]
        request.usesLanguageCorrection = false
        try VNImageRequestHandler(cgImage: image).perform([request])
        let pieces = (request.results ?? []).compactMap { observation -> Piece? in
            guard let text = observation.topCandidates(1).first else { return nil }
            return Piece(text: text.string, confidence: text.confidence, box: observation.boundingBox)
        }
        return rows(from: pieces)
    }

    typealias Piece = ReportLayout.Piece

    static func rows(from pieces: [Piece]) -> [ScannedLine] { ReportLayout.rows(from: pieces) }
}

extension UIImage {
    func smaller(than side: CGFloat) -> UIImage {
        let longest = max(size.width, size.height)
        guard longest > side else { return self }
        let target = CGSize(width: size.width * side / longest, height: size.height * side / longest)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in draw(in: CGRect(origin: .zero, size: target)) }
    }

    /// Redraws the photo upright, as `cgImage` ignores the camera's orientation.
    var uprightCGImage: CGImage? {
        if imageOrientation == .up { return cgImage }
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in draw(in: CGRect(origin: .zero, size: size)) }.cgImage
    }
}

struct DocumentCamera: UIViewControllerRepresentable {
    var onFinish: ([UIImage]) -> Void
    @Environment(\.dismiss) private var dismiss

    static var isAvailable: Bool { VNDocumentCameraViewController.isSupported }

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let controller = VNDocumentCameraViewController()
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: VNDocumentCameraViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let parent: DocumentCamera
        init(parent: DocumentCamera) { self.parent = parent }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            let images = (0..<scan.pageCount).map(scan.imageOfPage)
            parent.dismiss()
            parent.onFinish(images)
        }

        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) { parent.dismiss() }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: Error) { parent.dismiss() }
    }
}
