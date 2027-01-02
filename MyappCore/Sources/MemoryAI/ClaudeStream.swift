import Foundation










public struct StreamLines: Sendable {
    private var line: [UInt8] = []
    public init() {}

    public mutating func take(_ byte: UInt8) -> String? {
        guard byte == 0x0A else { line.append(byte); return nil }
        if line.last == 0x0D { line.removeLast() }
        defer { line.removeAll(keepingCapacity: true) }


        return String(bytes: line, encoding: .utf8) ?? "data:"
    }
}


public struct ClaudeStreamReader: Sendable {
    private var message: [String: JSONValue] = [:]
    private var blocks: [Int: [String: JSONValue]] = [:]
    private var texts: [Int: String] = [:]
    private var inputs: [Int: String] = [:]

    private var closed: Set<Int> = []

    private var isEnding = false

    public private(set) var isComplete = false

    public private(set) var failure: String?


    private var isDamaged = false {
        didSet {


            if !textCut && texts.values.contains(where: { !$0.isEmpty }) { textCut = true }
        }
    }
    private var textCut = false

    private var isCounted = false



    private var most: [String: Double] = [:]
    private var givenAtEnd: Set<String> = []
    private var isCountLost = false

    public init() {}


    public mutating func take(_ line: String) -> String? {

        guard line == "data" || line.hasPrefix("data:") else { return nil }
        guard let data = line.dropFirst(5).trimmingCharacters(in: .whitespaces).data(using: .utf8),
              case .object(let event)? = try? JSONDecoder().decode(JSONValue.self, from: data),
              case .string(let type)? = event["type"] else {

            isDamaged = true
            isCounted = false
            return nil
        }



        if isComplete, type != "ping", type != "error" {
            isDamaged = true
            if type == "message_delta" { isCounted = false }
            return nil
        }
        switch type {
        case "message_start":
            guard case .object(var m)? = event["message"], message.isEmpty, blocks.isEmpty, !isEnding else {
                isDamaged = true

                if case .object(let again)? = event["message"], again["usage"] != message["usage"] { isCountLost = true }
                return nil
            }


            if let early = m["content"], early != .array([]) { isDamaged = true }


            if let reason = m["stop_reason"], reason != .null { isDamaged = true }
            m["stop_reason"] = nil
            message = m
            if case .object(let usage)? = m["usage"] { note(usage, atEnd: false) }
        case "content_block_start":

            guard let i = Self.index(event), i == blocks.count, closed.count == i, !message.isEmpty, !isEnding, case .object(let block)? = event["content_block"],
                  case .string(let kind)? = block["type"] else { isDamaged = true; return nil }
            blocks[i] = block
            if kind == "text" {
                guard case .string(let t)? = block["text"] else { isDamaged = true; return nil }
                texts[i] = textCut ? "" : t
                if !t.isEmpty, !isDamaged, failure == nil { return t }
            }
        case "content_block_delta":
            guard let i = Self.index(event), blocks[i] != nil, !closed.contains(i), !isEnding, case .object(let delta)? = event["delta"],
                  case .string? = delta["type"] else { isDamaged = true; return nil }
            return add(delta, to: i)
        case "content_block_stop":
            guard let i = Self.index(event), blocks[i] != nil, !isEnding, closed.insert(i).inserted else { isDamaged = true; return nil }
            guard let raw = inputs[i] else { return nil }
            let input = raw.data(using: .utf8).flatMap { try? JSONDecoder().decode(JSONValue.self, from: $0) }
            if input == nil, !raw.isEmpty { isDamaged = true }
            blocks[i]?["input"] = input ?? .object([:])
        case "message_delta":
            isEnding = true


            if closed.count != blocks.count { isDamaged = true }

            isCounted = false


            if case .object(let delta)? = event["delta"] {
                for key in ["stop_reason", "stop_sequence", "container"] {
                    guard let value = delta[key], value != .null else { continue }
                    if key == "stop_reason", let before = message[key], before != .null, before != value { isDamaged = true }
                    message[key] = value
                }
            } else { isDamaged = true }

            if case .object(let usage)? = event["usage"] {
                note(usage, atEnd: true)
                var all: [String: JSONValue] = [:]


                if !hasUsedTools(usage), case .object(let before)? = message["usage"] { all = before }
                for (k, v) in usage where v != .null { all[k] = v }

                all["server_tool_use"] = usage["server_tool_use"]
                message["usage"] = .object(all)
                if case .number(let output)? = usage["output_tokens"], output.isFinite, output >= 0,
                   output <= Double(AIUsage.maximumTokens), output.rounded(.towardZero) == output {
                    isCounted = true
                }
            }
        case "message_stop":
            isComplete = true
            if !isEnding || closed.count != blocks.count { isDamaged = true }
        case "error":
            var kind = "api_error"
            if case .object(let e)? = event["error"], case .string(let t)? = e["type"] { kind = t }
            failure = kind
        default:

            if event["index"] != nil || event["delta"] != nil || type.hasSuffix("_delta") {
                isDamaged = true
            }
        }
        return nil
    }


    private mutating func note(_ usage: [String: JSONValue], atEnd: Bool) {
        switch usage["iterations"] {
        case nil, .null?: break
        case .array(let list)? where list.count <= 1: break
        default: isCountLost = true
        }
        var tools: [String: JSONValue] = [:]
        switch usage["server_tool_use"] {
        case .object(let o)?: tools = o
        case nil, .null?: break
        default: isCountLost = true
        }
        func check(_ key: String, _ value: JSONValue?, isSearch: Bool) {
            switch value {
            case .number(let n)?:
                if !(n >= (most[key] ?? 0) && n <= Double(AIUsage.maximumTokens) && n.rounded(.towardZero) == n) { isCountLost = true }
                else { most[key] = n }
                if atEnd { givenAtEnd.insert(key) }
            case nil, .null?:


                if atEnd, givenAtEnd.contains(key) || (isSearch && (most[key] ?? 0) > 0) { isCountLost = true }
            default: isCountLost = true
            }
        }
        for key in ["input_tokens", "cache_creation_input_tokens", "cache_read_input_tokens", "output_tokens"] { check(key, usage[key], isSearch: false) }
        for key in ["web_search_requests", "web_fetch_requests"] { check(key, tools[key], isSearch: true) }
    }

    private func hasUsedTools(_ usage: [String: JSONValue]) -> Bool {
        if case .object(let tools)? = usage["server_tool_use"],
           tools.values.contains(where: { if case .number(let n) = $0 { return n > 0 }; return false }) { return true }
        return blocks.values.contains {
            guard case .string(let kind)? = $0["type"] else { return false }
            return kind == "server_tool_use" || kind.hasSuffix("_tool_result")
        }
    }

    private static func index(_ event: [String: JSONValue]) -> Int? {
        guard case .number(let n)? = event["index"], n >= 0, n < 10_000, n.rounded(.towardZero) == n else { return nil }
        return Int(n)
    }

    private mutating func add(_ delta: [String: JSONValue], to i: Int) -> String? {
        func string(_ key: String) -> String? { if case .string(let s)? = delta[key] { return s }; return nil }
        var kind = ""
        if case .string(let k)? = blocks[i]?["type"] { kind = k }



        switch string("type") {
        case "text_delta":
            guard kind == "text", let t = string("text") else { isDamaged = true; return nil }
            if !textCut { texts[i, default: ""] += t }

            return isDamaged || failure != nil ? nil : t
        case "input_json_delta":
            guard kind != "text", kind != "thinking", let part = string("partial_json") else { isDamaged = true; return nil }
            inputs[i, default: ""] += part
        case "thinking_delta":
            guard kind == "thinking", let more = string("thinking") else { isDamaged = true; return nil }
            var t = ""
            if case .string(let s)? = blocks[i]?["thinking"] { t = s }
            blocks[i]?["thinking"] = .string(t + more)
        case "signature_delta":
            guard kind == "thinking", let signature = string("signature") else { isDamaged = true; return nil }
            blocks[i]?["signature"] = .string(signature)
        case "citations_delta":
            guard kind == "text", let c = delta["citation"] else { isDamaged = true; return nil }
            var list: [JSONValue] = []
            if case .array(let a)? = blocks[i]?["citations"] { list = a }
            blocks[i]?["citations"] = .array(list + [c])
        default: isDamaged = true
        }
        return nil
    }


    public var body: Data? {
        guard isComplete, !message.isEmpty else { return nil }
        var whole = message


        if !isCounted || isCountLost { whole["usage"] = nil }
        let hasStopReason: Bool
        if case .string(let reason)? = whole["stop_reason"] { hasStopReason = !reason.isEmpty }
        else { hasStopReason = false }
        if isDamaged || !hasStopReason { whole["stop_reason"] = .string(ClaudeReply.damagedStop) }
        whole["content"] = .array(blocks.keys.sorted().map { i in
            var block = blocks[i] ?? [:]
            if let t = texts[i] { block["text"] = .string(t) }
            return .object(block)
        })
        return try? JSONEncoder().encode(JSONValue.object(whole))
    }




    public func result(serverDate: Date?) -> AITransportResult {
        if let failure {
            let status = failure == "overloaded_error" ? 529 : failure == "rate_limit_error" ? 429 : 500
            let data = Data(#"{"type":"error","error":{"type":"\#(failure)","message":"stream"}}"#.utf8)
            return .response(status: status, data: data, serverDate: serverDate)
        }
        guard let body else { return .lost }
        return .response(status: 200, data: body, serverDate: serverDate)
    }
}



public struct CoachReplyReader: Sendable {
    private enum Place: Equatable, Sendable { case outside, key, value, replyColon, replyStart, reply, done }
    private var place = Place.outside
    private var depth = 0
    private var expectsKey = false
    private var key = ""
    private var escape: [Unicode.Scalar] = []
    private var high: UInt32?

    public init() {}

    public mutating func take(_ text: String) -> String {
        var out = String.UnicodeScalarView()
        for c in text.unicodeScalars { step(c, &out) }
        return String(out)
    }

    private mutating func step(_ c: Unicode.Scalar, _ out: inout String.UnicodeScalarView) {
        switch place {
        case .done: return
        case .replyColon, .replyStart:

            if c == " " || c == "\t" || c == "\r" || c == "\n" { return }
            if place == .replyColon { place = c == ":" ? .replyStart : .done }
            else { place = c == "\"" ? .reply : .done }
        case .outside:
            switch c {
            case "{", "[": depth += 1; expectsKey = c == "{" && depth == 1
            case "}", "]": depth -= 1
            case ",": if depth == 1 { expectsKey = true }
            case "\"":
                if depth == 1 && expectsKey { place = .key; key = ""; expectsKey = false }
                else { place = .value }
            default: break
            }
        case .key, .value, .reply:
            guard let char = read(c) else { return }
            switch char {
            case .end:
                if place == .reply { place = .done }
                else if place == .key && key == "reply" { place = .replyColon }
                else { place = .outside }
            case .scalar(let s):
                if place == .key { key.unicodeScalars.append(s) } else if place == .reply { out.append(s) }
            }
        }
    }

    private enum Read { case end, scalar(Unicode.Scalar) }


    private mutating func read(_ c: Unicode.Scalar) -> Read? {
        guard !escape.isEmpty else {
            if c == "\\" { escape = [c]; return nil }
            guard high == nil, c.value >= 0x20 else { place = .done; return nil }
            if c == "\"" { return .end }
            return .scalar(c)
        }
        escape.append(c)
        if escape[1] != "u" {
            escape = []
            guard high == nil else { place = .done; return nil }
            switch c {
            case "n": return .scalar("\n")
            case "t": return .scalar("\t")
            case "r": return .scalar("\r")
            case "b": return .scalar("\u{8}")
            case "f": return .scalar("\u{c}")
            case "\"", "\\", "/": return .scalar(c)
            default: place = .done; return nil
            }
        }

        if escape.count > 2, !((48...57).contains(c.value) || (65...70).contains(c.value) || (97...102).contains(c.value)) {
            place = .done
            return nil
        }
        guard escape.count == 6 else { return nil }
        let code = UInt32(String(String.UnicodeScalarView(escape[2...])), radix: 16) ?? 0xFFFD
        escape = []
        if let h = high {
            guard (0xDC00..<0xE000).contains(code) else { place = .done; return nil }
            high = nil
            return Unicode.Scalar(0x10000 + ((h - 0xD800) << 10) + (code - 0xDC00)).map { .scalar($0) }
        }
        if (0xD800..<0xDC00).contains(code) { high = code; return nil }
        guard let scalar = Unicode.Scalar(code) else { place = .done; return nil }
        return .scalar(scalar)
    }
}
