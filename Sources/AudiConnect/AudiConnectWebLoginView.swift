//
//  AudiConnectWebLoginView.swift
//  AudiConnect
//
//  Shows Audi's sign-in page and catches the localhost callback it redirects
//  to, so the user never has to copy a URL.
//
//  ASWebAuthenticationSession can't be used: Audi only accepts an
//  `http://localhost` redirect, which it can't intercept.
//

#if canImport(SwiftUI) && canImport(WebKit) && (os(iOS) || os(macOS) || os(visionOS))
import SwiftUI
import WebKit

/// Audi's sign-in page in a web view. Calls `onCallback` once with the callback URL;
/// pass it to ``AudiConnectWebLogin/exchange(callbackURL:for:urlSession:)``.
///
/// Wrap it in your own navigation UI (title, cancel button) as needed.
public struct AudiConnectWebLoginView: View {

    private let request: AudiConnectWebLoginRequest
    private let onCallback: (URL) -> Void

    @State private var isLoading = true

    public init(request: AudiConnectWebLoginRequest, onCallback: @escaping (URL) -> Void) {
        self.request = request
        self.onCallback = onCallback
    }

    public var body: some View {
        LoginWebView(url: request.url, isLoading: $isLoading, onCallback: onCallback)
            .overlay {
                if isLoading {
                    ProgressView()
                }
            }
    }
}

@MainActor
private final class LoginNavigationDelegate: NSObject, WKNavigationDelegate {

    private let onCallback: (URL) -> Void
    private let setLoading: (Bool) -> Void
    private var hasHandledCallback = false

    init(onCallback: @escaping (URL) -> Void, setLoading: @escaping (Bool) -> Void) {
        self.onCallback = onCallback
        self.setLoading = setLoading
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction
    ) async -> WKNavigationActionPolicy {
        if let url = navigationAction.request.url, handle(url) {
            return .cancel
        }
        return .allow
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        setLoading(true)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        setLoading(false)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        // Fallback: if the redirect slipped past the policy check, loading
        // localhost fails, and the failing URL still carries the code.
        if let url = (error as NSError).userInfo[NSURLErrorFailingURLErrorKey] as? URL, handle(url) {
            return
        }
        setLoading(false)
    }

    private func handle(_ url: URL) -> Bool {
        guard AudiConnectWebLogin.isCallback(url) else { return false }
        if !hasHandledCallback {
            hasHandledCallback = true
            onCallback(url)
        }
        return true
    }
}

@MainActor
private func makeWebView(url: URL, delegate: LoginNavigationDelegate) -> WKWebView {
    let configuration = WKWebViewConfiguration()
    // Don't keep Audi's cookies around; the host app stores the resulting tokens instead.
    configuration.websiteDataStore = .nonPersistent()
    let webView = WKWebView(frame: .zero, configuration: configuration)
    webView.navigationDelegate = delegate
    webView.load(URLRequest(url: url))
    return webView
}

#if os(macOS)
private struct LoginWebView: NSViewRepresentable {
    let url: URL
    @Binding var isLoading: Bool
    let onCallback: (URL) -> Void

    func makeCoordinator() -> LoginNavigationDelegate {
        LoginNavigationDelegate(onCallback: onCallback) { isLoading = $0 }
    }

    func makeNSView(context: Context) -> WKWebView {
        makeWebView(url: url, delegate: context.coordinator)
    }

    func updateNSView(_ webView: WKWebView, context: Context) {}
}
#else
private struct LoginWebView: UIViewRepresentable {
    let url: URL
    @Binding var isLoading: Bool
    let onCallback: (URL) -> Void

    func makeCoordinator() -> LoginNavigationDelegate {
        LoginNavigationDelegate(onCallback: onCallback) { isLoading = $0 }
    }

    func makeUIView(context: Context) -> WKWebView {
        makeWebView(url: url, delegate: context.coordinator)
    }

    func updateUIView(_ webView: WKWebView, context: Context) {}
}
#endif
#endif
