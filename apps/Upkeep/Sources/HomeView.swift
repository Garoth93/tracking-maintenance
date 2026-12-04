import SwiftUI
import UpkeepCore

/// The most urgent thing to show on top of the home.
enum HeroItem {
    case deadline(Deadline)
    case swap(SeasonalSwap)

    var status: DueStatus {
        switch self {
        case .deadline(let d): return d.status
        case .swap(let s): return s.status
        }
    }

    var date: DayDate? {
        switch self {
        case .deadline(let d): return d.effectiveDate
        case .swap(let s): return s.dueDate
        }
    }

    static func pick(deadlines: [Deadline], swaps: [SeasonalSwap]) -> HeroItem? {
        let items = swaps.map { HeroItem.swap($0) } + deadlines.map { HeroItem.deadline($0) }
        return items.min { a, b in
            if a.status != b.status { return a.status > b.status }
            switch (a.date, b.date) {
            case let (x?, y?): return x < y
            case (_?, nil): return true
            default: return false
            }
        }
    }
}

struct HomeView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.m3) private var m3
    @State private var typeFilter: String?
    @State private var query = ""
    @State private var showArchived = false
    @State private var showNew = false
    @State private var confirmDemo = false
    @State private var sheet: DeadlineSheet?

    var body: some View {
        let data = store.data
        let all = data.sortedAssets(includeArchived: true)
        let visible = all.filter { a in
            (showArchived ? a.archived : !a.archived)
                && (typeFilter == nil || a.typeID == typeFilter)
                && (Fmt.matches(a.name, query: query) || a.attributes.values.contains { Fmt.matches($0, query: query) })
        }
        let deadlines = data.deadlines(today: store.today)
        let swaps = data.seasonalSwaps(today: store.today)
        let hero = HeroItem.pick(deadlines: deadlines, swaps: swaps)
        let usedTypes = data.assetTypes.filter { t in all.contains { $0.typeID == t.id && $0.archived == showArchived } }
        let archivedCount = all.filter(\.archived).count

        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                ScreenHeader(title: showArchived ? "Archivio" : "Il tuo garage",
                             subtitle: subtitle(count: all.count - archivedCount, deadlines: deadlines, swaps: swaps),
                             shape: .cookie12)

                if let hero, !showArchived {
                    heroCard(hero)
                }

                if !all.isEmpty {
                    searchBar
                    if usedTypes.count > 1 {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                FilterChip(label: "Tutti", selected: typeFilter == nil) { typeFilter = nil }
                                ForEach(usedTypes) { t in
                                    FilterChip(label: t.name, icon: t.icon, selected: typeFilter == t.id) {
                                        typeFilter = typeFilter == t.id ? nil : t.id
                                    }
                                }
                            }
                            .padding(.horizontal, 2)
                        }
                        .scrollClipDisabled()
                    }
                }

                if all.isEmpty {
                    emptyState
                } else if visible.isEmpty {
                    EmptyStateView(icon: "magnifyingglass", title: "Nessun risultato", message: "Prova a cambiare filtro o ricerca.")
                } else {
                    LazyVStack(spacing: 12) {
                        ForEach(visible) { asset in
                            NavigationLink(value: Route.asset(asset.id)) {
                                AssetCard(asset: asset)
                            }
                            .buttonStyle(PressableStyle())
                            .scrollTransition(.interactive) { content, phase in
                                content
                                    .scaleEffect(phase.isIdentity ? 1 : 0.92)
                                    .opacity(phase.isIdentity ? 1 : 0.6)
                                    .rotationEffect(.degrees(phase.value * 1.5))
                            }
                        }
                    }
                }

                if archivedCount > 0 {
                    Button(showArchived ? "Torna agli oggetti attivi" : "Mostra archiviati (\(archivedCount))") {
                        withAnimation(.snappy) {
                            showArchived.toggle()
                            typeFilter = nil
                        }
                    }
                    .buttonStyle(.m3Text)
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 110)
            .animation(.spring(duration: 0.45, bounce: 0.3), value: typeFilter)
        }
        .scrollDismissesKeyboard(.immediately)
        .m3Screen(m3)
        .overlay(alignment: .bottomTrailing) {
            if !all.isEmpty {
                FAB(icon: "plus", label: "Nuovo") { showNew = true }
                    .padding(16)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $showNew) {
            AssetFormView(original: nil, presetTypeID: typeFilter)
        }
        .sheet(item: $sheet) { DeadlineSheetView(sheet: $0) }
        .confirmationDialog("Caricare i dati di esempio?", isPresented: $confirmDemo, titleVisibility: .visible) {
            Button("Carica esempio") {
                store.resetAll(withDemo: true)
                store.showToast("Dati di esempio caricati")
            }
        } message: {
            Text("Auto con gomme estive e invernali, bici, sci e caldaia, con operazioni e scadenze. Puoi cancellarli dalle Opzioni.")
        }
    }

    private func subtitle(count: Int, deadlines: [Deadline], swaps: [SeasonalSwap]) -> String {
        let urgent = deadlines.filter { $0.status != .ok }.count + swaps.count
        let objects = count == 1 ? "1 oggetto" : "\(count) oggetti"
        if count == 0 { return Fmt.longDate(store.today).capitalized }
        if urgent == 0 { return objects + " · tutto in regola" }
        return objects + " · \(urgent) da gestire"
    }

    // MARK: - Hero

    @ViewBuilder
    private func heroCard(_ item: HeroItem) -> some View {
        let data = store.data
        let urgent = item.status != .ok
        let st = m3.tones(for: item.status)
        let container = urgent ? st.container : m3.primaryContainer
        let onContainer = urgent ? st.onContainer : m3.onPrimaryContainer
        let accent = urgent ? st.accent : m3.primary
        let onAccent = urgent ? st.onAccent : m3.onPrimary

        let content: (kicker: String, title: String, object: String, headline: String, progress: Double?, assetID: String) = { () -> (kicker: String, title: String, object: String, headline: String, progress: Double?, assetID: String) in
            switch item {
            case .deadline(let d):
                return ("PROSSIMA SCADENZA", data.title(of: d), data.asset(d.assetID)?.name ?? "",
                        DeadlineText.headline(d), d.progress, d.assetID)
            case .swap(let s):
                return ("CAMBIO GOMME", s.target == .winter ? "Monta le invernali" : "Monta le estive",
                        data.asset(s.hostID)?.name ?? "",
                        s.daysLeft < 0 ? "in ritardo di \(Fmt.span(days: s.daysLeft))" : (s.daysLeft == 0 ? "entro oggi" : "entro \(Fmt.span(days: s.daysLeft))"),
                        nil, s.hostID)
            }
        }()

        ZStack(alignment: .topTrailing) {
            HeroDecoration(color: onContainer.opacity(0.09), kind: heroShape(item))
            VStack(alignment: .leading, spacing: 10) {
                Text(content.kicker)
                    .font(.m3LabelMedium)
                    .tracking(1.4)
                    .opacity(0.8)
                VStack(alignment: .leading, spacing: 2) {
                    Text(content.title)
                        .font(.m3HeadlineMedium)
                        .lineLimit(2)
                        .minimumScaleFactor(0.7)
                    Text(content.object)
                        .font(.m3LabelLarge)
                        .opacity(0.85)
                }
                Text(content.headline)
                    .font(.m3DisplaySmall)
                    .lineLimit(1)
                    .minimumScaleFactor(0.45)
                if let progress = content.progress {
                    M3Progress(value: progress, color: accent, track: onContainer.opacity(0.15), height: 8)
                }
                HStack(spacing: 10) {
                    Button {
                        switch item {
                        case .deadline(let d): sheet = .done(d)
                        case .swap(let s): sheet = .swap(s)
                        }
                    } label: {
                        Label(item.isSwap ? "Cambia ora" : "Fatto", systemImage: item.isSwap ? "arrow.triangle.2.circlepath" : "checkmark")
                            .font(.m3LabelLarge)
                            .foregroundStyle(onAccent)
                            .padding(.horizontal, 22)
                            .frame(height: 50)
                            .background(accent, in: Capsule())
                    }
                    .buttonStyle(PressableStyle())
                    NavigationLink(value: Route.asset(content.assetID)) {
                        Text("Apri")
                            .font(.m3LabelLarge)
                            .foregroundStyle(onContainer)
                            .padding(.horizontal, 20)
                            .frame(height: 50)
                            .overlay(Capsule().strokeBorder(onContainer.opacity(0.35), lineWidth: 1.5))
                    }
                    .buttonStyle(PressableStyle())
                }
                .padding(.top, 2)
            }
            .foregroundStyle(onContainer)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(22)
        }
        .background(container)
        .clipShape(RoundedRectangle(cornerRadius: 38, style: .continuous))
        .transition(.scale(scale: 0.9).combined(with: .opacity))
    }

    private func heroShape(_ item: HeroItem) -> ExpressiveShape {
        if case .swap(let s) = item { return s.target == .winter ? .flower : .sunny }
        return .clover8
    }

    // MARK: - Pieces

    private var searchBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(m3.onSurfaceVariant)
            TextField("Cerca per nome, targa, modello…", text: $query)
                .font(.m3BodyLarge)
                .submitLabel(.search)
            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(m3.onSurfaceVariant)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 20)
        .frame(height: 56)
        .background(m3.surfaceContainerHigh, in: Capsule())
    }

    private var emptyState: some View {
        M3Card(color: m3.surfaceContainerLow, padding: 20, corner: 36) {
            VStack(spacing: 16) {
                EmptyStateView(
                    icon: "car.side.fill",
                    title: "Inizia dal tuo primo oggetto",
                    message: "Auto, moto, bici, sci, gomme, caldaia… Registra km, manutenzioni, spese e scadenze. Tipi e operazioni sono tutti personalizzabili."
                )
                Button {
                    showNew = true
                } label: {
                    Label("Aggiungi oggetto", systemImage: "plus")
                }
                .buttonStyle(ConnectedButtonStyle(position: .single, prominent: true))
                Button {
                    confirmDemo = true
                } label: {
                    Label("Prova con dati di esempio", systemImage: "sparkles")
                }
                .buttonStyle(ConnectedButtonStyle(position: .single))
            }
        }
        .padding(.top, 12)
    }
}

extension HeroItem {
    var isSwap: Bool {
        if case .swap = self { return true }
        return false
    }
}

/// Big slowly turning shape behind the hero card.
struct HeroDecoration: View {
    let color: Color
    let kind: ExpressiveShape
    @State private var spin = 0.0

    var body: some View {
        PolarShape(kind: kind, rotation: spin)
            .fill(color)
            .frame(width: 240, height: 240)
            .offset(x: 80, y: -80)
            .onAppear {
                withAnimation(.linear(duration: 40).repeatForever(autoreverses: false)) { spin = 2 * .pi }
            }
    }
}

/// Object card of the home list: filled with the object's tonal color.
struct AssetCard: View {
    @Environment(AppStore.self) private var store
    @Environment(\.m3) private var m3
    let asset: Asset

    var body: some View {
        let data = store.data
        let type = data.type(of: asset)
        let tones = m3.tones(data.color(of: asset))
        let unit = data.unit(of: asset.id)
        let next = data.deadlines(today: store.today, assetID: asset.id).first
        let swap = data.seasonalSwaps(today: store.today).first { $0.hostID == asset.id }
        let host = data.activeMounting(ofComponent: asset.id).flatMap { data.asset($0.hostID) }
        let mounted = data.activeComponents(onHost: asset.id)

        M3Card(color: tones.container, padding: 16, corner: 34) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .center, spacing: 14) {
                    IconBadge(icon: data.icon(of: asset), tones: tones, size: 60,
                              shape: ExpressiveShape.forAsset(asset), vivid: true)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(asset.name)
                            .font(.m3TitleLarge)
                            .lineLimit(1)
                        Text(caption(type: type, host: host))
                            .font(.m3LabelMedium)
                            .opacity(0.75)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    if !unit.isEmpty {
                        VStack(alignment: .trailing, spacing: -2) {
                            Text(Fmt.number(data.meter(of: asset.id), decimals: 0))
                                .font(.m3Number.monospacedDigit())
                                .lineLimit(1)
                                .minimumScaleFactor(0.6)
                            Text(unit)
                                .font(.m3LabelSmall)
                                .opacity(0.75)
                        }
                    } else {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 14, weight: .heavy))
                            .opacity(0.6)
                    }
                }
                .foregroundStyle(tones.onContainer)

                if !mounted.isEmpty || swap != nil {
                    FlowLayout(spacing: 6, lineSpacing: 6) {
                        ForEach(mounted) { c in
                            Label(c.name, systemImage: data.icon(of: c))
                                .font(.m3LabelMedium)
                                .lineLimit(1)
                                .padding(.horizontal, 10)
                                .frame(height: 28)
                                .foregroundStyle(tones.onContainer)
                                .background(tones.onContainer.opacity(0.09), in: Capsule())
                        }
                        if let swap {
                            let st = m3.tones(for: swap.status)
                            Label(swap.target == .winter ? "Monta le invernali" : "Monta le estive",
                                  systemImage: swap.target == .winter ? "snowflake" : "sun.max.fill")
                                .font(.m3LabelMedium)
                                .padding(.horizontal, 10)
                                .frame(height: 28)
                                .foregroundStyle(st.onAccent)
                                .background(st.accent, in: Capsule())
                        }
                    }
                }

                if let next {
                    let st = m3.tones(for: next.status)
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            Image(systemName: data.operationType(next.typeID)?.icon ?? "calendar")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(next.status == .ok ? tones.accent : st.accent)
                            Text(data.title(of: next))
                                .font(.m3LabelLarge)
                                .foregroundStyle(m3.onSurface)
                                .lineLimit(1)
                            Text(DeadlineText.short(next))
                                .font(.m3BodySmall)
                                .foregroundStyle(m3.onSurfaceVariant)
                                .lineLimit(1)
                            Spacer(minLength: 0)
                            if next.status != .ok { StatusPill(status: next.status) }
                        }
                        M3Progress(value: next.progress, color: next.status == .ok ? tones.accent : st.accent,
                                   track: m3.surfaceContainerHighest)
                    }
                    .padding(12)
                    .background(m3.surfaceContainerLowest.opacity(m3.dark ? 0.35 : 0.75),
                                in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                }
            }
        }
        .opacity(asset.archived ? 0.6 : 1)
    }

    private func caption(type: AssetType?, host: Asset?) -> String {
        var parts: [String] = [type?.name ?? "Oggetto"]
        if let host { parts.append("su " + host.name) }
        if let first = type?.fields.first, let v = asset.attributes[first.id], !v.isEmpty { parts.append(v) }
        return parts.joined(separator: " · ")
    }
}

/// Human texts for deadlines.
enum DeadlineText {
    /// "tra 15 giorni", "scaduta da 3 giorni", "tra 1.200 km".
    static func short(_ d: Deadline) -> String {
        var parts: [String] = []
        if let days = d.daysLeft {
            parts.append(days < 0 ? "da \(Fmt.span(days: days))" : (days == 0 ? "oggi" : "tra \(Fmt.span(days: days))"))
        }
        if let left = d.meterLeft {
            parts.append(left <= 0 ? "superati di \(Fmt.meter(-left, unit: d.unit))" : "tra \(Fmt.meter(left, unit: d.unit))")
        }
        return parts.joined(separator: " · ")
    }

    /// The big line of a card: the most meaningful of time and counter.
    static func headline(_ d: Deadline) -> String {
        if let days = d.daysLeft {
            if days < 0 { return "scaduta da \(Fmt.span(days: days))" }
            if days == 0 { return "scade oggi" }
            if let left = d.meterLeft, left <= 0 { return "superata di \(Fmt.meter(-left, unit: d.unit))" }
            return "tra \(Fmt.span(days: days))"
        }
        if let left = d.meterLeft {
            return left <= 0 ? "superata di \(Fmt.meter(-left, unit: d.unit))" : "tra \(Fmt.meter(left, unit: d.unit))"
        }
        return ""
    }

    /// Due date / counter, estimate and last time, in one line.
    static func detail(_ d: Deadline) -> String {
        var parts: [String] = []
        if let due = d.dueDate { parts.append(Fmt.date(due)) }
        if let m = d.dueMeter {
            parts.append("a \(Fmt.meter(m, unit: d.unit))" + (d.daysLeft != nil && (d.meterLeft ?? 0) > 0 ? " (mancano \(Fmt.meter(d.meterLeft ?? 0, unit: d.unit)))" : ""))
        }
        if d.dueDate == nil, let est = d.estimatedMeterDate { parts.append("stimata il \(Fmt.date(est))") }
        if let last = d.lastDate { parts.append("ultima \(Fmt.shortDate(last))") } else { parts.append("impostata a mano") }
        return parts.joined(separator: " · ")
    }
}
