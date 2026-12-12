import SwiftUI
import WebKit

struct VerificationPage: UIViewRepresentable {
    let item: Challenge
    let done: (String) -> Void

    final class Bridge: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
        let done: (String) -> Void
        init(_ done: @escaping (String) -> Void) { self.done = done }
        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.frameInfo.isMainFrame, let result = message.body as? String else { return }
            done(result)
        }
        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            let url = action.request.url
            decisionHandler(url?.absoluteString == "about:blank" || url?.host == "yunjian.invalid" ? .allow : .cancel)
        }
    }
    func makeCoordinator() -> Bridge { Bridge(done) }
    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.userContentController.add(context.coordinator, name: "verify")
        let view = WKWebView(frame: .zero, configuration: config)
        view.navigationDelegate = context.coordinator
        let script = item.v4 ? "v4/gt4.js" : "static/js/gt.0.5.0.js"
        let html = """
        <!doctype html><meta name="viewport" content="width=device-width,initial-scale=1">
        <meta http-equiv="Content-Security-Policy" content="default-src https://*.geetest.com https://*.geevisit.com https://*.gsensebot.com 'unsafe-inline' data: blob:; object-src 'none'; base-uri 'none'; form-action 'none'">
        <style>body{height:100vh;margin:0;display:grid;place-items:center;font:16px system-ui}
        #box{width:100%;text-align:center}#tip{position:absolute;top:20px}</style>
        <div id="tip">正在加载验证…</div><div id="box"></div>
        <script>function fail(){document.querySelector('#tip').textContent='加载失败，请取消后重试'}</script>
        <script src="https://static.geetest.com/\(script)" onerror="fail()"></script>
        <script>
        try {
          let options=\(item.options);
          if(options.captchaId){options.rem=1;options.nextWidth=Math.min(360,innerWidth-24)+'px';options.nativeButton={width:'100%',height:'50px'}}
          \(item.v4 ? "initGeetest4" : "initGeetest")(options,function(c){
            c.appendTo('#box');
            c.onReady(()=>document.querySelector('#tip').textContent='');
            c.onError(fail);
            c.onSuccess(()=>window.webkit.messageHandlers.verify.postMessage(JSON.stringify(c.getValidate())));
          })
        } catch(e){fail()}
        </script>
        """
        view.loadHTMLString(html, baseURL: URL(string:"https://yunjian.invalid/"))
        return view
    }
    func updateUIView(_ view: WKWebView, context: Context) {}
    static func dismantleUIView(_ view: WKWebView, coordinator: Bridge) {
        view.stopLoading()
        view.configuration.userContentController.removeScriptMessageHandler(forName: "verify")
    }
}
