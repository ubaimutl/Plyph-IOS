import SwiftUI
import UIKit

struct KeyboardTypingView: View {
    @ObservedObject var state: KeyboardState
    let metrics: KeyboardLayoutMetrics
    let onCursorMove: (Int) -> Void
    let onDeleteWord: () -> Void
    let onKey: (KeyboardKeyAction) -> Void

    var body: some View {
        let rows = KeyboardLayouts.rows(
            page: state.page,
            language: state.language,
            uppercase: state.usesUppercaseLetters,
            capsLocked: state.shiftState == .capsLocked,
            needsGlobe: state.needsInputModeSwitchKey,
            showLanguageKey: state.enabledLanguages.count > 1,
            returnKeyKind: state.effectiveReturnKeyKind
        )

        VStack(spacing: metrics.rowSpacing) {
            ForEach(Array(rows.enumerated()), id: \.offset) { rowIndex, row in
                KeyboardRowView(
                    keys: row,
                    metrics: metrics,
                    cursorTrackingEnabled: !state.aiComposerMode,
                    languageBannerText: state.spacebarLanguageHint,
                    onCursorMove: onCursorMove,
                    onDeleteWord: onDeleteWord,
                    onKey: onKey
                )
                // Higher z-index for lower rows ensures popups render cleanly above upper rows.
                .zIndex(Double(rowIndex + 1))
            }
        }
        .padding(.horizontal, metrics.rowSidePadding)
        .zIndex(1)
        .onAppear {
            HapticFeedback.shared.warmUp()
        }
    }
}

private struct KeyboardRowView: View {
    let keys: [KeyboardKey]
    let metrics: KeyboardLayoutMetrics
    let cursorTrackingEnabled: Bool
    let languageBannerText: String?
    let onCursorMove: (Int) -> Void
    let onDeleteWord: () -> Void
    let onKey: (KeyboardKeyAction) -> Void

    var body: some View {
        GeometryReader { geometry in
            let visibleGaps = max(keys.count - 1, 0)
            let availableWidth = geometry.size.width - CGFloat(visibleGaps) * metrics.keySpacing
            let totalUnits = keys.reduce(CGFloat.zero) { $0 + $1.width }
            let unitWidth = availableWidth / max(totalUnits, 1)

            HStack(spacing: metrics.keySpacing) {
                ForEach(Array(keys.enumerated()), id: \.element.id) { index, key in
                    if key.style == .spacer {
                        Color.clear
                            .frame(width: unitWidth * key.width)
                    } else {
                        KeyboardTypingKey(
                            key: key,
                            metrics: metrics,
                            popupAlignment: popupAlignment(for: index),
                            cursorTrackingEnabled: cursorTrackingEnabled,
                            languageBannerText: key.action == .space ? languageBannerText : nil,
                            onCursorMove: onCursorMove,
                            onDeleteWord: onDeleteWord,
                            onAction: onKey
                        )
                        .frame(width: unitWidth * key.width)
                    }
                }
            }
        }
        .frame(height: metrics.keyHeight)
    }

    private func popupAlignment(for index: Int) -> KeyboardPopupAlignment {
        let leadingUnits = keys[..<index].reduce(CGFloat.zero) { $0 + $1.width }
        let trailingUnits = keys[(index + 1)...].reduce(CGFloat.zero) { $0 + $1.width }

        if leadingUnits < 0.25 { return .leading }
        if trailingUnits < 0.25 { return .trailing }
        return .center
    }
}

private struct KeyboardTypingKey: View {
    let key: KeyboardKey
    let metrics: KeyboardLayoutMetrics
    let popupAlignment: KeyboardPopupAlignment
    let cursorTrackingEnabled: Bool
    let languageBannerText: String?
    let onCursorMove: (Int) -> Void
    let onDeleteWord: () -> Void
    let onAction: (KeyboardKeyAction) -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @State private var isPressed = false
    @State private var isCancelledByDragOut = false
    @State private var repeatTask: Task<Void, Never>?
    @State private var longPressTask: Task<Void, Never>?
    @State private var showingAlternates = false
    @State private var selectedAlternateIndex = 0
    @State private var isSpaceCursorMode = false
    @State private var lastSpaceCursorStep = 0

    private let cursorStepWidth: CGFloat = 11
    private let alternateItemWidth: CGFloat = 38

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                keyBackground

                keyLabel

                if showingAlternates && !key.alternates.isEmpty {
                    KeyboardAlternatePopup(
                        alternates: key.alternates,
                        selectedIndex: selectedAlternateIndex,
                        keyWidth: geometry.size.width,
                        keyHeight: geometry.size.height,
                        itemWidth: alternateItemWidth,
                        alignment: popupAlignment
                    )
                    .allowsHitTesting(false)
                    .zIndex(4)
                } else if showsCharacterPopup {
                    KeyboardKeyPopup(
                        label: key.label,
                        keyWidth: geometry.size.width,
                        keyHeight: geometry.size.height,
                        metrics: metrics,
                        alignment: popupAlignment
                    )
                    .allowsHitTesting(false)
                    .zIndex(3)
                }
            }
            .foregroundStyle(foregroundColor)
            .contentShape(Rectangle())
            .scaleEffect(pressScale)
            .animation(.interactiveSpring(response: 0.16, dampingFraction: 0.86), value: isPressed)
            .gesture(keyGesture(in: geometry.size))
            .accessibilityLabel(key.label)
        }
        .zIndex((isPressed || showingAlternates) ? 100 : 0)
        .onDisappear {
            cancelTimers()
            resetSpaceCursor()
        }
    }

    @ViewBuilder
    private var keyBackground: some View {
        let shadowColor = KeyboardPalette.keyShadowColor(
            colorScheme: colorScheme,
            isPressed: isPressed
        )
        let strokeGradient = KeyboardPalette.specularStroke(
            colorScheme: colorScheme,
            isProminent: key.style == .prominentFunction
        )

        if key.shape == .capsule {
            Capsule(style: .continuous)
                .fill(backgroundColor)
                .overlay {
                    Capsule(style: .continuous)
                        .strokeBorder(strokeGradient, lineWidth: 0.5)
                }
                .shadow(
                    color: shadowColor,
                    radius: isPressed ? 0 : 1.1,
                    y: isPressed ? 0 : 1
                )
        } else {
            RoundedRectangle(
                cornerRadius: metrics.letterCornerRadius,
                style: .continuous
            )
            .fill(backgroundColor)
            .overlay {
                RoundedRectangle(
                    cornerRadius: metrics.letterCornerRadius,
                    style: .continuous
                )
                .strokeBorder(strokeGradient, lineWidth: 0.5)
            }
            .shadow(
                color: shadowColor,
                radius: isPressed ? 0 : 1.1,
                y: isPressed ? 0 : 1
            )
        }
    }

    @ViewBuilder
    private var keyLabel: some View {
        if let systemImage = activeSystemImage {
            Image(systemName: systemImage)
                .font(symbolFont)
        } else if key.action == .space {
            Text(languageBannerText ?? key.label)
                .font(.system(size: 15, weight: .regular))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .opacity(isSpaceCursorMode ? 0.25 : 0.72)
        } else {
            Text(key.label)
                .font(labelFont)
                .lineLimit(1)
                .minimumScaleFactor(0.72)
                .offset(y: isLowercaseLetter ? -1 : 0)
        }
    }

    private var activeSystemImage: String? {
        if isPressed, let pressed = key.pressedSystemImage {
            return pressed
        }
        return key.systemImage
    }

    private var pressScale: CGFloat {
        guard isPressed, !showsCharacterPopup, !showingAlternates else { return 1.0 }
        return key.action == .space ? 0.985 : 0.955
    }

    private func keyGesture(in size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                if !isPressed {
                    isPressed = true
                    isCancelledByDragOut = false
                    triggerPressFeedback()

                    if key.action == .delete {
                        onAction(.delete)
                        startDeleteRepeat()
                    } else if !key.alternates.isEmpty {
                        startLongPressForAlternates()
                    }
                }

                if showingAlternates && !key.alternates.isEmpty {
                    updateSelectedAlternate(translationX: value.translation.width)
                    return
                }

                if key.action == .space, cursorTrackingEnabled {
                    updateSpaceCursor(horizontalTranslation: value.translation.width)
                    return
                }

                // Cancel long-press if user drags meaningfully before hold completes.
                if abs(value.translation.width) > 16 || abs(value.translation.height) > 22 {
                    longPressTask?.cancel()
                    longPressTask = nil
                }

                // Forgive accidental press if finger slides far away from the key.
                let hitBounds = CGRect(origin: .zero, size: size).insetBy(dx: -20, dy: -26)
                isCancelledByDragOut = !hitBounds.contains(value.location)
            }
            .onEnded { _ in
                let usedSpaceCursor = key.action == .space && isSpaceCursorMode
                let pickedAlternate: String? = (showingAlternates && key.alternates.indices.contains(selectedAlternateIndex))
                    ? key.alternates[selectedAlternateIndex]
                    : nil
                let shouldPerform = key.action != .delete && !usedSpaceCursor && !isCancelledByDragOut

                cancelTimers()
                isPressed = false
                isCancelledByDragOut = false
                showingAlternates = false
                selectedAlternateIndex = 0
                resetSpaceCursor()

                if let pickedAlternate {
                    onAction(.insert(pickedAlternate))
                } else if shouldPerform {
                    onAction(key.action)
                }
            }
    }

    private func triggerPressFeedback() {
        switch key.action {
        case .insert:
            HapticFeedback.shared.characterKeyTapped()
        case .delete:
            HapticFeedback.shared.deleteKeyTapped(isRepeat: false)
        case .shift, .letters, .numbers, .symbols, .space, .returnKey, .switchLanguage, .nextKeyboard:
            HapticFeedback.shared.modifierKeyTapped()
        case .none:
            break
        }
    }

    private func startLongPressForAlternates() {
        longPressTask?.cancel()
        longPressTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(320))
            guard !Task.isCancelled, isPressed, !isCancelledByDragOut, !key.alternates.isEmpty else {
                return
            }
            showingAlternates = true
            selectedAlternateIndex = defaultAlternateIndex
            HapticFeedback.shared.accentChanged()
        }
    }

    private var defaultAlternateIndex: Int {
        switch popupAlignment {
        case .leading:
            return 0
        case .trailing:
            return max(0, key.alternates.count - 1)
        case .center:
            return 0
        }
    }

    private func updateSelectedAlternate(translationX: CGFloat) {
        let count = key.alternates.count
        guard count > 0 else { return }

        let baseIndex = defaultAlternateIndex
        let delta = Int((translationX / alternateItemWidth).rounded())
        let nextIndex = min(max(0, baseIndex + delta), count - 1)
        if nextIndex != selectedAlternateIndex {
            selectedAlternateIndex = nextIndex
            HapticFeedback.shared.accentChanged()
        }
    }

    private func updateSpaceCursor(horizontalTranslation: CGFloat) {
        if !isSpaceCursorMode {
            guard abs(horizontalTranslation) >= cursorStepWidth else { return }
            isSpaceCursorMode = true
            lastSpaceCursorStep = 0
            HapticFeedback.shared.cursorMoved()
        }

        let currentStep = Int(horizontalTranslation / cursorStepWidth)
        let movement = currentStep - lastSpaceCursorStep
        guard movement != 0 else { return }

        lastSpaceCursorStep = currentStep
        onCursorMove(movement)
        HapticFeedback.shared.cursorMoved()
    }

    private func resetSpaceCursor() {
        isSpaceCursorMode = false
        lastSpaceCursorStep = 0
    }

    private var showsCharacterPopup: Bool {
        guard isPressed, !isCancelledByDragOut, metrics.showsKeyPreviewPopups else { return false }
        if case .insert = key.action {
            return true
        }
        return false
    }

    private var backgroundColor: Color {
        switch key.style {
        case .input, .space:
            return KeyboardPalette.letterKeyFill(
                colorScheme: colorScheme,
                isPressed: isPressed && !showsCharacterPopup,
                reduceTransparency: reduceTransparency
            )
        case .function:
            return KeyboardPalette.functionKeyFill(
                colorScheme: colorScheme,
                isPressed: isPressed,
                reduceTransparency: reduceTransparency
            )
        case .activeFunction:
            return KeyboardPalette.activeFunctionKeyFill(
                colorScheme: colorScheme,
                isPressed: isPressed
            )
        case .prominentFunction:
            return KeyboardPalette.prominentKeyFill(isPressed: isPressed)
        case .spacer:
            return .clear
        }
    }

    private var foregroundColor: Color {
        switch key.style {
        case .activeFunction:
            return .black
        case .prominentFunction:
            return .white
        default:
            return .primary
        }
    }

    private var isLowercaseLetter: Bool {
        guard key.style == .input else { return false }
        return key.label.lowercased() != key.label.uppercased() && key.label == key.label.lowercased()
    }

    private var symbolFont: Font {
        switch key.action {
        case .returnKey:
            return .system(size: 18, weight: key.style == .prominentFunction ? .semibold : .medium)
        case .shift:
            return .system(size: 19, weight: .medium)
        case .delete:
            return .system(size: 20, weight: .regular)
        default:
            return .system(size: 18, weight: .regular)
        }
    }

    private var labelFont: Font {
        switch key.style {
        case .input:
            return .system(size: isLowercaseLetter ? 24.5 : 22, weight: .regular)
        case .space:
            return .system(size: 15, weight: .regular)
        case .function, .activeFunction, .prominentFunction, .spacer:
            return .system(size: 15.5, weight: .medium)
        }
    }

    private func startDeleteRepeat() {
        repeatTask?.cancel()
        repeatTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(400))
            var ticks = 0
            while !Task.isCancelled {
                HapticFeedback.shared.deleteKeyTapped(isRepeat: true)
                if ticks >= 12 {
                    onDeleteWord()
                    try? await Task.sleep(for: .milliseconds(120))
                } else {
                    onAction(.delete)
                    try? await Task.sleep(for: .milliseconds(72))
                }
                ticks += 1
            }
        }
    }

    private func cancelTimers() {
        repeatTask?.cancel()
        repeatTask = nil
        longPressTask?.cancel()
        longPressTask = nil
    }
}

private enum KeyboardPopupAlignment {
    case leading
    case center
    case trailing
}

private struct KeyboardKeyPopup: View {
    let label: String
    let keyWidth: CGFloat
    let keyHeight: CGFloat
    let metrics: KeyboardLayoutMetrics
    let alignment: KeyboardPopupAlignment

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private var popupWidth: CGFloat {
        keyWidth + metrics.popupHorizontalGrowth
    }

    private var popupHeight: CGFloat {
        keyHeight * 2.08
    }

    private var horizontalOffset: CGFloat {
        switch alignment {
        case .leading:
            return metrics.popupHorizontalGrowth / 2
        case .center:
            return 0
        case .trailing:
            return -metrics.popupHorizontalGrowth / 2
        }
    }

    var body: some View {
        ZStack(alignment: .top) {
            KeyboardPopupShape(
                keyWidth: keyWidth,
                keyHeight: keyHeight,
                metrics: metrics,
                alignment: alignment
            )
            .fill(KeyboardPalette.popupFill(
                colorScheme: colorScheme,
                reduceTransparency: reduceTransparency
            ))
            .overlay {
                KeyboardPopupShape(
                    keyWidth: keyWidth,
                    keyHeight: keyHeight,
                    metrics: metrics,
                    alignment: alignment
                )
                .stroke(
                    KeyboardPalette.specularStroke(colorScheme: colorScheme, isProminent: false),
                    lineWidth: 0.65
                )
            }
            .shadow(
                color: Color.black.opacity(colorScheme == .dark ? 0.45 : 0.22),
                radius: 7,
                y: 3
            )

            Text(label)
                .font(.system(size: 35, weight: .regular))
                .foregroundStyle(Color.primary)
                .frame(height: keyHeight + 10)
        }
        .frame(width: popupWidth, height: popupHeight)
        .offset(
            x: horizontalOffset,
            y: -(popupHeight - keyHeight) / 2
        )
    }
}

private struct KeyboardAlternatePopup: View {
    let alternates: [String]
    let selectedIndex: Int
    let keyWidth: CGFloat
    let keyHeight: CGFloat
    let itemWidth: CGFloat
    let alignment: KeyboardPopupAlignment

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private var trayWidth: CGFloat {
        CGFloat(alternates.count) * itemWidth + 12
    }

    private var horizontalOffset: CGFloat {
        switch alignment {
        case .leading:
            return max(0, (trayWidth - keyWidth) / 2)
        case .trailing:
            return -max(0, (trayWidth - keyWidth) / 2)
        case .center:
            return 0
        }
    }

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Array(alternates.enumerated()), id: \.offset) { index, character in
                let isSelected = index == selectedIndex
                Text(character)
                    .font(.system(size: 23, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? Color.white : Color.primary)
                    .frame(width: itemWidth - 2, height: keyHeight - 4)
                    .background {
                        if isSelected {
                            Capsule(style: .continuous)
                                .fill(Color(uiColor: .systemBlue))
                        }
                    }
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 5)
        .frame(width: trayWidth, height: keyHeight + 6)
        .plyphGlassCapsule(
            tint: nil,
            interactive: false,
            reduceTransparency: reduceTransparency
        )
        .background {
            if reduceTransparency {
                Capsule(style: .continuous)
                    .fill(KeyboardPalette.popupFill(colorScheme: colorScheme, reduceTransparency: true))
            }
        }
        .shadow(
            color: Color.black.opacity(colorScheme == .dark ? 0.45 : 0.22),
            radius: 10,
            y: 4
        )
        .offset(
            x: horizontalOffset,
            y: -(keyHeight + 12)
        )
    }
}

private struct KeyboardPopupShape: Shape {
    let keyWidth: CGFloat
    let keyHeight: CGFloat
    let metrics: KeyboardLayoutMetrics
    let alignment: KeyboardPopupAlignment

    func path(in rect: CGRect) -> Path {
        let bubbleRadius = metrics.popupCornerRadius
        let keyRadius = metrics.letterCornerRadius
        let neckRadius: CGFloat = 7
        let bubbleBottom = rect.height - keyHeight + 6
        let growth = metrics.popupHorizontalGrowth

        let stemLeft: CGFloat
        switch alignment {
        case .leading: stemLeft = 0
        case .center: stemLeft = growth / 2
        case .trailing: stemLeft = growth
        }

        let stemRight = stemLeft + keyWidth
        let leftConnection = max(0, stemLeft - neckRadius)
        let rightConnection = min(rect.width, stemRight + neckRadius)

        var path = Path()
        path.move(to: CGPoint(x: bubbleRadius, y: 0))
        path.addLine(to: CGPoint(x: rect.width - bubbleRadius, y: 0))
        path.addQuadCurve(
            to: CGPoint(x: rect.width, y: bubbleRadius),
            control: CGPoint(x: rect.width, y: 0)
        )
        path.addLine(to: CGPoint(x: rect.width, y: bubbleBottom - bubbleRadius))
        path.addQuadCurve(
            to: CGPoint(x: rect.width - bubbleRadius, y: bubbleBottom),
            control: CGPoint(x: rect.width, y: bubbleBottom)
        )
        path.addLine(to: CGPoint(x: rightConnection, y: bubbleBottom))
        path.addQuadCurve(
            to: CGPoint(x: stemRight, y: bubbleBottom + neckRadius),
            control: CGPoint(x: stemRight, y: bubbleBottom)
        )
        path.addLine(to: CGPoint(x: stemRight, y: rect.height - keyRadius))
        path.addQuadCurve(
            to: CGPoint(x: stemRight - keyRadius, y: rect.height),
            control: CGPoint(x: stemRight, y: rect.height)
        )
        path.addLine(to: CGPoint(x: stemLeft + keyRadius, y: rect.height))
        path.addQuadCurve(
            to: CGPoint(x: stemLeft, y: rect.height - keyRadius),
            control: CGPoint(x: stemLeft, y: rect.height)
        )
        path.addLine(to: CGPoint(x: stemLeft, y: bubbleBottom + neckRadius))
        path.addQuadCurve(
            to: CGPoint(x: leftConnection, y: bubbleBottom),
            control: CGPoint(x: stemLeft, y: bubbleBottom)
        )
        path.addLine(to: CGPoint(x: bubbleRadius, y: bubbleBottom))
        path.addQuadCurve(
            to: CGPoint(x: 0, y: bubbleBottom - bubbleRadius),
            control: CGPoint(x: 0, y: bubbleBottom)
        )
        path.addLine(to: CGPoint(x: 0, y: bubbleRadius))
        path.addQuadCurve(
            to: CGPoint(x: bubbleRadius, y: 0),
            control: .zero
        )
        path.closeSubpath()

        return path
    }
}
