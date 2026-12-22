import Foundation
// Whether the system's own unpacker takes each stream, as SaveStateStore.read asks it to.
let folder = URL(fileURLWithPath: CommandLine.arguments[1])
for file in try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).sorted(by: { $0.path < $1.path }) where file.pathExtension == "packed" {
    let packed = try Data(contentsOf: file), raw = try Data(contentsOf: file.deletingPathExtension().appendingPathExtension("raw"))
    let name = file.deletingPathExtension().lastPathComponent
    do {
        let out = try (packed as NSData).decompressed(using: .lz4) as Data
        print("ok   ", name, out == raw ? "same" : "DIFFERENT \(out.count) of \(raw.count)")
    } catch { print("FAIL ", name, error) }
}
let raw = try Data(contentsOf: folder.appendingPathComponent("state-1m.raw"))
let own = try (raw as NSData).compressed(using: .lz4) as Data
var at = 0, sizes: [String: Int] = [:]
while at + 8 <= own.count, own[at + 3] != 0x24 {
    let packed = own[at + 3] == 0x31
    let size = own[(at + 4)..<(at + 8)].reversed().reduce(0) { $0 << 8 | Int($1) }
    sizes[(packed ? "packed " : "plain ") + "\(size)", default: 0] += 1
    at += packed ? 12 + own[(at + 8)..<(at + 12)].reversed().reduce(0) { $0 << 8 | Int($1) } : 8 + size
}
print("the system's own blocks:", sizes.sorted { $0.value > $1.value }.prefix(6).map { "\($0.key) x\($0.value)" })
