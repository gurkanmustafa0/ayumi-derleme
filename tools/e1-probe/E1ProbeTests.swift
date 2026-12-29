import XCTest
import Foundation
import SharedKernel
@testable import MemoryAI

final class E1ProbeTests: XCTestCase {
    private let clock = Date(timeIntervalSince1970: 1797000000)
    private let sample = #"{"reply":"Synthetic example: here is the primary answer.","suggestions":[{"title":"Example task","minutes":20,"kind":"tus"}],"commands":[{"kind":"addWater","args":[{"key":"amount","value":300}]}],"meals":[],"remember":[],"appIssues":[],"day":null,"webSearch":null}"#

    private struct Mock: AITransport {
        let data: Data
        let clock: Date
        func serverDate(headers: [(String, String)]) async -> Date? { clock }
        func send(body: Data, headers: [(String, String)]) async -> AITransportResult {
            .response(status: 200, data: data, serverDate: clock)
        }
    }

    private func call(_ blocks: [String], stop: String = "end_turn") async throws -> CoachCallResult {
        let request = try XCTUnwrap(CoachPrompt.request(task: .chat, text: "Synthetic prompt", history: [],
            context: .init(dateLine: "Synthetic day", planLines: [], highlightLines: [], weekLines: [])))
        let data = try JSONSerialization.data(withJSONObject: [
            "model": "claude-opus-5-5", "content": blocks.map { ["type": "text", "text": $0] },
            "stop_reason": stop, "usage": ["input_tokens": 9000, "output_tokens": stop == "max_tokens" ? 16000 : 900]
        ] as [String: Any])
        var ledger = AIBudgetLedger()
        let result = await CoachCall.run(request: request, gate: .init(providerChecked: true, ceilingProven: true, deviceTestsPassed: true, ownerApproved: true),
            apiKey: "synthetic-never-sent", ledger: &ledger, exchange: .cautious, now: clock, timeZone: TimeZone(secondsFromGMT: 0)!,
            transport: Mock(data: data, clock: clock), saveLedger: { _ in true })
        XCTAssertEqual(ledger.entries.first?.state, .settled, "Synthetic result must be billed in the mock ledger")
        return try result.get()
    }

    func testControlSingleBlock() async throws {
        let result = try await call([sample])
        XCTAssertEqual(result.answer.commands.count, 1)
        XCTAssertFalse(result.truncated)
    }

    func testCompleteStructuredAnswerBeforeTrailingProse() async throws {
        let baseline = try await call([sample])
        let result = try await call([sample, "Anything else?"])
        XCTAssertEqual(result.answer, baseline.answer, "E1: structured answer must survive a second text block")
        XCTAssertFalse(result.truncated)
    }

    func testTruncatedTrailingProseKeepsWordsWithoutActions() async throws {
        let result = try await call([sample, "Anything el"], stop: "max_tokens")
        XCTAssertTrue(result.answer.reply.hasPrefix("Synthetic example:"), "E1: preserve primary reply")
        XCTAssertTrue(result.answer.commands.isEmpty)
        XCTAssertTrue(result.answer.suggestions.isEmpty)
        XCTAssertTrue(result.truncated)
    }

    func testTruncatedSplitJSONNeverShowsRawFragment() async throws {
        let result = try await call([String(sample.prefix(38)), String(sample.dropFirst(38).prefix(80))], stop: "max_tokens")
        XCTAssertTrue(result.answer.reply.hasPrefix("Synthetic example:"), "E1: recover the structured reply, not raw JSON")
        XCTAssertFalse(result.answer.reply.contains("suggestions"))
        XCTAssertTrue(result.answer.commands.isEmpty)
        XCTAssertTrue(result.truncated)
    }
}
