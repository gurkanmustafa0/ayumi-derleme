import Foundation







public struct PlainRetryTransport<Base: AITransport>: AITransport {
    let base: Base
    public init(_ base: Base) { self.base = base }

    public func send(body: Data, headers: [(String, String)]) async -> AITransportResult {
        await send(body: body, headers: headers, onText: { _ in })
    }

    public func send(body: Data, headers: [(String, String)], onText: @escaping @Sendable (String) -> Void) async -> AITransportResult {
        let first = await base.send(body: body, headers: headers, onText: onText)
        guard case let .response(400, data, _) = first, PlainRetry.isAboutSchema(data), let plain = PlainRetry.body(body) else { return first }
        return await base.send(body: plain, headers: headers, onText: onText)
    }

    public func serverDate(headers: [(String, String)]) async -> Date? { await base.serverDate(headers: headers) }
}

enum PlainRetry {



    static func isAboutSchema(_ data: Data) -> Bool {
        struct Refusal: Decodable { struct Detail: Decodable { let type: String; let message: String }; let error: Detail }
        guard let e = try? JSONDecoder().decode(Refusal.self, from: data).error, e.type == "invalid_request_error" else { return false }
        let m = e.message.lowercased()
        return m.contains("output_config.format") || m.contains("schema is too complex") || m.contains("compiled grammar is too large")
            || (m.contains("schema") && (m.contains("union types") || m.contains("optional parameters")))
    }



    static func body(_ body: Data) -> Data? {
        guard var request = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any],
              var output = request["output_config"] as? [String: Any],
              let format = output.removeValue(forKey: "format") as? [String: Any], let schema = format["schema"],
              var system = request["system"] as? [[String: Any]],
              let text = try? JSONSerialization.data(withJSONObject: schema, options: [.sortedKeys]) else { return nil }
        system.append(["type": "text", "text": """
        Cevabını yalnız tek bir JSON nesnesi olarak yaz; önünde ve arkasında başka hiçbir şey, kod çiti de olmasın. \
        İlk alan "reply" olsun, zorunlu alanların hepsi bulunsun. Şeması: \(String(decoding: text, as: UTF8.self))
        """])
        request["output_config"] = output
        request["system"] = system
        return try? JSONSerialization.data(withJSONObject: request, options: [.sortedKeys, .withoutEscapingSlashes])
    }
}
