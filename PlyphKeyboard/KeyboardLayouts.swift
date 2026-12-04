import CoreGraphics
import Foundation

enum KeyboardReturnKeyKind: Equatable, Sendable {
    case defaultReturn
    case done
    case search
    case send
    case go
    case next
    case askSubmit

    var systemImage: String {
        switch self {
        case .defaultReturn: "return"
        case .done: "checkmark"
        case .search: "magnifyingglass"
        case .send, .askSubmit: "arrow.up"
        case .go: "arrow.right"
        case .next: "arrow.right.to.line"
        }
    }

    var isProminent: Bool {
        switch self {
        case .done, .search, .send, .go, .askSubmit:
            return true
        case .defaultReturn, .next:
            return false
        }
    }

    var accessibilityLabel: String {
        switch self {
        case .defaultReturn: "Return"
        case .done: "Done"
        case .search: "Search"
        case .send: "Send"
        case .go: "Go"
        case .next: "Next"
        case .askSubmit: "Submit"
        }
    }
}

enum KeyboardKeyAction: Equatable, Sendable {
    case insert(String)
    case shift
    case delete
    case letters
    case numbers
    case symbols
    case space
    case returnKey
    case switchLanguage
    case nextKeyboard
    case none
}

struct KeyboardKey: Identifiable, Equatable, Sendable {
    enum Style: Equatable, Sendable {
        case input
        case function
        case activeFunction
        case prominentFunction
        case space
        case spacer
    }

    enum ShapeKind: Equatable, Sendable {
        case roundedRect
        case capsule
    }

    let id: String
    let label: String
    let systemImage: String?
    let pressedSystemImage: String?
    let action: KeyboardKeyAction
    let width: CGFloat
    let style: Style
    let shape: ShapeKind
    let alternates: [String]

    init(
        _ id: String,
        label: String,
        systemImage: String? = nil,
        pressedSystemImage: String? = nil,
        action: KeyboardKeyAction,
        width: CGFloat = 1,
        style: Style = .input,
        shape: ShapeKind? = nil,
        alternates: [String] = []
    ) {
        self.id = id
        self.label = label
        self.systemImage = systemImage
        self.pressedSystemImage = pressedSystemImage
        self.action = action
        self.width = width
        self.style = style
        self.shape = shape ?? (style == .input ? .roundedRect : .capsule)
        self.alternates = alternates
    }
}

enum KeyboardAccents {
    private static let latinAlternates: [String: [String]] = [
        "a": ["a", "à", "á", "â", "ä", "æ", "ã", "å", "ā"],
        "c": ["c", "ç", "ć", "č"],
        "d": ["d", "ď", "ð"],
        "e": ["e", "è", "é", "ê", "ë", "ē", "ė", "ę"],
        "g": ["g", "ğ"],
        "i": ["i", "î", "ï", "í", "ī", "į", "ì", "ı"],
        "ı": ["ı", "i", "î", "í"],
        "l": ["l", "ł"],
        "n": ["n", "ñ", "ń"],
        "o": ["o", "ô", "ö", "ò", "ó", "œ", "ø", "ō", "õ"],
        "s": ["s", "ß", "ś", "š", "ş"],
        "u": ["u", "û", "ü", "ù", "ú", "ū"],
        "y": ["y", "ÿ"],
        "z": ["z", "ž", "ź", "ż"],
        "0": ["0", "°"],
        "-": ["-", "–", "—", "•"],
        "/": ["/", "\\"],
        "$": ["$", "€", "£", "¥", "¢", "₩", "₽"],
        "€": ["€", "$", "£", "¥", "¢"],
        "&": ["&", "§"],
        "\"": ["\"", "“", "”", "„", "«", "»"],
        "'": ["'", "‘", "’", "`"],
        ".": [".", "…"],
        "?": ["?", "¿"],
        "!": ["!", "¡"],
        "%": ["%", "‰"],
        "=": ["=", "≈", "≠"]
    ]

    private static let arabicAlternates: [String: [String]] = [
        "ا": ["ا", "أ", "إ", "آ", "ٱ"],
        "ه": ["ه", "ة"],
        "ت": ["ت", "ة"],
        "ي": ["ي", "ى", "ئ"],
        "و": ["و", "ؤ"],
        "لا": ["لا", "لأ", "لإ", "لآ"],
        "ك": ["ك", "گ"],
        "ب": ["ب", "پ"],
        "ج": ["ج", "چ"],
        "ف": ["ف", "ڤ"]
    ]

    private static let cyrillicAlternates: [String: [String]] = [
        "е": ["е", "ё"],
        "ь": ["ь", "ъ"]
    ]

    static func alternates(for key: String, language: KeyboardLanguage, uppercase: Bool) -> [String] {
        if language == .arabic {
            return arabicAlternates[key] ?? []
        }

        let lower = key.lowercased()
        let base: [String]
        if language == .russian {
            base = cyrillicAlternates[lower] ?? latinAlternates[lower] ?? []
        } else {
            base = latinAlternates[lower] ?? []
        }

        guard !base.isEmpty else { return [] }
        guard uppercase else { return base }

        return base.map { item in
            if language == .german, item == "ß" { return "ẞ" }
            if language == .turkish {
                if item == "i" { return "İ" }
                if item == "ı" { return "I" }
            }
            return item.uppercased()
        }
    }
}

enum KeyboardLayouts {
    static func rows(
        page: KeyboardState.Page,
        language: KeyboardLanguage,
        uppercase: Bool,
        capsLocked: Bool,
        needsGlobe: Bool,
        showLanguageKey: Bool,
        returnKeyKind: KeyboardReturnKeyKind = .defaultReturn
    ) -> [[KeyboardKey]] {
        switch page {
        case .letters:
            return letterRows(
                language: language,
                uppercase: uppercase,
                capsLocked: capsLocked,
                needsGlobe: needsGlobe,
                showLanguageKey: showLanguageKey,
                returnKeyKind: returnKeyKind
            )
        case .numbers:
            return numberRows(
                language: language,
                needsGlobe: needsGlobe,
                showLanguageKey: showLanguageKey,
                returnKeyKind: returnKeyKind
            )
        case .symbols:
            return symbolRows(
                language: language,
                needsGlobe: needsGlobe,
                showLanguageKey: showLanguageKey,
                returnKeyKind: returnKeyKind
            )
        }
    }

    private static func letterRows(
        language: KeyboardLanguage,
        uppercase: Bool,
        capsLocked: Bool,
        needsGlobe: Bool,
        showLanguageKey: Bool,
        returnKeyKind: KeyboardReturnKeyKind
    ) -> [[KeyboardKey]] {
        switch language {
        case .english, .italian, .dutch:
            return [
                inputRow(transformed(Array("qwertyuiop").map(String.init), language: language, uppercase: uppercase), language: language, uppercase: uppercase),
                [spacer("left-a", 0.5)]
                    + inputRow(transformed(Array("asdfghjkl").map(String.init), language: language, uppercase: uppercase), language: language, uppercase: uppercase)
                    + [spacer("right-l", 0.5)],
                [shiftKey(uppercase: uppercase, capsLocked: capsLocked)]
                    + inputRow(transformed(Array("zxcvbnm").map(String.init), language: language, uppercase: uppercase), language: language, uppercase: uppercase)
                    + [deleteKey],
                bottomRow(page: .letters, language: language, needsGlobe: needsGlobe, showLanguageKey: showLanguageKey, returnKeyKind: returnKeyKind)
            ]

        case .german:
            return [
                inputRow(transformed(Array("qwertzuiopü").map(String.init), language: language, uppercase: uppercase), language: language, uppercase: uppercase),
                inputRow(transformed(Array("asdfghjklöä").map(String.init), language: language, uppercase: uppercase), language: language, uppercase: uppercase),
                [shiftKey(uppercase: uppercase, capsLocked: capsLocked)]
                    + inputRow(transformed(Array("yxcvbnmß").map(String.init), language: language, uppercase: uppercase), language: language, uppercase: uppercase)
                    + [deleteKey],
                bottomRow(page: .letters, language: language, needsGlobe: needsGlobe, showLanguageKey: showLanguageKey, returnKeyKind: returnKeyKind)
            ]

        case .arabic:
            return [
                inputRow(["ض", "ص", "ث", "ق", "ف", "غ", "ع", "ه", "خ", "ح", "ج", "د"], language: language, uppercase: false),
                inputRow(["ش", "س", "ي", "ب", "ل", "ا", "ت", "ن", "م", "ك", "ط"], language: language, uppercase: false),
                inputRow(["ئ", "ء", "ؤ", "ر", "لا", "ى", "ة", "و", "ز", "ظ"], language: language, uppercase: false) + [deleteKey],
                bottomRow(page: .letters, language: language, needsGlobe: needsGlobe, showLanguageKey: showLanguageKey, returnKeyKind: returnKeyKind)
            ]

        case .french:
            return [
                inputRow(transformed(Array("azertyuiop").map(String.init), language: language, uppercase: uppercase), language: language, uppercase: uppercase),
                inputRow(transformed(Array("qsdfghjklm").map(String.init), language: language, uppercase: uppercase), language: language, uppercase: uppercase),
                [shiftKey(uppercase: uppercase, capsLocked: capsLocked)]
                    + inputRow(transformed(["w", "x", "c", "v", "b", "n", "ç", "é"], language: language, uppercase: uppercase), language: language, uppercase: uppercase)
                    + [deleteKey],
                bottomRow(page: .letters, language: language, needsGlobe: needsGlobe, showLanguageKey: showLanguageKey, returnKeyKind: returnKeyKind)
            ]

        case .spanish:
            return [
                inputRow(transformed(Array("qwertyuiop").map(String.init), language: language, uppercase: uppercase), language: language, uppercase: uppercase),
                inputRow(transformed(["a", "s", "d", "f", "g", "h", "j", "k", "l", "ñ"], language: language, uppercase: uppercase), language: language, uppercase: uppercase),
                [shiftKey(uppercase: uppercase, capsLocked: capsLocked)]
                    + inputRow(transformed(Array("zxcvbnm").map(String.init), language: language, uppercase: uppercase), language: language, uppercase: uppercase)
                    + [deleteKey],
                bottomRow(page: .letters, language: language, needsGlobe: needsGlobe, showLanguageKey: showLanguageKey, returnKeyKind: returnKeyKind)
            ]

        case .portuguese:
            return [
                inputRow(transformed(Array("qwertyuiop").map(String.init), language: language, uppercase: uppercase), language: language, uppercase: uppercase),
                inputRow(transformed(["a", "s", "d", "f", "g", "h", "j", "k", "l", "ç"], language: language, uppercase: uppercase), language: language, uppercase: uppercase),
                [shiftKey(uppercase: uppercase, capsLocked: capsLocked)]
                    + inputRow(transformed(Array("zxcvbnm").map(String.init), language: language, uppercase: uppercase), language: language, uppercase: uppercase)
                    + [deleteKey],
                bottomRow(page: .letters, language: language, needsGlobe: needsGlobe, showLanguageKey: showLanguageKey, returnKeyKind: returnKeyKind)
            ]

        case .turkish:
            return [
                inputRow(transformed(["q", "w", "e", "r", "t", "y", "u", "ı", "o", "p", "ğ", "ü"], language: language, uppercase: uppercase), language: language, uppercase: uppercase),
                inputRow(transformed(["a", "s", "d", "f", "g", "h", "j", "k", "l", "ş", "i"], language: language, uppercase: uppercase), language: language, uppercase: uppercase),
                [shiftKey(uppercase: uppercase, capsLocked: capsLocked)]
                    + inputRow(transformed(["z", "x", "c", "v", "b", "n", "m", "ö", "ç"], language: language, uppercase: uppercase), language: language, uppercase: uppercase)
                    + [deleteKey],
                bottomRow(page: .letters, language: language, needsGlobe: needsGlobe, showLanguageKey: showLanguageKey, returnKeyKind: returnKeyKind)
            ]

        case .russian:
            return [
                inputRow(transformed(Array("йцукенгшщзхъ").map(String.init), language: language, uppercase: uppercase), language: language, uppercase: uppercase),
                inputRow(transformed(Array("фывапролджэ").map(String.init), language: language, uppercase: uppercase), language: language, uppercase: uppercase),
                [shiftKey(uppercase: uppercase, capsLocked: capsLocked)]
                    + inputRow(transformed(Array("ячсмитьбю").map(String.init), language: language, uppercase: uppercase), language: language, uppercase: uppercase)
                    + [deleteKey],
                bottomRow(page: .letters, language: language, needsGlobe: needsGlobe, showLanguageKey: showLanguageKey, returnKeyKind: returnKeyKind)
            ]
        }
    }

    private static func numberRows(
        language: KeyboardLanguage,
        needsGlobe: Bool,
        showLanguageKey: Bool,
        returnKeyKind: KeyboardReturnKeyKind
    ) -> [[KeyboardKey]] {
        [
            inputRow(["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"], language: language, uppercase: false),
            inputRow(["-", "/", ":", ";", "(", ")", "€", "&", "@", "\""], language: language, uppercase: false),
            [
                KeyboardKey(
                    "symbols",
                    label: "#+=",
                    action: .symbols,
                    width: 1.5,
                    style: .function,
                    shape: .capsule
                ),
                spacer("number-left", 0.35)
            ] + inputRow(
                language == .arabic ? ["،", ".", "؟", "!", "'"] : [".", ",", "?", "!", "'"],
                width: 1.26,
                language: language,
                uppercase: false
            ) + [
                spacer("number-right", 0.35),
                deleteKey
            ],
            bottomRow(
                page: .numbers,
                language: language,
                needsGlobe: needsGlobe,
                showLanguageKey: showLanguageKey,
                returnKeyKind: returnKeyKind
            )
        ]
    }

    private static func symbolRows(
        language: KeyboardLanguage,
        needsGlobe: Bool,
        showLanguageKey: Bool,
        returnKeyKind: KeyboardReturnKeyKind
    ) -> [[KeyboardKey]] {
        [
            inputRow(["[", "]", "{", "}", "#", "%", "^", "*", "+", "="], language: language, uppercase: false),
            inputRow(["_", "\\", "|", "~", "<", ">", "$", "£", "¥", "•"], language: language, uppercase: false),
            [
                KeyboardKey(
                    "numbers",
                    label: "123",
                    action: .numbers,
                    width: 1.5,
                    style: .function,
                    shape: .capsule
                ),
                spacer("symbol-left", 0.35)
            ] + inputRow(
                language == .arabic ? ["،", ".", "؟", "!", "'"] : [".", ",", "?", "!", "'"],
                width: 1.26,
                language: language,
                uppercase: false
            ) + [
                spacer("symbol-right", 0.35),
                deleteKey
            ],
            bottomRow(
                page: .symbols,
                language: language,
                needsGlobe: needsGlobe,
                showLanguageKey: showLanguageKey,
                returnKeyKind: returnKeyKind
            )
        ]
    }

    private static func bottomRow(
        page: KeyboardState.Page,
        language: KeyboardLanguage,
        needsGlobe: Bool,
        showLanguageKey: Bool,
        returnKeyKind: KeyboardReturnKeyKind
    ) -> [KeyboardKey] {
        var row: [KeyboardKey] = [
            KeyboardKey(
                "page-toggle",
                label: page == .letters ? "123" : language.lettersLabel,
                action: page == .letters ? .numbers : .letters,
                width: 1.55,
                style: .function,
                shape: .capsule
            )
        ]

        if showLanguageKey {
            row.append(
                KeyboardKey(
                    "language",
                    label: language.shortCode,
                    action: .switchLanguage,
                    width: 1.15,
                    style: .function,
                    shape: .capsule
                )
            )
        }

        if needsGlobe {
            row.append(
                KeyboardKey(
                    "globe",
                    label: "Next keyboard",
                    systemImage: "globe",
                    action: .nextKeyboard,
                    width: 1.05,
                    style: .function,
                    shape: .capsule
                )
            )
        }

        let spaceWidth: CGFloat
        switch (showLanguageKey, needsGlobe) {
        case (true, true): spaceWidth = 4.25
        case (true, false): spaceWidth = 5.30
        case (false, true): spaceWidth = 5.40
        case (false, false): spaceWidth = 6.45
        }

        row.append(
            KeyboardKey(
                "space",
                label: language.spaceLabel,
                action: .space,
                width: spaceWidth,
                style: .space,
                shape: .capsule
            )
        )

        row.append(
            KeyboardKey(
                "return",
                label: returnKeyKind.accessibilityLabel,
                systemImage: returnKeyKind.systemImage,
                action: .returnKey,
                width: 2.0,
                style: returnKeyKind.isProminent ? .prominentFunction : .function,
                shape: .capsule
            )
        )

        return row
    }

    private static func shiftKey(
        uppercase: Bool,
        capsLocked: Bool
    ) -> KeyboardKey {
        KeyboardKey(
            "shift",
            label: capsLocked ? "Caps Lock" : "Shift",
            systemImage: capsLocked ? "capslock.fill" : (uppercase ? "shift.fill" : "shift"),
            action: .shift,
            width: 1.48,
            style: uppercase ? .activeFunction : .function,
            shape: .capsule
        )
    }

    private static var deleteKey: KeyboardKey {
        KeyboardKey(
            "delete",
            label: "Delete",
            systemImage: "delete.left",
            pressedSystemImage: "delete.left.fill",
            action: .delete,
            width: 1.48,
            style: .function,
            shape: .capsule
        )
    }

    private static func transformed(
        _ values: [String],
        language: KeyboardLanguage,
        uppercase: Bool
    ) -> [String] {
        guard uppercase else { return values }

        return values.map { value in
            if language == .german, value == "ß" {
                return "ẞ"
            }

            if language == .turkish {
                if value == "i" { return "İ" }
                if value == "ı" { return "I" }
            }

            return value.uppercased()
        }
    }

    private static func inputRow(
        _ values: [String],
        width: CGFloat = 1,
        language: KeyboardLanguage,
        uppercase: Bool
    ) -> [KeyboardKey] {
        values.enumerated().map { index, value in
            KeyboardKey(
                "\(index)-\(value)",
                label: value,
                action: .insert(value),
                width: width,
                style: .input,
                shape: .roundedRect,
                alternates: KeyboardAccents.alternates(
                    for: value,
                    language: language,
                    uppercase: uppercase
                )
            )
        }
    }

    private static func spacer(_ id: String, _ width: CGFloat) -> KeyboardKey {
        KeyboardKey(
            id,
            label: "",
            action: .none,
            width: width,
            style: .spacer,
            shape: .roundedRect
        )
    }
}
