import Foundation
import Combine
import Supabase

/// Public profile row from the existing Supabase `profiles` table.
struct AccountProfile: Codable, Hashable {
    var userID: UUID?
    var username: String
    var displayName: String?
    var avatarPath: String?
    var createdAt: String?

    enum CodingKeys: String, CodingKey {
        case userID = "user_id"
        case username
        case displayName = "display_name"
        case avatarPath = "avatar_path"
        case createdAt = "created_at"
    }

    var name: String {
        if let displayName = displayName?.trimmingCharacters(in: .whitespacesAndNewlines), !displayName.isEmpty {
            return displayName
        }
        return username
    }
}

/// ZEROCHILL ID: optional account on the existing Supabase project. Uses only the public
/// publishable key. No new backend, no push notifications.
@MainActor
final class AccountStore: ObservableObject {
    @Published private(set) var isSignedIn = false
    @Published private(set) var userID: UUID?
    @Published private(set) var email: String?
    @Published private(set) var profile: AccountProfile?
    @Published private(set) var isLoading = false
    @Published private(set) var isBusy = false
    @Published var errorMessage: String?
    @Published var infoMessage: String?

    let isConfigured: Bool
    private let client: SupabaseClient?

    init() {
        if AppConfig.supabaseConfigured, let url = URL(string: AppConfig.supabaseURL) {
            isConfigured = true
            client = SupabaseClient(supabaseURL: url, supabaseKey: AppConfig.supabasePublishableKey)
        } else {
            isConfigured = false
            client = nil
        }
    }

    // MARK: - Session

    func restoreSession() async {
        guard let client = client, !isSignedIn else { return }
        do {
            let session = try await client.auth.session
            apply(session.user)
            await refreshProfile()
        } catch {
            // No saved session. Stay signed out.
        }
    }

    func signIn(email rawEmail: String, password: String) async {
        guard let client = client else { return }
        let trimmedEmail = rawEmail.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmedEmail.contains("@"), trimmedEmail.count >= 5 else {
            errorMessage = "Enter a valid email address."
            return
        }
        guard !password.isEmpty else {
            errorMessage = "Enter your password."
            return
        }
        begin()
        defer { isBusy = false }
        do {
            let session = try await client.auth.signIn(email: trimmedEmail, password: password)
            apply(session.user)
            await refreshProfile()
            errorMessage = nil
            infoMessage = "Signed in as @\(profile?.username ?? "member")."
        } catch {
            errorMessage = AccountStore.friendly(error)
        }
    }

    func signUp(
        email rawEmail: String,
        password: String,
        confirmPassword: String,
        username rawUsername: String,
        displayName: String,
        adultConfirmed: Bool,
        termsAccepted: Bool
    ) async {
        guard let client = client else { return }
        let trimmedEmail = rawEmail.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedUsername = rawUsername.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedDisplay = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmedEmail.contains("@"), trimmedEmail.count >= 5 else {
            errorMessage = "Enter a valid email address."
            return
        }
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_")
        guard trimmedUsername.count >= 3, trimmedUsername.count <= 20,
              trimmedUsername.unicodeScalars.allSatisfy({ allowed.contains($0) }) else {
            errorMessage = "Username must be 3 to 20 characters: letters, numbers or underscore."
            return
        }
        guard password.count >= 8 else {
            errorMessage = "Password must be at least 8 characters."
            return
        }
        guard password == confirmPassword else {
            errorMessage = "Passwords do not match."
            return
        }
        guard adultConfirmed else {
            errorMessage = "Confirm that you are 18 or older."
            return
        }
        guard termsAccepted else {
            errorMessage = "Accept the terms and the 18+ notice to create an account."
            return
        }
        guard trimmedDisplay.count <= 40 else {
            errorMessage = "Display name must be 40 characters or fewer."
            return
        }
        begin()
        defer { isBusy = false }
        var data: [String: AnyJSON] = [
            "username": .string(trimmedUsername),
            "adult_confirmed": .bool(true),
            "terms_accepted": .bool(true)
        ]
        if !trimmedDisplay.isEmpty {
            data["display_name"] = .string(trimmedDisplay)
        }
        do {
            let response = try await client.auth.signUp(email: trimmedEmail, password: password, data: data)
            if let session = response.session {
                apply(session.user)
                await refreshProfileWithRetry()
                errorMessage = nil
                infoMessage = "Welcome to ZEROCHILL, @\(profile?.username ?? trimmedUsername)."
            } else {
                errorMessage = nil
                infoMessage = "Account created. Check \(trimmedEmail) for a confirmation link, then sign in."
            }
        } catch {
            errorMessage = AccountStore.friendly(error)
        }
    }

    func signOut() async {
        guard let client = client else { return }
        begin()
        defer { isBusy = false }
        do {
            try await client.auth.signOut()
        } catch {
            // Local state is cleared even when the server call fails.
        }
        isSignedIn = false
        userID = nil
        email = nil
        profile = nil
        errorMessage = nil
        infoMessage = "Signed out."
    }

    // MARK: - Profile

    func refreshProfile() async {
        guard let client = client, let uid = userID else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            let rows = try await fetchProfile(client: client, uid: uid)
            profile = rows.first
        } catch {
            Diagnostics.shared.record("account", "Profile fetch failed: \(error.localizedDescription)")
            if profile == nil {
                errorMessage = "Signed in, but the profile could not be loaded: \(error.localizedDescription)"
            }
        }
    }

    /// The signup trigger creates the profile row; retry briefly until it is visible.
    private func refreshProfileWithRetry() async {
        for attempt in 0..<4 {
            await refreshProfile()
            if profile != nil { return }
            if attempt < 3 {
                try? await Task.sleep(nanoseconds: 700_000_000)
            }
        }
    }

    func updateDisplayName(_ raw: String) async {
        guard let client = client, let uid = userID else { return }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count <= 40 else {
            errorMessage = "Display name must be 40 characters or fewer."
            return
        }
        begin()
        defer { isBusy = false }
        do {
            let value: String? = trimmed.isEmpty ? nil : trimmed
            try await client
                .from("profiles")
                .update(["display_name": value])
                .eq("user_id", value: uid.uuidString.lowercased())
                .execute()
            await refreshProfile()
            errorMessage = nil
            infoMessage = "Profile updated."
        } catch {
            errorMessage = "Could not update the profile: \(error.localizedDescription)"
        }
    }

    private func fetchProfile(client: SupabaseClient, uid: UUID) async throws -> [AccountProfile] {
        let response = try await client
            .from("profiles")
            .select("user_id, username, display_name, avatar_path, created_at")
            .eq("user_id", value: uid.uuidString.lowercased())
            .limit(1)
            .execute()
        return try JSONDecoder().decode([AccountProfile].self, from: response.data)
    }

    // MARK: - Helpers

    private func begin() {
        errorMessage = nil
        infoMessage = nil
        isBusy = true
    }

    private func apply(_ user: User) {
        isSignedIn = true
        userID = user.id
        email = user.email
    }

    static func friendly(_ error: Error) -> String {
        let message = error.localizedDescription
        let lowered = message.lowercased()
        if lowered.contains("invalid login credentials") {
            return "Email or password is incorrect."
        }
        if lowered.contains("email not confirmed") {
            return "Confirm your email first. Check your inbox for the link."
        }
        if lowered.contains("already registered") || lowered.contains("already been registered") {
            return "This email already has an account. Sign in instead."
        }
        if lowered.contains("database error saving new user") {
            return "The account could not be created. The username may be taken or signups may be closed."
        }
        if lowered.contains("username") {
            return "The username is not available or not valid. Try another one."
        }
        if lowered.contains("rate limit") || lowered.contains("too many") {
            return "Too many attempts. Wait a minute and try again."
        }
        if lowered.contains("network") || lowered.contains("offline") || lowered.contains("internet") {
            return "Network error. Check your connection and try again."
        }
        return message
    }
}
