import Foundation

/// Content of the "Libretto di manutenzione" of one object, ready to be laid
/// out as PDF by the app. Pure data: computed and tested here.
public struct MaintenanceReport: Equatable, Sendable {
    public struct Field: Equatable, Sendable {
        public let name: String
        public let value: String
    }

    public struct Row: Equatable, Sendable {
        public let date: DayDate
        public let title: String
        public let meter: Double?
        public let cost: Double?
        /// Custom fields, next deadline and notes in one line.
        public let details: String
        public let attachments: Int
    }

    public struct Year: Equatable, Sendable {
        public let year: Int
        public let rows: [Row]
        public let total: Double
    }

    public struct DeadlineLine: Equatable, Sendable {
        public let title: String
        public let status: DueStatus
        public let due: String
    }

    public struct MountLine: Equatable, Sendable {
        public let name: String
        public let from: DayDate
        public let to: DayDate?
        public let distance: Double
    }

    public let assetName: String
    public let typeName: String
    public let color: String
    public let icon: String
    public let unit: String
    public let generatedOn: DayDate
    /// nil = whole history.
    public let year: Int?
    public let fields: [Field]
    public let notes: String
    public let createdOn: DayDate
    public let initialMeter: Double
    public let currentMeter: Double
    public let totalCost: Double
    public let operationsCount: Int
    public let costPerUnit: Double?
    public let deadlines: [DeadlineLine]
    /// For a host: components mounted on it; for a component: where it was mounted.
    public let mountTitle: String
    public let mounts: [MountLine]
    /// Oldest first, like a paper service book.
    public let years: [Year]
    public let costByYear: [YearCost]
    public let costByType: [CostSlice]
    /// Documents of the object, then attachments of the included operations.
    public let attachments: [Attachment]

    public var distance: Double { Swift.max(0, currentMeter - initialMeter) }
}

extension AppData {
    public func maintenanceReport(assetID: String, today: DayDate, year: Int? = nil) -> MaintenanceReport? {
        guard let asset = asset(assetID) else { return nil }
        let type = type(of: asset)
        let unit = unit(of: assetID)
        let ops = operations
            .filter { $0.assetID == assetID && (year == nil || $0.date.year == year) }
            .sorted { $0.date != $1.date ? $0.date < $1.date : ($0.meter ?? 0) < ($1.meter ?? 0) }

        var fields: [MaintenanceReport.Field] = []
        for f in type?.fields ?? [] {
            if let v = asset.attributes[f.id], !v.isEmpty { fields.append(.init(name: f.name, value: v)) }
        }
        if isComponent(asset), let s = season(of: asset) { fields.append(.init(name: "Stagione", value: s.label)) }

        func row(_ o: OperationRecord) -> MaintenanceReport.Row {
            let opType = operationType(o.typeID)
            var parts: [String] = []
            for f in opType?.fields ?? [] {
                if let v = o.attributes[f.id], !v.isEmpty { parts.append("\(f.name): \(v)") }
            }
            if let due = o.dueDate { parts.append("scadenza \(Fmt.date(due))") }
            if let dm = o.dueMeter { parts.append("prossima a \(Fmt.meter(dm, unit: unit))") }
            if !o.notes.isEmpty { parts.append(o.notes) }
            return .init(date: o.date, title: opType?.name ?? "Operazione", meter: o.meter, cost: o.cost,
                         details: parts.joined(separator: " · "),
                         attachments: attachments.filter { $0.operationID == o.id }.count)
        }
        var years: [MaintenanceReport.Year] = []
        for y in Array(Set(ops.map(\.date.year))).sorted() {
            let rows = ops.filter { $0.date.year == y }.map(row)
            years.append(.init(year: y, rows: rows, total: rows.reduce(0) { $0 + ($1.cost ?? 0) }))
        }

        let deadlineLines = deadlines(today: today, assetID: assetID).map { d -> MaintenanceReport.DeadlineLine in
            var due: [String] = []
            if let date = d.dueDate { due.append(Fmt.date(date)) }
            if let m = d.dueMeter { due.append(Fmt.meter(m, unit: d.unit)) }
            if d.dueDate == nil, let est = d.estimatedMeterDate { due.append("stimata \(Fmt.date(est))") }
            return .init(title: title(of: d), status: d.status, due: due.joined(separator: " o "))
        }

        let component = isComponent(asset)
        let mountList = (component ? mountings(ofComponent: assetID) : mountings(onHost: assetID))
            .sorted { $0.startDate < $1.startDate }
            .map { m -> MaintenanceReport.MountLine in
                let other = component ? m.hostID : m.componentID
                return .init(name: self.asset(other)?.name ?? "—", from: m.startDate, to: m.endDate, distance: distance(of: m))
            }

        let opIDs = Set(ops.map(\.id))
        let files = documents(ofAsset: assetID)
            + operationAttachments(ofAsset: assetID).filter { opIDs.contains($0.operationID ?? "") }.reversed()

        let report = expenseReport(year: year, assetID: assetID)
        return MaintenanceReport(
            assetName: asset.name,
            typeName: type?.name ?? "Oggetto",
            color: color(of: asset),
            icon: icon(of: asset),
            unit: unit,
            generatedOn: today,
            year: year,
            fields: fields,
            notes: asset.notes,
            createdOn: asset.createdOn,
            initialMeter: asset.initialMeter,
            currentMeter: meter(of: assetID),
            totalCost: ops.reduce(0) { $0 + ($1.cost ?? 0) },
            operationsCount: ops.count,
            costPerUnit: year == nil ? costPerUnit(of: assetID) : nil,
            deadlines: deadlineLines,
            mountTitle: component ? "Montaggi" : "Componenti montati",
            mounts: mountList,
            years: years,
            costByYear: report.byYear,
            costByType: report.byType,
            attachments: Array(files)
        )
    }
}
