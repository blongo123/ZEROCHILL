import SwiftUI

/// First-launch 18+ age gate with the 18+ warning and the independent-client notice.
struct AgeGateView: View {
    let onAccept: () -> Void
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var theme: AppTheme
    @State private var ageChecked = false
    @State private var noticeChecked = false

    private var canContinue: Bool { ageChecked && noticeChecked }

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                VStack(spacing: 10) {
                    DevilMarkView(tint: theme.palette.accent)
                        .frame(width: 88, height: 88)
                    ZeroChillWordmark(size: 36)
                    Text("NO LIMITS. ALL CONTENT.")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .tracking(2.4)
                        .foregroundStyle(theme.palette.textMuted)
                }
                .padding(.top, 34)

                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 10) {
                        Text("18+")
                            .font(.system(size: 14, weight: .heavy, design: .rounded))
                            .foregroundStyle(theme.palette.onAccent)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(
                                theme.palette.accent,
                                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                            )
                        Text("Adults only")
                            .font(theme.font(size: 22, weight: .bold))
                            .foregroundStyle(theme.palette.textPrimary)
                    }

                    Text("ZEROCHILL is for adults 18 and older. Connected sources may contain explicit, graphic, violent or sensitive material. Source availability varies by region.")
                        .font(theme.font(size: 15))
                        .foregroundStyle(theme.palette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)

                    Rectangle()
                        .fill(theme.palette.divider)
                        .frame(height: 0.8)

                    Text("ZEROCHILL is an independent client and does not host content. It loads supported third-party media at runtime. All media belongs to its respective owners.")
                        .font(theme.font(size: 15))
                        .foregroundStyle(theme.palette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .glassSurface(22)

                VStack(spacing: 12) {
                    CheckRow(title: "I am 18 years old or older", isOn: $ageChecked)
                    CheckRow(title: "I understand the 18+ warning and the notice above", isOn: $noticeChecked)
                }

                Button {
                    accept()
                } label: {
                    PrimaryActionLabel(title: "Enter ZEROCHILL", icon: "arrow.right.circle.fill", isEnabled: canContinue)
                }
                .buttonStyle(.plain)
                .disabled(!canContinue)
                .padding(.bottom, 30)
            }
            .padding(.horizontal, 22)
            .readableWidth(580)
        }
        .scrollIndicators(.hidden)
        .background(theme.palette.background.ignoresSafeArea())
    }

    private func accept() {
        guard canContinue else { return }
        theme.successFeedback()
        settings.ageConfirmedAt = Date().timeIntervalSince1970
        settings.ageConfirmed = true
        onAccept()
    }
}
