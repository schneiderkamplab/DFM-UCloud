import XCTest
@testable import AppleTransport

final class ModelServicesTests: XCTestCase {
    func testInvalidDownload() {
        XCTAssertNil(ModelTransfer(args: ["digest":"../invalid", "size":Int64(128)],
                                   progress: {_ in}, finish: {_ in}))
        let bridge = Transport { _,_,_ in XCTFail("Unexpected event") }
        var rejected = false
        bridge.handle("gguf", ["id":1, "url":"https://example.invalid/a/resolve/b/model.gguf",
                               "size":Int64(128), "digest":String(repeating:"0",count:64)]) { value in
            rejected = value as? Bool == false
        }
        XCTAssertTrue(rejected)
    }

    func testUnknownProvider() async throws {
        let response = try await AppleModels.generate(["model":"unknown"])
        XCTAssertNil(response)
    }

    func testOnDeviceFixture() async throws {
        guard ProcessInfo.processInfo.environment["APPLE_MODEL_FIXTURE"] == "1",
              AppleModels.available().contains("apple") else { throw XCTSkip("Opt-in on a supported Mac") }
        let result = try await AppleModels.generate([
            "model":"apple", "tools":true,
            "instructions":"Call ucloud_jobs, the only tool, to list jobs. It takes an empty JSON object.",
            "prompt":"List running jobs for the synthetic lab."
        ])
        XCTAssertEqual(result?["function"], "ucloud_jobs")
    }
}
