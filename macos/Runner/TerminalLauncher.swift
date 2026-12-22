import Cocoa

/// Use application URLs without scripting other apps or changing their defaults.
enum TerminalLauncher {
  private static let preference = "sshPreferITerm"
  static var iTerm: URL? {
    NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.googlecode.iterm2")
  }

  static var preferences: [String: Bool] {
    ["available": iTerm != nil, "preferITerm": UserDefaults.standard.bool(forKey: preference)]
  }

  static func address(_ args: [String: Any]) -> URL? {
    guard let host = args["host"] as? String, host.count <= 253,
          let port = args["port"] as? Int, (1...65535).contains(port) else { return nil }
    var parts = URLComponents()
    parts.scheme = "ssh"
    parts.port = port
    if let value = args["user"] {
      guard let user = value as? String else { return nil }
      guard user.range(of: #"\A[A-Za-z0-9_][A-Za-z0-9_.-]{0,127}\z"#, options: .regularExpression) != nil else { return nil }
      parts.user = user
    }
    if host.contains(":") {
      var ip = in6_addr()
      guard !host.utf8.contains(0), inet_pton(AF_INET6, host, &ip) == 1 else { return nil }
      parts.host = "[\(host)]"
    } else {
      guard host.range(of: #"\A[A-Za-z0-9_][A-Za-z0-9_.-]*\z"#, options: .regularExpression) != nil else { return nil }
      parts.host = host
    }
    return parts.url
  }

  // iTerm2 places new tmux tabs in the attaching window. Its command URL
  // lets the user create that window and run SSH + control mode in one step.
  static func destination(_ args: [String: Any], iTerm: Bool) -> URL? {
    guard let ssh = address(args) else { return nil }
    guard iTerm, let value = args["tmuxSession"] else { return ssh }
    guard let session = value as? String,
          session.range(of: #"\A[A-Za-z0-9_][A-Za-z0-9_-]{0,63}\z"#, options: .regularExpression) != nil,
          let host = args["host"] as? String, let port = ssh.port else { return nil }

    // Only use values checked above. Never accept arbitrary command text.
    var words = ["/usr/bin/ssh", "-a", "-x", "-t", "-p", String(port)]
    if let user = ssh.user { words += ["-l", user] }
    words += ["--", host, "tmux", "-CC", "new-session", "-A", "-s", session]
    var components = URLComponents()
    components.scheme = "iterm2"
    components.path = "/command"
    components.queryItems = [URLQueryItem(name: "c", value: words.joined(separator: " "))]
    return components.url
  }

  static func open(_ args: [String: Any], completion: @escaping (String?) -> Void) {
    guard let prefer = args["iTerm"] as? Bool,
          let terminal = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Terminal")
    else { completion(nil); return }

    func launch(_ app: URL, integrated: Bool) {
      guard let url = destination(args, iTerm: integrated) else { completion(nil); return }
      NSWorkspace.shared.open([url], withApplicationAt: app, configuration: .init()) { running, error in
        DispatchQueue.main.async {
          guard running != nil && error == nil else {
            if integrated { launch(terminal, integrated: false) } else { completion(nil) }
            return
          }
          UserDefaults.standard.set(prefer, forKey: preference)
          completion(integrated ? "iTerm2" : "Terminal")
        }
      }
    }
    if prefer, let app = iTerm {
      launch(app, integrated: true)
    } else {
      launch(terminal, integrated: false)
    }
  }
}
