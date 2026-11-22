import Foundation
import Observation
import UpkeepCore

/// Automatic backup into a folder chosen by the user (e.g. iCloud Drive/Upkeep).
/// Works without iCloud entitlements: the folder is reached through a
/// security-scoped bookmark from the document picker.
///
/// Folder layout:
///   upkeep-backup.json            latest data
///   Storico/upkeep-YYYY-MM-DD.json last state of each day (14 kept)
///   Allegati/<id>.<ext>            attachment files (copied once, never changed)
@MainActor
@Observable
final class AutoBackup {
    nonisolated static let dataFileName = "upkeep-backup.json"
    nonisolated static let attachmentsFolder = "Allegati"
    nonisolated static let historyFolder = "Storico"

    private(set) var folderName: String?
    private(set) var lastBackup: Date?
    private(set) var lastError: String?
    private(set) var isRunning = false

    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private let defaults = UserDefaults.standard
    nonisolated private static let bookmarkKey = "autoBackup.bookmark"
    nonisolated private static let nameKey = "autoBackup.folderName"
    nonisolated private static let lastKey = "autoBackup.last"

    init() {
        folderName = defaults.string(forKey: Self.nameKey)
        lastBackup = defaults.object(forKey: Self.lastKey) as? Date
    }

    var isEnabled: Bool { folderName != nil }

    /// Stores the folder picked by the user and runs a first backup.
    func setFolder(_ url: URL, data: AppData) {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        do {
            let bookmark = try url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
            defaults.set(bookmark, forKey: Self.bookmarkKey)
            defaults.set(url.lastPathComponent, forKey: Self.nameKey)
            folderName = url.lastPathComponent
            lastError = nil
            run(data, delay: 0)
        } catch {
            lastError = "Impossibile usare la cartella: \(error.localizedDescription)"
        }
    }

    func disable() {
        task?.cancel()
        defaults.removeObject(forKey: Self.bookmarkKey)
        defaults.removeObject(forKey: Self.nameKey)
        folderName = nil
        lastError = nil
        isRunning = false
    }

    /// Called after every change: waits a few seconds so quick edits produce one backup.
    func schedule(_ data: AppData) {
        guard isEnabled else { return }
        run(data, delay: 4)
    }

    func run(_ data: AppData, delay: Double = 0) {
        guard let bookmark = defaults.data(forKey: Self.bookmarkKey) else { return }
        task?.cancel()
        task = Task { [weak self] in
            if delay > 0 {
                try? await Task.sleep(for: .seconds(delay))
                if Task.isCancelled { return }
            }
            self?.isRunning = true
            let result = await Task.detached(priority: .utility) { () -> Result<Data?, Error> in
                do {
                    return .success(try AutoBackup.write(bookmark: bookmark, data: data))
                } catch {
                    return .failure(error)
                }
            }.value
            guard let self else { return }
            self.isRunning = false
            switch result {
            case .success(let refreshed):
                if let refreshed { self.defaults.set(refreshed, forKey: Self.bookmarkKey) }
                let now = Date()
                self.lastBackup = now
                self.lastError = nil
                self.defaults.set(now, forKey: Self.lastKey)
            case .failure(let error):
                self.lastError = error.localizedDescription
            }
        }
    }

    /// Writes the backup; returns a refreshed bookmark when the old one was stale.
    nonisolated static func write(bookmark: Data, data: AppData) throws -> Data? {
        var stale = false
        let folder = try URL(resolvingBookmarkData: bookmark, options: [], relativeTo: nil, bookmarkDataIsStale: &stale)
        let access = folder.startAccessingSecurityScopedResource()
        defer { if access { folder.stopAccessingSecurityScopedResource() } }

        let json = try JSONFileStore<AppData>.encoder.encode(data)
        let sourceDir = AttachmentFiles.directory
        let names = data.referencedFileNames
        let today = DayDate.today().iso

        var coordinationError: NSError?
        var writeError: Error?
        NSFileCoordinator().coordinate(writingItemAt: folder, options: [], error: &coordinationError) { dir in
            do {
                let fm = FileManager.default
                try json.write(to: dir.appendingPathComponent(dataFileName), options: .atomic)

                let history = dir.appendingPathComponent(historyFolder, isDirectory: true)
                try fm.createDirectory(at: history, withIntermediateDirectories: true)
                try json.write(to: history.appendingPathComponent("upkeep-\(today).json"), options: .atomic)
                let snapshots = ((try? fm.contentsOfDirectory(atPath: history.path)) ?? [])
                    .filter { $0.hasPrefix("upkeep-") && $0.hasSuffix(".json") }
                    .sorted()
                for old in snapshots.dropLast(14) {
                    try? fm.removeItem(at: history.appendingPathComponent(old))
                }

                let attachments = dir.appendingPathComponent(attachmentsFolder, isDirectory: true)
                try fm.createDirectory(at: attachments, withIntermediateDirectories: true)
                let existing = Set((try? fm.contentsOfDirectory(atPath: attachments.path)) ?? [])
                for name in names where !existing.contains(name) {
                    let source = sourceDir.appendingPathComponent(name)
                    guard fm.fileExists(atPath: source.path) else { continue }
                    try fm.copyItem(at: source, to: attachments.appendingPathComponent(name))
                }
            } catch {
                writeError = error
            }
        }
        if let error = coordinationError ?? writeError { throw error }
        return stale ? try? folder.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) : nil
    }

    /// Reads a backup folder (picked by the user) and stages its attachment files.
    nonisolated static func readFolder(_ folder: URL) throws -> (data: AppData, staging: URL, files: Int) {
        let access = folder.startAccessingSecurityScopedResource()
        defer { if access { folder.stopAccessingSecurityScopedResource() } }
        let coordinator = NSFileCoordinator()

        var coordinationError: NSError?
        var raw: Data?
        var readError: Error?
        let dataURL = folder.appendingPathComponent(dataFileName)
        coordinator.coordinate(readingItemAt: dataURL, options: [], error: &coordinationError) { url in
            do { raw = try Data(contentsOf: url) } catch { readError = error }
        }
        if let error = coordinationError ?? readError { throw error }
        guard let raw else { throw AttachmentError.unreadable }
        let decoded = try BackupCodec.decode(raw)

        let staging = try AttachmentFiles.makeStagingDirectory()
        var count = 0
        for (name, contents) in decoded.files {
            try contents.write(to: staging.appendingPathComponent(name))
            count += 1
        }
        let attachments = folder.appendingPathComponent(attachmentsFolder, isDirectory: true)
        for name in decoded.data.referencedFileNames where BackupCodec.isSafeFileName(name) {
            let target = staging.appendingPathComponent(name)
            if FileManager.default.fileExists(atPath: target.path) { continue }
            var error: NSError?
            coordinator.coordinate(readingItemAt: attachments.appendingPathComponent(name), options: [], error: &error) { url in
                if (try? FileManager.default.copyItem(at: url, to: target)) != nil { count += 1 }
            }
        }
        return (decoded.data, staging, count)
    }
}
