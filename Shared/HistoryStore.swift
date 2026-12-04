import Combine
import Foundation

struct HistoryEntry: Codable, Identifiable, Equatable, Sendable {
    struct Message: Codable, Identifiable, Equatable, Sendable {
        var id: UUID
        var role: String
        var content: String

        init(id: UUID = UUID(), role: String, content: String) {
            self.id = id
            self.role = role
            self.content = content
        }
    }

    var id: UUID
    var createdAt: Date
    var updatedAt: Date
    var actionTitle: String
    var actionIconName: String
    var providerBadge: String
    var sourceSurface: String?
    var userPrompt: String?
    var inputText: String?
    var outputText: String
    var revisions: [String]
    var discussion: [Message]
    var isPinned: Bool

    init(
        id: UUID = UUID(),
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        actionTitle: String,
        actionIconName: String,
        providerBadge: String,
        sourceSurface: String? = nil,
        userPrompt: String? = nil,
        inputText: String? = nil,
        outputText: String,
        revisions: [String] = [],
        discussion: [Message] = [],
        isPinned: Bool = false
    ) {
        let trimmedPrompt = userPrompt?.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedInput = inputText?.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedSource = sourceSurface?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.id = id
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.actionTitle = actionTitle
        self.actionIconName = actionIconName
        self.providerBadge = providerBadge
        self.sourceSurface = (trimmedSource?.isEmpty == false) ? trimmedSource : nil
        self.userPrompt = (trimmedPrompt?.isEmpty == false) ? trimmedPrompt : nil
        self.inputText = (trimmedInput?.isEmpty == false) ? trimmedInput : nil
        self.outputText = outputText
        self.revisions = revisions.isEmpty ? [outputText] : revisions
        self.discussion = discussion
        self.isPinned = isPinned
    }

    var isAskAction: Bool {
        actionTitle.caseInsensitiveCompare("Ask") == .orderedSame
            || actionTitle.caseInsensitiveCompare("Ask AI") == .orderedSame
    }

    var primaryPreviewText: String {
        Self.collapsedPreview(userPrompt ?? outputText, limit: 140)
    }

    var secondaryPreviewText: String? {
        if userPrompt != nil {
            let collapsed = Self.collapsedPreview(outputText, limit: 120)
            return collapsed.isEmpty ? nil : collapsed
        }
        if let inputText, !inputText.isEmpty {
            let collapsed = Self.collapsedPreview(inputText, limit: 120)
            return collapsed.isEmpty ? nil : collapsed
        }
        return nil
    }

    func matches(query: String) -> Bool {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return true }
        let needle = trimmed.lowercased()
        if actionTitle.lowercased().contains(needle) { return true }
        if providerBadge.lowercased().contains(needle) { return true }
        if let sourceSurface, sourceSurface.lowercased().contains(needle) { return true }
        if let userPrompt, userPrompt.lowercased().contains(needle) { return true }
        if let inputText, inputText.lowercased().contains(needle) { return true }
        if outputText.lowercased().contains(needle) { return true }
        if discussion.contains(where: { $0.content.lowercased().contains(needle) }) { return true }
        return false
    }

    private static func collapsedPreview(_ text: String, limit: Int) -> String {
        let collapsed = text
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
        guard collapsed.count > limit else { return collapsed }
        return String(collapsed.prefix(limit - 1)) + "…"
    }
}

@MainActor
final class HistoryStore: ObservableObject {
    static let shared = HistoryStore()
    static let supportedRetentionLimits: [Int] = [50, 100, 250, 500]

    @Published private(set) var entries: [HistoryEntry] = []

    let fileURL: URL

    nonisolated static var defaultFileURL: URL {
        if let groupURL = SharedStore.sharedContainerURL {
            return groupURL.appendingPathComponent("history.json", isDirectory: false)
        }
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base
            .appendingPathComponent("Plyph", isDirectory: true)
            .appendingPathComponent("history.json", isDirectory: false)
    }

    init(fileURL: URL? = nil) {
        let resolvedURL = fileURL ?? Self.defaultFileURL
        self.fileURL = resolvedURL
        self.entries = Self.load(from: resolvedURL)
    }

    func reload() {
        entries = Self.load(from: fileURL)
    }

    @discardableResult
    func record(
        actionTitle: String,
        actionIconName: String,
        providerBadge: String,
        sourceSurface: String? = nil,
        userPrompt: String? = nil,
        inputText: String? = nil,
        outputText: String,
        settings: AppSettings
    ) -> UUID? {
        guard settings.isHistoryEnabled else { return nil }
        entries = Self.load(from: fileURL)
        let normalizedOutput = outputText.replacingOccurrences(of: "\r\n", with: "\n")
        let entry = HistoryEntry(
            actionTitle: actionTitle,
            actionIconName: actionIconName,
            providerBadge: providerBadge,
            sourceSurface: sourceSurface,
            userPrompt: userPrompt,
            inputText: inputText?.replacingOccurrences(of: "\r\n", with: "\n"),
            outputText: normalizedOutput,
            revisions: [normalizedOutput]
        )
        entries.insert(entry, at: 0)
        pruneIfNeeded(limit: settings.resolvedHistoryRetentionLimit)
        persist()
        return entry.id
    }

    func update(
        id: UUID,
        outputText: String,
        revisions: [String],
        discussion: [HistoryEntry.Message],
        settings: AppSettings
    ) {
        guard settings.isHistoryEnabled else { return }
        entries = Self.load(from: fileURL)
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return }
        var entry = entries[index]
        let normalizedOutput = outputText.replacingOccurrences(of: "\r\n", with: "\n")
        entry.outputText = normalizedOutput
        entry.revisions = revisions.isEmpty ? [normalizedOutput] : revisions
        entry.discussion = discussion
        entry.updatedAt = Date()
        entries[index] = entry
        persist()
    }

    func togglePin(id: UUID) {
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return }
        entries[index].isPinned.toggle()
        persist()
    }

    func delete(id: UUID) {
        let before = entries.count
        entries.removeAll { $0.id == id }
        guard entries.count != before else { return }
        persist()
    }

    func clearUnpinned() {
        let before = entries.count
        entries.removeAll { !$0.isPinned }
        guard entries.count != before else { return }
        persist()
    }

    func clearAll() {
        entries.removeAll()
        try? FileManager.default.removeItem(at: fileURL)
    }

    func applyRetentionLimit(_ limit: Int) {
        let before = entries.count
        pruneIfNeeded(limit: limit)
        if entries.count != before {
            persist()
        }
    }

    private func pruneIfNeeded(limit: Int) {
        let clampedLimit = max(10, limit)
        var unpinnedSeen = 0
        entries = entries.filter { entry in
            if entry.isPinned { return true }
            unpinnedSeen += 1
            return unpinnedSeen <= clampedLimit
        }
    }

    private func persist() {
        let fm = FileManager.default
        if entries.isEmpty {
            try? fm.removeItem(at: fileURL)
            return
        }
        let directory = fileURL.deletingLastPathComponent()
        try? fm.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(entries) else { return }
        do {
            #if os(iOS)
            try data.write(to: fileURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            #else
            try data.write(to: fileURL, options: [.atomic])
            #endif
        } catch {
            // Keep in-memory entries if disk write fails.
        }
    }

    private static func load(from url: URL) -> [HistoryEntry] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let decoded = try? decoder.decode([HistoryEntry].self, from: data) else {
            return []
        }
        return decoded.sorted { $0.createdAt > $1.createdAt }
    }
}
