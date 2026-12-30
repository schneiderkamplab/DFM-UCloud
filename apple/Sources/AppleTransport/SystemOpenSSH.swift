#if os(macOS)
import Foundation

/// ssh-keygen reads the encrypted copy twice. Once it asks for the new
/// passphrase, replace its destination with an open FIFO before answering.
/// The decrypted key travels only through the pipe, never a regular file.
enum SystemOpenSSH {
    static func unlock(_ pem: String, password: String) throws -> String {
        guard (1...24576).contains(pem.utf8.count),
              pem.hasPrefix("-----BEGIN OPENSSH PRIVATE KEY-----"),
              (1...1023).contains(password.utf8.count),
              !password.utf8.contains(where: { [0, 10, 13].contains($0) })
        else { throw TransportError.key }
        let manager = FileManager.default
        let folder = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        guard mkdir(folder.path, 0o700) == 0 else { throw TransportError.key }
        defer { try? manager.removeItem(at: folder) }
        let path = folder.appendingPathComponent("identity").path
        guard manager.createFile(atPath: path, contents: Data((pem + "\n").utf8),
                                 attributes: [.posixPermissions: 0o600])
        else { throw TransportError.key }

        let process = Process(), prompts = Pipe(), answers = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ssh-keygen")
        process.arguments = ["-p", "-f", path]
        process.environment = ["LC_ALL": "C", "SSH_ASKPASS_REQUIRE": "never"]
        process.currentDirectoryURL = folder
        process.standardInput = answers
        process.standardOutput = FileHandle.nullDevice
        process.standardError = prompts
        try process.run()
        defer {
            if process.isRunning { process.terminate() }
            process.waitUntilExit()
        }
        let deadline = Date().addingTimeInterval(30)
        func waitFor(_ prompt: String) throws {
            var bytes = Data()
            let expected = Data(prompt.utf8)
            while bytes.count < 512 {
                var fd = pollfd(fd: prompts.fileHandleForReading.fileDescriptor,
                                events: Int16(POLLIN), revents: 0)
                let ms = Int32(max(0, min(30000, deadline.timeIntervalSinceNow * 1000)))
                guard ms > 0, poll(&fd, 1, ms) == 1,
                      let chunk = try prompts.fileHandleForReading.read(upToCount: 1),
                      !chunk.isEmpty else { throw TransportError.key }
                bytes.append(chunk)
                if bytes == expected { return }
                guard expected.starts(with: bytes) else { throw TransportError.key }
            }
            throw TransportError.key
        }
        try waitFor("Enter old passphrase: ")
        try answers.fileHandleForWriting.write(contentsOf: Data((password + "\n").utf8))
        try waitFor("Enter new passphrase (empty for no passphrase): ")
        guard unlink(path) == 0, mkfifo(path, 0o600) == 0 else { throw TransportError.key }
        let fd = open(path, O_RDWR | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { throw TransportError.key }
        defer { close(fd) }
        try answers.fileHandleForWriting.write(contentsOf: Data("\n\n".utf8))
        try answers.fileHandleForWriting.close()
        while process.isRunning && Date() < deadline { Thread.sleep(forTimeInterval: 0.01) }
        guard !process.isRunning, process.terminationStatus == 0 else { throw TransportError.key }
        var bytes = [UInt8](repeating: 0, count: 24576)
        defer { bytes.resetBytes(in: 0..<bytes.count) }
        let count = read(fd, &bytes, bytes.count)
        guard count > 0, let result = String(bytes: bytes.prefix(count), encoding: .utf8),
              result.hasSuffix("-----END OPENSSH PRIVATE KEY-----\n") else { throw TransportError.key }
        return result
    }
}
#endif
