import AppleTransport
import Cocoa
import FlutterMacOS
import WebKit
import Security

class MainFlutterWindow: NSWindow {
  private var appleChannel: FlutterMethodChannel?
  private var login: CloudLogin?
  private var channel: FlutterMethodChannel?
  private var terminal: FlutterMethodChannel?
  override func awakeFromNib() {
    // Initialize WebKit on the main run loop before requesting asynchronous deletion.
    DispatchQueue.main.async {
      _ = WKWebsiteDataStore.default()
      CloudLogin.cleanAbandonedProfiles()
    }
    let controller = FlutterViewController()
    contentViewController = controller
    setContentSize(NSSize(width: 1080, height: 740))
    contentMinSize = NSSize(width: 420, height: 500)
    center()
    RegisterGeneratedPlugins(registry: controller)
    let native = FlutterMethodChannel(name: "ucloud/apple", binaryMessenger: controller.engine.binaryMessenger)
    let transport = Transport { [weak native] id, event, value in
      let payload: Any? = (value as? Data).map { FlutterStandardTypedData(bytes: $0) } ?? value
      native?.invokeMethod(event, arguments: [id, payload ?? NSNull()])
    }
    native.setMethodCallHandler { call, result in
      if call.method == "chooseKey" {
        let picker = NSOpenPanel()
        picker.message = "Select an unencrypted OpenSSH RSA-4096, OpenSSH Ed25519 or ECDSA PEM private key."
        picker.showsHiddenFiles = true
        picker.allowsMultipleSelection = false
        picker.begin { response in
          guard response == .OK, let url = picker.url else { result(nil); return }
          guard (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true,
                let file = try? FileHandle(forReadingFrom: url) else { result(""); return }
          defer { try? file.close() }
          guard let bytes = try? file.read(upToCount: 16385), bytes.count <= 16384,
                let text = String(data: bytes, encoding: .utf8) else { result(""); return }
          result(text)
        }
        return
      }
      transport.handle(call.method, call.arguments, reply: result)
    }
    self.appleChannel = native
    terminal = FlutterMethodChannel(name: "ucloud/terminal", binaryMessenger: controller.engine.binaryMessenger)
    terminal?.setMethodCallHandler { call, reply in
      switch call.method {
      case "preferences": reply(TerminalLauncher.preferences)
      case "open":
        guard let args = call.arguments as? [String: Any] else { reply(nil); return }
        TerminalLauncher.open(args) { reply($0) }
      default: reply(FlutterMethodNotImplemented)
      }
    }
    channel = FlutterMethodChannel(name: "ucloud/login", binaryMessenger: controller.engine.binaryMessenger)
    channel?.setMethodCallHandler { [weak self] call, reply in
      guard let self else { reply(nil); return }
      if ["restore", "remember", "forget", "restoreSharing", "rememberSharing", "forgetSharing", "loadPlatform", "savePlatform", "forgetPlatform"].contains(call.method) {
        SessionKeychain.handle(call, reply)
        return
      }
      if call.method == "jobWeb" {
        guard let value = call.arguments as? String, let url = URL(string: value),
              url.scheme == "https", url.host != nil, url.user == nil, url.password == nil else {
          reply(FlutterError(code: "invalid", message: "Invalid interface", details: nil))
          return
        }
        _ = JobBrowser(url: url)
        reply(nil)
        return
      }
      if call.method == "raise" { self.login?.raise(); reply(nil); return }
      if call.method == "cancel" { self.login?.panel.close(); reply(nil); return }
      guard call.method == "start", self.login == nil else {
        reply(FlutterMethodNotImplemented)
        return
      }
      let login = CloudLogin { [weak self] result in
        self?.login = nil
        reply(result)
      }
      self.login = login
      login.start()
    }
    super.awakeFromNib()
  }
}

// A fresh website data store for each interactive login. No JavaScript injection.
private final class CloudLogin: NSObject, NSWindowDelegate, WKNavigationDelegate, WKHTTPCookieStoreObserver, WKUIDelegate {
  let panel = NSWindow(contentRect: NSRect(x: 0,y: 0,width: 820,height: 710),
    styleMask: [.titled,.closable,.resizable], backing: .buffered, defer: false)
  // Only remove profiles created by this login flow. Never reuse an interrupted SSO session.
  private static let key = "temporaryLoginProfiles"
  private static var pending: [String] {
    get { UserDefaults.standard.stringArray(forKey: key) ?? [] }
    set { UserDefaults.standard.set(newValue, forKey: key) }
  }
  static func cleanAbandonedProfiles() {
    for name in pending {
      if let id = UUID(uuidString: name) { remove(id) }
    }
  }
  private static func remove(_ id: UUID) {
    if #available(macOS 14.0, *) {
      WKWebsiteDataStore.remove(forIdentifier: id) { error in
        if error == nil { pending.removeAll { $0 == id.uuidString } }
      }
    }
  }
  private let store: WKWebsiteDataStore = {
    if #available(macOS 14.0, *) {
      let id = UUID()
      CloudLogin.pending.append(id.uuidString)
      return WKWebsiteDataStore(forIdentifier: id)
    }
    return WKWebsiteDataStore.nonPersistent()
  }()
  func raise() {
    NSApp.activate(ignoringOtherApps: true)
    panel.makeKeyAndOrderFront(nil)
  }
  var reply: FlutterResult?
  init(_ reply: @escaping FlutterResult) { self.reply = reply; super.init() }
  func start() {
    let config = WKWebViewConfiguration()
    config.websiteDataStore = store
    let web = WKWebView(frame: panel.contentView!.bounds, configuration: config)
    web.navigationDelegate = self
    web.uiDelegate = self
    panel.isReleasedWhenClosed = false
    panel.delegate = self
    panel.title = "Sign in • cloud.sdu.dk"
    panel.contentView = web
    panel.center()
    panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
    raise()
    store.httpCookieStore.add(self)
    web.load(URLRequest(url: URL(string: "https://cloud.sdu.dk/")!))
  }
  func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
               for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
    if navigationAction.targetFrame == nil { webView.load(navigationAction.request) }
    return nil
  }
  func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
    panel.title = webView.url?.host ?? "Sign in"
    cookiesDidChange(in: store.httpCookieStore)
  }
  func cookiesDidChange(in cookieStore: WKHTTPCookieStore) {
    cookieStore.getAllCookies { [weak self] cookies in
      guard let self, let cookie = cookies.first(where: {
        $0.name == "refreshToken" && $0.isHTTPOnly && $0.isSecure &&
        ["cloud.sdu.dk",".cloud.sdu.dk"].contains($0.domain) && !$0.value.isEmpty
      }) else { return }
      self.finish(cookie.value)
    }
  }
  func windowWillClose(_ notification: Notification) { finish(nil) }
  func finish(_ value: String?) {
    guard let callback = reply else { return }
    reply = nil
    store.httpCookieStore.remove(self)
    panel.delegate = nil
    (panel.contentView as? WKWebView)?.stopLoading()
    panel.contentView = nil
    if value != nil { panel.close() }
    if #available(macOS 14.0, *), let id = store.identifier {
      store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast) {
        DispatchQueue.main.async { CloudLogin.remove(id) }
      }
    }
    callback(value)
  }
}


// Only the opt-in flag and pending profile IDs belong in preferences.
private enum SessionKeychain {
  static func handle(_ call: FlutterMethodCall, _ reply: FlutterResult) {
    let platform = call.method.hasSuffix("Platform")
    let sharing = call.method.hasSuffix("Sharing")
    let args = call.arguments as? [String: Any]
    let account = args?["account"] as? String ?? ""
    if sharing && account.isEmpty {
      reply(FlutterError(code: "invalid", message: "Missing account", details: nil))
      return
    }
    let flag = platform ? "restoreUCloudPlatform" : sharing ? "restoreMCP." + account : "restoreUCloudSession"
    let query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: platform ? "dk.sdu.ucloudApp.platform" : sharing ? "dk.sdu.ucloudApp.sharing" : "dk.sdu.ucloudApp.session",
      kSecAttrAccount as String: sharing ? account : "cloud.sdu.dk"
    ]
    let defaults = UserDefaults.standard
    var status: OSStatus
    switch call.method {
    case "restore", "restoreSharing", "loadPlatform":
      guard defaults.bool(forKey: flag) else { reply(nil); return }
      var lookup = query
      lookup[kSecReturnData as String] = true
      lookup[kSecMatchLimit as String] = kSecMatchLimitOne
      var result: CFTypeRef?
      status = SecItemCopyMatching(lookup as CFDictionary, &result)
      if status == errSecItemNotFound {
        defaults.removeObject(forKey: flag)
        reply(nil)
        return
      }
      if status == errSecSuccess, let bytes = result as? Data,
         let token = String(data: bytes, encoding: .utf8), !token.isEmpty {
        reply(token)
        return
      }
    case "remember", "rememberSharing", "savePlatform":
      guard let token = (sharing ? args?["value"] : call.arguments) as? String, !token.isEmpty else {
        reply(FlutterError(code: "invalid", message: "Invalid session", details: nil))
        return
      }
      let change = [kSecValueData as String: Data(token.utf8)]
      status = SecItemUpdate(query as CFDictionary, change as CFDictionary)
      if status == errSecItemNotFound {
        var item = query
        item[kSecValueData as String] = Data(token.utf8)
        status = SecItemAdd(item as CFDictionary, nil)
      }
      if status == errSecSuccess {
        defaults.set(true, forKey: flag)
        reply(nil)
        return
      }
    default:
      status = SecItemDelete(query as CFDictionary)
      if status == errSecSuccess || status == errSecItemNotFound {
        defaults.removeObject(forKey: flag)
        reply(nil)
        return
      }
    }
    reply(FlutterError(code: "keychain", message: "Keychain operation failed", details: Int(status)))
  }
}

// Job interfaces never participate in the sign-in cookie observer.
private final class JobBrowser: NSWindow, NSWindowDelegate, WKNavigationDelegate {
  private static var windows: [JobBrowser] = []

  func windowWillClose(_ notification: Notification) {
    Self.windows.removeAll { $0 === self }
  }

  init(url: URL) {
    super.init(contentRect: NSRect(x: 0, y: 0, width: 1080, height: 740),
               styleMask: [.titled, .closable, .miniaturizable, .resizable],
               backing: .buffered, defer: false)
    let configuration = WKWebViewConfiguration()
    configuration.websiteDataStore = .nonPersistent()
    let web = WKWebView(frame: .zero, configuration: configuration)
    web.navigationDelegate = self
    isReleasedWhenClosed = false
    delegate = self
    Self.windows.append(self)
    contentView = web
    title = url.host ?? "UCloud"
    center()
    makeKeyAndOrderFront(nil)
    web.load(URLRequest(url: url))
  }

  func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
               decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
    guard let url = action.request.url, url.scheme == "https", url.user == nil,
          url.password == nil, url.host != nil else { decisionHandler(.cancel); return }
    if action.targetFrame == nil {
      decisionHandler(.cancel)
      webView.load(action.request)
      return
    }
    decisionHandler(.allow)
  }

  func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
    title = webView.url?.host ?? "UCloud"
  }
}
