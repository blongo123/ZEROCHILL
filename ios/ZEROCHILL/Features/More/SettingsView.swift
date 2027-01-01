import SwiftUI

/// Searchable Settings hub with appearance and content options.
/// Every control writes to AppTheme / AppSettings, so choices survive a restart.
struct SettingsView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var theme: AppTheme
    @State private var query = ""

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func matches(_ text: String) -> Bool {
        let q = trimmedQuery
        if q.isEmpty { return true }
        return text.localizedCaseInsensitiveContains(q)
    }

    private var hasAnyResult: Bool {
        let q = trimmedQuery
        if q.isEmpty { return true }
        let terms = [
            "accent color theme cyan purple blue green red pink white",
            "glass surfaces strength material",
            "motion animations reduce",
            "haptics touch feedback vibration",
            "system font rounded typography",
            "text size compact standard large readability",
            "gallery columns grid onlyfap library",
            "sources pawchive onlyhaven leakgallery coomerfans cum.st",
            "autoplay feeds shittok",
            "preload next feed items",
            "gallery sound video audio",
            "downloads wifi cellular",
            "reset onboarding age gate first launch",
            "version about"
        ]
        return terms.contains { matches($0) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if matches("accent color theme cyan purple blue green red pink white glass surfaces strength material motion animations reduce haptics touch feedback vibration system font rounded typography text size compact standard large readability") {
                    appearanceSection
                }
                if matches("gallery columns grid onlyfap library autoplay feeds shittok preload next feed items gallery sound video audio") {
                    contentSection
                }
                if matches("sources pawchive onlyhaven leakgallery coomerfans cum.st") {
                    sourcesSection
                }
                if matches("downloads wifi cellular") {
                    downloadsSection
                }
                if hasAnyResult && matches("reset onboarding age gate first launch version about") {
                    maintenanceSection
                }
                if !hasAnyResult {
                    StateMessageView(
                        icon: "magnifyingglass",
                        title: "No settings found",
                        message: "Try a word like accent, glass, motion, columns or downloads."
                    )
                    .padding(.top, 20)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 30)
            .readableWidth(780)
        }
        .scrollIndicators(.hidden)
        .background(theme.palette.background.ignoresSafeArea())
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search settings")
    }

    // MARK: - Appearance

    private var appearanceSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionTitle(title: "Appearance", subtitle: "Colors, glass, motion and text")

            if matches("accent color theme") {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Accent")
                        .font(theme.font(size: 14, weight: .semibold))
                        .foregroundStyle(theme.palette.textPrimary)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 64), spacing: 10)], spacing: 12) {
                        ForEach(AppAccent.allCases) { accent in
                            accentSwatch(accent)
                        }
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .glassSurface(20)
            }

            if matches("glass surfaces strength material") {
                VStack(alignment: .leading, spacing: 10) {
                    SettingsToggleRow(
                        title: "Glass surfaces",
                        subtitle: "Frosted glass on cards, chips and the tab bar",
                        isOn: $theme.glassEnabled
                    )
                    if theme.glassEnabled && matches("glass") {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text("Glass strength")
                                    .font(theme.font(size: 14, weight: .medium))
                                    .foregroundStyle(theme.palette.textSecondary)
                                Spacer()
                                Text(String(format: "%.0f%%", theme.glassStrength * 100))
                                    .font(theme.font(size: 13, weight: .semibold))
                                    .foregroundStyle(theme.palette.textPrimary)
                            }
                            Slider(value: $theme.glassStrength, in: 0.4...1.6, step: 0.1)
                                .tint(theme.palette.accent)
                                .accessibilityLabel("Glass strength")
                        }
                        .padding(.horizontal, 14)
                        .padding(.bottom, 12)
                    }
                }
                .glassSurface(20)
            }

            if matches("motion animations reduce haptics touch feedback vibration system font rounded typography text size compact standard large readability") {
                VStack(spacing: 0) {
                    if matches("motion animations reduce") {
                        SettingsToggleRow(
                            title: "Motion",
                            subtitle: "Animated transitions (also follows iOS Reduce Motion)",
                            isOn: $theme.motionEnabled
                        )
                        settingsDivider
                    }
                    if matches("haptics touch feedback vibration") {
                        SettingsToggleRow(
                            title: "Haptics",
                            subtitle: "Light touch feedback where supported",
                            isOn: $theme.hapticsEnabled
                        )
                        settingsDivider
                    }
                    if matches("system font rounded typography") {
                        SettingsToggleRow(
                            title: "System font",
                            subtitle: "Off uses the rounded ZEROCHILL display font",
                            isOn: $theme.useSystemFont
                        )
                        settingsDivider
                    }
                    if matches("text size compact standard large readability") {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Text size")
                                .font(theme.font(size: 14, weight: .medium))
                                .foregroundStyle(theme.palette.textSecondary)
                            Picker("Text size", selection: $theme.textScale) {
                                Text("Compact").tag(0.9)
                                Text("Standard").tag(1.0)
                                Text("Large").tag(1.15)
                            }
                            .pickerStyle(.segmented)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                    }
                }
                .glassSurface(20)
            }
        }
    }

    private func accentSwatch(_ accent: AppAccent) -> some View {
        let isSelected = theme.accent == accent
        return Button {
            theme.accent = accent
            theme.tapFeedback()
        } label: {
            VStack(spacing: 6) {
                ZStack {
                    Circle()
                        .fill(accent.color)
                        .frame(width: 34, height: 34)
                    if isSelected {
                        Image(systemName: "checkmark")
                            .font(.system(size: 13, weight: .heavy))
                            .foregroundStyle(accent.onAccent)
                    }
                }
                .frame(width: 46, height: 46)
                .overlay(
                    Circle()
                        .strokeBorder(isSelected ? theme.palette.accent : Color.clear, lineWidth: 2)
                )
                Text(accent.title)
                    .font(theme.font(size: 11, weight: isSelected ? .bold : .medium))
                    .foregroundStyle(isSelected ? theme.palette.textPrimary : theme.palette.textMuted)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(accent.title) accent")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    // MARK: - Content

    private var contentSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionTitle(title: "Content", subtitle: "Feeds, galleries and playback")

            VStack(spacing: 0) {
                if matches("gallery columns grid onlyfap library") {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Gallery columns")
                            .font(theme.font(size: 14, weight: .medium))
                            .foregroundStyle(theme.palette.textSecondary)
                        Picker("Gallery columns", selection: $settings.gridColumns) {
                            Text("2 columns").tag(2)
                            Text("3 columns").tag(3)
                        }
                        .pickerStyle(.segmented)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    settingsDivider
                }
                if matches("autoplay feeds shittok") {
                    SettingsToggleRow(
                        title: "Autoplay in feeds",
                        subtitle: "Start the visible ShitTok video automatically",
                        isOn: $settings.autoplayFeed
                    )
                    settingsDivider
                }
                if matches("preload next feed items") {
                    SettingsToggleRow(
                        title: "Preload next items",
                        subtitle: "Prepare nearby feed videos ahead of time",
                        isOn: $settings.preloadFeed
                    )
                    settingsDivider
                }
                if matches("gallery sound video audio") {
                    SettingsToggleRow(
                        title: "Gallery video sound",
                        subtitle: "Play videos with sound in the gallery viewer",
                        isOn: $settings.gallerySound
                    )
                }
            }
            .glassSurface(20)
        }
    }

    // MARK: - Sources

    private var sourcesSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionTitle(title: "Sources", subtitle: "Turn sources on or off for the whole app")
            SourceToggleList()
            Text("Turned-off sources are hidden in OnlyFap, Spotlight, feeds and creator pages.")
                .font(theme.font(size: 11))
                .foregroundStyle(theme.palette.textMuted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 2)
        }
    }

    // MARK: - Downloads

    private var downloadsSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionTitle(title: "Downloads", subtitle: "Network and background transfers")
            VStack(spacing: 0) {
                SettingsToggleRow(
                    title: "Wi-Fi only",
                    subtitle: "Wait for Wi-Fi before starting new downloads",
                    isOn: $settings.downloadsWifiOnly
                )
            }
            .glassSurface(20)
        }
    }

    // MARK: - Maintenance

    private var maintenanceSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            if matches("reset onboarding age gate first launch") {
                SectionTitle(title: "First launch", subtitle: "Age gate and welcome page")
                Button {
                    settings.resetOnboarding()
                    theme.successFeedback()
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Reset age gate and welcome page")
                                .font(theme.font(size: 14, weight: .semibold))
                                .foregroundStyle(theme.palette.textPrimary)
                            Text("Shows the 18+ gate and welcome page again on the next start")
                                .font(theme.font(size: 12))
                                .foregroundStyle(theme.palette.textSecondary)
                        }
                        Spacer(minLength: 8)
                        Image(systemName: "arrow.counterclockwise")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(theme.palette.accent)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .glassSurface(20, interactive: true)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var settingsDivider: some View {
        Rectangle()
            .fill(theme.palette.divider)
            .frame(height: 0.7)
            .padding(.leading, 14)
    }
}

struct SettingsToggleRow: View {
    let title: String
    var subtitle: String? = nil
    @Binding var isOn: Bool
    @EnvironmentObject private var theme: AppTheme

    var body: some View {
        Toggle(isOn: $isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(theme.font(size: 14, weight: .semibold))
                    .foregroundStyle(theme.palette.textPrimary)
                if let subtitle = subtitle {
                    Text(subtitle)
                        .font(theme.font(size: 12))
                        .foregroundStyle(theme.palette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .tint(theme.palette.accent)
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }
}
