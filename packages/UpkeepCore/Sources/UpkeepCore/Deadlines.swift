import Foundation

public enum DueStatus: Int, Comparable, Sendable {
    case ok = 0
    case soon = 1
    case overdue = 2

    public static func < (lhs: DueStatus, rhs: DueStatus) -> Bool { lhs.rawValue < rhs.rawValue }

    public var label: String {
        switch self {
        case .ok: return "In regola"
        case .soon: return "A breve"
        case .overdue: return "Scaduta"
        }
    }
}

/// Where a deadline comes from.
public enum DeadlineSource: Equatable, Sendable {
    /// Latest operation of its type on the object (explicit due date/counter or interval).
    case operation(String)
    /// Deadline set by hand (`Reminder`).
    case reminder(String)
}

/// Next deadline of one operation type on one object.
public struct Deadline: Identifiable, Equatable, Sendable {
    /// "asset|type" for operation deadlines, "rem|<id>" for manual ones.
    public let id: String
    public let assetID: String
    public let typeID: String
    public let source: DeadlineSource
    /// Own title of a manual deadline (nil: use the operation type name).
    public let title: String?
    /// Date of the operation this deadline follows (nil for manual deadlines).
    public let lastDate: DayDate?
    public let lastMeter: Double?
    public let dueDate: DayDate?
    public let dueMeter: Double?
    public let currentMeter: Double
    public let unit: String
    /// Days from today to `dueDate` (negative when past).
    public let daysLeft: Int?
    /// Counter left to `dueMeter` (negative when past).
    public let meterLeft: Double?
    /// When `dueMeter` will probably be reached, from the average daily usage.
    public let estimatedMeterDate: DayDate?
    public let status: DueStatus
    /// 0…1 (or more when overdue): how much of the interval has passed.
    public let progress: Double

    public var lastOperationID: String? {
        if case .operation(let id) = source { return id }
        return nil
    }

    public var reminderID: String? {
        if case .reminder(let id) = source { return id }
        return nil
    }

    /// The earliest known or estimated date, for sorting.
    public var effectiveDate: DayDate? {
        switch (dueDate, estimatedMeterDate) {
        case let (a?, b?): return min(a, b)
        case let (a?, nil): return a
        case let (nil, b?): return b
        default: return nil
        }
    }
}

extension AppData {
    // MARK: Intervals

    /// Interval of an operation type for one object: the object's own one if set.
    public func interval(typeID: String, assetID: String) -> Interval {
        if let own = asset(assetID)?.intervalOverrides[typeID] { return own }
        return operationType(typeID)?.interval ?? Interval()
    }

    public func hasOwnInterval(typeID: String, assetID: String) -> Bool {
        asset(assetID)?.intervalOverrides[typeID] != nil
    }

    // MARK: Building

    /// Latest operation of each (object, type) pair.
    func latestOperations() -> [OperationRecord] {
        var latest: [String: OperationRecord] = [:]
        for op in operations {
            let key = op.assetID + "|" + op.typeID
            if let current = latest[key], !Self.newestFirst(op, current) { continue }
            latest[key] = op
        }
        return Array(latest.values)
    }

    public func deadline(for op: OperationRecord, today: DayDate) -> Deadline? {
        guard !op.noFollowUp, operationType(op.typeID) != nil else { return nil }
        let interval = interval(typeID: op.typeID, assetID: op.assetID)
        let dueDate: DayDate? = op.dueDate ?? interval.months.flatMap { $0 > 0 ? op.date.adding(months: $0) : nil }
        let dueMeter: Double? = op.dueMeter ?? {
            guard let step = interval.meter, step > 0, let start = op.meter else { return nil }
            return start + step
        }()
        guard dueDate != nil || dueMeter != nil else { return nil }
        return makeDeadline(
            id: op.assetID + "|" + op.typeID, assetID: op.assetID, typeID: op.typeID,
            source: .operation(op.id), title: nil,
            startDate: op.date, startMeter: op.meter, lastDate: op.date,
            dueDate: dueDate, dueMeter: dueMeter, fallbackSpan: interval.meter, today: today
        )
    }

    public func deadline(for reminder: Reminder, today: DayDate) -> Deadline? {
        guard reminder.dueDate != nil || reminder.dueMeter != nil else { return nil }
        return makeDeadline(
            id: "rem|" + reminder.id, assetID: reminder.assetID, typeID: reminder.typeID,
            source: .reminder(reminder.id), title: reminder.isTypeDeadline ? nil : reminder.title,
            startDate: reminder.createdOn, startMeter: reminder.startMeter, lastDate: nil,
            dueDate: reminder.dueDate, dueMeter: reminder.dueMeter, fallbackSpan: nil, today: today
        )
    }

    // swiftlint:disable:next function_parameter_count
    func makeDeadline(
        id: String, assetID: String, typeID: String, source: DeadlineSource, title: String?,
        startDate: DayDate, startMeter: Double?, lastDate: DayDate?,
        dueDate: DayDate?, dueMeter: Double?, fallbackSpan: Double?, today: DayDate
    ) -> Deadline {
        let current = meter(of: assetID)
        let daysLeft = dueDate.map { DayDate.daysBetween(today, $0) }
        let meterLeft = dueMeter.map { $0 - current }

        var estimated: DayDate?
        if let left = meterLeft, let rate = dailyRate(of: assetID), rate > 0 {
            let days = left / rate
            if days.isFinite, abs(days) < 365 * 30 { estimated = today.adding(days: Int(days.rounded(.down))) }
        }

        // Progress through the interval (time and counter, whichever is further).
        var progress = 0.0
        if let due = dueDate {
            let span = DayDate.daysBetween(startDate, due)
            let done = DayDate.daysBetween(startDate, today)
            progress = span > 0 ? Double(done) / Double(span) : (done >= 0 ? 1 : 0)
        }
        var meterSpan: Double?
        if let due = dueMeter {
            if let start = startMeter, due > start {
                meterSpan = due - start
            } else if let step = fallbackSpan, step > 0 {
                meterSpan = step
            }
            if let span = meterSpan, let left = meterLeft { progress = Swift.max(progress, 1 - left / span) }
        }
        progress = Swift.max(0, progress)

        var status = DueStatus.ok
        if (daysLeft ?? 1) < 0 || (meterLeft ?? 1) <= 0 {
            status = .overdue
        } else {
            let soonDays = settings.soonDays
            let soonByTime = (daysLeft.map { $0 <= soonDays } ?? false)
                || (estimated.map { DayDate.daysBetween(today, $0) <= soonDays } ?? false)
            let soonByMeter: Bool = {
                guard let left = meterLeft, let span = meterSpan, span > 0 else { return false }
                return left <= span * Double(settings.soonMeterPercent) / 100
            }()
            if soonByTime || soonByMeter { status = .soon }
        }

        return Deadline(
            id: id, assetID: assetID, typeID: typeID, source: source, title: title,
            lastDate: lastDate, lastMeter: startMeter,
            dueDate: dueDate, dueMeter: dueMeter, currentMeter: current, unit: unit(of: assetID),
            daysLeft: daysLeft, meterLeft: meterLeft, estimatedMeterDate: estimated,
            status: status, progress: progress
        )
    }

    /// All deadlines of non-archived objects, most urgent first. A manual deadline of a
    /// type replaces the one computed from that type's operations on the same object.
    public func deadlines(today: DayDate, assetID: String? = nil) -> [Deadline] {
        let visible = Set(assets.filter { !$0.archived }.map(\.id))
        func wanted(_ id: String) -> Bool { visible.contains(id) && (assetID == nil || id == assetID) }
        let manual = reminders.filter { wanted($0.assetID) }
        let replaced = Set(manual.filter(\.isTypeDeadline).map { $0.assetID + "|" + $0.typeID })
        let fromOperations = latestOperations()
            .filter { wanted($0.assetID) && !replaced.contains($0.assetID + "|" + $0.typeID) }
            .compactMap { deadline(for: $0, today: today) }
        let fromReminders = manual.compactMap { deadline(for: $0, today: today) }
        return (fromOperations + fromReminders).sorted(by: Self.moreUrgent)
    }

    static func moreUrgent(_ a: Deadline, _ b: Deadline) -> Bool {
        if a.status != b.status { return a.status > b.status }
        switch (a.effectiveDate, b.effectiveDate) {
        case let (x?, y?) where x != y: return x < y
        case (_?, nil): return true
        case (nil, _?): return false
        default: return a.progress != b.progress ? a.progress > b.progress : a.id < b.id
        }
    }

    /// Worst status among an object's deadlines and seasonal swaps.
    public func worstStatus(of assetID: String, today: DayDate) -> DueStatus? {
        let statuses = deadlines(today: today, assetID: assetID).map(\.status)
            + seasonalSwaps(today: today).filter { $0.hostID == assetID }.map(\.status)
        return statuses.max()
    }

    /// Name shown for a deadline: own title or operation type name.
    public func title(of deadline: Deadline) -> String {
        deadline.title ?? operationType(deadline.typeID)?.name ?? "Scadenza"
    }
}

/// A local notification to schedule for a deadline.
public struct ReminderPlan: Equatable, Sendable {
    public let id: String
    public let day: DayDate
    public let title: String
    public let body: String
}

extension AppData {
    /// Reminders for date-based (or estimated) deadlines and seasonal tyre swaps:
    /// `daysBefore` days ahead and on the day.
    public func reminderPlans(today: DayDate, daysBefore: Int, limit: Int = 60) -> [ReminderPlan] {
        var plans: [ReminderPlan] = []
        func add(id: String, day: DayDate, title: String, before: String, onDay: String) {
            if daysBefore > 0 {
                let early = day.adding(days: -daysBefore)
                if early > today { plans.append(ReminderPlan(id: id + "|before", day: early, title: title, body: before)) }
            }
            if day >= today { plans.append(ReminderPlan(id: id + "|due", day: day, title: title, body: onDay)) }
        }
        for d in deadlines(today: today) {
            guard let a = asset(d.assetID), let day = d.dueDate ?? d.estimatedMeterDate else { continue }
            let estimated = d.dueDate == nil
            add(id: d.id, day: day, title: "\(title(of: d)) · \(a.name)",
                before: (estimated ? "Scadenza stimata" : "Scade") + " tra \(daysBefore) giorni, il \(Fmt.date(day)).",
                onDay: estimated ? "Oggi dovresti raggiungere \(Fmt.meter(d.dueMeter ?? 0, unit: d.unit))." : "Scade oggi.")
        }
        for s in seasonalSwaps(today: today) {
            guard let host = asset(s.hostID) else { continue }
            let what = s.target == .winter ? "le gomme invernali" : "le gomme estive"
            add(id: s.id, day: s.dueDate, title: "Cambio gomme · \(host.name)",
                before: "Monta \(what) entro il \(Fmt.date(s.dueDate)).",
                onDay: "Ultimo giorno per montare \(what).")
        }
        return Array(plans.sorted { $0.day != $1.day ? $0.day < $1.day : $0.id < $1.id }.prefix(limit))
    }
}
