#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Patch arm64e Mach-O object files (and BSD ar archives) from cpusubtype 0x00000002 to 0x80000002 (USR00).

Upstream clang-18 emits arm64e .o headers without CPU_SUBTYPE_PTRAUTH_ABI (0x80000000),
causing Apple ld64 to emit incompatible-ABI warnings and old 0x00000002 outputs.
"""
import os
import struct
import sys

MH_MAGIC_64 = 0xFEEDFACF
CPU_TYPE_ARM64 = 0x0100000C
CPU_SUBTYPE_ARM64E = 2
CPU_SUBTYPE_PTRAUTH_ABI = 0x80000000
AR_MAGIC = b'!<arch>\n'


def patch_macho_at(mm, off):
    if off + 12 > len(mm):
        return False
    magic, cputype, cpusubtype = struct.unpack_from('<III', mm, off)
    if magic == MH_MAGIC_64 and cputype == CPU_TYPE_ARM64 and cpusubtype == CPU_SUBTYPE_ARM64E:
        struct.pack_into('<I', mm, off + 8, CPU_SUBTYPE_ARM64E | CPU_SUBTYPE_PTRAUTH_ABI)
        return True
    return False


def patch_file(path):
    if not os.path.isfile(path) or os.path.islink(path):
        return
    try:
        st = os.stat(path)
        if st.st_size < 12:
            return
        with open(path, 'rb') as f:
            head = f.read(12)
        if len(head) < 12:
            return
        magic = struct.unpack_from('<I', head, 0)[0]
        if magic == MH_MAGIC_64:
            cputype, cpusubtype = struct.unpack_from('<II', head, 4)
            if cputype == CPU_TYPE_ARM64 and cpusubtype == CPU_SUBTYPE_ARM64E:
                with open(path, 'r+b') as f:
                    f.seek(8)
                    f.write(struct.pack('<I', CPU_SUBTYPE_ARM64E | CPU_SUBTYPE_PTRAUTH_ABI))
            return
        if head[:8] == AR_MAGIC:
            data = bytearray(open(path, 'rb').read())
            pos = 8
            changed = False
            n = len(data)
            while pos + 60 <= n:
                hdr = data[pos:pos + 60]
                if hdr[58:60] != b'`\n':
                    break
                name_raw = hdr[0:16].decode('ascii', errors='ignore')
                size_str = hdr[48:58].decode('ascii', errors='ignore').strip()
                try:
                    msize = int(size_str)
                except ValueError:
                    break
                mstart = pos + 60
                payload = mstart
                if name_raw.startswith('#1/'):
                    try:
                        nlen = int(name_raw[3:].strip())
                        payload = mstart + nlen
                    except ValueError:
                        pass
                if patch_macho_at(data, payload):
                    changed = True
                pos = mstart + msize
                if pos & 1:
                    pos += 1
            if changed:
                with open(path, 'wb') as f:
                    f.write(data)
    except OSError:
        pass


def main():
    for p in sys.argv[1:]:
        patch_file(p)


if __name__ == '__main__':
    main()
