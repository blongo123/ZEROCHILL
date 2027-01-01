import SwiftUI
import AVFoundation
import SwiftData

@main
struct ZEROCHILLApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @Environment(\.scenePhase) private var scenePhase
    private let container: ModelContainer
    @StateObject private var settings = AppSettings()
    @StateObject private var theme = AppTheme()

    init() {
        ZEROCHILLApp.configureAudioSession()
        let container = ZEROCHILLApp.makeContainer()
        self.container = container
        LibraryStore.shared.configure(container: container)
        InterestStore.shared.seed(from: LibraryStore.shared)
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(settings)
                .environmentObject(theme)
                .preferredColorScheme(.dark)
                .tint(theme.palette.accent)
                .task { await SourceAccountStore.shared.restoreSessions() }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active {
                        Task { @MainActor in
                            await SourceAccountStore.shared.restoreSessions()
                        }
                    }
                }
        }
        .modelContainer(container)
    }

    /// Local SwiftData store. Falls back to an in-memory store if the disk store cannot open.
    static func makeContainer() -> ModelContainer {
        let schema = Schema([
            SavedItem.self,
            HistoryItem.self,
            MediaCollection.self,
            CollectionEntry.self,
            FavoriteCreator.self,
            DownloadedItem.self,
            RecentSearch.self,
            CacheEntry.self
        ])
        let disk = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)
        if let container = try? ModelContainer(for: schema, configurations: [disk]) {
            return container
        }
        let memory = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        if let container = try? ModelContainer(for: schema, configurations: [memory]) {
            return container
        }
        fatalError("Unable to create the local ZEROCHILL data store.")
    }

    /// Playback continues in the background and in picture-in-picture.
    static func configureAudioSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .moviePlayback, options: [])
        try? session.setActive(true)
    }
}
