import Foundation

/// Italian winter-tyre rule: winter tyres (or chains on board) mandatory from
/// 15 November to 15 April; one month of tolerance to swap: winter tyres can
/// be mounted from 15 October, summer tyres by 15 May.
public enum ItalianTyreRule {
    public struct Phase: Equatable, Sendable {
        /// The season that should be mounted.
        public let target: TyreSeason
        /// From when the swap is suggested (start of the tolerance month).
        public let windowStart: DayDate
        /// By when it must be done.
        public let due: DayDate
    }

    public static func phase(on day: DayDate) -> Phase {
        let y = day.year
        let oct15 = DayDate(year: y, month: 10, day: 15)!
        let apr15 = DayDate(year: y, month: 4, day: 15)!
        if day >= oct15 {
            return Phase(target: .winter, windowStart: oct15, due: DayDate(year: y, month: 11, day: 15)!)
        }
        if day < apr15 {
            return Phase(target: .winter, windowStart: DayDate(year: y - 1, month: 10, day: 15)!,
                         due: DayDate(year: y - 1, month: 11, day: 15)!)
        }
        return Phase(target: .summer, windowStart: apr15, due: DayDate(year: y, month: 5, day: 15)!)
    }
}

/// A host (e.g. the car) that should swap its mounted tyres for the season.
public struct SeasonalSwap: Equatable, Sendable, Identifiable {
    public var id: String { "season|" + hostID + "|" + target.rawValue }
    public let hostID: String
    public let target: TyreSeason
    /// Mounted components of the wrong season.
    public let mountedIDs: [String]
    /// Components of the right season that can replace them (unmounted first).
    public let candidateIDs: [String]
    public let dueDate: DayDate
    public let daysLeft: Int
    public let status: DueStatus
}

extension AppData {
    /// Season of a component: the one set on it, or guessed from its name
    /// ("Gomme invernali", "Ruote estive", "4 stagioni"…).
    public func season(of asset: Asset) -> TyreSeason? {
        if let s = asset.season { return s }
        let name = asset.name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        if name.contains("4 stagioni") || name.contains("quattro stagioni") || name.contains("all season") { return .allSeason }
        if name.contains("invern") || name.contains("winter") || name.contains("neve") { return .winter }
        if name.contains("estiv") || name.contains("summer") { return .summer }
        return nil
    }

    /// Hosts that still have the tyres of the other season mounted while a
    /// replacement is available. Empty when the setting is off.
    public func seasonalSwaps(today: DayDate) -> [SeasonalSwap] {
        guard settings.seasonalTyres else { return [] }
        let phase = ItalianTyreRule.phase(on: today)
        let wrong: TyreSeason = phase.target == .winter ? .summer : .winter
        var result: [SeasonalSwap] = []
        for host in sortedAssets() where !isComponent(host) {
            let mounted = activeComponents(onHost: host.id).filter { season(of: $0) == wrong }
            guard !mounted.isEmpty else { continue }
            let types = Set(mounted.map(\.typeID))
            let candidates = assets
                .filter { !$0.archived && types.contains($0.typeID) && season(of: $0) == phase.target }
                .sorted { a, b in
                    let am = activeMounting(ofComponent: a.id) != nil, bm = activeMounting(ofComponent: b.id) != nil
                    return am != bm ? !am : Fmt.compare(a.name, b.name)
                }
            guard !candidates.isEmpty else { continue }
            let left = DayDate.daysBetween(today, phase.due)
            result.append(SeasonalSwap(
                hostID: host.id, target: phase.target,
                mountedIDs: mounted.map(\.id), candidateIDs: candidates.map(\.id),
                dueDate: phase.due, daysLeft: left, status: left < 0 ? .overdue : .soon
            ))
        }
        return result
    }

    /// Swaps the tyres: mounts `componentID` (replacing those of the same type)
    /// and optionally logs the operation.
    public mutating func performSwap(componentID: String, on hostID: String, date: DayDate,
                                     hostMeter: Double?, operation: OperationRecord?) {
        mount(componentID: componentID, on: hostID, date: date, hostMeter: hostMeter, replaceSameType: true)
        if let operation { saveOperation(operation) }
    }
}
