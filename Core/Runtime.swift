import SwiftUI
import WebKit

private final class WeakHandler: NSObject, WKScriptMessageHandler {
    weak var target: Runtime?
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame, let text = message.body as? String else { return }
        target?.record(text)
    }
}

@MainActor
final class Runtime: NSObject, ObservableObject, WKNavigationDelegate {
    let web: WKWebView
    @Published var loading = true
    @Published var problem: String?
    private var entry: URL?
    private var adapter = "visual"
    private var observer: ((String) -> Void)?
    private var lastAction = Date.distantPast

    override init() {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        let handler = WeakHandler()
        config.userContentController.add(handler, name: "observation")
        if let js = try? String(contentsOf: LabStore.resources.appendingPathComponent("Bridge.js"), encoding: .utf8) {
            config.userContentController.addUserScript(WKUserScript(source: js, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        }
        web = WKWebView(frame: .zero, configuration: config)
        super.init()
        handler.target = self
        web.navigationDelegate = self
        web.scrollView.contentInsetAdjustmentBehavior = .never
    }

    func open(_ lab: Experiment, store: LabStore, retry: Bool = false) {
        guard entry == nil || retry else { return }
        loading = true
        problem = nil
        adapter = lab.adapter
        do {
            let url = try store.entry(lab)
            entry = url
            observer = { [weak store] action in
                store?.edit(lab) { b in
                    b.actions.append(Date().ISO8601Format() + " " + action)
                    b.actions = Array(b.actions.suffix(80))
                }
            }
            if url.isFileURL {
                web.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
            } else { web.load(URLRequest(url: url)) }
            store.edit(lab) { $0.opened = Date() }
            observer?("打开 \(lab.name) · \(store.version(lab))")
        } catch { fail(error) }
    }

    func record(_ label: String) {
        guard Date().timeIntervalSince(lastAction) > 0.45 else { return }
        lastAction = Date()
        observer?(String(label.prefix(100)))
    }
    func state() async -> String? {
        guard !loading, problem == nil,
              let text = try? await web.callAsyncJavaScript("return window.labRead?.(kind)",
                                  arguments: ["kind": adapter], in: nil, in: .page) as? String,
              text.utf8.count <= 18000,
              let object = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any],
              let source = object["source"] as? String, ["DOM","CircuitJS1.exportCircuit","scene JSON","myPhysicsLab"].contains(source)
        else { return nil }
        return text
    }
    func snapshot() async throws -> Data {
        guard !loading, problem == nil, !web.bounds.isEmpty else { throw LabError("实验画面尚未就绪") }
        let config = WKSnapshotConfiguration()
        config.snapshotWidth = NSNumber(value: min(750, web.bounds.width))
        let image = try await web.takeSnapshot(configuration: config)
        guard let data = image.jpegData(compressionQuality: 0.77) else { throw LabError("无法取得截图") }
        return data
    }
    private func fail(_ error: Error) { loading = false; problem = error.localizedDescription }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { loading = false }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { fail(error) }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { fail(error) }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        fail(LabError("系统已释放网页，请重新载入实验。"))
    }
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url, let entry, action.targetFrame != nil else { decisionHandler(.cancel); return }
        if entry.isFileURL {
            decisionHandler(url.isFileURL && url.standardizedFileURL.path == entry.path ? .allow : .cancel)
        } else {
            decisionHandler(url.scheme == "https" && url.host == entry.host ? .allow : .cancel)
        }
    }
}

struct WebCanvas: UIViewRepresentable {
    let runtime: Runtime
    func makeUIView(context: Context) -> WKWebView { runtime.web }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}
