import Foundation
let fm = FileManager.default
let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
try fm.createDirectory(at: dir, withIntermediateDirectories: true)
defer { try? fm.removeItem(at: dir) }
func demand(_ truth: Bool, _ message: String) { if !truth { fatalError(message) } }
func makeGame(_ folder: URL) throws {
    for sub in ["common/data", "pc"] { try fm.createDirectory(at: folder.appendingPathComponent(sub), withIntermediateDirectories: true) }
    var header = Data(repeating: 0, count: 80); header[0] = 77; header[1] = 90; header[60] = 64
    header.replaceSubrange(64..<70, with: [80,69,0,0,76,1])
    for name in ["GTAIV.exe", "PlayGTAIV.exe"] { try header.write(to: folder.appendingPathComponent(name)) }
}
let game = dir.appendingPathComponent("wrapper/GTAIV", isDirectory: true)
let missing = try QuaiIVFiles.locate(in: dir); demand(missing == nil, "Empty folder")
try makeGame(game)
let install = try QuaiIVFiles.locate(in: dir); demand(install?.program.lastPathComponent == "PlayGTAIV.exe", "Official launcher must take precedence")
try fm.removeItem(at: game.appendingPathComponent("PlayGTAIV.exe"))
let classic = try QuaiIVFiles.locate(in: dir); demand(classic?.program.lastPathComponent == "GTAIV.exe", "Classic layout")
try makeGame(dir.appendingPathComponent("second"))
do { _ = try QuaiIVFiles.locate(in: dir); fatalError("Ambiguous game accepted") } catch QuaiFileError.ambiguous { }
print("Folder detection and official launcher selection passed")
