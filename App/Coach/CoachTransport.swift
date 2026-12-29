import Foundation
#if canImport(MemoryAI)
import MemoryAI
#endif



struct URLSessionTransport: AITransport {


    var endpoint = URL(string: ClaudeRequest.endpoint)
    var session = URLSession.shared


    private final class Sent: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
        private let lock = NSLock()
        private var bytes: Int64 = 0
        var any: Bool { lock.lock(); defer { lock.unlock() }; return bytes > 0 }
        func urlSession(_ session: URLSession, task: URLSessionTask, didSendBodyData bytesSent: Int64,
                        totalBytesSent: Int64, totalBytesExpectedToSend: Int64) {
            lock.lock(); bytes = max(bytes, totalBytesSent); lock.unlock()
        }
    }

    private static func isNoConnection(_ error: Error) -> Bool {
        switch (error as? URLError)?.code {
        case .notConnectedToInternet, .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed,
             .internationalRoamingOff, .dataNotAllowed, .callIsActive, .badURL: return true
        default: return false
        }
    }

    private static func date(_ response: URLResponse) -> Date? {
        guard let http = response as? HTTPURLResponse,
              let text = http.value(forHTTPHeaderField: "Date") else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "GMT")
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        return formatter.date(from: text)
    }

    func serverDate(headers: [(String, String)]) async -> Date? {
        guard let url = URL(string: ClaudeRequest.clockEndpoint) else { return nil }
        var request = URLRequest(url: url, timeoutInterval: 30)
        for (name, value) in headers where name != "content-type" { request.setValue(value, forHTTPHeaderField: name) }
        guard let (_, response) = try? await URLSession.shared.data(for: request) else { return nil }
        return Self.date(response)
    }

    func send(body: Data, headers: [(String, String)]) async -> AITransportResult {
        await send(body: body, headers: headers, onText: { _ in })
    }



    func send(body: Data, headers: [(String, String)], onText: @escaping @Sendable (String) -> Void) async -> AITransportResult {
        guard let url = endpoint else { return .notSent }
        var request = URLRequest(url: url, timeoutInterval: 600)
        request.httpMethod = "POST"
        request.httpBody = body
        for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
        let sent = Sent()
        let bytes: URLSession.AsyncBytes, response: URLResponse
        do {
            (bytes, response) = try await session.bytes(for: request, delegate: sent)
        } catch {
            return .failed(toConnect: Self.isNoConnection(error), bytesSent: sent.any, answerBegan: false)
        }


        guard let http = response as? HTTPURLResponse else { return .lost }
        do {
            let date = Self.date(response)

            guard http.statusCode == 200, (http.value(forHTTPHeaderField: "Content-Type") ?? "").contains("event-stream") else {
                var data = Data()
                for try await byte in bytes { data.append(byte) }
                return .response(status: http.statusCode, data: data, serverDate: date)
            }
            var reader = ClaudeStreamReader()
            var lines = StreamLines()
            for try await byte in bytes {
                guard let line = lines.take(byte) else { continue }
                if let text = reader.take(line) { onText(text) }
                if reader.isComplete || reader.failure != nil { break }
            }
            return reader.result(serverDate: date)
        } catch {
            return .failed(toConnect: Self.isNoConnection(error), bytesSent: sent.any, answerBegan: true)
        }
    }
}
