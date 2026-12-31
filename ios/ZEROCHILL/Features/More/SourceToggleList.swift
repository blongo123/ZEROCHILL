import SwiftUI

/// One toggle per browsing source. Changes are saved in AppSettings and apply
/// to OnlyFap, Spotlight, feeds and creator pages.
struct SourceToggleList: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var theme: AppTheme

    var body: some View {
        VStack(spacing: 0) {
            ForEach(AppSettings.sourceChoices) { choice in
                SettingsToggleRow(
                    title: choice.title,
                    subtitle: choice.subtitle,
                    isOn: Binding(
                        get: { settings.isSourceEnabled(choice.id) },
                        set: { settings.setSource(choice.id, enabled: $0) }
                    )
                )
                if choice.id != AppSettings.sourceChoices.last?.id {
                    Rectangle()
                        .fill(theme.palette.divider)
                        .frame(height: 0.7)
                        .padding(.leading, 14)
                }
            }
        }
        .glassSurface(20)
    }
}
