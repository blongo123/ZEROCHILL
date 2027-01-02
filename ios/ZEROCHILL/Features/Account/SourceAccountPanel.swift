import SwiftUI

/// Small account panel opened from the RedGifs or R34V header account button.
/// Shows login status, lets the user log in again, syncs imported data and opens the site.
struct SourceAccountPanel: View {
    let sourceID: String
    let displayName: String
    let siteURL: URL
    let background: Color
    let surface: Color
    let accent: Color
    let textColor: Color
    let mutedColor: Color
    let onChanged: () -> Void

    @EnvironmentObject private var theme: AppTheme
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var accounts = SourceAccountStore.shared
    @State private var loginSource: SourceLoginDescriptor?

    private var signedIn: Bool { accounts.isSignedIn(sourceID) }
    private var syncing: Bool { accounts.isSyncing(sourceID) }
    private var profile: SourceAccountProfile? { accounts.profile(sourceID) }

    private var accountName: String {
        if !signedIn { return "Not signed in" }
        if let name = profile?.username, !name.isEmpty { return name }
        return "Signed in to " + displayName
    }

    private var accountNote: String {
        if SourceAccountStore.keepsAccountDataInTab(sourceID) {
            let place = sourceID == "redgifs" ? "Feed tab" : "R34V tab"
            if signedIn {
                return "ZEROCHILL keeps your \(displayName) favourites, likes and followed creators inside the \(place). They do not go into your ZEROCHILL Library."
            }
            return "Log in to \(displayName) to sync your favourites, likes and followed creators inside the \(place)."
        }
        if signedIn {
            return "ZEROCHILL imports your favourites, likes and followed creators from \(displayName) into your ZEROCHILL Library."
        }
        return "Log in to \(displayName) to import your favourites, likes and followed creators into your ZEROCHILL Library."
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 12) {
                    Text(displayName + " account")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(textColor)
                    Spacer(minLength: 0)
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(textColor)
                            .frame(width: 32, height: 32)
                            .background(surface, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Close")
                }

                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 10) {
                        if signedIn {
                            if let avatar = profile?.avatarURL, let url = URL(string: avatar), !avatar.isEmpty {
                                RemoteImage(url: url, headers: ["User-Agent": accounts.descriptor(sourceID)?.userAgent ?? SourceAccountStore.mobileUserAgent])
                                    .frame(width: 42, height: 42)
                                    .clipShape(Circle())
                                    .background(surface)
                            } else {
                                ZStack {
                                    Circle().fill(accent.opacity(0.25)).frame(width: 42, height: 42)
                                    Image(systemName: "person.fill")
                                        .font(.system(size: 17, weight: .bold))
                                        .foregroundStyle(accent)
                                }
                            }
                        } else {
                            Image(systemName: "person.crop.circle")
                                .font(.system(size: 22, weight: .semibold))
                                .foregroundStyle(mutedColor)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(accountName)
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(textColor)
                                .lineLimit(1)
                            if signedIn {
                                HStack(spacing: 4) {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.system(size: 11, weight: .bold))
                                        .foregroundStyle(Color.green)
                                    Text("Signed in to \(displayName)")
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(mutedColor)
                                }
                            }
                        }
                    }
                    if signedIn, let profile = profile {
                        HStack(spacing: 12) {
                            if let favorites = profile.favoritesCount {
                                Text("\(favorites) favourites")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(textColor)
                            }
                            if let subscriptions = profile.subscriptionsCount {
                                Text("\(subscriptions) subscriptions")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(textColor)
                            }
                            Spacer(minLength: 0)
                        }
                    }
                    Text(accountNote)
                        .font(.system(size: 13))
                        .foregroundStyle(mutedColor)
                        .fixedSize(horizontal: false, vertical: true)

                    if signedIn {
                        Button {
                            Task {
                                await accounts.sync(sourceID)
                                onChanged()
                            }
                        } label: {
                            HStack(spacing: 8) {
                                if syncing {
                                    ProgressView().controlSize(.small).tint(.white)
                                }
                                Text(syncing ? "Syncing…" : "Sync now")
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundStyle(.white)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(accent, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .disabled(syncing)
                    }

                    Button {
                        loginSource = accounts.descriptor(sourceID)
                    } label: {
                        Text(signedIn ? "Log in again" : "Log in to \(displayName)")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(signedIn ? textColor : .white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(signedIn ? surface : accent, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)

                    if signedIn {
                        Button {
                            Task {
                                await accounts.signOut(sourceID)
                                onChanged()
                            }
                        } label: {
                            Text("Sign out")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(mutedColor)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 11)
                                .background(surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }

                    if let message = accounts.messages[sourceID] ?? accounts.errors[sourceID], !message.isEmpty {
                        Text(message)
                            .font(.system(size: 12))
                            .foregroundStyle(mutedColor)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Link(destination: siteURL) {
                        HStack(spacing: 6) {
                            Image(systemName: "safari")
                            Text("Open \(displayName)")
                        }
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(textColor)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background(surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .padding(16)
        }
        .scrollIndicators(.hidden)
        .background(background.ignoresSafeArea())
        .presentationDetents([.medium, .large])
        .presentationBackground(background)
        .sheet(item: $loginSource, onDismiss: {
            Task {
                await accounts.sync(sourceID)
                onChanged()
            }
        }) { source in
            SourceLoginView(descriptor: source, onSignedIn: {
                loginSource = nil
            })
            .environmentObject(theme)
        }
    }
}
