import SwiftUI
import UIKit

/// Lightweight view conforming to `UIInputViewAudioFeedback` attached inside the
/// keyboard hierarchy so `UIDevice.current.playInputClick()` works without replacing
/// UIKit's native iOS 26 Liquid Glass `UIInputView`.
private final class AudioClickFeedbackView: UIView, UIInputViewAudioFeedback {
    var enableInputClicksWhenVisible: Bool { true }
}

@MainActor
final class KeyboardViewController: UIInputViewController {
    private struct WholeTextSnapshot {
        let before: String
        let after: String

        var text: String { before + after }
    }

    private struct UndoSnapshot {
        let insertedText: String
        let restoredText: String
        let wasWholeText: Bool
    }

    private let state = KeyboardState()
    private var hostingController: UIHostingController<KeyboardRootView>?
    private var requestTask: Task<Void, Never>?
    private var undoTimerTask: Task<Void, Never>?
    private var heightConstraint: NSLayoutConstraint?
    private var wholeTextSnapshot: WholeTextSnapshot?
    private var lastUndoSnapshot: UndoSnapshot?

    override func viewDidLoad() {
        super.viewDidLoad()

        // Transparent root view allows iOS 26's native Liquid Glass keyboard sheet
        // to shine through seamlessly without legacy solid-rectangle borders.
        view.backgroundColor = .clear
        inputView?.allowsSelfSizing = true

        let audioView = AudioClickFeedbackView(frame: .zero)
        audioView.isUserInteractionEnabled = false
        audioView.backgroundColor = .clear
        audioView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(audioView)
        NSLayoutConstraint.activate([
            audioView.widthAnchor.constraint(equalToConstant: 1),
            audioView.heightAnchor.constraint(equalToConstant: 1),
            audioView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            audioView.topAnchor.constraint(equalTo: view.topAnchor)
        ])

        HapticFeedback.shared.attach(to: view)

        let root = KeyboardRootView(
            state: state,
            onRun: { [weak self] request in
                self?.run(request)
            },
            onReplace: { [weak self] in
                self?.commitReviewedResult()
            },
            onCopy: { [weak self] in
                self?.copyConversationResult()
            },
            onCancel: { [weak self] in
                self?.cancelReview()
            },
            onUndo: { [weak self] in
                self?.performUndo()
            },
            onRecover: { [weak self] recovery in
                self?.performRecovery(recovery)
            },
            onToggleWholeText: { [weak self] in
                self?.state.toggleWholeTextMode()
            },
            onStartAsk: { [weak self] in
                self?.startAskComposer()
            },
            onGenerateAsk: { [weak self] in
                self?.generateAskResponse()
            },
            onCancelAsk: { [weak self] in
                self?.cancelAskComposer()
            },
            onStartFollowUp: { [weak self] in
                self?.startFollowUpComposer()
            },
            onSendFollowUp: { [weak self] in
                self?.sendFollowUp()
            },
            onQuickRefine: { [weak self] instruction in
                self?.runQuickRefinement(instruction)
            },
            onCollapseFollowUp: { [weak self] in
                self?.state.collapseFollowUpComposer()
                self?.updateHeight()
            },
            onSelectResponse: { [weak self] id in
                self?.state.selectConversationResponse(id)
            },
            onToggleChanges: { [weak self] in
                guard let self else { return }
                self.state.showChanges.toggle()
                if self.state.showChanges {
                    self.state.renderMarkdownPreview = false
                }
            },
            onToggleMarkdownPreview: { [weak self] in
                guard let self else { return }
                self.state.renderMarkdownPreview.toggle()
                if self.state.renderMarkdownPreview {
                    self.state.showChanges = false
                }
            },
            onTogglePlainText: { [weak self] in
                self?.state.plainTextPreviewEnabled.toggle()
            },
            onSwitchRevision: { [weak self] delta in
                self?.state.switchRevision(by: delta)
            },
            onCursorMove: { [weak self] movement in
                self?.moveCursor(movement)
            },
            onDeleteWord: { [weak self] in
                self?.deleteWordBackward()
            },
            onKey: { [weak self] action in
                self?.handle(action)
            }
        )

        let host = UIHostingController(rootView: root)
        hostingController = host

        addChild(host)
        view.addSubview(host.view)

        host.view.translatesAutoresizingMaskIntoConstraints = false
        host.view.backgroundColor = .clear

        NSLayoutConstraint.activate([
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])

        let metrics = KeyboardLayoutMetrics.current(for: view)
        state.metrics = metrics

        let height = view.heightAnchor.constraint(equalToConstant: metrics.normalHeight)
        height.priority = .defaultHigh
        height.isActive = true
        heightConstraint = height

        host.didMove(toParent: self)

        reloadConfiguration()
        updateHeight()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)

        HapticFeedback.shared.attach(to: view)
        reloadConfiguration()
        syncProxyState()
        updateMetricsAndHeight()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        updateMetricsAndHeight()
    }

    override func textDidChange(_ textInput: UITextInput?) {
        super.textDidChange(textInput)
        syncProxyState()
    }

    override func selectionDidChange(_ textInput: UITextInput?) {
        super.selectionDidChange(textInput)
        syncProxyState()
    }

    private func syncProxyState() {
        state.fullAccessEnabled = hasFullAccess
        state.secureField = textDocumentProxy.isSecureTextEntry ?? false
        state.needsInputModeSwitchKey = needsInputModeSwitchKey
        state.returnKeyKind = mappedReturnKeyKind(textDocumentProxy.returnKeyType)
        state.suggestShift(for: textDocumentProxy.documentContextBeforeInput)

        if let selected = textDocumentProxy.selectedText, !selected.isEmpty {
            state.selectionContext = SelectionContext(text: selected, isEditable: true)
        } else {
            state.selectionContext = nil
        }

        updateHeight()
    }

    private func mappedReturnKeyKind(_ type: UIReturnKeyType?) -> KeyboardReturnKeyKind {
        switch type {
        case .done: return .done
        case .search, .google, .yahoo: return .search
        case .send: return .send
        case .go, .route, .join: return .go
        case .next: return .next
        default: return .defaultReturn
        }
    }

    private func reloadConfiguration() {
        let store = SharedStore()
        state.settings = store.loadSettings()
        state.configureLanguages(state.settings.enabledKeyboardLanguages)
        HapticFeedback.shared.configure(settings: state.settings)

        let builtIn = BuiltInAction.allCases.map { $0.request(settings: state.settings) }
        let custom = store.loadActions()
            .filter(\.enabled)
            .map(\.request)
        let combined = builtIn + custom

        if let pinnedOrder = state.settings.pinnedQuickActionIDs, !pinnedOrder.isEmpty {
            let lookup = Dictionary(uniqueKeysWithValues: combined.map { ($0.actionKey, $0) })
            var ordered: [ActionRequest] = []
            var seen = Set<String>()
            for key in pinnedOrder {
                if let match = lookup[key], seen.insert(key).inserted {
                    ordered.append(match)
                }
            }
            for item in combined where seen.insert(item.actionKey).inserted {
                ordered.append(item)
            }
            state.actions = ordered
        } else {
            state.actions = combined
        }
    }

    private func updateMetricsAndHeight() {
        let updated = KeyboardLayoutMetrics.current(for: view)
        if updated != state.metrics {
            state.metrics = updated
        }
        updateHeight()
    }

    private func updateHeight() {
        let metrics = state.metrics
        let targetHeight: CGFloat

        if state.phase == .review || state.isConversationActive {
            if state.aiComposerMode {
                targetHeight = metrics.conversationTypingHeight
            } else if state.isConversationActive && state.conversationMessages.count > 1 {
                targetHeight = metrics.conversationHeight
            } else {
                targetHeight = metrics.reviewHeight
            }
        } else if state.showsStatusBanner {
            targetHeight = metrics.normalWithBannerHeight
        } else {
            targetHeight = metrics.normalHeight
        }

        guard heightConstraint?.constant != targetHeight else { return }
        heightConstraint?.constant = targetHeight
        view.setNeedsLayout()
        view.layoutIfNeeded()
    }

    // MARK: - Typing & Cursor

    private func moveCursor(_ movement: Int) {
        guard movement != 0, !state.aiComposerMode else { return }
        textDocumentProxy.adjustTextPosition(byCharacterOffset: movement)
    }

    private func deleteWordBackward() {
        if state.aiComposerMode {
            state.deleteAIInstructionWord()
            return
        }

        let before = textDocumentProxy.documentContextBeforeInput ?? ""
        guard !before.isEmpty else {
            textDocumentProxy.deleteBackward()
            return
        }

        var count = 0
        var chars = Array(before)
        while let last = chars.last, last.isWhitespace {
            chars.removeLast()
            count += 1
        }
        while let last = chars.last, !last.isWhitespace {
            chars.removeLast()
            count += 1
        }

        let toDelete = max(1, count)
        for _ in 0..<toDelete {
            textDocumentProxy.deleteBackward()
        }
        state.suggestShift(for: textDocumentProxy.documentContextBeforeInput)
    }

    private func handle(_ action: KeyboardKeyAction) {
        if state.aiComposerMode {
            handleAIComposerKey(action)
            return
        }

        switch action {
        case let .insert(text):
            state.resetDoubleSpaceTimer()
            textDocumentProxy.insertText(text)
            state.consumeOneShotShift()

        case .shift:
            state.toggleShift()

        case .delete:
            state.resetDoubleSpaceTimer()
            textDocumentProxy.deleteBackward()
            state.suggestShift(for: textDocumentProxy.documentContextBeforeInput)

        case .letters:
            state.showLetters()

        case .numbers:
            state.showNumbers()

        case .symbols:
            state.showSymbols()

        case .space:
            if state.shouldConvertDoubleSpaceToPeriod(contextBefore: textDocumentProxy.documentContextBeforeInput) {
                textDocumentProxy.deleteBackward()
                textDocumentProxy.insertText(". ")
                if state.language.supportsShift {
                    state.shiftState = .shifted
                }
            } else {
                textDocumentProxy.insertText(" ")
                if state.page != .letters {
                    state.showLetters()
                }
                state.suggestShift(for: textDocumentProxy.documentContextBeforeInput)
            }

        case .returnKey:
            state.resetDoubleSpaceTimer()
            textDocumentProxy.insertText("\n")
            state.showLetters()
            if state.language.supportsShift {
                state.shiftState = .shifted
            }

        case .switchLanguage:
            state.switchLanguage()
            state.suggestShift(for: textDocumentProxy.documentContextBeforeInput)

        case .nextKeyboard:
            advanceToNextInputMode()

        case .none:
            break
        }
    }

    private func handleAIComposerKey(_ action: KeyboardKeyAction) {
        switch action {
        case let .insert(text):
            state.appendAIInstruction(text)
            state.consumeOneShotShift()

        case .delete:
            state.deleteAIInstructionCharacter()

        case .space:
            state.appendAIInstruction(" ")
            if state.page != .letters {
                state.showLetters()
            }
            state.suggestShift(for: state.aiInstruction)

        case .returnKey:
            if state.phase == .review || state.isConversationActive {
                sendFollowUp()
            } else {
                generateAskResponse()
            }

        case .shift:
            state.toggleShift()

        case .letters:
            state.showLetters()

        case .numbers:
            state.showNumbers()

        case .symbols:
            state.showSymbols()

        case .switchLanguage:
            state.switchLanguage()

        case .nextKeyboard:
            advanceToNextInputMode()

        case .none:
            break
        }
    }

    // MARK: - Ask AI

    private func startAskComposer() {
        guard hasFullAccess else {
            HapticFeedback.shared.notifyError()
            state.show(error: "Allow Full Access is required for AI requests.")
            updateHeight()
            return
        }

        guard textDocumentProxy.isSecureTextEntry != true else {
            HapticFeedback.shared.notifyError()
            state.show(error: "Plyph is disabled in password fields.")
            updateHeight()
            return
        }

        let selected = textDocumentProxy.selectedText?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let copied = UIPasteboard.general.string?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let availableFieldText =
            (textDocumentProxy.documentContextBeforeInput ?? "") +
            (textDocumentProxy.documentContextAfterInput ?? "")

        let context: String
        if !selected.isEmpty {
            context = selected
        } else if !copied.isEmpty {
            context = copied
        } else if !availableFieldText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            context = availableFieldText
        } else {
            context = ""
        }

        requestTask?.cancel()
        clearPendingWholeText()
        state.beginAIComposer(context: context)
        updateHeight()
    }

    private func cancelAskComposer() {
        state.cancelAIComposer()
        updateHeight()
    }

    private func generateAskResponse() {
        guard state.aiComposerMode else { return }

        let instruction = state.aiInstruction.trimmingCharacters(in: .whitespacesAndNewlines)
        let context = state.aiContext.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !instruction.isEmpty else { return }
        guard hasFullAccess else {
            HapticFeedback.shared.notifyError()
            state.show(error: "Allow Full Access is required for AI requests.")
            updateHeight()
            return
        }

        requestTask?.cancel()
        clearPendingWholeText()

        let settings = state.settings
        let request = ActionRequest(
            actionKey: "builtin:ask",
            label: "Ask",
            systemImage: "questionmark.bubble",
            prompt: AskPromptBuilder.systemPrompt,
            inputMode: .prompt,
            plainTextOutput: settings.prefersPlainText,
            usePersonalPreferences: settings.isAskUsingPersonalPreferences,
            outputBehavior: .preview,
            providerID: settings.runProviderID,
            model: settings.runModel,
            inputLimit: settings.runInputLimit,
            outputLimit: settings.runOutputLimit
        )

        let input = context.isEmpty
            ? instruction
            : AskPromptBuilder.userMessage(context: context, instruction: instruction)
        let badge = ProviderDirectory.formatBadge(
            settings: settings,
            providerOverride: request.providerID,
            modelOverride: request.model
        )

        state.aiComposerMode = false
        state.aiInsertResultMode = true
        state.result = ""
        state.errorMessage = ""
        state.phase = .running
        state.status = "Generating answer…"
        updateHeight()

        requestTask = Task {
            do {
                let result = try await AIClient().transform(
                    text: input,
                    request: request,
                    settings: settings
                )
                try Task.checkCancellation()

                let historyID = HistoryStore.shared.record(
                    actionTitle: "Ask",
                    actionIconName: "questionmark.bubble",
                    providerBadge: badge,
                    sourceSurface: "Keyboard",
                    userPrompt: instruction,
                    inputText: context.isEmpty ? nil : context,
                    outputText: result,
                    settings: settings
                )
                state.currentHistoryEntryID = historyID
                HapticFeedback.shared.notifySuccess()

                if settings.reviewBeforeKeyboardReplacement {
                    state.beginReviewResult(
                        title: "Ask",
                        icon: "questionmark.bubble",
                        providerBadge: badge,
                        sourceText: input,
                        request: request,
                        initialResult: result,
                        insertsResult: true,
                        outputBehavior: .preview,
                        conversational: settings.isConversationalReviewEnabled
                    )
                    updateHeight()
                } else {
                    insertGeneratedAnswer(result)
                }
            } catch is CancellationError {
                state.reset()
                updateHeight()
            } catch {
                HapticFeedback.shared.notifyError()
                state.aiInsertResultMode = false
                state.show(error: error.localizedDescription)
                updateHeight()
            }
        }
    }

    // MARK: - Action Execution

    private func performRecovery(_ recovery: KeyboardState.RecoveryAction) {
        guard let request = state.lastFailedRequest else { return }
        switch recovery {
        case .runOnWholeText:
            state.wholeTextMode = true
            state.errorMessage = ""
            state.recoveryAction = nil
            run(request)
        case .runFromClipboard:
            var clipboardRequest = request
            clipboardRequest.readsClipboard = true
            state.errorMessage = ""
            state.recoveryAction = nil
            run(clipboardRequest)
        }
    }

    private func run(_ request: ActionRequest) {
        guard hasFullAccess else {
            HapticFeedback.shared.notifyError()
            state.show(error: "Allow Full Access is required for provider requests and shared settings.")
            updateHeight()
            return
        }

        guard textDocumentProxy.isSecureTextEntry != true else {
            HapticFeedback.shared.notifyError()
            state.show(error: "Plyph is disabled in password fields.")
            updateHeight()
            return
        }

        let inputText: String
        let insertsResult: Bool

        if request.readsClipboard,
           let selection = textDocumentProxy.selectedText,
           !selection.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        {
            wholeTextSnapshot = nil
            state.wholeTextMode = false
            inputText = selection
            insertsResult = false
        } else if request.readsClipboard {
            let clipboardText = UIPasteboard.general.string ?? ""
            guard !clipboardText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                HapticFeedback.shared.notifyError()
                state.show(error: "Copy some text before running this action.")
                updateHeight()
                return
            }
            wholeTextSnapshot = nil
            inputText = clipboardText
            insertsResult = true
        } else if state.wholeTextMode {
            if let selection = textDocumentProxy.selectedText, !selection.isEmpty {
                HapticFeedback.shared.notifyError()
                state.show(error: "Whole text mode works when nothing is selected.")
                updateHeight()
                return
            }

            let snapshot = WholeTextSnapshot(
                before: textDocumentProxy.documentContextBeforeInput ?? "",
                after: textDocumentProxy.documentContextAfterInput ?? ""
            )

            guard !snapshot.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                HapticFeedback.shared.notifyError()
                let hasClipboard = !(UIPasteboard.general.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                state.show(
                    error: "No text around the cursor.",
                    recovery: hasClipboard ? .runFromClipboard : nil,
                    failedRequest: request
                )
                updateHeight()
                return
            }

            wholeTextSnapshot = snapshot
            inputText = snapshot.text
            insertsResult = false
        } else {
            guard let selection = textDocumentProxy.selectedText,
                  !selection.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            else {
                HapticFeedback.shared.notifyError()
                let fieldText = (textDocumentProxy.documentContextBeforeInput ?? "")
                    + (textDocumentProxy.documentContextAfterInput ?? "")
                let hasField = !fieldText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                let hasClipboard = !(UIPasteboard.general.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                let recovery: KeyboardState.RecoveryAction? = hasField ? .runOnWholeText : (hasClipboard ? .runFromClipboard : nil)
                state.show(
                    error: hasField ? "No text selected." : "Select text or copy something first.",
                    recovery: recovery,
                    failedRequest: request
                )
                updateHeight()
                return
            }

            wholeTextSnapshot = nil
            inputText = selection
            insertsResult = false
        }

        if request.outputBehavior == .openInAsk {
            requestTask?.cancel()
            clearPendingWholeText()
            state.beginAIComposer(context: inputText)
            updateHeight()
            return
        }

        requestTask?.cancel()

        let settings = state.settings
        let badge = ProviderDirectory.formatBadge(
            settings: settings,
            providerOverride: request.providerID,
            modelOverride: request.model
        )

        state.aiInsertResultMode = insertsResult
        state.activeOutputBehavior = request.outputBehavior
        state.originalSelection = insertsResult ? "" : inputText
        state.result = ""
        state.errorMessage = ""
        state.recoveryAction = nil
        state.phase = .running
        state.status = insertsResult
            ? "Running \(request.label) from clipboard…"
            : (state.wholeTextMode ? "Running \(request.label) on all text…" : "Running \(request.label)…")

        updateHeight()

        requestTask = Task {
            do {
                let result = try await AIClient().transform(
                    text: inputText,
                    request: request,
                    settings: settings
                )
                try Task.checkCancellation()

                let historyID = HistoryStore.shared.record(
                    actionTitle: request.label,
                    actionIconName: request.systemImage ?? "sparkles",
                    providerBadge: badge,
                    sourceSurface: "Keyboard",
                    inputText: inputText,
                    outputText: result,
                    settings: settings
                )
                state.currentHistoryEntryID = historyID
                HapticFeedback.shared.notifySuccess()

                if request.outputBehavior == .copyToClipboard {
                    UIPasteboard.general.string = result
                    clearPendingWholeText()
                    showTransientConfirmation("Copied \(request.label) result")
                    return
                }

                let shouldPreview = request.outputBehavior == .preview && settings.reviewBeforeKeyboardReplacement
                if shouldPreview {
                    state.beginReviewResult(
                        title: request.label,
                        icon: request.systemImage ?? "sparkles",
                        providerBadge: badge,
                        sourceText: inputText,
                        request: request,
                        initialResult: result,
                        insertsResult: insertsResult,
                        outputBehavior: request.outputBehavior,
                        conversational: settings.isConversationalReviewEnabled
                    )
                    updateHeight()
                } else if insertsResult {
                    insertGeneratedAnswer(result)
                } else {
                    try commit(
                        result: result,
                        original: inputText,
                        behavior: request.outputBehavior
                    )
                }
            } catch is CancellationError {
                clearPendingWholeText()
                state.reset()
                updateHeight()
            } catch {
                HapticFeedback.shared.notifyError()
                clearPendingWholeText()
                state.show(error: error.localizedDescription)
                updateHeight()
            }
        }
    }

    // MARK: - Refinements & Conversational Follow-Ups

    private func runQuickRefinement(_ instruction: String) {
        guard state.phase == .review,
              let request = state.conversationRequest
        else { return }

        guard hasFullAccess else {
            state.conversationError = "Allow Full Access is required for follow-up requests."
            return
        }

        requestTask?.cancel()
        let currentResult = state.activeDisplayResult
        let original = state.originalSelection.isEmpty ? state.conversationSourceText : state.originalSelection
        let title = state.activeActionTitle
        let settings = state.settings

        state.phase = .running
        state.status = "Refining…"
        updateHeight()

        requestTask = Task {
            do {
                let updated = try await AIClient().refine(
                    originalText: original,
                    originalRequestLabel: title,
                    currentResult: currentResult,
                    instruction: instruction,
                    request: request,
                    settings: settings
                )
                try Task.checkCancellation()
                state.appendRefinedRevision(updated)
                syncCurrentHistoryEntry()
                HapticFeedback.shared.notifySuccess()
                updateHeight()
            } catch is CancellationError {
                state.phase = .review
                updateHeight()
            } catch {
                HapticFeedback.shared.notifyError()
                state.phase = .review
                state.conversationError = error.localizedDescription
                updateHeight()
            }
        }
    }

    private func startFollowUpComposer() {
        guard state.phase == .review else { return }
        state.beginFollowUpComposer()
        updateHeight()
    }

    private func sendFollowUp() {
        guard state.phase == .review,
              let request = state.conversationRequest
        else { return }

        guard hasFullAccess else {
            state.conversationError = "Allow Full Access is required for follow-up requests."
            return
        }

        guard let instruction = state.appendFollowUp() else { return }

        requestTask?.cancel()
        let settings = state.settings
        let sourceText = state.conversationSourceText
        let currentResult = state.activeDisplayResult
        let isConversational = state.isConversationActive
        let history = state.providerConversationHistory
        let title = state.activeActionTitle

        state.phase = .running
        state.status = "Updating response…"
        updateHeight()

        requestTask = Task {
            do {
                let response: String
                if isConversational {
                    response = try await AIClient().continueConversation(
                        sourceText: sourceText,
                        history: history,
                        request: request,
                        settings: settings
                    )
                } else {
                    response = try await AIClient().refine(
                        originalText: state.originalSelection.isEmpty ? sourceText : state.originalSelection,
                        originalRequestLabel: title,
                        currentResult: currentResult,
                        instruction: instruction,
                        request: request,
                        settings: settings
                    )
                }

                try Task.checkCancellation()

                if isConversational {
                    state.appendConversationResponse(response)
                } else {
                    state.appendRefinedRevision(response)
                }
                syncCurrentHistoryEntry()
                HapticFeedback.shared.notifySuccess()
                updateHeight()
            } catch is CancellationError {
                state.phase = .review
                updateHeight()
            } catch {
                HapticFeedback.shared.notifyError()
                state.phase = .review
                state.conversationError = error.localizedDescription
                updateHeight()
            }
        }
    }

    private func syncCurrentHistoryEntry() {
        guard let id = state.currentHistoryEntryID else { return }
        let discussion = state.conversationMessages.map {
            HistoryEntry.Message(
                role: $0.role == .user ? "user" : "assistant",
                content: $0.text
            )
        }
        HistoryStore.shared.update(
            id: id,
            outputText: state.activeDisplayResult,
            revisions: state.revisions,
            discussion: discussion,
            settings: state.settings
        )
    }

    // MARK: - Commit, Copy & Undo

    private func commitReviewedResult() {
        let result = state.activeDisplayResult
        guard !result.isEmpty else { return }

        if state.activeOutputBehavior == .copyToClipboard {
            UIPasteboard.general.string = result
            HapticFeedback.shared.notifySuccess()
            showTransientConfirmation("Copied result")
            return
        }

        if state.aiInsertResultMode {
            insertGeneratedAnswer(result)
            return
        }

        let original = state.originalSelection
        guard !original.isEmpty else {
            insertGeneratedAnswer(result)
            return
        }

        do {
            try commit(
                result: result,
                original: original,
                behavior: state.activeOutputBehavior
            )
        } catch {
            HapticFeedback.shared.notifyError()
            clearPendingWholeText()
            state.show(error: error.localizedDescription)
            updateHeight()
        }
    }

    private func copyConversationResult() {
        let result = state.activeDisplayResult
        guard !result.isEmpty else { return }
        UIPasteboard.general.string = result
        HapticFeedback.shared.notifySuccess()
        state.status = "Copied"
    }

    private func insertGeneratedAnswer(_ result: String) {
        textDocumentProxy.insertText(result)
        registerUndo(insertedText: result, restoredText: "", wasWholeText: false, banner: "Inserted")
        HapticFeedback.shared.notifySuccess()
        state.reset()
        updateHeight()
    }

    private func commit(
        result: String,
        original: String,
        behavior: ActionOutputBehavior
    ) throws {
        let finalText: String
        switch behavior {
        case .insertBeforeSelection:
            finalText = "\(result)\n\n\(original)"
        case .insertAfterSelection:
            finalText = "\(original)\n\n\(result)"
        default:
            finalText = result
        }

        let wasWholeText: Bool
        if let snapshot = wholeTextSnapshot {
            try replaceWholeText(result: finalText, snapshot: snapshot)
            wasWholeText = true
        } else {
            guard textDocumentProxy.selectedText == original else {
                throw KeyboardError.selectionChanged
            }
            textDocumentProxy.insertText(finalText)
            wasWholeText = false
        }

        clearPendingWholeText()
        registerUndo(
            insertedText: finalText,
            restoredText: original,
            wasWholeText: wasWholeText,
            banner: behavior == .insertBeforeSelection || behavior == .insertAfterSelection ? "Inserted" : "Replaced"
        )
        HapticFeedback.shared.notifySuccess()
        state.reset()
        updateHeight()
    }

    private func registerUndo(insertedText: String, restoredText: String, wasWholeText: Bool, banner: String) {
        lastUndoSnapshot = UndoSnapshot(
            insertedText: insertedText,
            restoredText: restoredText,
            wasWholeText: wasWholeText
        )
        state.canUndoLastReplacement = true
        state.undoBannerMessage = banner

        undoTimerTask?.cancel()
        undoTimerTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(12))
            guard !Task.isCancelled else { return }
            clearUndo()
        }
    }

    private func performUndo() {
        guard let snapshot = lastUndoSnapshot else { return }
        let before = textDocumentProxy.documentContextBeforeInput ?? ""
        guard before.hasSuffix(snapshot.insertedText) else {
            clearUndo()
            state.show(error: "Cursor moved — undo is no longer available.")
            updateHeight()
            return
        }

        for _ in snapshot.insertedText {
            textDocumentProxy.deleteBackward()
        }
        if !snapshot.restoredText.isEmpty {
            textDocumentProxy.insertText(snapshot.restoredText)
        }
        HapticFeedback.shared.notifyWarning()
        clearUndo()
        showTransientConfirmation("Undone")
    }

    private func clearUndo() {
        undoTimerTask?.cancel()
        undoTimerTask = nil
        lastUndoSnapshot = nil
        state.canUndoLastReplacement = false
        state.undoBannerMessage = ""
        updateHeight()
    }

    private func showTransientConfirmation(_ message: String) {
        state.reset(status: message)
        state.phase = .done
        updateHeight()
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(900))
            if state.phase == .done {
                state.reset()
                updateHeight()
            }
        }
    }

    private func replaceWholeText(
        result: String,
        snapshot: WholeTextSnapshot
    ) throws {
        guard textDocumentProxy.selectedText?.isEmpty ?? true else {
            throw KeyboardError.textChanged
        }

        let currentBefore = textDocumentProxy.documentContextBeforeInput ?? ""
        let currentAfter = textDocumentProxy.documentContextAfterInput ?? ""

        guard currentBefore == snapshot.before,
              currentAfter == snapshot.after
        else {
            throw KeyboardError.textChanged
        }

        if !snapshot.after.isEmpty {
            textDocumentProxy.adjustTextPosition(byCharacterOffset: snapshot.after.count)
        }

        for _ in snapshot.text {
            textDocumentProxy.deleteBackward()
        }

        textDocumentProxy.insertText(result)
    }

    private func clearPendingWholeText() {
        wholeTextSnapshot = nil
    }

    private func cancelReview() {
        requestTask?.cancel()
        clearPendingWholeText()
        state.reset()
        updateHeight()
    }
}

private enum KeyboardError: LocalizedError {
    case selectionChanged
    case textChanged

    var errorDescription: String? {
        switch self {
        case .selectionChanged:
            return "The selection changed. Select it again and retry."
        case .textChanged:
            return "The text or cursor changed. Tap All and retry."
        }
    }
}
