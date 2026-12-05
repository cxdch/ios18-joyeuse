#!/usr/bin/env python3
"""Extract joyeuse stock DTB/DTBO, Qualcomm firmware blobs, and iPhone XR ADT.

Reads out-of-tree artifacts from research/lineage/ and research/ipsw/ (no root mount needed;
uses brotli, sdat2img, debugfs from e2fsprogs, dtc, and ipsw) and writes into research/joyeuse/.
"""
import argparse
import os
import shutil
import struct
import subprocess
import sys
import tempfile
import zipfile

BLOCK_SIZE = 4096


def sdat2img(transfer_text, new_dat_path, out_img_path):
    lines = [l.strip() for l in transfer_text.splitlines() if l.strip()]
    version = int(lines[0])
    idx = 2
    if version >= 2:
        idx = 4
    cmds = []
    max_block = 0
    for line in lines[idx:]:
        parts = line.split(' ')
        cmd = parts[0]
        if cmd in ('erase', 'new', 'zero'):
            nums = [int(x) for x in parts[1].split(',')]
            ranges = [(nums[i], nums[i + 1]) for i in range(1, nums[0] + 1, 2)]
            for _, end in ranges:
                if end > max_block:
                    max_block = end
            cmds.append((cmd, ranges))
    with open(new_dat_path, 'rb') as src, open(out_img_path, 'wb') as dst:
        dst.truncate(max_block * BLOCK_SIZE)
        for cmd, ranges in cmds:
            if cmd == 'new':
                for start, end in ranges:
                    dst.seek(start * BLOCK_SIZE)
                    rem = (end - start) * BLOCK_SIZE
                    while rem > 0:
                        chunk = src.read(min(rem, 4 << 20))
                        if not chunk:
                            raise RuntimeError('Unexpected EOF in vendor.new.dat')
                        dst.write(chunk)
                        rem -= len(chunk)


def debugfs_ls(img, path):
    p = subprocess.run(['debugfs', '-R', f'ls -l {path}', img], capture_output=True, text=True)
    out = []
    for line in p.stdout.splitlines():
        cols = line.split()
        if len(cols) >= 8 and cols[-1] not in ('.', '..'):
            out.append((cols[1], cols[-1]))
    return out


def debugfs_walk(img, base, rel=''):
    cur = base if not rel else f'{base}/{rel}'
    for mode, name in debugfs_ls(img, cur):
        sub = f'{rel}/{name}' if rel else name
        if mode.startswith('4'):  # directory
            yield from debugfs_walk(img, base, sub)
        else:
            yield f'{base}/{sub}', sub


def extract_boot_dtb(zf, out_dtb_dir):
    b = zf.read('boot.img')
    if b[:8] != b'ANDROID!':
        sys.exit('boot.img missing ANDROID! magic')
    ks, _, rs, _, ss, _, _, ps, ver = struct.unpack_from('<9I', b, 8)
    rnd = lambda n: (n + ps - 1) // ps * ps
    off = ps + rnd(ks) + rnd(rs) + rnd(ss)
    if ver >= 1:
        rds, = struct.unpack_from('<I', b, 1632)
        off += rnd(rds)
    dtb = b''
    if ver >= 2:
        ds, = struct.unpack_from('<I', b, 1648)
        dtb = b[off:off + ds]
    if not dtb:
        sys.exit('no DTB in boot.img')
    os.makedirs(out_dtb_dir, exist_ok=True)
    dtb_path = os.path.join(out_dtb_dir, 'dtb')
    with open(dtb_path, 'wb') as f:
        f.write(dtb)
    subprocess.run(['dtc', '-I', 'dtb', '-O', 'dts', '-q', '-o', os.path.join(out_dtb_dir, 'miatoll.dts'), dtb_path], check=True)
    if 'dtbo.img' in zf.namelist():
        dtbo_path = os.path.join(out_dtb_dir, 'dtbo.img')
        with open(dtbo_path, 'wb') as f:
            f.write(zf.read('dtbo.img'))
    print(f'[ok] stock DTB -> {dtb_path} ({len(dtb)} bytes)')


def extract_ipsw_dt(ipsw_path, out_dir):
    os.makedirs(out_dir, exist_ok=True)
    with zipfile.ZipFile(ipsw_path) as zf:
        im4p_names = [n for n in zf.namelist() if 'DeviceTree.' in n and n.endswith('.im4p')]
        for name in im4p_names:
            base = os.path.basename(name)  # DeviceTree.n841ap.im4p
            tag = base.split('.')[1]       # n841ap
            out_adt = os.path.join(out_dir, f'{tag}.adt')
            if os.path.exists(out_adt) and os.path.getsize(out_adt) > 0:
                print(f'[have] {out_adt}')
                continue
            with tempfile.NamedTemporaryFile(suffix='.im4p', delete=False) as tmp:
                tmp.write(zf.read(name))
                tmp_path = tmp.name
            try:
                subprocess.run(['ipsw', 'img4', 'im4p', 'extract', tmp_path, '-o', out_adt], check=True)
            finally:
                os.remove(tmp_path)
            print(f'[ok] extracted {out_adt} ({os.path.getsize(out_adt)} bytes)')


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--lineage', default='research/lineage/lineage-18.1-20220902-nightly-miatoll-signed.zip')
    ap.add_argument('--ipsw', default='research/ipsw/iPhone11,8_18.7.12_22H390_Restore.ipsw')
    ap.add_argument('--out', default='research/joyeuse')
    ap.add_argument('--vendor-img', default='')
    a = ap.parse_args()

    extract_ipsw_dt(a.ipsw, a.out)

    fw_out = os.path.join(a.out, 'fw')
    os.makedirs(fw_out, exist_ok=True)

    with zipfile.ZipFile(a.lineage) as zf:
        extract_boot_dtb(zf, os.path.join(a.out, 'dtb'))

        with tempfile.TemporaryDirectory() as tmp:
            vendor_img = a.vendor_img or os.path.join(tmp, 'vendor.img')
            if not a.vendor_img or not os.path.exists(vendor_img):
                br_path = os.path.join(tmp, 'vendor.new.dat.br')
                dat_path = os.path.join(tmp, 'vendor.new.dat')
                with zf.open('vendor.new.dat.br') as src, open(br_path, 'wb') as dst:
                    shutil.copyfileobj(src, dst, 8 << 20)
                subprocess.run(['brotli', '-d', br_path, '-o', dat_path], check=True)
                os.remove(br_path)
                tl = zf.read('vendor.transfer.list').decode()
                sdat2img(tl, dat_path, vendor_img)
                os.remove(dat_path)

            all_fw = []
            for base in ('/firmware', '/bt_firmware', '/dsp', '/etc/firmware'):
                all_fw.extend(debugfs_walk(vendor_img, base))
            print(f'[ok] found {len(all_fw)} firmware entries in vendor.img')

            wanted_prefixes = (
                'a618_', 'crbt', 'tas25',
                'a630_', 'a615_', 'crbtfw', 'crnv', 'focaltech', 'aw8624', 'tas2562',
                'wlanmdsp', 'bdwlan', 'Data.msc', 'adsp', 'cdsp', 'modem', 'ipa_fws',
            )
            extracted = 0
            cmds = []
            dst_paths = []
            for vpath, rel in all_fw:
                bn = os.path.basename(rel)
                if bn.startswith(wanted_prefixes) or 'zap' in bn or 'a618' in bn or 'wcn' in bn:
                    dst = os.path.join(fw_out, rel)
                    os.makedirs(os.path.dirname(dst), exist_ok=True)
                    cmds.append(f'dump {vpath} {dst}')
                    dst_paths.append(rel)
                    extracted += 1
            if cmds:
                cmd_file = os.path.join(tmp, 'debugfs_cmds.txt')
                with open(cmd_file, 'w') as f:
                    f.write('\n'.join(cmds) + '\n')
                subprocess.run(['debugfs', '-f', cmd_file, vendor_img], check=True, stdout=subprocess.DEVNULL)
            print(f'[ok] extracted {extracted} firmware files -> {fw_out}:')
            for r in sorted(dst_paths):
                print('   ', r)


if __name__ == '__main__':
    main()
