import SwiftUI
import UniformTypeIdentifiers

/// Explicit state machine for local backup creation and restore verification so
/// conflicting operations are mutually exclusive, export and restore errors are
/// isolated, and stale or cancelled async completions can never corrupt UI state.
struct LocalBackupState {
    enum Operation: Equatable {
        case idle
        case creatingBackup(UUID)
        case verifyingRestore(UUID)
        case restoring

        var isBusy: Bool { self != .idle }

        var isCreatingBackup: Bool {
            if case .creatingBackup = self { return true }
            return false
        }

        var isVerifyingRestore: Bool {
            if case .verifyingRestore = self { return true }
            return false
        }
    }

    enum ExportState {
        case idle
        case ready(LocalBackupFile)
        case failed(String)
    }

    enum RestoreState {
        case idle
        case preview(LocalBackupPreview)
        case restored(Int)
        case restoreFailed(LocalBackupPreview, String)
        case failed(String)

        var preview: LocalBackupPreview? {
            switch self {
            case .preview(let value), .restoreFailed(let value, _): return value
            default: return nil
            }
        }
    }

    private(set) var operation: Operation = .idle
    private(set) var exportState: ExportState = .idle
    private(set) var restoreState: RestoreState = .idle

    mutating func beginCreateBackup(token: UUID = UUID()) -> UUID? {
        guard !operation.isBusy else { return nil }
        if case .failed = exportState { exportState = .idle }
        operation = .creatingBackup(token)
        return token
    }

    mutating func finishCreateBackup(token: UUID, result: Result<LocalBackupFile, any Error>) {
        guard operation == .creatingBackup(token) else { return }
        operation = .idle
        switch result {
        case .success(let file):
            exportState = .ready(file)
        case .failure(let error):
            exportState = .failed(error.localizedDescription)
        }
    }

    mutating func beginVerifyRestore(token: UUID = UUID()) -> UUID? {
        guard !operation.isBusy else { return nil }
        if case .failed = restoreState { restoreState = .idle }
        operation = .verifyingRestore(token)
        return token
    }

    mutating func finishVerifyRestore(token: UUID, result: Result<LocalBackupPreview, any Error>) {
        guard operation == .verifyingRestore(token) else { return }
        operation = .idle
        switch result {
        case .success(let preview):
            restoreState = .preview(preview)
        case .failure(let error):
            restoreState = .failed(error.localizedDescription)
        }
    }

    mutating func recordFilePickerFailure(_ message: String) {
        guard !operation.isBusy else { return }
        restoreState = .failed(message)
    }

    mutating func beginRestore(expectedDigest: String? = nil) -> LocalBackupPreview? {
        guard !operation.isBusy, let preview = restoreState.preview else { return nil }
        if let expectedDigest, preview.archiveDigest != expectedDigest { return nil }
        operation = .restoring
        return preview
    }

    mutating func finishRestore(result: Result<Int, any Error>) {
        guard operation == .restoring else { return }
        operation = .idle
        switch result {
        case .success(let count):
            exportState = .idle
            restoreState = .restored(count)
        case .failure(let error):
            if let preview = restoreState.preview {
                restoreState = .restoreFailed(preview, error.localizedDescription)
            } else {
                restoreState = .failed(error.localizedDescription)
            }
        }
    }

    mutating func cancelActiveOperation() {
        operation = .idle
    }
}

/// Full local backup creation and verified restore with pre-restore preview and transactional rollback.
struct LocalBackupView: View {
    @Environment(MoneyStore.self) private var store
    @Environment(\.locale) private var locale
    @State private var state = LocalBackupState()
    @State private var isImporterPresented = false
    @State private var pendingConfirmDigest: String?
    @State private var exportTask: Task<Void, Never>?
    @State private var verifyTask: Task<Void, Never>?

    var body: some View {
        FinanceRevealGate {
            List {
                Section {
                    if case .ready(let backupFile) = state.exportState {
                        ShareLink(
                            item: backupFile,
                            preview: SharePreview("Koppi Backup", image: Image.app("externaldrive"))
                        ) {
                            Label { Text("Save backup file") } icon: { Image.app("square.and.arrow.up") }
                                .frame(minHeight: Metrics.minTapTarget)
                        }
                    } else {
                        Button {
                            prepareBackup()
                        } label: {
                            HStack {
                                Label { Text("Create full backup") } icon: { Image.app("externaldrive") }
                                Spacer()
                                if state.operation.isCreatingBackup { ProgressView() }
                            }
                            .frame(minHeight: Metrics.minTapTarget)
                        }
                        .disabled(state.operation.isBusy || store.isWriteBlocked)
                    }

                    if case .failed(let message) = state.exportState {
                        Text(message)
                            .font(.rowDetail)
                            .foregroundStyle(Palette.over)
                    }
                } header: {
                    SettingsHeader("Export backup")
                } footer: {
                    Text("Includes your accounts, payments, bills, goals, categories, rules and receipt photos with a SHA-256 integrity check. Exported files contain sensitive financial data and are not encrypted — store them privately.")
                }

                Section {
                    Button {
                        isImporterPresented = true
                    } label: {
                        Label { Text("Choose backup file to restore") } icon: { Image.app("arrow.counterclockwise") }
                            .frame(minHeight: Metrics.minTapTarget)
                    }
                    .disabled(state.operation.isBusy || store.isWriteBlocked || store.sharing.isActive)

                    if state.operation.isVerifyingRestore {
                        HStack(spacing: 12) {
                            ProgressView()
                            Text("Verifying backup integrity…")
                                .font(.rowDetail)
                                .foregroundStyle(Palette.iron)
                        }
                    } else {
                        switch state.restoreState {
                        case .idle:
                            EmptyView()
                        case .preview(let preview), .restoreFailed(let preview, _):
                            VStack(alignment: .leading, spacing: 6) {
                                Text("Backup verified")
                                    .font(.rowTitle)
                                    .foregroundStyle(Palette.ok)
                                LabeledContent("Created", value: preview.createdAt.formatted(date: .abbreviated, time: .shortened))
                                LabeledContent("Accounts", value: "\(preview.cardCount)")
                                LabeledContent("Payments", value: "\(preview.paymentCount)")
                                LabeledContent("Bills", value: "\(preview.billCount)")
                                LabeledContent("Savings goals", value: "\(preview.goalCount)")
                                if preview.attachmentCount > 0 {
                                    LabeledContent("Receipt photos", value: "\(preview.attachmentCount)")
                                }
                                if case .restoreFailed(_, let message) = state.restoreState {
                                    Text(message)
                                        .font(.rowDetail)
                                        .foregroundStyle(Palette.over)
                                }
                                Button("Restore this backup", role: .destructive) {
                                    pendingConfirmDigest = preview.archiveDigest
                                }
                                .disabled(state.operation.isBusy || store.isWriteBlocked || store.sharing.isActive)
                                .frame(maxWidth: .infinity, minHeight: Metrics.minTapTarget)
                                .padding(.top, 4)
                            }
                            .padding(.vertical, 4)
                        case .restored(let paymentCount):
                            Label {
                                Text("Backup restored (^[\(paymentCount) payment](inflect: true)).")
                            } icon: {
                                Image.app("checkmark.circle.fill")
                            }
                            .foregroundStyle(Palette.ok)
                        case .failed(let message):
                            Text(message)
                                .font(.rowDetail)
                                .foregroundStyle(Palette.over)
                        }
                    }
                } header: {
                    SettingsHeader("Restore backup")
                } footer: {
                    if store.sharing.isActive {
                        Text("Leave your shared plan before restoring a local backup.")
                    } else {
                        Text("Restoring replaces all data on this iPhone after verifying the backup checksum. If writing fails, your existing data stays intact.")
                    }
                }

                TabBarPushedListClearance()
            }
            .listStyle(.insetGrouped)
            .softTopEdge()
            .navigationTitle("Backup & restore")
            .toolbarTitleDisplayMode(.inlineLarge)
            .fileImporter(isPresented: $isImporterPresented, allowedContentTypes: [.json]) { result in
                inspectImportedFile(result)
            }
            .confirmationDialog(
                "Replace all data with this backup?",
                isPresented: Binding(
                    get: { pendingConfirmDigest != nil },
                    set: { if !$0 { pendingConfirmDigest = nil } }
                ),
                titleVisibility: .visible
            ) {
                if let digest = pendingConfirmDigest,
                   state.restoreState.preview?.archiveDigest == digest,
                   !state.operation.isBusy {
                    Button("Restore backup", role: .destructive) {
                        pendingConfirmDigest = nil
                        performRestore(expectedDigest: digest)
                    }
                }
                Button("Cancel", role: .cancel) {
                    pendingConfirmDigest = nil
                }
            } message: {
                Text("Your current accounts, payments, bills and receipt photos on this iPhone will be replaced.")
            }
            .onAppear {
                LocalBackupService.cleanupTemporaryBackups()
            }
            .onDisappear {
                pendingConfirmDigest = nil
                exportTask?.cancel()
                exportTask = nil
                verifyTask?.cancel()
                verifyTask = nil
                state.cancelActiveOperation()
            }
        }
    }

    private func prepareBackup() {
        guard !store.isWriteBlocked, let token = state.beginCreateBackup() else { return }
        let snapshot = store.snapshot
        exportTask?.cancel()
        exportTask = Task {
            let worker = Task.detached(priority: .userInitiated) {
                Result { try LocalBackupService.createArchive(from: snapshot) }
            }
            let result = await withTaskCancellationHandler {
                await worker.value
            } onCancel: {
                worker.cancel()
            }
            guard !Task.isCancelled else {
                if state.operation == .creatingBackup(token) { state.cancelActiveOperation() }
                return
            }
            state.finishCreateBackup(token: token, result: result.map { LocalBackupFile(data: $0) })
        }
    }

    private func inspectImportedFile(_ picked: Result<URL, any Error>) {
        guard !state.operation.isBusy else { return }
        switch picked {
        case .failure(let error):
            if (error as? CocoaError)?.code != .userCancelled {
                state.recordFilePickerFailure(LocalBackupError.unreadableFile.localizedDescription)
            }
        case .success(let url):
            guard let token = state.beginVerifyRestore() else { return }
            verifyTask?.cancel()
            verifyTask = Task {
                let worker = Task.detached(priority: .userInitiated) {
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    return Result {
                        let data: Data
                        do { data = try LocalBackupService.readArchive(at: url) }
                        catch is CancellationError { throw CancellationError() }
                        catch let error as LocalBackupError { throw error }
                        catch { throw LocalBackupError.unreadableFile }
                        return try LocalBackupService.inspect(data)
                    }
                }
                let outcome: Result<LocalBackupPreview, Error> = await withTaskCancellationHandler {
                    await worker.value
                } onCancel: {
                    worker.cancel()
                }
                guard !Task.isCancelled else {
                    if state.operation == .verifyingRestore(token) { state.cancelActiveOperation() }
                    return
                }
                state.finishVerifyRestore(token: token, result: outcome)
            }
        }
    }

    private func performRestore(expectedDigest: String) {
        guard !store.isWriteBlocked,
              !store.sharing.isActive,
              let preview = state.beginRestore(expectedDigest: expectedDigest) else { return }
        do {
            try store.restoreFromBackup(preview)
            state.finishRestore(result: .success(preview.paymentCount))
        } catch {
            state.finishRestore(result: .failure(error))
        }
    }
}
