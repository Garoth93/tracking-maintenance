import XCTest
@testable import UpkeepCore

final class AttachmentTests: XCTestCase {
    let today = DayDate(iso: "2026-11-22")!

    func sample() -> AppData {
        var d = Defaults.demo(today: today)
        let service = d.operations.first { $0.assetID == "demo.car" && $0.typeID == Defaults.OpID.service }!
        d.attachments = [
            Attachment(id: "a1", assetID: "demo.car", kind: .policy, name: "Polizza", fileExtension: "PDF", byteSize: 1000, addedOn: today),
            Attachment(id: "a2", assetID: "demo.car", operationID: service.id, kind: .invoice, name: "Fattura", fileExtension: "jpg", byteSize: 500, addedOn: today),
            Attachment(id: "a3", assetID: "demo.bike", kind: .warranty, name: "Garanzia", fileExtension: "pdf", byteSize: 10, addedOn: today)
        ]
        return d
    }

    func testQueriesAndFileNames() {
        let d = sample()
        XCTAssertEqual(d.documents(ofAsset: "demo.car").map(\.id), ["a1"])
        XCTAssertEqual(d.operationAttachments(ofAsset: "demo.car").map(\.id), ["a2"])
        XCTAssertEqual(d.attachments.first?.fileName, "a1.pdf")
        XCTAssertTrue(d.attachments.first!.isPDF)
        XCTAssertEqual(d.referencedFileNames, ["a1.pdf", "a2.jpg", "a3.pdf"])
        XCTAssertEqual(d.attachmentsByteSize, 1510)
    }

    func testCascadeOnDelete() {
        var d = sample()
        let opID = d.attachments[1].operationID!
        d.deleteOperation(id: opID)
        XCTAssertEqual(d.attachments.map(\.id), ["a1", "a3"])
        d.deleteAsset(id: "demo.car")
        XCTAssertEqual(d.attachments.map(\.id), ["a3"])
    }

    func testSetAttachmentsReplacesOnlyThatList() {
        var d = sample()
        let new = Attachment(id: "a4", assetID: "x", kind: .other, name: "N", fileExtension: "jpg", byteSize: 1, addedOn: today)
        d.setAttachments([new], assetID: "demo.car", operationID: nil)
        XCTAssertEqual(Set(d.attachments.map(\.id)), ["a2", "a3", "a4"])
        XCTAssertEqual(d.attachments.first { $0.id == "a4" }?.assetID, "demo.car")
    }

    func testBackupFormats() throws {
        let d = sample()
        let files: [String: Data] = ["a1.pdf": Data([1, 2, 3]), "a2.jpg": Data([4]), "orphan.jpg": Data([9]), "../evil": Data([0])]
        let full = try BackupCodec.encodeFull(data: d, files: files)
        let decoded = try BackupCodec.decode(full)
        XCTAssertEqual(decoded.data, d)
        XCTAssertEqual(decoded.files, ["a1.pdf": Data([1, 2, 3]), "a2.jpg": Data([4])])

        let plain = try JSONFileStore<AppData>.encoder.encode(d)
        let decodedPlain = try BackupCodec.decode(plain)
        XCTAssertEqual(decodedPlain.data, d)
        XCTAssertTrue(decodedPlain.files.isEmpty)

        // Older backups without attachments still load.
        var old = try JSONSerialization.jsonObject(with: plain) as! [String: Any]
        old.removeValue(forKey: "attachments")
        let oldData = try JSONSerialization.data(withJSONObject: old)
        XCTAssertTrue(try BackupCodec.decode(oldData).data.attachments.isEmpty)
        XCTAssertThrowsError(try BackupCodec.decode(Data("{}".utf8)))
    }

    func testSafeNamesAndSizes() {
        XCTAssertTrue(BackupCodec.isSafeFileName("abc.pdf"))
        XCTAssertFalse(BackupCodec.isSafeFileName("../x"))
        XCTAssertFalse(BackupCodec.isSafeFileName(".hidden"))
        XCTAssertEqual(BackupCodec.sizeText(350 * 1024), "350 KB")
        XCTAssertEqual(BackupCodec.sizeText(1_258_291), "1,2 MB")
    }
}
