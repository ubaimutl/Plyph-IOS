import SafariServices
import SwiftUI
import UIKit

/// Preserves native iOS 26 Liquid Glass switches while supporting clean SwiftUI styling.
struct AutomaticTokenLimitField: View {
    let title: String
    @Binding var value: Int
    var presets: [Int] = [0, 500, 1_000, 2_000, 4_000, 8_000, 16_000]

    @State private var customText = ""
    @State private var isCustomMode = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                Spacer()
                Menu {
                    ForEach(presets, id: \.self) { preset in
                        Button {
                            isCustomMode = false
                            value = preset
                        } label: {
                            HStack {
                                Text(CustomAction.formatTokenLimit(preset))
                                if !isCustomMode && value == preset {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                    Divider()
                    Button("Custom…") {
                        customText = value > 0 ? String(value) : ""
                        isCustomMode = true
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(isCustomMode ? "Custom" : CustomAction.formatTokenLimit(value))
                            .foregroundStyle(.secondary)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                }
            }

            if isCustomMode {
                TextField("Token count (empty for Auto)", text: $customText)
                    .keyboardType(.numberPad)
                    .textFieldStyle(.roundedBorder)
                    .onChange(of: customText) { _, newValue in
                        let digits = newValue.filter(\.isNumber)
                        if digits.isEmpty {
                            value = 0
                        } else if let parsed = Int(digits) {
                            value = parsed
                        }
                    }
            }
        }
        .onAppear {
            if value > 0 && !presets.contains(value) {
                isCustomMode = true
                customText = String(value)
            }
        }
    }
}

struct ActionIconPickerSheet: View {
    @Binding var selectedIcon: String
    let defaultIconName: String

    @Environment(\.dismiss) private var dismiss
    @State private var searchText = ""
    @State private var selectedGroup: String?

    private let columns = [GridItem(.adaptive(minimum: 52, maximum: 64), spacing: 10)]

    private var trimmedSearch: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var customTypedSymbol: String? {
        guard !trimmedSearch.isEmpty, ActionSymbol.isValidSymbol(trimmedSearch) else { return nil }
        let alreadyListed = filteredSymbols.contains { $0.name == trimmedSearch }
        return alreadyListed ? nil : trimmedSearch
    }

    private var filteredSymbols: [ActionSymbol.SymbolChoice] {
        let source: [ActionSymbol.SymbolChoice]
        if let selectedGroup,
           let group = ActionSymbol.pickerGroups.first(where: { $0.title == selectedGroup })
        {
            source = group.symbols
        } else {
            source = ActionSymbol.allPickerSymbols
        }
        guard !trimmedSearch.isEmpty else { return source }
        let query = trimmedSearch.lowercased()
        return source.filter { choice in
            choice.name.lowercased().contains(query)
                || choice.label.lowercased().contains(query)
                || choice.keywords.lowercased().contains(query)
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            categoryChip(title: "All", active: selectedGroup == nil) {
                                selectedGroup = nil
                            }
                            ForEach(ActionSymbol.pickerGroups) { group in
                                categoryChip(title: group.title, active: selectedGroup == group.title) {
                                    selectedGroup = group.title
                                }
                            }
                        }
                        .padding(.horizontal)
                    }

                    if let customSymbol = customTypedSymbol {
                        Button {
                            selectedIcon = customSymbol
                            dismiss()
                        } label: {
                            HStack(spacing: 10) {
                                PlyphIconBadge(systemName: customSymbol, size: 32)
                                Text("Use SF Symbol “\(customSymbol)”")
                                    .font(.subheadline.weight(.medium))
                                Spacer()
                            }
                            .padding(12)
                            .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .padding(.horizontal)
                        }
                        .buttonStyle(.plain)
                    }

                    if filteredSymbols.isEmpty && customTypedSymbol == nil {
                        ContentUnavailableView(
                            "No matching icons",
                            systemImage: "sparkle.magnifyingglass",
                            description: Text("Try a keyword like “code” or type an exact SF Symbol name.")
                        )
                        .padding(.top, 24)
                    } else {
                        LazyVGrid(columns: columns, spacing: 10) {
                            ForEach(filteredSymbols) { choice in
                                let isSelected = (selectedIcon.isEmpty ? defaultIconName : selectedIcon) == choice.name
                                Button {
                                    selectedIcon = choice.name
                                    dismiss()
                                } label: {
                                    VStack(spacing: 4) {
                                        Image(systemName: choice.name)
                                            .font(.system(size: 20, weight: .medium))
                                            .foregroundStyle(isSelected ? Color.white : Color.primary)
                                            .frame(width: 48, height: 44)
                                            .background(
                                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                    .fill(isSelected ? Color.accentColor : Color(uiColor: .secondarySystemFill))
                                            )
                                        Text(choice.label)
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal)
                    }
                }
                .padding(.vertical, 8)
            }
            .searchable(text: $searchText, prompt: "Search or type SF Symbol name")
            .navigationTitle("Choose Icon")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Default") {
                        selectedIcon = ""
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func categoryChip(title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(active ? .semibold : .medium))
                .foregroundStyle(active ? Color.white : Color.primary)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(
                    Capsule(style: .continuous)
                        .fill(active ? Color.accentColor : Color(uiColor: .secondarySystemFill))
                )
        }
        .buttonStyle(.plain)
    }
}

struct VisibilityConditionsEditorView: View {
    @Binding var conditions: [ActionVisibilityCondition]

    @State private var minLengthText = ""
    @State private var maxLengthText = ""

    private var hasSingleWord: Bool { conditions.contains(.singleWord) }
    private var hasURL: Bool { conditions.contains(.url) }
    private var hasEmail: Bool { conditions.contains(.emailAddress) }
    private var hasCode: Bool { conditions.contains(.looksLikeCode) }

    var body: some View {
        Group {
            Toggle("Single word only", isOn: conditionToggle(.singleWord))
            Toggle("URLs only", isOn: conditionToggle(.url))
            Toggle("Email addresses only", isOn: conditionToggle(.emailAddress))
            Toggle("Code snippets only", isOn: conditionToggle(.looksLikeCode))

            LabeledContent("Min characters") {
                TextField("Any", text: $minLengthText)
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.trailing)
                    .frame(width: 90)
                    .onChange(of: minLengthText) { _, newValue in
                        updateMinLength(newValue)
                    }
            }

            LabeledContent("Max characters") {
                TextField("Any", text: $maxLengthText)
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.trailing)
                    .frame(width: 90)
                    .onChange(of: maxLengthText) { _, newValue in
                        updateMaxLength(newValue)
                    }
            }
        }
        .onAppear {
            for condition in conditions {
                switch condition {
                case .minimumLength(let val) where val > 0:
                    minLengthText = String(val)
                case .maximumLength(let val) where val > 0:
                    maxLengthText = String(val)
                default:
                    break
                }
            }
        }
    }

    private func conditionToggle(_ target: ActionVisibilityCondition) -> Binding<Bool> {
        Binding(
            get: { conditions.contains(target) },
            set: { enabled in
                conditions.removeAll { $0 == target }
                if enabled {
                    conditions.append(target)
                }
            }
        )
    }

    private func updateMinLength(_ raw: String) {
        conditions.removeAll {
            if case .minimumLength = $0 { return true }
            return false
        }
        let digits = raw.filter(\.isNumber)
        if let val = Int(digits), val > 0 {
            conditions.append(.minimumLength(val))
        }
    }

    private func updateMaxLength(_ raw: String) {
        conditions.removeAll {
            if case .maximumLength = $0 { return true }
            return false
        }
        let digits = raw.filter(\.isNumber)
        if let val = Int(digits), val > 0 {
            conditions.append(.maximumLength(val))
        }
    }
}

struct SafariAuthView: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> SFSafariViewController {
        let config = SFSafariViewController.Configuration()
        config.entersReaderIfAvailable = false
        let vc = SFSafariViewController(url: url, configuration: config)
        vc.dismissButtonStyle = .close
        return vc
    }

    func updateUIViewController(_ uiViewController: SFSafariViewController, context: Context) {}
}
