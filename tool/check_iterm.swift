import Foundation

// Compile together with macos/Runner/TerminalLauncher.swift. No apps are launched.
@main
enum CheckITerm {
  static func main() throws {
    var args: [String: Any] = ["host": "gateway.example", "user": "fixture", "port": 2201]
    let plain = "ssh://fixture@gateway.example:2201"
    precondition(TerminalLauncher.destination(args, iTerm: true)?.absoluteString == plain)
    args["tmuxSession"] = "work-42"
    precondition(TerminalLauncher.destination(args, iTerm: false)?.absoluteString == plain)
    let target = TerminalLauncher.destination(args, iTerm: true)!
    let components = URLComponents(url: target, resolvingAgainstBaseURL: false)!
    precondition(components.scheme == "iterm2" && components.path == "/command")
    precondition(components.host == nil && components.queryItems == [
      URLQueryItem(name: "c", value: "/usr/bin/ssh -a -x -t -p 2201 -l fixture -- gateway.example tmux -CC new-session -A -s work-42")
    ])
    for (field, invalid) in ["host": ["host;false", "-V", "::1&x", "$(id)"],
                             "user": ["-o", "a b", "a\nb"],
                             "tmuxSession": ["bad;false", "-x", "bad&d=/", "a\n", String(repeating: "a", count: 65)]] {
      for value in invalid {
        var changed = args
        changed[field] = value
        precondition(TerminalLauncher.destination(changed, iTerm: true) == nil)
      }
    }
    args["user"] = nil
    args["host"] = "::1"
    let ipv6 = TerminalLauncher.destination(args, iTerm: true)!
    precondition(ipv6.absoluteString.removingPercentEncoding!.contains("2201 -- ::1 tmux -CC"))
    print("iTerm2 URL checks passed")
  }
}
