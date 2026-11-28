import SwiftUI
import UpkeepCore

/// Restore from iCloud Drive › Backup › Upkeep: list of backups, preview, confirm.
/// Shown from Opzioni and, once, at first launch when the app is empty.
struct CloudRestoreView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.m3) private var m3
    @Environment(\.dismiss) private var dismiss
    let firstLaunch: Bool
    @State private var choice: CloudBackupPlan.Entry?
    @State private var preview: BackupFile?
    @State private var loading = false
    @State private var loadError: String?
    @State private var confirmReplace = false

    var body: some View {
        let cloud = store.cloud
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if firstLaunch {
                        VStack(alignment: .leading, spacing: 10) {
                            Image(systemName: "icloud.and.arrow.down.fill")
                                .font(.system(size: 34, weight: .semibold))
                                .foregroundStyle(m3.onPrimaryContainer)
                                .frame(width: 84, height: 84)
                                .background(CookieShape().fill(m3.primaryContainer))
                            Text("Bentornato!")
                                .font(.m3HeadlineMedium)
                                .foregroundStyle(m3.onSurface)
                            Text("In iCloud Drive c'è un backup di Upkeep. Vuoi ripristinare oggetti, operazioni e scadenze?")
                                .font(.m3BodyMedium)
                                .foregroundStyle(m3.onSurfaceVariant)
                        }
                    }

                    FormSection("Backup in iCloud Drive › Backup › Upkeep") {
                        if cloud.entries.isEmpty {
                            M3Card {
                                Text(cloud.available == false
                                     ? "iCloud Drive non disponibile: accedi a iCloud e attiva iCloud Drive."
                                     : (cloud.isWorking ? "Ricerca dei backup…" : "Nessun backup trovato."))
                                    .font(.m3BodyMedium)
                                    .foregroundStyle(m3.onSurfaceVariant)
                            }
                        }
                        VStack(spacing: 8) {
                            ForEach(cloud.entries) { entry in
                                entryRow(entry)
                            }
                        }
                    }

                    if let preview {
                        FormSection("Contenuto") {
                            M3Card(color: m3.primaryContainer) {
                                VStack(alignment: .leading, spacing: 8) {
                                    summaryRow("Oggetti", "\(preview.data.assets.count)")
                                    summaryRow("Operazioni", "\(preview.data.operations.count)")
                                    summaryRow("Letture km", "\(preview.data.readings.count)")
                                    summaryRow("Montaggi", "\(preview.data.mountings.count)")
                                    summaryRow("Allegati", preview.includesAttachments ? "\(preview.data.attachments.count)" : "non inclusi")
                                    if preview.exportedAt.timeIntervalSince1970 > 0 {
                                        summaryRow("Salvato il", preview.exportedAt.formatted(date: .abbreviated, time: .shortened))
                                    }
                                }
                            }
                            Button {
                                if store.data.assets.isEmpty { restore(preview) } else { confirmReplace = true }
                            } label: {
                                Label("Ripristina questo backup", systemImage: "arrow.counterclockwise")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.m3Filled)
                            .disabled(cloud.isWorking)
                        }
                    }

                    if let error = loadError ?? cloud.lastError {
                        Text(error).font(.m3BodySmall).foregroundStyle(m3.error)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
            }
            .background(m3.surfaceContainerLow.ignoresSafeArea())
            .navigationTitle("Ripristina da iCloud")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(firstLaunch ? "Inizia da zero" : "Chiudi") { dismiss() }
                }
            }
            .overlay {
                if cloud.isWorking && preview != nil {
                    ProgressView("Ripristino…")
                        .padding(24)
                        .background(m3.surfaceContainerHigh, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                }
            }
            .task {
                await cloud.refreshEntries()
                if choice == nil, let first = cloud.entries.first { await select(first) }
            }
            .confirmationDialog("Sostituire tutti i dati attuali con questo backup?", isPresented: $confirmReplace, titleVisibility: .visible) {
                Button("Sostituisci", role: .destructive) {
                    if let preview { restore(preview) }
                }
            } message: {
                Text(preview?.includesAttachments == false
                     ? "Il backup non contiene gli allegati: restano quelli già presenti su questo iPhone per gli oggetti ripristinati."
                     : "Oggetti, operazioni, tipi e impostazioni attuali verranno sostituiti.")
            }
        }
        .m3Sheet(m3)
    }

    private func entryRow(_ entry: CloudBackupPlan.Entry) -> some View {
        let selected = choice == entry
        return Button {
            Task { await select(entry) }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: entry.isLatest ? "clock.arrow.circlepath" : "doc.text")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(m3.onSecondaryContainer)
                    .frame(width: 38, height: 38)
                    .background(m3.secondaryContainer, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                Text(entry.day.map { Fmt.longDate($0) } ?? "Ultimo backup")
                    .font(.m3TitleSmall)
                    .foregroundStyle(m3.onSurface)
                Spacer()
                if selected {
                    if loading { ProgressView() } else { Image(systemName: "checkmark.circle.fill").foregroundStyle(m3.primary) }
                }
            }
            .padding(10)
            .background(selected ? m3.secondaryContainer.opacity(0.5) : m3.surfaceContainerHighest,
                        in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(PressableStyle())
    }

    private func summaryRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).font(.m3BodyMedium)
            Spacer()
            Text(value).font(.m3BodyMedium.weight(.semibold)).monospacedDigit()
        }
        .foregroundStyle(m3.onPrimaryContainer)
    }

    private func select(_ entry: CloudBackupPlan.Entry) async {
        choice = entry
        loading = true
        loadError = nil
        do {
            preview = try await store.cloud.load(entry)
        } catch {
            preview = nil
            loadError = "Impossibile leggere questo backup: \(error.localizedDescription)"
        }
        loading = false
    }

    private func restore(_ file: BackupFile) {
        Task {
            await store.cloud.restore(file, into: store)
            dismiss()
        }
    }
}
