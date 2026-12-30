import SwiftUI
import AVFoundation

@main
struct ZEROCHILLApp: App {
    @StateObject private var settings = AppSettings()
    @StateObject private var theme = AppTheme()

    init() {
        ZEROCHILLApp.configureAudioSession()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(settings)
                .environmentObject(theme)
                .preferredColorScheme(.dark)
                .tint(theme.palette.accent)
        }
    }

    /// Playback continues in the background and in picture-in-picture.
    static func configureAudioSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .moviePlayback, options: [])
        try? session.setActive(true)
    }
}
