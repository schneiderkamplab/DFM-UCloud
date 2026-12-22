import Network
import XCTest
@testable import AppleTransport

final class FeedTests: XCTestCase {
    func testUpgrade() {
        let url = URL(string: "wss://cloud.sdu.dk/api/jobs")!
        XCTAssertTrue(matchesUpgrade(url, expected: url))
        XCTAssertTrue(matchesUpgrade(URL(string: "https://cloud.sdu.dk/api/jobs"), expected: url))
        for bad in ["http://cloud.sdu.dk/api/jobs", "https://cloud.sdu.dk/api/tasks",
                    "https://example.org/api/jobs", "https://cloud.sdu.dk:123/api/jobs"] {
            XCTAssertFalse(matchesUpgrade(URL(string: bad), expected: url))
        }
    }

    func testLoopbackFollow() throws {
        let params = NWParameters.tcp
        params.defaultProtocolStack.applicationProtocols.insert(NWProtocolWebSocket.Options(), at: 0)
        params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        let listener = try NWListener(using: params)
        let received = expectation(description: "Received sample")
        let transport = Transport { id, event, data in
            if event == "data" {
                XCTAssertEqual(id, 1)
                XCTAssertEqual(data as? String, "sample")
                received.fulfill()
            }
        }
        listener.newConnectionHandler = { conn in
            conn.start(queue: .main)
            conn.receiveMessage { data, _, _, _ in
                XCTAssertEqual(data, Data("fixture".utf8))
                let meta = NWProtocolWebSocket.Metadata(opcode: .text)
                let ctx = NWConnection.ContentContext(identifier: "sample", metadata: [meta])
                conn.send(content: Data("sample".utf8), contentContext: ctx, isComplete: true, completion: .idempotent)
            }
        }
        listener.stateUpdateHandler = { [weak listener] state in
            if case .ready = state, let port = listener?.port {
                transport.startFeed(1, URL(string: "ws://127.0.0.1:\(port)/api/jobs")!, "fixture")
            }
        }
        listener.start(queue: .main)
        defer { listener.cancel() }
        wait(for: [received], timeout: 5)
    }
}
