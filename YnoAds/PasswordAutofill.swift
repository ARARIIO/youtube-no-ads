import AuthenticationServices
import UIKit
import WebKit

enum GoogleSignInHost {
    static func matches(_ host: String?) -> Bool {
        guard let host = host?.lowercased() else {
            return false
        }
        return host == "accounts.google.com" || host.hasSuffix(".accounts.google.com")
    }
}

enum PasswordAutofill {
    static let messageName = "ynoadsPasswordFocus"

    static let focusSource = """
    (function(){
    var host = String(location.hostname || "").toLowerCase();
    if (host !== "accounts.google.com" && !host.endsWith(".accounts.google.com")) return;
    function arm(node) {
      if (!node || !node.addEventListener || node.dataset.ynoadsPassword === "1") return;
      var type = (node.getAttribute("type") || "").toLowerCase();
      var name = (node.getAttribute("name") || "").toLowerCase();
      var auto = (node.getAttribute("autocomplete") || "").toLowerCase();
      var login = type === "email" || type === "password" || name === "identifier" || auto === "username" || auto === "current-password";
      if (!login) return;
      node.dataset.ynoadsPassword = "1";
      node.addEventListener("focus", function() {
        window.webkit.messageHandlers.ynoadsPasswordFocus.postMessage("focus");
      });
    }
    function visit(root) {
      if (!root || !root.querySelectorAll) return;
      var inputs = root.querySelectorAll("input");
      for (var i = 0; i < inputs.length; i++) arm(inputs[i]);
      var all = root.querySelectorAll("*");
      for (var j = 0; j < all.length; j++) {
        if (all[j].shadowRoot) visit(all[j].shadowRoot);
      }
    }
    function scan() { visit(document); }
    scan();
    if (document.documentElement) {
      new MutationObserver(scan).observe(document.documentElement, { childList: true, subtree: true });
    }
    })();
    """

    static func fillSource(user: String, password: String) -> String {
        let userLiteral = jsLiteral(user)
        let passwordLiteral = jsLiteral(password)
        return """
        (function(){
        function setValue(input, value) {
          if (!input) return;
          var descriptor = Object.getOwnPropertyDescriptor(window.HTMLInputElement.prototype, "value");
          if (descriptor && descriptor.set) descriptor.set.call(input, value);
          else input.value = value;
          input.dispatchEvent(new Event("input", { bubbles: true }));
          input.dispatchEvent(new Event("change", { bubbles: true }));
        }
        var email = document.querySelector("input[type='email'], input[name='identifier'], input[autocomplete='username']");
        var secret = document.querySelector("input[type='password']");
        if (email) setValue(email, \(userLiteral));
        if (secret) setValue(secret, \(passwordLiteral));
        })();
        """
    }

    static func jsLiteral(_ value: String) -> String {
        let escaped = value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: "\\n")
            .replacingOccurrences(of: "\r", with: "\\r")
            .replacingOccurrences(of: "</", with: "<\\/")
        return "\"\(escaped)\""
    }
}

final class PasswordAutofillBridge: NSObject, WKScriptMessageHandler, ASAuthorizationControllerDelegate, ASAuthorizationControllerPresentationContextProviding {
    weak var webView: WKWebView?
    private var controller: ASAuthorizationController?
    private var isPresenting = false

    func userContentController(
        _ userContentController: WKUserContentController,
        didReceive message: WKScriptMessage
    ) {
        Task { @MainActor in
            offerSavedPasswords()
        }
    }

    @MainActor
    func offerSavedPasswords() {
        guard !isPresenting else {
            return
        }
        guard GoogleSignInHost.matches(webView?.url?.host) else {
            return
        }
        isPresenting = true
        let request = ASAuthorizationPasswordProvider().createRequest()
        let controller = ASAuthorizationController(authorizationRequests: [request])
        controller.delegate = self
        controller.presentationContextProvider = self
        self.controller = controller
        controller.performRequests()
    }

    func authorizationController(
        controller: ASAuthorizationController,
        didCompleteWithAuthorization authorization: ASAuthorization
    ) {
        guard let credential = authorization.credential as? ASPasswordCredential else {
            Task { @MainActor in
                finish()
            }
            return
        }
        let user = credential.user
        let password = credential.password
        let script = PasswordAutofill.fillSource(user: user, password: password)
        Task { @MainActor in
            await runOnPage(script)
            finish()
        }
    }

    func authorizationController(controller: ASAuthorizationController, didCompleteWithError error: Error) {
        Task { @MainActor in
            finish()
        }
    }

    func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
        if let window = webView?.window {
            return window
        }
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes[0]
        return ASPresentationAnchor(windowScene: scene)
    }

    @MainActor
    private func runOnPage(_ script: String) async {
        guard let webView else {
            return
        }
        do {
            try await webView.evaluateJavaScript(script)
        } catch {
            return
        }
    }

    @MainActor
    private func finish() {
        isPresenting = false
        controller = nil
    }
}
