import Combine
import Foundation
import UIKit

@MainActor
final class KeyboardState: ObservableObject {
    enum Phase: Equatable { case idle, running, review, error, done }

    enum RecoveryAction: Equatable {
        case runOnWholeText
        case runFromClipboard
    }

    struct ConversationMessage: Identifiable, Equatable {
        enum Role: Equatable {
            case user
            case assistant
        }

        let id = UUID()
        var role: Role
        var text: String
    }

    enum Page: Equatable {
        case letters
        case numbers
        case symbols
    }

    enum ShiftState: Equatable {
        case lowercase
        case shifted
        case capsLocked
    }

    static let quickRefinements: [(label: String, instruction: String)] = [
        ("Shorter", "Make this noticeably shorter and more concise while keeping the key meaning."),
        ("Clearer", "Rewrite this to be clearer and easier to read while preserving the meaning."),
        ("Formal", "Rewrite this in a more polished, professional tone."),
        ("Casual", "Rewrite this in a warmer, more casual conversational tone."),
        ("Fix grammar", "Fix any grammar, spelling, or punctuation issues without changing the tone.")
    ]

    @Published var phase: Phase = .idle
    @Published var status = ""
    @Published var errorMessage = ""
    @Published var recoveryAction: RecoveryAction?
    @Published var result = ""
    @Published var actions: [ActionRequest] = []
    @Published var selectionContext: SelectionContext?
    @Published var fullAccessEnabled = false
    @Published var secureField = false
    @Published var page: Page = .letters
    @Published var shiftState: ShiftState = .lowercase
    @Published var needsInputModeSwitchKey = false
    @Published var returnKeyKind: KeyboardReturnKeyKind = .defaultReturn
    @Published var language: KeyboardLanguage
    @Published var enabledLanguages: [KeyboardLanguage] = [.english]
    @Published var spacebarLanguageHint: String?
    @Published var wholeTextMode = false

    @Published var aiComposerMode = false
    @Published var aiInstruction = ""
    @Published var aiContext = ""
    @Published var aiInsertResultMode = false
    @Published var activeOutputBehavior: ActionOutputBehavior = .preview
    @Published var activeActionTitle = ""
    @Published var activeActionIcon = "sparkles"
    @Published var activeProviderBadge = ""

    // Revisions, diff, and formatting preview
    @Published var revisions: [String] = []
    @Published var revisionIndex = 0
    @Published var showChanges = false
    @Published var renderMarkdownPreview = false
    @Published var plainTextPreviewEnabled = false

    // Conversational follow-up state
    @Published var conversationMessages: [ConversationMessage] = []
    @Published var activeResponseID: UUID?
    @Published var conversationTitle = ""
    @Published var conversationError = ""

    // Undo toast banner after direct or reviewed replacement
    @Published var canUndoLastReplacement = false
    @Published var undoBannerMessage = ""

    // Layout metrics driven by actual view width/orientation
    @Published var metrics = KeyboardLayoutMetrics(containerWidth: 393, isLandscape: false)

    var originalSelection = ""
    var settings = AppSettings()
    var conversationRequest: ActionRequest?
    var conversationSourceText = ""
    var lastFailedRequest: ActionRequest?
    var currentHistoryEntryID: UUID?

    private static let languageStorageKey = "plyph.keyboard.language"
    private var lastShiftTap = Date.distantPast
    private var lastSpaceTap = Date.distantPast
    private var languageHintTask: Task<Void, Never>?

    init() {
        if let value = UserDefaults.standard.string(forKey: Self.languageStorageKey),
           let saved = KeyboardLanguage(rawValue: value)
        {
            language = saved
        } else {
            language = .english
        }
    }

    var usesUppercaseLetters: Bool {
        guard language.supportsShift else { return false }
        return shiftState != .lowercase
    }

    var effectiveReturnKeyKind: KeyboardReturnKeyKind {
        aiComposerMode ? .askSubmit : returnKeyKind
    }

    var isConversationActive: Bool {
        !conversationMessages.isEmpty && (phase == .review || phase == .running)
    }

    var showsStatusBanner: Bool {
        if phase == .running || phase == .error || phase == .done {
            return true
        }
        if canUndoLastReplacement {
            return true
        }
        if secureField || !fullAccessEnabled {
            return true
        }
        return false
    }

    var displayedActions: [ActionRequest] {
        let context = selectionContext
        return actions.filter { $0.isVisible(in: context) }
    }

    var hasOriginalDiff: Bool {
        !originalSelection.isEmpty && activeDisplayResult != originalSelection
    }

    var canGoPreviousRevision: Bool {
        revisionIndex > 0 && phase != .running
    }

    var canGoNextRevision: Bool {
        revisionIndex < revisions.count - 1 && phase != .running
    }

    var currentRevisionText: String {
        guard !revisions.isEmpty else { return result }
        let clamped = min(max(0, revisionIndex), revisions.count - 1)
        return revisions[clamped]
    }

    var activeConversationResult: String {
        let raw: String
        if let activeResponseID,
           let message = conversationMessages.first(where: { $0.id == activeResponseID && $0.role == .assistant })
        {
            raw = message.text
        } else {
            raw = currentRevisionText
        }
        return plainTextPreviewEnabled ? MarkdownPlainTextConverter.convert(raw) : raw
    }

    var activeDisplayResult: String {
        activeConversationResult
    }

    var hasMarkdownInActiveResult: Bool {
        MarkdownParser.containsMarkdownFormatting(activeDisplayResult)
    }

    var primaryCommitTitle: String {
        if aiInsertResultMode { return "Insert" }
        switch activeOutputBehavior {
        case .insertBeforeSelection: return "Insert Before"
        case .insertAfterSelection: return "Insert After"
        case .copyToClipboard: return "Copy"
        default: return "Replace"
        }
    }

    func configureLanguages(_ languages: [KeyboardLanguage]) {
        let configured = languages.isEmpty ? [.english] : languages
        enabledLanguages = configured

        guard configured.contains(language) else {
            language = configured[0]
            persistLanguage()
            page = .letters
            shiftState = .lowercase
            return
        }
    }

    func switchLanguage() {
        guard enabledLanguages.count > 1 else { return }

        let currentIndex = enabledLanguages.firstIndex(of: language) ?? 0
        let nextIndex = (currentIndex + 1) % enabledLanguages.count
        language = enabledLanguages[nextIndex]
        persistLanguage()
        page = .letters
        shiftState = .lowercase

        spacebarLanguageHint = language.displayName
        languageHintTask?.cancel()
        languageHintTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(1100))
            guard !Task.isCancelled else { return }
            spacebarLanguageHint = nil
        }
    }

    private func persistLanguage() {
        UserDefaults.standard.set(language.rawValue, forKey: Self.languageStorageKey)
    }

    func toggleWholeTextMode() {
        wholeTextMode.toggle()
    }

    func shouldConvertDoubleSpaceToPeriod(contextBefore: String?) -> Bool {
        guard settings.isDoubleSpacePeriodEnabled else { return false }
        let now = Date()
        defer { lastSpaceTap = now }

        guard now.timeIntervalSince(lastSpaceTap) < 0.45 else { return false }
        guard let before = contextBefore, before.hasSuffix(" ") else { return false }
        let withoutSpace = before.dropLast()
        guard let previousChar = withoutSpace.last else { return false }
        return previousChar.isLetter || previousChar.isNumber
    }

    func resetDoubleSpaceTimer() {
        lastSpaceTap = .distantPast
    }

    func beginAIComposer(context: String) {
        wholeTextMode = false
        aiContext = context
        aiInstruction = ""
        aiInsertResultMode = false
        activeOutputBehavior = .preview
        aiComposerMode = true
        phase = .idle
        errorMessage = ""
        recoveryAction = nil
        page = .letters
        if language.supportsShift {
            shiftState = .shifted
        }
    }

    func cancelAIComposer() {
        aiComposerMode = false
        aiInstruction = ""
        aiContext = ""
        aiInsertResultMode = false
    }

    func beginReviewResult(
        title: String,
        icon: String,
        providerBadge: String,
        sourceText: String,
        request: ActionRequest,
        initialResult: String,
        insertsResult: Bool,
        outputBehavior: ActionOutputBehavior,
        conversational: Bool
    ) {
        activeActionTitle = title
        activeActionIcon = icon
        activeProviderBadge = providerBadge
        activeOutputBehavior = outputBehavior
        revisions = [initialResult]
        revisionIndex = 0
        result = initialResult
        plainTextPreviewEnabled = false
        showChanges = settings.showsChangesByDefault && !originalSelection.isEmpty && originalSelection != initialResult
        renderMarkdownPreview = !showChanges && MarkdownParser.containsMarkdownFormatting(initialResult)
        conversationError = ""
        aiInsertResultMode = insertsResult
        aiComposerMode = false
        aiInstruction = ""
        conversationTitle = title
        conversationSourceText = sourceText
        conversationRequest = request
        recoveryAction = nil
        lastFailedRequest = nil

        if conversational {
            let response = ConversationMessage(role: .assistant, text: initialResult)
            conversationMessages = [response]
            activeResponseID = response.id
        } else {
            conversationMessages = []
            activeResponseID = nil
        }

        phase = .review
    }

    func appendRefinedRevision(_ updated: String) {
        revisions.append(updated)
        revisionIndex = revisions.count - 1
        result = updated
        if !conversationMessages.isEmpty {
            let msg = ConversationMessage(role: .assistant, text: updated)
            conversationMessages.append(msg)
            activeResponseID = msg.id
        }
        if !showChanges {
            renderMarkdownPreview = MarkdownParser.containsMarkdownFormatting(updated)
        }
        conversationError = ""
        phase = .review
    }

    func switchRevision(by delta: Int) {
        guard !revisions.isEmpty else { return }
        let next = min(max(0, revisionIndex + delta), revisions.count - 1)
        guard next != revisionIndex else { return }
        revisionIndex = next
        result = revisions[next]
        if showChanges && !hasOriginalDiff {
            showChanges = false
        }
        if renderMarkdownPreview && !hasMarkdownInActiveResult {
            renderMarkdownPreview = false
        }
    }

    func beginFollowUpComposer() {
        guard phase == .review, !aiComposerMode else { return }
        conversationError = ""
        aiComposerMode = true
        page = .letters
        if aiInstruction.isEmpty {
            shiftState = language.supportsShift ? .shifted : .lowercase
        }
    }

    func collapseFollowUpComposer(clearDraft: Bool = false) {
        aiComposerMode = false
        if clearDraft {
            aiInstruction = ""
        }
    }

    func appendFollowUp() -> String? {
        let instruction = aiInstruction.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !instruction.isEmpty else { return nil }

        if isConversationActive {
            conversationMessages.append(ConversationMessage(role: .user, text: instruction))
        }
        aiInstruction = ""
        aiComposerMode = false
        conversationError = ""
        return instruction
    }

    func appendConversationResponse(_ text: String) {
        revisions.append(text)
        revisionIndex = revisions.count - 1
        let response = ConversationMessage(role: .assistant, text: text)
        conversationMessages.append(response)
        activeResponseID = response.id
        result = text
        conversationError = ""
        phase = .review
    }

    func selectConversationResponse(_ id: UUID) {
        guard let response = conversationMessages.first(where: { $0.id == id && $0.role == .assistant }) else {
            return
        }
        activeResponseID = id
        result = response.text
        if let idx = revisions.lastIndex(of: response.text) {
            revisionIndex = idx
        }
    }

    var providerConversationHistory: [AIConversationMessage] {
        conversationMessages.map { message in
            AIConversationMessage(
                role: message.role == .assistant ? .assistant : .user,
                content: message.text
            )
        }
    }

    func appendAIInstruction(_ text: String) {
        aiInstruction.append(text)
    }

    func deleteAIInstructionCharacter() {
        guard !aiInstruction.isEmpty else { return }
        aiInstruction.removeLast()
    }

    func deleteAIInstructionWord() {
        guard !aiInstruction.isEmpty else { return }
        while aiInstruction.last?.isWhitespace == true {
            aiInstruction.removeLast()
        }
        while let last = aiInstruction.last, !last.isWhitespace {
            aiInstruction.removeLast()
        }
    }

    func toggleShift() {
        guard language.supportsShift else { return }

        let now = Date()
        if shiftState == .shifted, now.timeIntervalSince(lastShiftTap) < 0.38 {
            shiftState = .capsLocked
        } else {
            switch shiftState {
            case .lowercase: shiftState = .shifted
            case .shifted, .capsLocked: shiftState = .lowercase
            }
        }
        lastShiftTap = now
    }

    func consumeOneShotShift() {
        guard language.supportsShift else { return }
        if shiftState == .shifted {
            shiftState = .lowercase
        }
    }

    func showLetters() { page = .letters }
    func showNumbers() { page = .numbers }
    func showSymbols() { page = .symbols }

    func suggestShift(for context: String?) {
        guard language.supportsShift,
              page == .letters,
              shiftState != .capsLocked
        else { return }

        let trimmed = context?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let shouldShift = trimmed.isEmpty
            || trimmed.hasSuffix(".")
            || trimmed.hasSuffix("!")
            || trimmed.hasSuffix("?")

        if shouldShift {
            shiftState = .shifted
        } else if shiftState == .shifted {
            shiftState = .lowercase
        }
    }

    func show(error: String, recovery: RecoveryAction? = nil, failedRequest: ActionRequest? = nil) {
        errorMessage = error
        recoveryAction = recovery
        lastFailedRequest = failedRequest
        status = error
        phase = .error
    }

    func reset(status: String = "") {
        phase = .idle
        self.status = status
        errorMessage = ""
        recoveryAction = nil
        lastFailedRequest = nil
        result = ""
        originalSelection = ""
        wholeTextMode = false
        aiComposerMode = false
        aiInstruction = ""
        aiContext = ""
        aiInsertResultMode = false
        activeOutputBehavior = .preview
        activeActionTitle = ""
        activeActionIcon = "sparkles"
        activeProviderBadge = ""
        revisions = []
        revisionIndex = 0
        showChanges = false
        renderMarkdownPreview = false
        conversationMessages = []
        activeResponseID = nil
        conversationTitle = ""
        plainTextPreviewEnabled = false
        conversationError = ""
        conversationRequest = nil
        conversationSourceText = ""
        currentHistoryEntryID = nil
    }
}
