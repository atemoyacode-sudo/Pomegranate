import SwiftUI

struct PomegranateGlassSurfaceModifier: ViewModifier {
    let palette: PomegranatePalette
    let cornerRadius: CGFloat
    let borderColor: Color?
    let borderWidth: CGFloat
    let isElevated: Bool

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        content
            .background {
                ZStack {
                    shape.fill(.regularMaterial)
                    shape.fill(palette.readoutBackground.opacity(0.42))
                    shape.fill(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(0.10),
                                Color.white.opacity(0.025),
                                Color.clear
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                }
            }
            .overlay {
                shape.strokeBorder(
                    borderColor ?? palette.readoutBorder,
                    lineWidth: borderWidth
                )
            }
            .overlay {
                shape.strokeBorder(
                    LinearGradient(
                        colors: [Color.white.opacity(0.16), Color.clear],
                        startPoint: .top,
                        endPoint: .center
                    ),
                    lineWidth: 0.5
                )
            }
            .shadow(
                color: Color.black.opacity(isElevated ? 0.16 : 0.09),
                radius: isElevated ? 12 : 6,
                x: 0,
                y: isElevated ? 5 : 2
            )
    }
}

struct PomegranateGlassTileModifier: ViewModifier {
    let palette: PomegranatePalette
    let accentColor: Color
    let isSelected: Bool

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)

        content
            .background {
                ZStack {
                    shape.fill(.thinMaterial)
                    shape.fill(
                        isSelected
                            ? accentColor.opacity(0.20)
                            : palette.readoutBackground.opacity(0.24)
                    )
                    shape.fill(
                        LinearGradient(
                            colors: [Color.white.opacity(0.09), Color.clear],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                }
            }
            .overlay {
                shape.strokeBorder(
                    isSelected ? accentColor.opacity(0.90) : palette.readoutBorder,
                    lineWidth: isSelected ? 1.25 : 1
                )
            }
            .shadow(
                color: isSelected ? accentColor.opacity(0.12) : Color.black.opacity(0.06),
                radius: isSelected ? 6 : 3,
                y: 2
            )
    }
}

extension View {
    func pomegranateGlassSurface(
        palette: PomegranatePalette,
        cornerRadius: CGFloat = 8,
        borderColor: Color? = nil,
        borderWidth: CGFloat = 1,
        isElevated: Bool = true
    ) -> some View {
        modifier(
            PomegranateGlassSurfaceModifier(
                palette: palette,
                cornerRadius: cornerRadius,
                borderColor: borderColor,
                borderWidth: borderWidth,
                isElevated: isElevated
            )
        )
    }

    func pomegranateGlassTile(
        palette: PomegranatePalette,
        accentColor: Color,
        isSelected: Bool
    ) -> some View {
        modifier(
            PomegranateGlassTileModifier(
                palette: palette,
                accentColor: accentColor,
                isSelected: isSelected
            )
        )
    }
}
