import Foundation
import UIKit
import QuickLookThumbnailing
import UniformTypeIdentifiers
import UpkeepCore

enum AttachmentError: LocalizedError {
    case unsupported
    case unreadable

    var errorDescription: String? {
        switch self {
        case .unsupported: return "Formato non supportato: si possono allegare PDF e immagini."
        case .unreadable: return "Il file non è leggibile."
        }
    }
}

/// Attachment files on disk (Application Support/Upkeep/Attachments/<id>.<ext>)
/// and their preparation (image downscaling, scans to PDF).
enum AttachmentFiles {
    static var directory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Upkeep", isDirectory: true)
            .appendingPathComponent("Attachments", isDirectory: true)
    }

    static func url(for attachment: Attachment) -> URL {
        directory.appendingPathComponent(attachment.fileName)
    }

    static func exists(_ attachment: Attachment) -> Bool {
        FileManager.default.fileExists(atPath: url(for: attachment).path)
    }

    /// Writes the file of a new attachment and returns its record.
    static func store(_ data: Data, fileExtension: String, name: String, kind: AttachmentKind,
                      assetID: String, operationID: String?) throws -> Attachment {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let attachment = Attachment(assetID: assetID, operationID: operationID, kind: kind, name: name,
                                    fileExtension: fileExtension, byteSize: data.count, addedOn: .today())
        try data.write(to: url(for: attachment), options: .atomic)
        return attachment
    }

    /// Removes files no longer referenced by the data (deleted attachments, after the undo window).
    static func sweep(keeping names: Set<String>) {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(atPath: directory.path) else { return }
        for name in files where !names.contains(name) {
            try? fm.removeItem(at: directory.appendingPathComponent(name))
        }
    }

    /// Contents of the given attachment files, for the full backup.
    static func contents(of names: Set<String>) -> [String: Data] {
        var result: [String: Data] = [:]
        for name in names {
            if let data = try? Data(contentsOf: directory.appendingPathComponent(name)) { result[name] = data }
        }
        return result
    }

    // MARK: - Preview

    /// A copy of the file with a readable name (QuickLook shows the file name as title).
    static func previewURL(for attachment: Attachment) -> URL {
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent("Preview", isDirectory: true)
            .appendingPathComponent(attachment.id, isDirectory: true)
        let clean = attachment.name
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let target = folder.appendingPathComponent((clean.isEmpty ? "Allegato" : clean) + "." + attachment.fileExtension)
        if fm.fileExists(atPath: target.path) { return target }
        try? fm.removeItem(at: folder)
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let source = url(for: attachment)
        if (try? fm.linkItem(at: source, to: target)) == nil {
            try? fm.copyItem(at: source, to: target)
        }
        return fm.fileExists(atPath: target.path) ? target : source
    }

    // MARK: - Staging (restore)

    static func makeStagingDirectory() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("Restore-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// Moves restored files into the attachments folder (replacing files with the same name).
    static func installStaged(from staging: URL) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        for name in try fm.contentsOfDirectory(atPath: staging.path) where BackupCodec.isSafeFileName(name) {
            let target = directory.appendingPathComponent(name)
            try? fm.removeItem(at: target)
            try fm.moveItem(at: staging.appendingPathComponent(name), to: target)
        }
        try? fm.removeItem(at: staging)
    }

    // MARK: - Preparation

    /// PDFs are kept as they are; images become a JPEG sized for documents.
    static func prepared(data: Data, fileName: String) throws -> (data: Data, fileExtension: String) {
        let ext = (fileName as NSString).pathExtension.lowercased()
        if ext == "pdf" || data.starts(with: Array("%PDF".utf8)) {
            return (data, "pdf")
        }
        if let type = UTType(filenameExtension: ext), !type.conforms(to: .image), !ext.isEmpty {
            throw AttachmentError.unsupported
        }
        guard let image = UIImage(data: data), let jpeg = jpeg(image) else { throw AttachmentError.unsupported }
        return (jpeg, "jpg")
    }

    /// JPEG at most 2000 px on the long side: readable when zoomed, ~200-500 KB.
    static func jpeg(_ image: UIImage, maxPixel: CGFloat = 2000, quality: CGFloat = 0.7) -> Data? {
        downscaled(image, maxPixel: maxPixel).jpegData(compressionQuality: quality)
    }

    static func downscaled(_ image: UIImage, maxPixel: CGFloat) -> UIImage {
        let w = image.size.width * image.scale, h = image.size.height * image.scale
        guard w > 0, h > 0 else { return image }
        let factor = min(1, maxPixel / max(w, h))
        let size = CGSize(width: (w * factor).rounded(), height: (h * factor).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            UIColor.white.setFill()
            UIRectFill(CGRect(origin: .zero, size: size))
            image.draw(in: CGRect(origin: .zero, size: size))
        }
    }

    /// Multi-page PDF from scanned pages (A4 width, JPEG-compressed pages).
    static func pdf(from pages: [UIImage]) -> Data {
        let pageWidth: CGFloat = 595
        let prepared: [UIImage] = pages.map { page in
            let small = downscaled(page, maxPixel: 2000)
            if let data = small.jpegData(compressionQuality: 0.6), let jpeg = UIImage(data: data) { return jpeg }
            return small
        }
        func rect(for image: UIImage) -> CGRect {
            let ratio = image.size.width > 0 ? image.size.height / image.size.width : 1.414
            return CGRect(x: 0, y: 0, width: pageWidth, height: (pageWidth * ratio).rounded())
        }
        let bounds = prepared.first.map(rect(for:)) ?? CGRect(x: 0, y: 0, width: 595, height: 842)
        return UIGraphicsPDFRenderer(bounds: bounds).pdfData { context in
            for image in prepared {
                let r = rect(for: image)
                context.beginPage(withBounds: r, pageInfo: [:])
                image.draw(in: r)
            }
        }
    }

    static func defaultName(_ prefix: String) -> String {
        "\(prefix) \(Fmt.date(.today()))"
    }
}

/// Cached QuickLook thumbnails.
enum Thumbnails {
    @MainActor private static let cache = NSCache<NSURL, UIImage>()

    @MainActor
    static func image(for url: URL, size: CGSize, scale: CGFloat) async -> UIImage? {
        if let cached = cache.object(forKey: url as NSURL) { return cached }
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let request = QLThumbnailGenerator.Request(fileAt: url, size: size, scale: scale, representationTypes: .thumbnail)
        guard let rep = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request) else { return nil }
        let image = rep.uiImage
        cache.setObject(image, forKey: url as NSURL)
        return image
    }
}
