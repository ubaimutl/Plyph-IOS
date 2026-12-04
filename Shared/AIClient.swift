import Foundation

enum AskPromptBuilder {
    static let systemPrompt =
        "Use the provided context and the user's instruction to produce the requested response. " +
        "If the user is asking how to reply, write a natural reply in the appropriate language. " +
        "Return only the text that should be inserted unless the user explicitly asks for an explanation."

    static let refineSystemPrompt =
        "You are refining <current_result>, which Plyph generated for the user. " +
        "Use <original_selection> and <original_request> as context so references like \"it\" or \"the reply\" are understood accurately. " +
        "Apply <refinement_instruction> to update <current_result>. " +
        "Return only the updated result text with no commentary, preamble, or wrapper tags."

    static func userMessage(context: String, instruction: String) -> String {
        """
        Context:
        <context>
        \(context)
        </context>

        User instruction:
        <instruction>
        \(instruction)
        </instruction>
        """
    }

    static func refineUserMessage(
        originalSelection: String?,
        originalRequest: String?,
        currentResult: String,
        instruction: String
    ) -> String {
        var sections: [String] = []
        if let sel = originalSelection?.trimmingCharacters(in: .whitespacesAndNewlines), !sel.isEmpty {
            sections.append("""
            Original text:
            <original_selection>
            \(sel)
            </original_selection>
            """)
        }
        if let req = originalRequest?.trimmingCharacters(in: .whitespacesAndNewlines), !req.isEmpty {
            sections.append("""
            Original request:
            <original_request>
            \(req)
            </original_request>
            """)
        }
        sections.append("""
        Current result to refine:
        <current_result>
        \(currentResult)
        </current_result>
        """)
        sections.append("""
        Refinement instruction:
        <refinement_instruction>
        \(instruction)
        </refinement_instruction>
        """)
        return sections.joined(separator: "\n\n")
    }

    static func cleanRefinedOutput(_ raw: String) -> String {
        var output = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        for tag in ["current_result", "result", "text"] {
            let open = "<\(tag)>"
            let close = "</\(tag)>"
            if output.lowercased().hasPrefix(open),
               output.lowercased().hasSuffix(close),
               output.count >= open.count + close.count
            {
                let start = output.index(output.startIndex, offsetBy: open.count)
                let end = output.index(output.endIndex, offsetBy: -close.count)
                output = String(output[start..<end]).trimmingCharacters(in: .whitespacesAndNewlines)
                break
            }
        }
        return output
    }
}

struct AIClient {
    static let plainTextGuidance =
        "Output formatting: Use plain text by default. " +
        "Do not add Markdown formatting such as headings, emphasis, links, tables, or code fences " +
        "unless the user request or action instructions explicitly ask for Markdown, " +
        "or the source text being transformed already contains Markdown. " +
        "When transforming existing Markdown, preserve its formatting unless asked to change it. " +
        "Keep normal paragraph breaks and do not mention these formatting instructions."

    private let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    func transform(text: String, request: ActionRequest, settings: AppSettings) async throws -> String {
        let initialMessage = AIConversationMessage(
            role: .user,
            content: request.inputMode == .prompt ? text : Self.payload(text)
        )

        let output = try await generate(
            sourceText: text,
            messages: [initialMessage],
            request: request,
            settings: settings,
            isFollowUp: false
        )

        let shouldStripMarkdown = request.plainTextOutput
            && !MarkdownParser.shouldPreferRawMarkdown(
                userInstruction: request.inputMode == .prompt ? text : nil,
                actionPrompt: request.prompt,
                sourceText: text
            )

        return shouldStripMarkdown ? MarkdownPlainTextConverter.convert(output) : output
    }

    func refine(
        originalText: String?,
        originalRequestLabel: String?,
        currentResult: String,
        instruction: String,
        request: ActionRequest,
        settings: AppSettings
    ) async throws -> String {
        let message = AskPromptBuilder.refineUserMessage(
            originalSelection: originalText,
            originalRequest: originalRequestLabel,
            currentResult: currentResult,
            instruction: instruction
        )
        var refineRequest = request
        refineRequest.prompt = AskPromptBuilder.refineSystemPrompt
        refineRequest.inputMode = .prompt

        let output = try await generate(
            sourceText: originalText ?? currentResult,
            messages: [AIConversationMessage(role: .user, content: message)],
            request: refineRequest,
            settings: settings,
            isFollowUp: false
        )
        let cleaned = AskPromptBuilder.cleanRefinedOutput(output)
        let shouldStripMarkdown = request.plainTextOutput
            && !MarkdownParser.requestsMarkdownOutput(instruction)
            && !MarkdownParser.containsMarkdownSource(originalText ?? "")
        return shouldStripMarkdown ? MarkdownPlainTextConverter.convert(cleaned) : cleaned
    }

    func continueConversation(
        sourceText: String,
        history: [AIConversationMessage],
        request: ActionRequest,
        settings: AppSettings
    ) async throws -> String {
        let initialMessage = AIConversationMessage(
            role: .user,
            content: request.inputMode == .prompt ? sourceText : Self.payload(sourceText)
        )

        let output = try await generate(
            sourceText: sourceText,
            messages: [initialMessage] + history,
            request: request,
            settings: settings,
            isFollowUp: true
        )

        let lastUserInstruction = history.last(where: { $0.role == .user })?.content
        let shouldStripMarkdown = request.plainTextOutput
            && !MarkdownParser.requestsMarkdownOutput(lastUserInstruction)
            && !MarkdownParser.containsMarkdownSource(sourceText)

        return shouldStripMarkdown ? MarkdownPlainTextConverter.convert(output) : output
    }

    // MARK: - Core generation

    private func generate(
        sourceText: String,
        messages: [AIConversationMessage],
        request: ActionRequest,
        settings: AppSettings,
        isFollowUp: Bool
    ) async throws -> String {
        let inputCharacterCount = messages.reduce(0) { $0 + $1.content.count }
        let estimatedTokens = Self.estimateTokens(characterCount: inputCharacterCount)

        if request.inputLimit > 0, estimatedTokens > request.inputLimit {
            throw AIError.message(
                "This request is about \(estimatedTokens) tokens, above this action's \(request.inputLimit)-token input limit."
            )
        }

        let explicitProviderID = request.providerID.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedProviderID = explicitProviderID.isEmpty ? settings.resolvedActiveProviderID : explicitProviderID
        let customProfile = settings.customProvider(for: resolvedProviderID)
        let builtInProvider = Provider(rawValue: resolvedProviderID)

        let resolvedModel: String = {
            let trimmed = request.model.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return trimmed }
            return settings.model(forProviderID: resolvedProviderID)
        }()

        guard !resolvedModel.isEmpty else {
            let providerName = ProviderDirectory.displayName(
                for: resolvedProviderID,
                customProviders: settings.savedCustomProviders
            )
            throw AIError.message("Choose a model for \(providerName) in Settings first.")
        }

        let expanded = Self.expand(request.prompt, selection: sourceText, settings: settings)
        var prompt = Self.composeSystemPrompt(
            basePrompt: expanded,
            usePersonalPreferences: request.usePersonalPreferences,
            preferPlainText: request.plainTextOutput || settings.prefersPlainText,
            settings: settings
        )

        if isFollowUp {
            prompt += Self.followUpGuidance(for: request.inputMode)
        }

        let explicitOutputLimit = max(0, request.outputLimit)
        var outputLimit = explicitOutputLimit
        let inputText = messages.map(\.content).joined(separator: "\n")

        if let customProfile {
            return try await customOpenAIProfile(
                profile: customProfile,
                inputText: inputText,
                messages: messages,
                prompt: prompt,
                model: resolvedModel,
                mode: request.inputMode,
                outputLimit: outputLimit
            )
        }

        let provider = builtInProvider ?? settings.provider
        let cloudflareReasoningModel = Self.isCloudflareQwenReasoningModel(provider: provider, model: resolvedModel)
        let cloudflareReasoningEnabled = cloudflareReasoningModel && settings.isCloudflareReasoningEnabled

        if cloudflareReasoningEnabled, outputLimit == 0 {
            outputLimit = 4_096
        }

        switch provider {
        case .chatgpt:
            if explicitOutputLimit > 0 {
                throw AIError.message("ChatGPT Account does not support output token limits. Set this action's output limit to Auto.")
            }
            let raw = try await ChatGptClient.shared.transform(
                messages: messages,
                instructions: prompt,
                model: resolvedModel,
                accountID: settings.configuredChatGptAccountID,
                thinkingEffort: settings.configuredChatGptThinkingEffort
            )
            return Self.clean(raw, mode: request.inputMode)

        case .ollama:
            return try await ollama(
                messages: messages,
                prompt: prompt,
                model: resolvedModel,
                mode: request.inputMode,
                outputLimit: outputLimit,
                settings: settings
            )

        case .gemini:
            return try await gemini(
                messages: messages,
                prompt: prompt,
                model: resolvedModel,
                mode: request.inputMode,
                explicitOutputLimit: explicitOutputLimit
            )

        case .cloudflare:
            let accountID = try cloudflareAccountID(settings)
            let endpoint = "https://api.cloudflare.com/client/v4/accounts/\(urlEncode(accountID))/ai/v1/chat/completions"
            return try await openAICompatible(
                provider: provider,
                endpoint: endpoint,
                inputText: inputText,
                messages: messages,
                prompt: prompt,
                model: resolvedModel,
                mode: request.inputMode,
                outputLimit: outputLimit,
                extraHeaders: ["cf-aig-gateway-id": "default"],
                cloudflareReasoningEnabled: cloudflareReasoningEnabled
            )

        case .groq:
            return try await openAICompatible(
                provider: provider,
                endpoint: "https://api.groq.com/openai/v1/chat/completions",
                inputText: inputText,
                messages: messages,
                prompt: prompt,
                model: resolvedModel,
                mode: request.inputMode,
                outputLimit: outputLimit
            )

        case .openrouter:
            return try await openAICompatible(
                provider: provider,
                endpoint: "https://openrouter.ai/api/v1/chat/completions",
                inputText: inputText,
                messages: messages,
                prompt: prompt,
                model: resolvedModel,
                mode: request.inputMode,
                outputLimit: outputLimit,
                extraHeaders: ["X-Title": "Plyph"]
            )

        case .cerebras:
            return try await openAICompatible(
                provider: provider,
                endpoint: "https://api.cerebras.ai/v1/chat/completions",
                inputText: inputText,
                messages: messages,
                prompt: prompt,
                model: resolvedModel,
                mode: request.inputMode,
                outputLimit: outputLimit,
                completionTokenKey: "max_completion_tokens"
            )

        case .openai:
            return try await openAICompatible(
                provider: provider,
                endpoint: "https://api.openai.com/v1/chat/completions",
                inputText: inputText,
                messages: messages,
                prompt: prompt,
                model: resolvedModel,
                mode: request.inputMode,
                outputLimit: outputLimit
            )

        case .vercel:
            return try await openAICompatible(
                provider: provider,
                endpoint: "https://ai-gateway.vercel.sh/v1/chat/completions",
                inputText: inputText,
                messages: messages,
                prompt: prompt,
                model: resolvedModel,
                mode: request.inputMode,
                outputLimit: outputLimit
            )

        case .bai:
            return try await openAICompatible(
                provider: provider,
                endpoint: "https://api.b.ai/v1/chat/completions",
                inputText: inputText,
                messages: messages,
                prompt: prompt,
                model: resolvedModel,
                mode: request.inputMode,
                outputLimit: outputLimit
            )

        case .customOpenAI:
            return try await openAICompatible(
                provider: provider,
                endpoint: try legacyCustomOpenAIEndpoint(settings, path: "chat/completions"),
                inputText: inputText,
                messages: messages,
                prompt: prompt,
                model: resolvedModel,
                mode: request.inputMode,
                outputLimit: outputLimit
            )
        }
    }

    // MARK: - Model Catalog

    func fetchModels(settings: AppSettings, provider: Provider) async throws -> [String] {
        let options = try await fetchModelOptions(settings: settings, providerID: provider.id)
        return options.map(\.id)
    }

    func fetchModelOptions(settings: AppSettings, providerID: String) async throws -> [ModelOption] {
        if let custom = settings.customProvider(for: providerID) {
            return try await fetchCustomProfileModels(profile: custom)
        }

        guard let provider = Provider(rawValue: providerID) else {
            throw AIError.message("Unknown provider.")
        }

        if provider == .chatgpt {
            let models = try await ChatGptClient.shared.fetchModels(accountID: settings.configuredChatGptAccountID)
            return Self.uniqueSorted(models)
        }

        let request: URLRequest
        switch provider {
        case .ollama:
            let base = try normalizedOllamaBaseURL(settings.ollamaURL)
            request = try makeRequest(url: "\(base)/api/tags")
        case .gemini:
            let key = try requiredKey(provider)
            request = try makeRequest(url: "https://generativelanguage.googleapis.com/v1beta/models?pageSize=1000&key=\(urlEncode(key))")
        case .cloudflare:
            let accountID = try cloudflareAccountID(settings)
            request = try makeRequest(
                url: "https://api.cloudflare.com/client/v4/accounts/\(urlEncode(accountID))/ai/models/search?task=Text%20Generation&hide_experimental=true&per_page=100",
                headers: ["Authorization": "Bearer \(try requiredKey(provider))"]
            )
        case .customOpenAI:
            var headers: [String: String] = [:]
            let key = KeychainStore.value(for: provider)
            if !key.isEmpty { headers["Authorization"] = "Bearer \(key)" }
            request = try makeRequest(
                url: try legacyCustomOpenAIEndpoint(settings, path: "models"),
                headers: headers
            )
        default:
            let endpoints: [Provider: String] = [
                .groq: "https://api.groq.com/openai/v1/models",
                .openrouter: "https://openrouter.ai/api/v1/models?output_modalities=text",
                .cerebras: "https://api.cerebras.ai/v1/models",
                .openai: "https://api.openai.com/v1/models",
                .vercel: "https://ai-gateway.vercel.sh/v1/models",
                .bai: "https://api.b.ai/v1/models"
            ]
            guard let url = endpoints[provider] else {
                throw AIError.message("Model discovery is unavailable for \(provider.displayName).")
            }
            request = try makeRequest(url: url, headers: ["Authorization": "Bearer \(try requiredKey(provider))"])
        }

        let object = try await send(request, providerName: provider.displayName, isCloudflare: provider == .cloudflare, model: "")
        var options: [ModelOption]

        switch provider {
        case .ollama:
            options = (object["models"] as? [[String: Any]] ?? []).compactMap { item in
                let id = ((item["model"] ?? item["name"]) as? String ?? "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                guard !id.isEmpty else { return nil }
                return ModelOption(id: id, name: (item["name"] as? String) ?? id)
            }
        case .gemini:
            options = (object["models"] as? [[String: Any]] ?? []).compactMap { item in
                guard let methods = item["supportedGenerationMethods"] as? [String],
                      methods.contains("generateContent"),
                      let rawName = item["name"] as? String else { return nil }
                let id = rawName.replacingOccurrences(of: "models/", with: "")
                return ModelOption(id: id, name: (item["displayName"] as? String) ?? id)
            }
        case .cloudflare:
            options = (object["result"] as? [[String: Any]] ?? []).compactMap { item in
                let id = ((item["name"] ?? item["id"]) as? String ?? "")
                guard !id.isEmpty else { return nil }
                return ModelOption(id: id, name: (item["name"] as? String) ?? id)
            }
        default:
            options = (object["data"] as? [[String: Any]] ?? []).compactMap { item in
                if let type = item["type"] as? String, type != "language" {
                    return nil
                }
                let id = ((item["id"] ?? item["name"]) as? String ?? "")
                guard !id.isEmpty else { return nil }
                return ModelOption(id: id, name: (item["name"] as? String) ?? id)
            }
            if provider == .openai {
                options = options.filter { option in
                    let matches = option.id.range(of: "^(gpt-|o\\d)", options: .regularExpression) != nil
                    let excluded = option.id.range(of: "(audio|image|realtime|search|transcribe|tts)", options: .regularExpression) != nil
                    return matches && !excluded
                }
            } else if provider == .groq {
                options = options.filter { option in
                    option.id.range(of: "(guard|whisper|tts)", options: [.regularExpression, .caseInsensitive]) == nil
                }
            }
        }

        return Self.uniqueSorted(options)
    }

    private func fetchCustomProfileModels(profile: CustomProviderProfile) async throws -> [ModelOption] {
        let base = try CustomProviderProfile.validateURL(profile.url)
        var headers: [String: String] = [:]
        let key = KeychainStore.value(forAccount: profile.id)
        if !key.isEmpty {
            headers["Authorization"] = "Bearer \(key)"
        }
        if profile.hasCustomHeaders {
            let rawHeaders = KeychainStore.value(
                forAccount: CustomProviderProfile.customHeadersKeychainAccount(for: profile.id)
            )
            if !rawHeaders.isEmpty, let customHeaders = try? CustomProviderProfile.validateHeadersJSON(rawHeaders) {
                for (k, v) in customHeaders { headers[k] = v }
            }
        }
        let request = try makeRequest(url: "\(base)/models", headers: headers)
        let object = try await send(request, providerName: profile.name, isCloudflare: false, model: "")
        let options = (object["data"] as? [[String: Any]] ?? []).compactMap { item -> ModelOption? in
            let id = (item["id"] as? String) ?? ""
            guard !id.isEmpty else { return nil }
            return ModelOption(id: id, name: (item["name"] as? String) ?? id)
        }
        return Self.uniqueSorted(options)
    }

    static func uniqueSorted(_ models: [ModelOption]) -> [ModelOption] {
        var seen = Set<String>()
        return models
            .filter { !$0.id.isEmpty && seen.insert($0.id).inserted }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    // MARK: - Provider transports

    private func customOpenAIProfile(
        profile: CustomProviderProfile,
        inputText: String,
        messages: [AIConversationMessage],
        prompt: String,
        model: String,
        mode: InputMode,
        outputLimit: Int
    ) async throws -> String {
        let baseURL = try CustomProviderProfile.validateURL(profile.url)
        var headers: [String: String] = [:]
        let key = KeychainStore.value(forAccount: profile.id)
        if !key.isEmpty {
            headers["Authorization"] = "Bearer \(key)"
        }
        if profile.hasCustomHeaders {
            let rawHeaders = KeychainStore.value(
                forAccount: CustomProviderProfile.customHeadersKeychainAccount(for: profile.id)
            )
            if !rawHeaders.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let customHeaders = try CustomProviderProfile.validateHeadersJSON(rawHeaders)
                for (k, v) in customHeaders { headers[k] = v }
            }
        }

        var body: [String: Any] = [
            "model": model,
            "messages": Self.providerMessages(prompt: prompt, messages: messages)
        ]
        if outputLimit > 0 {
            body["max_tokens"] = outputLimit
        }
        if let advanced = profile.advanced {
            try advanced.validate()
            let extra = try advanced.validatedExtraParameters()
            for (k, v) in extra { body[k] = v }
            if let temperature = advanced.temperature {
                body["temperature"] = temperature
            }
            if let effort = advanced.reasoningEffort, !effort.isEmpty {
                body["reasoning_effort"] = effort
            }
        }

        let request = try makeRequest(url: "\(baseURL)/chat/completions", method: "POST", headers: headers, body: body)
        let object = try await send(request, providerName: profile.name, isCloudflare: false, model: model)
        return try extractOpenAIOutput(
            object,
            providerName: profile.name,
            mode: mode,
            cloudflareReasoningModel: false,
            cloudflareReasoningEnabled: false
        )
    }

    private func openAICompatible(
        provider: Provider,
        endpoint: String,
        inputText: String,
        messages: [AIConversationMessage],
        prompt: String,
        model: String,
        mode: InputMode,
        outputLimit: Int,
        extraHeaders: [String: String] = [:],
        completionTokenKey: String = "max_tokens",
        cloudflareReasoningEnabled: Bool = false
    ) async throws -> String {
        var body: [String: Any] = [
            "model": model,
            "messages": Self.providerMessages(prompt: prompt, messages: messages)
        ]
        if outputLimit > 0 {
            body[completionTokenKey] = outputLimit
        }
        if provider == .groq, model.hasPrefix("openai/gpt-oss-") {
            body["reasoning_effort"] = "low"
            body["include_reasoning"] = false
        }
        let cloudflareReasoningModel = Self.isCloudflareQwenReasoningModel(provider: provider, model: model)
        if cloudflareReasoningModel {
            body["chat_template_kwargs"] = [
                "enable_thinking": cloudflareReasoningEnabled
            ]
        }
        var headers = extraHeaders
        let key = provider.requiresAPIKey ? try requiredKey(provider) : KeychainStore.value(for: provider)
        if !key.isEmpty { headers["Authorization"] = "Bearer \(key)" }

        let request = try makeRequest(url: endpoint, method: "POST", headers: headers, body: body)
        let object = try await send(
            request,
            providerName: provider.displayName,
            isCloudflare: provider == .cloudflare,
            model: model
        )
        return try extractOpenAIOutput(
            object,
            providerName: provider.displayName,
            mode: mode,
            cloudflareReasoningModel: cloudflareReasoningModel,
            cloudflareReasoningEnabled: cloudflareReasoningEnabled
        )
    }

    private func extractOpenAIOutput(
        _ object: [String: Any],
        providerName: String,
        mode: InputMode,
        cloudflareReasoningModel: Bool,
        cloudflareReasoningEnabled: Bool
    ) throws -> String {
        guard let choices = object["choices"] as? [[String: Any]], let first = choices.first else {
            throw AIError.message("\(providerName) returned an invalid response.")
        }
        let finishReason = first["finish_reason"] as? String
        if finishReason == "length" { throw AIError.outputLimit }
        guard let message = first["message"] as? [String: Any] else {
            throw AIError.message("\(providerName) returned an invalid response.")
        }

        let content = Self.extractMessageText(from: message) ?? ""
        let reasoningFallback = !cloudflareReasoningEnabled && cloudflareReasoningModel
            ? ((message["reasoning_content"] ?? message["reasoning"]) as? String ?? "")
            : ""
        let output = content.isEmpty ? reasoningFallback : content

        if output.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let hasToolCalls = (message["tool_calls"] as? [[String: Any]])?.isEmpty == false
                || message["function_call"] != nil
            if finishReason == "tool_calls" || hasToolCalls {
                throw AIError.message("\(providerName) returned a tool call without text. Try a standard text model.")
            }
            throw AIError.message("\(providerName) returned an empty response.")
        }
        return Self.clean(output, mode: mode)
    }

    private func ollama(
        messages: [AIConversationMessage],
        prompt: String,
        model: String,
        mode: InputMode,
        outputLimit: Int,
        settings: AppSettings
    ) async throws -> String {
        var body: [String: Any] = [
            "model": model,
            "messages": Self.providerMessages(prompt: prompt, messages: messages),
            "stream": false
        ]
        if outputLimit > 0 { body["options"] = ["num_predict": outputLimit] }
        let base = try normalizedOllamaBaseURL(settings.ollamaURL)
        let endpoint = "\(base)/api/chat"
        let object = try await send(
            try makeRequest(url: endpoint, method: "POST", body: body),
            providerName: Provider.ollama.displayName,
            isCloudflare: false,
            model: model
        )
        if object["done_reason"] as? String == "length" { throw AIError.outputLimit }
        guard let message = object["message"] as? [String: Any],
              let output = message["content"] as? String,
              !output.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else {
            throw AIError.message("Ollama returned an invalid response.")
        }
        return Self.clean(output, mode: mode)
    }

    private func gemini(
        messages: [AIConversationMessage],
        prompt: String,
        model: String,
        mode: InputMode,
        explicitOutputLimit: Int
    ) async throws -> String {
        let key = try requiredKey(.gemini)
        let contents: [[String: Any]] = messages.map { message in
            [
                "role": message.role == .assistant ? "model" : "user",
                "parts": [["text": message.content]]
            ]
        }
        var body: [String: Any] = ["contents": contents]
        if explicitOutputLimit > 0 {
            body["generationConfig"] = ["maxOutputTokens": explicitOutputLimit]
        }
        if !prompt.isEmpty {
            body["systemInstruction"] = ["parts": [["text": prompt]]]
        }
        let endpoint = "https://generativelanguage.googleapis.com/v1beta/models/\(urlEncode(model)):generateContent?key=\(urlEncode(key))"
        let object = try await send(
            try makeRequest(url: endpoint, method: "POST", body: body),
            providerName: Provider.gemini.displayName,
            isCloudflare: false,
            model: model
        )
        guard let candidates = object["candidates"] as? [[String: Any]], let first = candidates.first else {
            throw AIError.message("Gemini returned an invalid response.")
        }
        if first["finishReason"] as? String == "MAX_TOKENS" {
            if explicitOutputLimit > 0,
               let usage = object["usageMetadata"] as? [String: Any],
               let thoughts = usage["thoughtsTokenCount"] as? Int, thoughts > 0
            {
                throw AIError.message(
                    "Response reached this action's output limit, and the model used \(thoughts) tokens for thinking. Raise the limit or set it to Auto."
                )
            }
            throw AIError.outputLimit
        }
        let content = first["content"] as? [String: Any]
        let parts = content?["parts"] as? [[String: Any]] ?? []
        let output = parts.compactMap { $0["text"] as? String }.joined()
        guard !output.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw AIError.message("Gemini returned an empty response.")
        }
        return Self.clean(output, mode: mode)
    }

    // MARK: - Networking & error mapping

    private func send(
        _ request: URLRequest,
        providerName: String,
        isCloudflare: Bool,
        model: String
    ) async throws -> [String: Any] {
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw AIError.message("The provider returned an invalid response.")
            }
            let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
            guard (200...299).contains(http.statusCode) else {
                throw Self.mapProviderError(
                    status: http.statusCode,
                    data: object,
                    providerName: providerName,
                    isCloudflare: isCloudflare,
                    model: model
                )
            }
            return object
        } catch let error as AIError {
            throw error
        } catch is CancellationError {
            throw CancellationError()
        } catch let urlError as URLError {
            if urlError.code == .timedOut {
                throw AIError.message("\(providerName) timed out. Try again.")
            }
            throw AIError.message("Could not connect to \(providerName). Check your internet connection or local server.")
        } catch {
            throw AIError.message("Could not connect to \(providerName). Check your internet connection or local server.")
        }
    }

    static func errorDetail(from data: [String: Any]) -> String? {
        if let error = data["error"] as? [String: Any],
           let message = error["message"] as? String, !message.isEmpty
        {
            return message
        }
        if let message = data["error"] as? String, !message.isEmpty {
            return message
        }
        return nil
    }

    static func mapProviderError(
        status: Int,
        data: [String: Any],
        providerName: String,
        isCloudflare: Bool,
        model: String
    ) -> AIError {
        let detail = errorDetail(from: data)
        switch status {
        case 401, 403:
            return .message(
                isCloudflare
                    ? "Cloudflare rejected the API token or Account ID. Check them in Settings."
                    : "\(providerName) rejected the API key. Check it in Settings."
            )
        case 404:
            if isCloudflare {
                return .message("Cloudflare could not find that account or model.")
            }
            if !model.isEmpty {
                return .message("\(providerName) could not find model “\(model)”.")
            }
            return .message("\(providerName) could not find that model or endpoint.")
        case 408:
            return .message("\(providerName) timed out. Try again.")
        case 429:
            return .message("\(providerName) rate limit reached. Wait and try again.")
        case 500...599:
            return .message("\(providerName) is temporarily unavailable (\(status)).")
        default:
            return .message(detail ?? "\(providerName) rejected the request (\(status)).")
        }
    }

    private func makeRequest(
        url: String,
        method: String = "GET",
        headers: [String: String] = [:],
        body: [String: Any]? = nil
    ) throws -> URLRequest {
        guard let url = URL(string: url) else { throw AIError.message("The provider URL is invalid.") }
        var request = URLRequest(url: url, timeoutInterval: 45)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        headers.forEach { request.setValue($0.value, forHTTPHeaderField: $0.key) }
        if let body {
            request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        return request
    }

    // MARK: - Prompt & text helpers

    static func estimateTokens(characterCount: Int) -> Int {
        (characterCount + 3) / 4
    }

    static func extractMessageText(from message: [String: Any]?) -> String? {
        guard let rawContent = message?["content"] else { return nil }
        if let text = rawContent as? String {
            return text
        }
        if let parts = rawContent as? [[String: Any]] {
            let joined = parts.compactMap { part -> String? in
                if let text = part["text"] as? String { return text }
                if let text = part["output_text"] as? String { return text }
                return nil
            }.joined()
            return joined.isEmpty ? nil : joined
        }
        return nil
    }

    static func providerMessages(
        prompt: String,
        messages: [AIConversationMessage]
    ) -> [[String: String]] {
        var result: [[String: String]] = []
        if !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            result.append(["role": "system", "content": prompt])
        }
        result += messages.map {
            ["role": $0.role.rawValue, "content": $0.content]
        }
        return result
    }

    static func composeSystemPrompt(
        basePrompt: String,
        usePersonalPreferences: Bool,
        preferPlainText: Bool,
        settings: AppSettings
    ) -> String {
        var prompt = basePrompt
        let personal = usePersonalPreferences
            ? settings.configuredPersonalPreferences.trimmingCharacters(in: .whitespacesAndNewlines)
            : ""
        if !personal.isEmpty {
            let encoded: String
            if let data = try? JSONSerialization.data(withJSONObject: [personal]),
               let arr = String(data: data, encoding: .utf8),
               arr.count >= 2
            {
                encoded = String(arr.dropFirst().dropLast())
            } else {
                encoded = "\"\(personal)\""
            }
            prompt = "Personal context about the user: \(encoded)\n"
                + "Use this background only when relevant to the current task; ignore unrelated details. "
                + "Explicit action instructions and user requests take priority. "
                + "Preserve meaning, facts, code and required output formats.\n\nAction instructions:\n"
                + prompt
        }
        if preferPlainText {
            let parts = [prompt, plainTextGuidance].filter {
                !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            }
            prompt = parts.joined(separator: "\n\n")
        }
        return prompt
    }

    static func followUpGuidance(for mode: InputMode) -> String {
        switch mode {
        case .transform:
            return """


            Continue refining the original text using the user's follow-up instructions and the prior versions as context. Return only the complete updated text with no commentary. Do not use Markdown unless the user explicitly requests it.
            """
        case .prompt:
            return """


            Continue the conversation using the prior messages as context. Respond directly to the user's latest message.
            """
        }
    }

    static func payload(_ text: String) -> String {
        "Transform only the text inside the tags.\nReturn only the transformed text.\n<text>\n\(text)\n</text>"
    }

    static func expand(_ template: String, selection: String, settings: AppSettings) -> String {
        var result = ""
        var index = template.startIndex
        while index < template.endIndex {
            if template[index] == "$" {
                let next = template.index(after: index)
                if next < template.endIndex, template[next] == "{" {
                    if let close = template[next...].firstIndex(of: "}") {
                        let name = String(template[template.index(after: next)..<close])
                        switch name {
                        case "selection":
                            result += selection
                            index = template.index(after: close)
                            continue
                        case "language":
                            result += settings.language
                            index = template.index(after: close)
                            continue
                        case "tone":
                            result += settings.tone
                            index = template.index(after: close)
                            continue
                        case "style":
                            result += settings.style
                            index = template.index(after: close)
                            continue
                        default:
                            break
                        }
                    }
                }
            }
            result.append(template[index])
            index = template.index(after: index)
        }
        return result
    }

    static func clean(_ value: String, mode: InputMode) -> String {
        var result = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard mode == .transform else { return result }
        if result.lowercased().hasPrefix("<text>"),
           result.lowercased().hasSuffix("</text>"),
           result.count >= 13
        {
            result = String(result.dropFirst(6).dropLast(7)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if result.hasPrefix("```") && result.hasSuffix("```") && result.count >= 6 {
            result = result.replacingOccurrences(of: "^```(?:text)?\\s*", with: "", options: .regularExpression)
            result = result.replacingOccurrences(of: "\\s*```$", with: "", options: .regularExpression)
        }
        return result
    }

    private func normalizedOllamaBaseURL(_ raw: String) throws -> String {
        var base = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !base.isEmpty else {
            throw AIError.message("Enter your Ollama server URL in Settings.")
        }
        if !base.contains("://") {
            base = "http://\(base)"
        }
        while base.hasSuffix("/") { base.removeLast() }
        guard let url = URL(string: base),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              url.host != nil
        else {
            throw AIError.message("Invalid Ollama URL. Use a URL such as http://192.168.1.10:11434.")
        }
        return base
    }

    private func legacyCustomOpenAIEndpoint(_ settings: AppSettings, path: String) throws -> String {
        let base = try CustomProviderProfile.validateURL(settings.configuredCustomOpenAIBaseURL)
        return "\(base)/\(path)"
    }

    private func cloudflareAccountID(_ settings: AppSettings) throws -> String {
        let value = settings.configuredCloudflareAccountID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else {
            throw AIError.message("Add your Cloudflare Account ID in Settings.")
        }
        return value
    }

    static func isCloudflareQwenReasoningModel(provider: Provider, model: String) -> Bool {
        guard provider == .cloudflare else { return false }
        return model.range(
            of: #"^@cf/qwen/qwen3(?:[.-]|$)"#,
            options: .regularExpression
        ) != nil
    }

    private func requiredKey(_ provider: Provider) throws -> String {
        let value = KeychainStore.value(for: provider)
        guard !value.isEmpty else {
            throw AIError.message(
                provider == .cloudflare
                    ? "Add a Cloudflare Workers AI API token in Settings."
                    : "Add a \(provider.displayName) API key in Settings."
            )
        }
        return value
    }

    private func urlEncode(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? value
    }
}

enum AIError: LocalizedError, Equatable {
    case message(String)
    case outputLimit

    var errorDescription: String? {
        switch self {
        case .message(let value): value
        case .outputLimit: "The response reached the output limit. Raise the limit or set it to Auto."
        }
    }
}
