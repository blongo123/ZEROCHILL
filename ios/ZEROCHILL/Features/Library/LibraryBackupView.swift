import SwiftUI
import UniformTypeIdentifiers

/// Backup & Restore screen: export a JSON file through the share sheet or restore one with the file picker.
@MainActor
struct LibraryBackupView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var theme: AppTheme
    @StateObject private var library = LibraryStore.shared

    @State private var exportURL: URL?
    @State private var exportError: String?
    @State private var showImporter = false
    @State private var pendingBackup: LibraryBackup?
    @State private var pendingName = ""
    @State private var restoreMessage: String?
    @State private var restoreError: String?
    @State private var showRestoreConfirm = false

    var body: some View {
        let _ = library.revision
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    SectionTitle(
                        title: "Export",
                        subtitle: "Create a JSON backup of favorites, Watch Later, history, collections, favorite creators and recent searches."
                    )
                    VStack(alignment: .leading, spacing: 10) {
                        if let exportURL = exportURL {
                            ShareLink(item: exportURL) {
                                PrimaryActionLabel(title: "Share backup file", icon: "square.and.arrow.up")
                            }
                            .buttonStyle(.plain)
                            Text(exportURL.lastPathComponent)
                                .font(theme.font(size: 12))
                                .foregroundStyle(theme.palette.textMuted)
                                .lineLimit(1)
                        } else {
                            Button {
                                prepareExport()
                            } label: {
                                PrimaryActionLabel(title: "Prepare backup", icon: "externaldrive.badge.plus")
                            }
                            .buttonStyle(.plain)
                        }
                        if let exportError = exportError {
                            Text(exportError)
                                .font(theme.font(size: 12, weight: .semibold))
                                .foregroundStyle(theme.palette.destructive)
                        }
                        Text("Downloads and the Smart Cache are not part of the backup. Saved items keep their source and page link; media URLs are resolved again when you open them.")
                            .font(theme.font(size: 12))
                            .foregroundStyle(theme.palette.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(14)
                    .glassSurface(20)

                    SectionTitle(
                        title: "Restore",
                        subtitle: "Load a ZEROCHILL library backup file. This replaces the local library on this device."
                    )
                    VStack(alignment: .leading, spacing: 10) {
                        Button {
                            showImporter = true
                        } label: {
                            SecondaryActionLabel(title: "Choose backup file", icon: "folder")
                        }
                        .buttonStyle(.plain)

                        if let pendingBackup = pendingBackup {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(pendingName)
                                    .font(theme.font(size: 13, weight: .semibold))
                                    .foregroundStyle(theme.palette.textPrimary)
                                    .lineLimit(1)
                                Text(pendingBackup.summary)
                                    .font(theme.font(size: 12))
                                    .foregroundStyle(theme.palette.textSecondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Button {
                                showRestoreConfirm = true
                            } label: {
                                PrimaryActionLabel(title: "Restore this backup", icon: "arrow.counterclockwise")
                            }
                            .buttonStyle(.plain)
                        }
                        if let restoreMessage = restoreMessage {
                            Text(restoreMessage)
                                .font(theme.font(size: 13, weight: .semibold))
                                .foregroundStyle(theme.palette.success)
                        }
                        if let restoreError = restoreError {
                            Text(restoreError)
                                .font(theme.font(size: 13, weight: .semibold))
                                .foregroundStyle(theme.palette.destructive)
                        }
                        Text("Restoring is local. Nothing is uploaded anywhere.")
                            .font(theme.font(size: 12))
                            .foregroundStyle(theme.palette.textSecondary)
                    }
                    .padding(14)
                    .glassSurface(20)
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 24)
                .readableWidth(720)
            }
            .scrollIndicators(.hidden)
            .background(theme.palette.background.ignoresSafeArea())
            .navigationTitle("Backup & Restore")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .font(theme.font(size: 15, weight: .semibold))
                }
            }
        }
        .onAppear {
            if exportURL == nil && exportError == nil {
                prepareExport()
            }
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.json]) { result in
            handleImport(result)
        }
        .alert("Replace local library?", isPresented: $showRestoreConfirm) {
            Button("Restore", role: .destructive) { restorePending() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Favorites, Watch Later, history, collections, favorite creators and recent searches on this device are replaced by the backup. Downloads and settings stay as they are.")
        }
    }

    private func prepareExport() {
        exportError = nil
        do {
            exportURL = try BackupService.writeBackupToTemporaryFile()
        } catch {
            exportError = "Could not create the backup: \(error.localizedDescription)"
        }
    }

    private func handleImport(_ result: Result<URL, Error>) {
        restoreMessage = nil
        restoreError = nil
        pendingBackup = nil
        pendingName = ""
        switch result {
        case .success(let url):
            do {
                let backup = try BackupService.readBackup(from: url)
                pendingBackup = backup
                pendingName = url.lastPathComponent
            } catch {
                restoreError = error.localizedDescription
            }
        case .failure(let error):
            restoreError = error.localizedDescription
        }
    }

    private func restorePending() {
        guard let backup = pendingBackup else { return }
        BackupService.restore(backup)
        pendingBackup = nil
        pendingName = ""
        restoreMessage = "Backup restored."
        exportURL = nil
        exportError = nil
        theme.successFeedback()
        prepareExport()
    }
}
