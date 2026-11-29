import SwiftUI

/// One third-party component Vinum uses, with how it reaches the user and its license.
struct Acknowledgement: Identifiable {
    let id: String
    let name: String
    let role: String
    let license: String
    /// How the component gets onto the Mac: Vinum never bundles these, it downloads them.
    let delivery: String
    let copyright: String?
    let links: [(title: String, url: URL)]
    /// Full license text, for short permissive licenses. Longer ones are linked instead.
    let fullText: String?
}

enum Acknowledgements {
    static let lgpl21 = URL(string: "https://www.gnu.org/licenses/old-licenses/lgpl-2.1.html")!
    static let apache2 = URL(string: "https://www.apache.org/licenses/LICENSE-2.0")!

    /// Vinum's own license. Keep in sync with the LICENSE file at the repository root.
    static let vinumCopyright = "Copyright (c) 2026 The Vinum authors"

    static let vinum = Acknowledgement(
        id: "vinum",
        name: "Vinum",
        role: "This app: bottles, runtimes and graphics setup for running Windows programs on a Mac.",
        license: "MIT",
        delivery: "You may use, copy, change and share Vinum, including in other projects, as long as this notice comes with it.",
        copyright: vinumCopyright,
        links: [],
        fullText: mit(copyright: vinumCopyright))

    static let all: [Acknowledgement] = [
        Acknowledgement(
            id: "wine",
            name: "Wine",
            role: "The compatibility layer that runs Windows programs. Used through the Wine Staging 11.21 runtime (built by Gcenx).",
            license: "GNU LGPL 2.1 or later",
            delivery: "Downloaded from its official release when you install the runtime. Vinum does not change it.",
            copyright: "Copyright © the Wine project authors",
            links: [("Wine source", URL(string: "https://gitlab.winehq.org/wine/wine")!),
                    ("Wine Staging builds", URL(string: "https://github.com/Gcenx/macOS_Wine_builds")!),
                    ("LGPL 2.1 text", lgpl21)],
            fullText: nil),
        Acknowledgement(
            id: "crossover-wine",
            name: "CrossOver Wine (open source)",
            role: "CodeWeavers' version of Wine, with their game fixes. Used through the open-source CrossOver Wine 24.0.7 runtime (built by Gcenx for the Sikarugir project). This is not the commercial CrossOver app.",
            license: "GNU LGPL 2.1 or later",
            delivery: "Downloaded from its official release when you install the runtime. Vinum does not change it.",
            copyright: "Copyright © the Wine project authors and CodeWeavers, Inc.",
            links: [("CrossOver source", URL(string: "https://www.codeweavers.com/crossover/source")!),
                    ("Engine builds", URL(string: "https://github.com/Sikarugir-App/Engines")!),
                    ("LGPL 2.1 text", lgpl21)],
            fullText: nil),
        Acknowledgement(
            id: "dxmt",
            name: "DXMT 0.80",
            role: "Runs Direct3D 10 and 11 games on Metal. Used by the DXMT graphics option.",
            license: "MIT",
            delivery: "Downloaded from its official release and added to a copy of the CrossOver Wine runtime. Vinum does not change its files.",
            copyright: "Copyright (c) 2023 Feifan He",
            links: [("Source", URL(string: "https://github.com/3Shain/dxmt")!)],
            fullText: mit(copyright: "Copyright (c) 2023 Feifan He")),
        Acknowledgement(
            id: "dxvk",
            name: "DXVK 1.10.3 (macOS build)",
            role: "Runs Direct3D 9, 10 and 11 games on Vulkan, through MoltenVK. Used by the DXVK graphics option.",
            license: "zlib",
            delivery: "Downloaded from the Gcenx release (checksum verified) the first time you pick DXVK, or you choose your own folder in Settings. Vinum copies its DLLs into the bottle.",
            copyright: "Copyright (c) 2017-2021 Philip Rebohle\nCopyright (c) 2019-2021 Joshua Ashton",
            links: [("macOS build", URL(string: "https://github.com/Gcenx/DXVK-macOS")!),
                    ("Upstream DXVK", URL(string: "https://github.com/doitsujin/dxvk")!)],
            fullText: zlib),
        Acknowledgement(
            id: "moltenvk",
            name: "MoltenVK",
            role: "Runs Vulkan on Metal. Ships inside the Wine runtimes and is used by DXVK and Wine's Vulkan support.",
            license: "Apache 2.0",
            delivery: "Included in the Wine runtimes you download.",
            copyright: "Copyright (c) 2015 and later The Brenwill Workshop Ltd.",
            links: [("Source", URL(string: "https://github.com/KhronosGroup/MoltenVK")!),
                    ("Apache 2.0 text", apache2)],
            fullText: nil),
        Acknowledgement(
            id: "runtime-libs",
            name: "Libraries inside the Wine runtimes",
            role: "Support libraries Wine needs, such as FreeType, GnuTLS, SDL2, libpng, zlib, ICU, libxml2 and GStreamer.",
            license: "Various open-source licenses (mostly LGPL, MIT, BSD and zlib-style)",
            delivery: "Included in the Wine runtimes you download. Each project's license applies to its own files.",
            copyright: nil,
            links: [("Runtime builds", URL(string: "https://github.com/Gcenx/macOS_Wine_builds")!)],
            fullText: nil),
        Acknowledgement(
            id: "gptk",
            name: "Apple Game Porting Toolkit (D3DMetal)",
            role: "Apple's Direct3D 11 and 12 translation. Used by the D3DMetal graphics option.",
            license: "Proprietary, under Apple's license",
            delivery: "Not included or downloaded by Vinum. You install it yourself (Homebrew cask gcenx/wine/game-porting-toolkit) and accept Apple's terms.",
            copyright: "Copyright © Apple Inc.",
            links: [("About the toolkit", URL(string: "https://developer.apple.com/games/game-porting-toolkit/")!)],
            fullText: nil),
    ]

    static func mit(copyright: String) -> String {
        """
        MIT License

        \(copyright)

        Permission is hereby granted, free of charge, to any person obtaining a copy
        of this software and associated documentation files (the "Software"), to deal
        in the Software without restriction, including without limitation the rights
        to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
        copies of the Software, and to permit persons to whom the Software is
        furnished to do so, subject to the following conditions:

        The above copyright notice and this permission notice shall be included in all
        copies or substantial portions of the Software.

        THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
        IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
        FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
        AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
        LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
        OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
        SOFTWARE.
        """
    }

    static let zlib = """
                      Copyright (c) 2017-2021 Philip Rebohle
                      Copyright (c) 2019-2021 Joshua Ashton

                              zlib/libpng license

        This software is provided 'as-is', without any express or implied
        warranty. In no event will the authors be held liable for any damages
        arising from the use of this software.

        Permission is granted to anyone to use this software for any purpose,
        including commercial applications, and to alter it and redistribute it
        freely, subject to the following restrictions:

        – The origin of this software must not be misrepresented; you must not
          claim that you wrote the original software. If you use this software
          in a product, an acknowledgment in the product documentation would be
          appreciated but is not required.

        – Altered source versions must be plainly marked as such, and must not
          be misrepresented as being the original software.

        – This notice may not be removed or altered from any source distribution.
        """
}

/// The Licenses window: what Vinum builds on, how each part reaches the Mac, and its license.
struct LicensesView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Licenses")
                        .font(.system(size: 26, weight: .semibold, design: .serif))
                    Text("Vinum is open source under the MIT license. It runs Windows programs with the open-source projects below. It downloads them from their official releases and does not change their code. Each one stays under its own license.")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                AcknowledgementCard(item: Acknowledgements.vinum)

                Text("Built with")
                    .font(.system(size: 18, weight: .semibold, design: .serif))
                    .padding(.top, 6)

                ForEach(Acknowledgements.all) { item in
                    AcknowledgementCard(item: item)
                }
            }
            .padding(24)
            .frame(maxWidth: 680, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .frame(minWidth: 520, idealWidth: 640, minHeight: 480, idealHeight: 640)
    }
}

private struct AcknowledgementCard: View {
    let item: Acknowledgement

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(item.name)
                    .font(.system(size: 16, weight: .semibold, design: .serif))
                Spacer()
                Text(item.license)
                    .font(.caption)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Palette.foil.opacity(0.18), in: Capsule())
            }
            Text(item.role)
                .fixedSize(horizontal: false, vertical: true)
            Text(item.delivery)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if let copyright = item.copyright {
                Text(copyright)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 14) {
                ForEach(item.links, id: \.url) { link in
                    Link(link.title, destination: link.url)
                        .font(.callout)
                }
            }
            if let text = item.fullText {
                DisclosureGroup("License text") {
                    Text(text)
                        .font(.system(size: 11, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                        .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
                }
                .font(.callout)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.primary.opacity(0.08)))
    }
}

/// "Licenses…" menu item, placed under "About Vinum".
struct LicensesCommand: View {
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("Licenses…") {
            openWindow(id: "licenses")
        }
    }
}
