"""Validate app-local Visual C++ dependencies in a portable x64 Windows bundle."""
import argparse, hashlib, json, re, struct
from pathlib import Path

CRT = re.compile(r'^(?:msvcp|msvcr|vcruntime|concrt|vcomp)\d+.*\.dll$', re.I)
REQUIRED = {'zaskia.exe', 'flutter_windows.dll', 'zaskia_search.dll', 'llama-server.exe', 'zaskia-pdf.exe',
            'msvcp140.dll', 'vcruntime140.dll', 'vcruntime140_1.dll'}

def pe_info(data):
    def unpack(fmt, offset):
        size = struct.calcsize(fmt)
        if offset < 0 or offset + size > len(data):
            raise ValueError('truncated PE')
        return struct.unpack_from(fmt, data, offset)
    if data[:2] != b'MZ':
        raise ValueError('not PE')
    pe, = unpack('<I', 60)
    if data[pe:pe+4] != b'PE\0\0':
        raise ValueError('not PE')
    machine, count = unpack('<HH', pe + 4)
    optional_size, = unpack('<H', pe + 20)
    optional = pe + 24
    magic, = unpack('<H', optional)
    if magic not in (0x10b, 0x20b) or count > 96:
        raise ValueError('unsupported PE')
    directories = optional + (112 if magic == 0x20b else 96)
    if optional_size < directories - optional + 16:
        raise ValueError('missing PE directories')
    import_rva, import_size = unpack('<II', directories + 8)
    sections = []
    for index in range(count):
        section = optional + optional_size + index * 40
        virtual_size, address, raw_size, raw_offset = unpack('<IIII', section + 8)
        sections.append((address, max(virtual_size, raw_size), raw_offset, raw_size))
    def offset(rva, size):
        for address, length, raw, raw_size in sections:
            relative = rva - address
            if 0 <= relative < length and relative + size <= raw_size and raw + relative + size <= len(data):
                return raw + relative
        raise ValueError('PE import outside file section')
    imports = []
    if import_rva:
        if import_size < 20 or import_size > 4 * 1024 * 1024:
            raise ValueError('invalid import directory')
        for index in range(min(import_size // 20, 1024)):
            descriptor = unpack('<IIIII', offset(import_rva + index * 20, 20))
            if not any(descriptor):
                break
            name = bytearray()
            for i in range(512):
                byte = data[offset(descriptor[3] + i, 1)]
                if not byte:
                    break
                name.append(byte)
            else:
                raise ValueError('import name too long')
            name = name.decode('ascii')
            if not name or '/' in name or '\\' in name:
                raise ValueError('invalid import name')
            imports.append(name)
        else:
            raise ValueError('unterminated import directory')
    return machine, imports

def inspect(directory):
    entries = {p.name.lower(): p for p in directory.iterdir() if p.is_file()}
    missing = sorted(REQUIRED - entries.keys())
    if missing:
        raise ValueError('missing app-local files: ' + ', '.join(missing))
    files = []
    for name, path in sorted(entries.items()):
        if path.suffix.lower() not in ('.dll', '.exe'):
            continue
        data = path.read_bytes()
        machine, imports = pe_info(data)
        if machine != 0x8664:
            raise ValueError('not x64: ' + path.name)
        missing = [item for item in imports if CRT.fullmatch(item) and item.lower() not in entries]
        if missing:
            raise ValueError('missing Visual C++ runtime for ' + path.name + ': ' + ', '.join(missing))
        files.append({'name': path.name, 'bytes': len(data), 'sha256': hashlib.sha256(data).hexdigest(), 'imports': imports})
    return {'format': 'ZASKIA-WINDOWS-BUNDLE-1', 'architecture': 'x86-64', 'files': files,
            'runtime': sorted(name for name in entries if CRT.fullmatch(name))}

if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('directory', type=Path)
    parser.add_argument('--output', type=Path, required=True)
    args = parser.parse_args()
    report = inspect(args.directory)
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(report, indent=2), encoding='utf-8')
    print('Validated x64 bundle with ' + str(len(report['runtime'])) + ' app-local runtime DLLs')
