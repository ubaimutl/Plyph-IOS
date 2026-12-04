import XCTest
@testable import Plyph

final class PlyphTests: XCTestCase {
    func testBuiltInCorrectUsesTransformationMode() {
        let request = BuiltInAction.correct.request(settings: AppSettings())
        XCTAssertEqual(request.label, "Correct")
        XCTAssertEqual(request.inputMode, .transform)
        XCTAssertTrue(request.plainTextOutput)
        XCTAssertTrue(request.usePersonalPreferences)
    }

    func testRunPromptCarriesOverrides() {
        var settings = AppSettings()
        settings.runProviderID = Provider.openai.id
        settings.runModel = "example-model"
        settings.runInputLimit = 100
        settings.runOutputLimit = 200

        let request = BuiltInAction.runPrompt.request(settings: settings)
        XCTAssertEqual(request.inputMode, .prompt)
        XCTAssertEqual(request.providerID, Provider.openai.id)
        XCTAssertEqual(request.model, "example-model")
        XCTAssertEqual(request.inputLimit, 100)
        XCTAssertEqual(request.outputLimit, 200)
        XCTAssertFalse(request.plainTextOutput)
    }

    func testProviderDefaultsAreNotEmptyExceptExplicitOnes() {
        for provider in Provider.allCases where provider != .customOpenAI && provider != .chatgpt {
            XCTAssertFalse(provider.defaultModel.isEmpty, "Missing default model for \(provider.id)")
        }
        XCTAssertEqual(Provider.bai.defaultModel, "deepseek-v4-flash")
        XCTAssertFalse(Provider.chatgpt.requiresAPIKey)
        XCTAssertFalse(Provider.chatgpt.supportsAPIKey)
    }

    func testCustomProviderRequiresAnExplicitModel() {
        XCTAssertEqual(Provider.customOpenAI.defaultModel, "")
        XCTAssertFalse(Provider.customOpenAI.requiresAPIKey)
        XCTAssertTrue(Provider.customOpenAI.supportsAPIKey)
    }

    func testCloudflareDefaultsToReasoningOff() {
        let settings = AppSettings()
        XCTAssertEqual(settings.model(for: .cloudflare), "@cf/qwen/qwen3-30b-a3b-fp8")
        XCTAssertFalse(settings.isCloudflareReasoningEnabled)
    }

    func testOlderSettingsWithoutNewFieldsStillDecode() throws {
        let encoded = try JSONEncoder().encode(AppSettings())
        var object = try XCTUnwrap(
            JSONSerialization.jsonObject(with: encoded) as? [String: Any]
        )
        for key in [
            "customOpenAIBaseURL",
            "cloudflareAccountID",
            "cloudflareReasoningEnabled",
            "conversationalReviewEnabled",
            "activeProviderID",
            "customProviders",
            "personalPreferences",
            "keyboardHapticsEnabled",
            "keyboardHapticStrength",
            "historyEnabled"
        ] {
            object.removeValue(forKey: key)
        }

        let olderData = try JSONSerialization.data(withJSONObject: object)
        let decoded = try JSONDecoder().decode(AppSettings.self, from: olderData)

        XCTAssertEqual(decoded.configuredCustomOpenAIBaseURL, "")
        XCTAssertEqual(decoded.configuredCloudflareAccountID, "")
        XCTAssertFalse(decoded.isCloudflareReasoningEnabled)
        XCTAssertTrue(decoded.isKeyboardHapticsEnabled)
        XCTAssertEqual(decoded.resolvedKeyboardHapticStrength, .standard)
        XCTAssertFalse(decoded.isHistoryEnabled)
        XCTAssertEqual(decoded.resolvedAppTheme, .system)
    }

    func testCustomActionCarriesClipboardInputSetting() {
        var action = CustomAction(name: "Explain")
        action.readsClipboard = true

        XCTAssertTrue(action.usesClipboard)
        XCTAssertTrue(action.request.readsClipboard)
        XCTAssertTrue(action.request.plainTextOutput)
    }

    func testOlderCustomActionWithoutNewFieldsStillDecodes() throws {
        let data = Data(
            """
            {
              "id": "30C79709-A25C-4B21-8A1E-32BCAB932A72",
              "name": "Explain",
              "prompt": "Explain this",
              "enabled": true,
              "providerID": "",
              "model": "",
              "inputMode": "transform",
              "inputLimit": 0,
              "outputLimit": 0
            }
            """.utf8
        )

        let action = try JSONDecoder().decode(CustomAction.self, from: data)

        XCTAssertEqual(action.id, "30C79709-A25C-4B21-8A1E-32BCAB932A72")
        XCTAssertFalse(action.usesClipboard)
        XCTAssertFalse(action.request.readsClipboard)
        XCTAssertTrue(action.usesPlainTextOutput)
        XCTAssertTrue(action.usesPersonalPreferences)
        XCTAssertEqual(action.resolvedOutputBehavior, .preview)
    }

    func testCustomActionCanKeepMarkdownOutput() {
        var action = CustomAction(name: "Markdown")
        action.plainTextOutput = false

        XCTAssertFalse(action.usesPlainTextOutput)
        XCTAssertFalse(action.request.plainTextOutput)
    }

    func testCustomProviderProfileValidation() throws {
        let validURL = try CustomProviderProfile.validateURL("https://api.deepseek.com/v1/")
        XCTAssertEqual(validURL, "https://api.deepseek.com/v1")

        let trimmedCompletions = try CustomProviderProfile.validateURL("https://api.example.com/v1/chat/completions")
        XCTAssertEqual(trimmedCompletions, "https://api.example.com/v1")

        XCTAssertThrowsError(try CustomProviderProfile.validateURL("ftp://example.com"))
        XCTAssertThrowsError(try CustomProviderProfile.validateURL("https://user:pass@example.com/v1"))

        let headers = try CustomProviderProfile.validateHeadersJSON(#"{"X-Custom-Key": "abc123"}"#)
        XCTAssertEqual(headers["X-Custom-Key"], "abc123")
        XCTAssertThrowsError(try CustomProviderProfile.validateHeadersJSON(#"{"Host": "evil.com"}"#))

        let advanced = ProviderAdvancedOptions(temperature: 0.7, reasoningEffort: "low", extraParametersJSON: #"{"top_p": 0.9}"#)
        XCTAssertNoThrow(try advanced.validate())

        let badAdvanced = ProviderAdvancedOptions(extraParametersJSON: #"{"model": "hacked"}"#)
        XCTAssertThrowsError(try badAdvanced.validate())
    }

    func testVisibilityConditionsMatchSelectionContext() {
        XCTAssertTrue(ActionVisibilityCondition.singleWord.matches(SelectionContext(text: "hello")))
        XCTAssertFalse(ActionVisibilityCondition.singleWord.matches(SelectionContext(text: "hello world")))
        XCTAssertTrue(ActionVisibilityCondition.url.matches(SelectionContext(text: "https://apple.com/ios")))
        XCTAssertTrue(ActionVisibilityCondition.emailAddress.matches(SelectionContext(text: "user@example.com")))
        XCTAssertTrue(ActionVisibilityCondition.looksLikeCode.matches(SelectionContext(text: "func greet() { return }")))
        XCTAssertTrue(ActionVisibilityCondition.minimumLength(5).matches(SelectionContext(text: "12345")))
        XCTAssertFalse(ActionVisibilityCondition.maximumLength(3).matches(SelectionContext(text: "12345")))
    }

    func testDiffEngineIdentifiesAddedAndRemovedWords() {
        let parts = DiffEngine.diffText(original: "The quick brown fox", result: "The fast brown dog")
        XCTAssertTrue(parts.contains(.init(.removed, "quick")))
        XCTAssertTrue(parts.contains(.init(.added, "fast")))
        XCTAssertTrue(parts.contains(.init(.removed, "fox")))
        XCTAssertTrue(parts.contains(.init(.added, "dog")))
    }

    func testMarkdownConversionPreservesLayoutAndCleansTable() {
        let markdown = """
        Here are **two** ideas:

        | # | Name |
        |---|------|
        | 1 | **Hhdf Studios** |
        | 2 | [Hhdf Labs](https://example.com) |

        ## Notes
        - First  item
        - Second item
        """

        XCTAssertEqual(
            MarkdownPlainTextConverter.convert(markdown),
            """
            Here are two ideas:

            #  Name
            1  Hhdf Studios
            2  Hhdf Labs

            Notes
            • First  item
            • Second item
            """
        )
    }

    func testMarkdownConversionKeepsCodeAndBlankLines() {
        let markdown = """
        Before

        ```swift
        let value = 1
        ```

        After  text
        """

        XCTAssertEqual(
            MarkdownPlainTextConverter.convert(markdown),
            """
            Before

            let value = 1

            After  text
            """
        )
    }

    func testMarkdownParserDetectsFormattingAndRequests() {
        XCTAssertTrue(MarkdownParser.containsMarkdownFormatting("## Heading\n**bold**"))
        XCTAssertFalse(MarkdownParser.containsMarkdownFormatting("Just a normal plain sentence."))
        XCTAssertTrue(MarkdownParser.requestsMarkdownOutput("Format this as Markdown"))
        XCTAssertFalse(MarkdownParser.requestsMarkdownOutput("Make this shorter"))
    }

    func testPromptExpansionIsSinglePass() {
        var settings = AppSettings()
        settings.language = "German"
        settings.tone = "warm"

        let expanded = AIClient.expand(
            "Translate ${selection} to ${language} (${tone})",
            selection: "literal ${tone}",
            settings: settings
        )
        XCTAssertEqual(expanded, "Translate literal ${tone} to German (warm)")
    }

    func testComposeSystemPromptIncludesPersonalPreferences() {
        var settings = AppSettings()
        settings.configuredPersonalPreferences = "Prefer concise British English."

        let composed = AIClient.composeSystemPrompt(
            basePrompt: "Fix grammar.",
            usePersonalPreferences: true,
            preferPlainText: true,
            settings: settings
        )
        XCTAssertTrue(composed.contains("Personal context about the user:"))
        XCTAssertTrue(composed.contains("Prefer concise British English."))
        XCTAssertTrue(composed.contains("Fix grammar."))
        XCTAssertTrue(composed.contains("Use plain text by default"))
    }

    func testBundledActionCatalogLoadsCleanly() {
        let store = ActionCatalogStore.shared
        XCTAssertFalse(store.actions.isEmpty)
        XCTAssertTrue(store.validationIssues.isEmpty, "Catalog issues: \(store.validationIssues)")
        XCTAssertFalse(store.featuredActions.isEmpty)

        if let first = store.actions.first {
            let custom = first.makeCustomAction()
            XCTAssertEqual(custom.sourceCatalogID, first.id)
            XCTAssertEqual(custom.name, first.name)
            XCTAssertEqual(custom.icon, first.icon)
        }
    }

    func testChatGptResponsesStreamParsesCompletedEvent() throws {
        let stream = ResponsesStream()
        let event = """
        data: {"type":"response.completed","response":{"status":"completed","output":[{"type":"message","content":[{"type":"output_text","text":"Hello from ChatGPT"}]}]}}


        """
        try stream.feed(event)
        XCTAssertEqual(try stream.finish(), "Hello from ChatGPT")
    }

    @MainActor
    func testHistoryStoreRecordsPinsAndPrunes() {
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("plyph-history-test-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let store = HistoryStore(fileURL: tempURL)
        var settings = AppSettings()
        settings.isHistoryEnabled = true
        settings.resolvedHistoryRetentionLimit = 10

        let pinnedID = store.record(
            actionTitle: "Correct",
            actionIconName: "wand.and.stars",
            providerBadge: "Groq · test",
            inputText: "helko",
            outputText: "hello",
            settings: settings
        )
        XCTAssertNotNil(pinnedID)
        if let pinnedID {
            store.togglePin(id: pinnedID)
        }

        for i in 1...12 {
            store.record(
                actionTitle: "Rewrite",
                actionIconName: "square.and.pencil",
                providerBadge: "Groq · test",
                inputText: "input \(i)",
                outputText: "output \(i)",
                settings: settings
            )
        }

        // 1 pinned + 10 unpinned retained
        XCTAssertEqual(store.entries.count, 11)
        XCTAssertTrue(store.entries.contains { $0.id == pinnedID && $0.isPinned })
    }
}
