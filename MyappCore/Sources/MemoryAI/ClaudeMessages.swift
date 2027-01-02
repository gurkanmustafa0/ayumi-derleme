import Foundation
import SharedKernel






public indirect enum JSONValue: Codable, Equatable, Sendable {
    case string(String)
    case number(Double)
    case bool(Bool)
    case array([JSONValue])
    case object([String: JSONValue])
    case null

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .string(let v): try container.encode(v)
        case .number(let v): try container.encode(v)
        case .bool(let v): try container.encode(v)
        case .array(let v): try container.encode(v)
        case .object(let v): try container.encode(v)
        case .null: try container.encodeNil()
        }
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() { self = .null }
        else if let v = try? container.decode(Bool.self) { self = .bool(v) }
        else if let v = try? container.decode(Double.self) { self = .number(v) }
        else if let v = try? container.decode(String.self) { self = .string(v) }
        else if let v = try? container.decode([JSONValue].self) { self = .array(v) }
        else { self = .object(try container.decode([String: JSONValue].self)) }
    }
}

public struct ClaudeRequest: Encodable, Equatable, Sendable {
    public static let endpoint = "https://api.anthropic.com/v1/messages"

    static let firstMark = "!1!"

    public static let clockEndpoint = "https://api.anthropic.com/v1/models?limit=1"

    public static let model = CoachModel.opus.rawValue

    public struct CacheControl: Encodable, Equatable, Sendable {
        public let type = "ephemeral"
    }

    public struct SystemBlock: Encodable, Equatable, Sendable {
        public let type = "text"
        public let text: String
        public let cacheControl: CacheControl?

        enum CodingKeys: String, CodingKey { case type, text, cacheControl = "cache_control" }
    }



    public struct ImageData: Equatable, Sendable {
        public let mediaType: String
        public let base64: String

        public init(jpeg: Data) {
            mediaType = "image/jpeg"
            base64 = jpeg.base64EncodedString()
        }

        init(mediaType: String, base64: String) {
            self.mediaType = mediaType
            self.base64 = base64
        }


        public var byteCount: Int { base64.count * 3 / 4 }
    }

    public struct Message: Encodable, Equatable, Sendable {
        public let role: String

        public let content: String

        public let images: [ImageData]



        public let cached: Bool


        public let blocks: [JSONValue]?

        public init(role: String, content: String, images: [ImageData] = [], cached: Bool = false) {
            self.role = role
            self.content = content
            self.images = images
            self.cached = cached
            self.blocks = nil
        }


        public init(pausedAssistant blocks: [JSONValue], text: String) {
            role = "assistant"
            content = text
            images = []
            cached = false
            self.blocks = blocks
        }



        init(role: String, blocks: [JSONValue], text: String) {
            self.role = role
            content = text
            images = []
            cached = false
            self.blocks = blocks
        }


        public var withCacheBreakpoint: Message { Message(role: role, content: content, images: images, cached: true) }

        private enum Keys: String, CodingKey { case role, content }
        private enum BlockKeys: String, CodingKey { case type, text, source; case cacheControl = "cache_control" }
        private enum SourceKeys: String, CodingKey { case type, data; case mediaType = "media_type" }




        public func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: Keys.self)
            try c.encode(role, forKey: .role)
            if let blocks { try c.encode(blocks, forKey: .content); return }
            guard !images.isEmpty || cached else { try c.encode(content, forKey: .content); return }
            var blocks = c.nestedUnkeyedContainer(forKey: .content)
            for image in images {
                var block = blocks.nestedContainer(keyedBy: BlockKeys.self)
                try block.encode("image", forKey: .type)
                var source = block.nestedContainer(keyedBy: SourceKeys.self, forKey: .source)
                try source.encode("base64", forKey: .type)
                try source.encode(image.mediaType, forKey: .mediaType)
                try source.encode(image.base64, forKey: .data)
            }
            var text = blocks.nestedContainer(keyedBy: BlockKeys.self)
            try text.encode("text", forKey: .type)
            try text.encode(content, forKey: .text)
            if cached { try text.encode(CacheControl(), forKey: .cacheControl) }
        }

        var withoutImageData: Message {
            if let blocks { return Message(role: role, blocks: blocks, text: content) }
            return Message(role: role, content: content,
                           images: images.map { ImageData(mediaType: $0.mediaType, base64: "") }, cached: cached)
        }



        var resultBlocks: (search: Int, other: Int) {
            var search = 0, other = 0
            for block in blocks ?? [] {
                guard case .object(let o) = block, case .string(let type)? = o["type"], type.hasSuffix("_tool_result") else { continue }
                if type == "web_search_tool_result" { search += 1 } else { other += 1 }
            }
            return (search, other)
        }


        var withoutResultData: Message {
            guard let blocks else { return self }
            let kept: [JSONValue] = blocks.map { block in
                guard case .object(let o) = block, case .string(let type)? = o["type"], type.hasSuffix("_tool_result")
                else { return block }
                return .object(["type": .string(type)])
            }
            return Message(role: role, blocks: kept, text: content)
        }
    }





    public struct WebTools: Equatable, Sendable {

        public let searchLimit: Int


        public let fetchLimit: Int

        public let fetchContentTokens: Int

        public init(searchLimit: Int = WebTools.defaultSearchLimit, fetchLimit: Int = 3, fetchContentTokens: Int = 5_000) {
            self.searchLimit = max(1, searchLimit)
            self.fetchLimit = max(1, fetchLimit)
            self.fetchContentTokens = max(1, fetchContentTokens)
        }

        public static let defaultSearchLimit = 5

        public static let searchFeeNanoDollars: Int64 = 10_000_000



        public static let roundLimit = 10




        public static let searchResultTokenBound = 8_000

        public var fetchResultTokenBound: Int { fetchContentTokens + 2_000 }


        public static let roundSlackTokens = 2_000


        var resultTokens: Int { searchLimit * Self.searchResultTokenBound + fetchLimit * fetchResultTokenBound }

        var fee: Int64 { Int64(searchLimit) * Self.searchFeeNanoDollars }


        public var previewLine: String { "açık: en fazla \(searchLimit) arama ve \(fetchLimit) sayfa." }
    }


    public struct Tool: Encodable, Equatable, Sendable {
        public let type: String
        public let name: String
        public let maxUses: Int
        public let allowedCallers: [String]
        public let maxContentTokens: Int?

        enum CodingKeys: String, CodingKey {
            case type, name
            case maxUses = "max_uses"
            case allowedCallers = "allowed_callers"
            case maxContentTokens = "max_content_tokens"
        }
    }





    public static let imageTokenBound = 4_800

    public struct Format: Encodable, Equatable, Sendable {
        public let type = "json_schema"
        public let schema: JSONValue
    }

    public struct OutputConfig: Encodable, Equatable, Sendable {
        public let effort: String
        public let format: Format?
    }

    public let model: String
    public private(set) var maxTokens: Int
    public let system: [SystemBlock]
    public private(set) var messages: [Message]
    public let outputConfig: OutputConfig

    public private(set) var web: WebTools?

    public private(set) var container: String?



    public private(set) var lookTools: [JSONValue]?


    public func looking(with tools: [JSONValue]) -> ClaudeRequest {
        guard web == nil, !tools.isEmpty else { return self }
        var next = self
        next.lookTools = tools
        return next
    }


    public func adding(_ more: [Message]) -> ClaudeRequest {
        var next = self
        next.messages += more
        return next
    }





    func addingRound(_ more: [Message]) -> ClaudeRequest {
        func marked(_ m: Message, _ on: Bool) -> Message {
            guard var blocks = m.blocks, case .object(var last)? = blocks.last else { return m }
            last["cache_control"] = on ? .object(["type": .string("ephemeral")]) : nil
            blocks[blocks.count - 1] = .object(last)
            return Message(role: m.role, blocks: blocks, text: m.content)
        }
        var next = self
        next.messages = messages.map { $0.role == "user" ? marked($0, false) : $0 } + more
        if let end = next.messages.indices.last { next.messages[end] = marked(next.messages[end], true) }
        return next
    }




    func limited(output: Int) -> ClaudeRequest { var r = self; r.maxTokens = min(maxTokens, output); return r }
    func limited(searches: Int, pages: Int) -> ClaudeRequest {
        guard let web else { return self }
        var r = self
        r.web = WebTools(searchLimit: min(web.searchLimit, searches), fetchLimit: min(web.fetchLimit, pages), fetchContentTokens: web.fetchContentTokens)
        return r
    }
    func withoutLooking() -> ClaudeRequest { var r = self; r.lookTools = nil; return r }


    static let bytesPerToken = 2



    var likelyTokens: Int {
        let images = messages.reduce(0) { $0 + $1.images.count } * Self.imageTokenBound, (request, earlier) = counts
        return (request - images) / Self.bytesPerToken + images + earlier
    }



    public private(set) var mustAnswer = false
    func answeringNow() -> ClaudeRequest {
        var next = self
        next.mustAnswer = next.lookTools != nil
        return next
    }


    public var tools: [Tool]? {
        guard let web else { return nil }
        return [Tool(type: "web_search_20260318", name: "web_search", maxUses: web.searchLimit,
                     allowedCallers: ["direct"], maxContentTokens: nil),
                Tool(type: "web_fetch_20260318", name: "web_fetch", maxUses: web.fetchLimit,
                     allowedCallers: ["direct"], maxContentTokens: web.fetchContentTokens)]
    }



    public var sharedData: String { system.dropFirst().map(\.text).joined(separator: "\n\n") }




    enum CodingKeys: String, CodingKey {
        case model, system, messages, tools, container, stream
        case maxTokens = "max_tokens"
        case outputConfig = "output_config"
        case toolChoice = "tool_choice"
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(model, forKey: .model)
        try c.encode(maxTokens, forKey: .maxTokens)
        try c.encode(system, forKey: .system)
        try c.encode(messages, forKey: .messages)
        try c.encode(outputConfig, forKey: .outputConfig)
        if let lookTools { try c.encode(lookTools, forKey: .tools) } else { try c.encodeIfPresent(tools, forKey: .tools) }
        if mustAnswer { try c.encode(["type": "none"], forKey: .toolChoice) }
        try c.encodeIfPresent(container, forKey: .container)
        try c.encode(true, forKey: .stream)
    }





    public init(stableSystem: String, profileSystem: String? = nil, volatileSystem: String, messages: [Message],
                effort: String, maxTokens: Int, schema: JSONValue?, model: CoachModel = .opus, web: WebTools? = nil) {
        self.web = web
        self.container = nil
        self.model = model.rawValue
        self.maxTokens = maxTokens
        var blocks: [SystemBlock] = [SystemBlock(text: stableSystem, cacheControl: CacheControl())]
        if let profileSystem, !profileSystem.isEmpty {
            blocks.append(SystemBlock(text: profileSystem, cacheControl: CacheControl()))
        }
        blocks.append(SystemBlock(text: volatileSystem, cacheControl: nil))
        self.system = blocks
        self.messages = messages
        self.outputConfig = OutputConfig(effort: effort, format: schema.map { Format(schema: $0) })
    }

    public func body() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]




        let text = String(decoding: try encoder.encode(self), as: UTF8.self)
        return Data(text.replacingOccurrences(of: "{\"\(Self.firstMark)", with: "{\"")
            .replacingOccurrences(of: ",\"\(Self.firstMark)", with: ",\"").utf8)
    }


    public static func headers(apiKey: String) -> [(String, String)] {
        [("content-type", "application/json"),
         ("x-api-key", apiKey),
         ("anthropic-version", "2026-10-21")]
    }











    public var maxInputTokens: Int {
        let (request, earlier) = counts
        guard let web else { return request }
        return Self.webTokens(request: request, earlier: earlier, maxTokens: maxTokens, web: web)
    }



    private var counts: (request: Int, earlier: Int) {
        let images = messages.reduce(0) { $0 + $1.images.count }
        let paused = messages.reduce((search: 0, other: 0)) { acc, m in
            let r = m.resultBlocks
            return (acc.search + r.search, acc.other + r.other)
        }
        let counted = images == 0 && paused.search + paused.other == 0 ? self : forCounting


        let body = (try? counted.body()) ?? Data()
        let request = max(body.count, PlainRetry.body(body)?.count ?? 0) + 2_000 + images * Self.imageTokenBound
        let other = max(WebTools.searchResultTokenBound, web?.fetchResultTokenBound ?? 0)
        return (request, paused.search * WebTools.searchResultTokenBound + paused.other * other)
    }



    static func webTokens(request: Int, earlier: Int, maxTokens: Int, web: WebTools) -> Int {
        let round = request + earlier + maxTokens + WebTools.roundSlackTokens
        return WebTools.roundLimit * round + (WebTools.roundLimit - 1) * web.resultTokens
    }





    public static let pausedBytesPerToken = 4





    public func continuationWorstCaseNanoDollars(parts: Int) -> Int64? {
        guard let web, parts > 0 else { return nil }
        let (request, earlier) = counts
        let blocks = parts * (web.searchLimit + web.fetchLimit)
        let other = max(WebTools.searchResultTokenBound, web.fetchResultTokenBound)
        let tokens = Self.webTokens(request: request + parts * Self.pausedBytesPerToken * maxTokens,
                                    earlier: earlier + blocks * other, maxTokens: maxTokens, web: web)
        return worstCase(inputTokens: tokens)
    }

    private var forCounting: ClaudeRequest {
        var copy = self
        copy.messages = messages.map { $0.withoutImageData.withoutResultData }
        return copy
    }



    public func continuing(paused blocks: [JSONValue], text: String, container: String?) -> ClaudeRequest {
        var copy = self
        copy.messages.append(Message(pausedAssistant: blocks, text: text))
        copy.container = container ?? self.container
        return copy
    }


    public var coachModel: CoachModel? { CoachModel(rawValue: model) }


    public var worstCaseNanoDollars: Int64? { worstCase(inputTokens: maxInputTokens) }

    private func worstCase(inputTokens tokens: Int) -> Int64? {
        guard let m = coachModel else { return nil }
        guard let worst = AIUsage.worstCase(inputTokens: tokens, maxOutputTokens: maxTokens,
                                            price: m.price(inputTokens: tokens)) else { return nil }
        guard let web else { return worst }
        let (sum, overflow) = worst.addingReportingOverflow(web.fee)
        return overflow ? nil : sum
    }
}

public enum ClaudeReply: Equatable, Sendable {
    case text(String, model: String, usage: AIUsage)

    case multipleIterations(model: String)

    case refused(model: String, usage: AIUsage)

    case truncated(String, model: String, usage: AIUsage)


    case paused(String, model: String, usage: AIUsage, content: [JSONValue], container: String?)

    case apiError(status: Int, kind: String, message: String)

    private struct Raw: Decodable {
        struct Block: Decodable { let type: String; let text: String? }
        struct Usage: Decodable {
            let input_tokens: Int
            let output_tokens: Int
            let cache_creation_input_tokens: Int?
            let cache_read_input_tokens: Int?
        }
        let model: String
        let content: [Block]
        let stop_reason: String?
        let usage: Usage




        var isDamaged: Bool {
            (stop_reason ?? "").isEmpty || stop_reason == ClaudeReply.damagedStop || content.contains { ($0.type == "text") != ($0.text != nil) }
                || isInterrupted



                || (stop_reason != "tool_use" && content.contains { $0.type == "tool_use" })
        }


        private var isInterrupted: Bool {
            guard let first = content.firstIndex(where: { $0.type == "text" }), let last = content.lastIndex(where: { $0.type == "text" }) else { return false }
            return content[first...last].contains {
                !["text", "thinking", "redacted_thinking", "tool_use", "server_tool_use",
                  "web_search_tool_result", "web_fetch_tool_result"].contains($0.type)
            }
        }
    }

    private struct RawContent: Decodable {
        struct Container: Decodable { let id: String }
        let content: [JSONValue]
        let container: Container?
    }

    private struct RawIterations: Decodable {
        struct U: Decodable { let iterations: JSONValue? }
        let usage: U
    }

    private struct RawError: Decodable {
        struct Detail: Decodable { let type: String; let message: String }
        let error: Detail
    }

    public enum ParseError: Error, Equatable { case unreadable }

    public static func parse(status: Int, data: Data) throws -> ClaudeReply {
        let decoder = JSONDecoder()
        guard (200..<300).contains(status) else {
            if let raw = try? decoder.decode(RawError.self, from: data) {
                return .apiError(status: status, kind: raw.error.type, message: raw.error.message)
            }
            return .apiError(status: status, kind: "unknown", message: "")
        }
        guard let raw = try? decoder.decode(Raw.self, from: data) else { throw ParseError.unreadable }
        switch (try? decoder.decode(RawIterations.self, from: data))?.usage.iterations {
        case nil, .null?: break
        case .array(let list)? where list.count <= 1: break
        default: return .multipleIterations(model: raw.model)
        }
        let usage = AIUsage(input: raw.usage.input_tokens,
                            cacheWrite: raw.usage.cache_creation_input_tokens ?? 0,
                            cacheRead: raw.usage.cache_read_input_tokens ?? 0,
                            output: raw.usage.output_tokens)
        if raw.stop_reason == "refusal" { return .refused(model: raw.model, usage: usage) }
        let text = raw.content.filter { $0.type == "text" }.compactMap(\.text).joined()



        if raw.isDamaged { return .truncated(text, model: raw.model, usage: usage) }
        if raw.stop_reason != "end_turn", raw.stop_reason != "stop_sequence", raw.stop_reason != "pause_turn" { return .truncated(text, model: raw.model, usage: usage) }
        if raw.stop_reason == "pause_turn" {
            guard let paused = try? decoder.decode(RawContent.self, from: data) else { throw ParseError.unreadable }
            return .paused(text, model: raw.model, usage: usage, content: paused.content, container: paused.container?.id)
        }
        return .text(text, model: raw.model, usage: usage)
    }




    static func textBlocks(_ data: Data) -> [String] {
        let blocks = ((try? JSONDecoder().decode(Raw.self, from: data))?.content ?? [])
            .filter { $0.type == "text" }.compactMap(\.text)
        guard blocks.count > 1 else { return blocks }
        var groups: [String] = []
        var closers: [Unicode.Scalar] = []
        var quoted = false, escaped = false
        for block in blocks {


            if closers == ["}"], quoted, !escaped, block.first == "{",
               CoachAnswer.parse(block, alone: true) != nil {
                closers.removeAll()
                quoted = false
            }
            if closers.isEmpty { groups.append(block) }
            else { groups[groups.count - 1].append(block) }
            for scalar in block.unicodeScalars {
                if quoted {
                    if escaped { escaped = false }
                    else if scalar == "\\" { escaped = true }
                    else if scalar == "\"" { quoted = false }
                } else if scalar == "{" { closers.append("}") }
                else if scalar == "[" { closers.append("]") }
                else if !closers.isEmpty {
                    if scalar == "\"" { quoted = true }
                    else if scalar == closers.last { closers.removeLast() }
                }
            }
        }
        return groups
    }

    static let damagedStop = "damaged_on_the_way"

    static func isDamaged(_ data: Data) -> Bool { (try? JSONDecoder().decode(Raw.self, from: data))?.isDamaged == true }



    static func isWhole(_ data: Data) -> Bool { (try? JSONDecoder().decode(Raw.self, from: data)).map { !$0.isDamaged } ?? false }


    static func isCacheCounted(_ data: Data) -> Bool {
        guard let usage = (try? JSONDecoder().decode(Raw.self, from: data))?.usage else { return false }
        return usage.cache_creation_input_tokens != nil && usage.cache_read_input_tokens != nil
    }
    static func isEmpty(_ data: Data) -> Bool { (try? JSONDecoder().decode(Raw.self, from: data))?.content.isEmpty == true }
    static func isTokenLimit(_ data: Data) -> Bool { (try? JSONDecoder().decode(Raw.self, from: data))?.stop_reason == "max_tokens" }

    public var usage: AIUsage? {
        switch self {
        case .text(_, _, let u), .refused(_, let u), .truncated(_, _, let u), .paused(_, _, let u, _, _): return u
        case .apiError, .multipleIterations: return nil
        }
    }

    public var model: String? {
        switch self {
        case .text(_, let m, _), .refused(let m, _), .truncated(_, let m, _), .multipleIterations(let m),
             .paused(_, let m, _, _, _): return m
        case .apiError: return nil
        }
    }




    public struct WebUse: Equatable, Sendable {
        public var searches: Int
        public var fetches: Int
        public var usedTools: Bool
        public var sources: [Source]

        public struct Source: Equatable, Sendable {
            public let title: String
            public let url: String
        }

        public static let none = WebUse(searches: 0, fetches: 0, usedTools: false, sources: [])
    }

    private struct RawWeb: Decodable {
        struct Citation: Decodable { let url: String?; let title: String? }
        struct Block: Decodable {
            let type: String; let citations: [Citation]?
            let name: String?; let id: String?; let tool_use_id: String?; let content: JSONValue?

            var isError: Bool {
                guard case .object(let o)? = content, case .string(let kind)? = o["type"] else { return false }
                return kind.hasSuffix("_error")
            }
        }
        struct Tools: Decodable { let web_search_requests: Int?; let web_fetch_requests: Int? }
        struct Usage: Decodable { let server_tool_use: Tools? }
        let content: [Block]
        let usage: Usage
    }




    public static func webUse(_ data: Data, isWebOffered: Bool = false) -> WebUse? {
        guard let raw = try? JSONDecoder().decode(RawWeb.self, from: data) else { return nil }
        let results = raw.content.filter { $0.type == "web_search_tool_result" }
        let found = results.filter { !$0.isError }.count
        let counted = raw.usage.server_tool_use?.web_search_requests
        if counted == nil {
            let answered = Set(results.compactMap(\.tool_use_id))
            let isOpen = raw.content.contains { $0.type == "server_tool_use" && $0.name != "web_fetch" && !answered.contains($0.id ?? "") }

            guard found == 0, !isOpen, !(isWebOffered && isDamaged(data)) else { return nil }
        }
        let searches = counted ?? 0

        let fetches = raw.usage.server_tool_use?.web_fetch_requests ?? raw.content.filter { $0.type == "web_fetch_tool_result" }.count


        guard searches >= found, (0...AIUsage.maximumTokens).contains(searches), (0...AIUsage.maximumTokens).contains(fetches) else { return nil }
        let toolTypes: Set<String> = ["server_tool_use", "web_search_tool_result", "web_fetch_tool_result"]
        var sources: [WebUse.Source] = []
        var seen = Set<String>()
        for block in raw.content where block.type == "text" {
            for c in block.citations ?? [] {
                guard let url = c.url, url.hasPrefix("https://") || url.hasPrefix("http://"), !seen.contains(url) else { continue }
                seen.insert(url)
                let title = (c.title?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 } ?? url
                sources.append(.init(title: title, url: url))
            }
        }
        return WebUse(searches: searches, fetches: fetches,
                      usedTools: searches > 0 || fetches > 0 || raw.content.contains { toolTypes.contains($0.type) },
                      sources: sources)
    }
}
