// Checks FloppyDiskSet on a Mac with blank files: which names make one game, and that a disk added later joins it.
// Run: Tools/test_floppy_disks.sh
import Foundation

enum GameSystem: String {
    case appleII, dos, nes
    var isComputer: Bool { self != .nes }
}
enum RomIdentifier {
    static let coreExtensions: [GameSystem: Set<String>] = [.appleII: ["do", "dsk", "m3u"], .dos: ["m3u"], .nes: ["nes"]]
}
extension String { var localized: String { self } }
struct StagedGame {
    let id = UUID()
    var title: String
    let originalName: String
    var system: GameSystem
    let primary: URL
    let extras: [URL]
    var root: URL? = nil
    let sizeBytes: Int64
    let source: String
    var isDuplicate: Bool
    var include: Bool
}

let fm = FileManager.default
let root = fm.temporaryDirectory.appendingPathComponent("floppy-test-" + UUID().uuidString, isDirectory: true)
defer { try? fm.removeItem(at: root) }
var failures = 0
func check(_ ok: Bool, _ what: String) { print(ok ? "ok   \(what)" : "FAIL \(what)"); if !ok { failures += 1 } }
func disk(_ name: String, _ text: String, in folder: String = UUID().uuidString) throws -> URL {
    let place = root.appendingPathComponent(folder, isDirectory: true)
    try fm.createDirectory(at: place, withIntermediateDirectories: true)
    let file = place.appendingPathComponent(name)
    try Data(text.utf8).write(to: file)
    return file
}
func holder(_ file: URL, _ title: String = "Game") -> FloppyDiskSet.Holder {
    .init(id: UUID(), title: title, system: .appleII, file: file)
}
func name(_ fit: FloppyDiskSet.Fit) -> String {
    switch fit {
    case .notADisk: "notADisk"
    case .alone: "alone"
    case .present: "present"
    case .joins(let h): "joins " + h.title
    }
}
func fit(_ file: URL, _ holders: [FloppyDiskSet.Holder]) -> String { name(FloppyDiskSet.fit(file, system: .appleII, among: holders)) }
func lines(_ file: URL) -> [String] { ((try? String(contentsOf: file, encoding: .utf8)) ?? "").split(separator: "\n").map(String.init) }

let stem = "Wheel (1988)(Maker)"
let a = try disk(stem + "(Side A).do", "AAAA"), b = try disk(stem + "(Side B).do", "BBBB")

check(fit(b, []) == "alone", "a side on its own")
check(fit(b, [holder(b)]) == "present", "the same side again")
check(fit(a, [holder(b, "B")]) == "joins B", "the other side joins")
check(fit(try disk("Other (Side A).do", "x"), [holder(b)]) == "alone", "another game's side stays apart")
check(fit(try disk("Plain.do", "x"), [holder(b)]) == "notADisk", "a name without a disk")
check(fit(try disk(stem + "(Side A).dsk", "x"), [holder(b)]) == "alone", "another kind of file stays apart")
check(name(FloppyDiskSet.fit(a, system: .dos, among: [holder(b)])) == "notADisk", "DOS games are not disk sets")

// Side B is in the library; side A arrives and goes first.
let first = try FloppyDiskSet.join(a, to: b, system: .appleII)
let list = b.deletingLastPathComponent().appendingPathComponent(first.fileName)
check(first.fileName == stem + ".m3u", "playlist is named after the game: \(first.fileName)")
check(lines(list) == [a.lastPathComponent, b.lastPathComponent], "side A is first")
check((try? String(contentsOf: b, encoding: .utf8)) == "BBBB", "side B is untouched")
check(first.sizeBytes == Int64(8 + (try Data(contentsOf: list)).count), "size counts both disks")
check(fit(a, [holder(list)]) == "present" && fit(b, [holder(list)]) == "present", "both sides are now present")

// A whole set (both sides in one archive) meets a library that has one side.
let parts = [b, a].map { StagedGame(title: "Wheel", originalName: "Wheel", system: .appleII, primary: $0, extras: [], sizeBytes: 4,
                                    source: "Wheel.zip", isDuplicate: false, include: true) }
let set = FloppyDiskSet.combine(parts, in: root)
check(set.count == 1 && set[0].primary.pathExtension == "m3u", "one archive makes one game")
check(lines(set[0].primary) == [a.lastPathComponent, b.lastPathComponent], "its side A is first")
check(fit(set[0].primary, [holder(list)]) == "present", "a set that is all here")
let lone = try disk(b.lastPathComponent, "BBBB")
check(fit(set[0].primary, [holder(lone, "Lone")]) == "joins Lone", "a set joins the side that is here")
let second = try FloppyDiskSet.join(set[0].primary, to: lone, system: .appleII)
check(lines(lone.deletingLastPathComponent().appendingPathComponent(second.fileName)) == [a.lastPathComponent, b.lastPathComponent], "and completes it")

// Disk 3 joins a playlist of two.
for n in 1...2 { _ = try disk("Quest (Disk \(n) of 3).dsk", "\(n)", in: "quest") }
let quest = try disk("Quest.m3u", "Quest (Disk 1 of 3).dsk\nQuest (Disk 2 of 3).dsk\n", in: "quest")
let third = try disk("Quest (Disk 3 of 3).dsk", "3")
check(fit(third, [holder(quest, "Quest")]) == "joins Quest", "disk 3 joins disks 1 and 2")
check(try FloppyDiskSet.join(third, to: quest, system: .appleII).fileName == "Quest.m3u" && lines(quest).count == 3, "the same playlist grows")

// Sides that were separate games: side A's takes the rest.
check(fit(set[0].primary, [holder(try disk(b.lastPathComponent, "B"), "B"), holder(try disk(a.lastPathComponent, "A"), "A")]) == "joins A", "separate sides")

// A playlist with labels is left as its maker wrote it, and a failed join changes nothing.
_ = try disk("Tale (Disk 1).dsk", "1", in: "tale")
let tale = try disk("Tale.m3u", "#LABEL:Start\nTale (Disk 1).dsk\n", in: "tale")
check(fit(try disk("Tale (Disk 2).dsk", "2"), [holder(tale)]) == "alone", "a labelled playlist is left alone")
let blocked = try disk(b.lastPathComponent, "BBBB", in: "blocked")
_ = try disk(stem + ".m3u", "in the way", in: "blocked")
check((try? FloppyDiskSet.join(a, to: blocked, system: .appleII)) == nil, "a name in the way stops it")
check(try fm.contentsOfDirectory(atPath: blocked.deletingLastPathComponent().path).count == 2, "and leaves the folder as it was")

print(failures == 0 ? "All passed" : "\(failures) failed")
exit(failures == 0 ? 0 : 1)
