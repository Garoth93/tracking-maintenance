import Foundation

/// Label of an attached document.
public enum AttachmentKind: String, Codable, CaseIterable, Sendable {
    case invoice, policy, registration, certificate, warranty, photo, other

    public var label: String {
        switch self {
        case .invoice: return "Fattura"
        case .policy: return "Polizza"
        case .registration: return "Libretto"
        case .certificate: return "Certificato"
        case .warranty: return "Garanzia"
        case .photo: return "Foto"
        case .other: return "Altro"
        }
    }

    /// SF Symbol.
    public var icon: String {
        switch self {
        case .invoice: return "doc.text.fill"
        case .policy: return "shield.lefthalf.filled"
        case .registration: return "book.closed.fill"
        case .certificate: return "checkmark.seal.fill"
        case .warranty: return "rosette"
        case .photo: return "photo.fill"
        case .other: return "paperclip"
        }
    }
}

/// A file (PDF or image) attached to an object, or to one of its operations.
/// The file itself lives in the app's attachments folder as `fileName`.
public struct Attachment: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var assetID: String
    /// `nil`: document of the object (policy, registration…); otherwise the operation it belongs to.
    public var operationID: String?
    public var kind: AttachmentKind
    public var name: String
    /// "<id>.pdf" / "<id>.jpg": unique and never renamed.
    public var fileName: String
    public var byteSize: Int
    public var addedOn: DayDate

    public init(
        id: String = newID(),
        assetID: String,
        operationID: String? = nil,
        kind: AttachmentKind,
        name: String,
        fileExtension: String,
        byteSize: Int,
        addedOn: DayDate
    ) {
        self.id = id
        self.assetID = assetID
        self.operationID = operationID
        self.kind = kind
        self.name = name
        self.fileName = id + "." + fileExtension.lowercased()
        self.byteSize = byteSize
        self.addedOn = addedOn
    }

    public var fileExtension: String {
        fileName.split(separator: ".").last.map(String.init) ?? ""
    }

    public var isPDF: Bool { fileExtension == "pdf" }

    enum CodingKeys: String, CodingKey {
        case id, assetID, operationID, kind, name, fileName, byteSize, addedOn
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        assetID = try c.decode(String.self, forKey: .assetID)
        operationID = try c.decodeIfPresent(String.self, forKey: .operationID)
        kind = (try? c.decodeIfPresent(AttachmentKind.self, forKey: .kind)) ?? .other
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        fileName = try c.decode(String.self, forKey: .fileName)
        byteSize = try c.decodeIfPresent(Int.self, forKey: .byteSize) ?? 0
        addedOn = try c.decodeIfPresent(DayDate.self, forKey: .addedOn) ?? DayDate(dayNumber: 0)
    }
}

extension AppData {
    /// Documents of the object itself (not of its operations), newest first.
    public func documents(ofAsset assetID: String) -> [Attachment] {
        attachments.filter { $0.assetID == assetID && $0.operationID == nil }.sorted(by: Self.newestAttachment)
    }

    /// Attachments of the object's operations, newest operation first.
    public func operationAttachments(ofAsset assetID: String) -> [Attachment] {
        let dates = Dictionary(operations.filter { $0.assetID == assetID }.map { ($0.id, $0.date) }, uniquingKeysWith: { a, _ in a })
        return attachments
            .filter { $0.assetID == assetID && $0.operationID != nil }
            .sorted { a, b in
                let da = dates[a.operationID ?? ""] ?? a.addedOn, db = dates[b.operationID ?? ""] ?? b.addedOn
                return da != db ? da > db : Self.newestAttachment(a, b)
            }
    }

    public func attachments(ofOperation operationID: String) -> [Attachment] {
        attachments.filter { $0.operationID == operationID }.sorted(by: Self.newestAttachment)
    }

    static func newestAttachment(_ a: Attachment, _ b: Attachment) -> Bool {
        a.addedOn != b.addedOn ? a.addedOn > b.addedOn : a.id < b.id
    }

    /// Replaces the attachments of one object document list or one operation.
    public mutating func setAttachments(_ list: [Attachment], assetID: String, operationID: String?) {
        attachments.removeAll { $0.assetID == assetID && $0.operationID == operationID }
        attachments += list.map { a in
            var a = a
            a.assetID = assetID
            a.operationID = operationID
            return a
        }
    }

    public mutating func saveAttachment(_ attachment: Attachment) {
        if let i = attachments.firstIndex(where: { $0.id == attachment.id }) {
            attachments[i] = attachment
        } else {
            attachments.append(attachment)
        }
    }

    public mutating func deleteAttachment(id: String) {
        attachments.removeAll { $0.id == id }
    }

    /// File names referenced by the data (files not in this set can be removed).
    public var referencedFileNames: Set<String> { Set(attachments.map(\.fileName)) }

    public var attachmentsByteSize: Int { attachments.reduce(0) { $0 + $1.byteSize } }
}

/// Single-file backup with data and attachment files (base64 inside JSON).
public struct FullBackup: Codable, Sendable {
    public static let formatID = "upkeep-full-1"

    public var format: String
    public var data: AppData
    /// fileName → contents
    public var files: [String: Data]

    public init(data: AppData, files: [String: Data]) {
        format = FullBackup.formatID
        self.data = data
        self.files = files
    }
}

public enum BackupCodec {
    /// Reads a full backup (data + files), an iCloud backup (`BackupFile`) or a plain data backup.
    public static func decode(_ raw: Data) throws -> (data: AppData, files: [String: Data]) {
        let decoder = JSONFileStore<AppData>.decoder
        if let full = try? decoder.decode(FullBackup.self, from: raw), full.format == FullBackup.formatID {
            let wanted = full.data.referencedFileNames
            return (full.data, full.files.filter { wanted.contains($0.key) && isSafeFileName($0.key) })
        }
        if let file = try? decoder.decode(BackupFile.self, from: raw), file.app == BackupFile.appID {
            return (file.data, [:])
        }
        return (try decoder.decode(AppData.self, from: raw), [:])
    }

    public static func encodeFull(data: AppData, files: [String: Data]) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(FullBackup(data: data, files: files))
    }

    /// Attachment file names are "<id>.<ext>": reject anything that could leave the folder.
    public static func isSafeFileName(_ name: String) -> Bool {
        !name.isEmpty && !name.contains("/") && !name.contains("\\") && !name.hasPrefix(".") && name != ".."
    }

    /// "1,2 MB", "350 KB"
    public static func sizeText(_ bytes: Int) -> String {
        if bytes < 1024 * 1024 { return Fmt.number(Double(bytes) / 1024, decimals: 0) + " KB" }
        return Fmt.number(Double(bytes) / 1024 / 1024, decimals: 1) + " MB"
    }
}
