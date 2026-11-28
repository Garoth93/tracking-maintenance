import Foundation

/// One backup in iCloud Drive: versioned JSON with all the app data
/// (objects, operations, deadlines' history, counter readings, components and
/// mountings, custom types, settings). Nothing secret lives in the app data.
/// Attachment records are included only when their files are backed up too.
public struct BackupFile: Codable, Equatable, Sendable {
    public static let currentVersion = 1
    public static let appID = "Upkeep"

    public var version: Int
    public var app: String
    public var exportedAt: Date
    public var includesAttachments: Bool
    public var data: AppData

    public init(data: AppData, exportedAt: Date, includeAttachments: Bool) {
        version = BackupFile.currentVersion
        app = BackupFile.appID
        self.exportedAt = exportedAt
        includesAttachments = includeAttachments
        var copy = data
        if !includeAttachments { copy.attachments = [] }
        self.data = copy
    }

    enum CodingKeys: String, CodingKey {
        case version, app, exportedAt, includesAttachments, data
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 1
        app = try c.decodeIfPresent(String.self, forKey: .app) ?? BackupFile.appID
        exportedAt = try c.decodeIfPresent(Date.self, forKey: .exportedAt) ?? Date(timeIntervalSince1970: 0)
        includesAttachments = try c.decodeIfPresent(Bool.self, forKey: .includesAttachments) ?? false
        data = try c.decode(AppData.self, forKey: .data)
    }

    public func encoded() throws -> Data {
        try JSONFileStore<BackupFile>.encoder.encode(self)
    }

    /// Accepts an iCloud backup or any other Upkeep backup file (wrapped).
    public static func decode(_ raw: Data) throws -> BackupFile {
        let decoder = JSONFileStore<BackupFile>.decoder
        if let file = try? decoder.decode(BackupFile.self, from: raw), file.app == appID {
            return file
        }
        let other = try BackupCodec.decode(raw)
        return BackupFile(data: other.data, exportedAt: Date(timeIntervalSince1970: 0), includeAttachments: true)
    }

    /// Data to install when restoring. A backup without attachments keeps the
    /// current attachments that still belong to restored objects/operations.
    public func restoredData(current: AppData) -> AppData {
        guard !includesAttachments else { return data }
        var result = data
        let assets = Set(data.assets.map(\.id))
        let operations = Set(data.operations.map(\.id))
        result.attachments = current.attachments.filter { a in
            assets.contains(a.assetID) && (a.operationID.map { operations.contains($0) } ?? true)
        }
        return result
    }
}

/// Automatic backups in iCloud Drive: shared container
/// `iCloud.com.garoth93.backup`, sub-folder "Upkeep", visible in the Files app
/// as iCloud Drive › Backup › Upkeep.
///
/// Files: `Upkeep-backup-yyyy-MM-dd.json` (one per day, overwritten during the
/// day, the last `keepDaily` kept) plus `Upkeep-backup-latest.json`, and
/// `Allegati/<id>.<ext>` when attachments are backed up (files never change).
public enum CloudBackupPlan {
    public static let containerID = "iCloud.com.garoth93.backup"
    public static let folderName = "Upkeep"
    public static let attachmentsFolder = "Allegati"
    public static let latestName = "Upkeep-backup-latest.json"
    public static let prefix = "Upkeep-backup-"
    public static let keepDaily = 30

    public struct Entry: Equatable, Sendable, Identifiable {
        public var id: String { name }
        public var name: String
        /// Day of the backup (nil for "latest").
        public var day: DayDate?
        public var isLatest: Bool { day == nil }
    }

    public static func dailyName(for day: DayDate) -> String {
        "\(prefix)\(day.iso).json"
    }

    /// iCloud placeholder of a file not downloaded yet: ".name.json.icloud".
    public static func realName(_ fileName: String) -> String {
        guard fileName.hasPrefix("."), fileName.hasSuffix(".icloud") else { return fileName }
        return String(fileName.dropFirst().dropLast(".icloud".count))
    }

    /// Backups found in the folder, newest first ("latest" on top).
    public static func entries(fromFileNames names: [String]) -> [Entry] {
        var latest: Entry?
        var daily: [Entry] = []
        for raw in Set(names.map(realName)) {
            if raw == latestName {
                latest = Entry(name: raw, day: nil)
            } else if raw.hasPrefix(prefix), raw.hasSuffix(".json") {
                let stamp = String(raw.dropFirst(prefix.count).dropLast(5))
                if let d = DayDate(iso: stamp) { daily.append(Entry(name: raw, day: d)) }
            }
        }
        daily.sort { $0.day! > $1.day! }
        return (latest.map { [$0] } ?? []) + daily
    }

    /// Daily files beyond the newest `keep`.
    public static func namesToPrune(_ names: [String], keep: Int = keepDaily) -> [String] {
        let daily = entries(fromFileNames: names).filter { !$0.isLatest }
        return daily.count > keep ? daily[keep...].map(\.name) : []
    }

    /// Attachment files still to upload (the folder may list iCloud placeholders).
    public static func attachmentsToUpload(_ wanted: Set<String>, existing: [String]) -> [String] {
        let present = Set(existing.map(realName))
        return wanted.subtracting(present).filter(BackupCodec.isSafeFileName).sorted()
    }

    /// Fingerprint of what a backup contains, not of when it was made:
    /// an unchanged fingerprint means no new backup is needed.
    public static func fingerprint(_ backup: BackupFile) -> String {
        var b = backup
        b.exportedAt = Date(timeIntervalSince1970: 0)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(b) else { return "" }
        var h: UInt64 = 0xcbf29ce484222325
        for byte in data {
            h ^= UInt64(byte)
            h = h &* 0x100000001b3
        }
        return String(h, radix: 16) + "-" + String(data.count)
    }
}
