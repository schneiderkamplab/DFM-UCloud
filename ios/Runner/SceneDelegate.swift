import Foundation

// Keep the verifier in Dart. Only the original authorization request goes to Edge.
struct EdgeAttempt {
  static let redirect = "dk.sdu.ucloudapp:/oauth2redirect"
  let launchURL: URL
  private let state: String
  private let deadline: Date

  init?(_ request: String, now: Date = Date()) {
    guard var parts = URLComponents(string: request),
      parts.scheme == "https", parts.host == "cloud.sdu.dk",
      parts.user == nil, parts.password == nil, (parts.port ?? 443) == 443,
      parts.fragment == nil, !parts.path.isEmpty,
      Self.single("redirect_uri", in: parts) == Self.redirect,
      Self.single("response_type", in: parts) == "code",
      Self.single("code_challenge_method", in: parts) == "S256",
      Self.single("code_challenge", in: parts) != nil,
      Self.single("client_id", in: parts) != nil,
      !((parts.queryItems ?? []).contains { $0.name == "code_verifier" }),
      let state = Self.single("state", in: parts) else { return nil }
    parts.scheme = "microsoft-edge-https"
    guard let url = parts.url else { return nil }
    launchURL = url
    self.state = state
    deadline = now.addingTimeInterval(300)
  }

  private static func single(_ name: String, in parts: URLComponents) -> String? {
    let matches = parts.queryItems?.filter { $0.name == name } ?? []
    guard matches.count == 1, let value = matches.first?.value, !value.isEmpty else { return nil }
    return value
  }

  func accepts(_ url: URL, now: Date = Date()) -> Bool {
    guard now < deadline, url.absoluteString.hasPrefix(Self.redirect + "?"),
      let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
      parts.fragment == nil, Self.single("state", in: parts) == state else { return false }
    let results = (parts.queryItems ?? []).filter { $0.name == "code" || $0.name == "error" }
    return results.count == 1 && results.first?.value?.isEmpty == false
  }
}

#if canImport(UIKit)
import Flutter
import UIKit

class SceneDelegate: FlutterSceneDelegate {
  override func scene(_ scene: UIScene, openURLContexts contexts: Set<UIOpenURLContext>) {
    let other = contexts.filter { context in
      guard context.url.scheme?.lowercased() == "dk.sdu.ucloudapp" else { return true }
      (UIApplication.shared.delegate as? AppDelegate)?.receiveEdgeCallback(context.url)
      return false
    }
    if !other.isEmpty { super.scene(scene, openURLContexts: other) }
  }
}
#endif
