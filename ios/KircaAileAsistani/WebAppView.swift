import SwiftUI
import UserNotifications
import WebKit

struct WebAppView: UIViewRepresentable {
    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> WKWebView {
        let preferences = WKWebpagePreferences()
        preferences.allowsContentJavaScript = true

        let config = WKWebViewConfiguration()
        config.defaultWebpagePreferences = preferences
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.websiteDataStore = .default()
        config.userContentController.add(context.coordinator, name: "aileNotify")
        config.userContentController.addUserScript(
            WKUserScript(
                source: """
                window.AileNative = {
                  available: true,
                  requestPermission: function () {
                    window.webkit.messageHandlers.aileNotify.postMessage({ action: "request" });
                  },
                  notify: function (title, body, kind) {
                    window.webkit.messageHandlers.aileNotify.postMessage({
                      action: "show",
                      title: String(title || "Aile Asistanı"),
                      body: String(body || ""),
                      kind: String(kind || "genel")
                    });
                  }
                };
                document.addEventListener('gesturestart', function (e) { e.preventDefault(); }, { passive: false });
                document.addEventListener('gesturechange', function (e) { e.preventDefault(); }, { passive: false });
                document.addEventListener('gestureend', function (e) { e.preventDefault(); }, { passive: false });
                """,
                injectionTime: .atDocumentStart,
                forMainFrameOnly: true
            )
        )

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = false
        webView.isOpaque = false
        webView.backgroundColor = UIColor(red: 0.95, green: 0.94, blue: 0.91, alpha: 1)

        let scroll = webView.scrollView
        scroll.delegate = context.coordinator
        scroll.keyboardDismissMode = .interactive
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.bounces = false
        scroll.alwaysBounceVertical = false
        scroll.alwaysBounceHorizontal = false
        scroll.showsHorizontalScrollIndicator = false
        scroll.minimumZoomScale = 1
        scroll.maximumZoomScale = 1
        scroll.pinchGestureRecognizer?.isEnabled = false
        scroll.isScrollEnabled = false

        context.coordinator.webView = webView
        context.coordinator.load(into: webView)
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler, UIScrollViewDelegate {
        weak var webView: WKWebView?

        func load(into webView: WKWebView) {
            guard let url = Self.webIndexURL() else {
                let listed = (try? FileManager.default.contentsOfDirectory(atPath: Bundle.main.bundlePath))?.joined(separator: ", ") ?? "bos"
                webView.loadHTMLString(
                    "<meta name='viewport' content='width=device-width, initial-scale=1, maximum-scale=1, user-scalable=no'><body style='font: -apple-system-body; padding:24px'><h1>Aile Asistanı</h1><p>Arayüz pakete girmedi. Yeni TestFlight sürümünü yükle.</p><p style='color:#666;font-size:12px'>\(listed)</p></body>",
                    baseURL: nil
                )
                return
            }
            webView.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        }

        func viewForZooming(in scrollView: UIScrollView) -> UIView? {
            nil
        }

        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            if scrollView.contentOffset.x != 0 {
                scrollView.contentOffset.x = 0
            }
        }

        private static func webIndexURL() -> URL? {
            let candidates: [URL?] = [
                Bundle.main.url(forResource: "index", withExtension: "html", subdirectory: "Web"),
                Bundle.main.resourceURL?.appendingPathComponent("Web/index.html"),
                Bundle.main.bundleURL.appendingPathComponent("Web/index.html"),
                Bundle.main.url(forResource: "index", withExtension: "html")
            ]
            return candidates.compactMap { $0 }.first { FileManager.default.fileExists(atPath: $0.path) }
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.name == "aileNotify",
                  let body = message.body as? [String: Any],
                  let action = body["action"] as? String
            else { return }

            if action == "request" {
                UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
                    DispatchQueue.main.async {
                        let note = granted ? "İzin verildi." : "İzin verilmedi."
                        self.webView?.evaluateJavaScript(
                            "var n=document.getElementById('permitNote'); if(n) n.textContent=\(Self.jsString(note));"
                        )
                    }
                }
                return
            }

            if action == "show" {
                let title = body["title"] as? String ?? "Aile Asistanı"
                let text = body["body"] as? String ?? ""
                let kind = body["kind"] as? String ?? "genel"
                let content = UNMutableNotificationContent()
                content.title = title
                content.body = text
                content.sound = .default
                content.threadIdentifier = kind
                let request = UNNotificationRequest(
                    identifier: "aile-\(kind)-\(UUID().uuidString)",
                    content: content,
                    trigger: nil
                )
                UNUserNotificationCenter.current().add(request, withCompletionHandler: nil)
            }
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
        ) {
            guard let url = navigationAction.request.url else {
                decisionHandler(.allow)
                return
            }
            if url.isFileURL || url.scheme == "about" {
                decisionHandler(.allow)
                return
            }
            if ["http", "https"].contains(url.scheme?.lowercased() ?? "") {
                if navigationAction.navigationType == .linkActivated {
                    UIApplication.shared.open(url)
                    decisionHandler(.cancel)
                    return
                }
                decisionHandler(.allow)
                return
            }
            decisionHandler(.allow)
        }

        func webView(
            _ webView: WKWebView,
            requestMediaCapturePermissionFor origin: WKSecurityOrigin,
            initiatedByFrame frame: WKFrameInfo,
            type: WKMediaCaptureType,
            decisionHandler: @escaping (WKPermissionDecision) -> Void
        ) {
            decisionHandler(.grant)
        }

        private static func jsString(_ value: String) -> String {
            let data = try? JSONSerialization.data(withJSONObject: value, options: [])
            return data.flatMap { String(data: $0, encoding: .utf8) } ?? "\"\""
        }
    }
}
