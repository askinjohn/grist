import Foundation

class OllamaClient: @unchecked Sendable {
    static let shared = OllamaClient()
    
    private init() {}

    // MARK: - Role resolution (ai-config.json)

    /// Resolve endpoint for a logical role (chat, enhance, embed, …).
    @MainActor
    private func endpoint(for role: AIRole, modelOverride: String? = nil) -> ResolvedAIEndpoint {
        AIConfigManager.shared.resolve(role: role, modelOverride: modelOverride)
    }

    /// Fallback when not on MainActor — read file synchronously (rare).
    private func endpointSync(for role: AIRole, modelOverride: String? = nil) -> ResolvedAIEndpoint {
        if Thread.isMainThread {
            return MainActor.assumeIsolated {
                AIConfigManager.shared.resolve(role: role, modelOverride: modelOverride)
            }
        }
        return DispatchQueue.main.sync {
            AIConfigManager.shared.resolve(role: role, modelOverride: modelOverride)
        }
    }

    // Legacy helpers (tests / getModels without role)
    private var legacyIsOllama: Bool {
        (UserDefaults.standard.string(forKey: "aiProviderType") ?? "Ollama") == "Ollama"
    }
    private var ollamaBaseURL: String {
        UserDefaults.standard.string(forKey: "OllamaURL") ?? "http://127.0.0.1:11434"
    }
    private var openAIBaseURL: String {
        UserDefaults.standard.string(forKey: "openAIBaseURL") ?? "https://api.openai.com/v1"
    }
    private var openAIAPIKey: String {
        UserDefaults.standard.string(forKey: "openAIAPIKey") ?? ""
    }
    private var openAIModel: String {
        UserDefaults.standard.string(forKey: "openAIModel") ?? "gpt-4o"
    }
    
    // MARK: - Shared Structs
    struct OllamaChatMessage: Codable {
        let role: String
        let content: String
        var toolCalls: [AgentToolCall]?
        var toolCallID: String?
        var name: String?

        init(role: String, content: String, toolCalls: [AgentToolCall]? = nil, toolCallID: String? = nil, name: String? = nil) {
            self.role = role
            self.content = content
            self.toolCalls = toolCalls
            self.toolCallID = toolCallID
            self.name = name
        }

        enum CodingKeys: String, CodingKey {
            case role, content, name
            case toolCalls = "tool_calls"
            case toolCallID = "tool_call_id"
        }
    }

    struct AgentToolCall: Codable {
        struct Function: Codable {
            let name: String
            let arguments: JSONValue
        }
        let id: String?
        let type: String?
        let function: Function
    }

    enum JSONValue: Codable {
        case object([String: JSONValue]), array([JSONValue]), string(String), number(Double), bool(Bool), null
        init(from decoder: Decoder) throws {
            let c = try decoder.singleValueContainer()
            if c.decodeNil() { self = .null }
            else if let v = try? c.decode(Bool.self) { self = .bool(v) }
            else if let v = try? c.decode(Double.self) { self = .number(v) }
            else if let v = try? c.decode(String.self) { self = .string(v) }
            else if let v = try? c.decode([String: JSONValue].self) { self = .object(v) }
            else { self = .array(try c.decode([JSONValue].self)) }
        }
        func encode(to encoder: Encoder) throws {
            var c = encoder.singleValueContainer()
            switch self {
            case .object(let v): try c.encode(v)
            case .array(let v): try c.encode(v)
            case .string(let v): try c.encode(v)
            case .number(let v): try c.encode(v)
            case .bool(let v): try c.encode(v)
            case .null: try c.encodeNil()
            }
        }
        var dictionary: [String: JSONValue]? {
            if case .object(let value) = self { return value }
            if case .string(let text) = self, let data = text.data(using: .utf8),
               let value = try? JSONDecoder().decode(JSONValue.self, from: data), case .object(let dict) = value { return dict }
            return nil
        }
        var stringValue: String? { if case .string(let value) = self { return value }; return nil }
    }

    struct AgentTool: Encodable {
        struct Function: Encodable {
            let name: String
            let description: String
            let parameters: JSONValue
        }
        let type = "function"
        let function: Function
    }

    private struct AgentChatRequest: Encodable {
        let model: String
        let messages: [OllamaAgentMessage]
        let tools: [AgentTool]
        let stream = false
    }

    /// Ollama uses `tool_name` for tool replies; OpenAI uses `name` and `tool_call_id`.
    struct OllamaAgentMessage: Encodable {
        let role: String
        let content: String
        let toolCalls: [AgentToolCall]?
        let toolName: String?
        enum CodingKeys: String, CodingKey {
            case role, content
            case toolCalls = "tool_calls"
            case toolName = "tool_name"
        }
        init(_ message: OllamaChatMessage) {
            role = message.role
            content = message.content
            toolCalls = message.toolCalls
            toolName = message.role == "tool" ? message.name : nil
        }
    }

    private struct OpenAIAgentChatRequest: Encodable {
        let model: String
        let messages: [OllamaChatMessage]
        let tools: [AgentTool]
        let toolChoice = "auto"
        let stream = false
        enum CodingKeys: String, CodingKey { case model, messages, tools, stream; case toolChoice = "tool_choice" }
    }
    
    // MARK: - Ollama Structs
    struct OllamaRequest: Encodable {
        let model: String
        let prompt: String
        let stream: Bool
    }
    struct OllamaResponse: Decodable {
        let response: String
        let totalDuration: Int64?
        let loadDuration: Int64?
        let promptEvalCount: Int?
        let promptEvalDuration: Int64?
        let evalCount: Int?
        let evalDuration: Int64?

        enum CodingKeys: String, CodingKey {
            case response
            case totalDuration = "total_duration"
            case loadDuration = "load_duration"
            case promptEvalCount = "prompt_eval_count"
            case promptEvalDuration = "prompt_eval_duration"
            case evalCount = "eval_count"
            case evalDuration = "eval_duration"
        }
    }
    struct OllamaChatRequest: Encodable {
        let model: String
        let messages: [OllamaChatMessage]
        let stream: Bool
    }
    struct OllamaChatResponse: Decodable {
        let message: OllamaChatMessage
    }
    struct OllamaEmbeddingRequest: Encodable {
        let model: String
        let prompt: String
    }
    struct OllamaEmbeddingResponse: Decodable {
        let embedding: [Double]
    }
    struct OllamaTagsResponse: Decodable {
        let models: [OllamaModel]
    }
    struct OllamaModel: Decodable {
        let name: String
    }
    
    // MARK: - OpenAI Structs
    struct OpenAIChatRequest: Encodable {
        let model: String
        let messages: [OllamaChatMessage]
        let stream: Bool
    }
    struct OpenAIChatResponse: Decodable {
        struct Choice: Decodable {
            let message: OllamaChatMessage
        }
        let choices: [Choice]
    }
    struct OpenAIModelsResponse: Decodable {
        struct ModelInfo: Decodable {
            let id: String
        }
        let data: [ModelInfo]
    }
    struct OpenAIEmbeddingRequest: Encodable {
        let model: String
        let input: String
    }
    struct OpenAIEmbeddingResponse: Decodable {
        struct EmbeddingData: Decodable {
            let embedding: [Double]
        }
        let data: [EmbeddingData]
    }
    
    // MARK: - Methods
    
    func getModels() async throws -> [String] {
        // Prefer models from local Ollama when available; also surface configured role models.
        var names = Set<String>()
        let ep = endpointSync(for: .chat)
        if ep.isOllama || legacyIsOllama {
            let base = ep.isOllama ? ep.backend.baseURL : ollamaBaseURL
            if let url = URL(string: "\(base)/api/tags") {
                var request = URLRequest(url: url)
                request.httpMethod = "GET"
                request.timeoutInterval = 10
                if let (data, response) = try? await URLSession.shared.data(for: request),
                   let http = response as? HTTPURLResponse, http.statusCode == 200,
                   let tags = try? JSONDecoder().decode(OllamaTagsResponse.self, from: data) {
                    tags.models.forEach { names.insert($0.name) }
                }
            }
        }
        // Include every role’s configured model name so pickers always show them
        await MainActor.run {
            for role in AIRole.allCases {
                names.insert(AIConfigManager.shared.modelName(for: role))
            }
        }
        if names.isEmpty {
            return [ep.model, "gemma2:2b", "nomic-embed-text"]
        }
        return names.sorted()
    }
    
    /// Result of a single enhance call: summary body + optional title (one model round-trip).
    struct EnhanceResult {
        var title: String?
        var summary: String
    }

    struct OrganizeResult: Sendable {
        var title: String?
        var folder: String?
    }

    /// One call: TITLE + FOLDER for auto-organize (no full summary).
    func organizeMetadata(
        content: String,
        kind: String,
        existingFolders: [String],
        needsTitle: Bool,
        needsFolder: Bool,
        model: String
    ) async throws -> OrganizeResult {
        let snippet = String(content.prefix(2500))
        let folderList = existingFolders.isEmpty
            ? "(none yet — invent a short 1–3 word folder if useful)"
            : existingFolders.sorted().joined(separator: ", ")

        var rules: [String] = []
        if needsTitle {
            rules.append("TITLE: <max 8 words, no quotes>")
        } else {
            rules.append("TITLE: KEEP")
        }
        if needsFolder {
            rules.append("FOLDER: <exact existing folder name if it fits, OR a new short 1–3 word name, OR NONE>")
        } else {
            rules.append("FOLDER: KEEP")
        }

        let prompt = """
        Item type: \(kind)
        Existing folders: [\(folderList)]

        Output EXACTLY two lines (no markdown, no extra text):
        \(rules.joined(separator: "\n"))

        Prefer an existing folder name when it fits. Use NONE if none fits.
        Content:
        \(snippet)
        """

        let raw = try await generateText(prompt: prompt, model: model, role: .organize, timeout: 60)
        return Self.parseOrganizeOutput(raw, needsTitle: needsTitle, needsFolder: needsFolder)
    }

    static func parseOrganizeOutput(_ raw: String, needsTitle: Bool, needsFolder: Bool) -> OrganizeResult {
        var title: String? = nil
        var folder: String? = nil
        for line in raw.components(separatedBy: .newlines) {
            let t = line.trimmingCharacters(in: .whitespaces)
            if let r = t.range(of: #"^TITLE\s*:\s*"#, options: [.regularExpression, .caseInsensitive]) {
                let v = cleanTitle(String(t[r.upperBound...]))
                if needsTitle, !v.isEmpty, v.uppercased() != "KEEP" {
                    title = v
                }
            } else if let r = t.range(of: #"^FOLDER\s*:\s*"#, options: [.regularExpression, .caseInsensitive]) {
                var v = String(t[r.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
                v = v.trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
                if needsFolder, !v.isEmpty {
                    let upper = v.uppercased()
                    if upper != "KEEP" && upper != "NONE" && upper != "N/A" && upper != "UNFILED" {
                        // Normalize length
                        if v.count > 40 { v = String(v.prefix(40)) }
                        folder = v
                    }
                }
            }
        }
        return OrganizeResult(title: title, folder: folder)
    }

    /// Short human title only — used when enhance is skipped (e.g. Auto off).
    func suggestTitle(content: String, kind: String = "meeting", model: String) async throws -> String {
        let snippet = String(content.prefix(2500))
        let prompt = """
        Write a title for this \(kind) (max 8 words).
        Output only the title — no quotes, no period, no "Title:" prefix.

        Content:
        \(snippet)
        """
        let raw = try await generateText(prompt: prompt, model: model, role: .title, timeout: 45)
        return Self.cleanTitle(raw)
    }

    private static func cleanTitle(_ raw: String) -> String {
        var t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        t = t.replacingOccurrences(of: "^\"|\"$", with: "", options: .regularExpression)
        t = t.replacingOccurrences(of: "^'|'$", with: "", options: .regularExpression)
        if let range = t.range(of: #"^(Title|Meeting|Note)\s*:\s*"#, options: [.regularExpression, .caseInsensitive]) {
            t = String(t[range.upperBound...])
        }
        if let nl = t.firstIndex(of: "\n") {
            t = String(t[..<nl])
        }
        t = t.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.count > 80 { t = String(t.prefix(77)) + "…" }
        return t
    }

    /// Parse `TITLE: …` + summary body from a single model response.
    static func parseEnhanceOutput(_ raw: String) -> EnhanceResult {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let lines = text.components(separatedBy: .newlines)
        guard let first = lines.first else {
            return EnhanceResult(title: nil, summary: text)
        }
        let trimmedFirst = first.trimmingCharacters(in: .whitespaces)
        // TITLE: foo   or   Title: foo
        if let range = trimmedFirst.range(of: #"^TITLE\s*:\s*"#, options: [.regularExpression, .caseInsensitive]) {
            let title = cleanTitle(String(trimmedFirst[range.upperBound...]))
            let rest = lines.dropFirst().joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            // Drop a blank line after TITLE if present
            return EnhanceResult(title: title.isEmpty ? nil : title, summary: rest)
        }
        // Fallback: first markdown H1 as title
        if trimmedFirst.hasPrefix("# ") {
            let title = cleanTitle(String(trimmedFirst.dropFirst(2)))
            let rest = lines.dropFirst().joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            return EnhanceResult(title: title.isEmpty ? nil : title, summary: rest.isEmpty ? text : rest)
        }
        return EnhanceResult(title: nil, summary: text)
    }

    private func generateText(
        prompt: String,
        model: String,
        role: AIRole = .enhance,
        timeout: TimeInterval
    ) async throws -> String {
        let ep = endpointSync(for: role, modelOverride: model)
        let useModel = ep.model
        QuernLog.log("[OllamaClient] generate role=\(role.rawValue) backend=\(ep.backendName) model=\(useModel) promptChars=\(prompt.count) timeout=\(Int(timeout))s")

        if ep.isOllama {
            let url = URL(string: "\(ep.backend.baseURL)/api/generate")!
            let payload = OllamaRequest(model: useModel, prompt: prompt, stream: false)
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONEncoder().encode(payload)
            request.timeoutInterval = timeout
            let t0 = Date()
            let (data, response) = try await perform(request, timeout: timeout)
            let elapsed = Date().timeIntervalSince(t0)
            guard let httpResponse = response as? HTTPURLResponse else {
                QuernLog.log("[OllamaClient] generate FAILED no HTTP response after \(String(format: "%.1f", elapsed))s")
                throw NSError(domain: "OllamaClient", code: 1, userInfo: [NSLocalizedDescriptionKey: "Failed to connect to Ollama at \(ep.backend.baseURL)."])
            }
            guard httpResponse.statusCode == 200 else {
                let body = String(data: data, encoding: .utf8)?.prefix(300) ?? ""
                QuernLog.log("[OllamaClient] generate FAILED HTTP \(httpResponse.statusCode) after \(String(format: "%.1f", elapsed))s model=\(useModel)")
                throw NSError(domain: "OllamaClient", code: httpResponse.statusCode, userInfo: [NSLocalizedDescriptionKey: "Ollama HTTP \(httpResponse.statusCode) for model \(useModel). \(body)"])
            }
            let result = try JSONDecoder().decode(OllamaResponse.self, from: data)
            let text = result.response.trimmingCharacters(in: .whitespacesAndNewlines)
            logOllamaMetrics(result, wallSeconds: elapsed, model: useModel, responseChars: text.count)
            return text
        } else {
            let url = URL(string: "\(ep.backend.baseURL)/chat/completions")!
            let msg = OllamaChatMessage(role: "user", content: prompt)
            let payload = OpenAIChatRequest(model: useModel, messages: [msg], stream: false)
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            let key = ep.backend.resolvedAPIKey()
            if !key.isEmpty {
                request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
            }
            request.httpBody = try JSONEncoder().encode(payload)
            request.timeoutInterval = timeout
            let t0 = Date()
            let (data, response) = try await perform(request, timeout: timeout)
            let elapsed = Date().timeIntervalSince(t0)
            guard let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200 else {
                let code = (response as? HTTPURLResponse)?.statusCode ?? -1
                QuernLog.log("[OllamaClient] generate OpenAI FAILED HTTP \(code) after \(String(format: "%.1f", elapsed))s")
                throw NSError(domain: "OllamaClient", code: 1, userInfo: [NSLocalizedDescriptionKey: "Failed to connect to OpenAI-compatible endpoint \(ep.backend.baseURL)."])
            }
            let text = try JSONDecoder().decode(OpenAIChatResponse.self, from: data).choices.first?.message.content
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            QuernLog.log("[OllamaClient] generate OpenAI OK \(String(format: "%.1f", elapsed))s responseChars=\(text.count)")
            return text
        }
    }

    /// URLRequest.timeoutInterval is an idle-data timeout. The resource timeout adds a
    /// wall-clock ceiling so a stalled local inference cannot leave Enhance waiting indefinitely.
    private func perform(_ request: URLRequest, timeout: TimeInterval) async throws -> (Data, URLResponse) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = timeout
        configuration.timeoutIntervalForResource = timeout
        let session = URLSession(configuration: configuration)
        defer { session.finishTasksAndInvalidate() }

        do {
            return try await session.data(for: request)
        } catch let error as URLError where error.code == .timedOut {
            QuernLog.log("[OllamaClient] request timed out after \(Int(timeout))s")
            throw NSError(
                domain: "OllamaClient",
                code: URLError.timedOut.rawValue,
                userInfo: [NSLocalizedDescriptionKey: "Local AI took longer than \(Int(timeout)) seconds. Try again or choose a faster model."]
            )
        }
    }

    private func logOllamaMetrics(_ result: OllamaResponse, wallSeconds: TimeInterval, model: String, responseChars: Int) {
        func seconds(_ nanoseconds: Int64?) -> String {
            guard let nanoseconds else { return "n/a" }
            return String(format: "%.2f", Double(nanoseconds) / 1_000_000_000)
        }
        let tokensPerSecond: String
        if let count = result.evalCount, let duration = result.evalDuration, duration > 0 {
            tokensPerSecond = String(format: "%.1f", Double(count) / (Double(duration) / 1_000_000_000))
        } else {
            tokensPerSecond = "n/a"
        }
        QuernLog.log(
            "[OllamaClient] generate OK wall=\(String(format: "%.1f", wallSeconds))s " +
            "server=\(seconds(result.totalDuration))s load=\(seconds(result.loadDuration))s " +
            "prompt=\(result.promptEvalCount.map(String.init) ?? "n/a") tokens/\(seconds(result.promptEvalDuration))s " +
            "output=\(result.evalCount.map(String.init) ?? "n/a") tokens/\(seconds(result.evalDuration))s " +
            "rate=\(tokensPerSecond) tok/s model=\(model) responseChars=\(responseChars)"
        )
    }

    /// Soft cap for a *single* enhance call. Local Ollama often runs with ~4k–8k context;
    /// ~25k-char study notes (common after Attach file) must not go in one shot.
    private static let enhanceMaxTranscriptChars = 12_000
    private static let enhanceMaxNotesChars = 3_000

    /// Keep head + middle + tail so long podcasts still get structure + ending.
    static func truncateForEnhance(_ text: String, maxChars: Int, label: String) -> String {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.count > maxChars, maxChars > 800 else { return t }
        let headLen = maxChars * 55 / 100
        let midLen = maxChars * 20 / 100
        let tailLen = maxChars - headLen - midLen - 80
        let midStart = max(0, (t.count - midLen) / 2)
        let head = String(t.prefix(headLen))
        let midIdx = t.index(t.startIndex, offsetBy: midStart)
        let midEnd = t.index(midIdx, offsetBy: min(midLen, t.distance(from: midIdx, to: t.endIndex)))
        let mid = String(t[midIdx..<midEnd])
        let tail = String(t.suffix(max(0, tailLen)))
        QuernLog.log("[OllamaClient] truncate \(label): \(t.count) → \(maxChars) chars (head+mid+tail)")
        return """
        \(head)

        [… \(label) middle excerpt …]

        \(mid)

        [… \(label) ending …]

        \(tail)
        """
    }

    /// Drop note body that merely duplicates the transcript (YouTube import copies captions into both).
    static func notesForEnhance(notes: String, transcript: String) -> String {
        let n = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        let tr = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n.isEmpty else { return "" }
        if tr.isEmpty {
            return truncateForEnhance(n, maxChars: enhanceMaxNotesChars, label: "notes")
        }

        // YouTube/web import: notes = source link(s) + same caption body as transcript.
        let sampleLen = min(240, tr.count)
        let sample = String(tr.prefix(sampleLen))
        let notesDuplicateTranscript = sampleLen >= 40 && n.contains(sample)

        if notesDuplicateTranscript {
            let lines = n.components(separatedBy: .newlines)
            var header: [String] = []
            for line in lines.prefix(16) {
                let t = line.trimmingCharacters(in: .whitespaces)
                if t.isEmpty {
                    if !header.isEmpty { header.append("") }
                    continue
                }
                let lower = t.lowercased()
                let isMeta = t.hasPrefix("[Open on YouTube]")
                    || t.hasPrefix("[Source]")
                    || lower.hasPrefix("## added from")
                    || lower.hasPrefix("source:")
                    || lower.hasPrefix("captions:")
                    || t.hasPrefix("http://")
                    || t.hasPrefix("https://")
                if isMeta {
                    header.append(line)
                    continue
                }
                // First real body line → stop (body is already in transcript)
                break
            }
            let h = header.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            QuernLog.log("[OllamaClient] notes de-duped vs transcript: \(n.count) chars → header \(h.count) chars")
            return h
        }

        // Distinct notes (user writing) — keep but cap
        return truncateForEnhance(n, maxChars: enhanceMaxNotesChars, label: "notes")
    }

    /// Chunk size for map-reduce (keeps each Ollama call inside a modest context window).
    private static let enhanceChunkChars = 8_000
    /// Above this, enhance map-reduces instead of one giant prompt (Attach file / long notes).
    private static let enhanceMapReduceThreshold = 12_000
    /// A slow local model must not make a long-summary run wait indefinitely.
    private static let enhanceMapReduceMaxSeconds: TimeInterval = 360
    private static let enhanceMapReduceCallMaxSeconds: TimeInterval = 120

    private static func sectionGuide(for template: String) -> String {
        switch template {
        case "Daily Standup":
            return "Sections: ## Yesterday, ## Today, ## Blockers"
        case "Sales Call":
            return "Sections: ## Context, ## Needs, ## Objections, ## Next steps"
        case "Action Items Focus":
            return "Sections: ## Decisions, ## Action items, ## Open questions. Write `None identified in transcript` when no explicit decisions or actions were stated."
        case "Note":
            return "Sections: ## Summary, ## Key points, ## Action items (if any)"
        default:
            return "Sections: ## Summary, ## Key points, ## Decisions, ## Action items, ## Open questions. Write `None identified in transcript` when no explicit decisions or actions were stated."
        }
    }

    private static let summaryEvidenceRules = """
    Evidence rules:
    - Keep a speaker's opinion, proposal, question, or disagreement separate from an explicit group decision.
    - A decision requires clear agreement or an explicit statement that it was decided. Do not promote a suggestion or future possibility into a decision.
    - An action item must be an explicit next step assigned or requested in the source. Group homework counts. A topic, example, or open question is not an action.
    - Include a person or deadline only when the source clearly states it. Never infer a person's name from an anonymous speaker label.
    - If the source does not clearly state a decision or action, write `None identified in transcript`.
    - Correct transcription errors only when the intended word is unmistakable. Preserve uncertain names and technical terms as spoken, or mark them `[unclear]`.
    """

    /// Split long text into overlapping windows for map-reduce enhance.
    static func chunkTextForEnhance(_ text: String, chunkSize: Int = enhanceChunkChars) -> [String] {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.count > chunkSize else { return t.isEmpty ? [] : [t] }
        var chunks: [String] = []
        var start = t.startIndex
        let overlap = chunkSize / 10
        while start < t.endIndex {
            let endOffset = min(chunkSize, t.distance(from: start, to: t.endIndex))
            let end = t.index(start, offsetBy: endOffset)
            chunks.append(String(t[start..<end]))
            if end == t.endIndex { break }
            let step = max(1, endOffset - overlap)
            start = t.index(start, offsetBy: step)
        }
        return chunks
    }

    /// One model call (or map-reduce for long sources): TITLE + markdown summary.
    /// Inputs are original transcript/captions + notes — never the previous AI summary.
    func enhance(
        transcript: String,
        notes: String,
        template: String,
        customPrompt: String? = nil,
        model: String,
        outputLanguage: String? = nil,
        onProgress: (@Sendable (String) -> Void)? = nil
    ) async throws -> EnhanceResult {
        QuernLog.log("[OllamaClient] enhance start model=\(model) rawTranscriptChars=\(transcript.count) rawNotesChars=\(notes.count) template=\(template)")

        let cleanedNotes = Self.notesForEnhance(notes: notes, transcript: transcript)
        let sectionGuide = Self.sectionGuide(for: template)

        // Map-reduce for very long transcripts (e.g. multi-hour podcasts)
        if transcript.count > Self.enhanceMapReduceThreshold {
            QuernLog.log("[OllamaClient] enhance map-reduce path (\(transcript.count) chars)")
            return try await enhanceMapReduce(
                transcript: transcript,
                notes: cleanedNotes,
                template: template,
                sectionGuide: sectionGuide,
                customPrompt: customPrompt,
                model: model,
                outputLanguage: outputLanguage,
                onProgress: onProgress
            )
        }

        let body = Self.truncateForEnhance(
            transcript,
            maxChars: Self.enhanceMaxTranscriptChars,
            label: "transcript"
        )
        QuernLog.log("[OllamaClient] enhance after prep transcriptChars=\(body.count) notesChars=\(cleanedNotes.count)")
        return try await enhanceSinglePass(
            body: body,
            notes: cleanedNotes,
            template: template,
            sectionGuide: sectionGuide,
            customPrompt: customPrompt,
            model: model,
            outputLanguage: outputLanguage,
            sourceLength: transcript.count,
            usedTruncation: transcript.count > Self.enhanceMaxTranscriptChars
        )
    }

    private func enhanceMapReduce(
        transcript: String,
        notes: String,
        template: String,
        sectionGuide: String,
        customPrompt: String?,
        model: String,
        outputLanguage: String?,
        onProgress: (@Sendable (String) -> Void)?
    ) async throws -> EnhanceResult {
        let chunks = Self.chunkTextForEnhance(transcript)
        QuernLog.log("[OllamaClient] enhance map: \(chunks.count) chunks")
        let deadline = Date().addingTimeInterval(Self.enhanceMapReduceMaxSeconds)
        onProgress?("Enhancing chunk 1/\(chunks.count)…")
        var partials: [String] = []
        for (i, chunk) in chunks.enumerated() {
            onProgress?("Enhancing chunk \(i + 1)/\(chunks.count)…")
            let remaining = deadline.timeIntervalSinceNow
            guard remaining > 0 else { throw Self.enhanceDeadlineError() }
            let prompt = """
            Extract concise notes from part \(i + 1) of \(chunks.count) of a meeting transcript.
            Preserve the difference between discussion, explicit agreement, assigned follow-up, and open question.
            For every explicit decision or action, include its timestamp and speaker exactly as shown in the transcript.
            Never turn a proposal, example, or question into a decision or action. Keep uncertain names and technical terms marked [unclear].
            No preamble. Max ~220 words.
            \(outputLanguage.map { "Write in \($0)." } ?? "")

            Part \(i + 1)/\(chunks.count):
            \(chunk)
            """
            let partial = try await generateText(
                prompt: prompt,
                model: model,
                role: .enhance,
                timeout: min(Self.enhanceMapReduceCallMaxSeconds, remaining)
            )
            partials.append("### Part \(i + 1)\n\(partial)")
            QuernLog.log("[OllamaClient] enhance map chunk \(i + 1)/\(chunks.count) → \(partial.count) chars")
        }
        onProgress?("Merging summaries…")

        var merged = partials.joined(separator: "\n\n")
        if merged.count > 24_000 {
            merged = Self.truncateForEnhance(merged, maxChars: 24_000, label: "partials")
        }
        let notesLine = notes.isEmpty ? "(none)" : notes
        let reduceBody = """
        PARTIAL SUMMARIES FROM A LONG SOURCE (combine these; do not invent new topics):
        \(merged)

        SOURCE NOTES / LINKS:
        \(notesLine)
        """
        let remaining = deadline.timeIntervalSinceNow
        guard remaining > 0 else { throw Self.enhanceDeadlineError() }
        return try await enhanceSinglePass(
            body: reduceBody,
            notes: "",
            template: template,
            sectionGuide: sectionGuide,
            customPrompt: customPrompt,
            model: model,
            outputLanguage: outputLanguage,
            sourceLength: transcript.count,
            usedTruncation: false,
            mapReduce: true,
            requestTimeout: remaining
        )
    }

    private static func enhanceDeadlineError() -> NSError {
        NSError(
            domain: "OllamaClient",
            code: URLError.timedOut.rawValue,
            userInfo: [NSLocalizedDescriptionKey: "Enhancing this long transcript exceeded the 6-minute limit. Try again or choose a faster model."]
        )
    }

    private func enhanceSinglePass(
        body: String,
        notes: String,
        template: String,
        sectionGuide: String,
        customPrompt: String?,
        model: String,
        outputLanguage: String?,
        sourceLength: Int,
        usedTruncation: Bool,
        mapReduce: Bool = false,
        requestTimeout: TimeInterval? = nil
    ) async throws -> EnhanceResult {
        let lengthNote: String = {
            if mapReduce {
                return "Source length: \(sourceLength) characters. You are combining partial summaries of the full source — stay faithful; do not invent."
            }
            if usedTruncation {
                return "Source length: \(sourceLength) characters (long). You are given head+middle+end excerpts only — summarize those, do not invent sections that are not present."
            }
            return "Source length: \(sourceLength) characters."
        }()

        let grounding = """
        Grounding rules (strict):
        - Summarize ONLY the provided text. Do not invent a different topic, book, or talk.
        - Do not invent the medium (e.g. do not call it a "Twitter thread" unless that text says so). If Notes mention YouTube, treat it as a video/podcast transcript.
        - No chatty preamble ("Thank you for sharing…"). Output only TITLE line + Markdown body.
        \(Self.summaryEvidenceRules)
        - \(lengthNote)
        \(outputLanguage.map { "- Write the title and summary in \($0)." } ?? "")
        """

        let prompt: String
        if let custom = customPrompt, !custom.isEmpty {
            prompt = """
            \(custom)

            \(grounding)

            First line: TITLE: <max 8 words, no quotes>
            Then a blank line, then Markdown body only.

            Transcript:
            \(body)

            Notes:
            \(notes.isEmpty ? "(none)" : notes)
            """
        } else {
            prompt = """
            Summarize this note/meeting into clean Markdown.

            First line: TITLE: <max 8 words, no quotes>
            Blank line, then body using:
            \(sectionGuide)
            Style hint: \(template)
            Do not guess at unclear transcript words. Output only TITLE line + Markdown body.

            \(grounding)

            Transcript:
            \(body)

            Notes:
            \(notes.isEmpty ? "(none)" : notes)
            """
        }

        QuernLog.log("[OllamaClient] enhance promptChars=\(prompt.count) mapReduce=\(mapReduce)")
        // Final reduce / single-pass: allow longer when the prompt is still large.
        let defaultTimeout: TimeInterval = prompt.count > 16_000 ? 240 : 180
        let timeout = min(requestTimeout ?? defaultTimeout, defaultTimeout)
        let raw = try await generateText(prompt: prompt, model: model, role: .enhance, timeout: timeout)
        let parsed = Self.parseEnhanceOutput(raw)
        QuernLog.log("[OllamaClient] enhance summaryChars=\(parsed.summary.count)")
        return parsed
    }
    
    /// Synthesize many notes/meetings in a folder per user specs (action items, brief, custom).
    func folderSummarize(
        folderName: String,
        items: [(title: String, kind: String, content: String)],
        userSpecs: String,
        model: String
    ) async throws -> EnhanceResult {
        QuernLog.log("[OllamaClient] Folder summarize '\(folderName)' (\(items.count) items) model=\(model)")

        var corpus = ""
        for (i, item) in items.enumerated() {
            corpus += """
            <<<ITEM \(i + 1): \(item.kind) — \(item.title)>>>
            \(item.content)

            """
        }
        // Keep prompt bounded for small local models
        if corpus.count > 100_000 {
            corpus = String(corpus.prefix(100_000)) + "\n\n[…corpus truncated…]"
        }

        let specs = userSpecs.trimmingCharacters(in: .whitespacesAndNewlines)
        let want = specs.isEmpty
            ? "Overview, key themes, decisions, action items (owners if named)."
            : specs
        let prompt = """
        Summarize folder "\(folderName)" (\(items.count) items) into one Markdown doc.

        User wants: \(want)

        First line: TITLE: <max 10 words>
        Blank line, then Markdown. Cite source titles in parentheses. No invented facts.
        Include ## Action items unless the user asked for something else.

        Items:
        \(corpus)
        """

        let raw = try await generateText(prompt: prompt, model: model, role: .folderSummarize, timeout: 180)
        return Self.parseEnhanceOutput(raw)
    }

    /// Extract concrete action items from a note/meeting for the Tasks list.
    /// Returns empty array if none. Each item: (title, optional notes).
    func extractTasks(
        title: String,
        summary: String,
        notes: String,
        transcript: String,
        model: String
    ) async throws -> [(title: String, notes: String, evidence: String)] {
        let body = """
        Title: \(title)

        AI Summary:
        \(summary.prefix(6000))

        Notes:
        \(notes.prefix(4000))

        Transcript:
        \(transcript.prefix(4000))
        """

        let prompt = """
        Extract concrete todo items from this note/meeting.

        - Only real actions (call, send, schedule, write, decide, buy, fix).
        - Skip background facts and vague themes. Max 12 tasks.
        - If none: reply exactly NONE
        - Else one task per block:
        TASK: <short action>
        NOTE: <optional owner/deadline/context — omit if empty>
        EVIDENCE: <a short verbatim quote that supports this task — omit if unavailable>

        Content:
        \(body)
        """

        let raw = try await generateText(prompt: prompt, model: model, role: .taskExtract, timeout: 60)
        return Self.parseTaskExtractOutput(raw)
    }

    static func parseTaskExtractOutput(_ raw: String) -> [(title: String, notes: String, evidence: String)] {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.uppercased() == "NONE" || trimmed.isEmpty { return [] }

        var results: [(String, String, String)] = []
        var currentTitle: String?
        var currentNotes = ""
        var currentEvidence = ""

        func flush() {
            guard let t = currentTitle?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { return }
            results.append((t, currentNotes.trimmingCharacters(in: .whitespacesAndNewlines), currentEvidence.trimmingCharacters(in: .whitespacesAndNewlines)))
            currentTitle = nil
            currentNotes = ""
            currentEvidence = ""
        }

        for line in trimmed.components(separatedBy: .newlines) {
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.uppercased().hasPrefix("TASK:") {
                flush()
                currentTitle = String(t.dropFirst(5)).trimmingCharacters(in: .whitespaces)
            } else if t.uppercased().hasPrefix("NOTE:") {
                currentNotes = String(t.dropFirst(5)).trimmingCharacters(in: .whitespaces)
            } else if t.uppercased().hasPrefix("EVIDENCE:") {
                currentEvidence = String(t.dropFirst(9)).trimmingCharacters(in: .whitespaces)
            } else if t.hasPrefix("- ") || t.hasPrefix("* ") {
                // Bullet fallback
                flush()
                currentTitle = String(t.dropFirst(2)).trimmingCharacters(in: .whitespaces)
            }
        }
        flush()
        return results
    }

    /// Chat using the **chat** role backend by default. Pass `role: .askEverything` for library chat.
    func chat(
        messages: [OllamaChatMessage],
        model: String,
        role: AIRole = .chat
    ) async throws -> OllamaChatMessage {
        let ep = endpointSync(for: role, modelOverride: model)
        let useModel = ep.model
        QuernLog.log("[OllamaClient] chat role=\(role.rawValue) backend=\(ep.backendName) model=\(useModel)")

        if ep.isOllama {
            let url = URL(string: "\(ep.backend.baseURL)/api/chat")!
            let payload = OllamaChatRequest(model: useModel, messages: messages, stream: false)

            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONEncoder().encode(payload)
            request.timeoutInterval = 120

            let (data, response) = try await URLSession.shared.data(for: request)
            guard let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200 else {
                throw NSError(domain: "OllamaClient", code: 2, userInfo: [NSLocalizedDescriptionKey: "Failed to connect to Ollama Chat API at \(ep.backend.baseURL)."])
            }
            let decoded = try JSONDecoder().decode(OllamaChatResponse.self, from: data)
            return decoded.message

        } else {
            let url = URL(string: "\(ep.backend.baseURL)/chat/completions")!
            let payload = OpenAIChatRequest(model: useModel, messages: messages, stream: false)

            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            let key = ep.backend.resolvedAPIKey()
            if !key.isEmpty {
                request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
            }
            request.httpBody = try JSONEncoder().encode(payload)
            request.timeoutInterval = 120

            let (data, response) = try await URLSession.shared.data(for: request)
            guard let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200 else {
                throw NSError(domain: "OllamaClient", code: 2, userInfo: [NSLocalizedDescriptionKey: "Failed to connect to OpenAI-compatible Chat API at \(ep.backend.baseURL)."])
            }
            let decoded = try JSONDecoder().decode(OpenAIChatResponse.self, from: data)
            return decoded.choices.first?.message ?? OllamaChatMessage(role: "assistant", content: "")
        }
    }

    /// One agent turn. Tool execution remains in Quern; this method only returns model requests.
    func agentChat(messages: [OllamaChatMessage], tools: [AgentTool], model: String, role: AIRole) async throws -> OllamaChatMessage {
        let ep = endpointSync(for: role, modelOverride: model)
        let url = URL(string: ep.isOllama ? "\(ep.backend.baseURL)/api/chat" : "\(ep.backend.baseURL)/chat/completions")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if ep.isOllama {
            request.httpBody = try JSONEncoder().encode(AgentChatRequest(model: ep.model, messages: messages.map(OllamaAgentMessage.init), tools: tools))
        } else {
            let key = ep.backend.resolvedAPIKey()
            if !key.isEmpty { request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
            request.httpBody = try JSONEncoder().encode(OpenAIAgentChatRequest(model: ep.model, messages: messages, tools: tools))
        }
        request.timeoutInterval = 120
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            let detail = (try? JSONDecoder().decode(AgentErrorResponse.self, from: data).error)?.message
                ?? String(data: data, encoding: .utf8).map { String($0.prefix(200)) }
                ?? "Unknown model error"
            throw NSError(domain: "OllamaClient", code: 4, userInfo: [NSLocalizedDescriptionKey: "The selected model could not use tools (HTTP \((response as? HTTPURLResponse)?.statusCode ?? 0)): \(detail). Choose a tool-capable model for Chat or Ask everything."])
        }
        if ep.isOllama { return try JSONDecoder().decode(OllamaChatResponse.self, from: data).message }
        return try JSONDecoder().decode(OpenAIChatResponse.self, from: data).choices.first?.message
            ?? OllamaChatMessage(role: "assistant", content: "")
    }

    private struct AgentErrorResponse: Decodable {
        struct Detail: Decodable { let message: String }
        let error: Detail
    }

    func getEmbedding(text: String, model: String = "nomic-embed-text") async throws -> [Double] {
        let ep = endpointSync(for: .embed, modelOverride: model == "nomic-embed-text" ? nil : model)
        var useModel = ep.model
        QuernLog.log("[OllamaClient] embed backend=\(ep.backendName) model=\(useModel)")

        if ep.isOllama {
            let url = URL(string: "\(ep.backend.baseURL)/api/embeddings")!
            let payload = OllamaEmbeddingRequest(model: useModel, prompt: text)

            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONEncoder().encode(payload)
            request.timeoutInterval = 30

            let (data, response) = try await URLSession.shared.data(for: request)
            guard let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200 else {
                throw NSError(domain: "OllamaClient", code: 3, userInfo: [NSLocalizedDescriptionKey: "Failed to fetch embeddings from Ollama. Is nomic-embed-text installed?"])
            }
            let decoded = try JSONDecoder().decode(OllamaEmbeddingResponse.self, from: data)
            return decoded.embedding

        } else {
            let url = URL(string: "\(ep.backend.baseURL)/embeddings")!
            if useModel == "nomic-embed-text" {
                useModel = "text-embedding-3-small"
            }
            let payload = OpenAIEmbeddingRequest(model: useModel, input: text)

            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            let key = ep.backend.resolvedAPIKey()
            if !key.isEmpty {
                request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
            }
            request.httpBody = try JSONEncoder().encode(payload)
            request.timeoutInterval = 30

            let (data, response) = try await URLSession.shared.data(for: request)
            guard let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200 else {
                throw NSError(domain: "OllamaClient", code: 3, userInfo: [NSLocalizedDescriptionKey: "Failed to fetch embeddings from OpenAI-compatible API."])
            }
            let decoded = try JSONDecoder().decode(OpenAIEmbeddingResponse.self, from: data)
            return decoded.data.first?.embedding ?? []
        }
    }
}
