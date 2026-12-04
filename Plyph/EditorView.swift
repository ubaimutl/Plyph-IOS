import SwiftUI
import UIKit

struct EditorView: View {
    @EnvironmentObject private var state: AppState
    @FocusState private var focusedField: Field?

    private enum Field {
        case input
        case ask
        case refine
        case output
    }

    private let quickRefinements: [(label: String, instruction: String)] = [
        ("Shorter", "Make this noticeably shorter and more concise while keeping the key meaning."),
        ("Clearer", "Rewrite this to be clearer and easier to read while preserving the meaning."),
        ("Formal", "Rewrite this in a more polished, professional tone."),
        ("Casual", "Rewrite this in a warmer, more casual conversational tone."),
        ("Fix grammar", "Fix any grammar, spelling, or punctuation issues without changing the tone.")
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                inputCard

                askBar

                actionsSection

                if state.isRunning {
                    runningCard
                }

                if !state.output.isEmpty {
                    resultCard
                }
            }
            .padding()
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("Plyph")
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") {
                    focusedField = nil
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                if !state.input.isEmpty || !state.output.isEmpty {
                    Button("Clear", systemImage: "trash") {
                        state.clearEditor()
                    }
                }
            }
        }
    }

    // MARK: - Input Card

    private var inputCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            ZStack(alignment: .topLeading) {
                TextEditor(text: $state.input)
                    .focused($focusedField, equals: .input)
                    .frame(minHeight: 160)
                    .scrollContentBackground(.hidden)
                    .padding(10)
                    .accessibilityLabel("Text to transform")

                if state.input.isEmpty {
                    Text("Paste or type text to transform, or ask a question below…")
                        .font(.body)
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, 15)
                        .padding(.vertical, 18)
                        .allowsHitTesting(false)
                }
            }
            .background(
                Color(uiColor: .secondarySystemGroupedBackground),
                in: RoundedRectangle(cornerRadius: 16, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Color(uiColor: .separator).opacity(0.45), lineWidth: 0.6)
            }

            HStack(spacing: 8) {
                let chars = state.input.count
                let tokens = AIClient.estimateTokens(characterCount: chars)
                Text(chars == 0 ? "Ready" : "\(chars) chars · ~\(tokens) tok")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)

                Spacer()

                PlyphGlassGroup(spacing: 8) {
                    HStack(spacing: 8) {
                        Button {
                            if let pasted = UIPasteboard.general.string {
                                state.input = pasted
                            }
                        } label: {
                            Label("Paste", systemImage: "doc.on.clipboard")
                                .font(.caption.weight(.semibold))
                        }
                        .plyphGlassButton(prominent: false)
                        .controlSize(.small)

                        if !state.input.isEmpty {
                            Button {
                                state.clearEditor()
                            } label: {
                                Label("Clear", systemImage: "xmark")
                                    .font(.caption.weight(.semibold))
                            }
                            .plyphGlassButton(prominent: false)
                            .controlSize(.small)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Ask AI Bar

    private var askBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "questionmark.bubble")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.accentColor)

            TextField(
                state.input.isEmpty ? "Ask Plyph anything…" : "Ask about this text…",
                text: $state.askDraft
            )
            .focused($focusedField, equals: .ask)
            .submitLabel(.send)
            .onSubmit {
                focusedField = nil
                state.runAsk()
            }

            let canAsk = !state.askDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !state.isRunning

            Button {
                focusedField = nil
                state.runAsk()
            } label: {
                Image(systemName: "arrow.up")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(width: 30, height: 30)
                    .background(
                        Color.accentColor.opacity(canAsk ? 1 : 0.35),
                        in: Circle()
                    )
            }
            .buttonStyle(.plain)
            .disabled(!canAsk)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .plyphGlassCapsule(interactive: false)
    }

    // MARK: - Action Strip

    private var actionsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Actions")
                    .font(.headline)
                Spacer()
                Text(ProviderDirectory.formatBadge(settings: state.settings))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                PlyphGlassGroup(spacing: 8) {
                    HStack(spacing: 8) {
                        ForEach(BuiltInAction.allCases) { action in
                            Button {
                                focusedField = nil
                                state.run(action)
                            } label: {
                                Label(action.rawValue, systemImage: action.systemImage)
                                    .font(.subheadline.weight(.medium))
                            }
                            .plyphGlassButton(prominent: false)
                            .disabled(state.isRunning)
                        }

                        ForEach(state.actions.filter(\.enabled)) { action in
                            Button {
                                focusedField = nil
                                state.run(action)
                            } label: {
                                Label(action.name, systemImage: action.resolvedIconName)
                                    .font(.subheadline.weight(.medium))
                            }
                            .plyphGlassButton(prominent: false)
                            .disabled(state.isRunning)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
    }

    // MARK: - Running Card

    private var runningCard: some View {
        HStack(spacing: 12) {
            ProgressView()
            VStack(alignment: .leading, spacing: 2) {
                Text(state.activeActionTitle.isEmpty ? "Generating…" : "Running \(state.activeActionTitle)…")
                    .font(.subheadline.weight(.semibold))
                if !state.activeProviderBadge.isEmpty {
                    Text(state.activeProviderBadge)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            Button("Cancel") {
                state.cancelRequest()
            }
            .plyphGlassButton(prominent: false)
            .controlSize(.small)
        }
        .padding(14)
        .background(
            Color(uiColor: .secondarySystemGroupedBackground),
            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
        )
    }

    // MARK: - Result Card (Diff + Markdown Preview + Revisions + Refinements)

    private var resultCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                PlyphIconBadge(systemName: state.activeActionIcon, size: 26)

                VStack(alignment: .leading, spacing: 1) {
                    Text(state.activeActionTitle.isEmpty ? "Result" : state.activeActionTitle)
                        .font(.headline)
                    if !state.activeProviderBadge.isEmpty {
                        Text(state.activeProviderBadge)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer()

                if state.revisions.count > 1 {
                    HStack(spacing: 4) {
                        Button {
                            state.switchRevision(by: -1)
                        } label: {
                            Image(systemName: "chevron.left")
                                .font(.caption.weight(.semibold))
                        }
                        .disabled(!state.canGoPreviousRevision)

                        Text("\(state.revisionIndex + 1)/\(state.revisions.count)")
                            .font(.caption.monospacedDigit().weight(.medium))
                            .foregroundStyle(.secondary)

                        Button {
                            state.switchRevision(by: 1)
                        } label: {
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                        }
                        .disabled(!state.canGoNextRevision)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color(uiColor: .secondarySystemFill), in: Capsule(style: .continuous))
                }
            }

            // View mode toggles (Diff / Markdown Preview / Raw Edit)
            HStack(spacing: 8) {
                if state.hasDiff {
                    Button {
                        state.showChanges.toggle()
                        if state.showChanges { state.renderMarkdownPreview = false }
                    } label: {
                        Label("Changes", systemImage: "plus.forwardslash.minus")
                            .font(.caption.weight(.semibold))
                    }
                    .plyphGlassButton(prominent: state.showChanges)
                    .controlSize(.small)
                }

                if state.hasMarkdownInOutput {
                    Button {
                        state.renderMarkdownPreview.toggle()
                        if state.renderMarkdownPreview { state.showChanges = false }
                    } label: {
                        Label(
                            state.renderMarkdownPreview ? "Preview" : "Raw",
                            systemImage: state.renderMarkdownPreview ? "doc.richtext" : "doc.plaintext"
                        )
                        .font(.caption.weight(.semibold))
                    }
                    .plyphGlassButton(prominent: state.renderMarkdownPreview)
                    .controlSize(.small)

                    Button {
                        state.stripMarkdownFromOutput()
                    } label: {
                        Label("Clean", systemImage: "textformat")
                            .font(.caption.weight(.semibold))
                    }
                    .plyphGlassButton(prominent: false)
                    .controlSize(.small)
                }

                Spacer()
            }

            // Result body
            Group {
                if state.showChanges && state.hasDiff {
                    Text(DiffEngine.attributedDiff(
                        original: state.originalInputForDiff,
                        result: state.output,
                        fontSize: 16
                    ))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, minHeight: 140, alignment: .topLeading)
                    .padding(12)
                } else if state.renderMarkdownPreview {
                    Text(MarkdownParser.attributedString(from: state.output, fontSize: 16))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, minHeight: 140, alignment: .topLeading)
                        .padding(12)
                } else {
                    TextEditor(text: $state.output)
                        .focused($focusedField, equals: .output)
                        .frame(minHeight: 160)
                        .scrollContentBackground(.hidden)
                        .padding(10)
                }
            }
            .background(
                Color(uiColor: .secondarySystemGroupedBackground),
                in: RoundedRectangle(cornerRadius: 16, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Color(uiColor: .separator).opacity(0.45), lineWidth: 0.6)
            }

            // Quick refinement chips
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(quickRefinements, id: \.label) { chip in
                        Button(chip.label) {
                            focusedField = nil
                            state.refineOutput(instruction: chip.instruction)
                        }
                        .font(.caption.weight(.semibold))
                        .plyphGlassButton(prominent: false)
                        .controlSize(.small)
                        .disabled(state.isRunning)
                    }
                }
            }

            // Custom refine bar
            HStack(spacing: 8) {
                TextField("Refine this result…", text: $state.refineDraft)
                    .focused($focusedField, equals: .refine)
                    .font(.subheadline)
                    .submitLabel(.send)
                    .onSubmit {
                        focusedField = nil
                        state.refineOutput(instruction: state.refineDraft)
                    }

                let canRefine = !state.refineDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !state.isRunning
                Button {
                    focusedField = nil
                    state.refineOutput(instruction: state.refineDraft)
                } label: {
                    Image(systemName: "arrow.up")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.white)
                        .frame(width: 28, height: 28)
                        .background(Color.accentColor.opacity(canRefine ? 1 : 0.35), in: Circle())
                }
                .buttonStyle(.plain)
                .disabled(!canRefine)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .plyphGlassCapsule(interactive: false)

            // Action footer
            HStack(spacing: 8) {
                Button {
                    UIPasteboard.general.string = state.output
                } label: {
                    Label("Copy", systemImage: "doc.on.doc")
                }
                .plyphGlassButton(prominent: false)

                ShareLink(item: state.output) {
                    Label("Share", systemImage: "square.and.arrow.up")
                }
                .plyphGlassButton(prominent: false)

                Spacer()

                Button {
                    state.input = state.output
                    state.originalInputForDiff = state.output
                    state.output = ""
                    state.revisions = []
                    state.revisionIndex = 0
                    state.showChanges = false
                } label: {
                    Label("Use as Input", systemImage: "arrow.up.doc")
                }
                .plyphGlassButton(prominent: true)
            }
            .controlSize(.small)
        }
    }
}
