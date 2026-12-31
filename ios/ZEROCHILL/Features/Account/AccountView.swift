import SwiftUI

/// ZEROCHILL ID screen: optional sign in, account creation and profile on the existing Supabase project.
@MainActor
struct AccountView: View {
    @EnvironmentObject private var theme: AppTheme
    @StateObject private var store = AccountStore()

    @State private var mode: Mode = .signIn
    @State private var email = ""
    @State private var password = ""
    @State private var confirmPassword = ""
    @State private var username = ""
    @State private var displayName = ""
    @State private var adultConfirmed = false
    @State private var termsAccepted = false
    @State private var showEditName = false
    @State private var draftName = ""
    @State private var showNotice = false

    private enum Mode: String, CaseIterable, Identifiable {
        case signIn
        case signUp

        var id: String { rawValue }

        var title: String {
            switch self {
            case .signIn: return "Sign In"
            case .signUp: return "Create Account"
            }
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                if !store.isConfigured {
                    notConfiguredCard
                } else if store.isSignedIn {
                    signedInContent
                } else {
                    signedOutContent
                }
                noticeFooter
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 30)
            .readableWidth(660)
        }
        .scrollIndicators(.hidden)
        .background(theme.palette.background.ignoresSafeArea())
        .navigationTitle("ZEROCHILL ID")
        .navigationBarTitleDisplayMode(.inline)
        .task { await store.restoreSession() }
        .alert("Display name", isPresented: $showEditName) {
            TextField("Display name", text: $draftName)
            Button("Save") {
                Task { await store.updateDisplayName(draftName) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Leave it empty to show your username instead.")
        }
        .sheet(isPresented: $showNotice) {
            NavigationStack {
                NoticeSheet()
                    .environmentObject(theme)
            }
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            DevilMarkView(tint: theme.palette.accent)
                .frame(width: 56, height: 56)
            VStack(alignment: .leading, spacing: 2) {
                Text("ZEROCHILL ID")
                    .font(theme.font(size: 22, weight: .bold))
                    .foregroundStyle(theme.palette.textPrimary)
                Text("Optional account on the existing ZEROCHILL backend")
                    .font(theme.font(size: 12))
                    .foregroundStyle(theme.palette.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
    }

    private var notConfiguredCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            StateMessageView(
                icon: "person.badge.key",
                title: "ZEROCHILL ID is off in this build",
                message: "The public Supabase publishable key is missing. Add it as SupabasePublishableKey in ZEROCHILL/Resources/AppConfig.plist, then rebuild. Browsing, Library, downloads and Smart Cache work without an account."
            )
        }
    }

    // MARK: - Signed out

    private var signedOutContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                ForEach(Mode.allCases) { item in
                    ZChip(title: item.title, isSelected: mode == item, icon: item == .signIn ? "arrow.right.circle.fill" : "person.badge.plus") {
                        mode = item
                        store.errorMessage = nil
                        store.infoMessage = nil
                    }
                }
            }

            VStack(alignment: .leading, spacing: 12) {
                field("Email", text: $email, keyboard: .emailAddress)
                if mode == .signUp {
                    field("Username (3–20 letters, numbers, _)", text: $username)
                    field("Display name (optional)", text: $displayName, capitalization: .words)
                }
                field("Password", text: $password, secure: true)
                if mode == .signUp {
                    field("Confirm password", text: $confirmPassword, secure: true)
                    CheckRow(title: "I confirm that I am 18 years or older.", isOn: $adultConfirmed)
                    CheckRow(title: "I accept the 18+ notice and the terms of use.", isOn: $termsAccepted)
                    Button {
                        showNotice = true
                    } label: {
                        Text("Read the 18+ warning and notice")
                            .font(theme.font(size: 13, weight: .semibold))
                            .foregroundStyle(theme.palette.accent)
                    }
                    .buttonStyle(.plain)
                } else {
                    Button {
                        showNotice = true
                    } label: {
                        Text("Read the 18+ warning and notice")
                            .font(theme.font(size: 13, weight: .semibold))
                            .foregroundStyle(theme.palette.accent)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(14)
            .glassSurface(20)

            if let error = store.errorMessage {
                messageBox(error, color: theme.palette.destructive)
            }
            if let info = store.infoMessage {
                messageBox(info, color: theme.palette.success)
            }

            Button {
                theme.tapFeedback()
                submit()
            } label: {
                PrimaryActionLabel(
                    title: submitTitle,
                    icon: mode == .signIn ? "arrow.right.circle.fill" : "person.badge.plus",
                    isEnabled: !store.isBusy
                )
            }
            .buttonStyle(.plain)
            .disabled(store.isBusy)

            if store.isBusy {
                HStack(spacing: 8) {
                    ProgressView().tint(theme.palette.accent)
                    Text("Talking to ZEROCHILL ID…")
                        .font(theme.font(size: 12))
                        .foregroundStyle(theme.palette.textMuted)
                }
            }
        }
    }

    private var submitTitle: String {
        switch mode {
        case .signIn: return "Sign In"
        case .signUp: return "Create Account"
        }
    }

    private func submit() {
        switch mode {
        case .signIn:
            Task { await store.signIn(email: email, password: password) }
        case .signUp:
            Task {
                await store.signUp(
                    email: email,
                    password: password,
                    confirmPassword: confirmPassword,
                    username: username,
                    displayName: displayName,
                    adultConfirmed: adultConfirmed,
                    termsAccepted: termsAccepted
                )
            }
        }
    }

    // MARK: - Signed in

    private var signedInContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 14) {
                    ZStack {
                        Circle().fill(theme.palette.selection)
                        Text(initial)
                            .font(.system(size: 24, weight: .heavy, design: .rounded))
                            .foregroundStyle(theme.palette.accent)
                    }
                    .frame(width: 64, height: 64)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(store.profile?.name ?? "ZEROCHILL member")
                            .font(theme.font(size: 18, weight: .bold))
                            .foregroundStyle(theme.palette.textPrimary)
                            .lineLimit(1)
                        if let username = store.profile?.username {
                            Text("@\(username)")
                                .font(theme.font(size: 13, weight: .semibold))
                                .foregroundStyle(theme.palette.accent)
                        }
                        if let email = store.email {
                            Text(email)
                                .font(theme.font(size: 12))
                                .foregroundStyle(theme.palette.textMuted)
                                .lineLimit(1)
                        }
                    }
                    Spacer(minLength: 0)
                }

                if store.isLoading {
                    HStack(spacing: 8) {
                        ProgressView().tint(theme.palette.accent)
                        Text("Loading profile…")
                            .font(theme.font(size: 12))
                            .foregroundStyle(theme.palette.textMuted)
                    }
                }

                if store.profile == nil && !store.isLoading {
                    Text("The profile row was not found. Check that your account finished signup, then refresh.")
                        .font(theme.font(size: 12))
                        .foregroundStyle(theme.palette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(14)
            .glassSurface(20)

            if let error = store.errorMessage {
                messageBox(error, color: theme.palette.destructive)
            }
            if let info = store.infoMessage {
                messageBox(info, color: theme.palette.success)
            }

            VStack(spacing: 10) {
                Button {
                    draftName = store.profile?.displayName ?? ""
                    showEditName = true
                } label: {
                    SecondaryActionLabel(title: "Edit display name", icon: "pencil")
                }
                .buttonStyle(.plain)

                Button {
                    Task { await store.refreshProfile() }
                } label: {
                    SecondaryActionLabel(title: "Refresh profile", icon: "arrow.clockwise")
                }
                .buttonStyle(.plain)
                .disabled(store.isLoading)

                Button(role: .destructive) {
                    theme.tapFeedback()
                    Task { await store.signOut() }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "rectangle.portrait.and.arrow.right")
                            .font(.system(size: 14, weight: .semibold))
                        Text("Sign Out")
                            .font(theme.font(size: 15, weight: .semibold))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .foregroundStyle(theme.palette.destructive)
                    .background(theme.palette.raised, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(theme.palette.destructive.opacity(0.35), lineWidth: 0.8)
                    )
                }
                .buttonStyle(.plain)
                .disabled(store.isBusy)
            }

            Text("This version of ZEROCHILL ID covers account creation, sign in and your public profile. Social feeds, comments and push notifications are not part of this build. Your library and downloads stay local and do not need an account.")
                .font(theme.font(size: 12))
                .foregroundStyle(theme.palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 4)
        }
    }

    private var initial: String {
        let source = store.profile?.name ?? store.email ?? "Z"
        return String(source.prefix(1)).uppercased()
    }

    // MARK: - Shared pieces

    private var noticeFooter: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Independent client")
                .font(theme.font(size: 12, weight: .bold))
                .foregroundStyle(theme.palette.textPrimary)
            Text("ZEROCHILL is an independent client and does not host content. ZEROCHILL ID is optional and uses the existing ZEROCHILL Supabase project with its public key.")
                .font(theme.font(size: 12))
                .foregroundStyle(theme.palette.textMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassSurface(18)
        .padding(.top, 4)
    }

    private func messageBox(_ text: String, color: Color) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "info.circle.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(color)
            Text(text)
                .font(theme.font(size: 13, weight: .semibold))
                .foregroundStyle(color)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(color.opacity(0.10), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func field(
        _ title: String,
        text: Binding<String>,
        secure: Bool = false,
        keyboard: UIKeyboardType = .default,
        capitalization: TextInputAutocapitalization = .never
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(theme.font(size: 12, weight: .semibold))
                .foregroundStyle(theme.palette.textMuted)
            Group {
                if secure {
                    SecureField("", text: text)
                } else {
                    TextField("", text: text)
                        .keyboardType(keyboard)
                        .textInputAutocapitalization(capitalization)
                        .autocorrectionDisabled()
                }
            }
            .font(theme.font(size: 15, weight: .medium))
            .foregroundStyle(theme.palette.textPrimary)
            .padding(.horizontal, 12)
            .padding(.vertical, 11)
            .background(theme.palette.raised, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(theme.palette.divider, lineWidth: 0.8)
            )
        }
    }
}
