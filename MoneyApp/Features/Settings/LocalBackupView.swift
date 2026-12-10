import SwiftUI
import UniformTypeIdentifiers

/// Full local backup creation and verified restore with pre-restore preview and atomic rollback.
struct LocalBackupView: View {
    @Environment(MoneyStore.self) private var store
    @Environment(\.locale) private var locale
    @State private var backupFile: LocalBackupFile?
    @State private var isPreparingBackup = false
    @State private var isImporterPresented = false
    @State private var restorePhase: RestorePhase = .idle
    @State private var confirmRestore = false
    @State private var loadTask: Task<Void, Never>?

    private enum RestorePhase {
        case idle
        case reading
        case preview(LocalBackupPreview)
        case restored(Int)
        case failed(String)
    }

    var body: some View {
        FinanceRevealGate {
            List {
                Section {
                    if let backupFile {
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
                                if isPreparingBackup { ProgressView() }
                            }
                            .frame(minHeight: Metrics.minTapTarget)
                        }
                        .disabled(isPreparingBackup || store.isWriteBlocked)
                    }
                } header: {
                    SettingsHeader("Export backup")
                } footer: {
                    Text("Includes your accounts, payments, bills, goals, categories, rules and receipt photos with a SHA-256 integrity check.")
                }

                Section {
                    Button {
                        isImporterPresented = true
                    } label: {
                        Label { Text("Choose backup file to restore") } icon: { Image.app("arrow.counterclockwise") }
                            .frame(minHeight: Metrics.minTapTarget)
                    }
                    .disabled(store.isWriteBlocked || store.sharing.isActive)

                    switch restorePhase {
                    case .idle:
                        EmptyView()
                    case .reading:
                        HStack(spacing: 12) {
                            ProgressView()
                            Text("Verifying backup integrity…")
                                .font(.rowDetail)
                                .foregroundStyle(Palette.iron)
                        }
                    case .preview(let preview):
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
                            Button("Restore this backup", role: .destructive) {
                                confirmRestore = true
                            }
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
            .confirmationDialog("Replace all data with this backup?", isPresented: $confirmRestore, titleVisibility: .visible) {
                if case .preview(let preview) = restorePhase {
                    Button("Restore backup", role: .destructive) {
                        performRestore(preview)
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Your current accounts, payments, bills and receipt photos on this iPhone will be replaced.")
            }
            .onDisappear {
                loadTask?.cancel()
                loadTask = nil
            }
        }
    }

    private func prepareBackup() {
        guard !isPreparingBackup else { return }
        isPreparingBackup = true
        let snapshot = store.snapshot
        loadTask?.cancel()
        loadTask = Task {
            let result = await Task.detached(priority: .userInitiated) {
                Result { try LocalBackupService.createArchive(from: snapshot) }
            }.value
            guard !Task.isCancelled else { return }
            isPreparingBackup = false
            switch result {
            case .success(let data):
                backupFile = LocalBackupFile(data: data)
            case .failure(let error):
                restorePhase = .failed(error.localizedDescription)
            }
        }
    }

    private func inspectImportedFile(_ picked: Result<URL, any Error>) {
        loadTask?.cancel()
        switch picked {
        case .failure(let error):
            if (error as? CocoaError)?.code != .userCancelled {
                restorePhase = .failed(LocalBackupError.unreadableFile.localizedDescription)
            }
        case .success(let url):
            restorePhase = .reading
            loadTask = Task {
                let outcome: Result<LocalBackupPreview, Error> = await Task.detached(priority: .userInitiated) {
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    guard let data = try? Data(contentsOf: url) else {
                        return .failure(LocalBackupError.unreadableFile)
                    }
                    return Result { try LocalBackupService.inspect(data) }
                }.value
                guard !Task.isCancelled else { return }
                switch outcome {
                case .success(let preview):
                    restorePhase = .preview(preview)
                case .failure(let error):
                    restorePhase = .failed(error.localizedDescription)
                }
            }
        }
    }

    private func performRestore(_ preview: LocalBackupPreview) {
        do {
            try store.restoreFromBackup(preview)
            backupFile = nil
            restorePhase = .restored(preview.paymentCount)
        } catch {
            restorePhase = .failed(error.localizedDescription)
        }
    }
}
