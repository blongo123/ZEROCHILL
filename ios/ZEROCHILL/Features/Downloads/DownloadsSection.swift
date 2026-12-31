import SwiftUI

/// Downloads list used inside the Library tab. Shows live progress, cancel, retry, delete
/// and plays completed files from Documents/Downloads without a connection.
@MainActor
struct DownloadsSection: View {
    @EnvironmentObject private var theme: AppTheme
    @StateObject private var library = LibraryStore.shared
    @StateObject private var downloads = DownloadManager.shared
    @State private var playback: PlaybackRequest?
    @State private var alertMessage: String?

    var body: some View {
        let _ = library.revision
        let _ = downloads.progress
        let records = library.downloads()
        VStack(alignment: .leading, spacing: 10) {
            if records.isEmpty {
                StateMessageView(
                    icon: "arrow.down.circle",
                    title: "No downloads yet",
                    message: "Videos you download are saved in the Files app under ZEROCHILL/Downloads and play from here without a connection."
                )
            } else {
                ForEach(records) { record in
                    downloadRow(record)
                }
            }
        }
        .fullScreenCover(item: $playback) { request in
            PlayerScreen(request: request)
                .environmentObject(theme)
        }
        .alert("Download", isPresented: Binding(get: { alertMessage != nil }, set: { if !$0 { alertMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(alertMessage ?? "")
        }
    }

    private func downloadRow(_ record: DownloadedItem) -> some View {
        let state = DownloadState(rawValue: record.stateRaw) ?? .queued
        let fileURL = record.localFileName.map { DownloadPaths.fileURL(fileName: $0) }
        let fileExists = fileURL.map { FileManager.default.fileExists(atPath: $0.path) } ?? false
        let canPlay = state == .completed && fileExists
        let fraction = downloads.progress[record.id]
        return HStack(spacing: 8) {
            Button {
                if canPlay {
                    playLocal(record)
                } else if state == .completed {
                    alertMessage = "The file is missing from Documents/Downloads. Delete this entry and download again."
                } else {
                    openRemote(record)
                }
            } label: {
                HStack(spacing: 12) {
                    ZStack {
                        RemoteImage(url: URL(string: record.thumbnailURL ?? ""))
                            .frame(width: 104, height: 66)
                            .clipped()
                        Image(systemName: canPlay ? "play.circle.fill" : "arrow.down.circle")
                            .font(.system(size: 24, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.92))
                            .shadow(color: .black.opacity(0.5), radius: 4)
                    }
                    .frame(width: 104, height: 66)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .background(theme.palette.raised)

                    VStack(alignment: .leading, spacing: 5) {
                        Text(record.title.isEmpty ? "Untitled" : record.title)
                            .font(theme.font(size: 14, weight: .semibold))
                            .foregroundStyle(theme.palette.textPrimary)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        if state == .running, let fraction = fraction {
                            ProgressView(value: min(max(fraction, 0), 1))
                                .tint(theme.palette.accent)
                            Text("\(Int((min(max(fraction, 0), 1) * 100).rounded()))% · \(sizeText(record.totalBytes))")
                                .font(theme.font(size: 11))
                                .foregroundStyle(theme.palette.textMuted)
                        } else {
                            Text(subtitle(record: record, state: state, canPlay: canPlay))
                                .font(theme.font(size: 12))
                                .foregroundStyle(state == .failed ? theme.palette.destructive : theme.palette.textMuted)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(10)
                .glassSurface(16, interactive: true)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            VStack(spacing: 6) {
                if state == .running {
                    Button {
                        theme.tapFeedback()
                        downloads.cancel(recordID: record.id)
                    } label: {
                        rowIcon("xmark")
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Cancel download")
                } else if state == .failed || state == .canceled {
                    Button {
                        theme.tapFeedback()
                        retry(record)
                    } label: {
                        rowIcon("arrow.clockwise")
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Retry download")
                }
                Button(role: .destructive) {
                    theme.tapFeedback()
                    downloads.delete(record: record)
                } label: {
                    rowIcon("trash")
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Delete download")
            }
        }
    }

    private func rowIcon(_ name: String) -> some View {
        Image(systemName: name)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(theme.palette.textMuted)
            .frame(width: 36, height: 36)
            .background(theme.palette.raised, in: Circle())
    }

    private func sizeText(_ bytes: Double) -> String {
        guard bytes > 0 else { return "Downloading" }
        return ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }

    private func subtitle(record: DownloadedItem, state: DownloadState, canPlay: Bool) -> String {
        let size = record.totalBytes > 0 ? ByteCountFormatter.string(fromByteCount: Int64(record.totalBytes), countStyle: .file) : nil
        switch state {
        case .completed:
            if canPlay {
                return [record.sourceName, size ?? "Saved"].compactMap { $0 }.joined(separator: " · ")
            }
            return "File is missing. Delete this entry and download again."
        case .failed:
            return record.errorMessage ?? "Download failed. Tap retry."
        case .running:
            return "Downloading…"
        case .queued:
            return "Queued…"
        case .paused:
            return "Paused \(size ?? "")"
        case .canceled:
            return "Canceled. Tap retry or delete."
        }
    }

    private func retry(_ record: DownloadedItem) {
        Task {
            let result = await downloads.retry(record: record)
            switch result {
            case .started:
                theme.successFeedback()
            case .duplicate:
                alertMessage = "This item is already downloading or downloaded."
            case .failed(let message):
                alertMessage = message
            }
        }
    }

    private func playLocal(_ record: DownloadedItem) {
        guard let fileName = record.localFileName else { return }
        let url = DownloadPaths.fileURL(fileName: fileName)
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        let item = LibraryStore.decode(record.itemJSON) ?? MediaItem(
            id: record.itemID,
            title: record.title,
            thumbnailURL: record.thumbnailURL,
            pageURL: record.pageURL,
            kind: .video,
            sourceID: record.sourceID,
            sourceName: record.sourceName,
            creator: record.creator
        )
        let media = ResolvedMedia(url: url.absoluteString, kind: .video, headers: [:], referer: nil, label: "Downloaded file")
        playback = PlaybackRequest(item: item, media: media, autoplay: true)
    }

    private func openRemote(_ record: DownloadedItem) {
        let item = LibraryStore.decode(record.itemJSON) ?? MediaItem(
            id: record.itemID,
            title: record.title,
            thumbnailURL: record.thumbnailURL,
            pageURL: record.pageURL,
            kind: .video,
            sourceID: record.sourceID,
            sourceName: record.sourceName,
            creator: record.creator
        )
        playback = PlaybackRequest(item: item)
    }
}
