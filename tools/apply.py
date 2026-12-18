"""Integrate the Quai IV launcher into the pinned BCD Xcode project."""
from pathlib import Path
import json
import plistlib
import shutil
import sys

KIT = Path(__file__).resolve().parents[1]


def once(text, old, new):
    if text.count(old) != 1:
        raise ValueError(f'Unexpected upstream source near {old[:70]!r}')
    return text.replace(old, new, 1)


def integrate(repo):
    app = repo / 'app/Madeira'
    content = app / 'ContentView.swift'
    original = content.read_text()
    start = original.index('                // BCD\'s own interface (BCDLiveFrontEnd.swift)')
    end = original.index('\n            }\n        }\n        .modifier(BCDFoldableWatch())', start)
    source = original[:start] + '                QuaiIVHome(play: launchLibraryEntry, configureJIT: { jitCoordinator.showSetup = true })' + original[end:]
    a = source.index('    private func appChrome<'); b = source.index('    private var sessionBody:', a)
    source = source[:a] + source[a:b].replace('!BCDDuoFeatures.active && ', '') + source[b:]
    content.write_text('// Modified for Quai IV on 2026-12-18.\n' + source)
    lib = app / 'Library.swift'
    s = once(lib.read_text(), '        for root in ExternalDrives.openedRoots {', '        if let local = QuaiIVFiles.relativeWindowsPath(url) { return local }\n        for root in ExternalDrives.openedRoots {')
    lib.write_text('// Modified for Quai IV on 2026-12-18.\n' + s)
    project = repo / 'app/Madeira.xcodeproj/project.pbxproj'
    lines = project.read_text().splitlines(keepends=True)
    for i, filename in enumerate(('QuaiIVFiles.swift', 'QuaiIVHome.swift'), start=1):
        shutil.copyfile(KIT / 'Launcher' / filename, app / filename)
        matches = [line for line in lines if 'GameLibrary.swift' in line]
        if len(matches) != 4:
            raise ValueError('Swift build membership differs from BCD 0.1.1014')
        for line in matches:
            copy = line.replace('GameLibrary.swift', filename).replace('A1000212', f'1C1C1C1C1C1C1C1C1000000{i}').replace('A2000212', f'1C1C1C1C1C1C1C1C2000000{i}')
            lines.insert(lines.index(line) + 1, copy)
    project.write_text(''.join(lines).replace('com.thebcd69.bcd', 'app.quaiiv.player'))
    info = app / 'Info.plist'
    with info.open('rb') as f: p = plistlib.load(f)
    p.update(CFBundleDisplayName='Quai IV', CFBundleName='Quai IV', UIFileSharingEnabled=True, LSSupportsOpeningDocumentsInPlace=True)
    with info.open('wb') as f: plistlib.dump(p, f, sort_keys=False)
    assets = app / 'Assets.xcassets'
    art = assets / 'QuaiWaterfront.imageset'; art.mkdir(exist_ok=True)
    shutil.copy(KIT / 'Assets/Waterfront.jpg', art / 'Waterfront.jpg')
    meta = {'images': [{'idiom': 'universal', 'filename': 'Waterfront.jpg'}], 'info': {'author': 'xcode', 'version': 1}}
    (art / 'Contents.json').write_text(json.dumps(meta))
    icons = assets / 'AppIcon.appiconset'
    for item in json.loads((icons / 'Contents.json').read_text())['images']:
        shutil.copy(KIT / 'Assets/QuaiIcon.png', icons / item['filename'])


if __name__ == '__main__':
    integrate(Path(sys.argv[1]).resolve())
