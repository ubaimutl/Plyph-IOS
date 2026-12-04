import SwiftUI
import UIKit

/// Responsive layout metrics and iOS 26 Liquid Glass visual tokens for the keyboard.
struct KeyboardLayoutMetrics: Equatable {
    enum DeviceClass {
        case compact
        case standard
        case large
        case pad
    }

    let deviceClass: DeviceClass
    let isLandscape: Bool

    init(containerWidth: CGFloat, isLandscape: Bool = false) {
        self.isLandscape = isLandscape
        if containerWidth >= 700 {
            deviceClass = .pad
        } else if containerWidth <= 375 {
            deviceClass = .compact
        } else if containerWidth <= 405 {
            deviceClass = .standard
        } else {
            deviceClass = .large
        }
    }

    static func current(for view: UIView?) -> KeyboardLayoutMetrics {
        let bounds = view?.window?.windowScene?.screen.bounds
            ?? view?.bounds
            ?? CGRect(x: 0, y: 0, width: 393, height: 852)
        let isLandscape = bounds.width > bounds.height
        let effectiveWidth = view?.bounds.width ?? 0
        let width = effectiveWidth > 0 ? effectiveWidth : bounds.width
        return KeyboardLayoutMetrics(containerWidth: width, isLandscape: isLandscape)
    }

    /// Taller, airier iOS 26 key height across device classes.
    var keyHeight: CGFloat {
        if deviceClass == .pad {
            return isLandscape ? 54 : 48
        }
        if isLandscape {
            return 34
        }
        switch deviceClass {
        case .compact: return 43
        case .standard: return 45
        case .large: return 47
        case .pad: return 48
        }
    }

    var rowSpacing: CGFloat {
        if isLandscape && deviceClass != .pad {
            return 7
        }
        switch deviceClass {
        case .compact: return 9.5
        case .standard: return 10.5
        case .large: return 11
        case .pad: return 10
        }
    }

    var keySpacing: CGFloat {
        switch deviceClass {
        case .compact: return 5.5
        case .standard, .large: return 6
        case .pad: return 7
        }
    }

    var rowSidePadding: CGFloat {
        switch deviceClass {
        case .compact: return 3.5
        case .standard: return 4
        case .large: return 4.5
        case .pad: return 8
        }
    }

    var actionBarHeight: CGFloat {
        isLandscape && deviceClass != .pad ? 36 : 42
    }

    var bannerHeight: CGFloat { 32 }

    /// Standard letter keys adopt iOS 26's softer continuous squircle corners (~8.5–9pt).
    var letterCornerRadius: CGFloat {
        isLandscape && deviceClass != .pad ? 7.5 : 8.5
    }

    var popupCornerRadius: CGFloat { 14 }
    var popupHorizontalGrowth: CGFloat { 18 }

    var showsKeyPreviewPopups: Bool {
        deviceClass != .pad
    }

    var typingGridHeight: CGFloat {
        keyHeight * 4 + rowSpacing * 3
    }

    var normalHeight: CGFloat {
        // Action bar + vertical spacing + 4 rows + top/bottom chrome
        actionBarHeight + 8 + typingGridHeight + 12
    }

    var normalWithBannerHeight: CGFloat {
        normalHeight + bannerHeight + 6
    }

    var reviewHeight: CGFloat {
        max(316, normalHeight + 28)
    }

    var conversationHeight: CGFloat {
        max(346, normalHeight + 52)
    }

    var conversationTypingHeight: CGFloat {
        normalHeight + (isLandscape ? 132 : 178)
    }
}

enum KeyboardPalette {
    static func letterKeyFill(
        colorScheme: ColorScheme,
        isPressed: Bool,
        reduceTransparency: Bool
    ) -> Color {
        if colorScheme == .dark {
            if reduceTransparency {
                return isPressed
                    ? Color(uiColor: UIColor(white: 0.48, alpha: 1))
                    : Color(uiColor: UIColor(white: 0.36, alpha: 1))
            }
            return isPressed
                ? Color.white.opacity(0.40)
                : Color.white.opacity(0.24)
        } else {
            if reduceTransparency {
                return isPressed
                    ? Color(uiColor: UIColor(white: 0.88, alpha: 1))
                    : .white
            }
            return isPressed
                ? Color.white.opacity(0.76)
                : Color.white.opacity(0.93)
        }
    }

    static func functionKeyFill(
        colorScheme: ColorScheme,
        isPressed: Bool,
        reduceTransparency: Bool
    ) -> Color {
        if colorScheme == .dark {
            if reduceTransparency {
                return isPressed
                    ? Color(uiColor: UIColor(white: 0.36, alpha: 1))
                    : Color(uiColor: UIColor(white: 0.23, alpha: 1))
            }
            return isPressed
                ? Color.white.opacity(0.26)
                : Color.white.opacity(0.13)
        } else {
            if reduceTransparency {
                return isPressed
                    ? Color(uiColor: UIColor(red: 0.82, green: 0.84, blue: 0.87, alpha: 1))
                    : Color(uiColor: UIColor(red: 0.72, green: 0.74, blue: 0.78, alpha: 1))
            }
            return isPressed
                ? Color.white.opacity(0.78)
                : Color(uiColor: UIColor(red: 0.64, green: 0.67, blue: 0.72, alpha: 0.42))
        }
    }

    static func activeFunctionKeyFill(
        colorScheme: ColorScheme,
        isPressed: Bool
    ) -> Color {
        if colorScheme == .dark {
            return isPressed
                ? Color.white.opacity(0.78)
                : Color.white.opacity(0.94)
        } else {
            return isPressed
                ? Color.white.opacity(0.84)
                : .white
        }
    }

    static func prominentKeyFill(isPressed: Bool) -> Color {
        Color(uiColor: .systemBlue).opacity(isPressed ? 0.78 : 1.0)
    }

    static func specularStroke(
        colorScheme: ColorScheme,
        isProminent: Bool
    ) -> LinearGradient {
        if isProminent {
            return LinearGradient(
                colors: [
                    Color.white.opacity(0.45),
                    Color.white.opacity(0.10)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        if colorScheme == .dark {
            return LinearGradient(
                colors: [
                    Color.white.opacity(0.22),
                    Color.white.opacity(0.05)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        return LinearGradient(
            colors: [
                Color.white.opacity(0.82),
                Color.black.opacity(0.06)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    static func keyShadowColor(
        colorScheme: ColorScheme,
        isPressed: Bool
    ) -> Color {
        guard !isPressed else { return .clear }
        return colorScheme == .dark
            ? Color.black.opacity(0.32)
            : Color.black.opacity(0.14)
    }

    static func popupFill(
        colorScheme: ColorScheme,
        reduceTransparency: Bool
    ) -> Color {
        if colorScheme == .dark {
            return reduceTransparency
                ? Color(uiColor: UIColor(white: 0.34, alpha: 1))
                : Color(uiColor: UIColor(white: 0.28, alpha: 0.96))
        } else {
            return reduceTransparency
                ? .white
                : Color.white.opacity(0.97)
        }
    }

    static func fallbackKeyboardBackground(colorScheme: ColorScheme) -> UIColor {
        colorScheme == .dark
            ? UIColor(white: 0.14, alpha: 0.92)
            : UIColor(red: 0.84, green: 0.85, blue: 0.88, alpha: 0.92)
    }
}
