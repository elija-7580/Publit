// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// Ticket import through SherlaneAPI: pick a photo or a PDF, answer once whether an AI may read tickets, upload, follow the
/// reading, then check the fields it gives. Nothing becomes a ticket until the rider taps Save ticket.
struct SherlaneImportView: View {
    @Environment(\.dismiss) private var dismiss
    /// Set when the form opens for a reading that is already ready (a wallet card): its fields are shown at once.
    let readyBlobKey: String?
    @State private var photo: PhotosPickerItem?
    @State private var showsFileImporter = false
    @State private var showsConsent = false
    @State private var consent: SherlaneImport.Consent?
    @State private var pending: PendingFile?
    @State private var phase: Phase = .idle

    /// A file the rider picked, held until the consent question is answered.
    private struct PendingFile {
        let data: Data
        let name: String
        let mimeType: String
    }

    private enum Phase: Equatable {
        case idle
        case uploading
        /// The AI reading runs; the upload's blob key is polled.
        case reading(String)
        case ready(SherlaneImport.Upload)
        case saving
        case saved
        case failed(String)
    }

    init(readyBlobKey: String? = nil) {
        self.readyBlobKey = readyBlobKey
    }

    var body: some View {
        List {
            Section {
                PhotosPicker(selection: $photo, matching: .images) {
                    Label(L10n.t("Choose a photo"), systemImage: "photo")
                }
                Button {
                    showsFileImporter = true
                } label: {
                    Label(L10n.t("Choose a PDF"), systemImage: "doc")
                }
            } footer: {
                Text("The file goes to Publit's server to be read. Nothing becomes a ticket until you save it.")
            }
            statusSection
        }
        .navigationTitle(L10n.t("Import a ticket"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button(L10n.t("Close")) { dismiss() } }
        }
        .task { consent = try? await SherlaneImport.consent() }
        .task { await openRememberedReading() }
        .onChange(of: photo) { _, item in
            guard let item else { return }
            Task { await loadPhoto(item) }
        }
        .fileImporter(isPresented: $showsFileImporter, allowedContentTypes: [.pdf]) { result in
            switch result {
            case .success(let url): Task { await loadPDF(url) }
            case .failure: phase = .failed(L10n.t("Couldn't open that file."))
            }
        }
        .alert(L10n.t("Let AI read your tickets?"), isPresented: $showsConsent) {
            Button(L10n.t("Allow")) { Task { await answerConsent(true) } }
            Button(L10n.t("Not now"), role: .cancel) { Task { await answerConsent(false) } }
        } message: {
            Text("Publit sends this file to an AI reader once, to fill in the fields. You check them before anything is saved.")
        }
    }

    @ViewBuilder
    private var statusSection: some View {
        switch phase {
        case .idle:
            EmptyView()
        case .uploading:
            Section { HStack { ProgressView(); Text("Uploading…") } }
        case .reading:
            Section {
                HStack { ProgressView(); Text("An AI is reading your ticket. This can take a minute.") }
            }
        case .ready(let upload):
            Section {
                if let extraction = upload.extraction, hasFields(extraction) {
                    if let name = extraction.ticketName { LabeledContent(L10n.t("Ticket"), value: name) }
                    if let route = extraction.routeDescription { LabeledContent(L10n.t("Route"), value: route) }
                    if let origin = extraction.originName { LabeledContent(L10n.t("From"), value: origin) }
                    if let destination = extraction.destinationName { LabeledContent(L10n.t("To"), value: destination) }
                } else {
                    Text("No details could be read from this file.").foregroundStyle(.secondary)
                }
            } header: {
                Text("What was read")
            } footer: {
                Text("Check these. Nothing is saved until you tap Save ticket.")
            }
            Section {
                Button(L10n.t("Save ticket")) { Task { await save(upload) } }
            }
        case .saving:
            Section { HStack { ProgressView(); Text("Saving…") } }
        case .saved:
            Section {
                Label(L10n.t("Ticket saved. Open Tickets to see it."), systemImage: "checkmark.circle")
            }
        case .failed(let text):
            Section {
                Text(verbatim: text).foregroundStyle(.red)
            }
        }
    }

    /// Opens the form of a reading that is ready (`readyBlobKey`); a failed call says so, never a guessed form.
    private func openRememberedReading() async {
        guard let readyBlobKey else { return }
        do {
            phase = .ready(try await SherlaneImport.readingForm(blobKey: readyBlobKey))
        } catch {
            phase = .failed(ApiMessages.text(for: error))
        }
    }

    private func hasFields(_ e: SherlaneImport.Extraction) -> Bool {
        [e.ticketName, e.routeDescription, e.originName, e.destinationName].contains { $0?.isEmpty == false }
    }

    // MARK: Picking

    private func loadPhoto(_ item: PhotosPickerItem) async {
        photo = nil
        guard let data = try? await item.loadTransferable(type: Data.self) else {
            phase = .failed(L10n.t("Couldn't open that file."))
            return
        }
        let type = item.supportedContentTypes.first
        let ext = type?.preferredFilenameExtension ?? "jpg"
        await start(PendingFile(data: data, name: "ticket.\(ext)", mimeType: type?.preferredMIMEType ?? "image/jpeg"))
    }

    private func loadPDF(_ url: URL) async {
        guard url.startAccessingSecurityScopedResource() else {
            phase = .failed(L10n.t("Couldn't open that file."))
            return
        }
        defer { url.stopAccessingSecurityScopedResource() }
        guard let data = try? Data(contentsOf: url) else {
            phase = .failed(L10n.t("Couldn't open that file."))
            return
        }
        await start(PendingFile(data: data, name: url.lastPathComponent, mimeType: "application/pdf"))
    }

    /// Asks the consent question once (when the AI is open to the account and not answered yet), then uploads.
    private func start(_ file: PendingFile) async {
        pending = file
        if consent?.available == true, consent?.allowed == nil {
            showsConsent = true
            return
        }
        await upload(file, allowReading: consent?.allowed == true)
    }

    /// "Allow" is recorded; "Not now" uploads without an AI reading and asks again next time.
    private func answerConsent(_ allowed: Bool) async {
        guard let file = pending else { return }
        if allowed {
            do {
                try await SherlaneImport.setConsent(true)
                consent = SherlaneImport.Consent(available: true, allowed: true)
            } catch {
                phase = .failed(ApiMessages.textOr(for: error, screenGeneric: L10n.t("Couldn't save your answer. Try again.")))
                return
            }
        }
        await upload(file, allowReading: allowed)
    }

    // MARK: Upload and reading

    private func upload(_ file: PendingFile, allowReading: Bool) async {
        phase = .uploading
        do {
            let uploaded = try await SherlaneImport.upload(data: file.data, fileName: file.name, mimeType: file.mimeType,
                                                           allowReading: allowReading)
            guard uploaded.reading != nil else {
                phase = .ready(uploaded)
                return
            }
            phase = .reading(uploaded.blobKey)
            let done = try await SherlaneImport.waitForReading(blobKey: uploaded.blobKey)
            switch done.state {
            case "Ready":
                phase = .ready(try await SherlaneImport.readingForm(blobKey: uploaded.blobKey))
            case "Failed":
                phase = .failed(done.failure ?? L10n.t("We could not read this ticket. Try a clearer photo."))
            default:
                phase = .failed(L10n.t("The reading is still running. Open Import again in a few minutes."))
            }
        } catch {
            phase = .failed(ApiMessages.text(for: error))
        }
    }

    // MARK: Save

    private struct SaveBody: Encodable {
        /// `ImportSource`: Photo 1, Pdf 2.
        let source: Int
        let ticketName: String?
        let routeDescription: String?
        let originName: String?
        let destinationName: String?
        let sourceFileBlobKey: String?
    }

    /// Creates the ticket from the checked fields (`POST importedtickets`). The file and its code stay with the ticket.
    private func save(_ upload: SherlaneImport.Upload) async {
        phase = .saving
        let fields = upload.extraction
        let isPDF = upload.contentType == "application/pdf"
        let body = SaveBody(source: isPDF ? 2 : 1,
                            ticketName: fields?.ticketName,
                            routeDescription: fields?.routeDescription,
                            originName: fields?.originName,
                            destinationName: fields?.destinationName,
                            sourceFileBlobKey: upload.blobKey)
        do {
            try await SherlaneClient.shared.postVoid("importedtickets", body: body)
            phase = .saved
        } catch {
            phase = .failed(ApiMessages.text(for: error))
        }
    }
}
