import XCTest
import Network
import MemoryAI
@testable import Transport




final class TransportTests: XCTestCase {

    private final class Server {
        let listener: NWListener
        private(set) var requests = 0
        init(_ reply: String) throws {
            listener = try NWListener(using: .tcp)
            listener.newConnectionHandler = { [weak self] c in
                c.start(queue: .global())
                self?.read(c, Data(), reply)
            }
        }
        private func read(_ c: NWConnection, _ before: Data, _ reply: String) {
            c.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { data, _, _, _ in
                let all = before + (data ?? Data())
                guard String(decoding: all, as: UTF8.self).contains("ORNEK-SON") else {
                    if data != nil { self.read(c, all, reply) }
                    return
                }
                self.requests += 1
                c.send(content: Data(reply.utf8), completion: .contentProcessed { _ in
                    DispatchQueue.global().asyncAfter(deadline: .now() + 0.3) { c.cancel() }
                })
            }
        }
        func start() async throws -> URL {
            try await withCheckedThrowingContinuation { (k: CheckedContinuation<Void, Error>) in
                var once = false
                listener.stateUpdateHandler = { s in
                    guard !once else { return }
                    if case .ready = s { once = true; k.resume() }
                    if case .failed(let e) = s { once = true; k.resume(throwing: e) }
                }
                listener.start(queue: .global())
            }
            return URL(string: "http://127.0.0.1:\(listener.port!.rawValue)/")!
        }
    }
    private let body = Data(#"{"ornek":"ORNEK-SON"}"#.utf8)
    private let head = "HTTP/1.1 200 OK\r\nContent-Type: text/event-stream\r\nDate: Sun, 27 Dec 2026 20:00:00 GMT\r\nConnection: close\r\n\r\n"
    private let events = """
    data: {"type":"message_start","message":{"id":"m","type":"message","role":"assistant","model":"x","content":[],"usage":{"input_tokens":3,"output_tokens":1}}}

    data: {"type":"content_block_start","index":0,"content_block":{"type":"text","text":""}}

    data: {"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"Merhaba"}}


    """
    private let end = """
    data: {"type":"content_block_stop","index":0}

    data: {"type":"message_delta","delta":{"stop_reason":"end_turn"},"usage":{"output_tokens":5}}

    data: {"type":"message_stop"}


    """

    func testNothingListensThereIsNotSent() async throws {
        let server = try Server(""), url = try await server.start()
        server.listener.cancel()
        try await Task.sleep(nanoseconds: 300_000_000)
        let r = await URLSessionTransport(endpoint: url).send(body: body, headers: [])
        XCTAssertEqual(r, .notSent)
    }

    func testTheServerReadsAndHangsUpIsLost() async throws {
        let server = try Server(""), url = try await server.start()
        let r = await URLSessionTransport(endpoint: url).send(body: body, headers: [])
        XCTAssertEqual(server.requests, 1)
        XCTAssertEqual(r, .lost)
    }

    func testTheAnswerBreaksOffIsLost() async throws {
        let server = try Server(head + events), url = try await server.start()
        let r = await URLSessionTransport(endpoint: url).send(body: body, headers: [])
        XCTAssertEqual(r, .lost)
    }

    func testTheWholeAnswerIsRead() async throws {
        let server = try Server(head + events + end), url = try await server.start()
        guard case .response(200, let data, let date) = await URLSessionTransport(endpoint: url).send(body: body, headers: []) else { return XCTFail() }
        XCTAssertTrue(String(decoding: data, as: UTF8.self).contains("Merhaba"))
        XCTAssertNotNil(date)
    }



    func testLineSeparatorsInTheWordsDoNotLoseThem() async throws {
        let odd = events.replacingOccurrences(of: "Merhaba", with: "Mer\u{2028}ha\u{85}ba\u{2029}!")
        let server = try Server(head + odd.replacingOccurrences(of: "\n", with: "\r\n") + end), url = try await server.start()
        guard case .response(200, let data, _) = await URLSessionTransport(endpoint: url).send(body: body, headers: []) else { return XCTFail() }
        let whole = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual((whole["content"] as? [[String: Any]])?.first?["text"] as? String, "Mer\u{2028}ha\u{85}ba\u{2029}!")
        XCTAssertEqual(whole["stop_reason"] as? String, "end_turn")
    }



    private final class Stub: URLProtocol {
        nonisolated(unsafe) static var code = URLError.Code.notConnectedToInternet
        nonisolated(unsafe) static var status: Int?
        override class func canInit(with request: URLRequest) -> Bool { true }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
        override func startLoading() {
            let url = request.url!
            if let status = Self.status {
                let type = status == 200 ? "text/event-stream" : "application/json"
                client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": type])!,
                                    cacheStoragePolicy: .notAllowed)
                client?.urlProtocol(self, didLoad: Data("data: {\"type\":\"ping\"}\n".utf8))
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + 0.3) { self.client?.urlProtocol(self, didFailWithError: URLError(Self.code)) }
        }
        override func stopLoading() {}
    }

    func testNoConnectionCodesCountAsNotSentOnlyBeforeTheAnswerBegan() async {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [Stub.self]
        let transport = URLSessionTransport(endpoint: URL(string: "http://ornek.invalid/"), session: URLSession(configuration: config))
        for code in [URLError.Code.notConnectedToInternet, .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed, .internationalRoamingOff,
                     .dataNotAllowed, .callIsActive] {
            Stub.code = code
            Stub.status = nil
            let before = await transport.send(body: body, headers: [])
            XCTAssertEqual(before, .notSent, "\(code)")
            for status in [200, 400] {
                Stub.status = status
                let after = await transport.send(body: body, headers: [])
                XCTAssertEqual(after, .lost, "\(code), \(status) başlığından sonra")
            }
        }
        Stub.status = nil
        Stub.code = .timedOut
        let slow = await transport.send(body: body, headers: [])
        XCTAssertEqual(slow, .lost)
    }
}
