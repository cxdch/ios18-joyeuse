#!/usr/bin/env python3
"""Fill the Renegade target's ipsw directory from a local IPSW (nothing is downloaded).

  fetch_local.py IPSW

Copies BuildManifest.plist and the target's dmgs out of the IPSW (a zip), decrypts the AEA ones
with `ipsw fw aea` and deletes the .aea files: the same result as fetch-root.sh. The IPSW's
BuildManifest must match the target (targets.py: version and build), or nothing is written.
"""
import os
import plistlib
import shutil
import subprocess
import sys
import zipfile

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, '..', '..'))
sys.path.insert(0, HERE)
os.chdir(ROOT)
from targets import T  # noqa: E402


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__.strip())
    ipsw = os.path.abspath(sys.argv[1])
    zf = zipfile.ZipFile(ipsw)
    manifest = zf.read('BuildManifest.plist')
    bm = plistlib.loads(manifest)
    got = (bm.get('ProductVersion'), bm.get('ProductBuildVersion'))
    if got != (T['version'], T['build']):
        sys.exit(f"{ipsw} is iOS {got[0]} ({got[1]}); target {T['name']} wants {T['version']} ({T['build']})")
    out = T['ipsw_dir']
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(os.path.dirname(out), 'BuildManifest.plist'), 'wb') as f:
        f.write(manifest)
    for name in T['dmgs']:
        if name not in zf.namelist():
            sys.exit(f'{ipsw}: no {name}')
        final = name[:-len('.aea')] if name.endswith('.aea') else name
        if os.path.exists(os.path.join(out, final)):
            print('have', final)
            continue
        part = os.path.join(out, name + '.part')
        with zf.open(name) as src, open(part, 'wb') as dst:
            shutil.copyfileobj(src, dst, 16 << 20)
        os.replace(part, os.path.join(out, name))
        if name.endswith('.aea'):
            subprocess.run(['ipsw', 'fw', 'aea', os.path.join(out, name), '-o', out], check=True)
            os.remove(os.path.join(out, name))
        print('ready', final, os.path.getsize(os.path.join(out, final)), 'bytes', flush=True)


if __name__ == '__main__':
    main()
