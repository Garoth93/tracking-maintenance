import XCTest
@testable import UpkeepCore

final class IntervalOverrideTests: XCTestCase {
    let today = DayDate(iso: "2026-11-18")!

    func testOwnIntervalWinsForThatObjectOnly() {
        var d = Defaults.demo(today: today)
        // Insurance every 6 months only for the car: the explicit due date of the demo op is cleared.
        let opIndex = d.operations.firstIndex { $0.assetID == "demo.car" && $0.typeID == Defaults.OpID.insurance }!
        d.operations[opIndex].dueDate = nil
        let opDate = d.operations[opIndex].date
        d.setInterval(Interval(months: 6), typeID: Defaults.OpID.insurance, assetID: "demo.car")
        XCTAssertTrue(d.hasOwnInterval(typeID: Defaults.OpID.insurance, assetID: "demo.car"))
        XCTAssertEqual(d.interval(typeID: Defaults.OpID.insurance, assetID: "demo.car").months, 6)
        XCTAssertEqual(d.interval(typeID: Defaults.OpID.insurance, assetID: "demo.bike").months, 12)
        let dl = d.deadlines(today: today).first { $0.assetID == "demo.car" && $0.typeID == Defaults.OpID.insurance }!
        XCTAssertEqual(dl.dueDate, opDate.adding(months: 6))
        // An empty own interval disables the deadline for that object.
        d.setInterval(Interval(), typeID: Defaults.OpID.tax, assetID: "demo.car")
        XCTAssertFalse(d.deadlines(today: today).contains { $0.assetID == "demo.car" && $0.typeID == Defaults.OpID.tax })
        d.setInterval(nil, typeID: Defaults.OpID.tax, assetID: "demo.car")
        XCTAssertTrue(d.deadlines(today: today).contains { $0.assetID == "demo.car" && $0.typeID == Defaults.OpID.tax })
    }

    func testOldAssetJSONDecodes() throws {
        let json = #"{"id":"x","typeID":"t","name":"X","notes":"","initialMeter":5,"attributes":{},"createdOn":"2026-01-01","archived":false,"order":0}"#
        let a = try JSONFileStore<Asset>.decoder.decode(Asset.self, from: Data(json.utf8))
        XCTAssertTrue(a.intervalOverrides.isEmpty)
        XCTAssertNil(a.season)
        XCTAssertNil(a.shape)
        var b = a
        b.intervalOverrides["op"] = Interval(months: 6)
        b.season = .winter
        b.shape = "clover4"
        let round = try JSONFileStore<Asset>.decoder.decode(Asset.self, from: JSONFileStore<Asset>.encoder.encode(b))
        XCTAssertEqual(round, b)
    }

    func testDeletingTypeClearsOverrides() {
        var d = Defaults.demo(today: today)
        d.setInterval(Interval(months: 3), typeID: Defaults.OpID.battery, assetID: "demo.car")
        XCTAssertNil(d.deleteOperationType(id: Defaults.OpID.battery))
        XCTAssertNil(d.asset("demo.car")?.intervalOverrides[Defaults.OpID.battery])
    }
}

final class ManualDeadlineTests: XCTestCase {
    let today = DayDate(iso: "2026-11-18")!

    func testTypeDeadlineWithoutPreviousOperation() {
        var d = Defaults.demo(today: today)
        d.saveReminder(Reminder(id: "r1", assetID: "demo.bike", typeID: Defaults.OpID.brakes,
                                dueDate: today.adding(days: 10), createdOn: today.adding(days: -20)))
        let dl = d.deadlines(today: today).first { $0.reminderID == "r1" }!
        XCTAssertEqual(dl.id, "rem|r1")
        XCTAssertEqual(dl.status, .soon)
        XCTAssertNil(dl.title)
        XCTAssertEqual(d.title(of: dl), "Freni")
        XCTAssertNil(dl.lastDate)
        XCTAssertEqual(dl.progress, 20.0 / 30.0, accuracy: 0.001)
        // Logging the operation closes it; the type has no interval → no deadline left.
        d.saveOperation(OperationRecord(assetID: "demo.bike", typeID: Defaults.OpID.brakes, date: today))
        XCTAssertTrue(d.reminders.isEmpty)
        XCTAssertFalse(d.deadlines(today: today).contains { $0.typeID == Defaults.OpID.brakes })
    }

    func testTypeDeadlineReplacesComputedOneUntilDone() {
        var d = Defaults.demo(today: today)
        // The bollo computed from the last payment is overdue; the user knows it expires in March.
        d.saveReminder(Reminder(id: "tax", assetID: "demo.car", typeID: Defaults.OpID.tax,
                                dueDate: DayDate(iso: "2027-03-31")!, createdOn: today))
        let taxes = d.deadlines(today: today).filter { $0.assetID == "demo.car" && $0.typeID == Defaults.OpID.tax }
        XCTAssertEqual(taxes.map(\.id), ["rem|tax"])
        XCTAssertEqual(taxes.first?.status, .ok)
        // An older operation (before the reminder) does not close it.
        d.saveOperation(OperationRecord(assetID: "demo.car", typeID: Defaults.OpID.tax, date: today.adding(days: -1)))
        XCTAssertEqual(d.reminders.count, 1)
        // Paying it does; the 12-month interval takes over.
        d.saveOperation(OperationRecord(assetID: "demo.car", typeID: Defaults.OpID.tax, date: DayDate(iso: "2027-03-20")!))
        XCTAssertTrue(d.reminders.isEmpty)
        let next = d.deadlines(today: today).first { $0.assetID == "demo.car" && $0.typeID == Defaults.OpID.tax }!
        XCTAssertEqual(next.dueDate?.iso, "2028-03-20")
    }

    func testTitledDeadlinesCoexistAndCascade() {
        var d = Defaults.demo(today: today)
        d.saveReminder(Reminder(id: "w1", assetID: "demo.car", typeID: Defaults.OpID.other, title: "Garanzia batteria",
                                dueDate: today.adding(days: 400), createdOn: today))
        d.saveReminder(Reminder(id: "w2", assetID: "demo.car", typeID: Defaults.OpID.other, title: "Estintore",
                                dueDate: today.adding(days: -2), createdOn: today.adding(days: -100)))
        let ids = Set(d.deadlines(today: today).compactMap(\.reminderID))
        XCTAssertEqual(ids, ["w1", "w2"])
        XCTAssertEqual(d.deadlines(today: today).first { $0.reminderID == "w2" }?.status, .overdue)
        XCTAssertEqual(d.title(of: d.deadlines(today: today).first { $0.reminderID == "w1" }!), "Garanzia batteria")
        // A titled one is not closed by an operation of its type.
        d.saveOperation(OperationRecord(assetID: "demo.car", typeID: Defaults.OpID.other, date: today))
        XCTAssertEqual(d.reminders.count, 2)
        // Meter-based manual deadline.
        d.saveReminder(Reminder(id: "km", assetID: "demo.car", typeID: Defaults.OpID.brakes, dueMeter: 47000,
                                createdOn: today, startMeter: 46000))
        let km = d.deadlines(today: today).first { $0.reminderID == "km" }!
        XCTAssertEqual(km.meterLeft, 200)
        XCTAssertEqual(km.progress, 0.8, accuracy: 0.001)
        XCTAssertNotNil(d.deleteOperationType(id: Defaults.OpID.other))
        d.deleteAsset(id: "demo.car")
        XCTAssertTrue(d.reminders.isEmpty)
    }

    func testOnlyOneTypeDeadlinePerType() {
        var d = Defaults.demo(today: today)
        d.saveReminder(Reminder(assetID: "demo.ski", typeID: Defaults.OpID.wax, dueDate: today, createdOn: today))
        d.saveReminder(Reminder(assetID: "demo.ski", typeID: Defaults.OpID.wax, dueDate: today.adding(days: 5), createdOn: today))
        XCTAssertEqual(d.reminders.count, 1)
        XCTAssertEqual(d.reminders.first?.dueDate, today.adding(days: 5))
    }

    func testPlansIncludeManualAndSeasonal() {
        var d = Defaults.demo(today: today)
        d.saveReminder(Reminder(id: "m", assetID: "demo.boiler", typeID: Defaults.OpID.boiler,
                                dueDate: today.adding(days: 20), createdOn: today))
        let plans = d.reminderPlans(today: today, daysBefore: 7)
        XCTAssertTrue(plans.contains { $0.id == "rem|m|before" && $0.day == today.adding(days: 13) })
        // Seasonal swap of the demo car is already overdue (15 Nov): no past reminders.
        XCTAssertFalse(plans.contains { $0.day < today })
        let october = DayDate(iso: "2026-10-20")!
        let early = d.reminderPlans(today: october, daysBefore: 7)
        XCTAssertTrue(early.contains { $0.id == "season|demo.car|winter|due" && $0.day.iso == "2026-11-15" })
        XCTAssertTrue(early.contains { $0.id == "season|demo.car|winter|before" && $0.day.iso == "2026-11-08" })
    }
}

final class SeasonalTests: XCTestCase {
    func phase(_ iso: String) -> ItalianTyreRule.Phase { ItalianTyreRule.phase(on: DayDate(iso: iso)!) }

    func testItalianRulePhases() {
        XCTAssertEqual(phase("2026-11-18").target, .winter)
        XCTAssertEqual(phase("2026-11-18").due.iso, "2026-11-15")
        XCTAssertEqual(phase("2027-02-01").due.iso, "2026-11-15")
        XCTAssertEqual(phase("2026-10-15").windowStart.iso, "2026-10-15")
        XCTAssertEqual(phase("2026-10-14").target, .summer)
        XCTAssertEqual(phase("2027-04-15").target, .summer)
        XCTAssertEqual(phase("2027-04-15").due.iso, "2027-05-15")
        XCTAssertEqual(phase("2027-04-14").target, .winter)
    }

    func testSeasonGuessedFromName() {
        let d = Defaults.demo(today: DayDate(iso: "2026-11-18")!)
        let date = DayDate(iso: "2026-01-01")!
        XCTAssertEqual(d.season(of: Asset(typeID: "t", name: "Ruote invernali", createdOn: date)), .winter)
        XCTAssertEqual(d.season(of: Asset(typeID: "t", name: "RUOTE ESTIVE", createdOn: date)), .summer)
        XCTAssertEqual(d.season(of: Asset(typeID: "t", name: "Gomme 4 stagioni", createdOn: date)), .allSeason)
        XCTAssertNil(d.season(of: Asset(typeID: "t", name: "Cerchi", createdOn: date)))
        XCTAssertEqual(d.season(of: Asset(typeID: "t", name: "Ruote invernali", createdOn: date, season: .summer)), .summer)
    }

    func testSwapSuggestedAndDone() {
        let today = DayDate(iso: "2026-11-18")!
        var d = Defaults.demo(today: today)
        let swaps = d.seasonalSwaps(today: today)
        XCTAssertEqual(swaps.count, 1)
        let s = swaps[0]
        XCTAssertEqual(s.hostID, "demo.car")
        XCTAssertEqual(s.target, .winter)
        XCTAssertEqual(s.mountedIDs, ["demo.summer"])
        XCTAssertEqual(s.candidateIDs, ["demo.winter"])
        XCTAssertEqual(s.status, .overdue)
        XCTAssertEqual(s.daysLeft, -3)
        XCTAssertEqual(d.worstStatus(of: "demo.car", today: today), .overdue)
        // In late October it is only "a breve".
        XCTAssertEqual(d.seasonalSwaps(today: DayDate(iso: "2026-10-20")!).first?.status, .soon)
        // In summer with the summer tyres on: nothing to do.
        XCTAssertTrue(d.seasonalSwaps(today: DayDate(iso: "2026-07-01")!).isEmpty)

        d.performSwap(componentID: "demo.winter", on: "demo.car", date: today, hostMeter: nil,
                      operation: OperationRecord(assetID: "demo.car", typeID: Defaults.OpID.tyreSwap, date: today, meter: 46800, cost: 40))
        XCTAssertTrue(d.seasonalSwaps(today: today).isEmpty)
        XCTAssertEqual(d.activeComponents(onHost: "demo.car").map(\.id), ["demo.winter"])
        XCTAssertTrue(d.operations.contains { $0.typeID == Defaults.OpID.tyreSwap && $0.date == today })
        // Next spring the opposite swap is suggested.
        XCTAssertEqual(d.seasonalSwaps(today: DayDate(iso: "2027-04-20")!).first?.target, .summer)

        var off = Defaults.demo(today: today)
        off.settings.seasonalTyres = false
        XCTAssertTrue(off.seasonalSwaps(today: today).isEmpty)
    }
}

final class ReportTests: XCTestCase {
    let today = DayDate(iso: "2026-11-18")!

    func testCarReport() {
        var d = Defaults.demo(today: today)
        d.attachments = [
            Attachment(id: "doc", assetID: "demo.car", kind: .policy, name: "Polizza TEST", fileExtension: "pdf", byteSize: 1, addedOn: today),
            Attachment(id: "inv", assetID: "demo.car", operationID: d.operations[1].id, kind: .invoice, name: "Fattura TEST", fileExtension: "jpg", byteSize: 1, addedOn: today)
        ]
        let r = d.maintenanceReport(assetID: "demo.car", today: today)!
        XCTAssertEqual(r.assetName, "Golf 8")
        XCTAssertEqual(r.unit, "km")
        XCTAssertEqual(r.operationsCount, d.operations(of: "demo.car").count)
        XCTAssertEqual(r.totalCost, d.totalCost(of: "demo.car"), accuracy: 0.001)
        XCTAssertEqual(r.years.reduce(0) { $0 + $1.total }, r.totalCost, accuracy: 0.001)
        XCTAssertEqual(r.years.map(\.year), r.years.map(\.year).sorted())
        let allRows = r.years.flatMap(\.rows)
        XCTAssertEqual(allRows.map(\.date), allRows.map(\.date).sorted())
        XCTAssertTrue(r.fields.contains { $0.name == "Targa" && $0.value == "GH 123 KL" })
        XCTAssertEqual(r.distance, 46800 - 12000)
        XCTAssertEqual(r.mountTitle, "Componenti montati")
        XCTAssertEqual(r.mounts.count, 3)
        XCTAssertEqual(r.mounts.last?.to, nil)
        XCTAssertFalse(r.deadlines.isEmpty)
        XCTAssertEqual(r.attachments.map(\.id), ["doc", "inv"])
        XCTAssertTrue(allRows.contains { $0.details.contains("Officina: Officina Rossi") })
        XCTAssertEqual(allRows.first { $0.details.contains("Filtri olio") }?.attachments, 1)

        let year = d.maintenanceReport(assetID: "demo.car", today: today, year: today.year)!
        XCTAssertTrue(year.years.allSatisfy { $0.year == today.year })
        XCTAssertNil(year.costPerUnit)
        XCTAssertNil(d.maintenanceReport(assetID: "missing", today: today))
    }

    func testComponentReport() {
        let d = Defaults.demo(today: today)
        let r = d.maintenanceReport(assetID: "demo.winter", today: today)!
        XCTAssertEqual(r.mountTitle, "Montaggi")
        XCTAssertEqual(r.mounts.map(\.name), ["Golf 8"])
        XCTAssertEqual(r.mounts.first?.distance, 8000)
        XCTAssertTrue(r.fields.contains { $0.name == "Stagione" && $0.value == "Invernali" })
    }
}
