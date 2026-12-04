import SwiftUI
import UpkeepCore

// MARK: - Manual deadline

/// Creates or edits a deadline set by hand (no previous operation needed).
struct ReminderFormView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.m3) private var m3
    @Environment(\.dismiss) private var dismiss

    let original: Reminder?
    /// The object is given by the caller (detail screen) and cannot be changed.
    private let fixedAsset: Bool
    @State private var assetID: String?
    @State private var typeID: String?
    @State private var title: String
    @State private var hasDate: Bool
    @State private var dueDate: DayDate
    @State private var dueMeter: String
    @State private var notes: String
    @State private var confirmDelete = false

    init(assetID: String?, original: Reminder?, presetTypeID: String? = nil) {
        self.original = original
        fixedAsset = original != nil || assetID != nil
        _assetID = State(initialValue: original?.assetID ?? assetID)
        _typeID = State(initialValue: original?.typeID ?? presetTypeID)
        _title = State(initialValue: original?.title ?? "")
        _hasDate = State(initialValue: original.map { $0.dueDate != nil } ?? true)
        _dueDate = State(initialValue: original?.dueDate ?? DayDate.today().adding(months: 1))
        _dueMeter = State(initialValue: Fmt.editable(original?.dueMeter, decimals: 1))
        _notes = State(initialValue: original?.notes ?? "")
    }

    var body: some View {
        let data = store.data
        let asset = assetID.flatMap { data.asset($0) }
        let unit = assetID.map { data.unit(of: $0) } ?? ""
        let types = asset.map { data.operationTypes(for: $0) } ?? data.operationTypes
        let meterValue = Fmt.parseNumber(dueMeter)
        let meterValid = dueMeter.trimmingCharacters(in: .whitespaces).isEmpty || meterValue != nil
        let canSave = asset != nil && typeID != nil && meterValid && (hasDate || meterValue != nil)
        let typeName = typeID.flatMap { data.operationType($0)?.name } ?? "operazione"

        SheetScaffold(original == nil ? "Nuova scadenza" : "Modifica scadenza", canSave: canSave, onSave: save) {
            if !fixedAsset {
                FormSection("Oggetto") {
                    FlowLayout(spacing: 8, lineSpacing: 8) {
                        ForEach(data.sortedAssets()) { a in
                            FilterChip(label: a.name, icon: data.icon(of: a), selected: assetID == a.id) {
                                withAnimation(.snappy) { assetID = a.id }
                            }
                        }
                    }
                }
            } else if let asset {
                HStack(spacing: 12) {
                    IconBadge(icon: data.icon(of: asset), tones: m3.tones(data.color(of: asset)), size: 46,
                              shape: ExpressiveShape.forAsset(asset), vivid: true)
                    Text(asset.name).font(.m3TitleMedium).foregroundStyle(m3.onSurface)
                }
            }

            FormSection("Tipo") {
                FlowLayout(spacing: 8, lineSpacing: 8) {
                    ForEach(types) { t in
                        FilterChip(label: t.name, icon: t.icon, selected: typeID == t.id) {
                            withAnimation(.snappy) { typeID = t.id }
                        }
                    }
                }
            }

            FormSection("Nome", footer: title.trimmingCharacters(in: .whitespaces).isEmpty
                        ? "Senza nome è la prossima «\(typeName)»: si chiude da sola quando registri quell'operazione."
                        : "Con un nome è una scadenza a sé (es. garanzia, estintore, kit di pronto soccorso).") {
                M3TextField(label: "Nome (facoltativo)", text: $title, icon: "textformat", placeholder: "es. Garanzia batteria")
            }

            FormSection("Scade") {
                FormCard {
                    Toggle("Data di scadenza", isOn: $hasDate.animation(.snappy))
                        .toggleStyle(.m3)
                        .font(.m3BodyLarge)
                }
                if hasDate {
                    M3DateField(label: "Il giorno", day: $dueDate, icon: "calendar.badge.exclamationmark")
                    FlowLayout(spacing: 8, lineSpacing: 8) {
                        ForEach([1, 3, 6, 12, 24], id: \.self) { months in
                            FilterChip(label: months < 12 ? "tra \(months) mesi" : (months == 12 ? "tra 1 anno" : "tra 2 anni"),
                                       selected: dueDate == DayDate.today().adding(months: months)) {
                                dueDate = DayDate.today().adding(months: months)
                            }
                        }
                    }
                }
                if !unit.isEmpty {
                    M3TextField(label: "Oppure a (\(unit))", text: $dueMeter, icon: "flag.checkered",
                                placeholder: "facoltativo", suffix: unit, keyboard: .decimalPad)
                    if let asset {
                        Text("Ora: \(Fmt.meter(data.meter(of: asset.id), unit: unit))")
                            .font(.m3BodySmall)
                            .foregroundStyle(m3.onSurfaceVariant)
                            .padding(.horizontal, 4)
                    }
                }
            }

            FormSection("Note") {
                M3TextField(label: "Note", text: $notes, icon: "note.text", placeholder: "Facoltative", multiline: true)
            }

            if original != nil {
                Button {
                    confirmDelete = true
                } label: {
                    Label("Elimina scadenza", systemImage: "trash").frame(maxWidth: .infinity)
                }
                .buttonStyle(.m3Danger)
            }
        }
        .confirmationDialog("Eliminare questa scadenza?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Elimina", role: .destructive) {
                if let id = original?.id {
                    dismiss()
                    store.updateUndoable("Scadenza eliminata") { $0.deleteReminder(id: id) }
                }
            }
        }
    }

    private func save() {
        guard let assetID, let typeID else { return }
        var r = original ?? Reminder(assetID: assetID, typeID: typeID, createdOn: store.today,
                                     startMeter: store.data.unit(of: assetID).isEmpty ? nil : store.data.meter(of: assetID))
        r.assetID = assetID
        r.typeID = typeID
        r.title = title.trimmingCharacters(in: .whitespaces)
        r.dueDate = hasDate ? dueDate : nil
        r.dueMeter = Fmt.parseNumber(dueMeter)
        r.notes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        let saved = r
        store.update { $0.saveReminder(saved) }
        store.celebrate()
        store.showToast(original == nil ? "Scadenza aggiunta" : "Scadenza aggiornata")
        dismiss()
    }
}

// MARK: - Interval for one object

/// Own interval of an operation type for one object (e.g. insurance every 6 months on one car).
struct IntervalSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.m3) private var m3
    @Environment(\.dismiss) private var dismiss
    let assetID: String
    let typeID: String
    @State private var custom: Bool
    @State private var none: Bool
    @State private var months: String
    @State private var meter: String

    init(assetID: String, typeID: String, data: AppData) {
        self.assetID = assetID
        self.typeID = typeID
        let own = data.asset(assetID)?.intervalOverrides[typeID]
        let start = own ?? data.operationType(typeID)?.interval ?? Interval()
        _custom = State(initialValue: own != nil)
        _none = State(initialValue: own.map(\.isEmpty) ?? false)
        _months = State(initialValue: start.months.map(String.init) ?? "")
        _meter = State(initialValue: Fmt.editable(start.meter, decimals: 1))
    }

    var body: some View {
        let data = store.data
        let asset = data.asset(assetID)
        let type = data.operationType(typeID)
        let unit = data.unit(of: assetID)
        let valid = !custom || none
            || ((months.isEmpty || Int(months) != nil) && (meter.trimmingCharacters(in: .whitespaces).isEmpty || Fmt.parseNumber(meter) != nil))

        SheetScaffold("Intervallo", canSave: valid, onSave: save) {
            if let asset, let type {
                HStack(spacing: 12) {
                    IconBadge(icon: type.icon, tones: m3.tones(type.color), size: 46, shape: .clover4, vivid: true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(type.name).font(.m3TitleMedium).foregroundStyle(m3.onSurface)
                        Text("per \(asset.name)").font(.m3BodySmall).foregroundStyle(m3.onSurfaceVariant)
                    }
                }
                M3Card(color: m3.surfaceContainerHighest) {
                    Label("Intervallo del tipo: \(Fmt.interval(type.interval, unit: unit))", systemImage: "repeat")
                        .font(.m3BodyMedium)
                        .foregroundStyle(m3.onSurfaceVariant)
                }
            }
            FormCard {
                Toggle(isOn: $custom.animation(.snappy)) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Intervallo solo per questo oggetto").font(.m3BodyLarge).foregroundStyle(m3.onSurface)
                        Text("Es. assicurazione semestrale su un'auto e annuale sulle altre.")
                            .font(.m3BodySmall).foregroundStyle(m3.onSurfaceVariant)
                    }
                }
                .toggleStyle(.m3)
                if custom {
                    Toggle("Nessuna scadenza per questo oggetto", isOn: $none.animation(.snappy))
                        .toggleStyle(.m3)
                        .font(.m3BodyMedium)
                }
            }
            if custom && !none {
                FormSection("Ogni") {
                    M3TextField(label: "Mesi", text: $months, icon: "calendar", placeholder: "es. 6", suffix: "mesi", keyboard: .numberPad)
                    FlowLayout(spacing: 8, lineSpacing: 8) {
                        ForEach([1, 3, 6, 12, 24], id: \.self) { m in
                            FilterChip(label: m == 12 ? "1 anno" : (m == 24 ? "2 anni" : "\(m) mesi"), selected: months == String(m)) {
                                months = months == String(m) ? "" : String(m)
                            }
                        }
                    }
                    if !unit.isEmpty {
                        M3TextField(label: "Oppure ogni (\(unit))", text: $meter, icon: "gauge.with.dots.needle.33percent",
                                    placeholder: "facoltativo", suffix: unit, keyboard: .decimalPad)
                    }
                }
            }
        }
    }

    private func save() {
        let interval: Interval?
        if !custom {
            interval = nil
        } else if none {
            interval = Interval()
        } else {
            interval = Interval(months: Int(months).flatMap { $0 > 0 ? $0 : nil },
                                meter: Fmt.parseNumber(meter).flatMap { $0 > 0 ? $0 : nil })
        }
        let a = assetID, t = typeID
        store.update { $0.setInterval(interval, typeID: t, assetID: a) }
        store.showToast(custom ? "Intervallo personalizzato salvato" : "Torna all'intervallo del tipo")
        dismiss()
    }
}

// MARK: - Seasonal tyre swap

struct SeasonalSwapSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.m3) private var m3
    @Environment(\.dismiss) private var dismiss
    let swap: SeasonalSwap
    @State private var componentID: String?
    @State private var date: DayDate = .today()
    @State private var hostMeter = ""
    @State private var logOperation = true
    @State private var cost = ""

    var body: some View {
        let data = store.data
        let host = data.asset(swap.hostID)
        let unit = data.unit(of: swap.hostID)
        let swapType = data.operationType(Defaults.OpID.tyreSwap)
        let valid = componentID != nil
            && (hostMeter.trimmingCharacters(in: .whitespaces).isEmpty || Fmt.parseNumber(hostMeter) != nil)
            && (cost.trimmingCharacters(in: .whitespaces).isEmpty || Fmt.parseNumber(cost) != nil)

        SheetScaffold("Cambio gomme", saveTitle: "Cambia", canSave: valid, onSave: save) {
            M3Card(color: m3.tones(for: swap.status).container, corner: 32) {
                HStack(spacing: 14) {
                    IconBadge(icon: swap.target == .winter ? "snowflake" : "sun.max.fill",
                              tones: m3.tones(for: swap.status), size: 56, shape: swap.target == .winter ? .flower : .sunny, vivid: true)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(swap.target == .winter ? "Monta le invernali" : "Monta le estive")
                            .font(.m3HeadlineSmall)
                        Text(SeasonText.rule(swap)).font(.m3BodySmall)
                    }
                    .foregroundStyle(m3.tones(for: swap.status).onContainer)
                }
            }

            FormSection("Da montare su \(host?.name ?? "")") {
                VStack(spacing: 8) {
                    ForEach(swap.candidateIDs, id: \.self) { id in
                        if let c = data.asset(id) {
                            Button {
                                componentID = id
                            } label: {
                                HStack(spacing: 12) {
                                    IconBadge(icon: data.icon(of: c), tones: m3.tones(data.color(of: c)), size: 42,
                                              shape: ExpressiveShape.forAsset(c), vivid: componentID == id)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(c.name).font(.m3TitleSmall).foregroundStyle(m3.onSurface)
                                        Text(Fmt.meter(data.meter(of: c.id), unit: data.unit(of: c.id)))
                                            .font(.m3BodySmall).foregroundStyle(m3.onSurfaceVariant)
                                    }
                                    Spacer()
                                    Image(systemName: componentID == id ? "checkmark.circle.fill" : "circle")
                                        .font(.system(size: 22))
                                        .foregroundStyle(componentID == id ? m3.primary : m3.outline)
                                }
                                .padding(12)
                                .background(componentID == id ? m3.secondaryContainer : m3.surfaceContainerHighest,
                                            in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                            }
                            .buttonStyle(PressableStyle())
                        }
                    }
                }
                let off = swap.mountedIDs.compactMap { data.asset($0)?.name }.joined(separator: ", ")
                Text("Verranno smontate: \(off).")
                    .font(.m3BodySmall)
                    .foregroundStyle(m3.onSurfaceVariant)
                    .padding(.horizontal, 4)
            }

            FormSection("Quando") {
                M3DateField(label: "Data", day: $date)
                if !unit.isEmpty {
                    M3TextField(label: "Contatore di \(host?.name ?? "")", text: $hostMeter,
                                icon: "gauge.with.dots.needle.33percent", suffix: unit, keyboard: .decimalPad)
                }
            }

            if let swapType {
                FormCard {
                    Toggle("Registra «\(swapType.name)»", isOn: $logOperation.animation(.snappy))
                        .toggleStyle(.m3)
                        .font(.m3BodyLarge)
                }
                if logOperation {
                    M3TextField(label: "Costo", text: $cost, icon: "eurosign", placeholder: "facoltativo",
                                suffix: data.settings.currencySymbol, keyboard: .decimalPad)
                }
            }
        }
        .onAppear {
            if componentID == nil { componentID = swap.candidateIDs.first }
            if hostMeter.isEmpty, !unit.isEmpty { hostMeter = Fmt.editable(data.meter(of: swap.hostID), decimals: 1) }
        }
    }

    private func save() {
        guard let componentID else { return }
        let data = store.data
        let meter = Fmt.parseNumber(hostMeter)
        let day = date
        var op: OperationRecord?
        if logOperation, data.operationType(Defaults.OpID.tyreSwap) != nil {
            let name = data.asset(componentID)?.name ?? ""
            op = OperationRecord(assetID: swap.hostID, typeID: Defaults.OpID.tyreSwap, date: day,
                                 meter: meter, cost: Fmt.parseNumber(cost), notes: "Montate \(name)")
        }
        let operation = op, host = swap.hostID
        let label = swap.target == .winter ? "Invernali montate" : "Estive montate"
        store.updateUndoable(label) { $0.performSwap(componentID: componentID, on: host, date: day, hostMeter: meter, operation: operation) }
        dismiss()
    }
}

enum SeasonText {
    static func rule(_ swap: SeasonalSwap) -> String {
        let when = swap.daysLeft < 0
            ? "obbligo dal \(Fmt.shortDate(swap.dueDate)), in ritardo di \(Fmt.span(days: swap.daysLeft))"
            : (swap.daysLeft == 0 ? "entro oggi" : "entro il \(Fmt.shortDate(swap.dueDate)) · \(Fmt.relative(daysFromToday: swap.daysLeft))")
        return (swap.target == .winter ? "Obbligo invernale 15/11–15/04: " : "Fine obbligo invernale: ") + when
    }
}
