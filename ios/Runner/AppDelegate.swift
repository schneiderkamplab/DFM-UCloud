import UserNotifications
import AppleTransport
import Flutter
import UIKit
import WebKit
import Security
import AuthenticationServices

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var appleChannel: FlutterMethodChannel?
  private let login = MobileLogin()
  func receiveEdgeCallback(_ url: URL) {
    login.receiveEdgeCallback(url)
  }

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    UNUserNotificationCenter.current().delegate = self as UNUserNotificationCenterDelegate
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "UCloudLogin") {
      let native = FlutterMethodChannel(name: "ucloud/apple", binaryMessenger: registrar.messenger())
      let transport = Transport { [weak native] id, event, value in
        let payload: Any? = (value as? Data).map { FlutterStandardTypedData(bytes: $0) } ?? value
        native?.invokeMethod(event, arguments: [id, payload ?? NSNull()])
      }
      native.setMethodCallHandler { call, result in
        transport.handle(call.method, call.arguments, reply: result)
      }
      self.appleChannel = native
      let channel = FlutterMethodChannel(name: "ucloud/login", binaryMessenger: registrar.messenger())
      channel.setMethodCallHandler(login.handle)
    }
  }
}

private final class MobileLogin: NSObject, ASWebAuthenticationPresentationContextProviding {
  private var edge: EdgeAttempt?

  func receiveEdgeCallback(_ url: URL) {
    guard edge?.accepts(url) == true else { return }
    finish(url.absoluteString)
  }

  private var browser: ASWebAuthenticationSession?
  private var embedded: LoginView?
  private var pending: FlutterResult?
  private weak var anchor: UIWindow?
  private var attempt = UUID()

  func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
    anchor ?? ASPresentationAnchor()
  }

  func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    if call.method == "notificationSettings" {
      let target: String
      if #available(iOS 15.4, *) {
        target = UIApplication.openNotificationSettingsURLString
      } else {
        target = UIApplication.openSettingsURLString
      }
      guard let url = URL(string: target) else { result(false); return }
      UIApplication.shared.open(url, options: [:]) { opened in result(opened) }
      return
    }
    if ["savePlatform", "loadPlatform", "forgetPlatform"].contains(call.method) {
      PlatformKeychain.handle(call, result)
      return
    }
    if call.method == "cancel" {
      let active = browser
      finish(nil)
      active?.cancel()
      result(nil)
      return
    }
    guard call.method == "start" || call.method == "browser" || call.method == "edge" else {
      result(FlutterMethodNotImplemented)
      return
    }
    guard pending == nil, let window = UIApplication.shared.connectedScenes
      .compactMap({ $0 as? UIWindowScene }).first(where: { $0.activationState == .foregroundActive })?.keyWindow,
      let host = window.rootViewController, host.presentedViewController == nil else {
      result(FlutterError(code: "busy", message: "Window unavailable", details: nil))
      return
    }
    anchor = window
    pending = result
    let id = UUID()
    attempt = id
    if call.method == "edge" {
      guard let request = call.arguments as? String, let flow = EdgeAttempt(request) else {
        finish(FlutterError(code: "invalid_request", message: "Invalid Edge request", details: nil))
        return
      }
      edge = flow
      UIApplication.shared.open(flow.launchURL, options: [:]) { [weak self] opened in
        guard !opened, self?.attempt == id else { return }
        self?.finish(FlutterError(code: "edge_unavailable", message: "Cannot open Edge", details: nil))
      }
      return
    }
    if call.method == "browser" {
      guard let text = call.arguments as? String, let url = URL(string: text),
        url.scheme == "https", url.host == "cloud.sdu.dk" else { finish(nil); return }
      let session = ASWebAuthenticationSession(url: url, callbackURLScheme: "dk.sdu.ucloudapp") {
        [weak self] url, _ in
        DispatchQueue.main.async {
          guard self?.attempt == id else { return }
          self?.finish(url?.absoluteString)
        }
      }
      session.presentationContextProvider = self
      browser = session
      if !session.start() { finish(nil) }
      return
    }
    let login = LoginView()
    login.done = { [weak self] value in
      guard self?.attempt == id else { return }
      self?.finish(value)
    }
    embedded = login
    let navigation = UINavigationController(rootViewController: login)
    navigation.modalPresentationStyle = .fullScreen
    host.present(navigation, animated: true)
  }

  private func finish(_ value: Any?) {
    guard let reply = pending else { return }
    pending = nil
    edge = nil
    browser = nil
    let controller = embedded
    embedded = nil
    controller?.close()
    if let nav = controller?.navigationController {
      nav.dismiss(animated: true) { reply(value) }
    } else { reply(value) }
  }
}

private final class LoginView: UIViewController, WKNavigationDelegate, WKUIDelegate, WKHTTPCookieStoreObserver {
  var done: ((Any?) -> Void)?
  private var web: WKWebView!
  private var profile: UUID?
  private static let key = "temporaryLoginProfiles"

  override func loadView() {
    let config = WKWebViewConfiguration()
    if #available(iOS 17.0, *) {
      let defaults = UserDefaults.standard
      for old in defaults.stringArray(forKey: Self.key) ?? [] {
        if let id = UUID(uuidString: old) { Self.remove(id) }
      }
      let id = UUID()
      profile = id
      var ids = defaults.stringArray(forKey: Self.key) ?? []
      ids.append(id.uuidString)
      defaults.set(ids, forKey: Self.key)
      config.websiteDataStore = WKWebsiteDataStore(forIdentifier: id)
    } else {
      config.websiteDataStore = .nonPersistent()
    }
    web = WKWebView(frame: .zero, configuration: config)
    web.navigationDelegate = self
    web.uiDelegate = self
    view = web
    title = "cloud.sdu.dk"
    navigationItem.leftBarButtonItem = UIBarButtonItem(barButtonSystemItem: .cancel, target: self, action: #selector(cancel))
    navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .rewind, target: self, action: #selector(back))
    navigationItem.rightBarButtonItem?.accessibilityLabel = "Back"
    config.websiteDataStore.httpCookieStore.add(self)
    web.load(URLRequest(url: URL(string: "https://cloud.sdu.dk/")!))
  }
  @available(iOS 17.0, *)
  private static func remove(_ id: UUID) {
    WKWebsiteDataStore.remove(forIdentifier: id) { error in
      guard error == nil else { return }
      let defaults = UserDefaults.standard
      let ids = (defaults.stringArray(forKey: key) ?? []).filter { $0 != id.uuidString }
      defaults.set(ids, forKey: key)
    }
  }
  @objc private func cancel() { done?(nil) }
  @objc private func back() { if web.canGoBack { web.goBack() } }
  func webView(_ view: WKWebView, decidePolicyFor action: WKNavigationAction,
               decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
    decisionHandler(action.request.url?.scheme == "https" ? .allow : .cancel)
  }
  func webView(_ view: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
               for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
    if action.targetFrame == nil && action.request.url?.scheme == "https" { view.load(action.request) }
    return nil
  }
  func webView(_ view: WKWebView, didCommit navigation: WKNavigation!) {
    title = view.url?.host
    cookiesDidChange(in: view.configuration.websiteDataStore.httpCookieStore)
  }
  func cookiesDidChange(in cookieStore: WKHTTPCookieStore) {
    cookieStore.getAllCookies { [weak self] cookies in
      guard let cookie = cookies.first(where: {
        $0.name == "refreshToken" && $0.isHTTPOnly && $0.isSecure &&
        ["cloud.sdu.dk",".cloud.sdu.dk"].contains($0.domain) && !$0.value.isEmpty
      }) else { return }
      self?.done?(cookie.value)
    }
  }
  func close() {
    done = nil
    guard let web = web else { return }
    let store = web.configuration.websiteDataStore
    store.httpCookieStore.remove(self)
    web.stopLoading()
    web.navigationDelegate = nil
    web.uiDelegate = nil
    self.web = nil
    view = nil
    if #available(iOS 17.0, *), let id = profile {
      store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast) {
        DispatchQueue.main.async { LoginView.remove(id) }
      }
    }
  }
}

private enum PlatformKeychain {
  static func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    let query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: "dk.sdu.ucloudApp.platform",
      kSecAttrAccount as String: "cloud.sdu.dk"
    ]
    let failure = FlutterError(code: "keychain", message: "Keychain unavailable", details: nil)
    switch call.method {
    case "loadPlatform":
      var lookup = query
      lookup[kSecReturnData as String] = true
      var raw: CFTypeRef?
      let status = SecItemCopyMatching(lookup as CFDictionary, &raw)
      if status == errSecItemNotFound { result(nil); return }
      guard status == errSecSuccess, let data = raw as? Data,
        let text = String(data: data, encoding: .utf8) else { result(failure); return }
      result(text)
    case "savePlatform":
      guard let text = call.arguments as? String else { result(failure); return }
      let values: [String: Any] = [
        kSecValueData as String: Data(text.utf8),
        kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
      ]
      var status = SecItemUpdate(query as CFDictionary, values as CFDictionary)
      if status == errSecItemNotFound {
        status = SecItemAdd(query.merging(values) { _, value in value } as CFDictionary, nil)
      }
      result(status == errSecSuccess ? nil : failure)
    default:
      let status = SecItemDelete(query as CFDictionary)
      result(status == errSecSuccess || status == errSecItemNotFound ? nil : failure)
    }
  }
}
