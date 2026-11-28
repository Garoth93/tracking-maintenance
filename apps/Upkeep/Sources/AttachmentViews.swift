import SwiftUI
import PhotosUI
import QuickLook
import UniformTypeIdentifiers
import UpkeepCore

/// Thumbnail of a file (QuickLook), with a placeholder while loading or when missing.
struct FileThumb: View {
    @Environment(\.m3) private var m3
    @Environment(\.displayScale) private var displayScale
    let url: URL
    let isPDF: Bool
    var width: CGFloat = 92
    var height: CGFloat = 112
    @State private var image: UIImage?
    @State private var missing = false

    var body: some View {
        ZStack {
            m3.surfaceContainerHighest
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: missing ? "exclamationmark.triangle" : (isPDF ? "doc.richtext" : "photo"))
                    .font(.system(size: 24, weight: .medium))
                    .foregroundStyle(missing ? m3.error : m3.onSurfaceVariant)
            }
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(m3.outlineVariant, lineWidth: 0.5)
        }
        .task(id: url) {
            missing = !FileManager.default.fileExists(atPath: url.path)
            image = await Thumbnails.image(for: url, size: CGSize(width: width, height: height), scale: displayScale)
        }
    }
}

/// One attachment: thumbnail, label badge and name.
struct AttachmentTile: View {
    @Environment(\.m3) private var m3
    let attachment: Attachment
    var caption: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            FileThumb(url: AttachmentFiles.url(for: attachment), isPDF: attachment.isPDF)
                .overlay(alignment: .topLeading) {
                    Image(systemName: attachment.kind.icon)
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(m3.onSecondaryContainer)
                        .frame(width: 22, height: 22)
                        .background(m3.secondaryContainer, in: Circle())
                        .padding(6)
                }
                .overlay(alignment: .bottomTrailing) {
                    if attachment.isPDF {
                        Text("PDF")
                            .font(.system(size: 9, weight: .heavy, design: .rounded))
                            .foregroundStyle(m3.onErrorContainer)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(m3.errorContainer, in: Capsule())
                            .padding(6)
                    }
                }
            Text(attachment.name.isEmpty ? attachment.kind.label : attachment.name)
                .font(.m3LabelMedium)
                .foregroundStyle(m3.onSurface)
                .lineLimit(1)
            if let caption {
                Text(caption)
                    .font(.m3LabelSmall)
                    .foregroundStyle(m3.onSurfaceVariant)
                    .lineLimit(1)
            }
        }
        .frame(width: 92, alignment: .leading)
    }
}

/// Horizontal list of attachments with the "+" menu (scan, photos, camera, files),
/// QuickLook preview, rename, label and delete.
struct AttachmentsStrip: View {
    @Environment(AppStore.self) private var store
    @Environment(\.m3) private var m3
    @Binding var items: [Attachment]
    let assetID: String
    let operationID: String?
    var defaultKind: AttachmentKind = .other
    var editable = true
    var caption: ((Attachment) -> String?)?

    @State private var previewURL: URL?
    @State private var previewItems: [URL] = []
    @State private var showScanner = false
    @State private var showCamera = false
    @State private var showFiles = false
    @State private var showPhotos = false
    @State private var photoItems: [PhotosPickerItem] = []
    @State private var busy = 0
    @State private var renaming: Attachment?
    @State private var newName = ""
    @State private var deleting: Attachment?

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 10) {
                if editable { addMenu }
                if busy > 0 {
                    ProgressView()
                        .frame(width: 92, height: 112)
                        .background(m3.surfaceContainerHighest, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                ForEach(items) { a in
                    Button {
                        open(a)
                    } label: {
                        AttachmentTile(attachment: a, caption: caption?(a))
                    }
                    .buttonStyle(PressableStyle())
                    .contextMenu { menu(for: a) }
                }
            }
            .padding(.vertical, 2)
        }
        .scrollClipDisabled()
        .animation(.snappy, value: items.map(\.id))
        .quickLookPreview($previewURL, in: previewItems)
        .fullScreenCover(isPresented: $showScanner) {
            ScanSheet(onFinish: { pages in
                showScanner = false
                guard !pages.isEmpty else { return }
                add(name: AttachmentFiles.defaultName("Scansione")) { (AttachmentFiles.pdf(from: pages), "pdf") }
            }, onCancel: { showScanner = false })
            .ignoresSafeArea()
        }
        .fullScreenCover(isPresented: $showCamera) {
            CameraSheet(onImage: { image in
                showCamera = false
                add(name: AttachmentFiles.defaultName("Foto")) {
                    guard let jpeg = AttachmentFiles.jpeg(image) else { throw AttachmentError.unreadable }
                    return (jpeg, "jpg")
                }
            }, onCancel: { showCamera = false })
            .ignoresSafeArea()
        }
        .photosPicker(isPresented: $showPhotos, selection: $photoItems, maxSelectionCount: 10, matching: .images)
        .onChange(of: photoItems) { _, picked in
            guard !picked.isEmpty else { return }
            photoItems = []
            for item in picked { importPhoto(item) }
        }
        .fileImporter(isPresented: $showFiles, allowedContentTypes: [.pdf, .image], allowsMultipleSelection: true) { result in
            importFiles(result)
        }
        .alert("Rinomina allegato", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Nome", text: $newName)
            Button("Salva") {
                if let a = renaming, let i = items.firstIndex(where: { $0.id == a.id }) {
                    items[i].name = newName.trimmingCharacters(in: .whitespaces)
                }
                renaming = nil
            }
            Button("Annulla", role: .cancel) { renaming = nil }
        }
        .confirmationDialog(
            "Eliminare “\(deleting?.name ?? "")”?",
            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            titleVisibility: .visible
        ) {
            Button("Elimina allegato", role: .destructive) {
                if let a = deleting { items.removeAll { $0.id == a.id } }
                deleting = nil
            }
        }
    }

    // MARK: - Pieces

    private var addMenu: some View {
        Menu {
            if ScanSheet.isAvailable {
                Button("Scansiona documento", systemImage: "doc.viewfinder") { showScanner = true }
            }
            Button("Scegli foto", systemImage: "photo.on.rectangle") { showPhotos = true }
            if CameraSheet.isAvailable {
                Button("Scatta foto", systemImage: "camera") { showCamera = true }
            }
            Button("Scegli PDF o file", systemImage: "folder") { showFiles = true }
        } label: {
            VStack(spacing: 8) {
                Image(systemName: "plus")
                    .font(.system(size: 22, weight: .semibold))
                Text("Aggiungi")
                    .font(.m3LabelMedium)
            }
            .foregroundStyle(m3.onPrimaryContainer)
            .frame(width: 92, height: 112)
            .background(m3.primaryContainer.opacity(0.7), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(m3.primary.opacity(0.4), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
            }
        }
        .accessibilityLabel("Aggiungi allegato")
    }

    @ViewBuilder
    private func menu(for a: Attachment) -> some View {
        Button("Apri", systemImage: "eye") { open(a) }
        if editable {
            Button("Rinomina", systemImage: "pencil") {
                newName = a.name
                renaming = a
            }
            Menu {
                ForEach(AttachmentKind.allCases, id: \.self) { kind in
                    Button {
                        if let i = items.firstIndex(where: { $0.id == a.id }) { items[i].kind = kind }
                    } label: {
                        Label(kind.label + (kind == a.kind ? " ✓" : ""), systemImage: kind.icon)
                    }
                }
            } label: {
                Label("Etichetta: \(a.kind.label)", systemImage: "tag")
            }
            Divider()
            Button("Elimina", systemImage: "trash", role: .destructive) { deleting = a }
        }
    }

    // MARK: - Actions

    private func open(_ a: Attachment) {
        guard AttachmentFiles.exists(a) else {
            store.errorMessage = "Il file di “\(a.name)” non è su questo iPhone. Ripristinalo da un backup completo o da un backup iCloud che include gli allegati."
            return
        }
        previewItems = items.filter(AttachmentFiles.exists).map(AttachmentFiles.previewURL(for:))
        previewURL = AttachmentFiles.previewURL(for: a)
    }

    /// Prepares and stores a file off the main thread, then appends it.
    private func add(name: String, _ work: @escaping @Sendable () throws -> (Data, String)) {
        busy += 1
        let asset = assetID, op = operationID, kind = defaultKind
        Task {
            let result = await Task.detached(priority: .userInitiated) { () -> Result<Attachment, Error> in
                do {
                    let (data, ext) = try work()
                    return .success(try AttachmentFiles.store(data, fileExtension: ext, name: name, kind: kind,
                                                              assetID: asset, operationID: op))
                } catch {
                    return .failure(error)
                }
            }.value
            busy -= 1
            switch result {
            case .success(let attachment):
                items.append(attachment)
                store.celebrate()
            case .failure(let error):
                store.errorMessage = "Impossibile aggiungere l'allegato. \(error.localizedDescription)"
            }
        }
    }

    private func importPhoto(_ item: PhotosPickerItem) {
        busy += 1
        Task {
            let data = try? await item.loadTransferable(type: Data.self)
            busy -= 1
            guard let data else {
                store.errorMessage = "Impossibile leggere la foto selezionata."
                return
            }
            add(name: AttachmentFiles.defaultName("Foto")) {
                let prepared = try AttachmentFiles.prepared(data: data, fileName: "foto.jpg")
                return (prepared.data, prepared.fileExtension)
            }
        }
    }

    private func importFiles(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            for url in urls {
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                guard let data = try? Data(contentsOf: url) else {
                    store.errorMessage = "Impossibile leggere \(url.lastPathComponent)."
                    continue
                }
                let fileName = url.lastPathComponent
                add(name: url.deletingPathExtension().lastPathComponent) {
                    let prepared = try AttachmentFiles.prepared(data: data, fileName: fileName)
                    return (prepared.data, prepared.fileExtension)
                }
            }
        case .failure(let error):
            store.errorMessage = "Impossibile importare: \(error.localizedDescription)"
        }
    }
}
