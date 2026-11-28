import XCTest
@testable import UpkeepCore

final class CloudBackupTests: XCTestCase {
    let today = DayDate(iso: "2026-11-28")!

    func dataWithAttachments() -> AppData {
        var d = Defaults.demo(today: today)
        let op = d.operations.first { $0.assetID == "demo.car" }!
        d.attachments = [
            Attachment(id: "doc", assetID: "demo.car", kind: .policy, name: "Polizza TEST", fileExtension: "pdf", byteSize: 10, addedOn: today),
            Attachment(id: "inv", assetID: "demo.car", operationID: op.id, kind: .invoice, name: "Fattura TEST", fileExtension: "jpg", byteSize: 5, addedOn: today)
        ]
        return d
    }

    func testSettingsDefaultsAndOldFiles() throws {
        XCTAssertTrue(AppSettings().iCloudBackup)
        XCTAssertFalse(AppSettings().iCloudBackupAttachments)
        let old = try JSONFileStore<AppSettings>.decoder.decode(AppSettings.self, from: Data(#"{"theme":"dark"}"#.utf8))
        XCTAssertTrue(old.iCloudBackup)
        XCTAssertFalse(old.iCloudBackupAttachments)
    }

    func testBackupFileRoundTripAndVersion() throws {
        let d = dataWithAttachments()
        let file = BackupFile(data: d, exportedAt: Date(timeIntervalSince1970: 1_800_000_000), includeAttachments: true)
        let raw = try file.encoded()
        let json = try JSONSerialization.jsonObject(with: raw) as! [String: Any]
        XCTAssertEqual(json["version"] as? Int, 1)
        XCTAssertEqual(json["app"] as? String, "Upkeep")
        XCTAssertEqual(try BackupFile.decode(raw), file)
        // The app's import reads it too.
        XCTAssertEqual(try BackupCodec.decode(raw).data, d)
    }

    func testAttachmentsExcludedByDefaultAndKeptOnRestore() throws {
        let current = dataWithAttachments()
        let file = BackupFile(data: current, exportedAt: Date(), includeAttachments: false)
        XCTAssertTrue(file.data.attachments.isEmpty)
        XCTAssertFalse(file.includesAttachments)
        // Restoring keeps the local attachments of objects/operations that still exist…
        XCTAssertEqual(file.restoredData(current: current).attachments.map(\.id), ["doc", "inv"])
        // …and drops those whose object is not in the backup.
        var other = file
        other.data.deleteAsset(id: "demo.car")
        XCTAssertTrue(other.restoredData(current: current).attachments.isEmpty)
        // A backup with attachments installs its own list.
        let full = BackupFile(data: current, exportedAt: Date(), includeAttachments: true)
        var changed = current
        changed.attachments = []
        XCTAssertEqual(full.restoredData(current: changed).attachments.count, 2)
    }

    func testWrapsOtherFormats() throws {
        let d = dataWithAttachments()
        let plain = try JSONFileStore<AppData>.encoder.encode(d)
        let wrapped = try BackupFile.decode(plain)
        XCTAssertEqual(wrapped.data, d)
        XCTAssertTrue(wrapped.includesAttachments)
        XCTAssertThrowsError(try BackupFile.decode(Data("{}".utf8)))
    }

    func testNamesEntriesAndPruning() {
        XCTAssertEqual(CloudBackupPlan.dailyName(for: today), "Upkeep-backup-2026-11-28.json")
        XCTAssertEqual(CloudBackupPlan.realName(".Upkeep-backup-latest.json.icloud"), "Upkeep-backup-latest.json")
        var names = ["Upkeep-backup-latest.json", ".Upkeep-backup-2026-11-27.json.icloud", "altro.txt", "Upkeep-backup-xx.json"]
        for i in 0..<35 { names.append(CloudBackupPlan.dailyName(for: today.adding(days: -i))) }
        let entries = CloudBackupPlan.entries(fromFileNames: names)
        XCTAssertTrue(entries[0].isLatest)
        XCTAssertEqual(entries[1].day, today)
        XCTAssertEqual(entries.count, 36)
        let pruned = CloudBackupPlan.namesToPrune(names)
        XCTAssertEqual(pruned.count, 5)
        XCTAssertEqual(pruned.first, CloudBackupPlan.dailyName(for: today.adding(days: -30)))
        XCTAssertFalse(pruned.contains("Upkeep-backup-latest.json"))
    }

    func testAttachmentsToUpload() {
        let todo = CloudBackupPlan.attachmentsToUpload(["a.pdf", "b.jpg", "c.jpg", "../x"], existing: ["a.pdf", ".b.jpg.icloud"])
        XCTAssertEqual(todo, ["c.jpg"])
    }

    func testFingerprintIgnoresTimeButNotContent() {
        let d = dataWithAttachments()
        let a = BackupFile(data: d, exportedAt: Date(timeIntervalSince1970: 1), includeAttachments: false)
        let b = BackupFile(data: d, exportedAt: Date(timeIntervalSince1970: 999), includeAttachments: false)
        XCTAssertEqual(CloudBackupPlan.fingerprint(a), CloudBackupPlan.fingerprint(b))
        let withFiles = BackupFile(data: d, exportedAt: Date(timeIntervalSince1970: 1), includeAttachments: true)
        XCTAssertNotEqual(CloudBackupPlan.fingerprint(a), CloudBackupPlan.fingerprint(withFiles))
        var changed = d
        changed.addReading(assetID: "demo.car", date: today, value: 50000)
        XCTAssertNotEqual(CloudBackupPlan.fingerprint(a), CloudBackupPlan.fingerprint(BackupFile(data: changed, exportedAt: Date(timeIntervalSince1970: 1), includeAttachments: false)))
    }
}
