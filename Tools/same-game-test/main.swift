// The same cases as the Android app's SameGameTest.kt. Run: Tools/test_same_game.sh
import Foundation

var failures = 0
func check(_ passed: Bool, _ what: String) {
    print(passed ? "ok  " : "FAIL", what)
    if !passed { failures += 1 }
}
func name(_ file: String, known: String? = nil, title: String? = nil, custom: String? = nil, disc: Int? = nil) -> SameGame.Name {
    let stem = (file as NSString).deletingPathExtension
    let full = known ?? stem
    let clean = full.replacingOccurrences(of: #"\s*[\(\[][^\)\]]*[\)\]]"#, with: "", options: .regularExpression).replacingOccurrences(of: "_", with: " ")
    return SameGame.name(title: title ?? clean, custom: custom, full: full, disc: disc)
}
func found(_ here: SameGame.Name, _ new: SameGame.Name, on system: String = "snes") -> Bool {
    var index = SameGame.Index()
    index.add(here, system: "snes", shown: "x", inLibrary: true)
    return index.find(new, system: system) != nil
}
func same(_ one: String, _ other: String) { check(found(name(one), name(other)) && found(name(other), name(one)), "\(one) = \(other)") }
func apart(_ one: String, _ other: String) { check(!found(name(one), name(other)) && !found(name(other), name(one)), "\(one) is not \(other)") }

same("Kestrel Quest.sfc", "kestrel_quest.smc")
same("Legend of Kestrel, The (USA).sfc", "The Legend of Kestrel.sfc")
same("Legend of Kestrel, The - Wings (USA).sfc", "Legend of Kestrel - Wings.sfc")
same("Pok\u{e9} Kestrel.sfc", "Poke Kestrel.sfc")
same("Moss & Stone.sfc", "Moss and Stone.sfc")
same("Kestrel Quest.sfc", "Kestrel Quest (1).sfc")
same("Kestrel Quest.sfc", "Kestrel Quest - Copy.sfc")
same("Kestrel Quest.nkit.iso", "Kestrel Quest (USA).rvz")

same("Kestrel Quest (USA).sfc", "Kestrel Quest (Europe) (En,Fr,De) (Rev 1).sfc")
same("Kestrel Quest (U) [!].sfc", "Kestrel Quest (Japan) (v1.1).sfc")
same("Kestrel Quest (USA, Europe).sfc", "Kestrel Quest (E) (M5) [a1].sfc")
same("Kestrel Quest (USA).iso", "Kestrel Quest (USA) (Greatest Hits) [SLUS-00594].chd")
same("Kestrel Quest.nsp", "Kestrel Quest [0100ABCD12345000][v0].nsp")
same("Kestrel Quest [RMCE01].wbfs", "Kestrel Quest [RMCP01].rvz")

apart("Kestrel Quest (USA).sfc", "Kestrel Quest (Hack).sfc")
apart("Kestrel Quest (USA).sfc", "Kestrel Quest (USA) [T+Spa].sfc")
apart("Kestrel Quest (USA).sfc", "Kestrel Quest (USA) (Beta).sfc")
apart("Kestrel Quest (Disc 1).cue", "Kestrel Quest (Disc 2).cue")
apart("Kestrel Quest (Side A).tap", "Kestrel Quest (Side B).tap")
apart("Kestrel Quest.nsp", "Kestrel Quest [0100ABCD12345800][v65536].nsp")
apart("Kestrel Quest.sfc", "Kestrel Quest 2.sfc")
apart("Kestrel Fit.sfc", "Kestrel Fit+.sfc")
same("Kestrel Quest (Disc 1).cue", "Kestrel Quest.chd")
same("Kestrel Quest (Disc 2).cue", "Kestrel Quest (Europe) (Disc 2 of 3).chd")

check(!found(name("Kestrel Quest.sfc"), name("Kestrel Quest.md"), on: "genesis"), "another console's game is another")
for file in ["disc.gdi", "EBOOT.PBP", "game1.iso"] { apart(file, file) }
check(found(name("disc.gdi", known: "Kestrel Quest (USA)"), name("Kestrel Quest (Japan).chd")), "disc.gdi once recognised")

let here = name("kq_final.sfc", known: "Kestrel Quest, The (USA)")
check(found(here, name("zz07.sfc", known: "Kestrel Quest, The (Europe)")), "recognised, another region")
check(found(here, name("Kestrel Quest (Japan).sfc")), "recognised, and named")
check(!found(here, name("kq_final.sfc", known: "Comet Run (USA)")), "the same file name, another game")
check(found(name("kq_final.sfc", known: "Kestrel Quest, The (USA)", custom: "My Quest"), name("My Quest.sfc")), "the player's own name")

// A GameCube disc says its own number, whatever its file is called.
check(!found(name("Kestrel Quest.iso", disc: 1), name("Kestrel Quest b.iso", known: "Kestrel Quest (USA)", disc: 2)), "disc 2 by its header")
check(found(name("Kestrel Quest.iso", disc: 1), name("Kestrel Quest (USA) (Disc 1).rvz", disc: 1)), "disc 1 by its header")
// Arcade sets of one game each have their own name.
apart("Comet Run (World 920313).zip", "Comet Run (Japan 920322).zip")
same("Comet Run (World 920313).zip", "Comet Run (World 920313).7z")

check(SameGame.plain("The Kestrel: Quest!") == "kestrelquest", "plain name")
check(SameGame.plain("\u{304c}") == "\u{304c}", "the marks that make one kana another stay")
check(SameGame.plain("???") == nil, "a name without letters")

var big = SameGame.Index()
let start = Date()
for number in 0..<3000 { big.add(name("Kestrel Quest \(number) (USA) (En,Fr) (Rev 1).sfc"), system: "snes", shown: "", inLibrary: true) }
let took = Date().timeIntervalSince(start)
check(took < 3, String(format: "3000 names in %.2f s", took))

print(failures == 0 ? "All passed" : "\(failures) failed")
exit(failures == 0 ? 0 : 1)
