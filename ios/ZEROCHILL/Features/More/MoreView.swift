import SwiftUI

enum MoreRoute: Hashable {
    case settings
    case notice
    case about
    case sourceDebug
    case smartCache
    case account
    case sourceAccounts
}

/// More tab: compact two-column menu with settings, safety notice and about.
struct MoreTab: View {
    @EnvironmentObject private var theme: AppTheme

    private let columns = [
        GridItem(.adaptive(minimum: 154), spacing: 12)
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    LazyVGrid(columns: columns, spacing: 12) {
                        NavigationLink(value: MoreRoute.account) {
                            MoreTile(icon: "person.crop.circle.fill", title: "ZEROCHILL ID", subtitle: "Optional account and profile")
                        }
                        .buttonStyle(.plain)

                        NavigationLink(value: MoreRoute.sourceAccounts) {
                            MoreTile(icon: "person.badge.key.fill", title: "Source Logins", subtitle: "Sign in and import favorites")
                        }
                        .buttonStyle(.plain)

                        NavigationLink(value: MoreRoute.settings) {
                            MoreTile(icon: "gearshape.fill", title: "Settings", subtitle: "Search and appearance")
                        }
                        .buttonStyle(.plain)

                        NavigationLink(value: MoreRoute.notice) {
                            MoreTile(icon: "exclamationmark.shield.fill", title: "18+ Warning", subtitle: "Adults only")
                        }
                        .buttonStyle(.plain)

                        NavigationLink(value: MoreRoute.about) {
                            MoreTile(icon: "info.circle.fill", title: "About", subtitle: "Version and notices")
                        }
                        .buttonStyle(.plain)

                        NavigationLink(value: MoreRoute.smartCache) {
                            MoreTile(icon: "bolt.fill", title: "Smart Cache", subtitle: "Pre-fetch favorites and history")
                        }
                        .buttonStyle(.plain)

                        NavigationLink(value: MoreRoute.sourceDebug) {
                            MoreTile(icon: "wrench.and.screwdriver.fill", title: "Source Debug", subtitle: "Config, adapters and test calls")
                        }
                        .buttonStyle(.plain)
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        ZeroChillWordmark(size: 22)
                        Text("ZEROCHILL is an independent client and does not host content. It loads supported third-party media at runtime. Adults 18+ only.")
                            .font(theme.font(size: 12))
                            .foregroundStyle(theme.palette.textMuted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .glassSurface(18)
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .readableWidth(920)
            }
            .scrollIndicators(.hidden)
            .background(theme.palette.background.ignoresSafeArea())
            .navigationTitle("More")
            .navigationBarTitleDisplayMode(.large)
            .navigationDestination(for: MoreRoute.self) { route in
                switch route {
                case .settings:
                    SettingsView()
                case .notice:
                    NoticeSheet(isPushed: true)
                case .about:
                    AboutView()
                case .sourceDebug:
                    SourceDebugView()
                case .smartCache:
                    SmartCacheView()
                case .account:
                    AccountView()
                case .sourceAccounts:
                    SourceAccountsView()
                }
            }
        }
    }
}

struct MoreTile: View {
    let icon: String
    let title: String
    let subtitle: String
    var badge: Int = 0
    @EnvironmentObject private var theme: AppTheme

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(theme.palette.selection)
                        .frame(width: 40, height: 40)
                    Image(systemName: icon)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(theme.palette.accent)
                }
                Spacer(minLength: 0)
                if badge > 0 {
                    Text("\(badge)")
                        .font(.system(size: 11, weight: .heavy, design: .rounded))
                        .foregroundStyle(theme.palette.onAccent)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(theme.palette.accent, in: Capsule(style: .continuous))
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(theme.font(size: 15, weight: .bold))
                    .foregroundStyle(theme.palette.textPrimary)
                Text(subtitle)
                    .font(theme.font(size: 12))
                    .foregroundStyle(theme.palette.textMuted)
                    .lineLimit(2)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassSurface(20, interactive: true)
        .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

/// The 18+ warning and independent-client notice. Used as a pushed screen and as a sheet.
struct NoticeSheet: View {
    var isPushed: Bool = false
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var theme: AppTheme

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 10) {
                    DevilMarkView(tint: theme.palette.accent).frame(width: 54, height: 54)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("18+ Warning").font(theme.font(size: 22, weight: .bold)).foregroundStyle(theme.palette.textPrimary)
                        Text("Adults only").font(theme.font(size: 13, weight: .semibold)).foregroundStyle(theme.palette.warning)
                    }
                }

                noticeCard(
                    title: "Adults 18+ only",
                    text: "ZEROCHILL is for adults 18 and older. Connected sources may contain explicit, graphic, violent or sensitive material. Source availability varies by region."
                )

                noticeCard(
                    title: "Independent client. Does not host content.",
                    text: "ZEROCHILL is an independent client and does not host content. It loads supported third-party media at runtime. All media, names and branding belong to their respective owners. ZEROCHILL is not affiliated with or endorsed by any connected website."
                )

                noticeCard(
                    title: "No account required",
                    text: "Browsing, local saves and backups do not need an account. ZEROCHILL ID is optional and only adds social features."
                )
            }
            .padding(.horizontal, 18)
            .padding(.top, 12)
            .padding(.bottom, 30)
            .readableWidth(700)
        }
        .scrollIndicators(.hidden)
        .background(theme.palette.background.ignoresSafeArea())
        .navigationTitle(isPushed ? "18+ Warning" : "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !isPushed {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .font(theme.font(size: 15, weight: .semibold))
                }
            }
        }
    }

    private func noticeCard(title: String, text: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(theme.font(size: 16, weight: .bold))
                .foregroundStyle(theme.palette.textPrimary)
            Text(text)
                .font(theme.font(size: 14))
                .foregroundStyle(theme.palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassSurface(18)
    }
}

struct AboutView: View {
    @EnvironmentObject private var theme: AppTheme
    @State private var showNotice = false

    private var version: String {
        let short = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(short) (\(build))"
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                VStack(spacing: 8) {
                    DevilMarkView(tint: theme.palette.accent).frame(width: 84, height: 84)
                    ZeroChillWordmark(size: 30)
                    Text("NO LIMITS. ALL CONTENT.")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .tracking(2.2)
                        .foregroundStyle(theme.palette.textMuted)
                    Text("Version \(version)")
                        .font(theme.font(size: 13, weight: .medium))
                        .foregroundStyle(theme.palette.textSecondary)
                }
                .padding(.top, 14)

                VStack(spacing: 0) {
                    InfoRow(title: "App", value: "ZEROCHILL for iOS")
                    divider
                    InfoRow(title: "Minimum iOS", value: "17.0")
                    divider
                    InfoRow(title: "Bundle ID", value: "com.blongo123.zerochill")
                    divider
                    InfoRow(title: "License (original code)", value: "MIT")
                }
                .glassSurface(20)

                Button {
                    showNotice = true
                } label: {
                    SecondaryActionLabel(title: "Read the 18+ warning and notice", icon: "exclamationmark.shield")
                }
                .buttonStyle(.plain)

                Text("ZEROCHILL is an independent client and does not host content. It loads supported third-party media at runtime. All third-party names, branding and media belong to their respective owners.")
                    .font(theme.font(size: 12))
                    .foregroundStyle(theme.palette.textMuted)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 8)
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 30)
            .readableWidth(700)
        }
        .scrollIndicators(.hidden)
        .background(theme.palette.background.ignoresSafeArea())
        .navigationTitle("About")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showNotice) {
            NavigationStack {
                NoticeSheet()
                    .environmentObject(theme)
            }
            .presentationDetents([.large])
        }
    }

    private var divider: some View {
        Rectangle().fill(theme.palette.divider).frame(height: 0.7).padding(.horizontal, 14)
    }
}
