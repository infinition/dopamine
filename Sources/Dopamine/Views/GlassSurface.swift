import SwiftUI
import AppKit

/// Remplit une forme avec du Liquid Glass natif sur macOS 26+, sinon un aplat de repli.
struct GlassShapeFill<S: Shape>: View {
    let shape: S
    var tint: Color
    var fallback: Color
    var glassFillOpacity: Double
    var glassTintOpacity: Double
    var interactive: Bool = false

    var body: some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            shape
                .fill(tint.opacity(glassFillOpacity))
                .glassEffect(glass, in: shape)
        } else {
            shape.fill(fallback)
        }
        #else
        shape.fill(fallback)
        #endif
    }

    #if compiler(>=6.2)
    @available(macOS 26.0, *)
    private var glass: Glass {
        var value: Glass = .regular
        if glassTintOpacity > 0 {
            value = value.tint(tint.opacity(glassTintOpacity))
        }
        if interactive {
            value = value.interactive()
        }
        return value
    }
    #endif
}

/// Fond du tiroir de note en style Apple Glass.
struct GlassPanelBackground: View {
    var cornerRadius: CGFloat
    var accent: Color

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
    }

    var body: some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            shape
                .fill(Color.black.opacity(0.10))
                .glassEffect(.regular.tint(accent.opacity(0.12)), in: shape)
        } else {
            fallbackView
        }
        #else
        fallbackView
        #endif
    }

    private var fallbackView: some View {
        ZStack {
            VisualEffectBlur(material: .underWindowBackground, blendingMode: .behindWindow)
            accent.opacity(0.10)
            LinearGradient(
                colors: [
                    Color.white.opacity(0.12),
                    Color.white.opacity(0.03),
                    Color.black.opacity(0.16)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
        .clipShape(shape)
        .overlay(shape.stroke(Color.white.opacity(0.16), lineWidth: 1))
    }
}
