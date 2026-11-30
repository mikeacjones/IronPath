import SwiftUI

// MARK: - Surface vocabulary
//
// Two layers, following the Liquid Glass model:
//
// - Content layer: cards, rows and chips. These are *not* glass. They use the
//   translucent system fills so they sit correctly on a plain screen, on the
//   tinted screen backdrop, and on a glass sheet.
// - Control layer: things that float above content (bottom action bars, the
//   workout header, timers, banners). These are glass.

extension Color {
    /// Fill for a content card or row.
    static let cardFill = Color(uiColor: .tertiarySystemFill)
    /// Fill for an unselected chip or small control sitting on a card.
    static let chipFill = Color(uiColor: .secondarySystemFill)
    /// Opaque fill for a card that must hide what is behind it (reorderable cards).
    static let solidCardFill = Color(uiColor: .secondarySystemGroupedBackground)
}

enum SurfaceMetrics {
    static let cardRadius: CGFloat = 20
    static let floatingRadius: CGFloat = 24
}

extension View {
    /// Content-layer card: translucent fill with continuous corners.
    func cardSurface(cornerRadius: CGFloat = SurfaceMetrics.cardRadius, fill: Color = .cardFill) -> some View {
        background(fill, in: .rect(cornerRadius: cornerRadius))
    }

    /// Content-layer option card that shows a selected state.
    func selectableCardSurface(
        isSelected: Bool,
        tint: Color = .blue,
        cornerRadius: CGFloat = SurfaceMetrics.cardRadius
    ) -> some View {
        background(isSelected ? tint.opacity(0.18) : Color.cardFill, in: .rect(cornerRadius: cornerRadius))
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(isSelected ? tint.opacity(0.55) : .clear, lineWidth: 1.5)
            }
    }

    /// Control-layer surface: Liquid Glass in a rounded rectangle.
    func glassSurface(
        cornerRadius: CGFloat = SurfaceMetrics.floatingRadius,
        tint: Color? = nil,
        interactive: Bool = false
    ) -> some View {
        glassEffect(
            Glass.regular.tint(tint).interactive(interactive),
            in: .rect(cornerRadius: cornerRadius)
        )
    }

    /// Screen backdrop: the grouped background with a soft tint at the top, so
    /// the glass above it has something to pick up.
    func screenBackdrop(tint: Color = .accentColor) -> some View {
        background {
            ScreenBackdrop(tint: tint)
        }
    }

    /// Pins `content` to the bottom as a floating action bar. Content scrolls
    /// underneath and the system blurs the scroll edge behind the bar.
    func bottomActionBar<Bar: View>(@ViewBuilder _ content: () -> Bar) -> some View {
        safeAreaBar(edge: .bottom) {
            content()
                .padding(.horizontal)
                .padding(.vertical, 8)
        }
    }
}

private struct ScreenBackdrop: View {
    let tint: Color

    var body: some View {
        ZStack(alignment: .top) {
            Color(uiColor: .systemGroupedBackground)
            LinearGradient(
                colors: [tint.opacity(0.16), tint.opacity(0.05), .clear],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 420)
        }
        .ignoresSafeArea()
    }
}
