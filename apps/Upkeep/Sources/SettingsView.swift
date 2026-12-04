import SwiftUI
import UniformTypeIdentifiers
import UpkeepCore

/// Data read from a backup, waiting for the user's confirmation.
struct PendingRestore {
    let data: AppData
    /// Folder with the attachment files to install, if any.
    let staging: URL?
    let files: Int
}

struct SettingsView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.m3) private var m3
    @State private var exportDocument: TextFileDocument?
    @State private var exportType: UTType = .json
    @State private var exportName = ""
    @State private var isExporting = false
    @State private var showPicker = false
    @State private var pendingImport: PendingRestore?
    @State private var working = false
    @State private var confirmReset = false
    @State private var confirmDemo = false

    var body: some View {
        let data = store.data
        let settings = data.settings

        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                ScreenHeader(title: "Opzioni", subtitle: "Personalizza tipi, scadenze e aspetto", shape: .flower)

                FormSection("Personalizza") {
                    VStack(spacing: 0) {
                        NavigationLink(value: Route.assetTypes) {
                            navRow("Tipi di oggetto", subtitle: "\(data.assetTypes.count) · auto, sci, gomme… con unità e campi", icon: "square.stack.3d.up.fill")
                        }
                        Divider().overlay(m3.outlineVariant).padding(.leading, 56)
                        NavigationLink(value: Route.operationTypes) {
                            navRow("Tipi di operazione", subtitle: "\(data.operationTypes.count) · intervalli e campi personalizzati", icon: "wrench.and.screwdriver.fill")
                        }
                    }
                    .buttonStyle(.plain)
                    .background(m3.surfaceContainerLow, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                }

                FormSection("Aspetto") {
                    M3Card {
                        VStack(alignment: .leading, spacing: 14) {
                            HStack(spacing: 8) {
                                ForEach(ThemeMode.allCases, id: \.self) { mode in
                                    FilterChip(label: mode.label, icon: themeIcon(mode), selected: settings.theme == mode) {
                                        store.updateSettings { $0.theme = mode }
                                    }
                                }
                            }
                            Text("Colore principale").font(.m3LabelLarge).foregroundStyle(m3.onSurfaceVariant)
                            ColorRow(selection: binding(\.accent))
                        }
                    }
                }

                FormSection("Scadenze", footer: "Una scadenza diventa “a breve” quando mancano pochi giorni (anche stimati dai km medi) o una piccola parte dell'intervallo.") {
                    M3Card {
                        VStack(spacing: 14) {
                            M3Row("Avviso a breve", subtitle: "giorni prima della scadenza", icon: "clock") {
                                M3Stepper(value: binding(\.soonDays), range: 1...120, step: 1) { "\($0) g" }
                            }
                            M3Row("Soglia contatore", subtitle: "parte dell'intervallo rimasta", icon: "gauge.with.dots.needle.33percent") {
                                M3Stepper(value: binding(\.soonMeterPercent), range: 1...50, step: 1) { "\($0)%" }
                            }
                            Toggle(isOn: binding(\.seasonalTyres)) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Label("Cambio gomme stagionale", systemImage: "snowflake").font(.m3BodyLarge).foregroundStyle(m3.onSurface)
                                    Text("Ricorda di montare le invernali entro il 15/11 e le estive entro il 15/05, per gli oggetti con gomme estive e invernali.")
                                        .font(.m3BodySmall)
                                        .foregroundStyle(m3.onSurfaceVariant)
                                }
                            }
                            .toggleStyle(.m3)
                        }
                    }
                }

                FormSection("Notifiche", footer: "Promemoria locali per le scadenze con data (o stimata) e per il cambio gomme.") {
                    M3Card {
                        VStack(spacing: 14) {
                            Toggle(isOn: notificationsBinding) {
                                Label("Promemoria", systemImage: "bell.badge").font(.m3BodyLarge).foregroundStyle(m3.onSurface)
                            }
                            .toggleStyle(.m3)
                            if settings.notificationsEnabled {
                                M3Row("Anticipo", subtitle: "oltre al giorno stesso", icon: "calendar") {
                                    M3Stepper(value: binding(\.notifyDaysBefore), range: 0...60, step: 1) { $0 == 0 ? "no" : "\($0) g" }
                                }
                                M3Row("Ora", icon: "alarm") {
                                    M3Stepper(value: binding(\.notifyHour), range: 6...22, step: 1) { String(format: "%02d:00", $0) }
                                }
                            }
                        }
                    }
                }

                FormSection("Valuta") {
                    M3Card {
                        M3Row("Simbolo", icon: "eurosign") {
                            HStack(spacing: 6) {
                                ForEach(["€", "CHF", "$", "£"], id: \.self) { s in
                                    FilterChip(label: s, selected: settings.currencySymbol == s) {
                                        store.updateSettings { $0.currencySymbol = s }
                                    }
                                }
                            }
                        }
                    }
                }

                backupSection(data)

                FormSection("Dati", footer: "\(data.assets.count) oggetti · \(data.operations.count) operazioni · \(data.readings.count) letture · \(data.attachments.count) allegati.") {
                    VStack(spacing: 0) {
                        actionRow("Esporta operazioni CSV", icon: "tablecells.fill") { startExport(.csv) }
                        Divider().overlay(m3.outlineVariant).padding(.leading, 56)
                        actionRow("Carica dati di esempio", icon: "sparkles") { confirmDemo = true }
                        Divider().overlay(m3.outlineVariant).padding(.leading, 56)
                        actionRow("Cancella tutto", icon: "trash.fill", destructive: true) { confirmReset = true }
                    }
                    .background(m3.surfaceContainerLow, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                }

                Text("Upkeep \(appVersion)")
                    .font(.m3LabelMedium)
                    .foregroundStyle(m3.onSurfaceVariant)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 6)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 32)
        }
        .m3Screen(m3)
        .toolbar(.hidden, for: .navigationBar)
        .fileExporter(isPresented: $isExporting, document: exportDocument, contentType: exportType, defaultFilename: exportName) { result in
            switch result {
            case .success: store.showToast("File esportato")
            case .failure(let error): store.errorMessage = "Esportazione non riuscita: \(error.localizedDescription)"
            }
        }
        .fileImporter(isPresented: $showPicker, allowedContentTypes: [.json, .plainText]) { result in
            handlePicked(result)
        }
        .overlay {
            if working {
                ProgressView("Attendere…")
                    .padding(24)
                    .background(m3.surfaceContainerHigh, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            }
        }
        .alert(
            "Sostituire tutti i dati attuali con quelli del file?",
            isPresented: Binding(get: { pendingImport != nil }, set: { if !$0 { pendingImport = nil } }),
            presenting: pendingImport
        ) { pending in
            Button("Sostituisci", role: .destructive) {
                store.restore(pending.data, staging: pending.staging)
                store.showToast("Dati ripristinati")
            }
            Button("Annulla", role: .cancel) {
                if let staging = pending.staging { try? FileManager.default.removeItem(at: staging) }
            }
        } message: { pending in
            Text("Il backup contiene \(pending.data.assets.count) oggetti, \(pending.data.operations.count) operazioni e \(pending.data.attachments.count) allegati (\(pending.files) file trovati).")
        }
        .confirmationDialog("Cancellare TUTTI gli oggetti e lo storico?", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("Cancella tutto", role: .destructive) {
                store.resetAll(withDemo: false)
                store.showToast("Dati cancellati")
            }
        } message: {
            Text("Anche i tipi personalizzati tornano a quelli predefiniti.")
        }
        .confirmationDialog("Sostituire tutto con i dati di esempio?", isPresented: $confirmDemo, titleVisibility: .visible) {
            Button("Carica esempio", role: .destructive) {
                store.resetAll(withDemo: true)
                store.showToast("Dati di esempio caricati")
            }
        }
    }

    private var appVersion: String {
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        let b = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        return "\(v) (\(b))"
    }

    private func themeIcon(_ mode: ThemeMode) -> String {
        switch mode {
        case .auto: return "circle.lefthalf.filled"
        case .light: return "sun.max"
        case .dark: return "moon"
        }
    }

    private func navRow(_ title: String, subtitle: String, icon: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(m3.onPrimaryContainer)
                .frame(width: 40, height: 40)
                .background(m3.primaryContainer, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.m3BodyLarge).foregroundStyle(m3.onSurface)
                Text(subtitle).font(.m3BodySmall).foregroundStyle(m3.onSurfaceVariant).lineLimit(1)
            }
            Spacer()
            Image(systemName: "chevron.right").font(.system(size: 12, weight: .bold)).foregroundStyle(m3.onSurfaceVariant)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
    }

    private func actionRow(_ title: String, icon: String, destructive: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(destructive ? m3.error : m3.onSurfaceVariant)
                    .frame(width: 40)
                Text(title).font(.m3BodyLarge).foregroundStyle(destructive ? m3.error : m3.onSurface)
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Bindings

    private func binding<Value>(_ keyPath: WritableKeyPath<AppSettings, Value>) -> Binding<Value> {
        Binding(
            get: { store.data.settings[keyPath: keyPath] },
            set: { newValue in store.updateSettings { $0[keyPath: keyPath] = newValue } }
        )
    }

    private var notificationsBinding: Binding<Bool> {
        Binding(
            get: { store.data.settings.notificationsEnabled },
            set: { on in
                store.updateSettings { $0.notificationsEnabled = on }
                guard on else { return }
                Task {
                    let granted = await Notifier.requestAuthorization()
                    if granted {
                        store.scheduleReminders()
                        store.showToast("Promemoria attivati")
                    } else {
                        store.updateSettings { $0.notificationsEnabled = false }
                        store.errorMessage = "Notifiche non consentite. Puoi abilitarle in Impostazioni → Notifiche → Upkeep."
                    }
                }
            }
        )
    }

    // MARK: - Backup section

    @ViewBuilder
    private func backupSection(_ data: AppData) -> some View {
        let cloud = store.cloud
        let settings = data.settings
        FormSection("Backup su iCloud", footer: "I backup vanno in iCloud Drive › Backup › Upkeep (visibile nell'app File): uno al giorno per 30 giorni più l'ultimo, scritti quando cambi qualcosa e quando chiudi l'app. Contengono oggetti, operazioni, km, componenti, tipi e impostazioni; foto e documenti solo se li includi.") {
            M3Card {
                VStack(alignment: .leading, spacing: 14) {
                    Toggle(isOn: binding(\.iCloudBackup)) {
                        VStack(alignment: .leading, spacing: 2) {
                            Label("Backup automatico", systemImage: "icloud").font(.m3BodyLarge).foregroundStyle(m3.onSurface)
                            Text(cloudStatus(cloud, enabled: settings.iCloudBackup))
                                .font(.m3BodySmall)
                                .foregroundStyle(cloud.lastError == nil && cloud.available != false ? m3.onSurfaceVariant : m3.error)
                        }
                    }
                    .toggleStyle(.m3)
                    Toggle(isOn: binding(\.iCloudBackupAttachments)) {
                        VStack(alignment: .leading, spacing: 2) {
                            Label("Includi foto e documenti", systemImage: "paperclip").font(.m3BodyLarge).foregroundStyle(m3.onSurface)
                            Text("\(data.attachments.count) allegati · \(BackupCodec.sizeText(data.attachmentsByteSize)) · occupano spazio su iCloud")
                                .font(.m3BodySmall)
                                .foregroundStyle(m3.onSurfaceVariant)
                        }
                    }
                    .toggleStyle(.m3)
                    .disabled(!settings.iCloudBackup)
                    HStack(spacing: 8) {
                        Button {
                            Task {
                                if await cloud.backup(store.data, force: true) { store.showToast("Backup su iCloud completato") }
                            }
                        } label: {
                            Label("Backup ora", systemImage: "icloud.and.arrow.up")
                        }
                        .buttonStyle(.m3TonalSmall)
                        .disabled(cloud.isWorking)
                        Button {
                            store.cloudRestore = CloudRestoreRequest(firstLaunch: false)
                        } label: {
                            Label("Ripristina", systemImage: "icloud.and.arrow.down")
                        }
                        .buttonStyle(M3ButtonStyle(kind: .outlined, compact: true))
                        if cloud.isWorking { ProgressView().controlSize(.small) }
                    }
                }
            }
        }
        FormSection("Esporta e importa", footer: "Per spostare i dati a mano o tenerne una copia altrove. L'import accetta anche i file di backup di iCloud.") {
            VStack(spacing: 0) {
                actionRow("Backup completo (con allegati)", icon: "archivebox.fill") { startExport(.full) }
                Divider().overlay(m3.outlineVariant).padding(.leading, 56)
                actionRow("Backup solo dati (JSON)", icon: "externaldrive.fill") { startExport(.json) }
                Divider().overlay(m3.outlineVariant).padding(.leading, 56)
                actionRow("Importa un file di backup", icon: "square.and.arrow.down.fill") { showPicker = true }
            }
            .background(m3.surfaceContainerLow, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
    }

    private func cloudStatus(_ cloud: CloudBackupService, enabled: Bool) -> String {
        if cloud.available == false {
            return "iCloud Drive non disponibile: accedi a iCloud e attiva iCloud Drive (non funziona nelle installazioni con Sideloadly)."
        }
        if let error = cloud.lastError { return error }
        if !enabled { return "Disattivato" }
        if cloud.isWorking { return "Backup in corso…" }
        if let last = cloud.lastBackupAt { return "Ultimo backup: \(last.formatted(date: .abbreviated, time: .shortened))" }
        return "Nessun backup ancora"
    }

    // MARK: - Import / export

    private enum ExportKind { case full, json, csv }

    private func startExport(_ kind: ExportKind) {
        let stamp = DayDate.today().iso
        let snapshot = store.data
        working = true
        Task {
            let result = await Task.detached(priority: .userInitiated) { () -> Result<Data, Error> in
                do {
                    switch kind {
                    case .full:
                        let files = AttachmentFiles.contents(of: snapshot.referencedFileNames)
                        return .success(try BackupCodec.encodeFull(data: snapshot, files: files))
                    case .json:
                        return .success(try JSONFileStore<AppData>.encoder.encode(snapshot))
                    case .csv:
                        return .success(Data(snapshot.operationsCSV().utf8))
                    }
                } catch {
                    return .failure(error)
                }
            }.value
            working = false
            switch result {
            case .success(let bytes):
                exportDocument = TextFileDocument(data: bytes)
                switch kind {
                case .full:
                    exportType = .json
                    exportName = "upkeep-backup-completo-\(stamp)"
                case .json:
                    exportType = .json
                    exportName = "upkeep-backup-dati-\(stamp)"
                case .csv:
                    exportType = .commaSeparatedText
                    exportName = "upkeep-operazioni-\(stamp)"
                }
                isExporting = true
            case .failure(let error):
                store.errorMessage = "Esportazione non riuscita: \(error.localizedDescription)"
            }
        }
    }

    private func handlePicked(_ result: Result<URL, Error>) {
        let url: URL
        switch result {
        case .success(let picked): url = picked
        case .failure(let error):
            store.errorMessage = "Operazione non riuscita: \(error.localizedDescription)"
            return
        }
        working = true
        Task {
            let loaded = await Task.detached(priority: .userInitiated) { () -> Result<PendingRestore, Error> in
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                do {
                    let decoded = try BackupCodec.decode(Data(contentsOf: url))
                    var staging: URL?
                    if !decoded.files.isEmpty {
                        let dir = try AttachmentFiles.makeStagingDirectory()
                        for (name, contents) in decoded.files {
                            try contents.write(to: dir.appendingPathComponent(name))
                        }
                        staging = dir
                    }
                    return .success(PendingRestore(data: decoded.data, staging: staging, files: decoded.files.count))
                } catch {
                    return .failure(error)
                }
            }.value
            working = false
            switch loaded {
            case .success(let pending): pendingImport = pending
            case .failure: store.errorMessage = "Impossibile importare: il file non è un backup valido di Upkeep."
            }
        }
    }
}
