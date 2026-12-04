import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

extension View {
    @ViewBuilder
    func plyphGlassSurface<S: InsettableShape>(
        in shape: S,
        tint: Color? = nil,
        interactive: Bool = false,
        reduceTransparency: Bool = false
    ) -> some View {
        if reduceTransparency {
            self
                .background {
                    if let tint {
                        shape.fill(tint.opacity(0.22))
                    } else {
                        #if canImport(UIKit)
                        shape.fill(Color(uiColor: .secondarySystemBackground))
                        #else
                        shape.fill(Color.secondary.opacity(0.2))
                        #endif
                    }
                }
                .overlay {
                    shape.strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.75)
                }
        } else {
            #if compiler(>=6.2)
            if #available(iOS 26.0, macOS 26.0, *) {
                let base: Glass = {
                    var glass: Glass = .regular
                    if let tint { glass = glass.tint(tint) }
                    if interactive { glass = glass.interactive() }
                    return glass
                }()
                self.glassEffect(base, in: shape)
            } else {
                plyphFallbackGlassSurface(in: shape, tint: tint)
            }
            #else
            plyphFallbackGlassSurface(in: shape, tint: tint)
            #endif
        }
    }

    @ViewBuilder
    private func plyphFallbackGlassSurface<S: InsettableShape>(
        in shape: S,
        tint: Color?
    ) -> some View {
        self
            .background {
                if let tint {
                    shape.fill(tint.opacity(0.18))
                        .background(.thinMaterial, in: shape)
                } else {
                    shape.fill(.thinMaterial)
                }
            }
            .overlay {
                shape.strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.6)
            }
    }

    @ViewBuilder
    func plyphGlassCapsule(
        tint: Color? = nil,
        interactive: Bool = true,
        reduceTransparency: Bool = false
    ) -> some View {
        self.plyphGlassSurface(
            in: Capsule(style: .continuous),
            tint: tint,
            interactive: interactive,
            reduceTransparency: reduceTransparency
        )
    }

    @ViewBuilder
    func plyphGlassButton(prominent: Bool = false) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, macOS 26.0, *) {
            if prominent {
                self.buttonStyle(.glassProminent)
            } else {
                self.buttonStyle(.glass)
            }
        } else {
            plyphFallbackButton(prominent: prominent)
        }
        #else
        plyphFallbackButton(prominent: prominent)
        #endif
    }

    @ViewBuilder
    private func plyphFallbackButton(prominent: Bool) -> some View {
        if prominent {
            self.buttonStyle(.borderedProminent)
        } else {
            self.buttonStyle(.bordered)
        }
    }

    @ViewBuilder
    func plyphTabBarMinimizeOnScroll() -> some View {
        #if compiler(>=6.2) && os(iOS)
        if #available(iOS 26.0, *) {
            self.tabBarMinimizeBehavior(.onScrollDown)
        } else {
            self
        }
        #else
        self
        #endif
    }
}

struct PlyphGlassGroup<Content: View>: View {
    let spacing: CGFloat
    let content: Content

    init(spacing: CGFloat = 8, @ViewBuilder content: () -> Content) {
        self.spacing = spacing
        self.content = content()
    }

    var body: some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, macOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) {
                content
            }
        } else {
            content
        }
        #else
        content
        #endif
    }
}

struct PlyphIconBadge: View {
    let systemName: String
    var color: Color = .accentColor
    var size: CGFloat = 30

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                .fill(color.opacity(0.14))
            Image(systemName: systemName)
                .font(.system(size: size * 0.48, weight: .semibold))
                .foregroundStyle(color)
        }
        .frame(width: size, height: size)
    }
}
