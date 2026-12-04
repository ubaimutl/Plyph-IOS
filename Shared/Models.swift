import Foundation

enum Provider: String, Codable, CaseIterable, Identifiable, Sendable {
    case ollama
    case chatgpt
    case groq
    case cloudflare
    case gemini
    case openrouter
    case cerebras
    case openai
    case vercel
    case bai
    case customOpenAI = "custom_openai"

    var id: String { rawValue }

    /// Standard built-in providers surfaced in pickers. Legacy `.customOpenAI`
    /// is kept in `Provider` for backward-compatible decoding and automatic
    /// migration to named `CustomProviderProfile` entries.
    static var standardCases: [Provider] {
        [
            .ollama,
            .chatgpt,
            .groq,
            .cloudflare,
            .gemini,
            .openrouter,
            .cerebras,
            .openai,
            .vercel,
            .bai
        ]
    }

    var displayName: String {
        switch self {
        case .ollama: "Ollama (local)"
        case .chatgpt: "ChatGPT Account"
        case .groq: "Groq"
        case .cloudflare: "Cloudflare Workers AI"
        case .gemini: "Gemini"
        case .openrouter: "OpenRouter"
        case .cerebras: "Cerebras"
        case .openai: "OpenAI"
        case .vercel: "Vercel AI Gateway"
        case .bai: "B.AI"
        case .customOpenAI: "Custom OpenAI-Compatible"
        }
    }

    var supportsAPIKey: Bool {
        self != .ollama && self != .chatgpt
    }

    var requiresAPIKey: Bool {
        self != .ollama && self != .chatgpt && self != .customOpenAI
    }

    var credentialLabel: String {
        switch self {
        case .cloudflare: "API token"
        case .customOpenAI: "API key (optional)"
        default: "API key"
        }
    }

    var freeUsageNote: String? {
        switch self {
        case .chatgpt:
            "Sign in with your ChatGPT account without an OpenAI API key."
        case .groq:
            "Free plan available. Limits vary by model and account."
        case .cloudflare:
            "Free tier includes 10,000 Neurons per day."
        case .cerebras:
            "Free plan available. Limits vary by model and account."
        case .vercel:
            "Free accounts receive $5 of AI Gateway credit every 30 days after the first request."
        default:
            nil
        }
    }

    var defaultModel: String {
        switch self {
        case .ollama: "qwen3:4b"
        case .chatgpt: ""
        case .groq: "openai/gpt-oss-20b"
        case .cloudflare: "@cf/qwen/qwen3-30b-a3b-fp8"
        case .gemini: "gemini-3.5-flash-lite"
        case .openrouter: "openrouter/free"
        case .cerebras: "gpt-oss-120b"
        case .openai: "gpt-4.1-mini"
        case .vercel: "openai/gpt-5.4-mini"
        case .bai: "deepseek-v4-flash"
        case .customOpenAI: ""
        }
    }
}

struct ModelOption: Codable, Equatable, Identifiable, Hashable, Sendable {
    var id: String
    var name: String

    init(id: String, name: String? = nil) {
        self.id = id
        self.name = (name?.isEmpty == false) ? name! : id
    }
}

struct ProviderAdvancedOptions: Codable, Equatable, Sendable {
    var temperature: Double?
    var reasoningEffort: String?
    var extraParametersJSON: String?

    var isEmpty: Bool {
        temperature == nil
            && (reasoningEffort?.isEmpty ?? true)
            && (extraParametersJSON?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
    }

    static let supportedReasoningEfforts: [String] = [
        "", "none", "minimal", "low", "medium", "high", "xhigh"
    ]

    static let reservedParameters: Set<String> = [
        "model", "messages", "stream", "stream_options", "max_tokens",
        "max_completion_tokens", "input", "prompt", "n",
        "__proto__", "constructor", "prototype"
    ]

    static func formatJSONObject(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let data = trimmed.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let formatted = try? JSONSerialization.data(
                  withJSONObject: object,
                  options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
              ),
              let string = String(data: formatted, encoding: .utf8)
        else { return nil }
        return string
    }

    func validatedExtraParameters() throws -> [String: Any] {
        let raw = (extraParametersJSON ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return [:] }
        guard raw.utf8.count <= 16_384 else {
            throw AIError.message("Extra request parameters is too large.")
        }
        guard let data = raw.data(using: .utf8) else {
            throw AIError.message("Extra request parameters must be valid UTF-8 JSON.")
        }
        let jsonValue: Any
        do {
            jsonValue = try JSONSerialization.jsonObject(with: data)
        } catch {
            throw AIError.message("Extra request parameters must be a valid JSON object.")
        }
        guard let parsed = jsonValue as? [String: Any] else {
            throw AIError.message("Extra request parameters must be a JSON object wrapped in { }.")
        }
        for key in parsed.keys where Self.reservedParameters.contains(key) {
            throw AIError.message("“\(key)” is controlled by Plyph and cannot be overridden here.")
        }
        return parsed
    }

    func validate() throws {
        if let temperature {
            guard temperature.isFinite, temperature >= 0, temperature <= 2 else {
                throw AIError.message("Temperature must be a number from 0 to 2, or left blank.")
            }
        }
        if let effort = reasoningEffort, !effort.isEmpty {
            guard Self.supportedReasoningEfforts.contains(effort) else {
                throw AIError.message("Choose a supported reasoning effort.")
            }
        }
        _ = try validatedExtraParameters()
    }
}

struct CustomProviderProfile: Codable, Identifiable, Equatable, Sendable {
    var id: String
    var name: String
    var url: String
    var model: String
    var advanced: ProviderAdvancedOptions?
    var hasCustomHeaders: Bool

    init(
        id: String = "custom:\(UUID().uuidString)",
        name: String,
        url: String,
        model: String,
        advanced: ProviderAdvancedOptions? = nil,
        hasCustomHeaders: Bool = false
    ) {
        self.id = id
        self.name = name
        self.url = url
        self.model = model
        self.advanced = (advanced?.isEmpty ?? true) ? nil : advanced
        self.hasCustomHeaders = hasCustomHeaders
    }

    var normalizedBaseURL: String {
        var trimmed = url.trimmingCharacters(in: .whitespacesAndNewlines)
        while trimmed.hasSuffix("/") {
            trimmed.removeLast()
        }
        if trimmed.hasSuffix("/chat/completions") {
            trimmed.removeLast("/chat/completions".count)
        }
        return trimmed
    }

    struct Preset: Identifiable, Equatable, Sendable {
        var id: String { name }
        let name: String
        let url: String
        let defaultModel: String
    }

    static let presets: [Preset] = [
        Preset(name: "LM Studio (local)", url: "http://127.0.0.1:1234/v1", defaultModel: "local-model"),
        Preset(name: "OpenAI-compatible (local)", url: "http://127.0.0.1:8080/v1", defaultModel: "local-model"),
        Preset(name: "Mistral AI", url: "https://api.mistral.ai/v1", defaultModel: "mistral-small-latest"),
        Preset(name: "DeepSeek", url: "https://api.deepseek.com/v1", defaultModel: "deepseek-chat"),
        Preset(name: "Together AI", url: "https://api.together.xyz/v1", defaultModel: "meta-llama/Llama-3.3-70B-Instruct-Turbo"),
        Preset(name: "xAI", url: "https://api.x.ai/v1", defaultModel: "grok-3-mini")
    ]

    static let forbiddenHeaders: Set<String> = [
        "host", "content-length", "content-type", "transfer-encoding", "connection"
    ]

    static func validateURL(_ rawURL: String) throws -> String {
        var trimmed = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        while trimmed.hasSuffix("/") { trimmed.removeLast() }
        if trimmed.hasSuffix("/chat/completions") {
            trimmed.removeLast("/chat/completions".count)
        }
        guard let parsed = URL(string: trimmed),
              let scheme = parsed.scheme?.lowercased(),
              (scheme == "http" || scheme == "https"),
              let host = parsed.host, !host.isEmpty,
              parsed.user == nil, parsed.password == nil,
              parsed.query == nil, parsed.fragment == nil
        else {
            throw AIError.message(
                "Enter an HTTP or HTTPS base URL without credentials, a query, or a fragment."
            )
        }
        return trimmed
    }

    static func validateHeadersJSON(_ jsonText: String) throws -> [String: String] {
        let trimmed = jsonText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [:] }
        guard trimmed.utf8.count <= 16_384 else {
            throw AIError.message("Custom headers is too large.")
        }
        guard let data = trimmed.data(using: .utf8),
              let parsed = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else {
            throw AIError.message("Custom headers must be a valid JSON object.")
        }
        var result: [String: String] = [:]
        var seenLower = Set<String>()
        let headerRegex = try? NSRegularExpression(pattern: #"^[!#$%&'*+.^_`|~0-9A-Za-z-]+$"#)
        for (name, rawVal) in parsed {
            let lower = name.lowercased()
            let range = NSRange(name.startIndex..., in: name)
            let validName = !name.isEmpty
                && !forbiddenHeaders.contains(lower)
                && (headerRegex?.firstMatch(in: name, range: range) != nil)
            guard validName else {
                throw AIError.message("“\(name)” is not an allowed custom header.")
            }
            guard seenLower.insert(lower).inserted else {
                throw AIError.message("The header “\(name)” is duplicated.")
            }
            guard let value = rawVal as? String,
                  !value.contains("\r"), !value.contains("\n"), !value.contains("\0")
            else {
                throw AIError.message("Header values must be strings without line breaks.")
            }
            result[name] = value
        }
        return result
    }

    static func customHeadersKeychainAccount(for providerID: String) -> String {
        "headers:\(providerID)"
    }
}

struct ProviderChoice: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let isCustom: Bool
    let builtIn: Provider?
    let customProfile: CustomProviderProfile?
}

enum ProviderDirectory {
    static func choices(customProviders: [CustomProviderProfile], includeLegacyCustom: Bool = false) -> [ProviderChoice] {
        var list = Provider.standardCases.map {
            ProviderChoice(id: $0.id, name: $0.displayName, isCustom: false, builtIn: $0, customProfile: nil)
        }
        if includeLegacyCustom {
            list.append(
                ProviderChoice(
                    id: Provider.customOpenAI.id,
                    name: Provider.customOpenAI.displayName,
                    isCustom: false,
                    builtIn: .customOpenAI,
                    customProfile: nil
                )
            )
        }
        list += customProviders.map {
            ProviderChoice(id: $0.id, name: $0.name, isCustom: true, builtIn: nil, customProfile: $0)
        }
        return list
    }

    static func displayName(for id: String, customProviders: [CustomProviderProfile] = []) -> String {
        if let builtIn = Provider(rawValue: id) {
            return builtIn.displayName
        }
        if let custom = customProviders.first(where: { $0.id == id }) {
            return custom.name
        }
        return "Provider"
    }

    static func formatBadge(
        settings: AppSettings,
        providerOverride: String? = nil,
        modelOverride: String? = nil
    ) -> String {
        let overrideID = (providerOverride ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let providerID = overrideID.isEmpty ? settings.resolvedActiveProviderID : overrideID
        guard !providerID.isEmpty else { return "AI" }

        let name = displayName(for: providerID, customProviders: settings.savedCustomProviders)
        let overrideModel = (modelOverride ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        var model = overrideModel.isEmpty ? settings.model(forProviderID: providerID) : overrideModel

        if providerID == Provider.chatgpt.id && model.isEmpty {
            model = "Auto"
        }
        guard !model.isEmpty else { return name }

        var shortModel: String
        if let slash = model.lastIndex(of: "/") {
            shortModel = String(model[model.index(after: slash)...])
        } else {
            shortModel = model
        }
        if shortModel.count > 26 {
            shortModel = String(shortModel.prefix(25)) + "…"
        }
        return "\(name) · \(shortModel)"
    }
}

enum InputMode: String, Codable, CaseIterable, Sendable {
    case transform
    case prompt
}

enum ActionOutputBehavior: String, Codable, CaseIterable, Hashable, Identifiable, Sendable {
    case preview
    case replaceSelection
    case copyToClipboard
    case insertBeforeSelection
    case insertAfterSelection
    case openInAsk

    var id: String { rawValue }

    var title: String {
        switch self {
        case .preview: "Preview"
        case .replaceSelection: "Replace Selection"
        case .copyToClipboard: "Copy to Clipboard"
        case .insertBeforeSelection: "Insert Before Selection"
        case .insertAfterSelection: "Insert After Selection"
        case .openInAsk: "Open in Ask"
        }
    }

    var primaryButtonLabel: String {
        switch self {
        case .insertBeforeSelection: "Insert Before"
        case .insertAfterSelection: "Insert After"
        case .copyToClipboard: "Copy"
        default: "Replace"
        }
    }
}

struct SelectionContext: Equatable, Sendable {
    let text: String
    let isEditable: Bool

    init(text: String, isEditable: Bool = true) {
        self.text = text
        self.isEditable = isEditable
    }

    var trimmedText: String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var isSingleWord: Bool {
        let parts = trimmedText.split(whereSeparator: { $0.isWhitespace })
        return parts.count == 1 && !parts[0].isEmpty
    }

    var isURL: Bool {
        guard let expression = try? NSRegularExpression(pattern: #"(?i)^https?://[^\s]+$"#),
              !trimmedText.isEmpty else { return false }
        return expression.firstMatch(
            in: trimmedText,
            range: NSRange(trimmedText.startIndex..., in: trimmedText)
        ) != nil
    }

    var isEmailAddress: Bool {
        guard let expression = try? NSRegularExpression(pattern: #"(?i)^[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}$"#),
              !trimmedText.isEmpty else { return false }
        return expression.firstMatch(
            in: trimmedText,
            range: NSRange(trimmedText.startIndex..., in: trimmedText)
        ) != nil
    }

    var looksLikeCode: Bool {
        let value = trimmedText
        guard !value.isEmpty else { return false }
        let codeTokens = [
            "func ", "class ", "struct ", "enum ", "import ", "return ",
            "const ", "let ", "var ", "def ", "=>", "</", "#include", "SELECT "
        ]
        if codeTokens.contains(where: { value.localizedCaseInsensitiveContains($0) }) {
            return true
        }
        if value.contains("{") && value.contains("}") { return true }
        if value.contains("(") && value.contains(")") && value.contains(";") { return true }
        let lines = value.split(separator: "\n", omittingEmptySubsequences: false)
        let indented = lines.filter { $0.hasPrefix("    ") || $0.hasPrefix("\t") }.count
        return lines.count >= 2 && indented >= max(1, lines.count / 3)
    }
}

enum ActionVisibilityCondition: Equatable, Codable, Identifiable, Sendable {
    case always
    case editableTextOnly
    case singleWord
    case url
    case emailAddress
    case looksLikeCode
    case minimumLength(Int)
    case maximumLength(Int)
    case appBundleIdentifier(String)
    case excludedAppBundleIdentifier(String)

    var id: String {
        switch self {
        case .always: "always"
        case .editableTextOnly: "editable"
        case .singleWord: "single-word"
        case .url: "url"
        case .emailAddress: "email"
        case .looksLikeCode: "code"
        case .minimumLength(let value): "min:\(value)"
        case .maximumLength(let value): "max:\(value)"
        case .appBundleIdentifier(let value): "app:\(value.lowercased())"
        case .excludedAppBundleIdentifier(let value): "not-app:\(value.lowercased())"
        }
    }

    var title: String {
        switch self {
        case .always: "Always"
        case .editableTextOnly: "Editable text only"
        case .singleWord: "Single word"
        case .url: "URL"
        case .emailAddress: "Email address"
        case .looksLikeCode: "Looks like code"
        case .minimumLength(let value): "At least \(value) characters"
        case .maximumLength(let value): "At most \(value) characters"
        case .appBundleIdentifier(let value): "Only in \(value)"
        case .excludedAppBundleIdentifier(let value): "Not in \(value)"
        }
    }

    func matches(_ context: SelectionContext) -> Bool {
        switch self {
        case .always: true
        case .editableTextOnly: context.isEditable
        case .singleWord: context.isSingleWord
        case .url: context.isURL
        case .emailAddress: context.isEmailAddress
        case .looksLikeCode: context.looksLikeCode
        case .minimumLength(let value): context.text.count >= max(0, value)
        case .maximumLength(let value): context.text.count <= max(0, value)
        case .appBundleIdentifier, .excludedAppBundleIdentifier:
            // iOS keyboard extensions cannot inspect host app bundle IDs reliably.
            true
        }
    }

    private enum CodingKeys: String, CodingKey { case type, value }
    private enum Kind: String, Codable {
        case always, editableTextOnly, singleWord, url, emailAddress, looksLikeCode
        case minimumLength, maximumLength, appBundleIdentifier, excludedAppBundleIdentifier
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let kind = try container.decode(Kind.self, forKey: .type)
        switch kind {
        case .always: self = .always
        case .editableTextOnly: self = .editableTextOnly
        case .singleWord: self = .singleWord
        case .url: self = .url
        case .emailAddress: self = .emailAddress
        case .looksLikeCode: self = .looksLikeCode
        case .minimumLength:
            self = .minimumLength(try container.decodeIfPresent(Int.self, forKey: .value) ?? 0)
        case .maximumLength:
            self = .maximumLength(try container.decodeIfPresent(Int.self, forKey: .value) ?? 0)
        case .appBundleIdentifier:
            self = .appBundleIdentifier(try container.decodeIfPresent(String.self, forKey: .value) ?? "")
        case .excludedAppBundleIdentifier:
            self = .excludedAppBundleIdentifier(try container.decodeIfPresent(String.self, forKey: .value) ?? "")
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .always: try container.encode(Kind.always, forKey: .type)
        case .editableTextOnly: try container.encode(Kind.editableTextOnly, forKey: .type)
        case .singleWord: try container.encode(Kind.singleWord, forKey: .type)
        case .url: try container.encode(Kind.url, forKey: .type)
        case .emailAddress: try container.encode(Kind.emailAddress, forKey: .type)
        case .looksLikeCode: try container.encode(Kind.looksLikeCode, forKey: .type)
        case .minimumLength(let value):
            try container.encode(Kind.minimumLength, forKey: .type)
            try container.encode(max(0, value), forKey: .value)
        case .maximumLength(let value):
            try container.encode(Kind.maximumLength, forKey: .type)
            try container.encode(max(0, value), forKey: .value)
        case .appBundleIdentifier(let value):
            try container.encode(Kind.appBundleIdentifier, forKey: .type)
            try container.encode(value.lowercased(), forKey: .value)
        case .excludedAppBundleIdentifier(let value):
            try container.encode(Kind.excludedAppBundleIdentifier, forKey: .type)
            try container.encode(value.lowercased(), forKey: .value)
        }
    }
}

enum KeyboardHapticStrength: String, Codable, CaseIterable, Identifiable, Sendable {
    case subtle
    case standard
    case strong

    var id: String { rawValue }

    var title: String {
        switch self {
        case .subtle: "Light"
        case .standard: "Standard"
        case .strong: "Crisp"
        }
    }

    var characterIntensity: Double {
        switch self {
        case .subtle: 0.48
        case .standard: 0.70
        case .strong: 0.92
        }
    }

    var modifierIntensity: Double {
        switch self {
        case .subtle: 0.62
        case .standard: 0.84
        case .strong: 1.0
        }
    }
}

enum AppTheme: String, Codable, CaseIterable, Identifiable, Sendable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }
}

enum KeyboardLanguage: String, Codable, CaseIterable, Identifiable, Sendable {
    case english
    case german
    case arabic
    case french
    case spanish
    case italian
    case portuguese
    case dutch
    case turkish
    case russian

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .english: "English"
        case .german: "Deutsch"
        case .arabic: "العربية"
        case .french: "Français"
        case .spanish: "Español"
        case .italian: "Italiano"
        case .portuguese: "Português"
        case .dutch: "Nederlands"
        case .turkish: "Türkçe"
        case .russian: "Русский"
        }
    }

    var shortCode: String {
        switch self {
        case .english: "EN"
        case .german: "DE"
        case .arabic: "AR"
        case .french: "FR"
        case .spanish: "ES"
        case .italian: "IT"
        case .portuguese: "PT"
        case .dutch: "NL"
        case .turkish: "TR"
        case .russian: "RU"
        }
    }

    var spaceLabel: String {
        switch self {
        case .english: "space"
        case .german: "Leerzeichen"
        case .arabic: "مسافة"
        case .french: "espace"
        case .spanish: "espacio"
        case .italian: "spazio"
        case .portuguese: "espaço"
        case .dutch: "spatie"
        case .turkish: "boşluk"
        case .russian: "пробел"
        }
    }

    var returnLabel: String {
        switch self {
        case .english: "return"
        case .german: "Eingabe"
        case .arabic: "رجوع"
        case .french: "retour"
        case .spanish: "intro"
        case .italian: "invio"
        case .portuguese: "retorno"
        case .dutch: "return"
        case .turkish: "dönüş"
        case .russian: "ввод"
        }
    }

    var lettersLabel: String {
        switch self {
        case .arabic: "أبج"
        case .russian: "АБВ"
        default: "ABC"
        }
    }

    var supportsShift: Bool {
        self != .arabic
    }
}

struct AppSettings: Codable, Equatable, Sendable {
    static let defaultPromptCorrect =
        "Correct grammar, spelling, punctuation, clarity, and style. Preserve the language, meaning, and tone. Return only the corrected text, unchanged if already correct."
    static let defaultPromptRewrite =
        "Rewrite for clarity and natural flow. Preserve the language, meaning, and tone. Add no ideas or commentary. Return only the improved text."
    static let defaultPromptRun =
        "Follow the provided instruction precisely. Produce the requested result directly. Do not add introductory commentary unless requested."

    var provider: Provider = .groq
    var models: [String: String] = Dictionary(
        uniqueKeysWithValues: Provider.allCases.map { ($0.id, $0.defaultModel) }
    )
    var ollamaURL = "http://127.0.0.1:11434"

    // Legacy & optional values keep settings saved by earlier releases decodable.
    var customOpenAIBaseURL: String?
    var cloudflareAccountID: String?
    var cloudflareReasoningEnabled: Bool?
    var promptCorrect = AppSettings.defaultPromptCorrect
    var promptRewrite = AppSettings.defaultPromptRewrite
    var promptRun = AppSettings.defaultPromptRun
    var runProviderID = ""
    var runModel = ""
    var runInputLimit = 0
    var runOutputLimit = 0
    var reviewBeforeKeyboardReplacement = true
    var conversationalReviewEnabled: Bool?
    var language = "English"
    var tone = "professional"
    var style = "clear and concise"
    var keyboardLanguageIDs: [String]?

    // Upgraded settings (aligned with Plyph-Macos + iOS 26 keyboard experience)
    var activeProviderID: String?
    var customProviders: [CustomProviderProfile]?
    var chatGptAccountID: String?
    var chatGptThinkingEffort: String?
    var personalPreferences: String?
    var askUsePersonalPreferences: Bool?
    var correctUsePersonalPreferences: Bool?
    var rewriteUsePersonalPreferences: Bool?
    var promptUsePersonalPreferences: Bool?
    var preferPlainText: Bool?
    var previewShowChanges: Bool?
    var appTheme: AppTheme?
    var keyboardHapticsEnabled: Bool?
    var keyboardHapticStrength: KeyboardHapticStrength?
    var keyboardSoundEnabled: Bool?
    var doubleSpacePeriodEnabled: Bool?
    var historyEnabled: Bool?
    var historyRetentionLimit: Int?
    var pinnedQuickActionIDs: [String]?

    // MARK: Computed accessors with clean defaults

    var resolvedActiveProviderID: String {
        get {
            let explicit = activeProviderID?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !explicit.isEmpty {
                if Provider(rawValue: explicit) != nil || customProvider(for: explicit) != nil {
                    return explicit
                }
            }
            return provider.id
        }
        set {
            activeProviderID = newValue
            if let builtIn = Provider(rawValue: newValue) {
                provider = builtIn
            }
        }
    }

    var savedCustomProviders: [CustomProviderProfile] {
        get { customProviders ?? [] }
        set { customProviders = newValue }
    }

    func customProvider(for id: String) -> CustomProviderProfile? {
        savedCustomProviders.first { $0.id == id }
    }

    var allProviderChoices: [ProviderChoice] {
        ProviderDirectory.choices(
            customProviders: savedCustomProviders,
            includeLegacyCustom: provider == .customOpenAI && savedCustomProviders.isEmpty
        )
    }

    var enabledKeyboardLanguages: [KeyboardLanguage] {
        let ids = keyboardLanguageIDs ?? [KeyboardLanguage.english.rawValue]
        let languages = ids.compactMap(KeyboardLanguage.init(rawValue:))
        return languages.isEmpty ? [.english] : languages
    }

    var configuredCustomOpenAIBaseURL: String {
        get { customOpenAIBaseURL ?? "" }
        set { customOpenAIBaseURL = newValue }
    }

    var configuredCloudflareAccountID: String {
        get { cloudflareAccountID ?? "" }
        set { cloudflareAccountID = newValue }
    }

    var isCloudflareReasoningEnabled: Bool {
        get { cloudflareReasoningEnabled ?? false }
        set { cloudflareReasoningEnabled = newValue }
    }

    var isConversationalReviewEnabled: Bool {
        get { conversationalReviewEnabled ?? true }
        set { conversationalReviewEnabled = newValue }
    }

    var configuredChatGptAccountID: String {
        get { chatGptAccountID ?? "" }
        set { chatGptAccountID = newValue }
    }

    var configuredChatGptThinkingEffort: String {
        get {
            let value = chatGptThinkingEffort?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return value.isEmpty ? "auto" : value
        }
        set { chatGptThinkingEffort = newValue }
    }

    var configuredPersonalPreferences: String {
        get { personalPreferences ?? "" }
        set { personalPreferences = newValue }
    }

    var isAskUsingPersonalPreferences: Bool {
        get { askUsePersonalPreferences ?? true }
        set { askUsePersonalPreferences = newValue }
    }

    var isCorrectUsingPersonalPreferences: Bool {
        get { correctUsePersonalPreferences ?? true }
        set { correctUsePersonalPreferences = newValue }
    }

    var isRewriteUsingPersonalPreferences: Bool {
        get { rewriteUsePersonalPreferences ?? true }
        set { rewriteUsePersonalPreferences = newValue }
    }

    var isPromptUsingPersonalPreferences: Bool {
        get { promptUsePersonalPreferences ?? true }
        set { promptUsePersonalPreferences = newValue }
    }

    var prefersPlainText: Bool {
        get { preferPlainText ?? true }
        set { preferPlainText = newValue }
    }

    var showsChangesByDefault: Bool {
        get { previewShowChanges ?? false }
        set { previewShowChanges = newValue }
    }

    var resolvedAppTheme: AppTheme {
        get { appTheme ?? .system }
        set { appTheme = newValue }
    }

    var isKeyboardHapticsEnabled: Bool {
        get { keyboardHapticsEnabled ?? true }
        set { keyboardHapticsEnabled = newValue }
    }

    var resolvedKeyboardHapticStrength: KeyboardHapticStrength {
        get { keyboardHapticStrength ?? .standard }
        set { keyboardHapticStrength = newValue }
    }

    var isKeyboardSoundEnabled: Bool {
        get { keyboardSoundEnabled ?? false }
        set { keyboardSoundEnabled = newValue }
    }

    var isDoubleSpacePeriodEnabled: Bool {
        get { doubleSpacePeriodEnabled ?? true }
        set { doubleSpacePeriodEnabled = newValue }
    }

    var isHistoryEnabled: Bool {
        get { historyEnabled ?? false }
        set { historyEnabled = newValue }
    }

    var resolvedHistoryRetentionLimit: Int {
        get { max(10, historyRetentionLimit ?? 100) }
        set { historyRetentionLimit = max(10, newValue) }
    }

    func model(for provider: Provider) -> String {
        model(forProviderID: provider.id)
    }

    func model(forProviderID providerID: String) -> String {
        if let custom = customProvider(for: providerID) {
            return custom.model.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let value = models[providerID]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !value.isEmpty {
            return value
        }
        return Provider(rawValue: providerID)?.defaultModel ?? ""
    }

    mutating func setModel(_ model: String, forProviderID providerID: String) {
        if var profiles = customProviders,
           let index = profiles.firstIndex(where: { $0.id == providerID })
        {
            profiles[index].model = model
            customProviders = profiles
            return
        }
        models[providerID] = model
    }
}

struct CustomAction: Codable, Identifiable, Equatable, Sendable {
    var id: String
    var name: String
    var prompt: String
    var icon: String
    var enabled: Bool
    var providerID: String
    var model: String
    var inputMode: InputMode
    // Optional keeps custom actions saved by earlier versions decodable.
    var readsClipboard: Bool?
    var plainTextOutput: Bool?
    var usePersonalPreferences: Bool?
    var outputBehavior: ActionOutputBehavior?
    var visibilityConditions: [ActionVisibilityCondition]?
    var sourceCatalogID: String?
    var inputLimit: Int
    var outputLimit: Int

    init(
        id: String = UUID().uuidString,
        name: String = "",
        prompt: String = "",
        icon: String = "",
        enabled: Bool = true,
        providerID: String = "",
        model: String = "",
        inputMode: InputMode = .transform,
        readsClipboard: Bool? = nil,
        plainTextOutput: Bool? = nil,
        usePersonalPreferences: Bool? = true,
        outputBehavior: ActionOutputBehavior? = .preview,
        visibilityConditions: [ActionVisibilityCondition]? = [],
        sourceCatalogID: String? = nil,
        inputLimit: Int = 0,
        outputLimit: Int = 0
    ) {
        self.id = id
        self.name = name
        self.prompt = prompt
        self.icon = Self.sanitizeIcon(icon)
        self.enabled = enabled
        self.providerID = providerID
        self.model = model
        self.inputMode = inputMode
        self.readsClipboard = readsClipboard
        self.plainTextOutput = plainTextOutput
        self.usePersonalPreferences = usePersonalPreferences
        self.outputBehavior = outputBehavior
        self.visibilityConditions = visibilityConditions?.filter { $0 != .always }
        self.sourceCatalogID = sourceCatalogID
        self.inputLimit = max(0, inputLimit)
        self.outputLimit = max(0, outputLimit)
    }

    enum CodingKeys: String, CodingKey {
        case id, name, prompt, icon, enabled, providerID, provider, model
        case inputMode, readsClipboard, plainTextOutput, usePersonalPreferences
        case outputBehavior, visibilityConditions, sourceCatalogID
        case inputLimit, outputLimit
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
        prompt = try container.decodeIfPresent(String.self, forKey: .prompt) ?? ""
        icon = Self.sanitizeIcon(try container.decodeIfPresent(String.self, forKey: .icon))
        enabled = try container.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        let decodedProviderID = try container.decodeIfPresent(String.self, forKey: .providerID)
            ?? container.decodeIfPresent(String.self, forKey: .provider)
            ?? ""
        providerID = decodedProviderID
        model = try container.decodeIfPresent(String.self, forKey: .model) ?? ""
        inputMode = try container.decodeIfPresent(InputMode.self, forKey: .inputMode) ?? .transform
        readsClipboard = try container.decodeIfPresent(Bool.self, forKey: .readsClipboard)
        plainTextOutput = try container.decodeIfPresent(Bool.self, forKey: .plainTextOutput)
        usePersonalPreferences = try container.decodeIfPresent(Bool.self, forKey: .usePersonalPreferences)
        outputBehavior = try? container.decodeIfPresent(ActionOutputBehavior.self, forKey: .outputBehavior)
        visibilityConditions = try? container.decodeIfPresent([ActionVisibilityCondition].self, forKey: .visibilityConditions)
        sourceCatalogID = try container.decodeIfPresent(String.self, forKey: .sourceCatalogID)
        inputLimit = max(0, try container.decodeIfPresent(Int.self, forKey: .inputLimit) ?? 0)
        outputLimit = max(0, try container.decodeIfPresent(Int.self, forKey: .outputLimit) ?? 0)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encode(prompt, forKey: .prompt)
        try container.encode(icon, forKey: .icon)
        try container.encode(enabled, forKey: .enabled)
        try container.encode(providerID, forKey: .providerID)
        try container.encode(model, forKey: .model)
        try container.encode(inputMode, forKey: .inputMode)
        try container.encodeIfPresent(readsClipboard, forKey: .readsClipboard)
        try container.encodeIfPresent(plainTextOutput, forKey: .plainTextOutput)
        try container.encodeIfPresent(usePersonalPreferences, forKey: .usePersonalPreferences)
        try container.encodeIfPresent(outputBehavior, forKey: .outputBehavior)
        try container.encodeIfPresent(visibilityConditions, forKey: .visibilityConditions)
        try container.encodeIfPresent(sourceCatalogID, forKey: .sourceCatalogID)
        try container.encode(inputLimit, forKey: .inputLimit)
        try container.encode(outputLimit, forKey: .outputLimit)
    }

    var usesClipboard: Bool { readsClipboard ?? false }
    var usesPlainTextOutput: Bool { plainTextOutput ?? true }
    var usesPersonalPreferences: Bool { usePersonalPreferences ?? true }
    var resolvedOutputBehavior: ActionOutputBehavior { outputBehavior ?? .preview }
    var resolvedVisibilityConditions: [ActionVisibilityCondition] {
        (visibilityConditions ?? []).filter { $0 != .always }
    }

    static func sanitizeIcon(_ value: String?) -> String {
        value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    var resolvedIconName: String {
        let explicit = Self.sanitizeIcon(icon)
        if !explicit.isEmpty, ActionSymbol.isValidSymbol(explicit) {
            return explicit
        }
        if let sourceCatalogID,
           let template = ActionCatalogStore.shared.actions.first(where: { $0.id == sourceCatalogID })
        {
            let catalogIcon = Self.sanitizeIcon(template.icon)
            if !catalogIcon.isEmpty, ActionSymbol.isValidSymbol(catalogIcon) {
                return catalogIcon
            }
        }
        if let starter = Self.starterActions.first(where: { $0.id == id }),
           !starter.icon.isEmpty,
           ActionSymbol.isValidSymbol(starter.icon)
        {
            return starter.icon
        }
        return "sparkles"
    }

    static let starterActions: [CustomAction] = [
        CustomAction(
            id: "starter-summarize-v1",
            name: "Summarize",
            prompt: "Summarize the selected text as a concise paragraph or short bullet list, whichever is clearer. Preserve key facts, names, numbers, and conclusions. Add no commentary. Return only the summary.",
            icon: "doc.plaintext"
        ),
        CustomAction(
            id: "starter-translate-v1",
            name: "Translate",
            prompt: "Translate the selected text into ${language}. Preserve its meaning, tone, formatting, names, and technical terms. Return only the translation.",
            icon: "globe"
        ),
        CustomAction(
            id: "starter-tone-v1",
            name: "Adjust tone",
            prompt: "Rewrite the selected text in a ${tone} tone. Preserve its language, meaning, facts, and essential formatting. Return only the revised text.",
            icon: "slider.horizontal.3"
        )
    ]

    static func formatTokenLimit(_ value: Int) -> String {
        guard value > 0 else { return "Auto" }
        return value % 1000 == 0 ? "\(value / 1000)K" : String(value)
    }
}

enum BuiltInAction: String, CaseIterable, Identifiable, Sendable {
    case correct = "Correct"
    case rewrite = "Rewrite"
    case runPrompt = "Run prompt"

    var id: String { rawValue }

    var actionKey: String {
        switch self {
        case .correct: "builtin:correct"
        case .rewrite: "builtin:rewrite"
        case .runPrompt: "builtin:prompt"
        }
    }

    var systemImage: String {
        switch self {
        case .correct: "wand.and.stars"
        case .rewrite: "square.and.pencil"
        case .runPrompt: "paperplane.fill"
        }
    }

    func request(settings: AppSettings) -> ActionRequest {
        switch self {
        case .correct:
            ActionRequest(
                actionKey: actionKey,
                label: rawValue,
                systemImage: systemImage,
                prompt: settings.promptCorrect,
                inputMode: .transform,
                plainTextOutput: true,
                usePersonalPreferences: settings.isCorrectUsingPersonalPreferences
            )
        case .rewrite:
            ActionRequest(
                actionKey: actionKey,
                label: rawValue,
                systemImage: systemImage,
                prompt: settings.promptRewrite,
                inputMode: .transform,
                plainTextOutput: true,
                usePersonalPreferences: settings.isRewriteUsingPersonalPreferences
            )
        case .runPrompt:
            ActionRequest(
                actionKey: actionKey,
                label: rawValue,
                systemImage: systemImage,
                prompt: settings.promptRun,
                inputMode: .prompt,
                plainTextOutput: false,
                usePersonalPreferences: settings.isPromptUsingPersonalPreferences,
                providerID: settings.runProviderID,
                model: settings.runModel,
                inputLimit: settings.runInputLimit,
                outputLimit: settings.runOutputLimit
            )
        }
    }
}

struct ActionRequest: Identifiable, Equatable, Sendable {
    let id = UUID()
    var actionKey: String = ""
    var label: String
    var systemImage: String? = nil
    var prompt: String
    var inputMode: InputMode
    var readsClipboard = false
    var plainTextOutput = false
    var usePersonalPreferences = true
    var outputBehavior: ActionOutputBehavior = .preview
    var visibilityConditions: [ActionVisibilityCondition] = []
    var providerID = ""
    var model = ""
    var inputLimit = 0
    var outputLimit = 0

    func isVisible(in context: SelectionContext?) -> Bool {
        guard let context, !visibilityConditions.isEmpty else { return true }
        return visibilityConditions.allSatisfy { $0.matches(context) }
    }
}

struct AIConversationMessage: Equatable, Sendable {
    enum Role: String, Equatable, Sendable {
        case user
        case assistant
    }

    var role: Role
    var content: String
}

extension CustomAction {
    var actionKey: String { "custom:\(id)" }

    var request: ActionRequest {
        ActionRequest(
            actionKey: actionKey,
            label: name,
            systemImage: resolvedIconName,
            prompt: prompt,
            inputMode: inputMode,
            readsClipboard: usesClipboard,
            plainTextOutput: usesPlainTextOutput,
            usePersonalPreferences: usesPersonalPreferences,
            outputBehavior: resolvedOutputBehavior,
            visibilityConditions: resolvedVisibilityConditions,
            providerID: providerID,
            model: model,
            inputLimit: inputLimit,
            outputLimit: outputLimit
        )
    }
}
