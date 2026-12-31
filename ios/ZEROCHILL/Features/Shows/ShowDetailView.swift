import SwiftUI

/// Show detail page: hero, Play/Resume, save, description and related episodes.
@MainActor
struct ShowDetailView: View {
    let item: MediaItem

    @EnvironmentObject private var theme: AppTheme
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var detail: SourceDetail?
    @State private var isLoading = false
    @State private var didLoad = false
    @State private var errorMessage: String?
    @State private var playback: PlaybackRequest?
    @State private var showSave = false

    private var displayItem: MediaItem {
        detail?.item ?? item
    }

    private var resumeSeconds: Double? {
        guard let seconds = ResumeStore.seconds(for: item.id), seconds > 3 else { return nil }
        return seconds
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                hero

                HStack(spacing: 10) {
                    Button {
                        theme.tapFeedback()
                        playback = PlaybackRequest(item: displayItem)
                    } label: {
                        PrimaryActionLabel(title: resumeSeconds != nil ? "Resume" : "Play", icon: "play.fill")
                    }
                    .buttonStyle(.plain)

                    Button {
                        theme.tapFeedback()
                        showSave = true
                    } label: {
                        SecondaryActionLabel(title: "Save", icon: "bookmark")
                    }
                    .buttonStyle(.plain)
                    .frame(width: 112)
                }

                if let description = detail?.details, !description.isEmpty {
                    Text(description)
                        .font(theme.font(size: 14))
                        .foregroundStyle(theme.palette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if isLoading && detail == nil {
                    LoadingStateView(message: "Loading details…")
                }

                if let error = errorMessage, detail == nil {
                    StateMessageView(
                        icon: "exclamationmark.triangle",
                        title: "Details did not load",
                        message: error,
                        actionTitle: "Try again",
                        action: { Task { await load(force: true) } },
                        isError: true
                    )
                }

                if let detail = detail, !detail.related.isEmpty {
                    SectionTitle(title: "More like this", subtitle: "\(detail.related.count) related items")
                    LazyVStack(spacing: 10) {
                        ForEach(detail.related) { related in
                            NavigationLink(value: ShowsRoute.detail(related)) {
                                MediaRow(item: related)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 30)
            .readableWidth(840)
        }
        .scrollIndicators(.hidden)
        .background(theme.palette.background.ignoresSafeArea())
        .navigationTitle(displayItem.shortTitle)
        .navigationBarTitleDisplayMode(.inline)
        .task { await load(force: false) }
        .fullScreenCover(item: $playback) { request in
            PlayerScreen(request: request)
                .environmentObject(theme)
        }
        .sheet(isPresented: $showSave) {
            MediaSaveSheet(item: displayItem)
                .environmentObject(theme)
        }
    }

    private var heroHeight: CGFloat {
        sizeClass == .regular ? 320 : 210
    }

    private var hero: some View {
        ZStack(alignment: .bottomLeading) {
            RemoteImage(url: URL(string: displayItem.thumbnailURL ?? ""))
                .frame(maxWidth: .infinity)
                .frame(height: heroHeight)
                .clipped()
            LinearGradient(
                colors: [Color.clear, Color.black.opacity(0.86)],
                startPoint: .center,
                endPoint: .bottom
            )
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    SourceBadge(text: displayItem.sourceName)
                    PillLabel(text: displayItem.kind == .video ? "Video" : "Gallery", icon: displayItem.kind == .video ? "play.fill" : "photo")
                }
                Text(displayItem.shortTitle)
                    .font(theme.font(size: 20, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(3)
                if let creator = displayItem.creator, !creator.isEmpty {
                    Text(creator)
                        .font(theme.font(size: 13, weight: .medium))
                        .foregroundStyle(.white.opacity(0.78))
                        .lineLimit(1)
                }
            }
            .padding(14)
        }
        .frame(height: heroHeight)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(Color.white.opacity(0.08), lineWidth: 0.8)
        )
    }

    private func load(force: Bool) async {
        if didLoad && !force { return }
        didLoad = true
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        guard let adapter = SourceRegistry.shared.adapter(id: item.sourceID) else {
            errorMessage = "The source for this item is not available."
            return
        }
        do {
            let result = try await adapter.detail(for: item)
            detail = result
        } catch is CancellationError {
            return
        } catch {
            errorMessage = error.localizedDescription
            Diagnostics.shared.record("shows", "Detail failed for \(item.sourceID): \(error.localizedDescription)")
        }
    }
}
