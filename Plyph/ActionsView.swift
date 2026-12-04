import SwiftUI
import UIKit

struct ActionsView: View {
    @EnvironmentObject private var state: AppState

    enum Segment: String, CaseIterable, Identifiable {
        case myActions = "My Actions"
        case library = "Action Library"
        var id: String { rawValue }
    }

    @State private var segment: Segment = .myActions
    @State private var editedAction: CustomAction?
    @State private var isAdding = false
    @State private var catalogSearch = ""
    @State private var catalogCategory: CatalogCategory?

    private let catalog = ActionCatalogStore.shared

    var body: some View {
        Group {
            if segment == .myActions {
                myActionsList
            } else {
                libraryList
            }
        }
        .navigationTitle("Actions")
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker("View", selection: $segment) {
                    ForEach(Segment.allCases) { item in
                        Text(item.rawValue).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 240)
            }

            if segment == .myActions {
                ToolbarItem(placement: .topBarLeading) {
                    EditButton()
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Add action", systemImage: "plus") {
                        isAdding = true
                    }
                }
            }
        }
        .sheet(isPresented: $isAdding) {
            ActionEditorSheet(action: nil)
                .environmentObject(state)
        }
        .sheet(item: $editedAction) { action in
            ActionEditorSheet(action: action)
                .environmentObject(state)
        }
    }

    // MARK: - My Actions

    private var myActionsList: some View {
        List {
            Section {
                NavigationLink {
                    QuickActionsOrderView()
                } label: {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Keyboard Quick Actions Order")
                                .font(.subheadline.weight(.medium))
                            Text("Choose which actions appear first in the keyboard bar")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    } icon: {
                        PlyphIconBadge(systemName: "line.3.horizontal", size: 28)
                    }
                }
            }

            Section {
                if state.actions.isEmpty {
                    ContentUnavailableView(
                        "No custom actions",
                        systemImage: "wand.and.stars",
                        description: Text("Create your own action or add ready-made ones from the Action Library.")
                    )
                } else {
                    ForEach(state.actions) { action in
                        Button {
                            editedAction = action
                        } label: {
                            HStack(spacing: 12) {
                                PlyphIconBadge(
                                    systemName: action.resolvedIconName,
                                    color: action.enabled ? .accentColor : .secondary,
                                    size: 32
                                )

                                VStack(alignment: .leading, spacing: 3) {
                                    Text(action.name)
                                        .font(.headline)
                                        .foregroundStyle(.primary)

                                    Text(actionSummary(action))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)

                                    if !action.prompt.isEmpty {
                                        Text(action.prompt)
                                            .lineLimit(2)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }

                                Spacer(minLength: 6)

                                Toggle("Enabled", isOn: Binding(
                                    get: { action.enabled },
                                    set: { state.setAction(action, enabled: $0) }
                                ))
                                .labelsHidden()
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    .onDelete(perform: state.deleteActions)
                    .onMove(perform: state.moveActions)
                }
            } header: {
                Text("Custom Actions")
            } footer: {
                Text("Enabled custom actions appear in both the Plyph editor and keyboard alongside Correct, Rewrite, and Run prompt.")
            }
        }
    }

    private func actionSummary(_ action: CustomAction) -> String {
        var parts: [String] = []
        parts.append(action.inputMode == .prompt ? "Prompt" : "Transform")
        if action.usesClipboard { parts.append("Clipboard") }
        if action.resolvedOutputBehavior != .preview {
            parts.append(action.resolvedOutputBehavior.title)
        }
        if !action.providerID.isEmpty {
            parts.append(ProviderDirectory.displayName(
                for: action.providerID,
                customProviders: state.settings.savedCustomProviders
            ))
        }
        if !action.resolvedVisibilityConditions.isEmpty {
            parts.append("\(action.resolvedVisibilityConditions.count) rule\(action.resolvedVisibilityConditions.count == 1 ? "" : "s")")
        }
        return parts.joined(separator: " · ")
    }

    // MARK: - Action Library

    private var displayedCatalogActions: [CatalogAction] {
        catalog.filtered(category: catalogCategory, search: catalogSearch)
    }

    private var showsFeaturedSection: Bool {
        catalogCategory == nil
            && catalogSearch.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !catalog.featuredActions.isEmpty
    }

    private var libraryList: some View {
        List {
            Section {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        categoryChip(title: "All", systemImage: "square.grid.2x2", active: catalogCategory == nil) {
                            catalogCategory = nil
                        }
                        ForEach(CatalogCategory.allCases) { category in
                            categoryChip(
                                title: category.rawValue,
                                systemImage: category.systemImage,
                                active: catalogCategory == category
                            ) {
                                catalogCategory = category
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
                .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                .listRowBackground(Color.clear)
            }

            if catalog.actions.isEmpty {
                ContentUnavailableView(
                    "Action Library Unavailable",
                    systemImage: "books.vertical",
                    description: Text("The bundled action catalog could not be loaded.")
                )
            } else if displayedCatalogActions.isEmpty {
                ContentUnavailableView.search(text: catalogSearch)
            } else {
                if showsFeaturedSection {
                    Section("Featured") {
                        ForEach(catalog.featuredActions) { item in
                            catalogRow(item)
                        }
                    }
                }

                Section(catalogCategory?.rawValue ?? "All Actions") {
                    ForEach(displayedCatalogActions) { item in
                        catalogRow(item)
                    }
                }
            }
        }
        .searchable(text: $catalogSearch, prompt: "Search Action Library")
    }

    private func categoryChip(
        title: String,
        systemImage: String,
        active: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.caption.weight(active ? .semibold : .medium))
                .foregroundStyle(active ? Color.white : Color.primary)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(
                    Capsule(style: .continuous)
                        .fill(active ? Color.accentColor : Color(uiColor: .secondarySystemFill))
                )
        }
        .buttonStyle(.plain)
    }

    private func catalogRow(_ item: CatalogAction) -> some View {
        let installed = catalog.isInstalled(item, in: state.actions)
        return HStack(alignment: .center, spacing: 12) {
            PlyphIconBadge(systemName: item.icon, size: 32)

            VStack(alignment: .leading, spacing: 3) {
                Text(item.name)
                    .font(.headline)
                Text(item.description)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            Spacer(minLength: 8)

            if installed {
                Label("Added", systemImage: "checkmark")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color(uiColor: .secondarySystemFill), in: Capsule(style: .continuous))
            } else {
                Button("Add") {
                    state.installCatalogAction(item)
                }
                .font(.caption.weight(.semibold))
                .plyphGlassButton(prominent: true)
                .controlSize(.small)
            }
        }
        .padding(.vertical, 2)
    }
}

// MARK: - Quick Actions Order Editor

struct QuickActionsOrderView: View {
    @EnvironmentObject private var state: AppState
    @State private var orderedKeys: [String] = []

    private struct ActionItem: Identifiable {
        let id: String
        let title: String
        let icon: String
    }

    private var allItems: [String: ActionItem] {
        var map: [String: ActionItem] = [:]
        for builtIn in BuiltInAction.allCases {
            map[builtIn.actionKey] = ActionItem(
                id: builtIn.actionKey,
                title: builtIn.rawValue,
                icon: builtIn.systemImage
            )
        }
        for action in state.actions where action.enabled {
            map[action.actionKey] = ActionItem(
                id: action.actionKey,
                title: action.name,
                icon: action.resolvedIconName
            )
        }
        return map
    }

    var body: some View {
        List {
            Section {
                ForEach(orderedKeys, id: \.self) { key in
                    if let item = allItems[key] {
                        HStack(spacing: 12) {
                            PlyphIconBadge(systemName: item.icon, size: 28)
                            Text(item.title)
                                .font(.body)
                        }
                    }
                }
                .onMove { offsets, destination in
                    orderedKeys.move(fromOffsets: offsets, toOffset: destination)
                    state.updateSettings { $0.pinnedQuickActionIDs = orderedKeys }
                }
            } footer: {
                Text("Drag to reorder how actions appear in the Plyph keyboard bar. Ask always remains pinned at the start.")
            }
        }
        .environment(\.editMode, .constant(.active))
        .navigationTitle("Quick Actions Order")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Reset") {
                    state.updateSettings { $0.pinnedQuickActionIDs = nil }
                    loadOrder()
                }
            }
        }
        .onAppear(perform: loadOrder)
    }

    private func loadOrder() {
        let defaultKeys = BuiltInAction.allCases.map(\.actionKey)
            + state.actions.filter(\.enabled).map(\.actionKey)
        if let saved = state.settings.pinnedQuickActionIDs, !saved.isEmpty {
            let valid = Set(defaultKeys)
            var result = saved.filter { valid.contains($0) }
            for key in defaultKeys where !result.contains(key) {
                result.append(key)
            }
            orderedKeys = result
        } else {
            orderedKeys = defaultKeys
        }
    }
}

// MARK: - Action Editor Sheet

struct ActionEditorSheet: View {
    let action: CustomAction?

    @EnvironmentObject private var state: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var icon = ""
    @State private var inputMode: InputMode = .transform
    @State private var prompt = ""
    @State private var readsClipboard = false
    @State private var plainTextOutput = true
    @State private var usePersonalPreferences = true
    @State private var outputBehavior: ActionOutputBehavior = .preview
    @State private var visibilityConditions: [ActionVisibilityCondition] = []
    @State private var providerID = ""
    @State private var model = ""
    @State private var inputLimit = 0
    @State private var outputLimit = 0
    @State private var enabled = true
    @State private var showIconPicker = false
    @State private var showDeleteConfirm = false

    private var previewIconName: String {
        let trimmed = CustomAction.sanitizeIcon(icon)
        if !trimmed.isEmpty, ActionSymbol.isValidSymbol(trimmed) {
            return trimmed
        }
        if let action {
            var copy = action
            copy.icon = ""
            return copy.resolvedIconName
        }
        return "sparkles"
    }

    private var isValid: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && (inputMode == .prompt || !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Basics") {
                    TextField("Name", text: $name, prompt: Text("e.g. Make concise"))

                    Button {
                        showIconPicker = true
                    } label: {
                        HStack {
                            Text("Icon")
                                .foregroundStyle(.primary)
                            Spacer()
                            PlyphIconBadge(systemName: previewIconName, size: 28)
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        }
                    }

                    Picker("Input mode", selection: $inputMode) {
                        Text("Transform selected text").tag(InputMode.transform)
                        Text("Use text as prompt").tag(InputMode.prompt)
                    }

                    Toggle("Include personal context", isOn: $usePersonalPreferences)
                    Toggle("Read text from clipboard", isOn: $readsClipboard)
                    Toggle("Show in action bar", isOn: $enabled)
                }

                Section {
                    TextEditor(text: $prompt)
                        .frame(minHeight: 120)
                } header: {
                    Text(inputMode == .prompt ? "System guidance (optional)" : "Prompt")
                } footer: {
                    Text("You can reference ${selection}, ${language}, ${tone}, and ${style}.")
                }

                Section {
                    Picker("Output behavior", selection: $outputBehavior) {
                        ForEach(ActionOutputBehavior.allCases) { behavior in
                            Text(behavior.title).tag(behavior)
                        }
                    }
                    Toggle("Remove Markdown formatting", isOn: $plainTextOutput)
                } header: {
                    Text("Output")
                } footer: {
                    Text("Choose whether the keyboard previews results, replaces immediately, copies to clipboard, or inserts before/after the selection.")
                }

                Section {
                    VisibilityConditionsEditorView(conditions: $visibilityConditions)
                } header: {
                    Text("Visibility Rules")
                } footer: {
                    Text("Leave all off to show this action for any text. Enabled rules filter when this action appears for selected text.")
                }

                Section {
                    Picker("Provider", selection: $providerID) {
                        Text("Use active provider").tag("")
                        ForEach(state.settings.allProviderChoices) { choice in
                            Text(choice.name).tag(choice.id)
                        }
                    }

                    TextField("Model (optional)", text: $model)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                    AutomaticTokenLimitField(title: "Input token limit", value: $inputLimit)
                    AutomaticTokenLimitField(title: "Output token limit", value: $outputLimit)
                } header: {
                    Text("Model & Token Overrides")
                }

                if action != nil {
                    Section {
                        Button("Delete Action", role: .destructive) {
                            showDeleteConfirm = true
                        }
                    }
                }
            }
            .navigationTitle(action == nil ? "New Action" : "Edit Action")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        save()
                        dismiss()
                    }
                    .disabled(!isValid)
                }
            }
            .sheet(isPresented: $showIconPicker) {
                ActionIconPickerSheet(
                    selectedIcon: $icon,
                    defaultIconName: previewIconName
                )
            }
            .confirmationDialog(
                "Delete this action?",
                isPresented: $showDeleteConfirm,
                titleVisibility: .visible
            ) {
                Button("Delete", role: .destructive) {
                    if let action {
                        state.deleteAction(id: action.id)
                    }
                    dismiss()
                }
            }
            .onAppear(perform: load)
        }
    }

    private func load() {
        guard let action else { return }
        name = action.name
        icon = action.icon
        inputMode = action.inputMode
        prompt = action.prompt
        readsClipboard = action.usesClipboard
        plainTextOutput = action.usesPlainTextOutput
        usePersonalPreferences = action.usesPersonalPreferences
        outputBehavior = action.resolvedOutputBehavior
        visibilityConditions = action.resolvedVisibilityConditions
        providerID = action.providerID
        model = action.model
        inputLimit = action.inputLimit
        outputLimit = action.outputLimit
        enabled = action.enabled
    }

    private func save() {
        var next = action ?? CustomAction()
        next.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        next.icon = CustomAction.sanitizeIcon(icon)
        next.inputMode = inputMode
        next.prompt = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        next.readsClipboard = readsClipboard
        next.plainTextOutput = plainTextOutput
        next.usePersonalPreferences = usePersonalPreferences
        next.outputBehavior = outputBehavior
        next.visibilityConditions = visibilityConditions.filter { $0 != .always }
        next.providerID = providerID
        next.model = model.trimmingCharacters(in: .whitespacesAndNewlines)
        next.inputLimit = max(0, inputLimit)
        next.outputLimit = max(0, outputLimit)
        next.enabled = enabled
        state.saveAction(next)
    }
}
