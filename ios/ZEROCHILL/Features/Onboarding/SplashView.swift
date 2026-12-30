import SwiftUI

/// Accent-aware splash shown on cold start.
struct SplashView: View {
    @EnvironmentObject private var theme: AppTheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false

    var body: some View {
        ZStack {
            theme.palette.background.ignoresSafeArea()

            RadialGradient(
                colors: [
                    theme.palette.accent.opacity(0.20),
                    theme.palette.accent.opacity(0.05),
                    Color.clear
                ],
                center: .center,
                startRadius: 10,
                endRadius: 340
            )
            .ignoresSafeArea()
            .scaleEffect(appeared ? 1 : 0.85)
            .opacity(appeared ? 1 : 0.3)

            VStack(spacing: 18) {
                DevilMarkView(tint: theme.palette.accent)
                    .frame(width: 108, height: 108)
                    .scaleEffect(appeared ? 1 : 0.82)
                    .opacity(appeared ? 1 : 0)

                VStack(spacing: 8) {
                    ZeroChillWordmark(size: 40)
                    Text("NO LIMITS. ALL CONTENT.")
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .tracking(2.6)
                        .foregroundStyle(theme.palette.textMuted)
                }
                .opacity(appeared ? 1 : 0)
                .offset(y: appeared ? 0 : 8)
            }

            VStack {
                Spacer()
                Text("18+ only · Independent client · Does not host content")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(theme.palette.textMuted)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
                    .padding(.bottom, 26)
                    .opacity(appeared ? 1 : 0)
            }
        }
        .onAppear {
            if theme.motionEnabled && !reduceMotion {
                withAnimation(.spring(response: 0.7, dampingFraction: 0.82)) {
                    appeared = true
                }
            } else {
                appeared = true
            }
        }
    }
}
