import SwiftUI
import WebKit

/// In-app browser sheet for signing in to one source website. Cookies are kept
/// in the default WebKit data store. When the website returns to a signed-in
/// page after login, the sheet closes by itself so the app can sync the account.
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
    var onSignedIn: () -> Void = {}

    func makeCoordinator() -> Coordinator {
        Coordinator(isLoading: $isLoading, cookieDomains: cookieDomains, onSignedIn: onSignedIn)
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
        private let onSignedIn: () -> Void
        private var didNotify = false
        private var checkToken = 0

        init(isLoading: Binding<Bool>, cookieDomains: [String], onSignedIn: @escaping () -> Void) {
            self.isLoading = isLoading
            self.cookieDomains = cookieDomains
            self.onSignedIn = onSignedIn
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            isLoading.wrappedValue = true
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            isLoading.wrappedValue = false
            checkIfSignedIn(webView)
            scheduleCookieCheck(webView)
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            isLoading.wrappedValue = false
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            isLoading.wrappedValue = false
        }

        private func isLoginPage(_ url: URL?) -> Bool {
            guard let url = url else { return true }
            let path = url.path.lowercased()
            let banned = ["login", "signin", "sign-in", "signup", "sign-up", "register", "reset", "forgot", "auth", "oauth", "verify"]
            for part in banned where path.contains(part) { return true }
            return false
        }

        private func hostMatches(_ host: String) -> Bool {
            let value = host.lowercased()
            for domain in cookieDomains {
                let target = domain.lowercased()
                if value == target || value.hasSuffix("." + target) { return true }
            }
            return false
        }

        private func checkIfSignedIn(_ webView: WKWebView) {
            guard !didNotify, let url = webView.url, let host = url.host, hostMatches(host) else { return }
            guard !isLoginPage(url) else { return }
            let token = checkToken
            WKWebsiteDataStore.default().httpCookieStore.getAllCookies { [weak self] cookies in
                DispatchQueue.main.async {
                    guard let self = self, !self.didNotify, self.checkToken == token else { return }
                    let hasSession = cookies.contains { cookie in
                        let domain = cookie.domain.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
                        let matches = self.cookieDomains.contains { target in
                            domain == target || domain.hasSuffix("." + target)
                        }
                        return matches && !cookie.value.isEmpty
                    }
                    guard hasSession else { return }
                    self.didNotify = true
                    self.onSignedIn()
                }
            }
        }

        private func scheduleCookieCheck(_ webView: WKWebView) {
            guard !didNotify else { return }
            checkToken += 1
            let token = checkToken
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self, weak webView] in
                guard let self = self, let webView = webView, !self.didNotify, self.checkToken == token else { return }
                self.checkIfSignedIn(webView)
                if !self.didNotify {
                    self.scheduleCookieCheck(webView)
                }
            }
        }
    }
}
