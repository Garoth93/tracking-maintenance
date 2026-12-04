import SwiftUI
import QuickLook
import UpkeepCore

/// Options and creation of the maintenance book PDF of one object.
struct ReportSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.m3) private var m3
    @Environment(\.dismiss) private var dismiss
    let assetID: String
    @State private var year: Int?
    @State private var includeAttachments = true
    @State private var working = false
    @State private var file: URL?
    @State private var preview: URL?

    var body: some View {
        let data = store.data
        let asset = data.asset(assetID)
        let years = Array(Set(data.operations(of: assetID).map(\.date.year))).sorted(by: >)
        let attachments = data.documents(ofAsset: assetID).count + data.operationAttachments(ofAsset: assetID).count
        let tones = m3.tones(asset.map { data.color(of: $0) } ?? Palette.defaultAccent)

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    ZStack(alignment: .topTrailing) {
                        PolarShape(kind: .sunny)
                            .fill(tones.onContainer.opacity(0.08))
                            .frame(width: 190, height: 190)
                            .offset(x: 60, y: -60)
                        HStack(spacing: 16) {
                            Image(systemName: "doc.richtext.fill")
                                .font(.system(size: 30, weight: .bold))
                                .foregroundStyle(tones.onAccent)
                                .frame(width: 76, height: 76)
                                .background(PolarShape(kind: .cookie9).fill(tones.accent))
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Libretto di manutenzione")
                                    .font(.m3HeadlineSmall)
                                Text(asset?.name ?? "")
                                    .font(.m3LabelLarge)
                                    .opacity(0.8)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(20)
                    }
                    .foregroundStyle(tones.onContainer)
                    .background(tones.container)
                    .clipShape(RoundedRectangle(cornerRadius: 34, style: .continuous))

                    Text("Un PDF ordinato con dati, scadenze, montaggi, spese e storico delle operazioni. Utile quando vendi un mezzo o per l'officina.")
                        .font(.m3BodyMedium)
                        .foregroundStyle(m3.onSurfaceVariant)

                    FormSection("Periodo") {
                        FlowLayout(spacing: 8, lineSpacing: 8) {
                            FilterChip(label: "Tutto lo storico", selected: year == nil) { year = nil; file = nil }
                            ForEach(years, id: \.self) { y in
                                FilterChip(label: String(y), selected: year == y) { year = y; file = nil }
                            }
                        }
                    }

                    if attachments > 0 {
                        FormCard {
                            Toggle(isOn: $includeAttachments) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Aggiungi in fondo foto e PDF allegati").font(.m3BodyLarge).foregroundStyle(m3.onSurface)
                                    Text("\(attachments) allegati: fatture, polizze, libretto…").font(.m3BodySmall).foregroundStyle(m3.onSurfaceVariant)
                                }
                            }
                            .toggleStyle(.m3)
                            .onChange(of: includeAttachments) { _, _ in file = nil }
                        }
                    }

                    Button {
                        generate()
                    } label: {
                        HStack(spacing: 12) {
                            if working {
                                ExpressiveLoader(size: 30, contained: false)
                            } else {
                                Image(systemName: "sparkles").font(.system(size: 18, weight: .bold))
                            }
                            Text(working ? "Creazione…" : (file == nil ? "Crea PDF" : "Ricrea PDF"))
                        }
                    }
                    .buttonStyle(ConnectedButtonStyle(position: .single, prominent: true))
                    .disabled(working || asset == nil)

                    if let file {
                        HStack(spacing: 4) {
                            Button {
                                preview = file
                            } label: {
                                StackedLabel(title: "Anteprima", icon: "eye.fill")
                            }
                            .buttonStyle(ConnectedButtonStyle(position: .leading))
                            ShareLink(item: file) {
                                StackedLabel(title: "Condividi", icon: "square.and.arrow.up")
                            }
                            .buttonStyle(ConnectedButtonStyle(position: .trailing))
                        }
                        .transition(.scale(scale: 0.8).combined(with: .opacity))
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .animation(.spring(duration: 0.45, bounce: 0.35), value: file)
            }
            .background(m3.surfaceContainerLow.ignoresSafeArea())
            .navigationTitle("Libretto PDF")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Chiudi") { dismiss() }
                }
            }
            .quickLookPreview($preview)
        }
        .m3Sheet(m3)
    }

    private func generate() {
        guard let report = store.data.maintenanceReport(assetID: assetID, today: store.today, year: year) else { return }
        let currency = store.data.settings.currencySymbol
        let withFiles = includeAttachments
        let name = report.assetName + (year.map { " \($0)" } ?? "")
        working = true
        Task {
            let result = await Task.detached(priority: .userInitiated) { () -> Result<URL, Error> in
                do {
                    let pdf = ReportPDF.render(report, currency: currency, includeAttachments: withFiles)
                    return .success(try ReportPDF.write(pdf, name: name))
                } catch {
                    return .failure(error)
                }
            }.value
            working = false
            switch result {
            case .success(let url):
                file = url
                preview = url
                store.celebrate()
            case .failure(let error):
                store.errorMessage = "Impossibile creare il PDF: \(error.localizedDescription)"
            }
        }
    }
}
