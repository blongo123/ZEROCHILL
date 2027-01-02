import SwiftUI

/// Source logins: sign in to each connected website and sync its favorites,
/// likes and creators. R34V and RedGifs keep them inside their tabs; other
/// sources import into ZEROCHILL Library.
@MainActor
struct SourceAccountsView: View {
    @EnvironmentObject private var theme: AppTheme
    @StateObject private var store = SourceAccountStore.shared
    @State private var loginSource: SourceLoginDescriptor?
    @State private var pendingSyncID: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                introCard
                Button {
                    theme.tapFeedback()
                    Task { await store.syncAll() }
                } label: {
                    PrimaryActionLabel(
                        title: store.isSyncingAll ? "Syncing sources…" : "Sync all signed-in sources",
                        icon: "arrow.clockwise",
                        isEnabled: !store.isSyncingAll
                    )
                }
                .buttonStyle(.plain)
                .disabled(store.isSyncingAll)

                ForEach(SourceAccountStore.sources) { source in
                    sourceCard(source)
                }

                Text(SourceAccountStore.unsupportedNote)
                    .font(theme.font(size: 12))
                    .foregroundStyle(theme.palette.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 2)

                Text("Sign in on each source's own page inside ZEROCHILL. R34V favourites, For you and subscriptions stay inside the R34V tab. RedGifs likes and followed creators stay inside the Feed tab. Other sources copy favorites, likes and creators into Library → Favorites and Library → Creators. Passwords stay with the source page.")
                    .font(theme.font(size: 12))
                    .foregroundStyle(theme.palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .glassSurface(18)
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 30)
            .readableWidth(760)
        }
        .scrollIndicators(.hidden)
        .background(theme.palette.background.ignoresSafeArea())
        .navigationTitle("Source Logins")
        .navigationBarTitleDisplayMode(.inline)
        .task { await store.restoreSessions() }
        .sheet(item: $loginSource, onDismiss: {
            guard let id = pendingSyncID else { return }
            pendingSyncID = nil
            Task { await store.sync(id) }
        }) { source in
            SourceLoginView(descriptor: source)
                .environmentObject(theme)
        }
    }

    private var introCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Sign in and import")
                .font(theme.font(size: 18, weight: .bold))
                .foregroundStyle(theme.palette.textPrimary)
            Text("Sign in to a source once. ZEROCHILL syncs your favorites, likes and followed creators from that source. R34V and RedGifs keep this data in their own tabs. Other sources import it into Library. Run Sync again any time to pick up new changes.")
                .font(theme.font(size: 13))
                .foregroundStyle(theme.palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassSurface(20)
    }

    private func sourceCard(_ source: SourceLoginDescriptor) -> some View {
        let isSignedIn = store.isSignedIn(source.id)
        let isSyncing = store.isSyncing(source.id)
        let message = store.messages[source.id]
        let error = store.errors[source.id]
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(theme.palette.selection)
                        .frame(width: 42, height: 42)
                    Image(systemName: isSignedIn ? "checkmark.seal.fill" : "person.badge.key.fill")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(isSignedIn ? theme.palette.success : theme.palette.accent)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(source.title)
                        .font(theme.font(size: 16, weight: .bold))
                        .foregroundStyle(theme.palette.textPrimary)
                    Text(source.subtitle)
                        .font(theme.font(size: 12))
                        .foregroundStyle(theme.palette.textMuted)
                    Text(isSignedIn ? "Signed in" : "Not signed in")
                        .font(theme.font(size: 12, weight: .semibold))
                        .foregroundStyle(isSignedIn ? theme.palette.success : theme.palette.textSecondary)
                }
                Spacer(minLength: 0)
                if isSyncing {
                    ProgressView()
                        .controlSize(.small)
                        .tint(theme.palette.accent)
                }
            }

            if let message = message {
                Text(message)
                    .font(theme.font(size: 12, weight: .semibold))
                    .foregroundStyle(theme.palette.success)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let error = error {
                Text(error)
                    .font(theme.font(size: 12, weight: .semibold))
                    .foregroundStyle(theme.palette.warning)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 8) {
                Button {
                    theme.tapFeedback()
                    pendingSyncID = source.id
                    loginSource = source
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: isSignedIn ? "person.badge.key.fill" : "arrow.right.circle.fill")
                            .font(.system(size: 12, weight: .bold))
                        Text(isSignedIn ? "Sign in again" : "Sign in")
                            .font(theme.font(size: 13, weight: .bold))
                    }
                    .foregroundStyle(theme.palette.onAccent)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(theme.palette.accent, in: Capsule(style: .continuous))
                }
                .buttonStyle(.plain)

                if isSignedIn {
                    Button {
                        theme.tapFeedback()
                        Task { await store.sync(source.id) }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 12, weight: .bold))
                            Text("Sync")
                                .font(theme.font(size: 13, weight: .bold))
                        }
                        .foregroundStyle(theme.palette.textPrimary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background(theme.palette.raised, in: Capsule(style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(isSyncing)

                    Button(role: .destructive) {
                        theme.tapFeedback()
                        Task { await store.signOut(source.id) }
                    } label: {
                        Text("Sign out")
                            .font(theme.font(size: 13, weight: .bold))
                            .foregroundStyle(theme.palette.destructive)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 9)
                            .background(theme.palette.raised, in: Capsule(style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(isSyncing)
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassSurface(20)
    }
}
