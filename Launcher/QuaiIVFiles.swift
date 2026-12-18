// SPDX-License-Identifier: GPL-3.0-only
// Quai IV, 2026-12-18. Local installation and Files import.
import Foundation

struct QuaiInstall: Equatable {
    let folder: URL
    let program: URL
}

enum QuaiFileError: LocalizedError {
    case missing, ambiguous, alreadyInstalled, busyFolder, unsafeFolder, badProgram, tooManyFolders
    var errorDescription: String? {
        switch self {
        case .missing: return "Il manque une installation PC complète. Choisis le dossier qui contient GTAIV.exe, common/data et pc."
        case .ambiguous: return "Plusieurs installations de GTA IV ont été trouvées. Choisis directement le dossier de celle que tu veux importer."
        case .alreadyInstalled: return "GAME contient déjà une installation. Pour en changer, déplace d’abord l’ancienne dans Fichiers."
        case .busyFolder: return "Un dossier du même nom est déjà présent. Tes fichiers ont été conservés."
        case .unsafeFolder: return "Choisis un dossier de jeu distinct. Les liens symboliques et le dossier parent de l’app ne peuvent pas être importés."
        case .badProgram: return "L’exécutable est incomplet ou illisible. Vérifie la copie PC dans Fichiers."
        case .tooManyFolders: return "Ce dossier contient trop de sous-dossiers. Choisis le dossier du jeu plus précisément."
        }
    }
}

enum QuaiIVFiles {
    static let fm = FileManager.default
    static let documents = fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
    static let root = documents.appendingPathComponent("GAME", isDirectory: true)
    static let mountName = "QuaiIVGame"
    private static let folderKeys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey, .isRegularFileKey]
    private static let skip: Set<String> = ["common", "pc", "movies", "audio", "installers", "redist", "_commonredist", "support", "update"]

    static func canonical(_ u: URL) -> URL { u.resolvingSymlinksInPath().standardizedFileURL }
    static func inside(_ url: URL, _ parent: URL) -> Bool {
        let p = canonical(parent).path, u = canonical(url).path
        return u == p || u.hasPrefix(p + "/")
    }
    static func relativeWindowsPath(_ url: URL) -> String? {
        let p = canonical(root).path + "/", u = canonical(url).path
        return u.hasPrefix(p) ? mountName + "/" + String(u.dropFirst(p.count)) : nil
    }

    static func prepareRoot() throws {
        if (try? root.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == true { throw QuaiFileError.unsafeFolder }
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
    }

    // A relative link survives iOS assigning a new absolute sandbox path after an update.
    static func mount(in drive: URL) throws {
        try prepareRoot()
        try fm.createDirectory(at: drive, withIntermediateDirectories: true)
        let link = drive.appendingPathComponent(mountName)
        if let target = try? fm.destinationOfSymbolicLink(atPath: link.path) {
            guard target == "../../GAME", canonical(link).path == canonical(root).path else { throw QuaiFileError.busyFolder }
            return
        }
        if fm.fileExists(atPath: link.path) { throw QuaiFileError.busyFolder }
        try fm.createSymbolicLink(atPath: link.path, withDestinationPath: "../../GAME")
    }

    private static func directory(_ url: URL) -> Bool {
        guard let v = try? url.resourceValues(forKeys: folderKeys) else { return false }
        return v.isDirectory == true && v.isSymbolicLink != true
    }

    private static func pcExecutable(_ url: URL) throws {
        guard (try url.resourceValues(forKeys: folderKeys)).isRegularFile == true else { throw QuaiFileError.badProgram }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let dos = [UInt8](try handle.read(upToCount: 64) ?? Data())
        guard dos.count == 64, dos[0] == 77, dos[1] == 90 else { throw QuaiFileError.badProgram }
        let off = (0..<4).reduce(UInt64(0)) { $0 | UInt64(dos[60 + $1]) << (8 * $1) }
        guard (64..<16_777_216).contains(off) else { throw QuaiFileError.badProgram }
        try handle.seek(toOffset: off)
        let pe = [UInt8](try handle.read(upToCount: 6) ?? Data())
        guard pe.count == 6, Array(pe.prefix(4)) == [80, 69, 0, 0],
              ((pe[4] == 0x4c && pe[5] == 0x01) || (pe[4] == 0x64 && pe[5] == 0x86)) else { throw QuaiFileError.badProgram }
    }

    // Standard game layouts plus wrapper folders from Files or a store installation.
    // Never descend through asset trees, links, or an unbounded file-provider hierarchy.
    static func locate(in incoming: URL) throws -> QuaiInstall? {
        guard directory(incoming) else { throw QuaiFileError.unsafeFolder }
        var frontier = [incoming], found = [QuaiInstall](), count = 0
        for depth in 0...4 {
            var next = [URL]()
            for dir in frontier {
                count += 1
                guard count <= 300 else { throw QuaiFileError.tooManyFolders }
                let children = try fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: Array(folderKeys), options: [.skipsHiddenFiles])
                let files = children.filter { (try? $0.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) != true }
                func file(_ name: String) -> URL? { files.first { $0.lastPathComponent.lowercased() == name } }
                if let game = file("gtaiv.exe"), let common = file("common"), directory(common),
                   let pc = file("pc"), directory(pc),
                   try fm.contentsOfDirectory(at: common, includingPropertiesForKeys: nil).contains(where: { $0.lastPathComponent.lowercased() == "data" && directory($0) }) {
                    try pcExecutable(game)
                    let exe = file("playgtaiv.exe") ?? file("launchgtaiv.exe") ?? game
                    if exe != game { try pcExecutable(exe) }
                    found.append(QuaiInstall(folder: dir, program: exe))
                    if found.count > 1 { throw QuaiFileError.ambiguous }
                    continue
                }
                if depth < 4 {
                    next += files.filter { !skip.contains($0.lastPathComponent.lowercased()) && directory($0) }
                }
            }
            frontier = next
            if frontier.isEmpty { break }
        }
        return found.first
    }

    // Keep the original folder and previously imported data intact if a provider, copy, or validation fails.
    static func importFolder(_ source: URL) throws -> QuaiInstall {
        let access = source.startAccessingSecurityScopedResource()
        defer { if access { source.stopAccessingSecurityScopedResource() } }
        var outcome: Result<QuaiInstall, Error>?
        var coordinationError: NSError?
        NSFileCoordinator(filePresenter: nil).coordinate(readingItemAt: source, options: .withoutChanges, error: &coordinationError) { readable in
            outcome = Result { try copyCoordinated(readable) }
        }
        if let error = coordinationError { throw error }
        guard let outcome else { throw QuaiFileError.missing }
        return try outcome.get()
    }

    private static func copyCoordinated(_ source: URL) throws -> QuaiInstall {
        try prepareRoot()
        if inside(source, root) {
            guard let game = try locate(in: root) else { throw QuaiFileError.missing }
            return game
        }
        guard !inside(root, source), directory(source) else { throw QuaiFileError.unsafeFolder }
        guard try locate(in: root) == nil else { throw QuaiFileError.alreadyInstalled }
        guard try locate(in: source) != nil else { throw QuaiFileError.missing }
        let stage = try fm.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: root, create: true)
        defer { try? fm.removeItem(at: stage) }
        guard !inside(stage, source) else { throw QuaiFileError.unsafeFolder }
        let payload = stage.appendingPathComponent("Installation", isDirectory: true)
        // A plain recursive copy could import links from outside GAME. Check every item under the coordinated read.
        var walkError: Error?
        guard let walk = fm.enumerator(at: source, includingPropertiesForKeys: Array(folderKeys), options: [], errorHandler: { _, error in walkError = error; return false }) else { throw QuaiFileError.unsafeFolder }
        for case let url as URL in walk {
            let v = try url.resourceValues(forKeys: folderKeys)
            guard v.isSymbolicLink != true, v.isDirectory == true || v.isRegularFile == true else { throw QuaiFileError.unsafeFolder }
        }
        if let walkError { throw walkError }
        try fm.copyItem(at: source, to: payload)
        guard let copied = try locate(in: payload) else { throw QuaiFileError.missing }
        let dest = root.appendingPathComponent("Installation", isDirectory: true)
        var writeError: NSError?, move: Result<Void, Error>?
        NSFileCoordinator(filePresenter: nil).coordinate(writingItemAt: root, options: .forMerging, error: &writeError) { rootURL in
            move = Result {
                guard try locate(in: rootURL) == nil else { throw QuaiFileError.alreadyInstalled }
                let destination = rootURL.appendingPathComponent("Installation", isDirectory: true)
                guard !fm.fileExists(atPath: destination.path) else { throw QuaiFileError.busyFolder }
                try fm.moveItem(at: payload, to: destination)
            }
        }
        if let writeError { throw writeError }
        guard let move else { throw QuaiFileError.busyFolder }
        try move.get()
        let prefix = payload.standardizedFileURL.path + "/"
        let member = String(copied.program.standardizedFileURL.path.dropFirst(prefix.count))
        let program = dest.appendingPathComponent(member)
        return QuaiInstall(folder: program.deletingLastPathComponent(), program: program)
    }
}
