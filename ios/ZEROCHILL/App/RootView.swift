import SwiftUI

struct RootView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var theme: AppTheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var stage: Stage = .splash

    private enum Stage: Equatable {
        case splash
        case ageGate
        case onboarding
        case main
    }

    var body: some View {
        ZStack {
            theme.palette.background.ignoresSafeArea()
            switch stage {
            case .splash:
                SplashView()
            case .ageGate:
                AgeGateView(onAccept: { advance(to: .onboarding) })
            case .onboarding:
                OnboardingView(onFinish: { advance(to: .main) })
            case .main:
                MainTabView()
            }
        }
        .preferredColorScheme(.dark)
        .task {
            try? await Task.sleep(nanoseconds: 1_150_000_000)
            guard stage == .splash else { return }
            if settings.ageConfirmed && settings.didCompleteOnboarding {
                advance(to: .main)
            } else if settings.ageConfirmed {
                advance(to: .onboarding)
            } else {
                advance(to: .ageGate)
            }
        }
    }

    private func advance(to next: Stage) {
        withAnimation(theme.animation(.easeOut(duration: 0.3), reduceMotion: reduceMotion)) {
            stage = next
        }
    }
}
