import SwiftUI
import WebKit

/// In-app browser sheet for signing in to one source website. Cookies are kept
/// in the default WebKit data store. The sheet checks the website session while
/// it is open and closes by itself once the source confirms the login, so the
/// app can sync the account.
struct SourceLoginView: View {
    let descriptor: SourceLoginDescriptor
    var onSignedIn: (() -> Void)? = nil
    @EnvironmentObject private var theme: AppTheme
    @Environment(\.dismiss) private var dismiss
    @State private var isLoading = true

    var body: some View {
        NavigationStack {
            ZStack(alignment: .top) {
                theme.palette.background.ignoresSafeArea()
                LoginWebView(
                    urlString: descriptor.loginURL,
                    userAgent: descriptor.userAgent,
                    cookieDomains: descriptor.cookieDomains,
                    isLoading: $isLoading,
                    verifySession: {
                        let state = await SourceAccountStore.shared.verifySession(descriptor.id)
                        return state == .signedIn
                    },
                    onSignedIn: {
                        onSignedIn?()
                        dismiss()
                    }
                )
                if isLoading {
                    ProgressView()
                        .tint(theme.palette.accent)
                        .padding(.top, 14)
                }
            }
            .navigationTitle("Sign in to \(descriptor.title)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") {
                        dismiss()
                    }
                    .font(theme.font(size: 15, weight: .semibold))
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") {
                        dismiss()
                    }
                    .font(theme.font(size: 15, weight: .bold))
                }
            }
            .safeAreaInset(edge: .bottom) {
                HStack(spacing: 8) {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 11, weight: .semibold))
                    Text("Log in on this page. ZEROCHILL closes it and syncs your \(descriptor.title) account.")
                        .font(theme.font(size: 12))
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .foregroundStyle(theme.palette.textSecondary)
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(theme.palette.background)
            }
        }
    }
}

struct LoginWebView: UIViewRepresentable {
    let urlString: String
    let userAgent: String
    let cookieDomains: [String]
    @Binding var isLoading: Bool
    var verifySession: () async -> Bool = { false }
    var onSignedIn: () -> Void = {}

    func makeCoordinator() -> Coordinator {
        Coordinator(
            isLoading: $isLoading,
            cookieDomains: cookieDomains,
            verifySession: verifySession,
            onSignedIn: onSignedIn
        )
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        let view = WKWebView(frame: .zero, configuration: config)
        view.navigationDelegate = context.coordinator
        view.allowsBackForwardNavigationGestures = true
        view.customUserAgent = userAgent
        if let url = URL(string: urlString) {
            view.load(URLRequest(url: url))
        }
        return view
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate {
        private let isLoading: Binding<Bool>
        private let cookieDomains: [String]
        private let verifySession: () async -> Bool
        private let onSignedIn: () -> Void
        private var didNotify = false
        private var isChecking = false
        private var isPolling = false
        private var lastCheck = Date.distantPast
        private var lastSignature = ""
        private var pollGeneration = 0

        init(
            isLoading: Binding<Bool>,
            cookieDomains: [String],
            verifySession: @escaping () async -> Bool,
            onSignedIn: @escaping () -> Void
        ) {
            self.isLoading = isLoading
            self.cookieDomains = cookieDomains
            self.verifySession = verifySession
            self.onSignedIn = onSignedIn
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            isLoading.wrappedValue = true
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            isLoading.wrappedValue = false
            startPolling(webView)
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            isLoading.wrappedValue = false
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            isLoading.wrappedValue = false
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            isLoading.wrappedValue = false
        }

        private func startPolling(_ webView: WKWebView) {
            guard !didNotify, !isPolling else { return }
            isPolling = true
            pollGeneration += 1
            let token = pollGeneration
            poll(webView, token: token)
        }

        private func poll(_ webView: WKWebView, token: Int) {
            guard !didNotify, token == pollGeneration else {
                isPolling = false
                return
            }
            evaluate(webView) { [weak self, weak webView] in
                guard let self = self, let webView = webView, !self.didNotify, token == self.pollGeneration else { return }
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                    self.poll(webView, token: token)
                }
            }
        }

        private func evaluate(_ webView: WKWebView, done: @escaping () -> Void) {
            guard !didNotify, !isChecking else {
                done()
                return
            }
            let elapsed = Date().timeIntervalSince(lastCheck)
            WKWebsiteDataStore.default().httpCookieStore.getAllCookies { [weak self] cookies in
                guard let self = self else {
                    done()
                    return
                }
                let now = Date()
                let live = cookies.filter { cookie in
                    guard !cookie.value.isEmpty else { return false }
                    if let expiry = cookie.expiresDate, expiry <= now { return false }
                    return self.hostMatches(cookie.domain)
                }
                let signature = live.map { $0.name + "=" + $0.value }.sorted().joined(separator: "|")
                DispatchQueue.main.async {
                    guard !self.didNotify else {
                        done()
                        return
                    }
                    guard !signature.isEmpty else {
                        self.lastCheck = Date()
                        done()
                        return
                    }
                    let changed = signature != self.lastSignature
                    // The site can keep the same cookie names after an in-page login,
                    // so also check again every few seconds while the sheet is open.
                    if !changed && elapsed < 2.5 {
                        done()
                        return
                    }
                    self.lastSignature = signature
                    self.lastCheck = Date()
                    self.isChecking = true
                    Task { @MainActor [weak self] in
                        guard let self = self else {
                            done()
                            return
                        }
                        guard !self.didNotify else {
                            self.isChecking = false
                            done()
                            return
                        }
                        let signedIn = await self.verifySession()
                        self.isChecking = false
                        if signedIn && !self.didNotify {
                            self.didNotify = true
                            self.pollGeneration += 1
                            self.onSignedIn()
                        }
                        done()
                    }
                }
            }
        }

        private func hostMatches(_ host: String) -> Bool {
            let value = host.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
            for domain in cookieDomains {
                let target = domain.lowercased()
                if value == target || value.hasSuffix("." + target) { return true }
            }
            return false
        }
    }
}
