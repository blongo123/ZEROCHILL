import SwiftUI
import WebKit
import Foundation

/// Identifiable wrapper so a URL can drive `.fullScreenCover(item:)`.
struct BrowserTarget: Identifiable {
    let id = UUID()
    let url: URL
}

/// In-app browser for external links: stays inside ZEROCHILL, with X to exit
/// and back/forward arrows at the top so the user can page back or scroll up to leave.
struct InAppBrowserView: View {
    let url: URL
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var theme: AppTheme
    @StateObject private var model = InAppBrowserModel()

    var body: some View {
        VStack(spacing: 0) {
            topBar
            Divider().overlay(theme.palette.divider)
            ZStack(alignment: .top) {
                InAppWebView(model: model)
                if model.isLoading {
                    ProgressView(value: min(max(model.progress, 0), 1))
                        .progressViewStyle(.linear)
                        .tint(theme.palette.accent)
                }
            }
            if let error = model.loadError {
                errorBar(error)
            }
        }
        .background(theme.palette.background.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .onAppear { model.load(url) }
    }

    private var topBar: some View {
        HStack(spacing: 6) {
            Button {
                dismiss()
            } label: {
                icon("xmark")
            }
            .accessibilityLabel("Close browser")

            Button {
                model.goBack()
            } label: {
                icon("chevron.left")
            }
            .disabled(!model.canGoBack)
            .opacity(model.canGoBack ? 1 : 0.35)
            .accessibilityLabel("Back")

            Button {
                model.goForward()
            } label: {
                icon("chevron.right")
            }
            .disabled(!model.canGoForward)
            .opacity(model.canGoForward ? 1 : 0.35)
            .accessibilityLabel("Forward")

            VStack(alignment: .leading, spacing: 1) {
                Text(headline)
                    .font(theme.font(size: 13, weight: .semibold))
                    .foregroundStyle(theme.palette.textPrimary)
                    .lineLimit(1)
                Text(hostLine)
                    .font(theme.font(size: 11))
                    .foregroundStyle(theme.palette.textMuted)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)

            Button {
                model.reload()
            } label: {
                icon("arrow.clockwise")
            }
            .accessibilityLabel("Reload")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 7)
        .background(theme.palette.surface)
    }

    private var headline: String {
        if !model.title.isEmpty { return model.title }
        if !model.host.isEmpty { return model.host }
        return url.host ?? url.absoluteString
    }

    private var hostLine: String {
        if let current = model.currentURL?.host, !current.isEmpty { return current }
        if !model.host.isEmpty { return model.host }
        return url.absoluteString
    }

    private func icon(_ name: String) -> some View {
        Image(systemName: name)
            .font(.system(size: 14, weight: .bold))
            .foregroundStyle(theme.palette.textPrimary)
            .frame(width: 36, height: 36)
            .background(
                Circle().fill(theme.glassEnabled ? Color.white.opacity(0.07) : theme.palette.raised)
            )
            .contentShape(Circle())
    }

    private func errorBar(_ message: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(theme.palette.warning)
            Text(message)
                .font(theme.font(size: 12))
                .foregroundStyle(theme.palette.textSecondary)
                .lineLimit(2)
            Spacer(minLength: 0)
            Button("Retry") {
                model.reload()
            }
            .font(theme.font(size: 12, weight: .bold))
            .foregroundStyle(theme.palette.accent)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(theme.palette.raised)
    }
}

/// Hosts the shared WKWebView.
struct InAppWebView: UIViewRepresentable {
    @ObservedObject var model: InAppBrowserModel

    func makeUIView(context: Context) -> WKWebView {
        model.webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

/// Navigation state for the in-app browser. WKWebView callbacks arrive on the
/// main thread; published values are updated there.
final class InAppBrowserModel: NSObject, ObservableObject {
    @Published var title = ""
    @Published var host = ""
    @Published var currentURL: URL?
    @Published var canGoBack = false
    @Published var canGoForward = false
    @Published var isLoading = false
    @Published var progress: Double = 0
    @Published var loadError: String?

    let webView: WKWebView
    private var lastURL: URL?
    private var observations: [NSKeyValueObservation] = []

    override init() {
        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = [.audio, .video]
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true
        webView = WKWebView(frame: .zero, configuration: configuration)
        super.init()
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.customUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.5 Mobile/15E148 Safari/604.1"
        observations = [
            webView.observe(\.canGoBack, options: [.new]) { [weak self] view, _ in
                let value = view.canGoBack
                DispatchQueue.main.async { self?.canGoBack = value }
            },
            webView.observe(\.canGoForward, options: [.new]) { [weak self] view, _ in
                let value = view.canGoForward
                DispatchQueue.main.async { self?.canGoForward = value }
            },
            webView.observe(\.estimatedProgress, options: [.new]) { [weak self] view, _ in
                let value = view.estimatedProgress
                DispatchQueue.main.async { self?.progress = value }
            },
            webView.observe(\.title, options: [.new]) { [weak self] view, _ in
                let value = view.title ?? ""
                DispatchQueue.main.async {
                    guard let self = self else { return }
                    if !value.isEmpty { self.title = value }
                    self.sync()
                }
            }
        ]
    }

    func load(_ url: URL) {
        if lastURL == url, webView.url != nil, loadError == nil { return }
        lastURL = url
        loadError = nil
        host = url.host ?? ""
        webView.load(URLRequest(url: url, cachePolicy: .useProtocolCachePolicy, timeoutInterval: 30))
    }

    func goBack() {
        if webView.canGoBack { webView.goBack() }
    }

    func goForward() {
        if webView.canGoForward { webView.goForward() }
    }

    func reload() {
        loadError = nil
        if webView.url == nil, let last = lastURL {
            webView.load(URLRequest(url: last))
        } else {
            webView.reload()
        }
    }

    private func sync() {
        canGoBack = webView.canGoBack
        canGoForward = webView.canGoForward
        currentURL = webView.url
        if let host = webView.url?.host, !host.isEmpty { self.host = host }
    }
}

extension InAppBrowserModel: WKNavigationDelegate {
    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        isLoading = true
        loadError = nil
        sync()
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        sync()
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        isLoading = false
        if let title = webView.title, !title.isEmpty { self.title = title }
        sync()
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        handle(error)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        handle(error)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        webView.reload()
    }

    private func handle(_ error: Error) {
        let code = (error as NSError).code
        // Ignore cancellations (a new navigation started) and frame-load interrupts.
        if code == NSURLErrorCancelled || code == 102 { return }
        isLoading = false
        loadError = error.localizedDescription
        sync()
    }
}

extension InAppBrowserModel: WKUIDelegate {
    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        // target=_blank links and pop-ups stay in the same in-app browser.
        if navigationAction.targetFrame == nil, let url = navigationAction.request.url {
            webView.load(URLRequest(url: url))
        }
        return nil
    }
}
