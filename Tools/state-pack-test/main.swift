import Foundation
// Every stream has to unpack, whether or not the system's own unpacker takes it.
var failed = 0
let folder = URL(fileURLWithPath: CommandLine.arguments[1])
for file in try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).sorted(by: { $0.path < $1.path }) where file.pathExtension == "packed" {
    let packed = try Data(contentsOf: file), raw = try Data(contentsOf: file.deletingPathExtension().appendingPathExtension("raw"))
    let name = file.deletingPathExtension().lastPathComponent
    let system = (try? (packed as NSData).decompressed(using: .lz4) as Data) == raw
    let ours = AppleLZ4.unpack(packed) == raw
    if !ours { failed += 1 }
    print(ours ? "ok   " : "FAIL ", name, "the system alone:", system ? "yes" : "no")
    // Cut short or damaged: refused, never half a state.
    if AppleLZ4.unpack(packed.prefix(packed.count - 9)) != nil { failed += 1; print("FAIL ", name, "cut short is taken") }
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
let mine = AppleLZ4.unpack(own) == raw
print(mine ? "ok   " : "FAIL ", "one the system packed")
for bad in [Data(), Data("bv41".utf8), Data("nonsense".utf8), Data("bv4$".utf8)] where AppleLZ4.unpack(bad) != nil { failed += 1; print("FAIL  nonsense is taken") }
print(failed == 0 && mine ? "All passed" : "FAILED")
exit(failed == 0 && mine ? 0 : 1)
