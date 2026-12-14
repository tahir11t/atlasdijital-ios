import SwiftUI
import WebKit

enum PageProblem: Equatable { case offline, disconnected }

/// Shows the PC's phone page. "Save to phone" is handled by the app, so files go straight to Photos.
struct PhonePage: UIViewRepresentable {
    let home: URL
    let reload: Int
    @Binding var problem: PageProblem?
    let save: (URL) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        // The page explains how to save from Safari; here the app does it, so hide that text.
        config.userContentController.addUserScript(WKUserScript(
            source: "const s = document.createElement('style'); s.textContent = '[data-t=saveHelp]{display:none}'; document.head.appendChild(s);",
            injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        let view = WKWebView(frame: .zero, configuration: config)
        view.navigationDelegate = context.coordinator
        view.uiDelegate = context.coordinator
        view.isOpaque = false
        view.backgroundColor = .clear
        view.allowsLinkPreview = false
        context.coordinator.loaded = reload
        view.load(URLRequest(url: home, timeoutInterval: 15))
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {
        context.coordinator.parent = self
        if context.coordinator.loaded != reload {
            context.coordinator.loaded = reload
            view.load(URLRequest(url: home, timeoutInterval: 15))
        }
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        var parent: PhonePage
        var loaded = 0

        init(_ parent: PhonePage) { self.parent = parent }

        private func isOurs(_ url: URL) -> Bool {
            url.scheme == parent.home.scheme && url.host == parent.home.host && url.port == parent.home.port && url.path.hasPrefix(parent.home.path)
        }

        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
            guard let url = navigationAction.request.url, isOurs(url) else { return .cancel }
            if url.path.contains("/file/") { parent.save(url); return .cancel }
            return .allow
        }

        func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse) async -> WKNavigationResponsePolicy {
            if let http = navigationResponse.response as? HTTPURLResponse, http.statusCode == 401 {
                parent.problem = .disconnected
                return .cancel
            }
            return .allow
        }

        // Files that open in a new window (text files) are saved or shared instead.
        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            if let url = navigationAction.request.url, isOurs(url), url.path.contains("/file/") { parent.save(url) }
            return nil
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            let e = error as NSError
            // Cancelled on purpose (a saved file, or a refused page) is not a connection problem.
            if e.code == NSURLErrorCancelled || (e.domain == "WebKitErrorDomain" && e.code == 102) { return }
            parent.problem = .offline
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { webView.load(URLRequest(url: parent.home, timeoutInterval: 15)) }
    }
}
