#!/bin/bash
# SPDX-License-Identifier: MIT
# Host-side (Linux or macOS) AIR -> NIR -> ir3(a618/a630) translator, in a Mesa 25.0.7 tree of its own.
#   GPU_METAL_WORK=/scratch/dir gpu/metal/build-host.sh
# Produces $WORK/mesa-air/build/src/compiler/air/air2nir and .../src/gallium/drivers/freedreno/ir3_compiler.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "$HERE/../.." && pwd)"
BG_GPU="${BERGAMOTA_GPU:-$HERE/..}"
[ -d "$BG_GPU/freedreno-bergamota" ] || { echo "no $BG_GPU/freedreno-bergamota: set BERGAMOTA_GPU" >&2; exit 1; }
WORK="${GPU_METAL_WORK:?set GPU_METAL_WORK}"
EAGL_MESA="${GPU_EAGL_MESA:-$REPO/research/eagl-work/mesa}"
EAGL_LIBDRM="${GPU_EAGL_LIBDRM:-$REPO/research/eagl-work/libdrm}"
D="$WORK/mesa-air"
mkdir -p "$D" "$D/pc" "$D/drm-host"

if [ -n "${GPU_EAGL_VENV:-}" ] && [ -d "$GPU_EAGL_VENV/bin" ]; then
  export PATH="$GPU_EAGL_VENV/bin:$PATH"
elif [ -x "$HOME/ios-venv/bin/meson" ]; then
  export PATH="$HOME/ios-venv/bin:$PATH"
else
  if [ ! -d "$WORK/venv" ]; then
    python3 -m venv "$WORK/venv"
    "$WORK/venv/bin/pip" -q install mako pyyaml packaging setuptools meson lxml
  fi
  export PATH="$WORK/venv/bin:$PATH"
fi
if [ "$(uname -s)" = Darwin ] && command -v brew >/dev/null 2>&1; then
  export PATH="$(brew --prefix bison)/bin:$PATH"
fi

[ -d "$EAGL_MESA" ] || git clone -q --depth 1 --branch mesa-25.0.7 https://gitlab.freedesktop.org/mesa/mesa.git "$EAGL_MESA"
[ -d "$EAGL_LIBDRM" ] || git clone -q --depth 1 --branch libdrm-2.4.124 https://gitlab.freedesktop.org/mesa/drm.git "$EAGL_LIBDRM"

cd "$D"
if [ ! -d mesa ]; then
  git clone -q --shared "$EAGL_MESA" mesa
  git -C mesa apply "$BG_GPU/eagl/mesa/bergamota-mesa-25.0.7.patch"
  # Enable freedreno msm on macOS host too (already enabled on Linux)
  sed -i.bak "s/host_machine.system() == 'darwin' and host_machine.subsystem() == 'ios' and get_option/host_machine.system() == 'darwin' and get_option/" mesa/meson.build
  rm -f mesa/meson.build.bak
  for p in air-frontend air-ir3 ir3-round-default ir3-shift-split ir3-ssbo-subdword fd-bo-cache-keep fd-bo-cache-skip-busy fd-bo-new-purge-retry fd6-fb-barrier-reorder; do
    git -C mesa apply "$HERE/patches/$p.patch"
  done
  mkdir -p mesa/src/compiler/air
  for f in "$HERE"/air/*; do ln -sf "$f" "mesa/src/compiler/air/$(basename "$f")"; done
fi

if [ "$(uname -s)" = Darwin ]; then
  clang -arch "$(uname -m)" -O1 -dynamiclib -install_name "$D/drm-host/libdrm.2.dylib" \
    -I"$EAGL_LIBDRM/include/drm" -I"$EAGL_LIBDRM" \
    "$BG_GPU/freedreno-bergamota/bergamota_drm.c" -o "$D/drm-host/libdrm.2.dylib" \
    -framework IOKit -framework CoreFoundation
  ln -sf libdrm.2.dylib "$D/drm-host/libdrm.dylib"
  DRM_LIBS="-L$D/drm-host -ldrm"
else
  # Linux host stub libdrm: only needed so offline ir3_compiler links; never called at runtime.
  cat > "$D/drm-host/stub_drm.c" <<'EOC'
#include <errno.h>
#include <stdint.h>
#include <stddef.h>
int drmCommandWriteRead(int fd, unsigned long idx, void *data, unsigned long size) { (void)fd; (void)idx; (void)data; (void)size; return -ENOSYS; }
int drmCommandWrite(int fd, unsigned long idx, void *data, unsigned long size) { (void)fd; (void)idx; (void)data; (void)size; return -ENOSYS; }
int drmCommandRead(int fd, unsigned long idx, void *data, unsigned long size) { (void)fd; (void)idx; (void)data; (void)size; return -ENOSYS; }
int drmIoctl(int fd, unsigned long req, void *arg) { (void)fd; (void)req; (void)arg; errno = ENOSYS; return -1; }
void *drmGetVersion(int fd) { (void)fd; errno = ENOSYS; return NULL; }
void drmFreeVersion(void *v) { (void)v; }
int drmOpenWithType(const char *n, const char *b, int t) { (void)n; (void)b; (void)t; errno = ENOSYS; return -1; }
int drmGetCap(int fd, uint64_t cap, uint64_t *val) { (void)fd; (void)cap; if (val) *val = 0; return 0; }
int drmPrimeFDToHandle(int fd, int pfd, uint32_t *h) { (void)fd; (void)pfd; (void)h; errno = ENOSYS; return -1; }
int drmPrimeHandleToFD(int fd, uint32_t h, uint32_t f, int *pfd) { (void)fd; (void)h; (void)f; (void)pfd; errno = ENOSYS; return -1; }
int drmGetDevices2(uint32_t f, void *d[], int m) { (void)f; (void)d; (void)m; return 0; }
int drmGetDevice2(int fd, uint32_t f, void **d) { (void)fd; (void)f; (void)d; return -ENODEV; }
int drmGetDevice(int fd, void **d) { (void)fd; (void)d; return -ENODEV; }
void drmFreeDevice(void **d) { (void)d; }
void drmFreeDevices(void *d[], int c) { (void)d; (void)c; }
int drmDevicesEqual(void *a, void *b) { return a == b; }
int drmSyncobjCreate(int fd, uint32_t f, uint32_t *h) { (void)fd; (void)f; (void)h; return -ENOSYS; }
int drmSyncobjDestroy(int fd, uint32_t h) { (void)fd; (void)h; return -ENOSYS; }
int drmSyncobjWait(int fd, uint32_t *h, unsigned n, int64_t t, unsigned f, uint32_t *fs) { (void)fd; (void)h; (void)n; (void)t; (void)f; (void)fs; return -ENOSYS; }
int drmSyncobjReset(int fd, const uint32_t *h, uint32_t n) { (void)fd; (void)h; (void)n; return -ENOSYS; }
int drmSyncobjSignal(int fd, const uint32_t *h, uint32_t n) { (void)fd; (void)h; (void)n; return -ENOSYS; }
int drmSyncobjTimelineSignal(int fd, const uint32_t *h, uint64_t *p, uint32_t n) { (void)fd; (void)h; (void)p; (void)n; return -ENOSYS; }
int drmSyncobjTimelineWait(int fd, uint32_t *h, uint64_t *p, unsigned n, int64_t t, unsigned f, uint32_t *fs) { (void)fd; (void)h; (void)p; (void)n; (void)t; (void)f; (void)fs; return -ENOSYS; }
int drmSyncobjQuery(int fd, uint32_t *h, uint64_t *p, uint32_t n) { (void)fd; (void)h; (void)p; (void)n; return -ENOSYS; }
int drmSyncobjQuery2(int fd, uint32_t *h, uint64_t *p, uint32_t n, uint32_t f) { (void)fd; (void)h; (void)p; (void)n; (void)f; return -ENOSYS; }
int drmSyncobjTransfer(int fd, uint32_t dh, uint64_t dp, uint32_t sh, uint64_t sp, uint32_t f) { (void)fd; (void)dh; (void)dp; (void)sh; (void)sp; (void)f; return -ENOSYS; }
int drmSyncobjHandleToFD(int fd, uint32_t h, int *o) { (void)fd; (void)h; (void)o; return -ENOSYS; }
int drmSyncobjFDToHandle(int fd, int o, uint32_t *h) { (void)fd; (void)o; (void)h; return -ENOSYS; }
int drmSyncobjExportSyncFile(int fd, uint32_t h, int *s) { (void)fd; (void)h; (void)s; return -ENOSYS; }
int drmSyncobjImportSyncFile(int fd, uint32_t h, int s) { (void)fd; (void)h; (void)s; return -ENOSYS; }
EOC
  cc -O2 -fPIC -shared -Wl,-soname,libdrm.so.2 "$D/drm-host/stub_drm.c" -o "$D/drm-host/libdrm.so.2"
  ln -sf libdrm.so.2 "$D/drm-host/libdrm.so"
  DRM_LIBS="-L$D/drm-host -Wl,-rpath,$D/drm-host -ldrm"
fi

cat > "$D/pc/libdrm.pc" <<EOP
Name: libdrm
Description: host stand-in
Version: 2.4.124
Cflags: -I$EAGL_LIBDRM/include/drm -I$EAGL_LIBDRM
Libs: $DRM_LIBS
EOP

[ -d build ] || PKG_CONFIG_PATH="$D/pc" meson setup build mesa --buildtype=release -Dplatforms= -Dgallium-drivers=freedreno \
  -Dfreedreno-kmds=msm -Dvulkan-drivers= -Dglx=disabled -Degl=disabled -Dgbm=disabled -Dllvm=disabled -Dopengl=true -Dgles2=enabled \
  -Dshader-cache=disabled -Dvalgrind=disabled -Dlibunwind=disabled -Dglvnd=disabled -Dvideo-codecs= -Dtools= -Dlmsensors=disabled \
  -Dbuild-tests=false -Dzstd=disabled -Dxmlconfig=disabled -Dexpat=disabled -Dgallium-xa=disabled -Dosmesa=false > setup.log
ninja -j"${JOBS:-$(nproc 2>/dev/null || sysctl -n hw.ncpu)}" -C build src/compiler/air/air2nir src/gallium/drivers/freedreno/ir3_compiler
echo "air2nir:      $D/build/src/compiler/air/air2nir"
echo "ir3_compiler: $D/build/src/gallium/drivers/freedreno/ir3_compiler"
echo "corpus run:   python3 $HERE/tools/corpus.py --air2nir ... --ir3 ... --chip 0x06010800 LIB.metallib..."
