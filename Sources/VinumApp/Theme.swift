import SwiftUI
import VinumCore

/// Vinum's colours. The label colours are fixed (paper stays paper in dark mode); everything
/// else in the window uses system colours so it follows light and dark mode.
enum Palette {
    static let claret = Color(red: 0x6B / 255, green: 0x1F / 255, blue: 0x3A / 255)
    static let cellar = Color(red: 0x3E / 255, green: 0x0F / 255, blue: 0x22 / 255)
    static let glass = Color(red: 0x2F / 255, green: 0x5D / 255, blue: 0x50 / 255)
    static let paper = Color(red: 0xEF / 255, green: 0xE6 / 255, blue: 0xD2 / 255)
    static let foil = Color(red: 0xA8 / 255, green: 0x84 / 255, blue: 0x2F / 255)
}

extension Bottle.Backend {
    /// Sidebar tint, so bottles on different graphics paths are easy to tell apart.
    var tint: Color {
        switch self {
        // Lighter than the label colours so they read on both light and dark sidebars.
        case .wined3d: return Color(red: 0x4E / 255, green: 0x9C / 255, blue: 0x86 / 255)
        case .dxvk: return Color(red: 0xC2 / 255, green: 0x55 / 255, blue: 0x7A / 255)
        case .d3dMetal: return Color(red: 0xD4 / 255, green: 0xAE / 255, blue: 0x55 / 255)
        case .dxmt: return Color(red: 0x6F / 255, green: 0x8F / 255, blue: 0xD8 / 255)
        }
    }

    var shortName: String {
        switch self {
        case .wined3d: return "WineD3D"
        case .dxvk: return "DXVK"
        case .d3dMetal: return "D3DMetal"
        case .dxmt: return "DXMT"
        }
    }
}

/// The header of a bottle's page, drawn as a wine label: the bottle's name in a serif, a foil
/// rule, and what it runs on underneath.
struct BottleLabel<Actions: View>: View {
    let name: String
    let runtime: String
    let graphics: String
    @ViewBuilder let actions: () -> Actions

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(name)
                .font(.system(size: 30, weight: .semibold, design: .serif))
                .foregroundStyle(Palette.cellar)
                .lineLimit(2)
                .minimumScaleFactor(0.7)
            Rectangle()
                .fill(Palette.foil)
                .frame(width: 64, height: 2)
            VStack(alignment: .leading, spacing: 2) {
                Text(runtime)
                Text(graphics)
            }
            .font(.system(size: 13, design: .serif).italic())
            .foregroundStyle(Palette.glass)
            actions()
                .padding(.top, 6)
        }
        .padding(22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.paper, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(Palette.foil.opacity(0.7), lineWidth: 1)
                .padding(6)
        )
        .environment(\.colorScheme, .light)  // the label is paper in both modes
    }
}
