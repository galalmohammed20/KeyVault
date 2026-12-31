"""Fail closed on missing 64-bit native libs or insufficient ELF LOAD alignment.

This checks ELF segments inside AABs, not APK ZIP alignment. Play Console's
bundle checks and actual 16 KiB emulator/device testing are still required.
"""
import struct
import sys
import zipfile


def check_elf(data: bytes, name: str) -> None:
    if len(data) < 64 or data[:4] != b'\x7fELF' or data[4:6] != b'\x02\x01':
        raise ValueError(f'{name}: expected little-endian ELF64')
    phoff = struct.unpack_from('<Q', data, 32)[0]
    phentsize, phnum = struct.unpack_from('<HH', data, 54)
    if phentsize < 56 or not phnum or phoff + phentsize * phnum > len(data):
        raise ValueError(f'{name}: invalid program header table')
    loads = 0
    for i in range(phnum):
        off = phoff + i * phentsize
        kind, _, fileoff, vaddr, _, _, _, align = struct.unpack_from('<IIQQQQQQ', data, off)
        if kind == 1:
            loads += 1
            if align < 16384 or align & (align-1) or fileoff % 16384 != vaddr % 16384:
                raise ValueError(f'{name}: PT_LOAD is not 16 KiB aligned')
    if not loads:
        raise ValueError(f'{name}: no loadable segment')


def check_bundle(path: str) -> int:
    count = 0
    found = set()
    with zipfile.ZipFile(path) as bundle:
        if 'BundleConfig.pb' not in bundle.namelist() or 'base/manifest/AndroidManifest.xml' not in bundle.namelist():
            raise ValueError('Not a valid app bundle structure')
        for name in bundle.namelist():
            parts = name.split('/')
            if len(parts) == 4 and parts[1] == 'lib' and parts[2] in {'arm64-v8a', 'x86_64'} and name.endswith('.so'):
                check_elf(bundle.read(name), name)
                found.add(parts[2])
                count += 1
        if found != {'arm64-v8a', 'x86_64'}:
            raise ValueError('Expected both ARM64 and x86_64 native libraries')
    return count


if __name__ == '__main__':
    try:
        print(f'Checked alignment of {check_bundle(sys.argv[1])} ELF64 libraries.')
    except (ValueError, OSError, zipfile.BadZipFile, IndexError, struct.error) as err:
        raise SystemExit(str(err))
