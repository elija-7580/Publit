import PhotosUI
import SwiftUI
import UniformTypeIdentifiers
import VisionKit

/// Add a ticket: choose a PDF, photo or screenshot (or scan paper), pick the page,
/// let Publit read it on the device, then check the result.
struct PassImportView: View {
    /// A ticket added from a trip belongs to that trip.
    var tripId: String? = nil
    var sharedURL: URL? = nil
    @Environment(PassStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var stage: Stage = .choose
    @State private var photo: PhotosPickerItem?
    @State private var choosingFile = false
    @State private var choosingPhoto = false
    @State private var scanning = false
    @State private var readingTask: Task<Void, Never>?
    /// The choice fits in a shorter sheet; reading and checking the ticket use the full height.
    @State private var detent: PresentationDetent

    init(tripId: String? = nil, sharedURL: URL? = nil) {
        self.tripId = tripId
        self.sharedURL = sharedURL
        _detent = State(initialValue: sharedURL == nil ? Self.chooseDetent : .large)
    }

    private static let chooseDetent = PresentationDetent.fraction(0.6)

    enum Stage {
        case choose
        case reading
        case pages(Data, count: Int)
        case review(PassEditorView.Mode)
        case failed(String)
    }

    var body: some View {
        NavigationStack {
            Group {
                switch stage {
                case .choose: chooser
                case .reading:
                    LogoLoader(label: L10n.t("Reading ticket…"))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                case .pages(let data, let count): PagePicker(data: data, count: count) { page in
                    readingTask?.cancel()
                    readingTask = Task { await read(data, pdf: true, page: page) }
                }
                case .review(let mode): PassEditorView(mode: mode) { dismiss() }
                case .failed(let message):
                    EmptyState(title: L10n.t("This file could not be read."), systemImage: "exclamationmark.triangle", message: message) {
                        Button(L10n.t("Try another file")) { stage = .choose }.buttonStyle(.ink)
                    }
                }
            }
            .toolbar {
                // The check screen has its own Cancel and Save.
                ToolbarItem(placement: .cancellationAction) {
                    if showsCancel { Button("Cancel") { readingTask?.cancel(); dismiss() } }
                }
            }
        }
        .environment(\.liveBarInset, 0)
        .presentationDetents([Self.chooseDetent, .large], selection: $detent)
        .onChange(of: isChoosing) { _, choosing in
            detent = choosing ? Self.chooseDetent : .large
        }
        .onDisappear {
            if !scanning && !choosingFile && !choosingPhoto { readingTask?.cancel() }
        }
        .photosPicker(isPresented: $choosingPhoto, selection: $photo, matching: .images)
        .task { if let sharedURL { await open(sharedURL) } }
        .fileImporter(isPresented: $choosingFile, allowedContentTypes: [.pdf, .image] + Self.walletTypes) { result in
            guard case .success(let url) = result else { return }
            readingTask?.cancel()
            readingTask = Task { await open(url) }
        }
        .onChange(of: photo) { _, item in
            guard let item else { return }
            readingTask?.cancel()
            readingTask = Task {
                stage = .reading
                if let data = try? await item.loadTransferable(type: Data.self) {
                    await read(data, pdf: false, page: 0)
                } else {
                    stage = .failed(L10n.t("The photo could not be loaded."))
                }
                photo = nil
            }
        }
        .fullScreenCover(isPresented: $scanning) {
            DocumentScanner { image in
                scanning = false
                guard let image, let data = image.jpegData(compressionQuality: 0.9) else { return }
                readingTask?.cancel()
                readingTask = Task { await read(data, pdf: false, page: 0) }
            }
            .ignoresSafeArea()
        }
    }

    private var showsCancel: Bool {
        if case .review = stage { return false }
        return true
    }

    private var isChoosing: Bool {
        if case .choose = stage { return true }
        return false
    }

    /// Three ways in, under a small ticket; the privacy line with a lock under the card.
    private var chooser: some View {
        List {
            Section {
                TicketArt()
                    .frame(maxWidth: .infinity)
                    // Room for the drawing's shadow: the row clips what lies outside it.
                    .padding(.vertical, 16)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
            }
            Section {
                option(L10n.t("Photo or screenshot"), symbol: "photo.on.rectangle", id: "importPhoto") { choosingPhoto = true }
                option(L10n.t("PDF, image or Wallet pass"), symbol: "doc", id: "importFile") { choosingFile = true }
                if VNDocumentCameraViewController.isSupported {
                    option(L10n.t("Scan a paper ticket"), symbol: "doc.viewfinder", id: "importScan") { scanning = true }
                }
            } footer: {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: "lock.fill").imageScale(.small).accessibilityHidden(true)
                    Text("Publit reads the ticket on your iPhone. Nothing is uploaded. Codes that change every few seconds only work in the operator's app.")
                }
                .padding(.top, 4)
            }
        }
        .inkList()
        .navigationTitle(L10n.t("Add ticket"))
        .screenTrail("Pass import")
        .navigationBarTitleDisplayMode(.inline)
    }

    /// One way to add a ticket: symbol in a soft tile, the name, a chevron (like the Settings rows).
    private func option(_ title: String, symbol: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.ink)
                    .frame(width: 28, height: 28)
                    .background(Color.inkFill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .accessibilityHidden(true)
                Text(verbatim: title).foregroundStyle(Color.ink)
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .padding(.vertical, 4)
        }
        .accessibilityIdentifier(id)
    }

    private func open(_ url: URL) async {
        stage = .reading
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        do {
            let type = UTType(filenameExtension: url.pathExtension)
            if url.pathExtension.lowercased() == "pkpass" || Self.walletTypes.contains(where: { type?.conforms(to: $0) == true }) {
                try await openWalletPass(url)
                return
            }
            guard type?.conforms(to: .pdf) == true || type?.conforms(to: .image) == true else {
                throw TicketRecognizer.Failure.unreadable
            }
            let isPDF = type?.conforms(to: .pdf) == true
            let data = try await Task.detached(priority: .userInitiated) {
                let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                guard size <= PassStore.maxDocumentBytes else { throw PassStore.Failure.documentTooLarge }
                let handle = try FileHandle(forReadingFrom: url)
                defer { try? handle.close() }
                let bytes = try handle.read(upToCount: PassStore.maxDocumentBytes + 1) ?? Data()
                guard bytes.count <= PassStore.maxDocumentBytes else { throw PassStore.Failure.documentTooLarge }
                guard !bytes.isEmpty else { throw TicketRecognizer.Failure.unreadable }
                return bytes
            }.value
            try Task.checkCancellation()
            guard isPDF else { await read(data, pdf: false, page: 0); return }
            let count = await Task.detached(priority: .userInitiated) { TicketRecognizer.pageCount(pdf: data) }.value
            if count > 1 {
                if sharedURL != nil, let candidate = try await TicketRecognizer.uniqueTicket(pdf: data, count: count) {
                    await accept(candidate.scan, data: data, pdf: true, page: candidate.page)
                } else { stage = .pages(data, count: count) }
            } else { await read(data, pdf: true, page: 0) }
        } catch is CancellationError {
            // Dismissing the import must never turn into a late save.
        } catch { stage = .failed(error.localizedDescription) }
    }

    /// Apple Wallet passes (#20), e.g. shared from Wallet, Mail or a rail operator's website.
    static let walletTypes: [UTType] = [UTType("com.apple.pkpass") ?? UTType(filenameExtension: "pkpass")].compactMap { $0 }

    /// A Wallet pass: its code exactly as issued and its details, on the check screen.
    private func openWalletPass(_ url: URL) async throws {
        let result = try await Task.detached(priority: .userInitiated) { () throws -> WalletPassImport.Result in
            let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard size <= PassStore.maxDocumentBytes else { throw PassStore.Failure.documentTooLarge }
            return try WalletPassImport.read(pkpass: try Data(contentsOf: url))
        }.value
        try Task.checkCancellation()
        var pass = result.pass
        if let tripId { pass.tripId = tripId }
        // The same pass again: its existing ticket, not a second one.
        if let code = pass.barcode?.dedupeKey, let existing = store.passes.first(where: { $0.barcode?.dedupeKey == code }) {
            // Saved before Publit kept the update address (#325): importing the pass again turns updates on.
            if existing.webService == nil, let webService = pass.webService { store.setWebService(webService, for: existing.id) }
            stage = .review(.edit(store.pass(existing.id) ?? existing))
            return
        }
        stage = .review(.new(pass, document: nil, kind: nil, page: 0, codes: result.codes, colorFromTicket: result.color))
    }

    private func read(_ data: Data, pdf: Bool, page: Int) async {
        stage = .reading
        do {
            let scan = pdf ? try await TicketRecognizer.scan(pdf: data, page: page) : try await TicketRecognizer.scan(imageData: data)
            await accept(scan, data: data, pdf: pdf, page: page)
        } catch is CancellationError {
        } catch {
            stage = .failed(error.localizedDescription)
        }
    }

    private func accept(_ scan: TicketScan, data: Data, pdf: Bool, page: Int) async {
        do {
            try Task.checkCancellation()
            let fingerprint = await Task.detached(priority: .userInitiated) {
                TicketImportPolicy.fingerprint(data, page: page)
            }.value
            try Task.checkCancellation()
            // A reimport reviews the existing pass, not a second draft whose changes would be
            // silently discarded by deduplication on Save. Cancel never changes the stored pass.
            if let existing = store.passes.first(where: { $0.document?.fingerprint == fingerprint }) {
                stage = .review(.edit(existing))
                return
            }
            let draft = TicketTextParser.parse(lines: scan.lines, barcodes: scan.barcodes, strictValidity: sharedURL != nil)
            var pass = TicketPass(draft: draft, barcode: scan.barcodes.first)
            // Added from a trip: it belongs to that trip whatever type was recognised,
            // so changing the type on the check screen does not lose the link.
            if let tripId { pass.tripId = tripId }
            if PassStyle.suggested(forOperator: draft.operatorName) == nil, let color = scan.suggestedColor {
                pass.style = PassStyle(background: color)
            }
            stage = .review(.new(pass, document: data, kind: pdf ? .pdf : .image, page: page,
                                 codes: scan.barcodes, colorFromTicket: scan.suggestedColor))
        } catch is CancellationError {
        } catch { stage = .failed(error.localizedDescription) }
    }
}

/// Multi-page PDFs (e.g. outward and return ticket): choose the page with the ticket.
private struct PagePicker: View {
    let data: Data
    let count: Int
    let choose: (Int) -> Void

    var body: some View {
        ScrollView {
            Text("Which page is the ticket?").font(.headline).padding(.top)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 16)], spacing: 16) {
                ForEach(0..<count, id: \.self) { page in
                    PDFPageChoice(data: data, page: page, choose: choose)
                }
            }
            .padding()
        }
        .navigationTitle(L10n.t("Choose page"))
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct PDFPageChoice: View {
    let data: Data
    let page: Int
    let choose: (Int) -> Void
    @State private var thumbnail: UIImage?

    var body: some View {
        Button { choose(page) } label: {
            VStack {
                Group {
                    if let thumbnail { Image(uiImage: thumbnail).resizable().scaledToFit() }
                    else { LogoLoader(size: 40).frame(height: 180) }
                }
                .frame(maxWidth: .infinity)
                .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10))
                Text(verbatim: L10n.f("Page %lld", page + 1)).font(.subheadline)
            }
        }
        .buttonStyle(.pressable)
        .accessibilityIdentifier("ticketPage-\(page)")
        .task {
            let image = await Task.detached(priority: .userInitiated) {
                TicketRecognizer.renderPage(pdf: data, page: page, maxPixels: 420)
            }.value
            guard !Task.isCancelled else { return }
            thumbnail = image
        }
        .onDisappear { thumbnail = nil }
    }
}

/// VisionKit's document camera: edge detection and perspective correction for paper tickets.
private struct DocumentScanner: UIViewControllerRepresentable {
    let done: (UIImage?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(done: done) }

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let controller = VNDocumentCameraViewController()
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: VNDocumentCameraViewController, context: Context) {}

    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let done: (UIImage?) -> Void
        init(done: @escaping (UIImage?) -> Void) { self.done = done }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            done(scan.pageCount > 0 ? scan.imageOfPage(at: 0) : nil)
        }

        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) { done(nil) }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: Error) { done(nil) }
    }
}
