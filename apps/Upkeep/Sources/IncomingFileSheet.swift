import SwiftUI
import UpkeepCore

/// Shown when a PDF or image is shared to Upkeep from another app (Mail, Safari, File…):
/// choose the object and, optionally, the operation to attach it to.
struct IncomingFileSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.m3) private var m3
    @Environment(\.dismiss) private var dismiss
    let file: IncomingFile
    @State private var name: String
    @State private var kind: AttachmentKind = .other
    @State private var assetID: String?
    @State private var operationID: String?
    @State private var saving = false

    init(file: IncomingFile) {
        self.file = file
        _name = State(initialValue: file.name)
    }

    var body: some View {
        let data = store.data
        let assets = data.sortedAssets()
        let asset = assetID.flatMap { data.asset($0) }
        let isPDF = file.url.pathExtension.lowercased() == "pdf"

        SheetScaffold("Allega documento", saveTitle: "Allega", canSave: asset != nil && !saving, onSave: save) {
            HStack(alignment: .top, spacing: 14) {
                FileThumb(url: file.url, isPDF: isPDF, width: 84, height: 104)
                VStack(alignment: .leading, spacing: 8) {
                    M3TextField(label: "Nome", text: $name, icon: "textformat")
                    Text(isPDF ? "PDF" : "Immagine (verrà ridotta a misura documento)")
                        .font(.m3BodySmall)
                        .foregroundStyle(m3.onSurfaceVariant)
                }
            }

            FormSection("Etichetta") {
                FlowLayout(spacing: 8, lineSpacing: 8) {
                    ForEach(AttachmentKind.allCases, id: \.self) { k in
                        FilterChip(label: k.label, icon: k.icon, selected: kind == k) { kind = k }
                    }
                }
            }

            FormSection("Oggetto") {
                if assets.isEmpty {
                    Text("Aggiungi prima un oggetto nell'app.")
                        .font(.m3BodyMedium)
                        .foregroundStyle(m3.onSurfaceVariant)
                }
                VStack(spacing: 8) {
                    ForEach(assets) { a in
                        choiceRow(title: a.name, subtitle: data.type(of: a)?.name ?? "", icon: data.icon(of: a),
                                  tones: m3.tones(data.color(of: a)), selected: assetID == a.id) {
                            withAnimation(.snappy) {
                                assetID = a.id
                                operationID = nil
                            }
                        }
                    }
                }
            }

            if let asset {
                let ops = Array(data.operations(of: asset.id).prefix(15))
                FormSection("Collega a") {
                    VStack(spacing: 8) {
                        choiceRow(title: "Documenti dell'oggetto", subtitle: "polizza, libretto, garanzia…", icon: "folder.fill",
                                  tones: Tones(accent: m3.primary, container: m3.primaryContainer, onContainer: m3.onPrimaryContainer),
                                  selected: operationID == nil) { operationID = nil }
                        ForEach(ops) { op in
                            let t = data.operationType(op.typeID)
                            choiceRow(title: t?.name ?? "Operazione", subtitle: Fmt.date(op.date) + (op.cost.map { " · " + Fmt.money($0, symbol: data.settings.currencySymbol) } ?? ""),
                                      icon: t?.icon ?? "wrench.fill", tones: m3.tones(t?.color ?? Palette.defaultAccent),
                                      selected: operationID == op.id) {
                                operationID = op.id
                                if kind == .other { kind = .invoice }
                            }
                        }
                    }
                }
            }
        }
        .onAppear {
            if assetID == nil, assets.count == 1 { assetID = assets[0].id }
        }
    }

    private func choiceRow(title: String, subtitle: String, icon: String, tones: Tones, selected: Bool,
                           action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                IconBadge(icon: icon, tones: tones, size: 38)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.m3TitleSmall).foregroundStyle(m3.onSurface)
                    Text(subtitle).font(.m3BodySmall).foregroundStyle(m3.onSurfaceVariant).lineLimit(1)
                }
                Spacer()
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 22))
                    .foregroundStyle(selected ? m3.primary : m3.outline)
            }
            .padding(10)
            .background(selected ? m3.secondaryContainer : m3.surfaceContainerHighest,
                        in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(PressableStyle())
    }

    private func save() {
        guard let assetID else { return }
        saving = true
        let url = file.url, fileName = file.url.lastPathComponent
        let title = name.trimmingCharacters(in: .whitespaces)
        let k = kind, op = operationID
        Task {
            let result = await Task.detached(priority: .userInitiated) { () -> Result<Attachment, Error> in
                do {
                    let raw = try Data(contentsOf: url)
                    let prepared = try AttachmentFiles.prepared(data: raw, fileName: fileName)
                    return .success(try AttachmentFiles.store(prepared.data, fileExtension: prepared.fileExtension,
                                                              name: title, kind: k, assetID: assetID, operationID: op))
                } catch {
                    return .failure(error)
                }
            }.value
            saving = false
            switch result {
            case .success(let attachment):
                store.update { $0.saveAttachment(attachment) }
                store.celebrate()
                store.showToast("Allegato a \(store.data.asset(assetID)?.name ?? "")")
                try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
                dismiss()
            case .failure(let error):
                store.errorMessage = "Impossibile allegare il file. \(error.localizedDescription)"
            }
        }
    }
}
