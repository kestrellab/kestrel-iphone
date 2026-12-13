import CommonCrypto
import Foundation

// Adding an update or DLC package from a game's page (`GameAddOnsView`), and reading a package's title ID when its
// name and ticket don't give it. Installing goes through the same `installUpdate` and `installAddOn` as Add games.

extension SwitchPackage {
    /// The entries of a PFS0 container: name, and the offset (from the file's start) and size of its data.
    static func packageEntries(_ url: URL) -> [(name: String, offset: UInt64, size: UInt64)] {
        guard let file = try? FileHandle(forReadingFrom: url) else { return [] }
        defer { try? file.close() }
        guard let header = try? file.read(upToCount: 16), header.count == 16,
              header.prefix(4) == Data("PFS0".utf8) else { return [] }
        func u32(_ data: Data, _ at: Int) -> Int {
            data.subdata(in: at..<at + 4).withUnsafeBytes { Int(UInt32(littleEndian: $0.loadUnaligned(as: UInt32.self))) }
        }
        func u64(_ data: Data, _ at: Int) -> UInt64 {
            data.subdata(in: at..<at + 8).withUnsafeBytes { UInt64(littleEndian: $0.loadUnaligned(as: UInt64.self)) }
        }
        let count = u32(header, 4), tableSize = u32(header, 8)
        guard count > 0, count < 4096, tableSize < 1 << 20,
              let body = try? file.read(upToCount: count * 24 + tableSize), body.count == count * 24 + tableSize else { return [] }
        let table = body.subdata(in: count * 24..<body.count)
        let dataStart = UInt64(16 + count * 24 + tableSize)
        return (0..<count).compactMap { index -> (name: String, offset: UInt64, size: UInt64)? in
            let start = u32(body, index * 24 + 16)
            guard start < table.count else { return nil }
            let end = table[start...].firstIndex(of: 0) ?? table.endIndex
            guard let name = String(data: table.subdata(in: start..<end), encoding: .utf8) else { return nil }
            let (offset, overflow) = dataStart.addingReportingOverflow(u64(body, index * 24))
            return overflow ? nil : (name: name, offset: offset, size: u64(body, index * 24 + 8))
        }
    }

    /// The package's own title ID in a cnmt.xml that some dump tools add: the first `<Id>`, checked against `<Type>`
    /// (Application, Patch or AddOnContent) when that is there.
    static func titleID(inContentMetaXML xml: String) -> UInt64? {
        guard let hex = firstCapture(#"<Id>\s*(?:0x)?([0-9A-Fa-f]{16})\s*</Id>"#, in: xml),
              let id = UInt64(hex, radix: 16), id != 0 else { return nil }
        if let type = firstCapture(#"<Type>\s*([A-Za-z]+)\s*</Type>"#, in: xml) {
            let expected: Kind?
            switch type.lowercased() {
            case "application": expected = .game
            case "patch": expected = .update(base: id & ~0x1FFF)
            case "addoncontent": expected = .addOn(base: id & ~0x1FFF)
            default: expected = nil
            }
            guard expected == nil || expected == kind(forTitleID: id) else { return nil }
        }
        return id
    }

    /// Everything that can say which title a package is, in order: its name and ticket (`titleID(of:)`), a cnmt.xml
    /// inside it, then the header of its meta archive read with the player's own keys (`SwitchNCAHeader`).
    static func readableTitleID(of url: URL, keysURL: URL = SwitchCore.keysURL) -> UInt64? {
        if let id = titleID(of: url) { return id }
        guard url.pathExtension.lowercased() == "nsp" else { return nil }
        let entries = packageEntries(url)
        if let xml = entries.first(where: { $0.name.lowercased().hasSuffix(".cnmt.xml") }), xml.size > 0, xml.size < 1 << 20,
           let data = readBytes(url, offset: xml.offset, count: Int(xml.size)),
           let id = titleID(inContentMetaXML: String(decoding: data, as: UTF8.self)) {
            return id
        }
        guard let key = SwitchNCAHeader.headerKey(in: keysURL) else { return nil }
        return SwitchNCAHeader.metaTitleID(inPackage: url, headerKey: key)
    }

    // MARK: Adding from the game's page

    /// Checks that a title ID is `slot` content for the game `base`, and returns it. A game, a file for another game, and
    /// DLC given as an update (or the reverse) each get their own message.
    @discardableResult
    static func check(titleID: UInt64?, as slot: AddOnSlot, forGame base: UInt64) throws -> UInt64 {
        guard let titleID else { throw AddOnMismatch.unreadable }
        switch (kind(forTitleID: titleID), slot) {
        case (.game, _): throw AddOnMismatch.isGame(slot)
        case (.addOn, .update), (.update, .dlc): throw AddOnMismatch.wrongKind(slot)
        case (.update(let owner), .update), (.addOn(let owner), .dlc):
            guard owner == base else { throw AddOnMismatch.otherGame(slot) }
        }
        return titleID
    }

    static let packageTypeHint = "Pick an .nsp or .nsz file. A cartridge image (.xci) is a game: add it with Add games."

    /// Adds a picked .nsp or .nsz as the game's update or one of its DLC: checks it belongs to the game, copies it into
    /// Kestrel Lab's folder for the engine (an .nsz is converted on the way, as at import) and installs it. Blocks, so
    /// call it off the main thread; `progress` gets 0…1. The picked file stays where it was.
    static func add(picked: URL, as slot: AddOnSlot, forGame base: UInt64, in data: URL = SwitchCore.dataDirectory,
                    progress: @escaping (Double) -> Void) throws {
        try AddOnInstall.withPickedItem(picked) { file in
            let ext = file.pathExtension.lowercased()
            guard ext == "nsp" || ext == "nsz" else {
                if ext == "xci" || ext == "xcz" { throw AddOnMismatch.isGame(slot) }
                throw AddOnMismatch.wrongType(packageTypeHint.localized)
            }
            // A package whose name and contents don't say what it is gets another look once it is an .nsp.
            do { try check(titleID: readableTitleID(of: file), as: slot, forGame: base) } catch AddOnMismatch.unreadable {}
            let name = file.lastPathComponent
            if ext == "nsp", isComplete(file) == false {
                throw AddOnInstall.Message(String(format: "%@ is incomplete or damaged: it's shorter than its own header says. Copy it again.".localized, name))
            }
            try FileManager.default.createDirectory(at: data, withIntermediateDirectories: true)
            let staging = try AddOnInstall.stagingFolder(in: data)
            defer { try? FileManager.default.removeItem(at: staging) }
            let staged: URL
            if SwitchCompressed.isContainer(file) {
                let size: Int64
                do { size = try SwitchCompressed.convertedSize(of: file) } catch let failure as SwitchCompressed.Failure {
                    throw AddOnInstall.Message(compressedMessage(failure, name: name))
                }
                try AddOnInstall.checkSpace(size, at: data, name: name)
                staged = staging.appending(path: SwitchCompressed.convertedName(for: file))
                do { try SwitchCompressed.convert(file, to: staged) } catch let failure as SwitchCompressed.Failure {
                    if failure.kind == .noSpace {
                        throw AddOnInstall.Message(ImportSession.notEnoughSpace(name, needed: size, free: ImportSession.freeSpace(at: data) ?? 0))
                    }
                    throw AddOnInstall.Message(compressedMessage(failure, name: name))
                }
                progress(1)
            } else {
                let size = AddOnInstall.size(of: file)
                try AddOnInstall.checkSpace(size, at: data, name: name)
                staged = staging.appending(path: name)
                try AddOnInstall.copy(file, to: staged) { progress(size == 0 ? 1 : Double($0) / Double(size)) }
            }
            // The staged copy has the picked file's name, so its title ID reads the same way, now from an .nsp.
            let id = try check(titleID: readableTitleID(of: staged), as: slot, forGame: base)
            switch slot {
            case .update:
                try installUpdate(staged, base: base, in: data)
            case .dlc:
                try installAddOn(staged, titleID: id, base: base, in: data)
                var names = addOnNames(forGame: base, in: data)
                names[id] = name
                saveAddOnNames(names, forGame: base, in: data)
            }
        }
    }

    private static func compressedMessage(_ failure: SwitchCompressed.Failure, name: String) -> String {
        switch failure.kind {
        case .damaged:
            String(format: "%@: this compressed package is damaged or incomplete, so Kestrel Lab can't convert it. Copy it again.".localized, name)
        case .unsupported:
            String(format: "%@: this compressed package uses a format Kestrel Lab can't convert yet. Decompress it on a computer, then add that.".localized, name)
        case .noSpace, .cancelled, .other:
            String(format: "%@: the compressed package couldn't be converted (%@).".localized, name, failure.detail)
        }
    }

    // MARK: DLC names for the game's page

    /// The names the game's DLC files had when they were added from its page, by DLC title ID (the files themselves are
    /// renamed when installed). DLC added another way has none.
    private static func addOnNamesURL(forGame base: UInt64, in data: URL) -> URL {
        data.appending(path: "games/\(String(format: "%016llx", base))/dlc-names.json")
    }

    static func addOnNames(forGame base: UInt64, in data: URL = SwitchCore.dataDirectory) -> [UInt64: String] {
        guard let json = try? Data(contentsOf: addOnNamesURL(forGame: base, in: data)),
              let object = try? JSONSerialization.jsonObject(with: json) as? [String: String] else { return [:] }
        var names: [UInt64: String] = [:]
        for (key, value) in object { if let id = UInt64(key, radix: 16) { names[id] = value } }
        return names
    }

    private static func saveAddOnNames(_ names: [UInt64: String], forGame base: UInt64, in data: URL) {
        var object: [String: String] = [:]
        for (id, name) in names { object[String(format: "%016llx", id)] = name }
        guard let json = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys]) else { return }
        try? json.write(to: addOnNamesURL(forGame: base, in: data), options: .atomic)
    }

    /// The version in a package's name ("Game [0100…800][v196608].nsp" gives 196608).
    static func version(inName name: String) -> UInt32? {
        firstCapture(#"\[v([0-9]+)\]"#, in: name).flatMap { UInt32($0) }
    }

    /// A DLC's name for the game's page: its file name without the bracketed IDs and version, or else its title ID.
    static func displayName(ofAddOn titleID: UInt64, fileName: String?) -> String {
        let cleaned = fileName.map {
            ($0 as NSString).deletingPathExtension
                .replacingOccurrences(of: #"\[[^\]]*\]"#, with: " ", options: .regularExpression)
                .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespaces)
        } ?? ""
        return cleaned.isEmpty ? String(format: "%016llX", titleID) : cleaned
    }

    // MARK: Helpers

    fileprivate static func firstCapture(_ pattern: String, in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)), match.numberOfRanges > 1,
              let range = Range(match.range(at: 1), in: text) else { return nil }
        return String(text[range])
    }

    fileprivate static func readBytes(_ url: URL, offset: UInt64, count: Int) -> Data? {
        guard let file = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? file.close() }
        guard (try? file.seek(toOffset: offset)) != nil, let data = try? file.read(upToCount: count), data.count == count else { return nil }
        return data
    }
}

/// An archive header inside a package: 0xC00 bytes in AES-128-XTS with the console's header key and 0x200-byte sectors,
/// whose tweak is the sector number in big-endian. Only sector 1 is needed: the magic at 0x200, the content type at
/// 0x205 (1 = meta) and the title ID at 0x210. The key comes only from the keys file the player added themselves.
enum SwitchNCAHeader {
    /// `header_key` from the player's keys file: 32 bytes, the data key then the tweak key.
    static func headerKey(in keysURL: URL) -> Data? {
        guard let text = try? String(contentsOf: keysURL, encoding: .utf8) else { return nil }
        for line in text.split(whereSeparator: \.isNewline) {
            let pair = line.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            guard pair.count == 2, pair[0] == "header_key", let key = bytes(fromHex: pair[1]), key.count == 32 else { continue }
            return key
        }
        return nil
    }

    /// The title ID in the package's meta archive header ("<content id>.cnmt.nca"): the ID of the package itself. Nil
    /// when no header reads as one with this key.
    static func metaTitleID(inPackage url: URL, headerKey: Data) -> UInt64? {
        let entries = SwitchPackage.packageEntries(url).filter { $0.name.lowercased().hasSuffix(".nca") && $0.size >= 0xC00 }
        // The meta archive is named .cnmt.nca in every package; the others are tried after it in case one isn't.
        let ordered = entries.filter { $0.name.lowercased().hasSuffix(".cnmt.nca") } + entries.filter { !$0.name.lowercased().hasSuffix(".cnmt.nca") }
        guard let file = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? file.close() }
        for entry in ordered {
            guard (try? file.seek(toOffset: entry.offset + 0x200)) != nil,
                  let sector = try? file.read(upToCount: 0x200), sector.count == 0x200,
                  let plain = xts(sector, sector: 1, key: headerKey, encrypt: false) else { continue }
            let bytes = [UInt8](plain)
            guard bytes[0] == 0x4E, bytes[1] == 0x43, bytes[2] == 0x41, (0x30...0x33).contains(bytes[3]) else { continue }
            guard bytes[5] == 1 else { continue } // content type: meta
            let id = bytes[0x10..<0x18].reversed().reduce(UInt64(0)) { ($0 << 8) | UInt64($1) }
            if id != 0 { return id }
        }
        return nil
    }

    /// One sector through AES-128-XTS with a big-endian sector tweak. `data` is a whole number of 16-byte blocks.
    static func xts(_ data: Data, sector: UInt64, key: Data, encrypt: Bool) -> Data? {
        guard key.count == 32, data.count % 16 == 0 else { return nil }
        let dataKey = Data(key.prefix(16)), tweakKey = Data(key.suffix(16))
        var tweakInput = [UInt8](repeating: 0, count: 16)
        for index in 0..<8 { tweakInput[15 - index] = UInt8(truncatingIfNeeded: sector >> (8 * UInt64(index))) }
        guard let firstTweak = aes(Data(tweakInput), key: tweakKey, encrypt: true) else { return nil }
        var tweak = [UInt8](firstTweak)
        var whitened = [UInt8](data)
        var tweaks: [[UInt8]] = []
        for block in stride(from: 0, to: whitened.count, by: 16) {
            tweaks.append(tweak)
            for i in 0..<16 { whitened[block + i] ^= tweak[i] }
            // The next tweak: multiplied by x in GF(2^128), little-endian.
            var carry: UInt8 = 0
            for i in 0..<16 {
                let next = tweak[i] >> 7
                tweak[i] = (tweak[i] << 1) | carry
                carry = next
            }
            if carry != 0 { tweak[0] ^= 0x87 }
        }
        guard let processed = aes(Data(whitened), key: dataKey, encrypt: encrypt) else { return nil }
        var output = [UInt8](processed)
        for (index, blockTweak) in tweaks.enumerated() {
            for i in 0..<16 { output[index * 16 + i] ^= blockTweak[i] }
        }
        return Data(output)
    }

    /// AES-128 in ECB over whole blocks.
    private static func aes(_ data: Data, key: Data, encrypt: Bool) -> Data? {
        var output = Data(count: data.count)
        var moved = 0
        let status = output.withUnsafeMutableBytes { out in
            data.withUnsafeBytes { input in
                key.withUnsafeBytes { keyBytes in
                    CCCrypt(CCOperation(encrypt ? kCCEncrypt : kCCDecrypt), CCAlgorithm(kCCAlgorithmAES), CCOptions(kCCOptionECBMode),
                            keyBytes.baseAddress, key.count, nil, input.baseAddress, data.count, out.baseAddress, data.count, &moved)
                }
            }
        }
        return status == kCCSuccess && moved == data.count ? output : nil
    }

    private static func bytes(fromHex hex: String) -> Data? {
        let characters = Array(hex)
        guard characters.count % 2 == 0 else { return nil }
        var result: [UInt8] = []
        var index = 0
        while index < characters.count {
            guard let byte = UInt8(String(characters[index..<index + 2]), radix: 16) else { return nil }
            result.append(byte)
            index += 2
        }
        return Data(result)
    }
}
