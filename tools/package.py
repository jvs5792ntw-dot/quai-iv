"""Stage resources from the matching upstream release and package an unsigned Xcode build."""
from pathlib import Path, PurePosixPath
import hashlib
import os
import plistlib
import re
import shutil
import stat
import sys
import zipfile

BASE_SHA = 'a42aff559b049ba549add00d3d217f434c0b69888064e5fb4d6406ace3818e29'
ROOTS = {'nls', 'arm64ec-windows', 'i386-windows', 'aarch64-windows', 'gl', 'vulkan', 'compat', 'fonts-ja', 'soundfont', 'x86_64-vcruntime', 'licenses', 'legal', 'd3d12'}
FILES = {'prefix-template.tar.gz', 'aspect-ratio-catalog.json', 'cacert.pem', 'compatibility.json', 'compatibility.json.sig', 'recommendations.json', 'recommendations.json.sig', 'BCDThemes.json', 'madeira-jit.js', 'Madeira JIT.shortcut'}


def hash_file(path):
    digest = hashlib.sha256()
    with path.open('rb') as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b''): digest.update(chunk)
    return digest.hexdigest()


def stage(ipa, app):
    if hash_file(ipa) != BASE_SHA: raise ValueError('This is not the exact supplied BCD 0.1.1014 IPA')
    with zipfile.ZipFile(ipa) as z:
        for item in z.infolist():
            path = PurePosixPath(item.filename)
            if path.parts[:2] != ('Payload', 'Madeira.app') or len(path.parts) <= 2: continue
            relative = PurePosixPath(*path.parts[2:])
            if relative.parts[0] not in ROOTS and str(relative) not in FILES: continue
            if '..' in relative.parts or stat.S_ISLNK(item.external_attr >> 16): raise ValueError('Unexpected resource path')
            dest = app / relative
            if item.is_dir(): dest.mkdir(parents=True, exist_ok=True); continue
            dest.parent.mkdir(parents=True, exist_ok=True)
            with z.open(item) as src, dest.open('wb') as out: shutil.copyfileobj(src, out)
            mode = (item.external_attr >> 16) & 0o777
            if mode: dest.chmod(mode)


def optional(path):
    # Keep the GL/Vulkan paths used by 32-bit WineD3D and the shared shader converter.
    # Only remove named standalone engines and upstream test programs after the Xcode archive.
    if path.parts[:1] == ('compat',) and len(path.parts) > 1 and path.parts[1] in {'love', 'lua-c-comments'}: return True
    if path.parts[:1] == ('d3d12',) and path.name.startswith('canary') and path.suffix == '.dxil': return True
    if not path.parts or path.parts[0] not in {'arm64ec-windows', 'i386-windows', 'aarch64-windows'}: return False
    return path.name.lower() in {'madeira_d3d12.dll', 'd3d8to9.dll', 'cnc-ddraw.dll', 'd3d12-m2-x64.exe', 'd3d12-vfetch-x64.exe', 'd3d12-cube-x64.exe'}


def pack(app, output):
    with (app / 'Info.plist').open('rb') as f: info = plistlib.load(f)
    if info.get('CFBundleDisplayName') != 'Quai IV' or info.get('CFBundleIdentifier') != 'app.quaiiv.player': raise ValueError('Expected the rebuilt Quai IV app')
    for rel in [info['CFBundleExecutable'], 'prefix-template.tar.gz', 'i386-windows/d3d9.dll', 'arm64ec-windows/ntdll.dll', 'Assets.car']:
        if not (app / rel).is_file(): raise ValueError('Missing '+rel)
    output.parent.mkdir(parents=True, exist_ok=True)
    tmp = output.with_suffix('.partial')
    try:
        with zipfile.ZipFile(tmp, 'w', zipfile.ZIP_DEFLATED, compresslevel=5, allowZip64=True) as out:
            for file in sorted(app.rglob('*')):
                rel = file.relative_to(app)
                if optional(rel) or rel.parts[0] == '_CodeSignature' or file.name == 'embedded.mobileprovision': continue
                if any(p.lower() == 'game' for p in rel.parts) or file.name.lower() in {'gtaiv.exe','playgtaiv.exe','launchgtaiv.exe'}: raise ValueError('Unexpected game content '+str(rel))
                arc = 'Payload/Madeira.app/' + rel.as_posix()
                if file.is_symlink():
                    entry = zipfile.ZipInfo(arc); entry.create_system = 3; entry.external_attr = (stat.S_IFLNK | 0o777) << 16
                    out.writestr(entry, os.readlink(file))
                elif file.is_file(): out.write(file, arc)
            # Folders referenced at runtime or by Xcode may be intentionally empty.
            for name in ('compat', 'x86_64-vcruntime'):
                if (app/name).is_dir(): out.writestr('Payload/Madeira.app/'+name+'/', b'')
        with zipfile.ZipFile(tmp) as z:
            if z.testzip() is not None: raise ValueError('IPA CRC failure')
        tmp.replace(output)
    finally:
        if tmp.exists(): tmp.unlink()


if __name__ == '__main__':
    mode, *args = sys.argv[1:]
    {'stage': stage, 'pack': pack}[mode](*(Path(a).resolve() for a in args))
