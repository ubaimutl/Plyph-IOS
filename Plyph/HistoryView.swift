import SwiftUI
import UIKit

struct HistoryView: View {
    @EnvironmentObject private var state: AppState
    @EnvironmentObject private var history: HistoryStore

    enum Filter: String, CaseIterable, Identifiable {
        case all = "All"
        case pinned = "Pinned"
        case ask = "Ask"
        case transforms = "Transforms"
        var id: String { rawValue }
    }

    private struct SectionGroup: Identifiable {
        let id: String
        let title: String
        let entries: [HistoryEntry]
    }

    @State private var filter: Filter = .all
    @State private var searchText = ""
    @State private var confirmClearUnpinned = false
    @State private var confirmClearAll = false

    private var filteredEntries: [HistoryEntry] {
        history.entries.filter { entry in
            switch filter {
            case .all: break
            case .pinned: guard entry.isPinned else { return false }
            case .ask: guard entry.isAskAction else { return false }
            case .transforms: guard !entry.isAskAction else { return false }
            }
            return entry.matches(query: searchText)
        }
    }

    private var groupedSections: [SectionGroup] {
        let items = filteredEntries
        guard !items.isEmpty else { return [] }

        let calendar = Calendar.current
        let now = Date()
        let sevenDaysAgo = calendar.date(byAdding: .day, value: -7, to: calendar.startOfDay(for: now)) ?? now

        var pinned: [HistoryEntry] = []
        var today: [HistoryEntry] = []
        var yesterday: [HistoryEntry] = []
        var thisWeek: [HistoryEntry] = []
        var earlier: [HistoryEntry] = []

        for entry in items {
            if entry.isPinned && filter != .pinned {
                pinned.append(entry)
            } else if calendar.isDateInToday(entry.createdAt) {
                today.append(entry)
            } else if calendar.isDateInYesterday(entry.createdAt) {
                yesterday.append(entry)
            } else if entry.createdAt >= sevenDaysAgo {
                thisWeek.append(entry)
            } else {
                earlier.append(entry)
            }
        }

        var groups: [SectionGroup] = []
        if !pinned.isEmpty { groups.append(SectionGroup(id: "pinned", title: "Pinned", entries: pinned)) }
        if !today.isEmpty { groups.append(SectionGroup(id: "today", title: "Today", entries: today)) }
        if !yesterday.isEmpty { groups.append(SectionGroup(id: "yesterday", title: "Yesterday", entries: yesterday)) }
        if !thisWeek.isEmpty { groups.append(SectionGroup(id: "week", title: "Last 7 Days", entries: thisWeek)) }
        if !earlier.isEmpty { groups.append(SectionGroup(id: "earlier", title: "Earlier", entries: earlier)) }
        return groups
    }

    var body: some View {
        Group {
            if !state.settings.isHistoryEnabled && history.entries.isEmpty {
                optInView
            } else if history.entries.isEmpty {
                ContentUnavailableView(
                    "No History Yet",
                    systemImage: "clock.arrow.circlepath",
                    description: Text("Results generated in the Editor or Plyph Keyboard will appear here.")
                )
            } else {
                historyList
            }
        }
        .navigationTitle("History")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Toggle(
                        "Save Local History",
                        isOn: Binding(
                            get: { state.settings.isHistoryEnabled },
                            set: { value in state.updateSettings { $0.isHistoryEnabled = value } }
                        )
                    )

                    Menu("Keep Unpinned Items") {
                        ForEach(HistoryStore.supportedRetentionLimits, id: \.self) { limit in
                            Button {
                                state.updateSettings { $0.resolvedHistoryRetentionLimit = limit }
                                history.applyRetentionLimit(limit)
                            } label: {
                                HStack {
                                    Text("\(limit) items")
                                    if state.settings.resolvedHistoryRetentionLimit == limit {
                                        Image(systemName: "checkmark")
                                    }
                                }
                            }
                        }
                    }

                    if !history.entries.isEmpty {
                        Divider()
                        if history.entries.contains(where: { !$0.isPinned }) {
                            Button("Clear Unpinned", role: .destructive) {
                                confirmClearUnpinned = true
                            }
                        }
                        Button("Clear All History", role: .destructive) {
                            confirmClearAll = true
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .confirmationDialog(
            "Clear unpinned history?",
            isPresented: $confirmClearUnpinned,
            titleVisibility: .visible
        ) {
            Button("Clear Unpinned", role: .destructive) {
                history.clearUnpinned()
            }
        } message: {
            Text("Pinned items will be kept. All other saved entries will be removed.")
        }
        .confirmationDialog(
            "Clear all history?",
            isPresented: $confirmClearAll,
            titleVisibility: .visible
        ) {
            Button("Clear All History", role: .destructive) {
                history.clearAll()
            }
        } message: {
            Text("This permanently deletes all saved prompts, results, and pinned entries from this device.")
        }
    }

    private var optInView: some View {
        ContentUnavailableView {
            Label("Local History is Off", systemImage: "clock.arrow.circlepath")
        } description: {
            Text("Plyph does not save your prompts or results unless you turn on local history. Entries stay private on this device.")
        } actions: {
            Button("Enable Local History") {
                state.updateSettings { $0.isHistoryEnabled = true }
            }
            .plyphGlassButton(prominent: true)
        }
    }

    private var historyList: some View {
        List {
            if !state.settings.isHistoryEnabled {
                Section {
                    HStack {
                        Label("History saving is paused", systemImage: "pause.circle.fill")
                            .font(.subheadline)
                            .foregroundStyle(.orange)
                        Spacer()
                        Button("Resume") {
                            state.updateSettings { $0.isHistoryEnabled = true }
                        }
                        .font(.caption.weight(.semibold))
                    }
                }
            }

            Section {
                Picker("Filter", selection: $filter) {
                    ForEach(Filter.allCases) { item in
                        Text(item.rawValue).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                .listRowBackground(Color.clear)
            }

            if groupedSections.isEmpty {
                ContentUnavailableView.search(text: searchText)
            } else {
                ForEach(groupedSections) { group in
                    Section(group.title) {
                        ForEach(group.entries) { entry in
                            NavigationLink {
                                HistoryDetailView(entryID: entry.id)
                            } label: {
                                historyRow(entry)
                            }
                            .swipeActions(edge: .leading, allowsFullSwipe: true) {
                                Button {
                                    history.togglePin(id: entry.id)
                                } label: {
                                    Label(
                                        entry.isPinned ? "Unpin" : "Pin",
                                        systemImage: entry.isPinned ? "pin.slash" : "pin"
                                    )
                                }
                                .tint(.orange)
                            }
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) {
                                    history.delete(id: entry.id)
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }

                                Button {
                                    UIPasteboard.general.string = entry.outputText
                                } label: {
                                    Label("Copy", systemImage: "doc.on.doc")
                                }
                                .tint(.blue)
                            }
                        }
                    }
                }
            }
        }
        .searchable(text: $searchText, prompt: "Search history")
    }

    private func historyRow(_ entry: HistoryEntry) -> some View {
        HStack(alignment: .top, spacing: 12) {
            PlyphIconBadge(systemName: entry.actionIconName, size: 32)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(entry.actionTitle)
                        .font(.headline)
                        .lineLimit(1)

                    if entry.isPinned {
                        Image(systemName: "pin.fill")
                            .font(.caption2)
                            .foregroundStyle(.orange)
                    }

                    Spacer()

                    Text(entry.createdAt, style: .time)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                Text(entry.primaryPreviewText)
                    .font(.subheadline)
                    .foregroundStyle(.primary)
                    .lineLimit(2)

                HStack(spacing: 6) {
                    Text(entry.providerBadge)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)

                    if let source = entry.sourceSurface {
                        Text("· \(source)")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                }
            }
        }
        .padding(.vertical, 2)
    }
}

struct HistoryDetailView: View {
    let entryID: UUID

    @EnvironmentObject private var state: AppState
    @EnvironmentObject private var history: HistoryStore
    @Environment(\.dismiss) private var dismiss

    enum ViewMode: String, CaseIterable, Identifiable {
        case result = "Result"
        case diff = "Changes"
        case input = "Original"
        var id: String { rawValue }
    }

    @State private var mode: ViewMode = .result
    @State private var revisionIndex = 0

    private var entry: HistoryEntry? {
        history.entries.first { $0.id == entryID }
    }

    var body: some View {
        Group {
            if let entry {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        header(entry)

                        if let prompt = entry.userPrompt {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Prompt")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                Text(prompt)
                                    .font(.subheadline)
                                    .textSelection(.enabled)
                                    .padding(12)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(
                                        Color(uiColor: .secondarySystemGroupedBackground),
                                        in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    )
                            }
                        }

                        if entry.inputText != nil {
                            Picker("Inspect", selection: $mode) {
                                ForEach(ViewMode.allCases) { item in
                                    Text(item.rawValue).tag(item)
                                }
                            }
                            .pickerStyle(.segmented)
                        }

                        if entry.revisions.count > 1 && mode != .input {
                            HStack {
                                Text("Revision \(min(revisionIndex + 1, entry.revisions.count)) of \(entry.revisions.count)")
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Button {
                                    revisionIndex = max(0, revisionIndex - 1)
                                } label: {
                                    Image(systemName: "chevron.left")
                                }
                                .disabled(revisionIndex <= 0)

                                Button {
                                    revisionIndex = min(entry.revisions.count - 1, revisionIndex + 1)
                                } label: {
                                    Image(systemName: "chevron.right")
                                }
                                .disabled(revisionIndex >= entry.revisions.count - 1)
                            }
                        }

                        contentCard(entry)

                        if !entry.discussion.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("Follow-up Discussion")
                                    .font(.headline)
                                ForEach(entry.discussion) { turn in
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(turn.role == "user" ? "You" : "Plyph")
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(.secondary)
                                        Text(turn.content)
                                            .font(.subheadline)
                                            .textSelection(.enabled)
                                    }
                                    .padding(10)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(
                                        Color(uiColor: .secondarySystemGroupedBackground),
                                        in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    )
                                }
                            }
                        }

                        HStack(spacing: 10) {
                            Button {
                                UIPasteboard.general.string = selectedRevision(in: entry)
                            } label: {
                                Label("Copy", systemImage: "doc.on.doc")
                            }
                            .plyphGlassButton(prominent: false)

                            ShareLink(item: selectedRevision(in: entry)) {
                                Label("Share", systemImage: "square.and.arrow.up")
                            }
                            .plyphGlassButton(prominent: false)

                            Spacer()

                            Button {
                                state.openHistoryEntryInEditor(entry)
                            } label: {
                                Label("Open in Editor", systemImage: "square.and.pencil")
                            }
                            .plyphGlassButton(prominent: true)
                        }
                        .controlSize(.small)
                    }
                    .padding()
                }
                .navigationTitle(entry.actionTitle)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            history.togglePin(id: entry.id)
                        } label: {
                            Image(systemName: entry.isPinned ? "pin.fill" : "pin")
                        }
                    }
                }
                .onAppear {
                    revisionIndex = max(0, entry.revisions.count - 1)
                }
            } else {
                ContentUnavailableView("Entry Removed", systemImage: "trash")
                    .onAppear { dismiss() }
            }
        }
    }

    private func selectedRevision(in entry: HistoryEntry) -> String {
        guard !entry.revisions.isEmpty else { return entry.outputText }
        let idx = min(max(0, revisionIndex), entry.revisions.count - 1)
        return entry.revisions[idx]
    }

    private func header(_ entry: HistoryEntry) -> some View {
        HStack(spacing: 12) {
            PlyphIconBadge(systemName: entry.actionIconName, size: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.providerBadge)
                    .font(.subheadline.weight(.medium))
                HStack(spacing: 6) {
                    Text(entry.createdAt.formatted(date: .abbreviated, time: .shortened))
                    if let source = entry.sourceSurface {
                        Text("· \(source)")
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Spacer()
        }
    }

    @ViewBuilder
    private func contentCard(_ entry: HistoryEntry) -> some View {
        let rev = selectedRevision(in: entry)
        Group {
            switch mode {
            case .result:
                if MarkdownParser.containsMarkdownFormatting(rev) {
                    Text(MarkdownParser.attributedString(from: rev, fontSize: 16))
                } else {
                    Text(rev)
                        .font(.body)
                }
            case .diff:
                if let input = entry.inputText {
                    Text(DiffEngine.attributedDiff(original: input, result: rev, fontSize: 16))
                } else {
                    Text(rev).font(.body)
                }
            case .input:
                Text(entry.inputText ?? "")
                    .font(.body)
            }
        }
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(
            Color(uiColor: .secondarySystemGroupedBackground),
            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
        )
    }
}
