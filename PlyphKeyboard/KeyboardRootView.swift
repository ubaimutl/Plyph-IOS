import SwiftUI
import UIKit

struct KeyboardRootView: View {
    @ObservedObject var state: KeyboardState

    let onRun: (ActionRequest) -> Void
    let onReplace: () -> Void
    let onCopy: () -> Void
    let onCancel: () -> Void
    let onUndo: () -> Void
    let onRecover: (KeyboardState.RecoveryAction) -> Void
    let onToggleWholeText: () -> Void
    let onStartAsk: () -> Void
    let onGenerateAsk: () -> Void
    let onCancelAsk: () -> Void
    let onStartFollowUp: () -> Void
    let onSendFollowUp: () -> Void
    let onQuickRefine: (String) -> Void
    let onCollapseFollowUp: () -> Void
    let onSelectResponse: (UUID) -> Void
    let onToggleChanges: () -> Void
    let onToggleMarkdownPreview: () -> Void
    let onTogglePlainText: () -> Void
    let onSwitchRevision: (Int) -> Void
    let onCursorMove: (Int) -> Void
    let onDeleteWord: () -> Void
    let onKey: (KeyboardKeyAction) -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if state.showsStatusBanner && state.phase != .review && !state.isConversationActive {
                transientBanner
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }

            if state.phase == .review || state.isConversationActive {
                reviewWorkspace

                if state.aiComposerMode {
                    KeyboardTypingView(
                        state: state,
                        metrics: state.metrics,
                        onCursorMove: onCursorMove,
                        onDeleteWord: onDeleteWord,
                        onKey: onKey
                    )
                }
            } else {
                if state.aiComposerMode {
                    askComposerBar
                } else {
                    actionBar
                }

                KeyboardTypingView(
                    state: state,
                    metrics: state.metrics,
                    onCursorMove: onCursorMove,
                    onDeleteWord: onDeleteWord,
                    onKey: onKey
                )
            }
        }
        .padding(.top, 5)
        .padding(.bottom, 5)
        .background(Color.clear)
        .animation(.easeInOut(duration: 0.16), value: state.showsStatusBanner)
        .animation(.easeInOut(duration: 0.18), value: state.phase)
    }

    // MARK: - Transient Banner (Only visible during active status, errors, or undo window)

    private var transientBanner: some View {
        HStack(spacing: 8) {
            if state.phase == .running {
                ProgressView()
                    .controlSize(.small)
                Text(state.status.isEmpty ? "Working…" : state.status)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                Spacer(minLength: 4)
                Button("Cancel", action: onCancel)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            } else if state.phase == .error {
                Image(systemName: "exclamationmark.circle.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color(uiColor: .systemRed))
                Text(state.errorMessage)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                Spacer(minLength: 4)
                if let recovery = state.recoveryAction {
                    Button(recovery == .runOnWholeText ? "Use All" : "Clipboard") {
                        HapticFeedback.shared.actionTapped()
                        onRecover(recovery)
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(Color(uiColor: .systemBlue), in: Capsule(style: .continuous))
                }
                Button {
                    onCancel()
                } label: {
                    Image(systemName: "xmark")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.secondary)
                        .padding(5)
                }
            } else if state.canUndoLastReplacement {
                Image(systemName: "checkmark.circle.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color(uiColor: .systemGreen))
                Text(state.undoBannerMessage.isEmpty ? "Replaced" : state.undoBannerMessage)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                Spacer(minLength: 4)
                Button {
                    HapticFeedback.shared.actionTapped()
                    onUndo()
                } label: {
                    Label("Undo", systemImage: "arrow.uturn.backward")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Color.primary.opacity(0.12), in: Capsule(style: .continuous))
                }
                .buttonStyle(.plain)
            } else if state.phase == .done {
                Image(systemName: "checkmark.circle.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color(uiColor: .systemGreen))
                Text(state.status)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                Spacer(minLength: 4)
            } else if state.secureField {
                Image(systemName: "lock.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text("AI actions are paused in password fields")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 4)
            } else if !state.fullAccessEnabled {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(Color(uiColor: .systemOrange))
                Text("Enable Allow Full Access in iOS Settings to run AI actions")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Spacer(minLength: 4)
            }
        }
        .padding(.horizontal, 12)
        .frame(minHeight: state.metrics.bannerHeight)
        .plyphGlassCapsule(
            tint: state.phase == .error ? Color(uiColor: .systemRed).opacity(0.20) : nil,
            interactive: false,
            reduceTransparency: reduceTransparency
        )
        .padding(.horizontal, state.metrics.rowSidePadding + 2)
    }

    // MARK: - iOS 26 Floating Liquid Glass Action Bar

    private var actionBar: some View {
        HStack(spacing: 6) {
            Button {
                HapticFeedback.shared.actionTapped()
                onToggleWholeText()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: state.wholeTextMode ? "doc.text.fill" : "doc.text")
                        .font(.system(size: 12.5, weight: .semibold))
                    Text("All")
                        .font(.caption.weight(.semibold))
                }
                .foregroundStyle(state.wholeTextMode ? Color.white : Color.primary)
                .padding(.horizontal, 10)
                .frame(height: state.metrics.actionBarHeight - 8)
                .background {
                    if state.wholeTextMode {
                        Capsule(style: .continuous)
                            .fill(Color(uiColor: .systemBlue))
                    }
                }
            }
            .buttonStyle(.plain)
            .plyphGlassCapsule(
                tint: state.wholeTextMode ? Color(uiColor: .systemBlue) : nil,
                interactive: true,
                reduceTransparency: reduceTransparency
            )
            .disabled(state.secureField || state.phase == .running)
            .opacity(state.secureField || state.phase == .running ? 0.38 : 1)

            ScrollView(.horizontal, showsIndicators: false) {
                PlyphGlassGroup(spacing: 6) {
                    HStack(spacing: 6) {
                        actionPill(
                            title: "Ask",
                            systemImage: "questionmark.bubble",
                            isAccent: true
                        ) {
                            HapticFeedback.shared.actionTapped()
                            onStartAsk()
                        }

                        ForEach(state.displayedActions) { action in
                            actionPill(
                                title: action.label,
                                systemImage: action.systemImage ?? "sparkles",
                                isAccent: false
                            ) {
                                HapticFeedback.shared.actionTapped()
                                onRun(action)
                            }
                        }
                    }
                    .padding(.vertical, 3)
                    .padding(.trailing, 4)
                }
            }
            .disabled(state.secureField || !state.fullAccessEnabled || state.phase == .running)
            .opacity(state.secureField || !state.fullAccessEnabled || state.phase == .running ? 0.42 : 1)
        }
        .padding(.horizontal, state.metrics.rowSidePadding + 2)
        .frame(height: state.metrics.actionBarHeight)
    }

    private func actionPill(
        title: String,
        systemImage: String,
        isAccent: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: systemImage)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(isAccent ? Color(uiColor: .systemBlue) : Color.primary)

                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.primary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 11)
            .frame(height: state.metrics.actionBarHeight - 8)
        }
        .buttonStyle(.plain)
        .plyphGlassCapsule(
            tint: nil,
            interactive: true,
            reduceTransparency: reduceTransparency
        )
    }

    // MARK: - Ask Composer Bar (Liquid Glass Capsule)

    private var askComposerBar: some View {
        HStack(spacing: 7) {
            Button {
                HapticFeedback.shared.modifierKeyTapped()
                onCancelAsk()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.primary)
                    .frame(width: 34, height: 34)
            }
            .buttonStyle(.plain)
            .plyphGlassCapsule(interactive: true, reduceTransparency: reduceTransparency)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 2) {
                    if state.aiInstruction.isEmpty {
                        Text(askPlaceholder)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    } else {
                        Text(state.aiInstruction)
                            .font(.subheadline)
                            .foregroundStyle(.primary)
                        RoundedRectangle(cornerRadius: 1)
                            .fill(Color(uiColor: .systemBlue))
                            .frame(width: 2, height: 16)
                    }
                }
                .lineLimit(1)
                .padding(.horizontal, 12)
                .frame(minWidth: 120, minHeight: 34, alignment: .leading)
            }
            .plyphGlassCapsule(interactive: false, reduceTransparency: reduceTransparency)

            let canSubmit = !state.aiInstruction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && state.phase != .running

            Button {
                HapticFeedback.shared.actionTapped()
                onGenerateAsk()
            } label: {
                Image(systemName: "arrow.up")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(Color.white)
                    .frame(width: 34, height: 34)
                    .background(
                        Color(uiColor: .systemBlue).opacity(canSubmit ? 1 : 0.35),
                        in: Circle()
                    )
            }
            .buttonStyle(.plain)
            .disabled(!canSubmit)
        }
        .padding(.horizontal, state.metrics.rowSidePadding + 2)
        .frame(height: state.metrics.actionBarHeight)
    }

    private var askPlaceholder: String {
        let compact = state.aiContext
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if compact.isEmpty {
            return "Ask Plyph…"
        }
        let preview = compact.count > 26 ? String(compact.prefix(25)) + "…" : compact
        return "Ask about “\(preview)”…"
    }

    // MARK: - Review & Conversational Workspace (Diff + Revisions + Quick Refinements)

    private var reviewWorkspace: some View {
        VStack(alignment: .leading, spacing: 6) {
            reviewHeader

            if state.isConversationActive && state.conversationMessages.count > 1 {
                conversationHistory
                    .frame(maxHeight: state.aiComposerMode ? 108 : .infinity)
            } else {
                singleResultCard
                    .frame(maxHeight: state.aiComposerMode ? 108 : .infinity)
            }

            if !state.aiComposerMode && state.phase == .review {
                quickRefinementStrip
            }

            if state.settings.isConversationalReviewEnabled || state.isConversationActive || state.aiComposerMode {
                followUpComposer
            }

            if !state.conversationError.isEmpty {
                Text(state.conversationError)
                    .font(.caption2)
                    .foregroundStyle(Color(uiColor: .systemRed))
                    .lineLimit(2)
                    .padding(.horizontal, 4)
            }

            reviewFooterControls
        }
        .padding(.horizontal, state.metrics.rowSidePadding + 3)
    }

    private var reviewHeader: some View {
        HStack(spacing: 6) {
            Image(systemName: state.activeActionIcon)
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color(uiColor: .systemBlue))

            Text(state.activeActionTitle.isEmpty ? "Result" : state.activeActionTitle)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)

            if !state.activeProviderBadge.isEmpty {
                Text(state.activeProviderBadge)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }

            Spacer(minLength: 4)

            if state.revisions.count > 1 {
                HStack(spacing: 2) {
                    Button {
                        HapticFeedback.shared.cursorMoved()
                        onSwitchRevision(-1)
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.caption2.weight(.semibold))
                            .frame(width: 22, height: 22)
                    }
                    .buttonStyle(.plain)
                    .disabled(!state.canGoPreviousRevision)
                    .opacity(state.canGoPreviousRevision ? 1 : 0.35)

                    Text("\(state.revisionIndex + 1)/\(state.revisions.count)")
                        .font(.caption2.monospacedDigit().weight(.medium))
                        .foregroundStyle(.secondary)

                    Button {
                        HapticFeedback.shared.cursorMoved()
                        onSwitchRevision(1)
                    } label: {
                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.semibold))
                            .frame(width: 22, height: 22)
                    }
                    .buttonStyle(.plain)
                    .disabled(!state.canGoNextRevision)
                    .opacity(state.canGoNextRevision ? 1 : 0.35)
                }
                .padding(.horizontal, 4)
                .background(Color.primary.opacity(0.08), in: Capsule(style: .continuous))
            }

            if state.hasOriginalDiff {
                Button {
                    HapticFeedback.shared.actionTapped()
                    onToggleChanges()
                } label: {
                    Label("Diff", systemImage: "plus.forwardslash.minus")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(state.showChanges ? Color.white : Color.primary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(
                            state.showChanges ? Color(uiColor: .systemBlue) : Color.primary.opacity(0.09),
                            in: Capsule(style: .continuous)
                        )
                }
                .buttonStyle(.plain)
            }

            if state.hasMarkdownInActiveResult && !state.showChanges {
                Button {
                    HapticFeedback.shared.actionTapped()
                    onToggleMarkdownPreview()
                } label: {
                    Image(systemName: state.renderMarkdownPreview ? "doc.richtext.fill" : "doc.plaintext")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(state.renderMarkdownPreview ? Color.white : Color.primary)
                        .frame(width: 26, height: 24)
                        .background(
                            state.renderMarkdownPreview ? Color(uiColor: .systemBlue) : Color.primary.opacity(0.09),
                            in: Capsule(style: .continuous)
                        )
                }
                .buttonStyle(.plain)
                .accessibilityLabel(state.renderMarkdownPreview ? "Show raw text" : "Preview Markdown")
            }
        }
        .padding(.horizontal, 4)
    }

    private var singleResultCard: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                if state.phase == .running {
                    HStack(spacing: 8) {
                        ProgressView()
                            .controlSize(.small)
                        Text("Refining…")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                } else {
                    resultRenderedText(state.activeDisplayResult)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(12)
        }
        .background(
            reviewSurfaceFill,
            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.09), lineWidth: 0.6)
        }
    }

    private var conversationHistory: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 7) {
                    ForEach(state.conversationMessages) { message in
                        conversationMessage(message)
                            .id(message.id)
                    }

                    if state.phase == .running {
                        HStack(spacing: 7) {
                            ProgressView()
                                .controlSize(.small)
                            Text("Thinking…")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 6)
                    }
                }
                .padding(8)
            }
            .background(
                reviewSurfaceFill,
                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.09), lineWidth: 0.6)
            }
            .onChange(of: state.conversationMessages.count) {
                guard let last = state.conversationMessages.last else { return }
                withAnimation(.easeOut(duration: 0.18)) {
                    proxy.scrollTo(last.id, anchor: .bottom)
                }
            }
        }
    }

    @ViewBuilder
    private func conversationMessage(_ message: KeyboardState.ConversationMessage) -> some View {
        if message.role == .user {
            HStack {
                Spacer(minLength: 40)
                Text(message.text)
                    .font(.subheadline)
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 7)
                    .background(
                        Color(uiColor: .systemBlue),
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                    )
            }
        } else {
            let isActive = state.activeResponseID == message.id
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 5) {
                    Text("Result")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    if isActive {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(Color(uiColor: .systemBlue))
                    }
                }

                if isActive && state.showChanges && state.hasOriginalDiff {
                    Text(DiffEngine.attributedDiff(
                        original: state.originalSelection,
                        result: state.activeDisplayResult,
                        fontSize: 14.5
                    ))
                    .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    resultRenderedText(
                        state.plainTextPreviewEnabled
                            ? MarkdownPlainTextConverter.convert(message.text)
                            : message.text
                    )
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(9)
            .background(
                isActive ? Color.primary.opacity(0.08) : Color.clear,
                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
            )
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .onTapGesture {
                HapticFeedback.shared.cursorMoved()
                onSelectResponse(message.id)
            }
            .accessibilityAddTraits(isActive ? .isSelected : AccessibilityTraits())
        }
    }

    @ViewBuilder
    private func resultRenderedText(_ value: String) -> some View {
        if state.showChanges && state.hasOriginalDiff {
            Text(DiffEngine.attributedDiff(
                original: state.originalSelection,
                result: value,
                fontSize: 15
            ))
        } else if state.renderMarkdownPreview {
            Text(MarkdownParser.attributedString(from: value, fontSize: 15))
        } else {
            Text(value)
                .font(.subheadline)
                .foregroundStyle(.primary)
        }
    }

    private var quickRefinementStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(KeyboardState.quickRefinements, id: \.label) { chip in
                    Button {
                        HapticFeedback.shared.actionTapped()
                        onQuickRefine(chip.instruction)
                    } label: {
                        Text(chip.label)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.primary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                    }
                    .buttonStyle(.plain)
                    .plyphGlassCapsule(interactive: true, reduceTransparency: reduceTransparency)
                }
            }
            .padding(.vertical, 1)
        }
    }

    private var followUpComposer: some View {
        HStack(spacing: 6) {
            if state.aiComposerMode {
                Button {
                    HapticFeedback.shared.modifierKeyTapped()
                    onCollapseFollowUp()
                } label: {
                    Image(systemName: "keyboard.chevron.compact.down")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.primary)
                        .frame(width: 32, height: 32)
                }
                .buttonStyle(.plain)
                .plyphGlassCapsule(interactive: true, reduceTransparency: reduceTransparency)
            }

            Button {
                HapticFeedback.shared.actionTapped()
                onStartFollowUp()
            } label: {
                ScrollView(.horizontal, showsIndicators: false) {
                    Text(
                        state.aiInstruction.isEmpty
                            ? "Refine or ask for changes…"
                            : state.aiInstruction
                    )
                    .font(.caption.weight(.medium))
                    .foregroundStyle(state.aiInstruction.isEmpty ? Color.secondary : Color.primary)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, 11)
                .frame(maxWidth: .infinity, minHeight: 32)
            }
            .buttonStyle(.plain)
            .plyphGlassCapsule(interactive: false, reduceTransparency: reduceTransparency)
            .disabled(state.phase == .running)

            let canSend = !state.aiInstruction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && state.phase != .running

            Button {
                HapticFeedback.shared.actionTapped()
                onSendFollowUp()
            } label: {
                Image(systemName: "arrow.up")
                    .font(.system(size: 13.5, weight: .bold))
                    .foregroundStyle(Color.white)
                    .frame(width: 32, height: 32)
                    .background(
                        Color(uiColor: .systemBlue).opacity(canSend ? 1 : 0.35),
                        in: Circle()
                    )
            }
            .buttonStyle(.plain)
            .disabled(!canSend)
        }
    }

    private var reviewFooterControls: some View {
        HStack(spacing: 6) {
            if state.conversationRequest?.plainTextOutput == false {
                Button {
                    HapticFeedback.shared.actionTapped()
                    onTogglePlainText()
                } label: {
                    Label("Plain", systemImage: "textformat")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(state.plainTextPreviewEnabled ? Color.white : Color.primary)
                        .padding(.horizontal, 10)
                        .frame(height: 34)
                        .background {
                            if state.plainTextPreviewEnabled {
                                Capsule(style: .continuous)
                                    .fill(Color(uiColor: .systemBlue))
                            }
                        }
                }
                .buttonStyle(.plain)
                .plyphGlassCapsule(
                    tint: state.plainTextPreviewEnabled ? Color(uiColor: .systemBlue) : nil,
                    interactive: true,
                    reduceTransparency: reduceTransparency
                )
            }

            Spacer(minLength: 2)

            Button("Cancel") {
                HapticFeedback.shared.modifierKeyTapped()
                onCancel()
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(.primary)
            .padding(.horizontal, 12)
            .frame(height: 34)
            .plyphGlassCapsule(interactive: true, reduceTransparency: reduceTransparency)

            Button {
                HapticFeedback.shared.actionTapped()
                onCopy()
            } label: {
                Label("Copy", systemImage: "doc.on.doc")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 11)
                    .frame(height: 34)
            }
            .buttonStyle(.plain)
            .plyphGlassCapsule(interactive: true, reduceTransparency: reduceTransparency)
            .disabled(state.phase == .running)
            .opacity(state.phase == .running ? 0.38 : 1)

            Button {
                HapticFeedback.shared.actionTapped()
                onReplace()
            } label: {
                Text(state.primaryCommitTitle)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, 14)
                    .frame(height: 34)
                    .background(Color(uiColor: .systemBlue), in: Capsule(style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(state.phase == .running)
            .opacity(state.phase == .running ? 0.38 : 1)
        }
        .frame(minHeight: 36)
    }

    private var reviewSurfaceFill: Color {
        if colorScheme == .dark {
            return reduceTransparency
                ? Color(uiColor: .secondarySystemBackground)
                : Color.black.opacity(0.32)
        }
        return reduceTransparency
            ? Color(uiColor: .systemBackground)
            : Color.white.opacity(0.84)
    }
}
