import SwiftUI
import UIKit

struct SettingsView: View {
    @EnvironmentObject private var state: AppState
    @EnvironmentObject private var history: HistoryStore

    @State private var showAPIKey = false
    @State private var showModels = false
    @State private var modelSearch = ""
    @State private var editingCustomProvider: CustomProviderProfile?
    @State private var presetDraft: CustomProviderProfile.Preset?
    @State private var showCustomProviderSheet = false

    private var activeProviderID: String {
        state.settings.resolvedActiveProviderID
    }

    private var activeBuiltInProvider: Provider? {
        Provider(rawValue: activeProviderID)
    }

    private var activeCustomProfile: CustomProviderProfile? {
        state.settings.customProvider(for: activeProviderID)
    }

    var body: some View {
        Form {
            keyboardSection
            providerSection
            personalizationSection
            promptsSection
            runPromptOverridesSection
            appearanceAndHistorySection
            privacySection
        }
        .navigationTitle("Settings")
        .sheet(isPresented: $showModels) {
            modelPickerSheet
        }
        .sheet(isPresented: $showCustomProviderSheet, onDismiss: {
            editingCustomProvider = nil
            presetDraft = nil
        }) {
            CustomProviderEditorSheet(
                existing: editingCustomProvider,
                preset: presetDraft
            )
            .environmentObject(state)
        }
    }

    // MARK: - Keyboard & Haptics

    private var keyboardSection: some View {
        Section {
            Button {
                guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
                UIApplication.shared.open(url)
            } label: {
                Label("Open iOS Settings", systemImage: "gear")
            }

            Toggle("Review before replacing", isOn: settingsBinding(\.reviewBeforeKeyboardReplacement))

            Toggle("Conversational follow-ups", isOn: settingsBinding(\.isConversationalReviewEnabled))
                .disabled(!state.settings.reviewBeforeKeyboardReplacement)

            Toggle("Show changes (diff) by default", isOn: settingsBinding(\.showsChangesByDefault))
                .disabled(!state.settings.reviewBeforeKeyboardReplacement)

            Toggle("Keyboard haptics", isOn: settingsBinding(\.isKeyboardHapticsEnabled))

            if state.settings.isKeyboardHapticsEnabled {
                Picker("Haptic strength", selection: settingsBinding(\.resolvedKeyboardHapticStrength)) {
                    ForEach(KeyboardHapticStrength.allCases) { strength in
                        Text(strength.title).tag(strength)
                    }
                }
                .pickerStyle(.segmented)
            }

            Toggle("Key click sounds", isOn: settingsBinding(\.isKeyboardSoundEnabled))

            Toggle("Double-space period", isOn: settingsBinding(\.isDoubleSpacePeriodEnabled))

            NavigationLink {
                KeyboardLanguagesView()
            } label: {
                HStack {
                    Text("Keyboard languages")
                    Spacer()
                    Text(keyboardLanguageSummary)
                        .foregroundStyle(.secondary)
                }
            }

            NavigationLink {
                QuickActionsOrderView()
            } label: {
                Text("Quick actions order")
            }
        } header: {
            Text("Keyboard & Haptics")
        } footer: {
            Text("In iOS Settings, go to General › Keyboard › Keyboards › Add New Keyboard, choose Plyph, then enable Allow Full Access for AI requests, shared settings, and Taptic Engine haptics.")
        }
    }

    // MARK: - AI Provider

    private var providerSection: some View {
        Section {
            Picker("Provider", selection: Binding(
                get: { activeProviderID },
                set: { state.selectProvider(id: $0) }
            )) {
                ForEach(state.settings.allProviderChoices) { choice in
                    Text(choice.name).tag(choice.id)
                }
            }

            if let custom = activeCustomProfile {
                VStack(alignment: .leading, spacing: 4) {
                    Text(custom.url)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Button("Edit Connection") {
                        presetDraft = nil
                        editingCustomProvider = custom
                        showCustomProviderSheet = true
                    }
                    .font(.subheadline)
                }
            } else if let builtIn = activeBuiltInProvider {
                builtInProviderControls(builtIn)
            }

            TextField("Model ID", text: Binding(
                get: { state.settings.model(forProviderID: activeProviderID) },
                set: { state.setModel($0) }
            ))
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()

            HStack {
                Button {
                    state.refreshModels()
                } label: {
                    Label("Refresh models", systemImage: "arrow.clockwise")
                }
                .disabled(state.isLoadingModels)

                if state.isLoadingModels {
                    ProgressView()
                        .padding(.leading, 4)
                }

                Spacer()

                if !state.availableModels.isEmpty {
                    Button("Choose (\(state.availableModels.count))") {
                        showModels = true
                    }
                }
            }

            NavigationLink {
                CustomProvidersListView()
            } label: {
                HStack {
                    Text("Custom OpenAI-Compatible Providers")
                    Spacer()
                    Text("\(state.settings.savedCustomProviders.count)")
                        .foregroundStyle(.secondary)
                }
            }
        } header: {
            Text("AI Provider")
        } footer: {
            if let note = activeBuiltInProvider?.freeUsageNote {
                Text(note)
            }
        }
    }

    @ViewBuilder
    private func builtInProviderControls(_ provider: Provider) -> some View {
        switch provider {
        case .chatgpt:
            chatGptSection

        case .ollama:
            TextField("Ollama address", text: settingsBinding(\.ollamaURL))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)

        default:
            if provider == .customOpenAI {
                TextField("Base URL", text: settingsBinding(\.configuredCustomOpenAIBaseURL))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
            }

            if provider == .cloudflare {
                TextField("Account ID", text: settingsBinding(\.configuredCloudflareAccountID))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }

            HStack {
                if showAPIKey {
                    TextField(provider.credentialLabel, text: $state.APIKeyDraft)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } else {
                    SecureField(provider.credentialLabel, text: $state.APIKeyDraft)
                }
                Button(showAPIKey ? "Hide" : "Show") {
                    showAPIKey.toggle()
                }
            }

            Button(provider == .cloudflare ? "Save API token" : "Save API key") {
                state.saveAPIKey()
            }

            if !state.APIKeyStatus.isEmpty {
                Text(state.APIKeyStatus)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if provider == .cloudflare {
                Toggle("Enable Qwen reasoning", isOn: settingsBinding(\.isCloudflareReasoningEnabled))
            }
        }
    }

    @ViewBuilder
    private var chatGptSection: some View {
        if !state.chatGptAccounts.isEmpty {
            Picker("Connected account", selection: settingsBinding(\.configuredChatGptAccountID)) {
                ForEach(state.chatGptAccounts) { account in
                    Text(account.label).tag(account.id)
                }
            }

            if let selected = state.chatGptAccounts.first(where: { $0.id == state.settings.configuredChatGptAccountID }) {
                HStack(spacing: 6) {
                    Image(systemName: selected.connected && selected.authorized
                        ? "checkmark.circle.fill"
                        : "exclamationmark.triangle.fill")
                        .foregroundStyle(selected.connected && selected.authorized ? .green : .orange)
                    Text(selected.connected && selected.authorized
                        ? "Connected and authorized for plan usage"
                        : "Reconnect and approve plan usage to send requests")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }

        Button {
            let selected = state.chatGptAccounts.first(where: { $0.id == state.settings.configuredChatGptAccountID })
            state.signInChatGpt(reconnectingID: selected?.connected == false ? selected?.id : nil)
        } label: {
            HStack {
                Label(
                    state.chatGptAccounts.isEmpty ? "Continue with ChatGPT" : "Add / Reconnect Account",
                    systemImage: "person.crop.circle.badge.checkmark"
                )
                if state.isAuthenticatingChatGpt {
                    Spacer()
                    ProgressView()
                }
            }
        }
        .disabled(state.isAuthenticatingChatGpt)

        if !state.settings.configuredChatGptAccountID.isEmpty {
            Button("Sign Out", role: .destructive) {
                state.signOutChatGpt(accountID: state.settings.configuredChatGptAccountID)
            }
            .disabled(state.isAuthenticatingChatGpt)
        }

        Picker("Thinking effort", selection: settingsBinding(\.configuredChatGptThinkingEffort)) {
            Text("Auto").tag("auto")
            Text("Low").tag("low")
            Text("Medium").tag("medium")
            Text("High").tag("high")
        }

        if !state.chatGptStatusMessage.isEmpty {
            Text(state.chatGptStatusMessage)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - Personalization

    private var personalizationSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 6) {
                Text("About you & preferences")
                    .font(.subheadline.weight(.medium))
                TextEditor(text: settingsBinding(\.configuredPersonalPreferences))
                    .frame(minHeight: 80)
            }

            Toggle("Use in Ask", isOn: settingsBinding(\.isAskUsingPersonalPreferences))
            Toggle("Use in Correct", isOn: settingsBinding(\.isCorrectUsingPersonalPreferences))
            Toggle("Use in Rewrite", isOn: settingsBinding(\.isRewriteUsingPersonalPreferences))
            Toggle("Use in Run prompt", isOn: settingsBinding(\.isPromptUsingPersonalPreferences))
            Toggle("Prefer plain text output", isOn: settingsBinding(\.prefersPlainText))
        } header: {
            Text("Personalization")
        } footer: {
            Text("Optional background context (role, dialect, writing style) included only when relevant.")
        }
    }

    // MARK: - Prompts & Variables

    private var promptsSection: some View {
        Section {
            LabeledContent("Language") {
                TextField("English", text: settingsBinding(\.language))
                    .multilineTextAlignment(.trailing)
            }
            LabeledContent("Tone") {
                TextField("professional", text: settingsBinding(\.tone))
                    .multilineTextAlignment(.trailing)
            }
            LabeledContent("Style") {
                TextField("clear and concise", text: settingsBinding(\.style))
                    .multilineTextAlignment(.trailing)
            }

            PromptField(title: "Correct", text: settingsBinding(\.promptCorrect))
            PromptField(title: "Rewrite", text: settingsBinding(\.promptRewrite))
            PromptField(title: "Run prompt", text: settingsBinding(\.promptRun))

            Button("Reset Built-in Prompts") {
                state.resetBuiltInPrompts()
            }
        } header: {
            Text("Prompts & Variables")
        } footer: {
            Text("Use ${selection}, ${language}, ${tone}, and ${style} in built-in or custom prompts.")
        }
    }

    // MARK: - Run Prompt Overrides

    private var runPromptOverridesSection: some View {
        Section {
            Picker("Provider", selection: settingsBinding(\.runProviderID)) {
                Text("Use active provider").tag("")
                ForEach(state.settings.allProviderChoices) { choice in
                    Text(choice.name).tag(choice.id)
                }
            }

            TextField("Model (optional)", text: settingsBinding(\.runModel))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()

            AutomaticTokenLimitField(title: "Input token limit", value: settingsBinding(\.runInputLimit))
            AutomaticTokenLimitField(title: "Output token limit", value: settingsBinding(\.runOutputLimit))
        } header: {
            Text("Run Prompt & Ask Overrides")
        } footer: {
            Text("Auto uses the provider's default token handling.")
        }
    }

    // MARK: - Appearance & History

    private var appearanceAndHistorySection: some View {
        Section("Appearance & History") {
            Picker("App theme", selection: settingsBinding(\.resolvedAppTheme)) {
                ForEach(AppTheme.allCases) { theme in
                    Text(theme.title).tag(theme)
                }
            }
            .pickerStyle(.segmented)

            Toggle("Save local history", isOn: settingsBinding(\.isHistoryEnabled))

            if state.settings.isHistoryEnabled {
                Picker("Keep unpinned items", selection: Binding(
                    get: { state.settings.resolvedHistoryRetentionLimit },
                    set: { limit in
                        state.updateSettings { $0.resolvedHistoryRetentionLimit = limit }
                        history.applyRetentionLimit(limit)
                    }
                )) {
                    ForEach(HistoryStore.supportedRetentionLimits, id: \.self) { limit in
                        Text("\(limit) items").tag(limit)
                    }
                }
            }
        }
    }

    // MARK: - Privacy

    private var privacySection: some View {
        Section("Privacy") {
            Text("Plyph has no account, analytics, telemetry, or background clipboard monitoring. Text is sent only when you invoke an action, directly to your configured provider. Credentials stay in the iOS Keychain.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - Model Picker Sheet

    private var modelPickerSheet: some View {
        NavigationStack {
            List(filteredModels) { option in
                Button {
                    state.setModel(option.id)
                    showModels = false
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(option.name)
                                .foregroundStyle(.primary)
                            if option.name != option.id {
                                Text(option.id)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        if state.settings.model(forProviderID: activeProviderID) == option.id {
                            Image(systemName: "checkmark")
                                .foregroundStyle(Color.accentColor)
                        }
                    }
                }
            }
            .navigationTitle("Choose Model")
            .searchable(text: $modelSearch)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { showModels = false }
                }
            }
        }
    }

    private var keyboardLanguageSummary: String {
        state.settings.enabledKeyboardLanguages
            .map(\.shortCode)
            .joined(separator: ", ")
    }

    private var filteredModels: [ModelOption] {
        guard !modelSearch.isEmpty else { return state.availableModels }
        return state.availableModels.filter {
            $0.id.localizedCaseInsensitiveContains(modelSearch)
                || $0.name.localizedCaseInsensitiveContains(modelSearch)
        }
    }

    private func settingsBinding<Value>(_ keyPath: WritableKeyPath<AppSettings, Value>) -> Binding<Value> {
        Binding(
            get: { state.settings[keyPath: keyPath] },
            set: { value in state.updateSettings { $0[keyPath: keyPath] = value } }
        )
    }
}

// MARK: - Custom OpenAI-Compatible Providers List & Editor

struct CustomProvidersListView: View {
    @EnvironmentObject private var state: AppState
    @State private var editingProfile: CustomProviderProfile?
    @State private var presetDraft: CustomProviderProfile.Preset?
    @State private var showEditor = false
    @State private var deleteError = ""

    var body: some View {
        List {
            if state.settings.savedCustomProviders.isEmpty {
                Section {
                    ContentUnavailableView(
                        "No Custom Providers",
                        systemImage: "server.rack",
                        description: Text("Add LM Studio, Mistral, DeepSeek, Together AI, xAI, or any OpenAI-compatible API.")
                    )
                }
            } else {
                Section("Saved Endpoints") {
                    ForEach(state.settings.savedCustomProviders) { profile in
                        Button {
                            presetDraft = nil
                            editingProfile = profile
                            showEditor = true
                        } label: {
                            HStack(spacing: 12) {
                                PlyphIconBadge(systemName: "server.rack", size: 30)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(profile.name)
                                        .font(.headline)
                                        .foregroundStyle(.primary)
                                    Text("\(profile.url) · \(profile.model.isEmpty ? "No default model" : profile.model)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                        }
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
                                do {
                                    deleteError = ""
                                    try state.removeCustomProvider(id: profile.id)
                                } catch {
                                    deleteError = error.localizedDescription
                                }
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                    }
                }
            }

            if !deleteError.isEmpty {
                Section {
                    Text(deleteError)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }

            Section("Quick Presets") {
                ForEach(CustomProviderProfile.presets) { preset in
                    Button {
                        editingProfile = nil
                        presetDraft = preset
                        showEditor = true
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(preset.name)
                                    .foregroundStyle(.primary)
                                Text(preset.url)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "plus.circle")
                                .foregroundStyle(Color.accentColor)
                        }
                    }
                }
            }
        }
        .navigationTitle("Custom Providers")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Add", systemImage: "plus") {
                    editingProfile = nil
                    presetDraft = nil
                    showEditor = true
                }
            }
        }
        .sheet(isPresented: $showEditor, onDismiss: {
            editingProfile = nil
            presetDraft = nil
        }) {
            CustomProviderEditorSheet(existing: editingProfile, preset: presetDraft)
                .environmentObject(state)
        }
    }
}

struct CustomProviderEditorSheet: View {
    let existing: CustomProviderProfile?
    let preset: CustomProviderProfile.Preset?

    @EnvironmentObject private var state: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var url = ""
    @State private var model = ""
    @State private var apiKey = ""
    @State private var customHeadersJSON = ""
    @State private var temperatureText = ""
    @State private var reasoningEffort = ""
    @State private var extraParametersJSON = ""
    @State private var validationError = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("Connection") {
                    TextField("Name", text: $name, prompt: Text("e.g. DeepSeek"))
                    TextField("Base URL", text: $url, prompt: Text("https://api.example.com/v1"))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                    TextField("Default Model", text: $model, prompt: Text("e.g. deepseek-chat"))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField("API key (optional)", text: $apiKey)
                }

                Section {
                    TextField("Temperature (0–2, optional)", text: $temperatureText)
                        .keyboardType(.decimalPad)

                    Picker("Reasoning effort", selection: $reasoningEffort) {
                        Text("Default").tag("")
                        ForEach(ProviderAdvancedOptions.supportedReasoningEfforts.filter { !$0.isEmpty }, id: \.self) { effort in
                            Text(effort.capitalized).tag(effort)
                        }
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text("Custom headers JSON (optional)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        TextEditor(text: $customHeadersJSON)
                            .font(.system(.caption, design: .monospaced))
                            .frame(minHeight: 68)
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text("Extra request parameters JSON (optional)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        TextEditor(text: $extraParametersJSON)
                            .font(.system(.caption, design: .monospaced))
                            .frame(minHeight: 68)
                    }
                } header: {
                    Text("Advanced Options")
                } footer: {
                    Text("Custom headers are stored securely in the iOS Keychain.")
                }

                if !validationError.isEmpty {
                    Section {
                        Text(validationError)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle(existing == nil ? "Add Provider" : "Edit Provider")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                }
            }
            .onAppear(perform: load)
        }
    }

    private func load() {
        if let existing {
            name = existing.name
            url = existing.url
            model = existing.model
            apiKey = KeychainStore.value(forAccount: existing.id)
            if existing.hasCustomHeaders {
                customHeadersJSON = KeychainStore.value(
                    forAccount: CustomProviderProfile.customHeadersKeychainAccount(for: existing.id)
                )
            }
            if let temp = existing.advanced?.temperature {
                temperatureText = String(temp)
            }
            reasoningEffort = existing.advanced?.reasoningEffort ?? ""
            extraParametersJSON = existing.advanced?.extraParametersJSON ?? ""
        } else if let preset {
            name = preset.name
            url = preset.url
            model = preset.defaultModel
        }
    }

    private func save() {
        validationError = ""
        let trimmedTemp = temperatureText.trimmingCharacters(in: .whitespacesAndNewlines)
        var parsedTemp: Double?
        if !trimmedTemp.isEmpty {
            guard let val = Double(trimmedTemp.replacingOccurrences(of: ",", with: ".")) else {
                validationError = "Temperature must be a valid number from 0 to 2."
                return
            }
            parsedTemp = val
        }

        let advanced = ProviderAdvancedOptions(
            temperature: parsedTemp,
            reasoningEffort: reasoningEffort.isEmpty ? nil : reasoningEffort,
            extraParametersJSON: extraParametersJSON.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? nil
                : extraParametersJSON
        )

        let profile = CustomProviderProfile(
            id: existing?.id ?? "custom:\(UUID().uuidString)",
            name: name,
            url: url,
            model: model,
            advanced: advanced.isEmpty ? nil : advanced,
            hasCustomHeaders: !customHeadersJSON.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        )

        do {
            try state.saveCustomProvider(
                profile,
                apiKey: apiKey,
                customHeadersJSON: customHeadersJSON
            )
            dismiss()
        } catch {
            validationError = error.localizedDescription
        }
    }
}

// MARK: - Keyboard Languages Picker (with reorder!)

private struct KeyboardLanguagesView: View {
    @EnvironmentObject private var state: AppState

    var body: some View {
        List {
            if state.settings.enabledKeyboardLanguages.count > 1 {
                Section {
                    ForEach(state.settings.enabledKeyboardLanguages) { language in
                        HStack {
                            Text(language.displayName)
                            Spacer()
                            Text(language.shortCode)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .onMove { offsets, destination in
                        var enabled = state.settings.enabledKeyboardLanguages
                        enabled.move(fromOffsets: offsets, toOffset: destination)
                        state.updateSettings { $0.keyboardLanguageIDs = enabled.map(\.rawValue) }
                    }
                } header: {
                    Text("Cycle Order")
                }
            }

            Section {
                ForEach(KeyboardLanguage.allCases) { language in
                    Button {
                        toggle(language)
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(language.displayName)
                                    .foregroundStyle(.primary)
                                Text(language.shortCode)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if isEnabled(language) {
                                Image(systemName: "checkmark")
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(Color.accentColor)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            } header: {
                Text("Available Layouts")
            } footer: {
                Text("English is enabled by default. The language switch key appears when two or more layouts are enabled.")
            }
        }
        .navigationTitle("Keyboard Languages")
        .toolbar {
            if state.settings.enabledKeyboardLanguages.count > 1 {
                EditButton()
            }
        }
    }

    private func isEnabled(_ language: KeyboardLanguage) -> Bool {
        state.settings.enabledKeyboardLanguages.contains(language)
    }

    private func toggle(_ language: KeyboardLanguage) {
        var enabled = state.settings.enabledKeyboardLanguages
        if let index = enabled.firstIndex(of: language) {
            guard enabled.count > 1 else { return }
            enabled.remove(at: index)
        } else {
            enabled.append(language)
        }
        state.updateSettings {
            $0.keyboardLanguageIDs = enabled.map(\.rawValue)
        }
    }
}

private struct PromptField: View {
    let title: String
    @Binding var text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.subheadline.weight(.semibold))
            TextEditor(text: $text)
                .frame(minHeight: 84)
        }
    }
}
