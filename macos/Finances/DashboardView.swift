import AppKit
import SwiftUI
import WebKit

/// The dashboard in a web view. Pages on this Mac stay in the window; any
/// other link opens in the browser, and a download goes to Downloads.
struct DashboardView: NSViewRepresentable {
    let url: URL
    @ObservedObject var controls: Controls

    /// What the menus can ask of the window.
    @MainActor
    final class Controls: ObservableObject {
        fileprivate weak var webView: WKWebView?
        func reload() { webView?.reload() }
        func back() { webView?.goBack() }
        func forward() { webView?.goForward() }
    }

    func makeCoordinator() -> Coordinator { Coordinator(home: url) }

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        let view = WKWebView(frame: .zero, configuration: config)
        view.navigationDelegate = context.coordinator
        view.uiDelegate = context.coordinator
        view.allowsBackForwardNavigationGestures = true
        view.setValue(false, forKey: "drawsBackground")      // no white flash before the page paints
        controls.webView = view
        view.load(URLRequest(url: url))
        return view
    }

    func updateNSView(_ view: WKWebView, context: Context) {
        if context.coordinator.home != url {
            context.coordinator.home = url
            view.load(URLRequest(url: url))
        }
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKDownloadDelegate {
        var home: URL
        private var saved: [ObjectIdentifier: URL] = [:]

        init(home: URL) { self.home = home }

        private func isDashboard(_ url: URL?) -> Bool {
            guard let url else { return false }
            return url.host == home.host && url.port == home.port
        }

        // MARK: Where a link goes

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            let url = action.request.url
            if isDashboard(url) || url?.scheme == "about" || url?.scheme == "blob" || url?.scheme == "data" {
                decisionHandler(action.shouldPerformDownload ? .download : .allow)
            } else {
                if let url, action.navigationType == .linkActivated { NSWorkspace.shared.open(url) }
                decisionHandler(.cancel)
            }
        }

        /// A link that asks for a new window (a statement's original, a bank's
        /// download page) opens in the browser.
        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                     for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            if let url = action.request.url { NSWorkspace.shared.open(url) }
            return nil
        }

        func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse,
                     decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
            let disposition = (response.response as? HTTPURLResponse)?
                .value(forHTTPHeaderField: "Content-Disposition") ?? ""
            let attachment = disposition.lowercased().hasPrefix("attachment")
            decisionHandler(attachment || !response.canShowMIMEType ? .download : .allow)
        }

        // MARK: Downloads (the Excel export, a report)

        func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
            download.delegate = self
        }

        func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
            download.delegate = self
        }

        func download(_ download: WKDownload, decideDestinationUsing response: URLResponse,
                      suggestedFilename: String, completionHandler: @escaping (URL?) -> Void) {
            let folder = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
            let name = suggestedFilename as NSString
            var target = folder.appendingPathComponent(suggestedFilename)
            var n = 2
            while FileManager.default.fileExists(atPath: target.path) {
                let stem = name.deletingPathExtension, ext = name.pathExtension
                target = folder.appendingPathComponent(ext.isEmpty ? "\(stem) \(n)" : "\(stem) \(n).\(ext)")
                n += 1
            }
            saved[ObjectIdentifier(download)] = target
            completionHandler(target)
        }

        func downloadDidFinish(_ download: WKDownload) {
            if let url = saved.removeValue(forKey: ObjectIdentifier(download)) {
                NSWorkspace.shared.activateFileViewerSelecting([url])
            }
        }

        func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
            saved.removeValue(forKey: ObjectIdentifier(download))
            let alert = NSAlert()
            alert.messageText = "The download did not finish."
            alert.informativeText = error.localizedDescription
            alert.runModal()
        }

        // MARK: What a page may ask the app for

        /// "Choose files" on the dashboard.
        func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters,
                     initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping ([URL]?) -> Void) {
            let panel = NSOpenPanel()
            panel.allowsMultipleSelection = parameters.allowsMultipleSelection
            panel.canChooseDirectories = parameters.allowsDirectories
            panel.canChooseFiles = true
            panel.begin { completionHandler($0 == .OK ? panel.urls : nil) }
        }

        func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                     initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
            let alert = NSAlert()
            alert.messageText = message
            alert.runModal()
            completionHandler()
        }

        func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                     initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
            let alert = NSAlert()
            alert.messageText = message
            alert.addButton(withTitle: "OK")
            alert.addButton(withTitle: "Cancel")
            completionHandler(alert.runModal() == .alertFirstButtonReturn)
        }
    }
}
