import Compression
import Foundation

/// Unpacks Apple's LZ4 framing: blocks "bv41" (size, packed size, an LZ4 block) and "bv4-" (size, plain bytes), then "bv4$".
/// The system's own decoder takes blocks of 64 KB, which is what it writes. Kestrel Lab on Windows wrote its large save
/// states in blocks of 1 MB, and those have to open here too.
enum AppleLZ4 {
    static func unpack(_ data: Data) -> Data? {
        if let plain = try? (data as NSData).decompressed(using: .lz4) as Data, !plain.isEmpty { return plain }
        return data.withUnsafeBytes { unpackBlocks($0) }
    }

    private static func unpackBlocks(_ bytes: UnsafeRawBufferPointer) -> Data? {
        func number(at offset: Int) -> Int { Int(UInt32(littleEndian: bytes.loadUnaligned(fromByteOffset: offset, as: UInt32.self))) }
        let packed = 0x3134_7662, plain = 0x2D34_7662, end = 0x2434_7662 // "bv41", "bv4-", "bv4$"
        // Once through for the sizes, so the state gets its memory in one piece.
        var blocks: [(from: Int, length: Int, size: Int)] = []
        var at = 0, total = 0
        while true {
            guard at + 4 <= bytes.count else { return nil }
            let kind = number(at: at)
            if kind == end { break }
            let header = kind == packed ? 12 : 8
            guard kind == packed || kind == plain, at + header <= bytes.count else { return nil }
            let size = number(at: at + 4), length = kind == packed ? number(at: at + 8) : size
            // LZ4 can't do better than 255 to 1: a size beyond that is a damaged file.
            guard length <= bytes.count - at - header, size <= length * 255, total + size <= 2 << 30 else { return nil }
            blocks.append((at + header, kind == packed ? length : -1, size))
            at += header + length
            total += size
        }
        guard total > 0 else { return nil }
        var result = Data(count: total)
        let whole = result.withUnsafeMutableBytes { (out: UnsafeMutableRawBufferPointer) -> Bool in
            guard let target = out.bindMemory(to: UInt8.self).baseAddress, let source = bytes.bindMemory(to: UInt8.self).baseAddress else { return false }
            var written = 0
            for block in blocks {
                if block.length < 0 { memcpy(target + written, source + block.from, block.size) }
                else {
                    guard compression_decode_buffer(target + written, block.size, source + block.from, block.length, nil, COMPRESSION_LZ4_RAW) == block.size else { return false }
                }
                written += block.size
            }
            return true
        }
        return whole ? result : nil
    }
}
