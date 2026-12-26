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
    /// What can be kept with the test.
    var originals: [(kind: Attachment.Kind, data: Data)] = []
    /// Pages of very long documents that were not read.
    var skippedPages = 0
}

/// Reads text from photos and PDFs on the phone. Nothing is uploaded.
enum ReportScanner {
    enum Failure: LocalizedError {
        case unreadable
        var errorDescription: String? { "This file could not be opened. If the PDF has a password, save a copy without it first." }
    }

    static let maximumPages = 60

    /// Works away from the screen, and one page at a time to save memory.
    static func read(_ sources: [ReportSource], keepsOriginals: Bool) async throws -> ScanResult {
        try await Task.detached(priority: .userInitiated) {
            var result = ScanResult()
            for source in sources {
                switch source {
                case .picture(let image):
                    try add(image, to: &result, keepsOriginals: keepsOriginals)
                case .file(let data):
                    if let image = UIImage(data: data) {
                        try add(image, to: &result, keepsOriginals: keepsOriginals)
                    } else {
                        try add(pdf: data, to: &result)
                        if keepsOriginals { result.originals.append((.pdf, data)) }
                    }
                }
            }
            return result
        }.value
    }

    static func lines(in images: [CGImage]) async throws -> [ScannedLine] {
        try await Task.detached(priority: .userInitiated) {
            try images.flatMap(recognize)
        }.value
    }

    private static func add(_ image: UIImage, to result: inout ScanResult, keepsOriginals: Bool) throws {
        try autoreleasepool {
            guard let upright = image.uprightCGImage else { throw Failure.unreadable }
            result.lines += try recognize(upright)
            // Drawn as a new picture, which also drops the place and time a photo carries.
            if keepsOriginals, let data = UIImage(cgImage: upright).smaller(than: 2400).jpegData(compressionQuality: 0.7) {
                result.originals.append((.jpg, data))
            }
        }
    }

    private static func add(pdf data: Data, to result: inout ScanResult) throws {
        guard let document = PDFDocument(data: data), !document.isLocked, document.pageCount > 0 else { throw Failure.unreadable }
        result.skippedPages += max(0, document.pageCount - maximumPages)
        for index in 0..<min(document.pageCount, maximumPages) {
            try autoreleasepool {
                guard let page = document.page(at: index) else { return }
                let size = page.bounds(for: .mediaBox).size
                let scale = 2400 / max(size.width, size.height, 1)
                let picture = page.thumbnail(of: CGSize(width: size.width * scale, height: size.height * scale), for: .mediaBox)
                if let image = picture.cgImage { result.lines += try recognize(image) }
            }
        }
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

    struct Piece {
        var text: String
        var confidence: Float
        var box: CGRect
    }

    /// Joins the columns of a table back into rows. A lone "<" is short, so the taller box sets the tolerance,
    /// but no more than normal text would, or a logo or barcode would pull several rows together.
    /// Vision's origin is bottom left.
    static func rows(from pieces: [Piece]) -> [ScannedLine] {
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
        return rows.map { row in
            ScannedLine(text: row.sorted { $0.box.minX < $1.box.minX }.map(\.text).joined(separator: "  "),
                        confidence: row.map(\.confidence).min() ?? 0)
        }
    }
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
