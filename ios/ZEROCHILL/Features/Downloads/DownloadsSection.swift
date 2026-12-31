import SwiftUI

/// Downloads list used inside the Library tab. Shows each saved file with state and a play button.
@MainActor
struct DownloadsSection: View {
    @EnvironmentObject private var theme: AppTheme
    @StateObject private var library = LibraryStore.shared
    @State private var playback: PlaybackRequest?

    var body: some View {
        let _ = library.revision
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
    }

    private func downloadRow(_ record: DownloadedItem) -> some View {
        let state = DownloadState(rawValue: record.stateRaw) ?? .queued
        let fileURL = record.localFileName.map { DownloadPaths.fileURL(fileName: $0) }
        let fileExists = fileURL.map { FileManager.default.fileExists(atPath: $0.path) } ?? false
        let canPlay = state == .completed && fileExists
        return HStack(spacing: 8) {
            Button {
                if canPlay {
                    playLocal(record)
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

                    VStack(alignment: .leading, spacing: 4) {
                        Text(record.title.isEmpty ? "Untitled" : record.title)
                            .font(theme.font(size: 14, weight: .semibold))
                            .foregroundStyle(theme.palette.textPrimary)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        Text(subtitle(record: record, state: state, canPlay: canPlay))
                            .font(theme.font(size: 12))
                            .foregroundStyle(state == .failed ? theme.palette.destructive : theme.palette.textMuted)
                            .lineLimit(2)
                    }
                    Spacer(minLength: 0)
                }
                .padding(10)
                .glassSurface(16, interactive: true)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button(role: .destructive) {
                theme.tapFeedback()
                delete(record)
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(theme.palette.textMuted)
                    .frame(width: 38, height: 38)
                    .background(theme.palette.raised, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Delete download")
        }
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
            return record.errorMessage ?? "Download failed."
        case .running:
            return "Downloading… \(size ?? "")"
        case .queued:
            return "Queued…"
        case .paused:
            return "Paused \(size ?? "")"
        case .canceled:
            return "Canceled. Tap to open the source item."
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

    private func delete(_ record: DownloadedItem) {
        if let fileName = record.localFileName {
            let url = DownloadPaths.fileURL(fileName: fileName)
            try? FileManager.default.removeItem(at: url)
        }
        library.deleteDownload(record)
    }
}
