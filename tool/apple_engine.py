"""Install and audit the pinned Apple engine before Xcode's final code signing.

Release builds fail closed if the separately built OS-TLS engine is missing.
Debug builds use it only with UCLOUD_APPLE_OS_TLS=1. No binary surgery is used:
the engine was compiled with Dart secure sockets disabled.
"""
import argparse
import hashlib
import json
import os
import plistlib
from pathlib import Path
import re
import shutil
import struct
import tempfile
import subprocess

ROOT = Path(__file__).resolve().parents[1]
FLUTTER_REVISION = '6a19cca56475dbfba1478ee68d7bd0c2ef891da1'
DART_REVISION = 'b530c21f7de367b94fb04787bfed9d8e989d75e8'


def engine_root():
    return Path(os.environ.get('UCLOUD_APPLE_ENGINE_ROOT',
                               ROOT / '.tools/flutter-os-tls')).resolve(strict=True)


def text_sections(binary):
    """Fingerprint code/constants independently of signing and symbol stripping."""
    data = binary.read_bytes()
    if data[:4] != b'\xcf\xfa\xed\xfe':
        raise ValueError(f'Expected thin 64-bit Mach-O: {binary}')
    sections, offset = {}, 32
    for _ in range(struct.unpack_from('<I', data, 16)[0]):
        command, size = struct.unpack_from('<II', data, offset)
        if command == 0x19:
            for index in range(struct.unpack_from('<I', data, offset + 64)[0]):
                start = offset + 72 + index * 80
                name = data[start:start + 16].split(b'\0')[0].decode()
                segment = data[start + 16:start + 32].split(b'\0')[0]
                length, position = struct.unpack_from('<QI', data, start + 40)
                if segment == b'__TEXT':
                    sections[name] = hashlib.sha256(data[position:position + length]).hexdigest()
        offset += size
    if '__text' not in sections:
        raise ValueError(f'No executable text: {binary}')
    return sections


def audit_binary(binary, *, debug_kernel=False):
    data = binary.read_bytes()
    # OpenSSH's wire label "bcrypt" also appears in safe parsers. Look for
    # implementation markers that survive symbol stripping, including the
    # first four Blowfish S-box words in either machine byte order.
    words = (0xd1310ba6, 0x98dfb5ac, 0x2ffd72db, 0xd01adfb7)
    if any(marker in data for marker in (
            b'OxychromaticBlowfishSwatDynamite', b'OrpheanBeholderScryDoubt',
            b'bcrypt_pbkdf', b'Blowfish_encipher', b'Blowfish_expandstate',
            struct.pack('<4I', *words), struct.pack('>4I', *words))):
        raise ValueError(f'Bundled bcrypt or Blowfish implementation in {binary}')
    # JIT kernels retain Dart library source comments mentioning BoringSSL.
    # This exception never applies to a distributed release executable.
    if b'boringssl/src/' in data or (b'BoringSSL' in data and not debug_kernel):
        raise ValueError(f'BoringSSL marker in {binary}')
    if any(marker in data for marker in (b'package:cryptography/', b'package:dartssh2/', b'package:pointycastle/',
                                         b'package:pinenacl/', b'CCryptoBoringSSL')):
        raise ValueError(f'Unexpected bundled SSH or crypto library in {binary}')
    symbols = subprocess.check_output(['xcrun', 'nm', '-j', str(binary)],
                                      text=True, stderr=subprocess.DEVNULL)
    if re.search(r'^_+(?:SSL_|OPENSSL_|BORINGSSL_|EVP_|AES_|CRYPTO_|X509_|ChaCha20|bcrypt_|Blowfish_|blf_|BF_)',
                 symbols, re.MULTILINE):
        raise ValueError(f'Bundled crypto implementation in {binary}')


def engine_binary(platform, mode='release'):
    root = engine_root()
    dart = root / 'engine/src/flutter/third_party/dart'
    for source, revision in [(root, FLUTTER_REVISION), (dart, DART_REVISION)]:
        actual = subprocess.check_output(['git', '-C', str(source), 'rev-parse', 'HEAD'], text=True).strip()
        if actual != revision:
            raise ValueError(f'Unqualified engine source revision: {source}: {actual}')
    for patch, source in [('flutter.patch', root), ('apple-linker.patch', root), ('dart.patch', dart)]:
        subprocess.run(['git', '-C', str(source), 'apply', '--reverse', '--check',
                        str(Path(__file__).parent / 'apple_os_tls' / patch)], check=True)
    configurations = {
        ('macos', 'release'): ('host_release_arm64', 'FlutterMacOS.framework/Versions/A/FlutterMacOS', 'FlutterMacOS.framework'),
        ('ios', 'release'): ('ios_release', 'Flutter.framework/Flutter', 'flutter_framework'),
        ('simulator', 'debug'): ('ios_debug_sim_arm64', 'Flutter.framework/Flutter', 'flutter_framework'),
    }
    if (platform, mode) not in configurations:
        raise ValueError(f'Unqualified custom engine configuration: {platform}/{mode}')
    output, relative, target = configurations[(platform, mode)]
    output = root / 'engine/src/out' / output
    values = re.findall(r'^dart_disable_secure_socket\s*=\s*(true|false)',
                        (output / 'args.gn').read_text(), re.MULTILINE)
    if not values or values[-1] != 'true':
        raise ValueError('Engine must disable Dart secure sockets')
    graph = subprocess.check_output([str(root / 'third_party/ninja/ninja'), '-C', str(output),
                                     '-t', 'graph', target], text=True)
    if 'boringssl' in graph.lower():
        if platform != 'simulator':
            raise ValueError(f'BoringSSL dependency in {target}')
        # The JIT simulator build runs host-side Dart compiler tools. These are
        # not shipped. Only the explicitly identified macOS host toolchain may
        # have this dependency; the iOS framework must still pass binary audit.
        environment = dict(os.environ, DEPOT_TOOLS_UPDATE='0')
        environment['PATH'] = str(root.parent / 'depot_tools') + os.pathsep + environment['PATH']
        dependencies = subprocess.check_output([
            str(root / 'engine/src/flutter/third_party/gn/gn'), 'desc', str(output),
            '//flutter/shell/platform/darwin/ios:flutter_framework', 'deps', '--all',
            f'--root={root / "engine/src"}'], text=True, env=environment)
        crypto = [line for line in dependencies.splitlines() if 'boringssl' in line.lower()]
        if not crypto or any(not line.endswith('(//build/toolchain/mac:clang_arm64)') for line in crypto):
            raise ValueError('Unexpected simulator BoringSSL dependency')
    binary = (output / relative).resolve(strict=True)
    audit_binary(binary, debug_kernel=platform == 'simulator')
    return binary


def _mac_icons(app=None):
    """Check all reviewed source sizes, including unsigned CI previews."""
    catalog = ROOT / 'macos/Runner/Assets.xcassets/AppIcon.appiconset'
    digest = hashlib.sha256()
    for icon in sorted(catalog.glob('*.png')):
        digest.update(icon.name.encode())
        digest.update(icon.read_bytes())
    if digest.hexdigest() != 'eaa2fc5b0d471ce745c03fb24116b09c730bca19d74e46aa9cfc1445f10d4e5f':
        raise ValueError('Unexpected macOS icon catalog. Review the artwork before release.')
    if app is None:
        return
    with tempfile.TemporaryDirectory() as temp:
        icons = Path(temp) / 'AppIcon.iconset'
        subprocess.run(['iconutil', '-c', 'iconset', app / 'Contents/Resources/AppIcon.icns',
                        '-o', icons], check=True)
        # Xcode re-encodes the 16px rendition differently from larger sizes.
        # Pin the reviewed ICNS pixels for both standard and Retina displays.
        expected = {
            '16x16': 'e8c25403bb48e860c63bbb153f1d3e46f424f4626ec6842039deca0f97491c79',
            '16x16@2x': 'c990edc9cb0d9c6aeab0ece717983faa153b1b313d99b9bd7503b3ef76076d18',
            '128x128': '11a70a64aa5daa157ceaa94151cf535a1445561c78c65291953cdc4643660118',
            '128x128@2x': '6854fe1a4f4382a1e1253b1102617ded6022b16058683065d4eca3146d805c12',
        }
        for label, digest in expected.items():
            pixels = subprocess.check_output(['magick', icons / f'icon_{label}.png',
                                              '-depth', '8', 'rgba:-'])
            if hashlib.sha256(pixels).hexdigest() != digest:
                raise ValueError(f'Unexpected macOS icon at {label}')
    print('Verified DFM UCloud macOS catalog and packaged icon')


def ios_icons(app=None):
    """Pin decoded artwork, ignoring PNG compression and metadata."""
    magick = shutil.which('magick', path=os.environ.get('PATH', '') + ':/opt/homebrew/bin:/usr/local/bin')
    if not magick:
        raise ValueError('Install ImageMagick to verify iOS icons')

    def pixels(path):
        return subprocess.check_output([magick, path, '-depth', '8', 'rgba:-'])

    catalog = ROOT / 'ios/Runner/Assets.xcassets/AppIcon.appiconset'
    digest = hashlib.sha256()
    for icon in sorted(catalog.glob('*.png')):
        digest.update(icon.name.encode())
        digest.update(pixels(icon))
    # Reviewed DFM UCloud artwork from tool/app-icon.svg.
    if digest.hexdigest() != 'c3562af906eff69e30593e8e4aa5b4b9e5048cdd0bb6d61ca150669a25477b0a':
        raise ValueError('Unexpected iOS icon catalog. Regenerate with bash tool/icons.sh')
    if app is None:
        return
    with tempfile.TemporaryDirectory() as temp:
        for size, suffix in [('60x60', ''), ('76x76', '~ipad')]:
            packed = app / f'AppIcon{size}@2x{suffix}.png'
            if b'CgBI' in packed.read_bytes()[:32]:
                decoded = Path(temp) / packed.name
                subprocess.run(['xcrun', 'pngcrush', '-q', '-revert-iphone-optimizations',
                                packed, decoded], check=True, stdout=subprocess.DEVNULL)
                packed = decoded
            if pixels(packed) != pixels(catalog / f'Icon-App-{size}@2x.png'):
                raise ValueError(f'Unexpected packaged iOS icon: {packed.name}')
    assets = json.loads(subprocess.check_output(['xcrun', 'assetutil', '--info', app / 'Assets.car']))
    marketing = [item for item in assets if item.get('Name') == 'AppIcon'
                 and item.get('Idiom') == 'marketing' and item.get('PixelWidth') == 1024]
    # Compare against the approved 2612.21.2 rendition, including the TestFlight icon.
    expected = '83C1C6AC99E04708F5B5556E227B73154FD74799D38AF35ECDA01568B4C53614'
    if len(marketing) != 1 or marketing[0].get('SHA1Digest') != expected:
        raise ValueError('Unexpected compiled App Store icon. Review artwork and Xcode encoding.')
    print('Verified DFM UCloud iOS catalog and packaged iPhone, iPad and App Store icons')


def audit_app(app, platform):
    if platform == 'macos':
        _mac_icons(app)
    if platform == 'ios':
        # App Store Connect treats .py resources as unsigned executable code.
        if any(".py" in path.suffixes for path in app.rglob("*") if path.is_file()):
            raise ValueError("iOS bundle contains a standalone Python script")
        ios_icons(app)
    contents = app / 'Contents' if platform == 'macos' else app
    if platform == 'ios':
        _model_framework(contents)
        if any(p.name in ('integration_test.framework', 'XCTest.framework') or
               p.suffix == '.xctest' for p in contents.rglob('*')):
            raise ValueError('iOS distribution bundle includes a test component')
    name = 'FlutterMacOS' if platform == 'macos' else 'Flutter'
    installed = contents / f'Frameworks/{name}.framework/{name}'
    reference = engine_binary(platform)
    if text_sections(installed) != text_sections(reference):
        raise ValueError('App does not contain the qualified OS-TLS engine')
    info = plistlib.loads((contents / 'Info.plist').read_bytes())
    executable = (contents / 'MacOS' if platform == 'macos' else contents) / info['CFBundleExecutable']
    links = subprocess.check_output(['xcrun', 'otool', '-L', str(executable)], text=True)
    if platform == 'ios' and ('integration_test' in links or 'XCTest.framework' in links or
                              b'IntegrationTestPlugin' in executable.read_bytes()):
        raise ValueError('iOS Runner references a test plugin')
    if '/System/Library/Frameworks/CryptoKit.framework/' not in links:
        raise ValueError('Native SSH must link Apple CryptoKit')
    if re.search(r'lib(?:ssl|crypto)\.', links, re.I):
        raise ValueError('Unexpected encryption library')
    snapshot = contents / 'Frameworks/App.framework/App'
    if any(marker in snapshot.read_bytes() for marker in (b'UCLOUD_OS_TLS_PROBE_', b'FIXTURE_PORT')):
        raise ValueError('Diagnostic entry point must never be packaged')
    audited = []
    for path in contents.rglob('*'):
        if not path.is_file() or path.is_symlink():
            continue
        with path.open('rb') as stream:
            magic = stream.read(4)
        if magic in (b'\xcf\xfa\xed\xfe', b'\xca\xfe\xba\xbe', b'\xbe\xba\xfe\xca'):
            audit_binary(path)
            audited.append(str(path.relative_to(app)))
    if str(executable.relative_to(app)) not in audited or str(snapshot.resolve().relative_to(app.resolve())) not in audited:
        raise ValueError('Missing app or Flutter snapshot audit')
    subprocess.run(['codesign', '--verify', '--deep', '--strict', str(app)], check=True)
    return audited


def _model_framework(contents, *, install=False):
    """Flutter sets the wrapper minimum to the app target, even for newer optional libraries."""
    framework = contents / 'Frameworks/llamadart.framework'
    binary = framework / 'llamadart'
    version = subprocess.check_output(['xcrun', 'vtool', '-show-build', str(binary)], text=True)
    match = re.search(r'\bminos\s+([0-9.]+)', version)
    if not match:
        raise ValueError('Missing GGUF runtime deployment version')
    minimum = match.group(1)
    path = framework / 'Info.plist'
    info = plistlib.loads(path.read_bytes())
    if info.get('MinimumOSVersion') != minimum:
        if not install:
            raise ValueError('GGUF framework metadata does not match the binary')
        info['MinimumOSVersion'] = minimum
        path.write_bytes(plistlib.dumps(info))
        identity = os.environ.get('EXPANDED_CODE_SIGN_IDENTITY')
        if os.environ.get('CODE_SIGNING_ALLOWED') != 'NO' and identity:
            subprocess.run(['codesign', '--force', '--sign', identity, '--timestamp=none', str(framework)], check=True)


def install():
    env = os.environ
    release = env.get('CONFIGURATION', '').lower().startswith('release')
    if release and env.get('PLATFORM_NAME') == 'iphoneos':
        _model_framework((Path(env['TARGET_BUILD_DIR']) / env['FRAMEWORKS_FOLDER_PATH']).parent, install=True)
    if release and env.get('PLATFORM_NAME') == 'macosx':
        _mac_icons()
    if env.get('UCLOUD_UNSIGNED_PREVIEW') == '1' and (
            env.get('CODE_SIGNING_ALLOWED') == 'NO' or
            (env.get('PLATFORM_NAME') == 'macosx' and env.get('EXPANDED_CODE_SIGN_IDENTITY', '') in ('', '-'))):
        print('Unsigned CI preview uses stock Flutter. Ineligible for store upload.')
        return
    if not release and env.get('UCLOUD_APPLE_OS_TLS') != '1':
        return
    revision = subprocess.check_output(
        ['git', '-C', env['FLUTTER_ROOT'], 'rev-parse', 'HEAD'], text=True).strip()
    if revision != FLUTTER_REVISION:
        raise ValueError('Flutter SDK and OS-TLS engine revisions must match')
    platform = {'macosx': 'macos', 'iphoneos': 'ios', 'iphonesimulator': 'simulator'}[env['PLATFORM_NAME']]
    if release and platform == 'ios':
        ios_icons()
    source = engine_binary(platform, 'release' if release else 'debug')
    name = 'FlutterMacOS' if platform == 'macos' else 'Flutter'
    framework = Path(env['TARGET_BUILD_DIR']) / env['FRAMEWORKS_FOLDER_PATH'] / f'{name}.framework'
    destination = (framework / name).resolve(strict=True)
    shutil.copyfile(source, destination)
    destination.chmod(0o755)
    identity = env.get('EXPANDED_CODE_SIGN_IDENTITY')
    if env.get('CODE_SIGNING_ALLOWED') != 'NO' and identity:
        subprocess.run(['codesign', '--force', '--sign', identity, '--timestamp=none', str(framework)], check=True)
    if text_sections(destination) != text_sections(source):
        raise ValueError('Engine changed during installation')
    print(f'Installed BoringSSL-free {platform} engine before app signing')


def archive_symbols(archive, platform):
    name = 'FlutterMacOS' if platform == 'macos' else 'Flutter'
    app, = (archive / 'Products/Applications').glob('*.app')
    audit_app(app, platform)
    symbols = archive / 'dSYMs' / f'{name}.framework.dSYM'
    binary = engine_binary(platform)
    def uuid(path):
        result = subprocess.check_output(['xcrun', 'dwarfdump', '--uuid', str(path)], text=True)
        return re.findall(r'UUID: ([A-F0-9-]+)', result)
    if symbols.exists() and uuid(symbols) != uuid(binary):
        symbols.rename(archive.parent / f'{name}.stock.dSYM')
    if not symbols.exists():
        subprocess.run(['xcrun', 'dsymutil', str(binary), '-o', str(symbols)], check=True)
    if not uuid(binary) or uuid(binary) != uuid(symbols):
        raise ValueError('Engine dSYM UUID mismatch')
    print(f'Verified {name} symbols and archive signature')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('command', choices=['install', 'audit', 'symbols'])
    parser.add_argument('--app', type=Path)
    parser.add_argument('--archive', type=Path)
    parser.add_argument('--platform', choices=['macos', 'ios'])
    args = parser.parse_args()
    if args.command == 'install':
        install()
    elif args.command == 'symbols':
        archive_symbols(args.archive, args.platform)
    else:
        print(audit_app(args.app, args.platform))
