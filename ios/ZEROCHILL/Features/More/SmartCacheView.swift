import SwiftUI

/// Smart Cache screen: opt-in pre-fetch of favorites, Watch Later and recent history.
@MainActor
struct SmartCacheView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var theme: AppTheme
    @StateObject private var library = LibraryStore.shared
    @StateObject private var cache = SmartCacheManager.shared
    @State private var message: String?
    @State private var refreshTick = 0

    var body: some View {
        let _ = library.revision
        let _ = refreshTick
        let entries = library.cacheEntries()
        let seeds = cache.seeds(limit: settings.smartCacheBatchSize)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 12) {
                    Toggle(isOn: Binding(get: { settings.smartCacheEnabled }, set: { newValue in
                        settings.smartCacheEnabled = newValue
                        cache.updateBackgroundSchedule()
                        if !newValue { cache.cancelBatch() }
                    })) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Smart Cache")
                                .font(theme.font(size: 15, weight: .bold))
                                .foregroundStyle(theme.palette.textPrimary)
                            Text("Pre-fetch thumbnails and small videos (up to 60 MB each)")
                                .font(theme.font(size: 12))
                                .foregroundStyle(theme.palette.textMuted)
                        }
                    }
                    .tint(theme.palette.accent)

                    divider

                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Items per batch")
                                .font(theme.font(size: 15, weight: .bold))
                                .foregroundStyle(theme.palette.textPrimary)
                            Text("From Favorites, Watch Later and recent history")
                                .font(theme.font(size: 12))
                                .foregroundStyle(theme.palette.textMuted)
                        }
                        Spacer(minLength: 0)
                        HStack(spacing: 12) {
                            Button {
                                settings.smartCacheBatchSize = max(4, settings.smartCacheBatchSize - 2)
                            } label: {
                                stepIcon("minus")
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Decrease batch size")
                            Text("\(settings.smartCacheBatchSize)")
                                .font(.system(size: 15, weight: .bold, design: .monospaced))
                                .foregroundStyle(theme.palette.textPrimary)
                                .frame(minWidth: 26)
                            Button {
                                settings.smartCacheBatchSize = min(30, settings.smartCacheBatchSize + 2)
                            } label: {
                                stepIcon("plus")
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Increase batch size")
                        }
                    }
                }
                .padding(14)
                .glassSurface(20)

                Text("Smart Cache runs while the app is active. When the setting is on, iOS may also run a background refresh to fill the cache. Cached media stays inside the app cache and is removed when iOS clears app caches or you tap Clear cache.")
                    .font(theme.font(size: 12))
                    .foregroundStyle(theme.palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4)

                VStack(alignment: .leading, spacing: 10) {
                    SectionTitle(
                        title: "Pre-fetch",
                        subtitle: seeds.isEmpty ? "Add favorites, Watch Later items or watch something first." : "\(seeds.count) items ready to cache"
                    )
                    if cache.isRunning {
                        VStack(alignment: .leading, spacing: 6) {
                            ProgressView(value: Double(cache.batchDone), total: Double(max(cache.batchTotal, 1)))
                                .tint(theme.palette.accent)
                            Text("\(cache.batchDone) of \(cache.batchTotal)" + (cache.currentTitle.map { " · \($0)" } ?? ""))
                                .font(theme.font(size: 12))
                                .foregroundStyle(theme.palette.textMuted)
                                .lineLimit(1)
                        }
                        Button {
                            theme.tapFeedback()
                            cache.cancelBatch()
                            refreshTick += 1
                            message = "Batch canceled."
                        } label: {
                            SecondaryActionLabel(title: "Cancel batch", icon: "stop.fill")
                        }
                        .buttonStyle(.plain)
                    } else {
                        Button {
                            theme.tapFeedback()
                            guard settings.smartCacheEnabled else {
                                message = "Turn on Smart Cache first."
                                return
                            }
                            cache.startBatch(items: seeds)
                            refreshTick += 1
                            message = nil
                        } label: {
                            PrimaryActionLabel(title: "Pre-fetch now", icon: "bolt.fill", isEnabled: settings.smartCacheEnabled && !seeds.isEmpty)
                        }
                        .buttonStyle(.plain)
                        .disabled(!settings.smartCacheEnabled || seeds.isEmpty)
                    }
                    if let message = message {
                        Text(message)
                            .font(theme.font(size: 13, weight: .semibold))
                            .foregroundStyle(theme.palette.accent)
                    }
                }

                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        SectionTitle(title: "Cache", subtitle: "\(entries.count) entries · \(sizeLabel(cache.totalCacheBytes()))")
                        Button(role: .destructive) {
                            theme.tapFeedback()
                            cache.clearCache()
                            refreshTick += 1
                            message = "Smart Cache cleared."
                        } label: {
                            Text("Clear")
                                .font(theme.font(size: 13, weight: .semibold))
                                .foregroundStyle(theme.palette.destructive)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(theme.palette.raised, in: Capsule(style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .disabled(entries.isEmpty && cache.totalCacheBytes() == 0)
                    }
                    if entries.isEmpty {
                        StateMessageView(
                            icon: "bolt.slash",
                            title: "Cache is empty",
                            message: "Tap Pre-fetch now to cache thumbnails and small videos for quick access."
                        )
                    } else {
                        LazyVStack(spacing: 10) {
                            ForEach(entries) { entry in
                                cacheRow(entry)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 26)
            .readableWidth(800)
        }
        .scrollIndicators(.hidden)
        .background(theme.palette.background.ignoresSafeArea())
        .navigationTitle("Smart Cache")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            refreshTick += 1
        }
        .onChange(of: cache.isRunning) { _, _ in
            refreshTick += 1
        }
        .onChange(of: cache.batchDone) { _, _ in
            refreshTick += 1
        }
    }

    private var divider: some View {
        Rectangle()
            .fill(theme.palette.divider)
            .frame(height: 0.7)
    }

    private func stepIcon(_ name: String) -> some View {
        Image(systemName: name)
            .font(.system(size: 13, weight: .bold))
            .foregroundStyle(theme.palette.textPrimary)
            .frame(width: 34, height: 34)
            .background(theme.palette.raised, in: Circle())
            .overlay(Circle().strokeBorder(theme.palette.divider, lineWidth: 0.8))
    }

    private func sizeLabel(_ bytes: Int64) -> String {
        guard bytes > 0 else { return "0 KB" }
        return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    private func cacheRow(_ entry: CacheEntry) -> some View {
        let state = CacheState(rawValue: entry.stateRaw) ?? .queued
        return HStack(spacing: 12) {
            RemoteImage(url: URL(string: entry.thumbnailURL ?? ""))
                .frame(width: 60, height: 46)
                .clipped()
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .background(theme.palette.raised)
            VStack(alignment: .leading, spacing: 3) {
                Text(entry.title.isEmpty ? "Untitled" : entry.title)
                    .font(theme.font(size: 13, weight: .semibold))
                    .foregroundStyle(theme.palette.textPrimary)
                    .lineLimit(1)
                Text("\(stateLabel(state)) · \(sizeLabel(Int64(entry.bytes)))")
                    .font(theme.font(size: 11))
                    .foregroundStyle(stateColor(state))
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            Button(role: .destructive) {
                theme.tapFeedback()
                deleteEntry(entry)
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(theme.palette.textMuted)
                    .frame(width: 34, height: 34)
                    .background(theme.palette.raised, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Remove cached item")
        }
        .padding(10)
        .glassSurface(16)
    }

    private func stateLabel(_ state: CacheState) -> String {
        switch state {
        case .queued: return "Queued"
        case .running: return "Caching"
        case .cached: return "Cached"
        case .failed: return "Failed"
        case .canceled: return "Canceled"
        }
    }

    private func stateColor(_ state: CacheState) -> Color {
        switch state {
        case .cached: return theme.palette.success
        case .failed: return theme.palette.destructive
        case .running, .queued: return theme.palette.accent
        case .canceled: return theme.palette.textMuted
        }
    }

    private func deleteEntry(_ entry: CacheEntry) {
        let fm = FileManager.default
        let thumb = entry.itemID + "|thumb"
        try? fm.removeItem(at: cache.fileURL(for: thumb, ext: "img"))
        if let videoURL = cache.cachedVideoURL(for: entry.itemID) {
            try? fm.removeItem(at: videoURL)
        }
        library.deleteCacheEntry(entry)
        refreshTick += 1
    }
}
