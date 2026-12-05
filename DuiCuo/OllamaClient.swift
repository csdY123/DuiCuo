import Foundation

enum AnalysisSettings {
    static let defaultBaseURL = "https://api.csdapp.cn"
    static let defaultModel = "qwen3.8:27b"
    private static let retiredLocalURL = "http://127.0.0.1:11434"

    static var defaultToken: String {
        let fromEnvironment = ProcessInfo.processInfo.environment["ANALYSIS_TOKEN"] ?? ""
        let raw = fromEnvironment.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? (Bundle.main.object(forInfoDictionaryKey: "AnalysisToken") as? String ?? "")
            : fromEnvironment
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains("$(") else { return "" }
        return trimmed
    }

    static var baseURL: String {
        let stored = UserDefaults.standard.string(forKey: "ollama.baseURL") ?? ""
        let trimmed = stored.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed == retiredLocalURL { return defaultBaseURL }
        return trimmed
    }

    static var model: String {
        let stored = UserDefaults.standard.string(forKey: "ollama.model") ?? defaultModel
        let trimmed = stored.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? defaultModel : trimmed
    }

    static var token: String {
        let stored = UserDefaults.standard.string(forKey: "ollama.token") ?? ""
        let trimmed = stored.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? defaultToken : trimmed
    }

    static var endpoint: URL? {
        guard let url = URL(string: baseURL), let scheme = url.scheme?.lowercased() else { return nil }
        guard scheme == "http" || scheme == "https", url.host != nil else { return nil }
        return url
    }
}

enum AnalysisError: LocalizedError {
    case badEndpoint
    case unreachable(String)
    case server(String)
    case emptyReply
    case badJSON

    var errorDescription: String? {
        switch self {
        case .badEndpoint:
            return "分析地址无效。留空会使用公网服务，也可以改成别的 http 或 https 地址。"
        case .unreachable(let address):
            return "连不上 \(address)。电脑上的模型服务没有在这个地址接受连接，手机访问不了只开在 127.0.0.1 的服务。"
        case .server(let message):
            return message
        case .emptyReply:
            return "模型没有返回内容。"
        case .badJSON:
            return "模型返回的不是可用的分析报告，这次没有记分。"
        }
    }
}

enum OllamaClient {
    private static let dimensionCatalog: [(id: String, title: String)] = [
        ("clarity", "表达清晰"),
        ("response", "回应对方"),
        ("emotion", "情绪稳定"),
        ("respect", "尊重边界"),
        ("action", "协商行动"),
        ("repair", "修复意愿")
    ]

    static func analyze(_ conversation: Conversation) async throws -> ReviewReport {
        guard let root = AnalysisSettings.endpoint else { throw AnalysisError.badEndpoint }
        try await ensureReachable()
        let transcript = transcript(for: conversation)
        let body = ChatRequest(
            model: AnalysisSettings.model,
            messages: [
                ChatMessageBody(role: "system", content: systemPrompt),
                ChatMessageBody(role: "user", content: transcript)
            ]
        )
        let raw = try await postChat(root: root, body: body)
        return try decodeReport(raw, conversation: conversation)
    }

    static func ensureReachable() async throws {
        guard let root = AnalysisSettings.endpoint else { throw AnalysisError.badEndpoint }
        _ = try await get(joined(root, "api", "version"), timeout: 5)
    }

    static func probe() async throws -> ProbeResult {
        guard let root = AnalysisSettings.endpoint else { throw AnalysisError.badEndpoint }
        let version = try await get(joined(root, "api", "version"))
        let tags = try await get(joined(root, "api", "tags"))
        let versionName = (try? JSONDecoder().decode(VersionBody.self, from: version).version) ?? "unknown"
        let names = (try? JSONDecoder().decode(TagsBody.self, from: tags).models.map(\.name)) ?? []
        return ProbeResult(version: versionName, models: names)
    }

    static func transcript(for conversation: Conversation) -> String {
        let lines = conversation.messages.filter { !$0.isBlank }.enumerated().map { index, message in
            "\(index + 1). \(message.speaker.displayName)：\(message.lineForAnalysis)"
        }
        return """
        标题：\(conversation.title)
        条数：\(lines.count)

        \(lines.joined(separator: "\n"))
        """
    }

    private static func postChat(root: URL, body: ChatRequest) async throws -> String {
        var request = URLRequest(url: joined(root, "api", "chat"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        authorize(&request)
        request.timeoutInterval = 180
        request.httpBody = try JSONEncoder().encode(body)
        let (data, response) = try await send(request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            let detail = String(data: data, encoding: .utf8) ?? ""
            throw AnalysisError.server(serverMessage(detail, status: http.statusCode))
        }
        guard let decoded = try? JSONDecoder().decode(ChatResponse.self, from: data) else {
            throw AnalysisError.emptyReply
        }
        let content = decoded.message.content?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if content.isEmpty { throw AnalysisError.emptyReply }
        return content
    }

    private static func get(_ url: URL, timeout: TimeInterval = 8) async throws -> Data {
        var request = URLRequest(url: url)
        authorize(&request)
        request.timeoutInterval = timeout
        let (data, response) = try await send(request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw AnalysisError.server("模型服务返回 \(http.statusCode)。")
        }
        return data
    }

    private static func authorize(_ request: inout URLRequest) {
        let token = AnalysisSettings.token
        guard !token.isEmpty else { return }
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
    }

    private static func send(_ request: URLRequest) async throws -> (Data, URLResponse) {
        do {
            return try await URLSession.shared.data(for: request)
        } catch let error as AnalysisError {
            throw error
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch {
            let address = request.url?.absoluteString ?? AnalysisSettings.baseURL
            throw AnalysisError.unreachable(address)
        }
    }

    private static func serverMessage(_ body: String, status: Int) -> String {
        if let data = body.data(using: .utf8),
           let payload = try? JSONDecoder().decode(ErrorBody.self, from: data),
           !payload.error.isEmpty {
            if payload.error.localizedCaseInsensitiveContains("not found") {
                return "模型 \(AnalysisSettings.model) 不在本机列表里。请在设置里改成已安装的名称。"
            }
            return payload.error
        }
        return "模型服务返回 \(status)。"
    }

    private static func decodeReport(_ raw: String, conversation: Conversation) throws -> ReviewReport {
        let cleaned = stripFence(raw)
        guard let data = cleaned.data(using: .utf8),
              let payload = try? JSONDecoder().decode(ModelReport.self, from: data) else {
            throw AnalysisError.badJSON
        }
        let kept = conversation.messages.filter { !$0.isBlank }
        guard kept.count >= 2, let first = kept.first, let last = kept.last else {
            throw AnalysisError.badJSON
        }
        let title = trimmed(payload.title, fallback: conversation.title, limit: 24)
        return ReviewReport(
            id: UUID(),
            title: title,
            createdAt: Date(),
            conversation: conversation,
            isSample: false,
            turningPoint: turningPoint(payload.turningPoint, messages: kept, first: first, last: last),
            myReview: party(payload.myReview, speaker: .me),
            theirReview: party(payload.theirReview, speaker: .other),
            notes: notes(payload.notes, messages: kept),
            nextTime: NextTimeAdvice(
                mine: trimmed(payload.nextTime?.mine, fallback: "模型没有给出你这边的下一句。", limit: 400),
                theirs: trimmed(payload.nextTime?.theirs, fallback: "模型没有给出对方可以怎么接。", limit: 400),
                agreement: trimmed(payload.nextTime?.agreement, fallback: "模型没有给出可以一起约定的事。", limit: 400)
            ),
            moves: moves(payload.moves, messages: kept),
            cycle: cycle(payload.cycle, messages: kept),
            readings: readings(payload.readings, messages: kept)
        )
    }

    private static func joined(_ root: URL, _ parts: String...) -> URL {
        parts.reduce(root) { $0.appending(path: $1) }
    }

    private static func turningPoint(
        _ turn: ModelTurn?,
        messages: [ChatMessage],
        first: ChatMessage,
        last: ChatMessage
    ) -> TurningPoint {
        let before = message(at: turn?.beforeIndex?.value, in: messages)
        let after = message(at: turn?.afterIndex?.value, in: messages)
        let beforeID = before?.id ?? first.id
        var afterID = after?.id ?? last.id
        if afterID == beforeID {
            afterID = messages.first { $0.id != beforeID }?.id ?? last.id
        }
        return TurningPoint(
            beforeMessageID: beforeID,
            afterMessageID: afterID,
            explanation: trimmed(turn?.explanation, fallback: "模型没有说明转折出现在哪一句。", limit: 500)
        )
    }

    private static func party(_ party: ModelParty?, speaker: Speaker) -> PartyReview {
        let returned = party?.dimensions ?? []
        let dimensions = dimensionCatalog.map { item in
            let match = returned.first {
                $0.id == item.id || $0.title == item.title
            }
            return DimensionScore(
                id: "\(speaker.rawValue)-\(item.id)",
                title: item.title,
                value: match?.score?.resolved ?? .insufficient,
                reason: trimmed(match?.reason, fallback: "模型没有给出这一维的依据。", limit: 400)
            )
        }
        return PartyReview(
            speaker: speaker,
            dimensions: dimensions,
            didWell: trimmed(party?.didWell, fallback: "模型没有写出做得好的地方。", limit: 500),
            couldAdjust: trimmed(party?.couldAdjust, fallback: "模型没有写出可以调整的地方。", limit: 500)
        )
    }

    private static func moves(_ moves: [ModelMove]?, messages: [ChatMessage]) -> [ConflictMove] {
        var seen = Set<UUID>()
        return (moves ?? []).prefix(8).compactMap { item in
            guard let kind = moveKind(item.kind),
                  let message = message(at: item.index?.value, in: messages),
                  seen.insert(message.id).inserted else {
                return nil
            }
            return ConflictMove(
                id: UUID(),
                messageID: message.id,
                kind: kind,
                note: trimmed(item.note, fallback: "模型没有说明这句在做什么。", limit: 300),
                received: kind == .repair ? item.received?.value : nil
            )
        }
    }

    private static func cycle(_ cycle: ModelCycle?, messages: [ChatMessage]) -> PursuitCycle {
        let turns = (cycle?.turns ?? []).prefix(6).compactMap { item -> CycleTurn? in
            guard let role = cycleRole(item.role),
                  let message = message(at: item.index?.value, in: messages) else {
                return nil
            }
            return CycleTurn(id: UUID(), messageID: message.id, role: role)
        }
        return PursuitCycle(
            summary: trimmed(cycle?.summary, fallback: "这段看不出稳定的追和躲。", limit: 500),
            pursuer: speaker(cycle?.pursuer),
            withdrawer: speaker(cycle?.withdrawer),
            turns: turns
        )
    }

    private static func readings(_ readings: [ModelReading]?, messages: [ChatMessage]) -> [LineReading] {
        var seen = Set<UUID>()
        return (readings ?? []).prefix(4).compactMap { item in
            guard let message = message(at: item.index?.value, in: messages),
                  seen.insert(message.id).inserted else {
                return nil
            }
            return LineReading(
                id: UUID(),
                messageID: message.id,
                observation: trimmed(item.observation, fallback: "原文没说。", limit: 300),
                feeling: trimmed(item.feeling, fallback: "原文没说。", limit: 300),
                need: trimmed(item.need, fallback: "原文没说。", limit: 300),
                request: trimmed(item.request, fallback: "原文没说。", limit: 300)
            )
        }
    }

    private static func moveKind(_ raw: String?) -> ConflictMoveKind? {
        switch raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "criticism": return .criticism
        case "contempt": return .contempt
        case "defensiveness": return .defensiveness
        case "stonewalling": return .stonewalling
        case "repair": return .repair
        default: return nil
        }
    }

    private static func cycleRole(_ raw: String?) -> CycleRole? {
        switch raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "pursue", "demand": return .pursue
        case "withdraw": return .withdraw
        default: return nil
        }
    }

    private static func speaker(_ raw: String?) -> Speaker? {
        switch raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "me": return .me
        case "other": return .other
        default: return nil
        }
    }

    private static func notes(_ notes: [ModelNote]?, messages: [ChatMessage]) -> [MessageNote] {
        var seen = Set<UUID>()
        return (notes ?? []).compactMap { note in
            guard let message = message(at: note.index?.value, in: messages), seen.insert(message.id).inserted else {
                return nil
            }
            let tag = trimmed(note.tag, fallback: "这一句", limit: 12)
            let impact = trimmed(note.impact, fallback: "模型没有说明这句的影响。", limit: 400)
            let rewrite = trimmed(note.rewrite, fallback: "模型没有给出替代表达。", limit: 400)
            return MessageNote(id: UUID(), messageID: message.id, tag: tag, impact: impact, rewrite: rewrite)
        }
    }

    private static func message(at index: Int?, in messages: [ChatMessage]) -> ChatMessage? {
        guard let index, index >= 1, index <= messages.count else { return nil }
        return messages[index - 1]
    }

    private static func trimmed(_ value: String?, fallback: String, limit: Int) -> String {
        let text = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if text.isEmpty { return fallback }
        return String(text.prefix(limit))
    }

    private static func stripFence(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("```") {
            text = text.replacingOccurrences(of: "```json", with: "")
            text = text.replacingOccurrences(of: "```", with: "")
            text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}") {
            text = String(text[start...end])
        }
        return text
    }

    private static var systemPrompt: String {
        """
        你是聊天复盘编辑。只根据用户给出的编号原文做判断，不要编造没出现的话，不要站队骂人。
        不要下人格结论，不要写依恋类型、大五人格或人格障碍。分数只评价这一段里的行为。
        只输出一个 JSON 对象，不要 Markdown。
        索引从 1 开始，必须对应用户原文的编号。
        score 只能是 1 到 5 的整数；依据不够就用 null。
        双方都要覆盖这六维：clarity 表达清晰，response 回应对方，emotion 情绪稳定，respect 尊重边界，action 协商行动，repair 修复意愿。
        moves 最多 8 条，只标原文里真的出现的句子。kind 只能是 criticism 指责人品、contempt 轻蔑、defensiveness 辩解、stonewalling 关掉、repair 修复。repair 才填 received：下一句接住了就是 true，没接住就是 false，其他 kind 的 received 用 null。
        cycle 看谁在加长、追问、要求谈，谁在变短、岔开、退出。pursuer 和 withdrawer 只能是 me 或 other。没有这个循环就让 turns 为空，summary 写明看不出来。turns 最多 6 条，role 只能是 pursue 或 withdraw。
        readings 最多 4 条，只拆真正改变走向的句子。observation 是能核对的事实，feeling 是这句话表达出的感受，need 是话底下要的东西，request 是可以执行的请求。原文没说的字段写“原文没说”。
        notes 最多 8 条，只写真正改变走向的句子。图片只按文字里的 [图片] 和引用描述，不要假装看见了画面。
        JSON 形状：
        {"title":"12字内","turningPoint":{"beforeIndex":1,"afterIndex":2,"explanation":""},"myReview":{"dimensions":[{"id":"clarity","title":"表达清晰","score":3,"reason":""}],"didWell":"","couldAdjust":""},"theirReview":{"dimensions":[],"didWell":"","couldAdjust":""},"moves":[{"index":1,"kind":"criticism","note":"","received":null}],"cycle":{"summary":"","pursuer":"me","withdrawer":"other","turns":[{"index":1,"role":"pursue"}]},"readings":[{"index":1,"observation":"","feeling":"","need":"","request":""}],"notes":[{"index":1,"tag":"四字内","impact":"","rewrite":""}],"nextTime":{"mine":"","theirs":"","agreement":""}}
        """
    }
}

struct ProbeResult {
    var version: String
    var models: [String]
}

private struct ChatRequest: Encodable {
    var model: String
    var stream = false
    var format = "json"
    var think = false
    var messages: [ChatMessageBody]
    var options = ChatOptions()
}

private struct ChatMessageBody: Encodable {
    var role: String
    var content: String
}

private struct ChatOptions: Encodable {
        var temperature = 0.2
        var num_predict = 6144
    }

private struct ChatResponse: Decodable {
    struct Message: Decodable {
        var content: String?
    }
    var message: Message
}

private struct VersionBody: Decodable {
    var version: String
}

private struct TagsBody: Decodable {
    struct Model: Decodable {
        var name: String
    }
    var models: [Model]
}

private struct ErrorBody: Decodable {
    var error: String
}

private struct ModelReport: Decodable {
    var title: String?
    var turningPoint: ModelTurn?
    var myReview: ModelParty?
    var theirReview: ModelParty?
    var notes: [ModelNote]?
    var moves: [ModelMove]?
    var cycle: ModelCycle?
    var readings: [ModelReading]?
    var nextTime: ModelNext?
}

private struct ModelMove: Decodable {
    var index: FlexibleInt?
    var kind: String?
    var note: String?
    var received: FlexibleBool?
}

private struct ModelCycle: Decodable {
    var summary: String?
    var pursuer: String?
    var withdrawer: String?
    var turns: [ModelCycleTurn]?
}

private struct ModelCycleTurn: Decodable {
    var index: FlexibleInt?
    var role: String?
}

private struct ModelReading: Decodable {
    var index: FlexibleInt?
    var observation: String?
    var feeling: String?
    var need: String?
    var request: String?
}

private struct FlexibleBool: Decodable {
    var value: Bool?

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            value = nil
        } else if let flag = try? container.decode(Bool.self) {
            value = flag
        } else if let text = try? container.decode(String.self) {
            switch text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
            case "true", "yes", "1": value = true
            case "false", "no", "0": value = false
            default: value = nil
            }
        } else {
            value = nil
        }
    }
}

private struct ModelTurn: Decodable {
    var beforeIndex: FlexibleInt?
    var afterIndex: FlexibleInt?
    var explanation: String?
}

private struct ModelParty: Decodable {
    var dimensions: [ModelDimension]?
    var didWell: String?
    var couldAdjust: String?
}

private struct ModelDimension: Decodable {
    var id: String?
    var title: String?
    var score: FlexibleScore?
    var reason: String?
}

private struct FlexibleScore: Decodable {
    var resolved: ScoreValue

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            resolved = .insufficient
        } else if let number = try? container.decode(Int.self), (1...5).contains(number) {
            resolved = .points(number)
        } else if let number = try? container.decode(Double.self), (1...5).contains(Int(number)) {
            resolved = .points(Int(number))
        } else if let text = try? container.decode(String.self),
                  let number = Int(text), (1...5).contains(number) {
            resolved = .points(number)
        } else {
            resolved = .insufficient
        }
    }
}

private struct ModelNote: Decodable {
    var index: FlexibleInt?
    var tag: String?
    var impact: String?
    var rewrite: String?
}

private struct FlexibleInt: Decodable {
    var value: Int?

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            value = nil
        } else if let number = try? container.decode(Int.self) {
            value = number
        } else if let number = try? container.decode(Double.self) {
            value = Int(number)
        } else if let text = try? container.decode(String.self) {
            value = Int(text.trimmingCharacters(in: .whitespacesAndNewlines))
        } else {
            value = nil
        }
    }
}

private struct ModelNext: Decodable {
    var mine: String?
    var theirs: String?
    var agreement: String?
}
