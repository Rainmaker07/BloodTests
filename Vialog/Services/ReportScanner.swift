import PDFKit
import SwiftUI
import UIKit
import Vision
import VisionKit

/// A page or document as it was scanned, and the pictures its text is read from.
struct ScannedReport {
    var images: [CGImage] = []
    var originals: [(kind: Attachment.Kind, data: Data)] = []

    /// Redrawn as a new picture, which also drops the place and time a photo carries.
    mutating func add(_ image: UIImage) {
        guard let upright = image.uprightCGImage else { return }
        images.append(upright)
        if let data = UIImage(cgImage: upright).smaller(than: 2400).jpegData(compressionQuality: 0.7) { originals.append((.jpg, data)) }
    }

    mutating func add(pdf: Data) throws {
        images += try ReportScanner.pages(ofPDF: pdf)
        originals.append((.pdf, pdf))
    }
}

/// Reads text from photos and PDFs on the phone. Nothing is uploaded.
enum ReportScanner {
    enum Failure: LocalizedError {
        case unreadable
        var errorDescription: String? { "This file could not be opened. If the PDF has a password, save a copy without it first." }
    }

    static func lines(in images: [CGImage]) async throws -> [ScannedLine] {
        try await Task.detached(priority: .userInitiated) {
            try images.flatMap(recognize)
        }.value
    }

    static func pages(ofPDF data: Data) throws -> [CGImage] {
        guard let document = PDFDocument(data: data), !document.isLocked, document.pageCount > 0 else { throw Failure.unreadable }
        return (0..<min(document.pageCount, 20)).compactMap { index in
            guard let page = document.page(at: index) else { return nil }
            let size = page.bounds(for: .mediaBox).size
            let scale = 2400 / max(size.width, size.height, 1)
            return page.thumbnail(of: CGSize(width: size.width * scale, height: size.height * scale), for: .mediaBox).cgImage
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
