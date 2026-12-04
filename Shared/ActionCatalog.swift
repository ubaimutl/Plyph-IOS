import Foundation
#if canImport(UIKit)
import UIKit
#endif

enum CatalogCategory: String, Codable, CaseIterable, Identifiable, Sendable {
    case writing = "Writing"
    case communication = "Communication"
    case reading = "Reading"
    case development = "Development"
    case translation = "Translation"
    case productivity = "Productivity"

    var id: String { rawValue }

    var systemImage: String {
        switch self {
        case .writing: "pencil.line"
        case .communication: "bubble.left.and.bubble.right"
        case .reading: "book"
        case .development: "chevron.left.forwardslash.chevron.right"
        case .translation: "globe"
        case .productivity: "checklist"
        }
    }
}

struct CatalogAction: Codable, Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let description: String
    let category: CatalogCategory
    let icon: String
    let prompt: String
    let inputMode: InputMode
    let outputBehavior: ActionOutputBehavior
    let visibilityConditions: [ActionVisibilityCondition]
    let tags: [String]
    let featured: Bool

    var isValid: Bool {
        !id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func makeCustomAction(id: String = UUID().uuidString) -> CustomAction {
        CustomAction(
            id: id,
            name: name,
            prompt: prompt,
            icon: icon,
            inputMode: inputMode,
            plainTextOutput: true,
            usePersonalPreferences: true,
            outputBehavior: outputBehavior,
            visibilityConditions: visibilityConditions,
            sourceCatalogID: self.id
        )
    }
}

protocol ActionCatalogSource {
    func load() throws -> Data
}

struct BundledActionCatalogSource: ActionCatalogSource {
    private final class BundleToken {}

    func load() throws -> Data {
        let bundles = [Bundle.main, Bundle(for: BundleToken.self)]
        for bundle in bundles {
            if let url = bundle.url(forResource: "ActionCatalog", withExtension: "json") {
                return try Data(contentsOf: url)
            }
            if let url = bundle.url(forResource: "ActionCatalog", withExtension: "json", subdirectory: "Resources") {
                return try Data(contentsOf: url)
            }
        }
        throw CatalogLoadingError.resourceMissing
    }
}

enum CatalogLoadingError: Error, Equatable {
    case resourceMissing
    case invalidRoot
}

final class ActionCatalogStore: @unchecked Sendable {
    static let shared = ActionCatalogStore(source: BundledActionCatalogSource())

    let actions: [CatalogAction]
    let validationIssues: [String]

    init(source: ActionCatalogSource) {
        do {
            let loaded = try Self.decodeLossy(try source.load())
            actions = loaded.actions
            validationIssues = loaded.issues
        } catch {
            actions = []
            validationIssues = ["Could not load ActionCatalog.json: \(error)"]
        }
    }

    var featuredActions: [CatalogAction] {
        actions.filter(\.featured)
    }

    func filtered(category: CatalogCategory?, search: String) -> [CatalogAction] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return actions.filter { action in
            guard category == nil || action.category == category else { return false }
            guard !query.isEmpty else { return true }
            return action.name.localizedCaseInsensitiveContains(query)
                || action.description.localizedCaseInsensitiveContains(query)
                || action.tags.contains(where: { $0.localizedCaseInsensitiveContains(query) })
        }
    }

    func isInstalled(_ action: CatalogAction, in installedActions: [CustomAction]) -> Bool {
        installedActions.contains { $0.sourceCatalogID == action.id }
    }

    static func decodeLossy(_ data: Data) throws -> (actions: [CatalogAction], issues: [String]) {
        guard let rawEntries = try JSONSerialization.jsonObject(with: data) as? [Any] else {
            throw CatalogLoadingError.invalidRoot
        }

        let decoder = JSONDecoder()
        var actions: [CatalogAction] = []
        var issues: [String] = []
        var seenIDs = Set<String>()

        for (index, rawEntry) in rawEntries.enumerated() {
            do {
                let entryData = try JSONSerialization.data(withJSONObject: rawEntry)
                let action = try decoder.decode(CatalogAction.self, from: entryData)
                guard action.isValid else {
                    issues.append("Entry \(index + 1) has an empty ID, name, or prompt and was skipped.")
                    continue
                }
                guard seenIDs.insert(action.id).inserted else {
                    issues.append("Duplicate catalog ID '\(action.id)' was skipped.")
                    continue
                }
                actions.append(action)
            } catch {
                issues.append("Entry \(index + 1) is invalid and was skipped: \(error)")
            }
        }
        return (actions, issues)
    }
}

enum ActionSymbol {
    struct SymbolChoice: Identifiable, Hashable, Sendable {
        let name: String
        let label: String
        let keywords: String
        var id: String { name }
    }

    struct SymbolGroup: Identifiable, Sendable {
        let title: String
        let symbols: [SymbolChoice]
        var id: String { title }
    }

    static func isValidSymbol(_ name: String) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        #if canImport(UIKit)
        return UIImage(systemName: trimmed) != nil
        #else
        return true
        #endif
    }

    static let pickerGroups: [SymbolGroup] = [
        SymbolGroup(title: "Writing", symbols: [
            SymbolChoice(name: "sparkles", label: "Sparkles", keywords: "ai magic default polish"),
            SymbolChoice(name: "wand.and.stars", label: "Magic Wand", keywords: "correct fix enhance polish"),
            SymbolChoice(name: "pencil", label: "Pencil", keywords: "edit write draft"),
            SymbolChoice(name: "square.and.pencil", label: "Compose", keywords: "rewrite edit note"),
            SymbolChoice(name: "text.alignleft", label: "Clarity", keywords: "text paragraph align writing"),
            SymbolChoice(name: "textformat", label: "Title", keywords: "heading typography font format"),
            SymbolChoice(name: "textformat.size.smaller", label: "Simplify", keywords: "smaller simple plain text"),
            SymbolChoice(name: "text.quote", label: "Quote", keywords: "citation comment quote"),
            SymbolChoice(name: "scissors", label: "Trim", keywords: "cut shorten remove repetition"),
            SymbolChoice(name: "arrow.down.right.and.arrow.up.left", label: "Shorten", keywords: "condense compact brief"),
            SymbolChoice(name: "arrow.up.left.and.arrow.down.right", label: "Expand", keywords: "elaborate detail grow"),
            SymbolChoice(name: "slider.horizontal.3", label: "Adjust Tone", keywords: "tone style settings tune")
        ]),
        SymbolGroup(title: "Chat", symbols: [
            SymbolChoice(name: "bubble.left", label: "Chat", keywords: "casual message talk"),
            SymbolChoice(name: "text.bubble", label: "Reply", keywords: "short response message"),
            SymbolChoice(name: "questionmark.bubble", label: "Ask", keywords: "question help query"),
            SymbolChoice(name: "arrowshape.turn.up.left", label: "Respond", keywords: "reply email answer"),
            SymbolChoice(name: "envelope", label: "Email", keywords: "mail professional letter"),
            SymbolChoice(name: "paperplane", label: "Send", keywords: "outreach message share"),
            SymbolChoice(name: "face.smiling", label: "Friendly", keywords: "warm kind happy tone"),
            SymbolChoice(name: "briefcase", label: "Professional", keywords: "work business formal"),
            SymbolChoice(name: "hand.raised", label: "Decline", keywords: "polite stop no"),
            SymbolChoice(name: "heart", label: "Kind", keywords: "apology care thank appreciation"),
            SymbolChoice(name: "hands.clap", label: "Thank You", keywords: "gratitude praise applause"),
            SymbolChoice(name: "person.2", label: "Diplomatic", keywords: "people team collaborate")
        ]),
        SymbolGroup(title: "Reading", symbols: [
            SymbolChoice(name: "doc.plaintext", label: "Summary", keywords: "summarize document article"),
            SymbolChoice(name: "doc.richtext", label: "Document", keywords: "markdown format article"),
            SymbolChoice(name: "note.text", label: "Notes", keywords: "memo study outline"),
            SymbolChoice(name: "book", label: "Book", keywords: "read research learn"),
            SymbolChoice(name: "lightbulb", label: "Explain", keywords: "idea insight simplify"),
            SymbolChoice(name: "lightbulb.max", label: "Brainstorm", keywords: "ideas creative think"),
            SymbolChoice(name: "text.magnifyingglass", label: "Analyze", keywords: "detail inspect deep search"),
            SymbolChoice(name: "magnifyingglass", label: "Search", keywords: "find lookup research"),
            SymbolChoice(name: "questionmark.circle", label: "Questions", keywords: "faq clarify ask"),
            SymbolChoice(name: "eyeglasses", label: "Readability", keywords: "review read clear"),
            SymbolChoice(name: "bookmark", label: "Bookmark", keywords: "save highlight key"),
            SymbolChoice(name: "highlighter", label: "Highlight", keywords: "extract key points")
        ]),
        SymbolGroup(title: "Code", symbols: [
            SymbolChoice(name: "chevron.left.forwardslash.chevron.right", label: "Code", keywords: "program developer explain"),
            SymbolChoice(name: "terminal", label: "Terminal", keywords: "cli shell command bash"),
            SymbolChoice(name: "ladybug", label: "Bugs", keywords: "debug fix issue error"),
            SymbolChoice(name: "wrench.and.screwdriver", label: "Fix Tool", keywords: "repair refactor build"),
            SymbolChoice(name: "arrow.triangle.branch", label: "Refactor", keywords: "git branch restructure"),
            SymbolChoice(name: "exclamationmark.triangle", label: "Error", keywords: "warning troubleshoot debug"),
            SymbolChoice(name: "checkmark.seal", label: "Code Review", keywords: "verify audit approve"),
            SymbolChoice(name: "curlybraces", label: "JSON / Syntax", keywords: "regex format json code"),
            SymbolChoice(name: "cylinder", label: "Database / SQL", keywords: "sql query data table"),
            SymbolChoice(name: "cpu", label: "Architecture", keywords: "system performance hardware"),
            SymbolChoice(name: "gearshape", label: "Config", keywords: "settings automation script"),
            SymbolChoice(name: "asterisk", label: "Regex", keywords: "pattern wildcard match")
        ]),
        SymbolGroup(title: "Language", symbols: [
            SymbolChoice(name: "globe", label: "Translate", keywords: "world language international"),
            SymbolChoice(name: "character.book.closed", label: "Dictionary", keywords: "natural definition vocabulary"),
            SymbolChoice(name: "textformat.abc", label: "Literal", keywords: "spelling grammar abc"),
            SymbolChoice(name: "character.bubble", label: "Localize", keywords: "language phrase translate"),
            SymbolChoice(name: "speaker.wave.2", label: "Voice", keywords: "speak read tone audio"),
            SymbolChoice(name: "mic", label: "Transcript", keywords: "dictation speech notes")
        ]),
        SymbolGroup(title: "Tasks", symbols: [
            SymbolChoice(name: "checklist", label: "Checklist", keywords: "todo tasks facts extract"),
            SymbolChoice(name: "checkmark.circle", label: "Check", keywords: "grammar proofread done"),
            SymbolChoice(name: "checkmark.square", label: "Action Items", keywords: "tasks todos"),
            SymbolChoice(name: "list.bullet", label: "Bullets", keywords: "points list summary"),
            SymbolChoice(name: "list.number", label: "Steps", keywords: "numbered guide procedure"),
            SymbolChoice(name: "list.bullet.clipboard", label: "Plan", keywords: "todos clipboard report"),
            SymbolChoice(name: "folder", label: "Organize", keywords: "group sort categorize"),
            SymbolChoice(name: "calendar", label: "Schedule", keywords: "meeting agenda date"),
            SymbolChoice(name: "clock.arrow.circlepath", label: "Follow Up", keywords: "history reminder timeline"),
            SymbolChoice(name: "bolt", label: "Quick", keywords: "fast direct instant"),
            SymbolChoice(name: "arrow.right.circle", label: "Direct", keywords: "concise next action"),
            SymbolChoice(name: "star", label: "Favorite", keywords: "featured top priority"),
            SymbolChoice(name: "tag", label: "Tag", keywords: "label classify category"),
            SymbolChoice(name: "flame", label: "Focus", keywords: "hot urgent creative"),
            SymbolChoice(name: "tablecells", label: "Table", keywords: "spreadsheet grid data"),
            SymbolChoice(name: "chart.bar", label: "Metrics", keywords: "analytics report numbers")
        ])
    ]

    static var allPickerSymbols: [SymbolChoice] {
        pickerGroups.flatMap(\.symbols)
    }
}
