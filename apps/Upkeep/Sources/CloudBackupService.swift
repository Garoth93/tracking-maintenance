import Foundation
import Observation
import BackgroundTasks
import UpkeepCore

/// Automatic backups in iCloud Drive, shared container `iCloud.com.garoth93.backup`
/// › Documents › Upkeep (Files app: iCloud Drive › Backup › Upkeep).
/// One JSON per day plus "latest"; attachments in `Allegati/` only when enabled.
/// Written after changes (8 s later), when the app goes to background and from a
/// background refresh task. An empty app never overwrites the backups.
@MainActor
@Observable
final class CloudBackupService {
    nonisolated static let refreshTaskID = "com.garoth93.upkeep.backup"

    /// nil = not checked yet; false = iCloud off / not signed in / sideloaded build.
    private(set) var available: Bool?
    private(set) var isWorking = false
    private(set) var lastBackupAt: Date? = UserDefaults.standard.object(forKey: Keys.lastAt) as? Date
    private(set) var lastError: String?
    private(set) var entries: [CloudBackupPlan.Entry] = []

    @ObservationIgnored private var scheduled: Task<Void, Never>?

    private enum Keys {
        static let fingerprint = "cloudBackup.fingerprint"
        static let lastAt = "cloudBackup.lastAt"
        static let restoreOffered = "cloudBackup.restoreOffered"
    }

    // MARK: Folder

    /// Resolving the ubiquity container can block: always off the main thread.
    nonisolated static func folderURL() async -> URL? {
        await Task.detached(priority: .utility) { () -> URL? in
            guard let container = FileManager.default.url(forUbiquityContainerIdentifier: CloudBackupPlan.containerID) else { return nil }
            let folder = container.appendingPathComponent("Documents", isDirectory: true)
                .appendingPathComponent(CloudBackupPlan.folderName, isDirectory: true)
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            return folder
        }.value
    }

    func checkAvailability() async {
        available = await Self.folderURL() != nil
    }

    // MARK: Backup

    /// After a change: back up a few seconds later (many edits → one write).
    func schedule(_ data: AppData) {
        guard data.settings.iCloudBackup else { return }
        scheduled?.cancel()
        scheduled = Task { [weak self] in
            try? await Task.sleep(for: .seconds(8))
            guard !Task.isCancelled else { return }
            await self?.backup(data, force: false)
        }
    }

    /// Writes the backup if the content changed since the last one (or `force`).
    @discardableResult
    func backup(_ data: AppData, force: Bool) async -> Bool {
        guard force || data.settings.iCloudBackup else { return false }
        guard !data.assets.isEmpty else {
            if force { lastError = "Non c'è niente da salvare: l'app è vuota (i backup esistenti non vengono toccati)." }
            return false
        }
        let includeFiles = data.settings.iCloudBackupAttachments
        let now = Date()
        let file = BackupFile(data: data, exportedAt: now, includeAttachments: includeFiles)
        let fingerprint = CloudBackupPlan.fingerprint(file)
        if !force, fingerprint == UserDefaults.standard.string(forKey: Keys.fingerprint) { return false }
        guard let bytes = try? file.encoded() else { return false }

        isWorking = true
        defer { isWorking = false }
        guard let folder = await Self.folderURL() else {
            available = false
            if force { lastError = "iCloud Drive non disponibile: controlla l'accesso a iCloud e che iCloud Drive sia attivo." }
            return false
        }
        available = true
        let wanted = includeFiles ? data.referencedFileNames : []
        let day = DayDate.today()
        let error = await Task.detached(priority: .utility) { () -> String? in
            do {
                try Self.coordinatedWrite(bytes, to: folder.appendingPathComponent(CloudBackupPlan.dailyName(for: day)))
                try Self.coordinatedWrite(bytes, to: folder.appendingPathComponent(CloudBackupPlan.latestName))
                let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
                for name in CloudBackupPlan.namesToPrune(names) {
                    Self.coordinatedDelete(folder.appendingPathComponent(name))
                }
                if !wanted.isEmpty { try Self.uploadAttachments(wanted, to: folder) }
                return nil
            } catch {
                return error.localizedDescription
            }
        }.value
        if let error {
            lastError = "Backup su iCloud non riuscito: \(error)"
            return false
        }
        lastError = nil
        lastBackupAt = now
        UserDefaults.standard.set(now, forKey: Keys.lastAt)
        UserDefaults.standard.set(fingerprint, forKey: Keys.fingerprint)
        return true
    }

    /// Copies the attachment files not yet in `Allegati/` (files never change).
    nonisolated private static func uploadAttachments(_ wanted: Set<String>, to folder: URL) throws {
        let fm = FileManager.default
        let target = folder.appendingPathComponent(CloudBackupPlan.attachmentsFolder, isDirectory: true)
        try fm.createDirectory(at: target, withIntermediateDirectories: true)
        let existing = (try? fm.contentsOfDirectory(atPath: target.path)) ?? []
        for name in CloudBackupPlan.attachmentsToUpload(wanted, existing: existing) {
            let source = AttachmentFiles.directory.appendingPathComponent(name)
            guard let data = try? Data(contentsOf: source) else { continue }
            try coordinatedWrite(data, to: target.appendingPathComponent(name))
        }
    }

    nonisolated private static func coordinatedWrite(_ data: Data, to url: URL) throws {
        var coordinationError: NSError?
        var writeError: Error?
        NSFileCoordinator(filePresenter: nil).coordinate(writingItemAt: url, options: .forReplacing, error: &coordinationError) { target in
            do { try data.write(to: target, options: .atomic) } catch { writeError = error }
        }
        if let e = coordinationError ?? writeError { throw e }
    }

    nonisolated private static func coordinatedDelete(_ url: URL) {
        var error: NSError?
        NSFileCoordinator(filePresenter: nil).coordinate(writingItemAt: url, options: .forDeleting, error: &error) { target in
            try? FileManager.default.removeItem(at: target)
        }
    }

    /// Reads an iCloud file, downloading it first when it is only a placeholder.
    nonisolated private static func coordinatedRead(_ url: URL) async throws -> Data {
        try? FileManager.default.startDownloadingUbiquitousItem(at: url)
        for _ in 0..<60 {
            var coordinationError: NSError?
            var out: Data?
            NSFileCoordinator(filePresenter: nil).coordinate(readingItemAt: url, options: [], error: &coordinationError) { target in
                out = try? Data(contentsOf: target)
            }
            if let out { return out }
            try await Task.sleep(for: .milliseconds(500))
        }
        throw AttachmentError.unreadable
    }

    // MARK: Restore

    /// Backups in the iCloud folder, newest first.
    func refreshEntries() async {
        guard let folder = await Self.folderURL() else {
            available = false
            entries = []
            return
        }
        available = true
        let names = await Task.detached(priority: .userInitiated) {
            (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        }.value
        entries = CloudBackupPlan.entries(fromFileNames: names)
    }

    /// Downloads (if needed) and decodes a backup.
    func load(_ entry: CloudBackupPlan.Entry) async throws -> BackupFile {
        guard let folder = await Self.folderURL() else { throw AttachmentError.unreadable }
        let url = folder.appendingPathComponent(entry.name)
        let data = try await Task.detached(priority: .userInitiated) { () async throws -> Data in
            try await Self.coordinatedRead(url)
        }.value
        return try BackupFile.decode(data)
    }

    /// Replaces the app data with a backup (and downloads its attachment files).
    func restore(_ file: BackupFile, into store: AppStore) async {
        isWorking = true
        defer { isWorking = false }
        let newData = file.restoredData(current: store.data)
        var staging: URL?
        if file.includesAttachments, !newData.attachments.isEmpty, let folder = await Self.folderURL() {
            let names = newData.referencedFileNames
            staging = await Task.detached(priority: .userInitiated) { () async -> URL? in
                guard let dir = try? AttachmentFiles.makeStagingDirectory() else { return nil }
                let source = folder.appendingPathComponent(CloudBackupPlan.attachmentsFolder, isDirectory: true)
                for name in names where BackupCodec.isSafeFileName(name) {
                    // Files already on this iPhone don't need a download.
                    if FileManager.default.fileExists(atPath: AttachmentFiles.directory.appendingPathComponent(name).path) { continue }
                    if let data = try? await Self.coordinatedRead(source.appendingPathComponent(name)) {
                        try? data.write(to: dir.appendingPathComponent(name))
                    }
                }
                return dir
            }.value
        }
        store.restore(newData, staging: staging)
        // The restored content is what iCloud already has: no need to write it back.
        UserDefaults.standard.set(CloudBackupPlan.fingerprint(BackupFile(data: newData, exportedAt: Date(),
                                                                         includeAttachments: newData.settings.iCloudBackupAttachments)),
                                  forKey: Keys.fingerprint)
        lastError = nil
        store.showToast("Dati ripristinati da iCloud")
    }

    // MARK: First launch

    /// Empty app + backups in iCloud → guided restore (asked once).
    func shouldOfferRestore(appIsEmpty: Bool) async -> Bool {
        guard appIsEmpty, !UserDefaults.standard.bool(forKey: Keys.restoreOffered) else { return false }
        await refreshEntries()
        guard !entries.isEmpty else { return false }
        UserDefaults.standard.set(true, forKey: Keys.restoreOffered)
        return true
    }

    // MARK: Background refresh

    nonisolated static func scheduleBackgroundRefresh() {
        let request = BGAppRefreshTaskRequest(identifier: refreshTaskID)
        request.earliestBeginDate = Date().addingTimeInterval(6 * 3600)
        try? BGTaskScheduler.shared.submit(request)
    }

    /// Run by the `.backgroundTask(.appRefresh)` of the app scene.
    static func backgroundRefresh() async {
        let store = AppStore.shared
        await store.cloud.backup(store.data, force: false)
        scheduleBackgroundRefresh()
    }
}
