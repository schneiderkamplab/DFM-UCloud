import CommonCrypto
import CryptoKit
import NIOSSH
import Foundation

private let applicationChannels: Set<String> = [
    "wss://cloud.sdu.dk/api/hpc/apps/ucx/connect",
    "wss://cloud.sdu.dk/api/hpc/apps/ucx/connectJob"
]

// URLSession exposes the HTTP upgrade request on Darwin.
func matchesUpgrade(_ actual: URL?, expected: URL) -> Bool {
    guard let actual, var parts = URLComponents(url: expected, resolvingAgainstBaseURL: false),
          parts.scheme == "wss" || parts.scheme == "ws" else { return false }
    if expected == actual { return true }
    parts.scheme = parts.scheme == "wss" ? "https" : "http"
    return parts.url == actual
}

private final class NoRedirect: NSObject, URLSessionWebSocketDelegate, @unchecked Sendable {
    var opened: ((URLSessionWebSocketTask) -> Void)?
    var completed: ((URLSessionWebSocketTask) -> Void)?
    func urlSession(_ session: URLSession, webSocketTask: URLSessionWebSocketTask,
                    didOpenWithProtocol protocol: String?) { opened?(webSocketTask) }
    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let ws = task as? URLSessionWebSocketTask { completed?(ws) }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

/// One instance per Flutter engine. Entry points and events run on the main queue.
public final class Transport {
    private let send: (Int, String, Any?) -> Void
    private var receivers = [Int: KeyReceiver]()
    private var sessions = [Int: SSH]()
    private var inference = [Int: Task<Void,Never>]()
    private var tasks = [Int: URLSessionTask]()
    private var pings = [Int: Timer]()
    private var pending = [Int: (URL, String)]()
    private var awaitingPong = Set<Int>()
    private let session: URLSession

    public init(send: @escaping (Int, String, Any?) -> Void) {
        self.send = send
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = 25
        let delegate = NoRedirect()
        session = URLSession(configuration: config, delegate: delegate, delegateQueue: .main)
        delegate.opened = { [weak self] ws in self?.opened(ws) }
        delegate.completed = { [weak self] ws in
            if let id = self?.tasks.first(where: { $0.value === ws })?.key { self?.finish(id) }
        }
    }

    deinit {
        for ssh in sessions.values { ssh.close() }
        for timer in pings.values { timer.invalidate() }
        session.invalidateAndCancel()
    }

    private var interactive = Set<Int>()

    private func close(_ id: Int) {
        interactive.remove(id)
        inference.removeValue(forKey: id)?.cancel()
        receivers[id] = nil
        sessions.removeValue(forKey: id)?.close()
        pending[id] = nil
        awaitingPong.remove(id)
        pings.removeValue(forKey: id)?.invalidate()
        tasks.removeValue(forKey: id)?.cancel()
    }

    private func finish(_ id: Int) {
        guard tasks[id] != nil else { return }
        close(id)
        send(id, "end", nil)
    }

    public func handle(_ method: String, _ arguments: Any?, reply: @escaping (Any?) -> Void) {
        guard let args = arguments as? [String: Any], let id = args["id"] as? Int else { reply(nil); return }
        let cols = args["cols"] as? Int ?? 0
        let rows = args["rows"] as? Int ?? 0
        let sizeOK = (1...1000).contains(cols) && (1...500).contains(rows)
        switch method {
        case "sealScan", "openScan":
            guard let encoded = args["key"] as? String, let key = Data(base64Encoded: encoded),
                  key.count == 32, let payload = args["data"] as? String else { reply(nil); return }
            DispatchQueue.global(qos: .utility).async {
                let output = Data(base64Encoded: payload).flatMap { bytes -> String? in
                    let secret = SymmetricKey(data: key)
                    if method == "openScan" {
                        guard let box = try? AES.GCM.SealedBox(combined: bytes) else { return nil }
                        return (try? AES.GCM.open(box, using: secret))?.base64EncodedString()
                    }
                    return (try? AES.GCM.seal(bytes, using: secret))?.combined?.base64EncodedString()
                }
                DispatchQueue.main.async { reply(output) }
            }
            return
        case "freeSpace":
            let attrs = try? FileManager.default.attributesOfFileSystem(forPath: NSHomeDirectory())
            reply(attrs?[.systemFreeSize])
            return
        case "appleModels": reply(AppleModels.available()); return
        case "appleChat":
            inference[id] = Task { @MainActor [weak self] in
                let result = try? await AppleModels.generate(args)
                self?.inference[id] = nil
                reply(Task.isCancelled ? nil : result)
            }
            return
        case "gguf":
            guard let text = args["url"] as? String, let url = URL(string:text),
                  url.scheme == "https", url.host == "huggingface.co", url.user == nil, url.password == nil,
                  url.path.contains("/resolve/"), url.pathExtension.lowercased() == "gguf",
                  let transfer = ModelTransfer(args: args, progress: { [weak self] value in
                      self?.send(id, "progress", value)
                  }, finish: { [weak self] ok in
                      self?.tasks[id] = nil
                      reply(ok)
                  }) else { reply(false); return }
            let task = transfer.task(url)
            tasks[id] = task
            task.resume()
            return
        case "importEd25519":
            guard let text = args["seed"] as? String, let bytes = Data(base64Encoded: text),
                  let key = try? Curve25519.Signing.PrivateKey(rawRepresentation: bytes) else {
                reply(nil); return
            }
            reply(key.publicKey.rawRepresentation.base64EncodedString()); return
        #if os(macOS)
        case "unlockOpenSSH":
            guard let pem = args["pem"] as? String, let password = args["password"] as? String
            else { reply(nil); return }
            DispatchQueue.global(qos: .userInitiated).async {
                let output = try? SystemOpenSSH.unlock(pem, password: password)
                DispatchQueue.main.async { reply(output) }
            }
            return
        #endif
        case "decryptIdentity":
            DispatchQueue.global(qos: .userInitiated).async {
                let output = try? KeyImport.decrypt(args)
                DispatchQueue.main.async { reply(output) }
            }
            return
        case "backupKey", "restoreKey":
            guard let input = args["input"] as? String, let passphrase = args["passphrase"] as? String
            else { reply(nil); return }
            DispatchQueue.global(qos: .userInitiated).async {
                let output = try? KeyBackup.process(input, passphrase: passphrase, decrypt: method == "restoreKey")
                DispatchQueue.main.async { reply(output) }
            }
            return
        case "generateKey": reply(P256.Signing.PrivateKey().pemRepresentation); return
        case "publicKey":
            guard let pem = args["pem"] as? String, pem.utf8.count <= 16384,
                  let key = try? identity(pem) else { reply(nil); return }
            reply(key.publicLine); return
        case "pairKey":
            let receiver = KeyReceiver()
            receivers[id] = receiver
            reply(receiver.pairing); return
        case "sealKey":
            guard let pem = args["pem"] as? String, let pairing = args["pair"] as? String
            else { reply(nil); return }
            reply(try? KeyReceiver.seal(pem, for: pairing)); return
        case "openKey":
            let receiver = receivers.removeValue(forKey: id)
            guard let box = args["box"] as? String else { reply(nil); return }
            reply(try? receiver?.open(box)); return
        case "close": close(id)
        case "verify": sessions[id]?.confirm(args["ok"] as? Bool == true)
        case "write":
            if let text = args["text"] as? String { sessions[id]?.write(Data(text.utf8)) }
        case "resize":
            if sizeOK { sessions[id]?.resize(cols: cols, rows: rows) }
        case "ssh":
            guard sizeOK, let host = args["host"] as? String, let port = args["port"] as? Int,
                  (1...65535).contains(port), let user = args["user"] as? String,
                  let command = args["command"] as? String, sessions[id] == nil else { reply(nil); return }
            do {
                let ssh = try SSH(user: user, pem: args["pem"] as? String, password: args["password"] as? String,
                                  command: command, cols: cols, rows: rows) { [weak self] event, value in
                    DispatchQueue.main.async {
                        guard let self, self.sessions[id] != nil else { return }
                        if event == "end" { self.sessions[id] = nil }
                        self.send(id, event, value)
                    }
                }
                sessions[id] = ssh
                ssh.start(host: host, port: port)
            } catch { reply("key"); return }
        case "desktopResponse":
            guard let a = args["key"] as? String, let key = Data(base64Encoded: a), key.count == 8,
                  let b = args["challenge"] as? String, let input = Data(base64Encoded: b), input.count == 16 else { reply(nil); return }
            // RFB 3.8 section 7.2.2, only for legacy provider VNC authentication over WSS.
            var result = [UInt8](repeating: 0, count: 16)
            var written = 0
            let status = key.withUnsafeBytes { k in
                input.withUnsafeBytes { bytes in
                    CCCrypt(CCOperation(kCCEncrypt), CCAlgorithm(kCCAlgorithmDES), CCOptions(kCCOptionECBMode),
                            k.baseAddress, 8, nil, bytes.baseAddress, 16, &result, 16, &written)
                }
            }
            guard status == kCCSuccess, written == 16 else { reply(nil); return }
            reply(Data(result).base64EncodedString())
            return
        case "interactive":
            guard let text = args["url"] as? String, let url = URL(string: text),
                  url.scheme == "wss", url.host != nil, url.user == nil, url.password == nil,
                  tasks[id] == nil else { reply(nil); return }
            interactive.insert(id)
            startFeed(id, url, "")
        case "interactiveFrame":
            guard interactive.contains(id), pending[id] == nil,
                  let ws = tasks[id] as? URLSessionWebSocketTask else { reply(nil); return }
            if let text = args["text"] as? String {
                transmit(text, id, ws)
            } else if let frame = args["frame"] as? String, let data = Data(base64Encoded: frame) {
                ws.send(.data(data)) { [weak self] error in
                    if error != nil { DispatchQueue.main.async { self?.finish(id) } }
                }
            } else { reply(nil); return }
        case "playground":
            guard let text = args["url"] as? String, let url = URL(string: text),
                  url.scheme == "wss", url.host != nil, url.user == nil, url.password == nil,
                  (url.path.hasSuffix("/inference/playground") || applicationChannels.contains(text)), tasks[id] == nil,
                  let message = args["text"] as? String else { reply(nil); return }
            startFeed(id, url, message)
        case "playgroundFrame":
            guard let ws = tasks[id] as? URLSessionWebSocketTask,
                  (ws.originalRequest?.url?.path.hasSuffix("/inference/playground") == true || applicationChannels.contains(ws.originalRequest?.url?.absoluteString ?? "")),
                  pending[id] == nil, let encoded = args["frame"] as? String,
                  let data = Data(base64Encoded: encoded) else { reply(nil); return }
            ws.send(.data(data)) { [weak self] error in
                if error != nil { DispatchQueue.main.async { self?.finish(id) } }
            }
        case "ready":
            guard let ws = tasks[id] as? URLSessionWebSocketTask,
                  ws.originalRequest?.url?.path == "/api/tasks", pending[id] == nil else { reply(nil); return }
            transmit("READY", id, ws)
        case "http", "follow", "model", "upload", "download", "downloadFile":
            guard let text = args["url"] as? String, let url = URL(string: text),
                  url.user == nil, url.password == nil, tasks[id] == nil else { reply(nil); return }
            if method == "downloadFile" {
                guard url.scheme == "https", url.host != nil, args["body"] == nil,
                      args["headers"] == nil, args["ticket"] == nil else { reply(nil); return }
                let task = session.downloadTask(with: url) { [weak self] file, response, error in
                    guard self?.tasks.removeValue(forKey: id) != nil, error == nil, let file,
                          let http = response as? HTTPURLResponse, http.url == url,
                          http.statusCode == 200 else { reply(nil); return }
                    let destination = FileManager.default.temporaryDirectory
                        .appendingPathComponent("ucloud-" + UUID().uuidString)
                    do {
                        try FileManager.default.moveItem(at: file, to: destination)
                        reply(destination.path)
                    } catch { reply(nil) }
                }
                tasks[id] = task
                task.resume()
                return
            }
            if method == "download" {
                guard url.scheme == "https", url.host != nil, args["body"] == nil, args["headers"] == nil,
                      let limit = args["limit"] as? Int, (1...8388608).contains(limit) else { reply(nil); return }
                var request = URLRequest(url: url)
                if let ticket = args["ticket"] as? String {
                    guard url.path.hasSuffix("/inference/playground/images"),
                          ticket.rangeOfCharacter(from: .newlines) == nil else { reply(nil); return }
                    request.setValue("Bearer \(ticket)", forHTTPHeaderField: "Authorization")
                }
                let task = session.downloadTask(with: request) { [weak self] file, response, error in
                    guard self?.tasks.removeValue(forKey: id) != nil, error == nil, let file,
                          let http = response as? HTTPURLResponse, http.url == url, http.statusCode == 200,
                          let size = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= limit,
                          let bytes = try? Data(contentsOf: file) else { reply(nil); return }
                    reply([200, bytes.base64EncodedString()])
                }
                tasks[id] = task
                task.resume()
                return
            } else if method == "upload" {
                guard url.scheme == "https", url.host != nil, args["body"] == nil,
                      let headers = args["headers"] as? [String:String],
                      Set(headers.keys) == Set(["Chunked-Upload-Token", "Chunked-Upload-Offset", "Chunked-Upload-Total-Size", "UCloud-Username"]),
                      let chunk = args["chunk"] as? String, chunk.count <= 1400000
                else { reply(nil); return }
            } else if method == "model", url.scheme == "https", url.host == "huggingface.co",
               url.path.hasPrefix("/api/models/"), url.query == "blobs=true",
               args["body"] as? String == nil, (args["headers"] as? [String:String])?.isEmpty == true {
                // Public GGUF metadata only.
            } else if method == "model" {
                // Model credentials are independent of UCloud authentication.
                guard let host = url.host, !host.isEmpty, url.query == nil, url.fragment == nil,
                      url.scheme == "https" || (url.scheme == "http" && ["127.0.0.1", "localhost", "::1"].contains(host)),
                      url.path.hasSuffix("/chat/completions") || url.path.hasSuffix("/models"),
                      let headers = args["headers"] as? [String:String],
                      headers.keys.allSatisfy({ ["Content-Type", "Authorization"].contains($0) })
                else { reply(nil); return }
            } else {
                guard url.scheme == (method == "http" ? "https" : "wss"),
                      (url.host == "cloud.sdu.dk" || (method == "http" && text == "https://status.cloud.sdu.dk/" &&
                       args["body"] as? String == nil && (args["headers"] as? [String:String])?.isEmpty == true)),
                      (url.port ?? 443) == 443 else { reply(nil); return }
            }
            if method != "follow" {
                var request = URLRequest(url: url)
                if method == "model" { request.timeoutInterval = 120 }
                for (key, value) in args["headers"] as? [String: String] ?? [:] {
                    guard value.rangeOfCharacter(from: .newlines) == nil else { reply(nil); return }
                    request.setValue(value, forHTTPHeaderField: key)
                }
                if method == "upload", let chunk = args["chunk"] as? String {
                    guard let data = Data(base64Encoded: chunk) else { reply(nil); return }
                    request.httpMethod = "POST"
                    request.httpBody = data
                } else if let body = args["body"] as? String {
                    request.httpMethod = method == "http" && args["delete"] as? Bool == true ? "DELETE" : "POST"
                    request.httpBody = Data(body.utf8)
                } else if method == "http", args["delete"] as? Bool == true, url.host == "cloud.sdu.dk" {
                    request.httpMethod = "DELETE"
                }
                let task = session.dataTask(with: request) { [weak self] bytes, response, error in
                    guard self?.tasks.removeValue(forKey: id) != nil else { reply(nil); return }
                    if let failure = error as? URLError, method == "http", url.path == "/api/files/browse" {
                        reply(["urlError": failure.code.rawValue])
                        return
                    }
                    guard error == nil, let http = response as? HTTPURLResponse, http.url == url,
                          let body = String(data: bytes ?? Data(), encoding: .utf8) else { reply(nil); return }
                    reply([http.statusCode, body])
                }
                tasks[id] = task
                task.resume()
                return
            }
            guard ["wss://cloud.sdu.dk/api/jobs", "wss://cloud.sdu.dk/api/files", "wss://cloud.sdu.dk/api/tasks"].contains(text),
                  let message = args["text"] as? String else { reply(nil); return }
            startFeed(id, url, message)
        default: reply(nil); return
        }
        reply(true)
    }

    func startFeed(_ id: Int, _ url: URL, _ message: String) {
        let ws = session.webSocketTask(with: url)
        ws.maximumMessageSize = 16 * 1024 * 1024
        tasks[id] = ws
        pending[id] = (url, message)
        ws.resume()
    }

    private func opened(_ ws: URLSessionWebSocketTask) {
        guard let id = tasks.first(where: { $0.value === ws })?.key,
              let (url, message) = pending.removeValue(forKey: id) else { return }
        guard matchesUpgrade(ws.currentRequest?.url, expected: url) else { finish(id); return }
        if interactive.contains(id) { send(id, "connected", nil) }
        else {
            transmit(message, id, ws)
            if applicationChannels.contains(url.absoluteString) {
                send(id, "formReady", nil)
            }
        }
        pings[id] = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self] _ in
            guard let self, self.tasks[id] === ws else { return }
            guard self.awaitingPong.insert(id).inserted else { self.finish(id); return }
            ws.sendPing { [weak self] error in
                DispatchQueue.main.async {
                    guard let self, self.tasks[id] === ws else { return }
                    self.awaitingPong.remove(id)
                    if error != nil { self.finish(id) }
                }
            }
        }
        receive(id, ws)
    }

    private func transmit(_ message: String, _ id: Int, _ ws: URLSessionWebSocketTask) {
        ws.send(.string(message)) { [weak self] error in
            if error != nil {
                DispatchQueue.main.async { if self?.tasks[id] === ws { self?.finish(id) } }
            }
        }
    }

    private func receive(_ id: Int, _ ws: URLSessionWebSocketTask) {
        ws.receive { [weak self] result in
            guard let self, self.tasks[id] === ws else { return }
            switch result {
            case .success(.string(let text)): self.send(id, "data", text)
            case .success(.data(let bytes)): self.send(id, "data", bytes)
            default: self.finish(id); return
            }
            self.receive(id, ws)
        }
    }
}
