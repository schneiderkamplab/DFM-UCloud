import Cocoa

/// Open a short-lived .command document without Apple Events or changing
/// the user's default terminal. No identity file, key or token is included.
enum TerminalLauncher {
  private static let preference = "sshPreferITerm"
  static var iTerm: URL? {
    NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.googlecode.iterm2")
  }

  static var preferences: [String: Bool] {
    ["available": iTerm != nil, "preferITerm": UserDefaults.standard.bool(forKey: preference)]
  }

  static func script(_ command: String) -> String? {
    // Limit this bridge to the fixed SSH/tmux grammar emitted by SshTarget.
    let pattern = #"\Assh -a -x (?:-t )?-p [0-9]{1,5} (?:-l [A-Za-z0-9_][A-Za-z0-9_.-]* )?-- [A-Za-z0-9_:][A-Za-z0-9_:.-]*(?: tmux (?:-CC )?new-session -A -s [A-Za-z0-9_][A-Za-z0-9_-]{0,63})?\z"#
    guard command.range(of: pattern, options: .regularExpression) != nil else { return nil }
    return "#!/bin/sh\ncase \"$0\" in /*/UCloud-*.command) /bin/unlink \"$0\" ;; esac\nexec /usr/bin/\(command)\n"
  }

  static func open(_ args: [String: Any], completion: @escaping (String?) -> Void) {
    guard let prefer = args["iTerm"] as? Bool,
          let command = args["command"] as? String,
          let fallback = args["fallback"] as? String,
          fallback == command.replacingOccurrences(of: "tmux -CC ", with: "tmux "),
          let terminal = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Terminal")
    else { completion(nil); return }

    func launch(_ app: URL, integrated: Bool) {
      guard let text = script(integrated ? command : fallback) else { completion(nil); return }
      let files = FileManager.default
      let file = files.temporaryDirectory.appendingPathComponent("UCloud-\(UUID().uuidString).command")
      do {
        try Data(text.utf8).write(to: file, options: .withoutOverwriting)
        try files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: file.path)
      } catch {
        try? files.removeItem(at: file)
        completion(nil)
        return
      }
      NSWorkspace.shared.open([file], withApplicationAt: app, configuration: .init()) { running, error in
        DispatchQueue.main.async {
          guard running != nil && error == nil else {
            try? files.removeItem(at: file)
            if integrated { launch(terminal, integrated: false) } else { completion(nil) }
            return
          }
          // Also clean up if the user declines a system prompt.
          DispatchQueue.main.asyncAfter(deadline: .now() + 120) { try? files.removeItem(at: file) }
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
