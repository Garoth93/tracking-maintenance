import SwiftUI
import UpkeepCore

/// Sheets opened from deadline cards (deadlines tab, object detail, home).
enum DeadlineSheet: Identifiable {
    case done(Deadline)
    case newReminder(assetID: String?)
    case editReminder(Reminder)
    case interval(assetID: String, typeID: String)
    case swap(SeasonalSwap)

    var id: String {
        switch self {
        case .done(let d): return "done-" + d.id
        case .newReminder(let a): return "new-" + (a ?? "")
        case .editReminder(let r): return "rem-" + r.id
        case .interval(let a, let t): return "int-" + a + t
        case .swap(let s): return "swap-" + s.id
        }
    }
}

/// Content of the deadline sheets.
struct DeadlineSheetView: View {
    @Environment(AppStore.self) private var store
    let sheet: DeadlineSheet

    var body: some View {
        switch sheet {
        case .done(let d):
            OperationFormView(assetID: d.assetID, original: nil, presetTypeID: d.typeID,
                              closingReminderID: d.title != nil ? d.reminderID : nil)
        case .newReminder(let assetID):
            ReminderFormView(assetID: assetID, original: nil)
        case .editReminder(let r):
            ReminderFormView(assetID: r.assetID, original: r)
        case .interval(let assetID, let typeID):
            IntervalSheet(assetID: assetID, typeID: typeID, data: store.data)
        case .swap(let s):
            SeasonalSwapSheet(swap: s)
        }
    }
}

/// Card of one deadline: wavy progress ring around the type icon, big relative date,
/// "Fatto" and a context menu (edit manual deadline / own interval).
struct DeadlineCard: View {
    @Environment(AppStore.self) private var store
    @Environment(\.m3) private var m3
    let deadline: Deadline
    let showAsset: Bool
    let open: (DeadlineSheet) -> Void

    var body: some View {
        let data = store.data
        let type = data.operationType(deadline.typeID)
        let asset = data.asset(deadline.assetID)
        let st = m3.tones(for: deadline.status)
        let urgent = deadline.status != .ok
        let reminder = deadline.reminderID.flatMap { id in data.reminders.first { $0.id == id } }

        M3Card(color: urgent ? st.container : m3.surfaceContainerLow, padding: 14, corner: 30) {
            HStack(alignment: .center, spacing: 14) {
                ProgressRing(value: deadline.progress, color: st.accent,
                             track: urgent ? st.onContainer.opacity(0.15) : m3.surfaceContainerHighest, lineWidth: 5, size: 66) {
                    Image(systemName: type?.icon ?? "calendar")
                        .font(.system(size: 21, weight: .bold))
                        .foregroundStyle(urgent ? st.onContainer : m3.tones(type?.color ?? Palette.defaultAccent).accent)
                }
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(data.title(of: deadline))
                            .font(.m3TitleMedium)
                            .lineLimit(1)
                        if reminder != nil {
                            Image(systemName: "hand.tap.fill")
                                .font(.system(size: 11, weight: .bold))
                                .opacity(0.7)
                                .accessibilityLabel("Scadenza impostata a mano")
                        }
                    }
                    .foregroundStyle(urgent ? st.onContainer : m3.onSurface)
                    if showAsset, let asset {
                        Text(asset.name)
                            .font(.m3LabelMedium)
                            .foregroundStyle(urgent ? st.onContainer.opacity(0.8) : m3.onSurfaceVariant)
                    }
                    Text(DeadlineText.headline(deadline))
                        .font(.m3TitleLarge)
                        .foregroundStyle(urgent ? st.onContainer : m3.onSurface)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Text(DeadlineText.detail(deadline))
                        .font(.m3BodySmall)
                        .foregroundStyle(urgent ? st.onContainer.opacity(0.8) : m3.onSurfaceVariant)
                        .lineLimit(2)
                }
                Spacer(minLength: 4)
                Button {
                    open(.done(deadline))
                } label: {
                    Image(systemName: "checkmark")
                        .font(.system(size: 18, weight: .heavy))
                        .foregroundStyle(urgent ? st.onAccent : m3.onPrimary)
                        .frame(width: 50, height: 50)
                        .background(PolarShape(kind: .cookie9).fill(urgent ? st.accent : m3.primary))
                }
                .buttonStyle(PressableStyle())
                .accessibilityLabel("Fatto")
            }
        }
        .contextMenu {
            Button("Fatto, registra", systemImage: "checkmark.circle") { open(.done(deadline)) }
            if let reminder {
                Button("Modifica scadenza", systemImage: "pencil") { open(.editReminder(reminder)) }
                Button("Elimina scadenza", systemImage: "trash", role: .destructive) {
                    store.updateUndoable("Scadenza eliminata") { $0.deleteReminder(id: reminder.id) }
                }
            } else {
                Button("Intervallo per questo oggetto", systemImage: "repeat") {
                    open(.interval(assetID: deadline.assetID, typeID: deadline.typeID))
                }
                Button("Imposta la scadenza a mano", systemImage: "calendar.badge.plus") {
                    open(.newReminder(assetID: deadline.assetID))
                }
            }
        }
    }
}

/// Seasonal tyre swap card (vivid, with a big decorative shape).
struct SwapCard: View {
    @Environment(AppStore.self) private var store
    @Environment(\.m3) private var m3
    let swap: SeasonalSwap
    var showHost = true
    let open: (DeadlineSheet) -> Void

    var body: some View {
        let st = m3.tones(for: swap.status)
        let host = store.data.asset(swap.hostID)
        ZStack(alignment: .topTrailing) {
            PolarShape(kind: swap.target == .winter ? .flower : .sunny)
                .fill(st.accent.opacity(0.18))
                .frame(width: 170, height: 170)
                .offset(x: 50, y: -50)
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    Image(systemName: swap.target == .winter ? "snowflake" : "sun.max.fill")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(st.onAccent)
                        .frame(width: 52, height: 52)
                        .background(PolarShape(kind: .cookie6).fill(st.accent))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(swap.target == .winter ? "Monta le invernali" : "Monta le estive")
                            .font(.m3HeadlineSmall)
                        if showHost, let host {
                            Text(host.name).font(.m3LabelLarge).opacity(0.85)
                        }
                    }
                }
                Text(SeasonText.rule(swap))
                    .font(.m3BodyMedium)
                Button {
                    open(.swap(swap))
                } label: {
                    Label("Cambia ora", systemImage: "arrow.triangle.2.circlepath")
                        .font(.m3LabelLarge)
                        .foregroundStyle(st.onAccent)
                        .padding(.horizontal, 22)
                        .frame(height: 48)
                        .background(st.accent, in: Capsule())
                }
                .buttonStyle(PressableStyle())
            }
            .foregroundStyle(st.onContainer)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(18)
        }
        .background(st.container)
        .clipShape(RoundedRectangle(cornerRadius: 34, style: .continuous))
    }
}

struct DeadlineGroup: Identifiable {
    let status: DueStatus
    let items: [Deadline]
    var id: Int { status.rawValue }
}

struct DeadlinesView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.m3) private var m3
    @State private var filter: DueStatus?
    @State private var sheet: DeadlineSheet?

    var body: some View {
        let all = store.data.deadlines(today: store.today)
        let swaps = store.data.seasonalSwaps(today: store.today)
        let shown = all.filter { filter == nil || $0.status == filter }
        let shownSwaps = swaps.filter { filter == nil || $0.status == filter }
        let groups: [DeadlineGroup] = [DueStatus.overdue, .soon, .ok].compactMap { s in
            let list = shown.filter { $0.status == s }
            return list.isEmpty ? nil : DeadlineGroup(status: s, items: list)
        }

        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                ScreenHeader(title: "Scadenze", subtitle: subtitle(all, swaps: swaps.count), shape: .clover8)

                if !all.isEmpty || !swaps.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            FilterChip(label: "Tutte", selected: filter == nil) { filter = nil }
                            ForEach([DueStatus.overdue, .soon, .ok], id: \.self) { s in
                                let n = all.filter { $0.status == s }.count + swaps.filter { $0.status == s }.count
                                FilterChip(label: "\(groupTitle(s)) · \(n)", selected: filter == s) {
                                    filter = filter == s ? nil : s
                                }
                            }
                        }
                        .padding(.horizontal, 2)
                    }
                    .scrollClipDisabled()
                }

                if !shownSwaps.isEmpty {
                    SectionTitle(title: "Cambio gomme")
                    ForEach(shownSwaps) { s in
                        SwapCard(swap: s) { sheet = $0 }
                    }
                }

                if all.isEmpty && swaps.isEmpty {
                    M3Card(padding: 20) {
                        EmptyStateView(
                            icon: "calendar.badge.checkmark",
                            title: "Nessuna scadenza",
                            message: "Nascono dalle operazioni con un intervallo (es. Tagliando ogni 12 mesi o 15.000 km), da una data impostata (es. Assicurazione) o le aggiungi a mano col pulsante +."
                        )
                    }
                } else {
                    ForEach(groups) { group in
                        SectionTitle(title: groupTitle(group.status), trailing: "\(group.items.count)")
                        VStack(spacing: 10) {
                            ForEach(group.items) { d in
                                NavigationLink(value: Route.asset(d.assetID)) {
                                    DeadlineCard(deadline: d, showAsset: true) { sheet = $0 }
                                }
                                .buttonStyle(PressableStyle())
                                .scrollTransition(.interactive) { content, phase in
                                    content
                                        .scaleEffect(phase.isIdentity ? 1 : 0.94)
                                        .opacity(phase.isIdentity ? 1 : 0.7)
                                }
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 110)
            .animation(.snappy, value: filter)
        }
        .m3Screen(m3)
        .toolbar(.hidden, for: .navigationBar)
        .overlay(alignment: .bottomTrailing) {
            if !store.data.assets.isEmpty {
                FAB(icon: "calendar.badge.plus", label: "Scadenza") { sheet = .newReminder(assetID: nil) }
                    .padding(16)
            }
        }
        .sheet(item: $sheet) { DeadlineSheetView(sheet: $0) }
    }

    private func groupTitle(_ s: DueStatus) -> String {
        switch s {
        case .overdue: return "Scadute"
        case .soon: return "A breve"
        case .ok: return "In regola"
        }
    }

    private func subtitle(_ all: [Deadline], swaps: Int) -> String {
        let urgent = all.filter { $0.status != .ok }.count + swaps
        if all.isEmpty && swaps == 0 { return "Tutto sotto controllo" }
        if urgent == 0 { return "Tutto in regola · \(all.count) monitorate" }
        return "\(urgent) da gestire · \(all.count + swaps) monitorate"
    }
}

struct CompactLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) {
            configuration.icon.frame(width: 16)
            configuration.title
        }
    }
}
