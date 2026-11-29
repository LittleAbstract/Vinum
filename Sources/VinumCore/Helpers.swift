import Foundation

/// One download a helper needs, pinned to an exact URL and SHA-256.
public struct HelperFile: Sendable {
    public let url: URL
    public let sha256: String
    public let size: Int64

    public init(_ url: String, sha256: String, size: Int64) {
        self.url = URL(string: url)!
        self.sha256 = sha256
        self.size = size
    }
}

/// A winetricks-style component Vinum can install into a bottle's prefix.
public struct HelperCatalogEntry: Identifiable, Sendable {
    public enum Kind: Sendable {
        /// Archives (self-extracting CAB `.exe`s or `.cab`s, which /usr/bin/tar reads) whose
        /// `.ttf` files go into `C:\windows\Fonts`, registered as `<name> (TrueType)` -> file.
        case fonts([(name: String, file: String)])
        /// Windows installers run one after another with these arguments.
        case installers(arguments: [String])
        /// Windows Installer packages, run with `msiexec /i <msi>` plus these arguments.
        case msi(arguments: [String])
        /// Visual C++ redistributable bundles (x64 first, then x86): run silently, then their
        /// runtime DLLs replace Wine's builtins, which the installer leaves alone because they
        /// report a newer version, and are set to load native first (as winetricks does).
        case visualCpp
    }

    public let id: String
    public let title: String
    public let summary: String
    public let files: [HelperFile]
    public let kind: Kind

    public var size: Int64 { files.reduce(0) { $0 + $1.size } }
}

public enum HelperCatalog {
    /// Wine Mono's helper id. With it installed, the bottle no longer disables mscoree.
    public static let wineMonoID = "wine-mono"

    public static let entries: [HelperCatalogEntry] = [
        HelperCatalogEntry(
            id: "corefonts",
            title: "Microsoft core fonts",
            summary: "Arial, Times New Roman, Courier New, Verdana, Georgia, Trebuchet, Comic Sans, Impact, Andale Mono and Webdings, as winetricks installs them. Many apps and web views expect them.",
            files: coreFontFiles,
            kind: .fonts(coreFontNames)),
        HelperCatalogEntry(
            id: "tahoma",
            title: "Tahoma",
            summary: "Microsoft's Tahoma and Tahoma Bold, the classic Windows UI font. Some apps lay out menus and dialogs for it.",
            files: [HelperFile("https://downloads.sourceforge.net/corefonts/OldFiles/IELPKTH.CAB",
                               sha256: "c1be3fb8f0042570be76ec6daa03a99142c88367c1bc810240b85827c715961a", size: 411_248)],
            kind: .fonts([("Tahoma", "tahoma.ttf"), ("Tahoma Bold", "tahomabd.ttf")])),
        HelperCatalogEntry(
            id: "vcredist2022",
            title: "Visual C++ 2015-2022 runtime (14.44)",
            summary: "Microsoft's C and C++ runtime libraries, 64- and 32-bit. Many games and apps need them and fail with a missing VCRUNTIME140.dll or MSVCP140.dll without them.",
            files: [
                HelperFile("https://download.visualstudio.microsoft.com/download/pr/e9604e21-4b79-4096-a4b3-1b63d4b55b4d/CC0FF0EB1DC3F5188AE6300FAEF32BF5BEEBA4BDD6E8E445A9184072096B713B/VC_redist.x64.exe",
                           sha256: "cc0ff0eb1dc3f5188ae6300faef32bf5beeba4bdd6e8e445a9184072096b713b", size: 25_635_768),
                HelperFile("https://download.visualstudio.microsoft.com/download/pr/e9604e21-4b79-4096-a4b3-1b63d4b55b4d/0C09F2611660441084CE0DF425C51C11E147E6447963C3690F97E0B25C55ED64/VC_redist.x86.exe",
                           sha256: "0c09f2611660441084ce0df425c51c11e147e6447963c3690f97e0b25c55ed64", size: 13_953_392),
            ],
            kind: .visualCpp),
        HelperCatalogEntry(
            id: wineMonoID,
            title: "Wine Mono 11.3.0 (.NET)",
            summary: "Wine's open-source replacement for the .NET Framework, the version Wine 11.21 expects. For apps and installers that need .NET. Turns on .NET (mscoree) for this bottle.",
            files: [HelperFile("https://dl.winehq.org/wine/wine-mono/11.3.0/wine-mono-11.3.0-x86.msi",
                               sha256: "df2dfc1665c2511882e7cabd56eafd0c0a3d94e5a7e86f969277f6c189d418d3", size: 83_348_992)],
            kind: .msi(arguments: ["/qn"])),
    ]

    public static func entry(id: String) -> HelperCatalogEntry? {
        entries.first { $0.id == id }
    }

    /// The corefonts archives, from the mirror winetricks uses, with winetricks' pinned digests.
    private static let coreFontFiles: [HelperFile] = [
        ("andale32.exe", "0524fe42951adc3a7eb870e32f0920313c71f170c859b5f770d82b4ee111e970", 198_384),
        ("arial32.exe", "85297a4d146e9c87ac6f74822734bdee5f4b2a722d7eaa584b7f2cbf76f478f6", 554_208),
        ("arialb32.exe", "a425f0ffb6a1a5ede5b979ed6177f4f4f4fdef6ae7c302a7b7720ef332fec0a8", 168_176),
        ("comic32.exe", "9c6df3feefde26d4e41d4a4fe5db2a89f9123a772594d7f59afd062625cd204e", 246_008),
        ("courie32.exe", "bb511d861655dde879ae552eb86b134d6fae67cb58502e6ff73ec5d9151f3384", 646_368),
        ("georgi32.exe", "2c2c7dcda6606ea5cf08918fb7cd3f3359e9e84338dc690013f20cd42e930301", 392_440),
        ("impact32.exe", "6061ef3b7401d9642f5dfdb5f2b376aa14663f6275e60a51207ad4facf2fccfb", 173_288),
        ("times32.exe", "db56595ec6ef5d3de5c24994f001f03b2a13e37cee27bc25c58f6f43e8f807ab", 661_728),
        ("trebuc32.exe", "5a690d9bb8510be1b8b4fe49f1f2319651fe51bbe54775ddddd8ef0bd07fdac9", 357_200),
        ("verdan32.exe", "c1cb61255e363166794e47664e2f21af8e3a26cb6346eb8d2ae2fa85dd5aad96", 351_992),
        ("webdin32.exe", "64595b5abc1080fba8610c5c34fab5863408e806aafe84653ca8575bed17d75a", 185_072),
    ].map { HelperFile("https://github.com/pushcx/corefonts/raw/master/\($0.0)", sha256: $0.1, size: $0.2) }

    private static let coreFontNames: [(name: String, file: String)] = [
        ("Andale Mono", "andalemo.ttf"),
        ("Arial", "arial.ttf"), ("Arial Bold", "arialbd.ttf"), ("Arial Bold Italic", "arialbi.ttf"),
        ("Arial Italic", "ariali.ttf"), ("Arial Black", "ariblk.ttf"),
        ("Comic Sans MS", "comic.ttf"), ("Comic Sans MS Bold", "comicbd.ttf"),
        ("Courier New", "cour.ttf"), ("Courier New Bold", "courbd.ttf"),
        ("Courier New Bold Italic", "courbi.ttf"), ("Courier New Italic", "couri.ttf"),
        ("Georgia", "georgia.ttf"), ("Georgia Bold", "georgiab.ttf"),
        ("Georgia Italic", "georgiai.ttf"), ("Georgia Bold Italic", "georgiaz.ttf"),
        ("Impact", "impact.ttf"),
        ("Times New Roman", "times.ttf"), ("Times New Roman Bold", "timesbd.ttf"),
        ("Times New Roman Bold Italic", "timesbi.ttf"), ("Times New Roman Italic", "timesi.ttf"),
        ("Trebuchet MS", "trebuc.ttf"), ("Trebuchet MS Bold", "trebucbd.ttf"),
        ("Trebuchet MS Bold Italic", "trebucbi.ttf"), ("Trebuchet MS Italic", "trebucit.ttf"),
        ("Verdana", "verdana.ttf"), ("Verdana Bold", "verdanab.ttf"),
        ("Verdana Italic", "verdanai.ttf"), ("Verdana Bold Italic", "verdanaz.ttf"),
        ("Webdings", "webdings.ttf"),
    ]
}

/// Downloads, verifies and installs helpers into a bottle. The caller records the helper in
/// `bottle.installedHelpers` afterwards. Runs are not logged as programs, so they never show up
/// under Recent programs.
public struct HelperInstaller {
    public enum Stage: Sendable, Equatable {
        case downloading(String, fraction: Double?)  // helper id
        case verifying(String)
        case installing(String)
    }

    public let launcher: WineLauncher
    /// Archives are cached in `<downloads>/helpers/<id>/`.
    public let downloads: URL

    public init(launcher: WineLauncher, downloads: URL = RuntimeInstaller.defaultDownloads) {
        self.launcher = launcher
        self.downloads = downloads
    }

    public func install(_ entry: HelperCatalogEntry, into bottle: Bottle,
                        progress: @escaping @Sendable (Stage) -> Void) async throws {
        let folder = downloads.appendingPathComponent("helpers/\(entry.id)", isDirectory: true)
        var archives: [URL] = []
        let total = Double(max(entry.size, 1))
        var done: Int64 = 0
        for file in entry.files {
            let archive = folder.appendingPathComponent(file.url.lastPathComponent)
            let before = Double(done)
            let share = Double(file.size)
            let id = entry.id
            try await Download.fetchVerified(file.url, sha256: file.sha256, to: archive, name: entry.title) { stage in
                switch stage {
                case .downloading(_, let fraction):
                    // One bar for the whole helper, across all of its files.
                    progress(.downloading(id, fraction: fraction.map { (before + $0 * share) / total }))
                case .verifying:
                    progress(.verifying(id))
                }
            }
            done += file.size
            archives.append(archive)
        }

        progress(.installing(entry.id))
        switch entry.kind {
        case .fonts(let names):
            try installFonts(from: archives, names: names, into: bottle, work: folder)
        case .installers(let arguments):
            for archive in archives {
                try runWine([archive.path] + arguments, in: bottle, what: archive.lastPathComponent)
            }
        case .visualCpp:
            for (archive, arch) in zip(archives, ["amd64", "x86"]) {
                try runWine([archive.path, "/install", "/quiet", "/norestart"], in: bottle, what: archive.lastPathComponent)
                let system = arch == "amd64" ? "system32" : "syswow64"
                try replaceBuiltins(from: archive, arch: arch,
                                    into: bottle.prefixPath.appendingPathComponent("drive_c/windows/\(system)"),
                                    work: folder)
            }
            let overrides = Self.visualCppDLLs.map { "\"\($0)\"=\"native,builtin\"" }.joined(separator: "\r\n")
            let reg = folder.appendingPathComponent("vcrun-overrides.reg")
            try ["REGEDIT4", "", "[HKEY_CURRENT_USER\\Software\\Wine\\DllOverrides]", overrides, ""]
                .joined(separator: "\r\n").write(to: reg, atomically: true, encoding: .utf8)
            try runWine(["regedit", "/S", Self.windowsPath(reg)], in: bottle, what: "regedit")
        case .msi(let arguments):
            for archive in archives {
                try runWine(["msiexec", "/i", Self.windowsPath(archive)] + arguments, in: bottle,
                            what: archive.lastPathComponent)
            }
        }
        // Let wineserver finish writing the registry before anything else uses the prefix.
        try launcher.waitForServer(bottle)
    }

    /// Extracts the fonts with /usr/bin/tar (libarchive reads CAB, including self-extracting
    /// CAB .exe files), copies them into `C:\windows\Fonts` and registers them.
    private func installFonts(from archives: [URL], names: [(name: String, file: String)],
                              into bottle: Bottle, work: URL) throws {
        let fm = FileManager.default
        let extract = work.appendingPathComponent("extract", isDirectory: true)
        try? fm.removeItem(at: extract)
        defer { try? fm.removeItem(at: extract) }
        let fonts = bottle.prefixPath.appendingPathComponent("drive_c/windows/Fonts", isDirectory: true)
        try fm.createDirectory(at: fonts, withIntermediateDirectories: true)

        var found = Set<String>()
        for (index, archive) in archives.enumerated() {
            let into = extract.appendingPathComponent("\(index)", isDirectory: true)
            try fm.createDirectory(at: into, withIntermediateDirectories: true)
            try Self.run("/usr/bin/tar", ["-xf", archive.path, "-C", into.path], what: archive.lastPathComponent)
            // The archives mix Arial.TTF and cour.ttf; Windows file names are matched lowercase.
            for name in try fm.contentsOfDirectory(atPath: into.path) where name.lowercased().hasSuffix(".ttf") {
                let lower = name.lowercased()
                let target = fonts.appendingPathComponent(lower)
                try? fm.removeItem(at: target)
                try fm.copyItem(at: into.appendingPathComponent(name), to: target)
                found.insert(lower)
            }
        }
        let missing = names.map(\.file).filter { !found.contains($0) }
        guard missing.isEmpty else {
            throw VinumError.helperFailed("the font archives did not contain \(missing.joined(separator: ", "))")
        }

        let reg = work.appendingPathComponent("fonts.reg")
        try Self.fontRegistry(names).write(to: reg, atomically: true, encoding: .utf8)
        try runWine(["regedit", "/S", Self.windowsPath(reg)], in: bottle, what: "regedit")
    }

    /// The Visual C++ runtime DLLs that replace Wine's builtins.
    static let visualCppDLLs = ["concrt140", "msvcp140", "msvcp140_1", "msvcp140_2", "msvcp140_atomic_wait",
                                "msvcp140_codecvt_ids", "vcruntime140", "vcruntime140_1"]

    /// Copies the runtime DLLs out of a Visual C++ bundle. The bundle (a WiX Burn exe) carries its
    /// payloads in an attached CAB; one payload is itself a CAB of `<name>.dll_<arch>` files.
    private func replaceBuiltins(from bundle: URL, arch: String, into system: URL, work: URL) throws {
        let fm = FileManager.default
        let scratch = work.appendingPathComponent("vc-\(arch)", isDirectory: true)
        try? fm.removeItem(at: scratch)
        try fm.createDirectory(at: scratch, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: scratch) }

        let data = try Data(contentsOf: bundle)
        let signature = Data("MSCF\0\0\0\0".utf8)
        var search = data.startIndex
        while let found = data.range(of: signature, in: search..<data.endIndex) {
            search = found.upperBound
            let container = scratch.appendingPathComponent("container.cab")
            try data[found.lowerBound...].write(to: container)
            let payloads = scratch.appendingPathComponent("payloads", isDirectory: true)
            try? fm.removeItem(at: payloads)
            try fm.createDirectory(at: payloads, withIntermediateDirectories: true)
            guard (try? Self.run("/usr/bin/tar", ["-xf", container.path, "-C", payloads.path], what: "bundle")) != nil else {
                continue
            }
            for name in (try? fm.contentsOfDirectory(atPath: payloads.path)) ?? [] {
                let files = scratch.appendingPathComponent("files-\(name)", isDirectory: true)
                try fm.createDirectory(at: files, withIntermediateDirectories: true)
                guard (try? Self.run("/usr/bin/tar", ["-xf", payloads.appendingPathComponent(name).path, "-C", files.path],
                                     what: name)) != nil,
                      fm.fileExists(atPath: files.appendingPathComponent("msvcp140.dll_\(arch)").path) else { continue }
                for dll in Self.visualCppDLLs {
                    let source = files.appendingPathComponent("\(dll).dll_\(arch)")
                    guard fm.fileExists(atPath: source.path) else { continue }
                    let target = system.appendingPathComponent("\(dll).dll")
                    try? fm.removeItem(at: target)
                    try fm.copyItem(at: source, to: target)
                }
                return
            }
        }
        throw VinumError.helperFailed("\(bundle.lastPathComponent) has no \(arch) runtime DLLs")
    }

    /// A REGEDIT4 file registering the fonts under both keys Windows apps read.
    static func fontRegistry(_ names: [(name: String, file: String)]) -> String {
        let values = names.map { "\"\($0.name) (TrueType)\"=\"\($0.file)\"" }.joined(separator: "\r\n")
        return ["REGEDIT4", "",
                "[HKEY_LOCAL_MACHINE\\Software\\Microsoft\\Windows NT\\CurrentVersion\\Fonts]", values, "",
                "[HKEY_LOCAL_MACHINE\\Software\\Microsoft\\Windows\\CurrentVersion\\Fonts]", values, ""]
            .joined(separator: "\r\n")
    }

    /// The same file seen from Windows: Wine maps `Z:` to the Mac's `/`.
    static func windowsPath(_ url: URL) -> String {
        "Z:" + url.path.replacingOccurrences(of: "/", with: "\\")
    }

    private func runWine(_ arguments: [String], in bottle: Bottle, what: String) throws {
        let process = launcher.makeProcess(for: bottle, arguments: arguments)
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        // 1638: a newer version is already installed. 3010: installed, restart required.
        guard [0, 1638, 3010].contains(process.terminationStatus) else {
            throw VinumError.helperFailed("\(what) exited with status \(process.terminationStatus)")
        }
    }

    private static func run(_ tool: String, _ arguments: [String], what: String) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        let errors = Pipe()
        process.standardError = errors
        process.standardOutput = FileHandle.nullDevice
        try process.run()
        let message = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw VinumError.helperFailed("could not unpack \(what): \(message)")
        }
    }
}
