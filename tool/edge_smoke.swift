import Foundation

// Run on macOS with swiftc ios/Runner/SceneDelegate.swift tool/edge_smoke.swift -o /tmp/edge-check
@main
struct EdgeSmoke {
  static func main() {
    let now = Date()
    let request = "https://cloud.sdu.dk/fixture/authorize?response_type=code&client_id=fixture&redirect_uri=dk.sdu.ucloudapp%3A%2Foauth2redirect&state=a_b-1&code_challenge=test&code_challenge_method=S256&scope=jobs+read"
    let flow = EdgeAttempt(request, now: now)!
    precondition(flow.launchURL.absoluteString == "microsoft-edge-" + request)
    for invalid in [
      request.replacingOccurrences(of: "cloud.sdu.dk", with: "cloud.sdu.dk.invalid"),
      request.replacingOccurrences(of: "https:", with: "http:"),
      request.replacingOccurrences(of: "S256", with: "plain"),
      request + "&state=another", request + "&code_verifier=secret"
    ] { precondition(EdgeAttempt(invalid) == nil) }
    let base = "dk.sdu.ucloudapp:/oauth2redirect?"
    let ok = URL(string: base + "state=a_b-1&code=ok")!
    precondition(flow.accepts(ok))
    precondition(flow.accepts(URL(string: base + "state=a_b-1&error=access_denied")!))
    precondition(!flow.accepts(ok, now: now.addingTimeInterval(301)))
    for value in [
      base + "code=missing", base + "state=wrong&code=no",
      base + "state=a_b-1&code=", ok.absoluteString + "&state=a_b-1",
      ok.absoluteString + "&code=second", ok.absoluteString + "&error=denied",
      ok.absoluteString + "#fragment", "dk.sdu.ucloudapp://other/oauth2redirect?state=a_b-1&code=x"
    ] { precondition(!flow.accepts(URL(string: value)!)) }
    print("Edge request and callback checks passed")
  }
}
