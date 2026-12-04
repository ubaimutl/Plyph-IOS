import Combine
import Foundation
import SwiftUI
import UIKit

enum MainTab: Hashable {
    case editor
    case actions
    case history
    case settings
}

@MainActor
final class AppState: ObservableObject {
    @Published var selectedTab: MainTab = .editor
    @Published var settings: AppSettings
    @Published var actions: [CustomAction]

    // Editor workspace state
    @Published var input = ""
    @Published var output = ""
    @Published var originalInputForDiff = ""
    @Published var revisions: [String] = []
    @Published var revisionIndex = 0
    @Published var showChanges = false
    @Published var renderMarkdownPreview = false
    @Published var activeActionTitle = ""
    @Published var activeActionIcon = "sparkles"
    @Published var activeProviderBadge = ""
    @Published var activeRequest: ActionRequest?
    @Published var currentHistoryEntryID: UUID?
    @Published var askDraft = ""
    @Published var refineDraft = ""
    @Published var isRunning = false
    @Published var errorMessage = ""

    // Provider & credentials UI state
    @Published var APIKeyDraft = ""
    @Published var APIKeyStatus = ""
    @Published var availableModels: [ModelOption] = []
    @Published var isLoadingModels = false
    @Published var chatGptAccounts: [ChatGptAccountSummary] = []
    @Published var isAuthenticatingChatGpt = false
    @Published var chatGptStatusMessage = ""
    @Published var activeAuthURL: URL?

    private let store = SharedStore()
    private let client = AIClient()
    private var requestTask: Task<Void, Never>?
    private var chatGptSignInTask: Task<Void, Never>?

    private static let exampleActionsSeedKey = "plyph.exampleActions.seeded.v1"

    init() {
        let loadedSettings = store.loadSettings()
        settings = loadedSettings

        let storedActions = store.loadActions()
        actions = Self.seedStarterActionsIfNeeded(storedActions, using: store)

        let activeID = loadedSettings.resolvedActiveProviderID
        APIKeyDraft = KeychainStore.value(forAccount: activeID)
        availableModels = store.cachedModels(for: activeID)
        Task { await refreshChatGptAccounts() }
    }

    var preferredColorScheme: ColorScheme? {
        switch settings.resolvedAppTheme {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }

    var canGoPreviousRevision: Bool {
        revisionIndex > 0 && !isRunning
    }

    var canGoNextRevision: Bool {
        revisionIndex < revisions.count - 1 && !isRunning
    }

    var hasDiff: Bool {
        !originalInputForDiff.isEmpty && !output.isEmpty && output != originalInputForDiff
    }

    var hasMarkdownInOutput: Bool {
        MarkdownParser.containsMarkdownFormatting(output)
    }

    private static func seedStarterActionsIfNeeded(
        _ storedActions: [CustomAction],
        using store: SharedStore
    ) -> [CustomAction] {
        let defaults = UserDefaults.standard

        guard !defaults.bool(forKey: exampleActionsSeedKey) else {
            return storedActions
        }

        guard storedActions.isEmpty else {
            defaults.set(true, forKey: exampleActionsSeedKey)
            return storedActions
        }

        let starters = CustomAction.starterActions
        store.save(actions: starters)
        defaults.set(true, forKey: exampleActionsSeedKey)
        return starters
    }

    func reload() {
        settings = store.loadSettings()
        actions = store.loadActions()
        let activeID = settings.resolvedActiveProviderID
        APIKeyDraft = KeychainStore.value(forAccount: activeID)
        availableModels = store.cachedModels(for: activeID)
        Task { await refreshChatGptAccounts() }
    }

    func updateSettings(_ change: (inout AppSettings) -> Void) {
        change(&settings)
        store.save(settings: settings)
    }

    // MARK: - Provider & Credentials

    func selectProvider(id providerID: String) {
        updateSettings { $0.resolvedActiveProviderID = providerID }
        APIKeyDraft = KeychainStore.value(forAccount: providerID)
        APIKeyStatus = ""
        availableModels = store.cachedModels(for: providerID)
        if providerID == Provider.chatgpt.id {
            Task { await refreshChatGptAccounts() }
        }
    }

    func saveAPIKey() {
        let activeID = settings.resolvedActiveProviderID
        do {
            try KeychainStore.set(APIKeyDraft, forAccount: activeID)
            APIKeyDraft = APIKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
            let credential = activeID == Provider.cloudflare.id ? "API token" : "API key"
            APIKeyStatus = APIKeyDraft.isEmpty
                ? "\(credential) removed"
                : "\(credential) stored securely"
        } catch {
            APIKeyStatus = error.localizedDescription
        }
    }

    func setModel(_ model: String) {
        let activeID = settings.resolvedActiveProviderID
        updateSettings { $0.setModel(model, forProviderID: activeID) }
    }

    func saveCustomProvider(
        _ profile: CustomProviderProfile,
        apiKey: String?,
        customHeadersJSON: String?
    ) throws {
        var clean = profile
        clean.name = clean.name.trimmingCharacters(in: .whitespacesAndNewlines)
        clean.url = try CustomProviderProfile.validateURL(clean.url)
        clean.model = clean.model.trimmingCharacters(in: .whitespacesAndNewlines)
        if let adv = clean.advanced {
            try adv.validate()
            clean.advanced = adv.isEmpty ? nil : adv
        }
        guard !clean.name.isEmpty else {
            throw AIError.message("Enter a name for the custom provider.")
        }

        if let customHeadersJSON {
            let trimmedHeaders = customHeadersJSON.trimmingCharacters(in: .whitespacesAndNewlines)
            let headersAccount = CustomProviderProfile.customHeadersKeychainAccount(for: clean.id)
            if trimmedHeaders.isEmpty {
                KeychainStore.delete(account: headersAccount)
                clean.hasCustomHeaders = false
            } else {
                _ = try CustomProviderProfile.validateHeadersJSON(trimmedHeaders)
                try KeychainStore.set(trimmedHeaders, forAccount: headersAccount)
                clean.hasCustomHeaders = true
            }
        }

        if let apiKey {
            try KeychainStore.set(apiKey, forAccount: clean.id)
        }

        updateSettings { s in
            var profiles = s.savedCustomProviders
            if let index = profiles.firstIndex(where: { $0.id == clean.id }) {
                profiles[index] = clean
            } else {
                profiles.append(clean)
            }
            s.savedCustomProviders = profiles
        }

        if settings.resolvedActiveProviderID == clean.id {
            APIKeyDraft = KeychainStore.value(forAccount: clean.id)
        }
    }

    func providerReferences(for id: String) -> [String] {
        var refs: [String] = []
        if settings.resolvedActiveProviderID == id { refs.append("Active provider") }
        if settings.runProviderID == id { refs.append("Run prompt override") }
        for action in actions where action.providerID == id {
            refs.append(action.name)
        }
        return refs
    }

    func removeCustomProvider(id: String) throws {
        let refs = providerReferences(for: id)
        guard refs.isEmpty else {
            throw AIError.message("Choose another provider first for: \(refs.joined(separator: ", ")).")
        }
        updateSettings { s in
            s.savedCustomProviders.removeAll { $0.id == id }
        }
        KeychainStore.delete(account: id)
        KeychainStore.delete(account: CustomProviderProfile.customHeadersKeychainAccount(for: id))
    }

    // MARK: - ChatGPT Account OAuth

    func refreshChatGptAccounts() async {
        do {
            let loaded = try await ChatGptClient.shared.accounts()
            chatGptAccounts = loaded
            if settings.configuredChatGptAccountID.isEmpty, let first = loaded.first {
                updateSettings { $0.configuredChatGptAccountID = first.id }
            } else if !settings.configuredChatGptAccountID.isEmpty,
                      !loaded.contains(where: { $0.id == settings.configuredChatGptAccountID })
            {
                updateSettings { $0.configuredChatGptAccountID = loaded.first?.id ?? "" }
            }
        } catch {
            chatGptStatusMessage = error.localizedDescription
        }
    }

    func signInChatGpt(reconnectingID: String? = nil) {
        guard !isAuthenticatingChatGpt else { return }
        isAuthenticatingChatGpt = true
        chatGptStatusMessage = "Opening ChatGPT sign-in…"

        chatGptSignInTask?.cancel()
        chatGptSignInTask = Task {
            defer {
                isAuthenticatingChatGpt = false
                activeAuthURL = nil
                chatGptSignInTask = nil
            }
            do {
                let result = try await ChatGptClient.shared.signIn(clientID: reconnectingID) { [weak self] url in
                    await MainActor.run {
                        self?.activeAuthURL = url
                    }
                    return true
                }
                await refreshChatGptAccounts()
                updateSettings { $0.configuredChatGptAccountID = result.id }
                chatGptStatusMessage = result.authorized
                    ? "Connected to ChatGPT."
                    : "Signed in, but plan usage permission was not granted."
                refreshModels()
            } catch is CancellationError {
                chatGptStatusMessage = "ChatGPT sign-in cancelled."
            } catch {
                chatGptStatusMessage = error.localizedDescription
            }
        }
    }

    func cancelChatGptSignIn() {
        activeAuthURL = nil
        chatGptSignInTask?.cancel()
        chatGptSignInTask = nil
        isAuthenticatingChatGpt = false
    }

    func signOutChatGpt(accountID: String) {
        guard !accountID.isEmpty else { return }
        isAuthenticatingChatGpt = true
        Task {
            defer { isAuthenticatingChatGpt = false }
            do {
                _ = try await ChatGptClient.shared.signOut(accountID: accountID)
                await refreshChatGptAccounts()
                chatGptStatusMessage = "Signed out of ChatGPT."
            } catch {
                chatGptStatusMessage = error.localizedDescription
            }
        }
    }

    // MARK: - Editor Actions, Ask & Refinement

    func run(_ action: BuiltInAction) { run(action.request(settings: settings)) }
    func run(_ action: CustomAction) { run(action.request) }

    func run(_ request: ActionRequest) {
        let sourceText: String
        if request.readsClipboard,
           input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        {
            sourceText = UIPasteboard.general.string ?? ""
            input = sourceText
        } else {
            sourceText = input
        }

        let text = sourceText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            errorMessage = request.readsClipboard
                ? "Copy some text before running this action."
                : "Add or paste some text first."
            return
        }

        requestTask?.cancel()
        output = ""
        revisions = []
        revisionIndex = 0
        originalInputForDiff = text
        errorMessage = ""
        isRunning = true
        activeActionTitle = request.label
        activeActionIcon = request.systemImage ?? "sparkles"
        activeRequest = request
        let snapshot = settings
        let badge = ProviderDirectory.formatBadge(
            settings: snapshot,
            providerOverride: request.providerID,
            modelOverride: request.model
        )
        activeProviderBadge = badge

        requestTask = Task {
            do {
                let value = try await client.transform(text: text, request: request, settings: snapshot)
                try Task.checkCancellation()
                applyInitialResult(value, inputText: text, userPrompt: nil, badge: badge, settings: snapshot)
                isRunning = false
            } catch is CancellationError {
                isRunning = false
            } catch {
                errorMessage = error.localizedDescription
                isRunning = false
            }
        }
    }

    func runAsk() {
        let instruction = askDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !instruction.isEmpty else { return }

        let context = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let snapshot = settings
        let request = ActionRequest(
            actionKey: "builtin:ask",
            label: "Ask",
            systemImage: "questionmark.bubble",
            prompt: AskPromptBuilder.systemPrompt,
            inputMode: .prompt,
            plainTextOutput: snapshot.prefersPlainText,
            usePersonalPreferences: snapshot.isAskUsingPersonalPreferences,
            providerID: snapshot.runProviderID,
            model: snapshot.runModel,
            inputLimit: snapshot.runInputLimit,
            outputLimit: snapshot.runOutputLimit
        )
        let payload = context.isEmpty
            ? instruction
            : AskPromptBuilder.userMessage(context: context, instruction: instruction)
        let badge = ProviderDirectory.formatBadge(
            settings: snapshot,
            providerOverride: request.providerID,
            modelOverride: request.model
        )

        requestTask?.cancel()
        output = ""
        revisions = []
        revisionIndex = 0
        originalInputForDiff = context
        errorMessage = ""
        isRunning = true
        activeActionTitle = "Ask"
        activeActionIcon = "questionmark.bubble"
        activeProviderBadge = badge
        activeRequest = request

        requestTask = Task {
            do {
                let value = try await client.transform(text: payload, request: request, settings: snapshot)
                try Task.checkCancellation()
                askDraft = ""
                applyInitialResult(
                    value,
                    inputText: context.isEmpty ? nil : context,
                    userPrompt: instruction,
                    badge: badge,
                    settings: snapshot
                )
                isRunning = false
            } catch is CancellationError {
                isRunning = false
            } catch {
                errorMessage = error.localizedDescription
                isRunning = false
            }
        }
    }

    func refineOutput(instruction: String) {
        let trimmed = instruction.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !output.isEmpty, !isRunning else { return }

        let baseRequest = activeRequest ?? BuiltInAction.rewrite.request(settings: settings)
        let snapshot = settings
        let currentOutput = output
        let original = originalInputForDiff.isEmpty ? input : originalInputForDiff
        let title = activeActionTitle

        requestTask?.cancel()
        isRunning = true
        errorMessage = ""

        requestTask = Task {
            do {
                let updated = try await client.refine(
                    originalText: original.isEmpty ? nil : original,
                    originalRequestLabel: title.isEmpty ? nil : title,
                    currentResult: currentOutput,
                    instruction: trimmed,
                    request: baseRequest,
                    settings: snapshot
                )
                try Task.checkCancellation()
                revisions.append(updated)
                revisionIndex = revisions.count - 1
                output = updated
                refineDraft = ""
                if !showChanges {
                    renderMarkdownPreview = MarkdownParser.containsMarkdownFormatting(updated)
                }
                if let entryID = currentHistoryEntryID {
                    HistoryStore.shared.update(
                        id: entryID,
                        outputText: updated,
                        revisions: revisions,
                        discussion: [],
                        settings: snapshot
                    )
                }
                isRunning = false
            } catch is CancellationError {
                isRunning = false
            } catch {
                errorMessage = error.localizedDescription
                isRunning = false
            }
        }
    }

    func switchRevision(by delta: Int) {
        guard !revisions.isEmpty else { return }
        let next = min(max(0, revisionIndex + delta), revisions.count - 1)
        guard next != revisionIndex else { return }
        revisionIndex = next
        output = revisions[next]
        if showChanges && !hasDiff {
            showChanges = false
        }
        if renderMarkdownPreview && !hasMarkdownInOutput {
            renderMarkdownPreview = false
        }
    }

    func stripMarkdownFromOutput() {
        let cleaned = MarkdownPlainTextConverter.convert(output)
        output = cleaned
        if revisions.indices.contains(revisionIndex) {
            revisions[revisionIndex] = cleaned
        }
        renderMarkdownPreview = false
    }

    func clearEditor() {
        cancelRequest()
        input = ""
        output = ""
        originalInputForDiff = ""
        revisions = []
        revisionIndex = 0
        showChanges = false
        renderMarkdownPreview = false
        activeActionTitle = ""
        activeProviderBadge = ""
        activeRequest = nil
        currentHistoryEntryID = nil
        askDraft = ""
        refineDraft = ""
    }

    func openHistoryEntryInEditor(_ entry: HistoryEntry) {
        cancelRequest()
        input = entry.inputText ?? ""
        originalInputForDiff = entry.inputText ?? ""
        revisions = entry.revisions.isEmpty ? [entry.outputText] : entry.revisions
        revisionIndex = max(0, revisions.count - 1)
        output = revisions[revisionIndex]
        activeActionTitle = entry.actionTitle
        activeActionIcon = entry.actionIconName
        activeProviderBadge = entry.providerBadge
        currentHistoryEntryID = entry.id
        showChanges = false
        renderMarkdownPreview = MarkdownParser.containsMarkdownFormatting(output)
        selectedTab = .editor
    }

    private func applyInitialResult(
        _ value: String,
        inputText: String?,
        userPrompt: String?,
        badge: String,
        settings: AppSettings
    ) {
        output = value
        revisions = [value]
        revisionIndex = 0
        showChanges = settings.showsChangesByDefault && !originalInputForDiff.isEmpty && originalInputForDiff != value
        renderMarkdownPreview = !showChanges && MarkdownParser.containsMarkdownFormatting(value)
        currentHistoryEntryID = HistoryStore.shared.record(
            actionTitle: activeActionTitle,
            actionIconName: activeActionIcon,
            providerBadge: badge,
            sourceSurface: "Editor",
            userPrompt: userPrompt,
            inputText: inputText,
            outputText: value,
            settings: settings
        )
    }

    func cancelRequest() {
        requestTask?.cancel()
        requestTask = nil
        isRunning = false
    }

    // MARK: - Actions & Catalog

    func saveAction(_ action: CustomAction) {
        var value = action
        value.name = value.name.trimmingCharacters(in: .whitespacesAndNewlines)
        value.prompt = value.prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        value.icon = CustomAction.sanitizeIcon(value.icon)
        guard !value.name.isEmpty, value.inputMode == .prompt || !value.prompt.isEmpty else {
            errorMessage = "An action needs a name and transformation prompt."
            return
        }
        if let index = actions.firstIndex(where: { $0.id == value.id }) {
            actions[index] = value
        } else {
            actions.append(value)
        }
        store.save(actions: actions)
    }

    func installCatalogAction(_ catalogAction: CatalogAction) {
        guard !ActionCatalogStore.shared.isInstalled(catalogAction, in: actions) else { return }
        actions.append(catalogAction.makeCustomAction())
        store.save(actions: actions)
    }

    func deleteAction(id: String) {
        actions.removeAll { $0.id == id }
        store.save(actions: actions)
    }

    func deleteActions(at offsets: IndexSet) {
        actions.remove(atOffsets: offsets)
        store.save(actions: actions)
    }

    func moveActions(from offsets: IndexSet, to destination: Int) {
        actions.move(fromOffsets: offsets, toOffset: destination)
        store.save(actions: actions)
    }

    func setAction(_ action: CustomAction, enabled: Bool) {
        guard let index = actions.firstIndex(where: { $0.id == action.id }) else { return }
        actions[index].enabled = enabled
        store.save(actions: actions)
    }

    func resetBuiltInPrompts() {
        updateSettings { s in
            s.promptCorrect = AppSettings.defaultPromptCorrect
            s.promptRewrite = AppSettings.defaultPromptRewrite
            s.promptRun = AppSettings.defaultPromptRun
        }
    }

    // MARK: - Models

    func refreshModels() {
        guard !isLoadingModels else { return }
        isLoadingModels = true
        let providerID = settings.resolvedActiveProviderID
        let snapshot = settings
        Task {
            defer { isLoadingModels = false }
            do {
                let models = try await client.fetchModelOptions(settings: snapshot, providerID: providerID)
                store.saveCachedModels(models, for: providerID)
                guard settings.resolvedActiveProviderID == providerID else { return }
                availableModels = models
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
