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
    /// The file as imported when the ticket is read from something inside it (an email's attachment) or it is not the
    /// shown document (a Wallet pass, calendar file, email): kept with the ticket, and what a signed-in rider's account gets.
    @State private var original: Original?

    struct Original {
        var source: TicketPass.Source
        var data: Data
    }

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
                case .review(let mode): PassEditorView(mode: mode, original: original?.data) { dismiss() }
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
        .onDisappear {
            if !scanning && !choosingFile && !choosingPhoto { readingTask?.cancel() }
        }
        .photosPicker(isPresented: $choosingPhoto, selection: $photo, matching: .images)
        .task { if let sharedURL { await open(sharedURL) } }
        .fileImporter(isPresented: $choosingFile, allowedContentTypes: [.pdf, .image] + Self.walletTypes + Self.calendarTypes + Self.emailTypes) { result in
            guard case .success(let url) = result else { return }
            readingTask?.cancel()
            readingTask = Task { await open(url) }
        }
        .onChange(of: photo) { _, item in
            guard let item else { return }
            readingTask?.cancel()
            readingTask = Task {
                stage = .reading
                original = nil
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
                original = nil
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

    private var chooser: some View {
        List {
            Section {
                Button { choosingPhoto = true } label: {
                    Label(L10n.t("Photo or screenshot"), systemImage: "photo.on.rectangle")
                }
                .accessibilityIdentifier("importPhoto")
                Button { choosingFile = true } label: {
                    Label(L10n.t("PDF, image, Wallet pass, calendar or email file"), systemImage: "doc")
                }
                .accessibilityIdentifier("importFile")
                if VNDocumentCameraViewController.isSupported {
                    Button { scanning = true } label: {
                        Label(L10n.t("Scan a paper ticket"), systemImage: "doc.viewfinder")
                    }
                }
            } footer: {
                Text("Publit reads the ticket on your iPhone. Signed out, it stays on this iPhone. Signed in to a Sherlane account, the ticket and its file are copied to your account. Codes that change every few seconds only work in the operator's app.")
            }
        }
        .inkList()
        .navigationTitle(L10n.t("Add ticket"))
        .screenTrail("Pass import")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func open(_ url: URL) async {
        stage = .reading
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        original = nil
        do {
            let type = UTType(filenameExtension: url.pathExtension)
            let ext = url.pathExtension.lowercased()
            let isWallet = ext == "pkpass" || Self.walletTypes.contains(where: { type?.conforms(to: $0) == true })
            let isCalendar = ext == "ics" || Self.calendarTypes.contains(where: { type?.conforms(to: $0) == true })
            let isEmail = ext == "eml" || Self.emailTypes.contains(where: { type?.conforms(to: $0) == true })
            guard isWallet || isCalendar || isEmail || type?.conforms(to: .pdf) == true || type?.conforms(to: .image) == true else {
                throw TicketRecognizer.Failure.unreadable
            }
            let data = try await Self.load(url)
            try Task.checkCancellation()
            if isWallet {
                original = Original(source: .pkpass, data: data)
                try await openWalletPass(data)
            } else if isCalendar {
                original = Original(source: .calendar, data: data)
                try openCalendar(data)
            } else if isEmail {
                original = Original(source: .email, data: data)
                try await openEmail(data)
            } else {
                await openDocument(data, pdf: type?.conforms(to: .pdf) == true)
            }
        } catch is CancellationError {
            // Dismissing the import must never turn into a late save.
        } catch { stage = .failed(error.localizedDescription) }
    }

    /// A file's bytes, refused above the document limit.
    private static func load(_ url: URL) async throws -> Data {
        try await Task.detached(priority: .userInitiated) {
            let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard size <= PassStore.maxDocumentBytes else { throw PassStore.Failure.documentTooLarge }
            let handle = try FileHandle(forReadingFrom: url)
            defer { try? handle.close() }
            let bytes = try handle.read(upToCount: PassStore.maxDocumentBytes + 1) ?? Data()
            guard bytes.count <= PassStore.maxDocumentBytes else { throw PassStore.Failure.documentTooLarge }
            guard !bytes.isEmpty else { throw TicketRecognizer.Failure.unreadable }
            return bytes
        }.value
    }

    /// A PDF (page picker for several pages) or an image, read on this iPhone.
    private func openDocument(_ data: Data, pdf isPDF: Bool) async {
        guard isPDF else { await read(data, pdf: false, page: 0); return }
        let count = await Task.detached(priority: .userInitiated) { TicketRecognizer.pageCount(pdf: data) }.value
        do {
            if count > 1 {
                if sharedURL != nil, let candidate = try await TicketRecognizer.uniqueTicket(pdf: data, count: count) {
                    await accept(candidate.scan, data: data, pdf: true, page: candidate.page)
                } else { stage = .pages(data, count: count) }
            } else { await read(data, pdf: true, page: 0) }
        } catch is CancellationError {
        } catch { stage = .failed(error.localizedDescription) }
    }

    /// Apple Wallet passes (#20), e.g. shared from Wallet, Mail or a rail operator's website.
    static let walletTypes: [UTType] = [UTType("com.apple.pkpass") ?? UTType(filenameExtension: "pkpass")].compactMap { $0 }
    /// A booking's calendar file (`.ics`).
    static let calendarTypes: [UTType] = [UTType.calendarEvent, UTType("com.apple.ical.ics"), UTType(filenameExtension: "ics")].compactMap { $0 }
    /// A saved email (`.eml`).
    static let emailTypes: [UTType] = [UTType("com.apple.mail.email"), UTType("public.email-message"), UTType(filenameExtension: "eml")].compactMap { $0 }

    /// An email: its attached ticket read as that file, else its text. The email is kept as the ticket's original.
    private func openEmail(_ data: Data) async throws {
        let message = try await Task.detached(priority: .userInitiated) { try EmailTicketImport.parse(data) }.value
        try Task.checkCancellation()
        guard let attachment = message.ticketAttachment, let kind = attachment.kind else {
            var pass = EmailTicketImport.pass(fromText: message)
            if let tripId { pass.tripId = tripId }
            stage = .review(.new(pass, document: nil, kind: nil, page: 0, codes: [], colorFromTicket: nil))
            return
        }
        switch kind {
        case .pkpass: try await openWalletPass(attachment.data, source: .email)
        case .calendar: try openCalendar(attachment.data, source: .email)
        case .pdf: await openDocument(attachment.data, pdf: true)
        case .image: await openDocument(attachment.data, pdf: false)
        }
    }

    /// A calendar file: the event's times and text, on the check screen. Inside an email, its source is the email.
    private func openCalendar(_ data: Data, source: TicketPass.Source = .calendar) throws {
        var pass = try CalendarTicketImport.read(ics: data)
        pass.source = source
        if let tripId { pass.tripId = tripId }
        stage = .review(.new(pass, document: nil, kind: nil, page: 0, codes: [], colorFromTicket: nil))
    }

    /// A Wallet pass: its code exactly as issued and its details, on the check screen.
    private func openWalletPass(_ data: Data, source: TicketPass.Source = .pkpass) async throws {
        let result = try await Task.detached(priority: .userInitiated) { try WalletPassImport.read(pkpass: data) }.value
        try Task.checkCancellation()
        var pass = result.pass
        pass.source = source
        if let tripId { pass.tripId = tripId }
        // The same pass again: its existing ticket, not a second one.
        if let code = pass.barcode?.dedupeKey, let existing = store.passes.first(where: { $0.barcode?.dedupeKey == code }) {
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
            // Read from an email's attachment: the email is the ticket's original.
            pass.source = original?.source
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
        .buttonStyle(.plain)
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
