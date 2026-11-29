import CoreGraphics
import Darwin
import Foundation
import ImageIO

/// Reads the icon out of a Windows executable (PE32 or PE32+) and turns it into macOS icon files.
///
/// Everything here works on untrusted bytes: every read is bounds-checked and malformed input
/// yields nil. Offsets are kept as `Int` (64-bit), and only a few 32-bit values are ever added
/// together, so the arithmetic cannot overflow.
public enum PEIcon {
    /// The exe's first icon group (RT_GROUP_ICON) rebuilt as .ico file bytes, or nil.
    public static func icoData(fromExecutable url: URL) -> Data? {
        guard let entries = iconEntries(fromExecutable: url) else { return nil }
        return makeICO(entries)
    }

    /// The largest decodable image in that icon, or nil.
    public static func largestImage(fromExecutable url: URL) -> CGImage? {
        decodedImages(fromExecutable: url).last
    }

    /// Writes an .icns to `destination` via /usr/bin/iconutil. Returns false (and writes nothing)
    /// when the exe has no usable icon.
    @discardableResult
    public static func writeICNS(fromExecutable url: URL, to destination: URL) -> Bool {
        let images = decodedImages(fromExecutable: url)
        guard let largest = images.last else { return false }
        let fm = FileManager.default
        let work = fm.temporaryDirectory.appendingPathComponent("vinum-icon-\(UUID().uuidString)", isDirectory: true)
        let iconset = work.appendingPathComponent("icon.iconset", isDirectory: true)
        let output = work.appendingPathComponent("icon.icns")
        defer { try? fm.removeItem(at: work) }
        do { try fm.createDirectory(at: iconset, withIntermediateDirectories: true) } catch { return false }

        for slot in iconsetSlots {
            // icon_16x16 and icon_32x32 are always written so iconutil accepts the set.
            guard slot.pixels <= largest.width * 2 || slot.required else { continue }
            // Scale from the smallest source that is at least as large, else from the largest.
            let source = images.first { $0.width >= slot.pixels } ?? largest
            guard let scaled = scale(source, to: slot.pixels),
                  writePNG(scaled, to: iconset.appendingPathComponent("\(slot.name).png")) else { return false }
        }

        let iconutil = Process()
        iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
        iconutil.arguments = ["-c", "icns", iconset.path, "-o", output.path]
        iconutil.standardOutput = FileHandle.nullDevice
        iconutil.standardError = FileHandle.nullDevice
        do { try iconutil.run() } catch { return false }
        iconutil.waitUntilExit()
        guard iconutil.terminationStatus == 0, fm.fileExists(atPath: output.path) else { return false }

        // Move into place only once the .icns exists, so a failure leaves `destination` untouched.
        do {
            if fm.fileExists(atPath: destination.path) {
                _ = try fm.replaceItemAt(destination, withItemAt: output)
            } else {
                try fm.moveItem(at: output, to: destination)
            }
            return true
        } catch {
            return false
        }
    }

    // MARK: - Icon entries

    /// One image of an icon group: the GRPICONDIRENTRY header fields and its RT_ICON bytes.
    struct IconEntry {
        var width: UInt8
        var height: UInt8
        var colorCount: UInt8
        var planes: UInt16
        var bitCount: UInt16
        var image: Data
    }

    static let rtIcon: UInt32 = 3
    static let rtGroupIcon: UInt32 = 14

    /// The images of the exe's first icon group that has at least one resolvable image.
    static func iconEntries(fromExecutable url: URL) -> [IconEntry]? {
        guard let data = try? Data(contentsOf: url, options: .alwaysMapped),
              let pe = PEImage(Bytes(data)) else { return nil }
        return pe.firstIconGroup()
    }

    /// Builds an .ico file: ICONDIR, 16-byte ICONDIRENTRYs, then the image blobs.
    static func makeICO(_ entries: [IconEntry]) -> Data? {
        guard !entries.isEmpty, entries.count <= Int(UInt16.max) else { return nil }
        var out = Data()
        out.appendLE(UInt16(0))
        out.appendLE(UInt16(1))
        out.appendLE(UInt16(entries.count))
        var offset = 6 + 16 * entries.count
        for entry in entries {
            guard let size = UInt32(exactly: entry.image.count), let start = UInt32(exactly: offset) else { return nil }
            out.append(contentsOf: [entry.width, entry.height, entry.colorCount, 0])
            out.appendLE(entry.planes)
            out.appendLE(entry.bitCount)
            out.appendLE(size)
            out.appendLE(start)
            offset += entry.image.count
        }
        for entry in entries { out.append(entry.image) }
        return out
    }

    /// Every image of the icon ImageIO can decode, one per pixel width (the deepest colour depth
    /// wins), smallest first. Each entry is decoded from its own one-image .ico, so one bad entry
    /// cannot spoil the rest.
    static func decodedImages(fromExecutable url: URL) -> [CGImage] {
        guard let entries = iconEntries(fromExecutable: url) else { return [] }
        var best: [Int: (bitCount: UInt16, image: CGImage)] = [:]
        for entry in entries {
            guard let ico = makeICO([entry]),
                  let source = CGImageSourceCreateWithData(ico as CFData, nil),
                  CGImageSourceGetCount(source) > 0,
                  let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
                  image.width > 0, image.height > 0 else { continue }
            if let current = best[image.width], current.bitCount >= entry.bitCount { continue }
            best[image.width] = (entry.bitCount, image)
        }
        return best.keys.sorted().compactMap { best[$0]?.image }
    }

    // MARK: - .iconset

    /// The standard .iconset file names and their pixel sizes.
    static let iconsetSlots: [(name: String, pixels: Int, required: Bool)] = [
        ("icon_16x16", 16, true), ("icon_16x16@2x", 32, false),
        ("icon_32x32", 32, true), ("icon_32x32@2x", 64, false),
        ("icon_128x128", 128, false), ("icon_128x128@2x", 256, false),
        ("icon_256x256", 256, false), ("icon_256x256@2x", 512, false),
        ("icon_512x512", 512, false), ("icon_512x512@2x", 1024, false),
    ]

    /// Draws `image` into a square RGBA bitmap of `pixels` x `pixels`, keeping its aspect ratio.
    static func scale(_ image: CGImage, to pixels: Int) -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        let side = CGFloat(pixels)
        let ratio = min(side / CGFloat(image.width), side / CGFloat(image.height))
        let w = CGFloat(image.width) * ratio, h = CGFloat(image.height) * ratio
        context.draw(image, in: CGRect(x: (side - w) / 2, y: (side - h) / 2, width: w, height: h))
        return context.makeImage()
    }

    static func pngData(_ image: CGImage) -> Data? {
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, "public.png" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return out as Data
    }

    static func writePNG(_ image: CGImage, to url: URL) -> Bool {
        guard let data = pngData(image) else { return false }
        return (try? data.write(to: url)) != nil
    }
}

// MARK: - PE parsing

/// Bounds-checked little-endian reads over a file's bytes.
struct Bytes {
    let data: Data

    init(_ data: Data) { self.data = data }

    var count: Int { data.count }

    func has(_ offset: Int, _ length: Int) -> Bool {
        offset >= 0 && length >= 0 && offset <= count && length <= count - offset
    }

    func u8(_ offset: Int) -> UInt8? {
        has(offset, 1) ? data[data.startIndex + offset] : nil
    }

    func u16(_ offset: Int) -> UInt16? {
        guard has(offset, 2) else { return nil }
        let i = data.startIndex + offset
        return UInt16(data[i]) | UInt16(data[i + 1]) << 8
    }

    func u32(_ offset: Int) -> UInt32? {
        guard has(offset, 4) else { return nil }
        let i = data.startIndex + offset
        return UInt32(data[i]) | UInt32(data[i + 1]) << 8 | UInt32(data[i + 2]) << 16 | UInt32(data[i + 3]) << 24
    }

    func slice(_ offset: Int, _ length: Int) -> Data? {
        guard has(offset, length) else { return nil }
        let i = data.startIndex + offset
        return Data(data[i..<(i + length)])
    }
}

/// The parts of a PE image needed to read its resources.
struct PEImage {
    struct Section {
        var virtualAddress: Int
        var virtualSize: Int
        var rawOffset: Int
        var rawSize: Int
    }

    /// One entry of a resource directory: an integer id (nil for string names) and its target.
    struct DirectoryEntry {
        var id: UInt32?
        var isDirectory: Bool
        var offset: Int
    }

    let bytes: Bytes
    let sections: [Section]
    let resourceRVA: Int

    init?(_ bytes: Bytes) {
        self.bytes = bytes
        guard bytes.u16(0) == 0x5A4D, let lfanew = bytes.u32(0x3C).map(Int.init),
              bytes.u32(lfanew) == 0x0000_4550 else { return nil }
        let coff = lfanew + 4
        guard let sectionCount = bytes.u16(coff + 2).map(Int.init),
              let optionalSize = bytes.u16(coff + 16).map(Int.init) else { return nil }
        let optional = coff + 20
        let directories: Int, rvaCountOffset: Int
        switch bytes.u16(optional) {
        case 0x10B: rvaCountOffset = optional + 92; directories = optional + 96
        case 0x20B: rvaCountOffset = optional + 108; directories = optional + 112
        default: return nil
        }
        // Data directory 2 is the resource table; it must lie inside the optional header.
        guard let rvaCount = bytes.u32(rvaCountOffset), rvaCount > 2,
              directories + 3 * 8 <= optional + optionalSize,
              let rva = bytes.u32(directories + 16), rva != 0,
              let size = bytes.u32(directories + 20), size != 0 else { return nil }
        resourceRVA = Int(rva)

        var sections: [Section] = []
        let table = optional + optionalSize
        for index in 0..<sectionCount {
            let header = table + index * 40
            guard let vsize = bytes.u32(header + 8), let va = bytes.u32(header + 12),
                  let rawSize = bytes.u32(header + 16), let raw = bytes.u32(header + 20) else { return nil }
            sections.append(Section(virtualAddress: Int(va), virtualSize: Int(vsize),
                                    rawOffset: Int(raw), rawSize: Int(rawSize)))
        }
        self.sections = sections
        guard fileOffset(ofRVA: resourceRVA) != nil else { return nil }
    }

    /// Maps an RVA to a file offset through the section headers, or nil if no section holds it.
    func fileOffset(ofRVA rva: Int) -> Int? {
        for section in sections {
            let extent = max(section.virtualSize, section.rawSize)
            guard rva >= section.virtualAddress, rva < section.virtualAddress + extent else { continue }
            let delta = rva - section.virtualAddress
            guard delta < section.rawSize else { return nil }
            let offset = section.rawOffset + delta
            return bytes.has(offset, 1) ? offset : nil
        }
        return nil
    }

    /// The entries of the resource directory at `offset` (relative to the resource table).
    func directory(at offset: Int) -> [DirectoryEntry]? {
        guard let base = fileOffset(ofRVA: resourceRVA + offset),
              let named = bytes.u16(base + 12), let ids = bytes.u16(base + 14) else { return nil }
        var entries: [DirectoryEntry] = []
        for index in 0..<(Int(named) + Int(ids)) {
            let entry = base + 16 + index * 8
            guard let name = bytes.u32(entry), let target = bytes.u32(entry + 4) else { return nil }
            entries.append(DirectoryEntry(id: name & 0x8000_0000 == 0 ? name : nil,
                                          isDirectory: target & 0x8000_0000 != 0,
                                          offset: Int(target & 0x7FFF_FFFF)))
        }
        return entries
    }

    /// The bytes of a resource data entry (IMAGE_RESOURCE_DATA_ENTRY) at `offset`.
    func resourceData(at offset: Int) -> Data? {
        guard let entry = fileOffset(ofRVA: resourceRVA + offset),
              let rva = bytes.u32(entry), let size = bytes.u32(entry + 4),
              let start = fileOffset(ofRVA: Int(rva)) else { return nil }
        return bytes.slice(start, Int(size))
    }

    /// The first language's data under a name/id directory entry.
    func firstLanguageData(_ nameEntry: DirectoryEntry) -> Data? {
        guard nameEntry.isDirectory, let languages = directory(at: nameEntry.offset),
              let language = languages.first(where: { !$0.isDirectory }) else { return nil }
        return resourceData(at: language.offset)
    }

    /// The name/id entries under a resource type, e.g. every RT_ICON.
    func names(ofType type: UInt32, in root: [DirectoryEntry]) -> [DirectoryEntry] {
        guard let typeEntry = root.first(where: { $0.id == type && $0.isDirectory }) else { return [] }
        return directory(at: typeEntry.offset) ?? []
    }

    /// The images of the first RT_GROUP_ICON that resolves to at least one RT_ICON.
    func firstIconGroup() -> [PEIcon.IconEntry]? {
        guard let root = directory(at: 0) else { return nil }
        let icons = names(ofType: PEIcon.rtIcon, in: root)
        for group in names(ofType: PEIcon.rtGroupIcon, in: root) {
            guard let header = firstLanguageData(group) else { continue }
            let dir = Bytes(header)
            guard dir.u16(2) == 1, let count = dir.u16(4) else { continue }
            var entries: [PEIcon.IconEntry] = []
            for index in 0..<Int(count) {
                let e = 6 + index * 14
                guard let width = dir.u8(e), let height = dir.u8(e + 1), let colors = dir.u8(e + 2),
                      let planes = dir.u16(e + 4), let bitCount = dir.u16(e + 6),
                      let id = dir.u16(e + 12) else { break }
                guard let icon = icons.first(where: { $0.id == UInt32(id) }),
                      let image = firstLanguageData(icon), !image.isEmpty else { continue }
                entries.append(PEIcon.IconEntry(width: width, height: height, colorCount: colors,
                                                planes: planes, bitCount: bitCount, image: image))
            }
            if !entries.isEmpty { return entries }
        }
        return nil
    }
}

extension Data {
    mutating func appendLE(_ value: UInt16) {
        append(contentsOf: [UInt8(value & 0xFF), UInt8(value >> 8)])
    }

    mutating func appendLE(_ value: UInt32) {
        append(contentsOf: [UInt8(value & 0xFF), UInt8((value >> 8) & 0xFF),
                            UInt8((value >> 16) & 0xFF), UInt8(value >> 24)])
    }
}

// MARK: - Self-checks

extension PEIcon {
    /// Self-checks for `vinum selftest` (no network, no Wine): build a tiny synthetic PE in
    /// memory/temp with one RT_GROUP_ICON + RT_ICON (e.g. a 32x32 PNG entry and/or a 16x16 32bpp DIB entry),
    /// and check parsing, .ico rebuild and decoding. Also check that a non-PE file and a PE without
    /// resources return nil.
    public static func selfChecks() -> [(name: String, ok: Bool)] {
        var results: [(name: String, ok: Bool)] = []
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("vinum-peicon-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: dir) }
        guard (try? fm.createDirectory(at: dir, withIntermediateDirectories: true)) != nil,
              let png = synthesizedPNG(pixels: 32) else {
            return [("PEIcon: set up synthetic icon", false)]
        }
        let dib = synthesizedDIB(pixels: 16)
        func file(_ name: String, _ data: Data) -> URL {
            let url = dir.appendingPathComponent(name)
            try? data.write(to: url)
            return url
        }

        let pe = file("icon.exe", synthesizedPE(images: [(16, dib, 32), (32, png, 32)], withResources: true))
        let ico = icoData(fromExecutable: pe)
        let icoBytes = ico.map(Bytes.init)
        results.append(("PEIcon: synthetic PE icon group parses", ico != nil))
        let entriesOK = icoBytes.map { b in
            b.u16(2) == 1 && b.u16(4) == 2 && b.u8(6) == 16 && b.u8(22) == 32
                && b.u32(6 + 12).map(Int.init) == 6 + 32
                && b.u32(22 + 12).map(Int.init) == 6 + 32 + dib.count
                && b.u32(22 + 8).map(Int.init) == png.count
                && b.count == 6 + 32 + dib.count + png.count
        } ?? false
        results.append(("PEIcon: .ico rebuild has correct entries and offsets", entriesOK))
        let decoded = decodedImages(fromExecutable: pe).map(\.width)
        results.append(("PEIcon: PNG and DIB entries decode", decoded == [16, 32]))
        results.append(("PEIcon: largest image is 32 px", largestImage(fromExecutable: pe)?.width == 32))
        let icns = dir.appendingPathComponent("icon.icns")
        results.append(("PEIcon: .icns written via iconutil",
                        writeICNS(fromExecutable: pe, to: icns) && fm.fileExists(atPath: icns.path)))

        let notPE = file("notes.exe", Data("This is not a Windows executable.".utf8))
        results.append(("PEIcon: non-PE file returns nil", icoData(fromExecutable: notPE) == nil))
        let bare = file("bare.exe", synthesizedPE(images: [(32, png, 32)], withResources: false))
        results.append(("PEIcon: PE without resources returns nil", icoData(fromExecutable: bare) == nil))
        let missing = dir.appendingPathComponent("noicon.icns")
        results.append(("PEIcon: no icon writes no .icns",
                        !writeICNS(fromExecutable: bare, to: missing) && !fm.fileExists(atPath: missing.path)))

        // Every truncation of the valid PE must parse without trapping (nil or a smaller icon).
        let full = synthesizedPE(images: [(16, dib, 32), (32, png, 32)], withResources: true)
        for length in stride(from: 0, to: full.count, by: 7) {
            _ = PEImage(Bytes(full.prefix(length)))?.firstIconGroup()
        }
        results.append(("PEIcon: truncated PEs do not crash", true))
        return results
    }

    /// A PNG of a filled circle, `pixels` wide.
    static func synthesizedPNG(pixels: Int) -> Data? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.setFillColor(CGColor(srgbRed: 0.5, green: 0.1, blue: 0.3, alpha: 1))
        context.fillEllipse(in: CGRect(x: 0, y: 0, width: pixels, height: pixels))
        return context.makeImage().flatMap(pngData)
    }

    /// A 32bpp BI_RGB icon DIB: BITMAPINFOHEADER (doubled height), BGRA pixels, then the AND mask.
    static func synthesizedDIB(pixels: Int) -> Data {
        var out = Data()
        out.appendLE(UInt32(40))
        out.appendLE(UInt32(pixels))
        out.appendLE(UInt32(pixels * 2))
        out.appendLE(UInt16(1))
        out.appendLE(UInt16(32))
        for _ in 0..<6 { out.appendLE(UInt32(0)) }
        for _ in 0..<(pixels * pixels) { out.append(contentsOf: [0x30, 0x80, 0x20, 0xFF]) }
        let maskRow = ((pixels + 31) / 32) * 4
        out.append(Data(count: maskRow * pixels))
        return out
    }

    /// A minimal PE32 file with one .rsrc section holding RT_ICON entries (ids 1...n) and one
    /// RT_GROUP_ICON (id 1) listing them. Without resources the resource directory is left empty.
    static func synthesizedPE(images: [(pixels: Int, data: Data, bitCount: UInt16)], withResources: Bool) -> Data {
        let sectionRVA = 0x1000, rawOffset = 0x200

        var group = Data()
        group.appendLE(UInt16(0))
        group.appendLE(UInt16(1))
        group.appendLE(UInt16(images.count))
        for (index, image) in images.enumerated() {
            group.append(contentsOf: [UInt8(image.pixels & 0xFF), UInt8(image.pixels & 0xFF), 0, 0])
            group.appendLE(UInt16(1))
            group.appendLE(image.bitCount)
            group.appendLE(UInt32(image.data.count))
            group.appendLE(UInt16(index + 1))
        }
        // Resource types in id order: RT_ICON (3) then RT_GROUP_ICON (14), each name with one language.
        let types: [(id: UInt32, items: [(id: UInt32, data: Data)])] = [
            (PEIcon.rtIcon, images.enumerated().map { (UInt32($0.offset + 1), $0.element.data) }),
            (PEIcon.rtGroupIcon, [(1, group)]),
        ]
        let leaves = types.flatMap(\.items)
        let rootSize = 16 + 8 * types.count
        let typeDirsSize = types.reduce(0) { $0 + 16 + 8 * $1.items.count }
        let languageDirsSize = leaves.count * (16 + 8)
        let dataEntriesOffset = rootSize + typeDirsSize + languageDirsSize
        var blobOffset = dataEntriesOffset + 16 * leaves.count

        func directoryHeader(_ ids: Int) -> Data {
            var d = Data(count: 12)
            d.appendLE(UInt16(0))
            d.appendLE(UInt16(ids))
            return d
        }
        var rsrc = directoryHeader(types.count)
        var typeDirOffset = rootSize
        for type in types {
            rsrc.appendLE(type.id)
            rsrc.appendLE(UInt32(typeDirOffset) | 0x8000_0000)
            typeDirOffset += 16 + 8 * type.items.count
        }
        var languageDirOffset = rootSize + typeDirsSize
        for type in types {
            rsrc.append(directoryHeader(type.items.count))
            for item in type.items {
                rsrc.appendLE(item.id)
                rsrc.appendLE(UInt32(languageDirOffset) | 0x8000_0000)
                languageDirOffset += 24
            }
        }
        for index in leaves.indices {
            rsrc.append(directoryHeader(1))
            rsrc.appendLE(UInt32(0x409))
            rsrc.appendLE(UInt32(dataEntriesOffset + 16 * index))
        }
        var blobs = Data()
        for leaf in leaves {
            while blobOffset % 4 != 0 { blobOffset += 1 }
            rsrc.appendLE(UInt32(sectionRVA + blobOffset))
            rsrc.appendLE(UInt32(leaf.data.count))
            rsrc.appendLE(UInt32(0))
            rsrc.appendLE(UInt32(0))
            blobOffset += leaf.data.count
        }
        for leaf in leaves {
            while (dataEntriesOffset + 16 * leaves.count + blobs.count) % 4 != 0 { blobs.append(0) }
            blobs.append(leaf.data)
        }
        rsrc.append(blobs)
        while rsrc.count % 0x200 != 0 { rsrc.append(0) }

        var pe = Data(count: 0x40)
        pe[0] = 0x4D; pe[1] = 0x5A; pe[0x3C] = 0x40
        pe.append(contentsOf: Array("PE".utf8) + [0, 0])
        pe.appendLE(UInt16(0x14C))       // Machine: i386
        pe.appendLE(UInt16(1))           // NumberOfSections
        pe.append(Data(count: 12))
        pe.appendLE(UInt16(224))         // SizeOfOptionalHeader
        pe.appendLE(UInt16(0x0102))      // Characteristics
        var optional = Data(count: 224)
        optional[0] = 0x0B; optional[1] = 0x01
        optional[92] = 16                // NumberOfRvaAndSizes
        if withResources {
            var directory = Data()
            directory.appendLE(UInt32(sectionRVA))
            directory.appendLE(UInt32(rsrc.count))
            optional.replaceSubrange(112..<120, with: directory)
        }
        pe.append(optional)
        pe.append(contentsOf: Array(".rsrc".utf8) + [0, 0, 0])
        pe.appendLE(UInt32(rsrc.count))  // VirtualSize
        pe.appendLE(UInt32(sectionRVA))
        pe.appendLE(UInt32(rsrc.count))  // SizeOfRawData
        pe.appendLE(UInt32(rawOffset))
        pe.append(Data(count: 16))
        pe.append(Data(count: rawOffset - pe.count))
        pe.append(rsrc)
        return pe
    }
}
