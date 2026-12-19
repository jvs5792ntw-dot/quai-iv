// SPDX-License-Identifier: GPL-3.0-only
// Quai IV, 2026-12-18. Single-game frontend for BCD 0.1.1014.
import SwiftUI
import UniformTypeIdentifiers
import UIKit

@MainActor final class QuaiGameStore: ObservableObject {
    @Published var install: QuaiInstall?
    @Published var activity: String?
    @Published var message: String?
    private var revision = 0
    private var importing = false

    func refresh() {
        guard !importing else { return }
        revision += 1
        let ticket = revision
        Task {
            let result = await Task.detached(priority: .userInitiated) { Result { () throws -> QuaiInstall? in
                try QuaiIVFiles.prepareRoot()
                return try QuaiIVFiles.locate(in: QuaiIVFiles.root)
            } }.value
            guard ticket == revision, !importing else { return }
            switch result {
            case .success(let game): install = game
            case .failure(let error): install = nil; message = error.localizedDescription
            }
        }
    }

    private func beginImport() -> Bool {
        guard !importing else { return false }
        importing = true
        revision += 1
        activity = "Copie du dossier…"
        return true
    }
    private func finish(_ result: Result<QuaiInstall, Error>) {
        importing = false
        activity = nil
        switch result {
        case .success(let newGame): install = newGame
        case .failure(let error): message = error.localizedDescription; refresh()
        }
    }
    func choose(_ folder: URL) {
        guard beginImport() else { return }
        Task {
            let result = await Task.detached(priority: .userInitiated) { Result { try QuaiIVFiles.importFolder(folder) } }.value
            finish(result)
        }
    }
    func accept(_ items: [NSItemProvider]) -> Bool {
        let type = UTType.folder.identifier, urlType = UTType.fileURL.identifier
        guard items.count == 1, let item = items.first,
              item.hasItemConformingToTypeIdentifier(type) || item.hasItemConformingToTypeIdentifier(urlType), beginImport() else { return false }
        // The provider may discard its temporary folder when this callback returns.
        // Complete the coordinated copy inside the callback before hopping to the main actor.
        @Sendable func delivered(_ url: URL?, _ error: Error?) {
            let result: Result<QuaiInstall, Error> = Result {
                if let error { throw error }
                guard let url, url.isFileURL else { throw QuaiFileError.missing }
                return try QuaiIVFiles.importFolder(url)
            }
            Task { @MainActor in self.finish(result) }
        }
        if item.hasItemConformingToTypeIdentifier(type) {
            item.loadInPlaceFileRepresentation(forTypeIdentifier: type) { url, _, error in delivered(url, error) }
        } else {
            item.loadItem(forTypeIdentifier: urlType, options: nil) { item, error in
                let url = (item as? URL) ?? (item as? Data).flatMap { URL(dataRepresentation: $0, relativeTo: nil) }
                delivered(url, error)
            }
        }
        return true
    }
}

@MainActor struct QuaiIVHome: View {
    let play: (LibraryEntry) -> Void
    let configureJIT: () -> Void
    init(play: @escaping (LibraryEntry) -> Void, configureJIT: @escaping () -> Void) {
        self.play = play
        self.configureJIT = configureJIT
    }
    @ObservedObject private var library = LibraryModel.shared
    @StateObject private var files = QuaiGameStore()
    @Environment(\.scenePhase) private var scenePhase
    @State private var tab = Section.game
    @State private var picker = false
    @State private var hovering = false
    @State private var showComponents = false
    @State private var sidebar = true
    @AppStorage("quai.height") private var height = 720
    @AppStorage("quai.fps") private var fps = 30
    @AppStorage("quai.touch") private var touch = true
    @AppStorage("quai.hud") private var hud = false
    private let amber = Color(red: 0.98, green: 0.73, blue: 0.38)
    private let ink = Color(red: 0.055, green: 0.078, blue: 0.092)
    private let sizes = [540: 960, 720: 1280, 1080: 1920]
    private enum Section: String, CaseIterable { case game = "JEU", files = "DONNÉES", settings = "RÉGLAGES" }
    private struct Profile: Identifiable {
        let id: Int
        let title: String
        let note: String
        let height: Int
        let fps: Int
        let colors: [Color]
    }
    private let profiles: [Profile] = [
        Profile(id: 0, title: "Économie", note: "chauffe peu", height: 540, fps: 24,
                colors: [Color(red: 0.74, green: 0.62, blue: 0.40), Color(red: 0.36, green: 0.27, blue: 0.16)]),
        Profile(id: 1, title: "Équilibré", note: "le bon compromis", height: 720, fps: 30,
                colors: [Color(red: 0.55, green: 0.60, blue: 0.64), Color(red: 0.14, green: 0.18, blue: 0.22)]),
        Profile(id: 2, title: "Performance", note: "fluidité maximale", height: 720, fps: 60,
                colors: [Color(red: 0.80, green: 0.45, blue: 0.30), Color(red: 0.30, green: 0.12, blue: 0.10)])
    ]

    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width > geo.size.height && geo.size.width > 580
            ZStack {
                backdrop(geo.size)
                HStack(spacing: 0) {
                    if wide && sidebar { sidebarBar }
                    VStack(alignment: .leading, spacing: 0) {
                        topBar(wide: wide)
                        content(wide: wide)
                    }.padding(.horizontal, wide ? 20 : 16)
                }
                if hovering {
                    RoundedRectangle(cornerRadius: 18).strokeBorder(amber, style: StrokeStyle(lineWidth: 3, dash: [8, 5])).padding(6).allowsHitTesting(false)
                }
            }
        }
        .preferredColorScheme(.dark).foregroundStyle(.white).tint(amber)
        .toolbar(.hidden, for: .navigationBar)
        .onAppear { EndedSessionSurface.install(); EndedSessionSurface.hide(reason: "quai-library"); files.refresh() }
        .onChange(of: scenePhase) { _, phase in if phase == .active { files.refresh() } }
        .onDrop(of: [UTType.folder.identifier, UTType.fileURL.identifier], isTargeted: $hovering) { files.accept($0) }
        .fileImporter(isPresented: $picker, allowedContentTypes: [.folder], allowsMultipleSelection: false) { result in
            switch result {
            case .success(let urls): if let url = urls.first { files.choose(url) }
            case .failure(let error):
                let n = error as NSError
                if n.domain != NSCocoaErrorDomain || n.code != NSUserCancelledError { files.message = error.localizedDescription }
            }
        }
        .sheet(isPresented: $showComponents) { components }
        .alert("Quai IV", isPresented: Binding(get: { files.message != nil || library.error != nil }, set: { if !$0 { files.message = nil; library.error = nil } })) {
            Button("Fermer", role: .cancel) { files.message = nil; library.error = nil }
        } message: { Text(files.message ?? library.error ?? "") }
    }

    private func backdrop(_ size: CGSize) -> some View {
        ZStack {
            ink.ignoresSafeArea()
            Image("QuaiWaterfront").resizable().scaledToFill().frame(width: size.width, height: size.height).clipped().opacity(0.84).ignoresSafeArea().accessibilityHidden(true)
            LinearGradient(colors: [.black.opacity(0.40), ink.opacity(tab == .game ? 0.72 : 0.94), ink], startPoint: .top, endPoint: .bottom).ignoresSafeArea()
        }
    }

    private var sidebarBar: some View {
        VStack(spacing: 18) {
            RoundedRectangle(cornerRadius: 9).fill(amber).frame(width: 34, height: 34)
                .overlay(Text("Q").font(.system(size: 20, weight: .black, design: .rounded)).foregroundStyle(ink))
                .accessibilityHidden(true)
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.10)).frame(width: 44, height: 44)
                    .overlay(Text("IV").font(.system(size: 18, weight: .black, design: .serif)))
                Capsule().fill(amber).frame(width: 3, height: 26).offset(x: -10)
            }.accessibilityLabel("Grand Theft Auto IV")
            Spacer()
        }
        .padding(.vertical, 14).frame(width: 64).frame(maxHeight: .infinity)
        .background(Color.black.ignoresSafeArea())
    }

    private func topBar(wide: Bool) -> some View {
        HStack(alignment: .center, spacing: 0) {
            if wide {
                Button { withAnimation(.easeInOut(duration: 0.2)) { sidebar.toggle() } } label: {
                    Image(systemName: "sidebar.left").font(.title3).frame(width: 44, height: 44)
                }.buttonStyle(.plain).accessibilityLabel("Barre latérale")
            }
            Text("QUAI IV").font(.system(.caption, design: .rounded, weight: .black)).tracking(2.0).foregroundStyle(amber)
            Spacer(minLength: 5)
            ForEach(Section.allCases, id: \.self) { t in
                Button { tab = t } label: {
                    Text(t.rawValue).font(.subheadline.weight(.semibold)).tracking(1.4).foregroundStyle(t == tab ? Color.white : Color.white.opacity(0.62))
                        .padding(.horizontal, 10).frame(minHeight: 44)
                        .overlay(alignment: .bottom) { if t == tab { Capsule().fill(amber).frame(height: 2).padding(.horizontal, 8) } }
                }.buttonStyle(.plain).accessibilityAddTraits(t == tab ? .isSelected : [])
            }
        }.overlay(alignment: .bottom) { Rectangle().fill(Color.white.opacity(0.14)).frame(height: 0.5) }
    }

    private func content(wide: Bool) -> some View {
        ScrollView {
            Group {
                switch tab {
                case .game:
                    if wide {
                        HStack(alignment: .center, spacing: 24) {
                            hero.frame(width: 260, alignment: .leading)
                            profileCards(wide: true)
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 30) { hero; profileCards(wide: false) }
                    }
                case .files: storage
                case .settings: settings
                }
            }.frame(maxWidth: 1100, alignment: .leading).frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, wide ? 14 : 30)
        }.scrollIndicators(.hidden)
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Grand Theft Auto").font(.system(size: 23, weight: .semibold)).shadow(radius: 5)
            Text("IV").font(.system(size: 92, weight: .black, design: .serif)).tracking(-6).fixedSize().padding(.vertical, -12)
            if let activity = files.activity { HStack { ProgressView(); Text(activity) } }
            else if library.startingJIT != nil { HStack { ProgressView(); Text("Préparation du moteur…") } }
            else {
                Button { if files.install != nil { launch() } else { picker = true } } label: {
                    Label(files.install == nil ? "IMPORTER GAME" : "JOUER", systemImage: files.install == nil ? "folder.badge.plus" : "play.fill")
                        .font(.system(size: 17, weight: .heavy)).tracking(2)
                        .frame(minWidth: 210, minHeight: 48)
                        .background(Color.white.opacity(0.92), in: RoundedRectangle(cornerRadius: 8)).foregroundStyle(ink)
                }.buttonStyle(.plain)
            }
            Text(files.install == nil ? "Glisse ici le dossier GAME ou choisis-le dans Fichiers." : "\(height)p  ·  \(fps) images/s visées")
                .font(.footnote).foregroundStyle(Color.white.opacity(0.84)).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func profileCards(wide: Bool) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: 12) {
                ForEach(profiles) { p in profileCard(p) }
            }.padding(.trailing, 12)
        }.scrollIndicators(.hidden)
    }

    private func profileCard(_ p: Profile) -> some View {
        let selected = height == p.height && fps == p.fps
        return Button { height = p.height; fps = p.fps } label: {
            VStack(spacing: 0) {
                ZStack(alignment: .bottomLeading) {
                    LinearGradient(colors: p.colors, startPoint: .topLeading, endPoint: .bottomTrailing)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(alignment: .lastTextBaseline, spacing: 4) {
                            Text("\(p.fps)").font(.system(size: 54, weight: .light).italic()).monospacedDigit()
                            Text("FPS").font(.system(size: 14, weight: .semibold)).tracking(1)
                        }
                        Text("\(p.height)p").font(.system(size: 11, weight: .bold, design: .monospaced)).foregroundStyle(Color.white.opacity(0.8))
                    }.padding(12)
                }
                .frame(width: 170, height: 130)
                .overlay(alignment: .topTrailing) {
                    if p.id == 1 {
                        Text("RECOMMANDÉ").font(.system(size: 9, weight: .heavy)).tracking(1)
                            .padding(.horizontal, 7).padding(.vertical, 4)
                            .background(Color.white).foregroundStyle(Color.black)
                    }
                }
                Text("\(p.title) : \(p.note)").font(.system(size: 12, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7)
                    .frame(width: 170, height: 34, alignment: .leading).padding(.leading, 20)
                    .background(Color.black)
            }
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .overlay { RoundedRectangle(cornerRadius: 6).stroke(selected ? Color.white : Color.clear, lineWidth: 3) }
        }.buttonStyle(.plain)
        .accessibilityLabel("\(p.title), \(p.height)p, \(p.fps) images par seconde")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var storage: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Fichiers du jeu").font(.largeTitle.bold())
            Text(files.install == nil ? "Glisse le dossier GAME sur cet écran, ou importe ton installation PC depuis Fichiers." : "Installation détectée").font(.body)
            if let game = files.install { Label(game.program.lastPathComponent, systemImage: "checkmark.circle.fill").foregroundStyle(amber) }
            Text("Tu peux aussi déposer les fichiers dans Sur mon iPhone → Quai IV → GAME. Garde GTAIV.exe, common et pc ensemble.").foregroundStyle(.secondary)
            if let activity = files.activity { HStack { ProgressView(); Text(activity) } }
            else {
                if files.install == nil { Button { picker = true } label: { Label("Choisir le dossier GAME", systemImage: "folder.badge.plus") }.buttonStyle(.borderedProminent).foregroundStyle(ink) }
                Button { files.refresh() } label: { Label("Vérifier mes fichiers", systemImage: "arrow.clockwise") }.buttonStyle(.bordered)
            }
            Text("Si ton édition demande une connexion Rockstar ou Steam, elle reste nécessaire au lancement.").font(.footnote).foregroundStyle(.secondary)
        }
    }
    private var settings: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Réglages").font(.largeTitle.bold())
            Text("Résolution du jeu").font(.headline)
            Picker("Résolution", selection: $height) { ForEach([540, 720, 1080], id: \.self) { Text("\($0)p").tag($0) } }.pickerStyle(.segmented)
            Text("Limite d’images par seconde").font(.headline)
            Picker("Cadence", selection: $fps) { ForEach([24, 30, 60], id: \.self) { Text("\($0) IPS").tag($0) } }.pickerStyle(.segmented)
            Text("Les réglages s’appliquent au prochain lancement. La cadence atteinte dépend de ton iPhone.").font(.footnote).foregroundStyle(.secondary)
            Toggle("Commandes tactiles", isOn: $touch)
            Toggle("Afficher les performances", isOn: $hud)
            Divider()
            Button { configureJIT() } label: { Label("Configurer le JIT", systemImage: "cpu") }.buttonStyle(.bordered)
            Button { showComponents = true } label: { Label("Composants Windows", systemImage: "shippingbox") }.buttonStyle(.bordered)
            Text("Quai IV · Version modifiée du 18 décembre 2026\nIncludes work from BCD by thebcd69 (https://github.com/thebcd69/bcd-games)\nBasé sur Madeira, Wine, FEX et DXMT.").font(.caption2).foregroundStyle(.secondary)
        }.frame(maxWidth: 560, alignment: .leading)
    }
    private var components: some View {
        NavigationStack {
            Form {
                QuaiRuntimeRow(runtime: VCRuntime.shared, name: "Visual C++ x64")
                QuaiRuntimeRow(runtime: VCRuntime.x86, name: "MFC x86")
            }.navigationTitle("Composants Windows").toolbar { ToolbarItem(placement: .confirmationAction) { Button("Terminé") { showComponents = false } } }
        }.preferredColorScheme(.dark)
    }
    private func launch() {
        guard let game = files.install, files.activity == nil, library.startingJIT == nil, library.current == nil else { return }
        do {
            try QuaiIVFiles.mount(in: LibraryModel.drive)
            guard QuaiIVFiles.inside(game.program, QuaiIVFiles.root) else { throw QuaiFileError.unsafeFolder }
            let inspected = try LibraryModel.inspect(game.program)
            var entry = library.entries.first { $0.relativePath == inspected.relativePath } ?? inspected
            let w = sizes[height] ?? 1280, h = sizes[height] == nil ? 720 : height
            let cap = [24, 30, 60].contains(fps) ? fps : 30
            entry.title = "Grand Theft Auto IV"
            entry.bits = inspected.bits
            entry.resolution = "\(w)x\(h)"
            entry.arguments = "-width \(w) -height \(h)"
            entry.fpsMode = cap == 60 ? 1 : 3
            entry.touchControls = touch
            entry.performance = hud
            entry.startServices = game.program.lastPathComponent.lowercased() != "gtaiv.exe"
            // Fixed caps also cover values outside the engine's three pacing modes, including 24.
            let profile = GameProfile(windowsPath: entry.windowsPath)
            profile.set("fps-limit", cap == 60 ? "60" : "30")
            profile.set("env.MADEIRA_FPS_CAP", String(cap))
            profile.set("env.MADEIRA_PROBES", "light")
            guard profile.get("env.MADEIRA_FPS_CAP") == String(cap) else { throw LibraryError.message("Impossible d’enregistrer le profil graphique.") }
            library.save(entry)
            guard library.error == nil, let saved = library.entries.first(where: { $0.id == entry.id }) else { return }
            play(saved)
        } catch { files.message = error.localizedDescription; files.refresh() }
    }
}

private struct QuaiRuntimeRow: View {
    @ObservedObject var runtime: VCRuntime
    let name: String
    @State private var licence = false
    var body: some View {
        SwiftUI.Section(name) {
            switch runtime.status {
            case .downloading, .installing: ProgressView("Installation…")
            case .installed(let version): Text("Installé · \(version)")
            case .notInstalled:
                if runtime.isAvailable { Text("Disponible") }
                else { Button("Télécharger depuis Microsoft") { licence = true } }
            }
            if let error = runtime.lastError { Text(error).font(.footnote).foregroundStyle(.secondary) }
            Link("Conditions de licence Microsoft", destination: URL(string: "https://visualstudio.microsoft.com/license-terms/vs2022-cruntime/")!)
        }.onAppear { runtime.refresh() }
        .alert("Licence Microsoft", isPresented: $licence) {
            Button("Accepter et installer") { runtime.install() }
            Button("Annuler", role: .cancel) { }
        } message: { Text("En choisissant d’installer ce composant, tu acceptes les conditions de licence Microsoft affichées ici.") }
    }
}
