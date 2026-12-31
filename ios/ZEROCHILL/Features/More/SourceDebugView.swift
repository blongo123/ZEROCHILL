import SwiftUI
import UIKit

/// Debug screen for Milestone 2: shows the active configuration, lists enabled
/// adapters, runs source calls and shows the raw result or error.
struct SourceDebugView: View {
    @EnvironmentObject private var theme: AppTheme
    @StateObject private var store = SourceConfigStore.shared
    @StateObject private var registry = SourceRegistry.shared
    @StateObject private var diagnostics = Diagnostics.shared

    @State private var query = ""
    @State private var mode: Mode = .latest
    @State private var results: [DebugResult] = []
    @State private var resultHeader = ""
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var selectedMedia: MediaItem?
    @State private var resolvedDetail: SourceDetail?
    @State private var resolveError: String?
    @State private var isResolving = false
    @State private var refreshing = false
    @State private var playbackRequest: PlaybackRequest?

    enum Mode: String, CaseIterable, Identifiable {
        case latest
        case hot
        case popular
        case creators

        var id: String { rawValue }

        var title: String {
            switch self {
            case .latest: return "New"
            case .hot: return "Hot"
            case .popular: return "Popular"
            case .creators: return "Creators"
            }
        }

        var listKind: ListKind? {
            switch self {
            case .latest: return .latest
            case .hot: return .hot
            case .popular: return .popular
            case .creators: return nil
            }
        }
    }

    struct DebugResult: Identifiable {
        let id: String
        let media: MediaItem?
        let creator: CreatorItem?

        var title: String {
            media?.title ?? creator?.name ?? "Untitled"
        }

        var subtitle: String {
            if let media = media {
                return [media.sourceName, media.kind.rawValue, media.creator].compactMap { $0 }.joined(separator: " · ")
            }
            if let creator = creator {
                return "\(creator.sourceName) · creator"
            }
            return ""
        }

        var thumbnail: URL? {
            let raw = media?.thumbnailURL ?? creator?.avatarURL
            return raw.flatMap { URL(string: $0) }
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                configSection
                adapterSection
                testerSection
                if let errorMessage = errorMessage {
                    StateMessageView(icon: "exclamationmark.triangle", title: "Source call failed", message: errorMessage, isError: true)
                }
                if isLoading {
                    LoadingStateView(message: "Contacting source…")
                }
                resultsSection
                diagnosticsSection
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 30)
            .readableWidth(860)
        }
        .scrollIndicators(.hidden)
        .background(theme.palette.background.ignoresSafeArea())
        .navigationTitle("Source Debug")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $selectedMedia) { item in
            resolveSheet(for: item)
        }
    }

    // MARK: - Sections

    private var configSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(title: "Configuration", subtitle: "Bundled defaults and remote override")
            VStack(spacing: 0) {
                InfoRow(title: "Active version", value: store.config.map { "v\($0.configVersion)" } ?? "none")
                rowDivider
                InfoRow(title: "Origin", value: store.origin)
                rowDivider
                InfoRow(title: "Schema", value: store.config.map { String($0.schemaVersion) } ?? "—")
                rowDivider
                InfoRow(title: "Updated at", value: store.config?.updatedAt ?? "—")
                rowDivider
                InfoRow(title: "Remote override", value: AppConfig.remoteConfigConfigured ? "configured" : "needs public key")
                if let last = store.lastRefreshAttempt {
                    rowDivider
                    InfoRow(title: "Last remote check", value: last.formatted(date: .abbreviated, time: .shortened))
                }
                if let loadError = store.loadError {
                    rowDivider
                    InfoRow(title: "Bundled config error", value: loadError)
                }
                if let refreshError = store.lastRefreshError {
                    rowDivider
                    InfoRow(title: "Remote status", value: refreshError)
                }
            }
            .glassSurface(20)

            Button {
                refresh()
            } label: {
                SecondaryActionLabel(title: refreshing ? "Checking remote override…" : "Check remote override now", icon: "arrow.clockwise")
            }
            .buttonStyle(.plain)
            .disabled(refreshing)
        }
    }

    private var adapterSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(title: "Adapters", subtitle: "Every source lives behind SourceAdapter")
            if registry.adapters.isEmpty {
                StateMessageView(
                    icon: "puzzlepiece.extension",
                    title: "No adapters",
                    message: "The source configuration did not load, or every source is disabled.",
                    isError: true
                )
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(registry.adapters.enumerated()), id: \.offset) { index, adapter in
                        if index > 0 { rowDivider }
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(adapter.displayName)
                                    .font(theme.font(size: 15, weight: .bold))
                                    .foregroundStyle(theme.palette.textPrimary)
                                Spacer()
                                PillLabel(
                                    text: adapter.isEnabled ? "enabled" : "disabled",
                                    tint: adapter.isEnabled ? theme.palette.success : theme.palette.destructive
                                )
                            }
                            Text(capabilityLine(adapter.capabilities))
                                .font(theme.font(size: 12))
                                .foregroundStyle(theme.palette.textMuted)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 11)
                    }
                }
                .glassSurface(20)
            }
        }
    }

    private var testerSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(title: "Test source", subtitle: "Runs against the active Fapello config")
            VStack(alignment: .leading, spacing: 12) {
                Picker("Mode", selection: $mode) {
                    ForEach(Mode.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                .pickerStyle(.segmented)

                if mode == .creators {
                    TextField("Creator name (for example: aria)", text: $query)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(theme.font(size: 15))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 11)
                        .background(theme.palette.raised, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .foregroundStyle(theme.palette.textPrimary)
                }

                Button {
                    run()
                } label: {
                    PrimaryActionLabel(title: "Run \(mode.title)", icon: "play.fill", isEnabled: !isLoading)
                }
                .buttonStyle(.plain)
                .disabled(isLoading)
            }
            .padding(14)
            .glassSurface(20)
        }
    }

    private var resultsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !resultHeader.isEmpty {
                SectionTitle(title: "Results", subtitle: resultHeader)
            }
            if !results.isEmpty {
                LazyVStack(spacing: 10) {
                    ForEach(results) { result in
                        Button {
                            open(result)
                        } label: {
                            HStack(spacing: 12) {
                                RemoteImage(url: result.thumbnail)
                                    .frame(width: 58, height: 74)
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    .background(theme.palette.raised)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(result.title)
                                        .font(theme.font(size: 14, weight: .semibold))
                                        .foregroundStyle(theme.palette.textPrimary)
                                        .lineLimit(2)
                                    Text(result.subtitle)
                                        .font(theme.font(size: 12))
                                        .foregroundStyle(theme.palette.textMuted)
                                        .lineLimit(1)
                                }
                                Spacer(minLength: 0)
                                Image(systemName: result.creator != nil ? "person.crop.circle" : "play.circle.fill")
                                    .font(.system(size: 22, weight: .semibold))
                                    .foregroundStyle(theme.palette.accent)
                            }
                            .padding(10)
                            .glassSurface(16, interactive: true)
                        }
                        .buttonStyle(.plain)
                    }
                }
            } else if !resultHeader.isEmpty && !isLoading && errorMessage == nil {
                StateMessageView(icon: "tray", title: "No results", message: "The source returned no items for this request.")
            }
        }
    }

    private var diagnosticsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                SectionTitle(title: "Diagnostics", subtitle: "Recent source events (no secrets)")
                Spacer()
                Button("Clear") { diagnostics.clear() }
                    .font(theme.font(size: 12, weight: .semibold))
                    .foregroundStyle(theme.palette.accent)
            }
            if diagnostics.events.isEmpty {
                Text("No events yet.")
                    .font(theme.font(size: 13))
                    .foregroundStyle(theme.palette.textMuted)
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(diagnostics.events.prefix(12)) { event in
                        VStack(alignment: .leading, spacing: 2) {
                            Text("[\(event.area)] \(event.message)")
                                .font(.system(size: 11, weight: .medium, design: .monospaced))
                                .foregroundStyle(theme.palette.textSecondary)
                                .lineLimit(3)
                            Text(event.date.formatted(date: .omitted, time: .standard))
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(theme.palette.textMuted)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(12)
                .glassSurface(16)
            }
        }
    }

    private var rowDivider: some View {
        Rectangle().fill(theme.palette.divider).frame(height: 0.7).padding(.horizontal, 14)
    }

    // MARK: - Actions

    private func capabilityLine(_ capabilities: SourceCapabilities) -> String {
        var parts: [String] = []
        if capabilities.creatorSearch { parts.append("creator search") }
        if capabilities.mediaSearch { parts.append("media search") }
        if capabilities.feeds { parts.append("feeds") }
        if capabilities.galleries { parts.append("galleries") }
        if capabilities.links { parts.append("links") }
        return parts.isEmpty ? "no capabilities" : parts.joined(separator: " · ")
    }

    private func activeAdapter() -> SourceAdapter? {
        registry.enabledAdapters.first
    }

    private func refresh() {
        refreshing = true
        Task {
            _ = await store.refreshIfNeeded(force: true)
            refreshing = false
        }
    }

    private func run() {
        guard let adapter = activeAdapter() else {
            errorMessage = "No enabled source adapter. Check the configuration above."
            return
        }
        let currentMode = mode
        let currentQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if currentMode == .creators && currentQuery.isEmpty {
            errorMessage = "Enter a creator name first."
            return
        }
        isLoading = true
        errorMessage = nil
        results = []
        let started = Date()
        Task {
            do {
                if let kind = currentMode.listKind {
                    let page = try await adapter.listMedia(kind: kind, page: 1)
                    results = page.items.map { DebugResult(id: $0.id, media: $0, creator: nil) }
                    resultHeader = "\(adapter.displayName) · \(currentMode.title) · \(page.items.count) items · \(elapsed(started))"
                } else {
                    let page = try await adapter.searchCreators(query: currentQuery, page: 1)
                    results = page.items.map { DebugResult(id: $0.id, media: nil, creator: $0) }
                    resultHeader = "\(adapter.displayName) · creators “\(currentQuery)” · \(page.items.count) items · \(elapsed(started))"
                }
                Diagnostics.shared.record("debug", "\(adapter.id) \(currentMode.rawValue): \(results.count) results")
            } catch {
                errorMessage = error.localizedDescription
                resultHeader = ""
                Diagnostics.shared.record("debug", "\(adapter.id) \(currentMode.rawValue) failed: \(error.localizedDescription)")
            }
            isLoading = false
        }
    }

    private func elapsed(_ start: Date) -> String {
        String(format: "%.1fs", Date().timeIntervalSince(start))
    }

    private func open(_ result: DebugResult) {
        guard let adapter = activeAdapter() else { return }
        if let creator = result.creator {
            isLoading = true
            errorMessage = nil
            let started = Date()
            Task {
                do {
                    let page = try await adapter.creatorMedia(creator: creator, page: 1)
                    results = page.items.map { DebugResult(id: $0.id, media: $0, creator: nil) }
                    resultHeader = "\(creator.name) · \(page.items.count) items · \(elapsed(started))"
                } catch {
                    errorMessage = error.localizedDescription
                    Diagnostics.shared.record("debug", "creator media failed: \(error.localizedDescription)")
                }
                isLoading = false
            }
        } else if let media = result.media {
            selectedMedia = media
            resolvedDetail = nil
            resolveError = nil
            isResolving = true
            Task {
                do {
                    let detail = try await adapter.detail(for: media)
                    resolvedDetail = detail
                    Diagnostics.shared.record("debug", "detail \(media.sourceID): \(detail.media.count) media URLs")
                } catch {
                    resolveError = error.localizedDescription
                    Diagnostics.shared.record("debug", "detail failed: \(error.localizedDescription)")
                }
                isResolving = false
            }
        }
    }

    // MARK: - Resolve sheet

    private func resolveSheet(for item: MediaItem) -> some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let result = results.first(where: { $0.media?.id == item.id }) {
                        RemoteImage(url: result.thumbnail)
                            .frame(maxWidth: .infinity)
                            .frame(height: 220)
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    Text(item.title)
                        .font(theme.font(size: 18, weight: .bold))
                        .foregroundStyle(theme.palette.textPrimary)
                    if let pageURL = item.pageURL {
                        Text(pageURL)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(theme.palette.textMuted)
                            .textSelection(.enabled)
                    }
                    if isResolving {
                        LoadingStateView(message: "Resolving media URLs…")
                    } else if let error = resolveError {
                        StateMessageView(icon: "exclamationmark.triangle", title: "Could not resolve", message: error, isError: true)
                    } else if let detail = resolvedDetail {
                        if let description = detail.details {
                            Text(description)
                                .font(theme.font(size: 13))
                                .foregroundStyle(theme.palette.textSecondary)
                        }
                        Text("Resolved media (\(detail.media.count))")
                            .font(theme.font(size: 15, weight: .bold))
                            .foregroundStyle(theme.palette.textPrimary)
                        ForEach(Array(detail.media.enumerated()), id: \.offset) { _, media in
                            resolvedRow(media, item: detail.item)
                        }
                    }
                }
                .padding(16)
            }
            .scrollIndicators(.hidden)
            .background(theme.palette.background.ignoresSafeArea())
            .navigationTitle("Resolved Media")
            .navigationBarTitleDisplayMode(.inline)
            .fullScreenCover(item: $playbackRequest) { request in
                PlayerScreen(request: request)
                    .environmentObject(theme)
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { selectedMedia = nil }
                        .font(theme.font(size: 15, weight: .semibold))
                }
            }
        }
        .environmentObject(theme)
    }

    private func resolvedRow(_ media: ResolvedMedia, item: MediaItem) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                PillLabel(text: media.kind.rawValue, icon: media.kind == .video ? "play.fill" : "photo")
                Spacer()
                if media.kind == .video {
                    Button {
                        playbackRequest = PlaybackRequest(item: item, media: media, autoplay: true)
                    } label: {
                        Label("Play", systemImage: "play.fill")
                            .font(theme.font(size: 12, weight: .bold))
                            .foregroundStyle(theme.palette.onAccent)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(theme.palette.accent, in: Capsule(style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
                Button {
                    UIPasteboard.general.string = media.url
                    theme.tapFeedback()
                } label: {
                    Label("Copy URL", systemImage: "doc.on.doc")
                        .font(theme.font(size: 12, weight: .semibold))
                        .foregroundStyle(theme.palette.accent)
                }
                .buttonStyle(.plain)
            }
            Text(media.url)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(theme.palette.textSecondary)
                .lineLimit(4)
                .truncationMode(.middle)
                .textSelection(.enabled)
            if !media.headers.isEmpty {
                Text("Headers: " + media.headers.keys.sorted().joined(separator: ", "))
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(theme.palette.textMuted)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassSurface(14)
    }
}
