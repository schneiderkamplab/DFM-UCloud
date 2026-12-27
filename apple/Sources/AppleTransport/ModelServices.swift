import Foundation
#if canImport(FoundationModels)
import FoundationModels

@available(macOS 26, iOS 26, *)
@Generable
private struct AssistantStep {
    @Guide(description: "Exact name of one listed function to request. Empty string for a final answer.")
    var function: String
    @Guide(description: "One JSON object with the requested function arguments, or {} for an answer.")
    var arguments: String
    @Guide(description: "Answer in the user's language. Leave empty when requesting a function.")
    var answer: String
}
#endif

enum AppleModels {
    static func available() -> [String] {
        var result: [String] = []
        #if canImport(FoundationModels)
        if #available(macOS 26, iOS 26, *), SystemLanguageModel.default.isAvailable {
            result.append("apple")
        }
        #if compiler(>=6.4)
        if #available(macOS 27, iOS 27, *), PrivateCloudComputeLanguageModel().isAvailable {
            result.append("pcc")
        }
        #endif
        #endif
        return result
    }

    static func generate(_ args: [String:Any]) async throws -> [String:String]? {
        #if canImport(FoundationModels)
        guard #available(macOS 26, iOS 26, *), let model = args["model"] as? String,
              available().contains(model), let instructions = args["instructions"] as? String,
              let prompt = args["prompt"] as? String else { return nil }
        let session: LanguageModelSession
        if model == "apple" {
            session = LanguageModelSession(instructions: instructions)
        } else {
            #if compiler(>=6.4)
            guard #available(macOS 27, iOS 27, *) else { return nil }
            session = LanguageModelSession(model: PrivateCloudComputeLanguageModel(), instructions: instructions)
            #else
            return nil
            #endif
        }
        if args["tools"] as? Bool == true {
            let step = try await session.respond(to: prompt, generating: AssistantStep.self).content
            return ["function":step.function, "arguments":step.arguments, "answer":step.answer]
        }
        return ["answer":try await session.respond(to: prompt).content]
        #else
        return nil
        #endif
    }
}

/// A separate, credential-free session. Only model downloads follow CDN redirects.
final class ModelTransfer: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    let destination: URL
    let size: Int64
    let progress: (Double) -> Void
    let finish: (Bool) -> Void
    private var saved = false

    init?(args: [String:Any], progress: @escaping (Double)->Void, finish: @escaping (Bool)->Void) {
        guard let digest = args["digest"] as? String,
              digest.range(of: "^[0-9a-f]{64}$", options: .regularExpression) != nil,
              let size = args["size"] as? Int64, size > 4,
              var root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        #if os(macOS)
        if let identifier = Bundle.main.bundleIdentifier { root.appendPathComponent(identifier) }
        #endif
        destination = root.appendingPathComponent("gguf/\(digest).gguf.part")
        self.size = size
        self.progress = progress
        self.finish = finish
    }

    func task(_ url: URL) -> URLSessionDownloadTask {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.urlCache = nil
        let session = URLSession(configuration: config, delegate: self, delegateQueue: .main)
        let task = session.downloadTask(with: url)
        session.finishTasksAndInvalidate()
        return task
    }

    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        guard let url = request.url, url.scheme == "https", url.user == nil, url.password == nil,
              let host = url.host, ["hf.co","huggingface.co"].contains(where:{ host == $0 || host.hasSuffix("." + $0) })
        else { completionHandler(nil); return }
        completionHandler(request)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        if totalBytesWritten > size { downloadTask.cancel(); return }
        progress(Double(totalBytesWritten) / Double(size))
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard (downloadTask.response as? HTTPURLResponse)?.statusCode == 200,
              downloadTask.countOfBytesReceived == size else { return }
        do {
            try FileManager.default.moveItem(at: location, to: destination)
            var file = destination
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try file.setResourceValues(values)
            saved = true
        } catch { saved = false }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        finish(saved && error == nil)
    }
}
