#!/bin/bash
# SPDX-License-Identifier: MIT
# Cross-build libbgair.dylib (AIR -> NIR -> ir3 -> freedreno compute/render, air_metal.c) for iOS arm64e.
# Works on both Linux (tools/linux-ios-bin) and macOS (Xcode).
#   GPU_METAL_WORK=/scratch gpu/metal/build-ios.sh
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "$HERE/../.." && pwd)"
if [ "$(uname -s)" = Linux ] && [ -d "$REPO/tools/linux-ios-bin" ]; then
  export PATH="$REPO/tools/linux-ios-bin:$PATH"
fi
BG_GPU="${BERGAMOTA_GPU:-$HERE/..}"
[ -d "$BG_GPU/freedreno-bergamota" ] || { echo "no $BG_GPU/freedreno-bergamota: set BERGAMOTA_GPU" >&2; exit 1; }
WORK="${GPU_METAL_WORK:?set GPU_METAL_WORK}"
EAGL_MESA="${GPU_EAGL_MESA:-$REPO/research/eagl-work/mesa}"
EAGL_LIBDRM="${GPU_EAGL_LIBDRM:-$REPO/research/eagl-work/libdrm}"
EAGL_CROSS="${GPU_EAGL_CROSS:-$REPO/research/eagl-work/ios-arm64e.cross}"

if [ -n "${GPU_EAGL_VENV:-}" ] && [ -d "$GPU_EAGL_VENV/bin" ]; then
  export PATH="$GPU_EAGL_VENV/bin:$PATH"
elif [ -x "$HOME/ios-venv/bin/meson" ]; then
  export PATH="$HOME/ios-venv/bin:$PATH"
elif [ -d "$WORK/venv/bin" ]; then
  export PATH="$WORK/venv/bin:$PATH"
fi
if [ "$(uname -s)" = Darwin ] && command -v brew >/dev/null 2>&1; then
  export PATH="$(brew --prefix bison)/bin:$PATH"
fi

D="$WORK/mesa-air"
mkdir -p "$D"
cd "$D"
if [ ! -d mesa ]; then
  [ -d "$EAGL_MESA" ] || git clone -q --depth 1 --branch mesa-25.0.7 https://gitlab.freedesktop.org/mesa/mesa.git "$EAGL_MESA"
  git clone -q --shared "$EAGL_MESA" mesa
  git -C mesa apply "$BG_GPU/eagl/mesa/bergamota-mesa-25.0.7.patch"
  for p in air-frontend air-ir3 ir3-round-default ir3-shift-split ir3-ssbo-subdword fd-bo-cache-keep fd-bo-cache-skip-busy fd-bo-new-purge-retry fd6-fb-barrier-reorder; do
    git -C mesa apply "$HERE/patches/$p.patch"
  done
  mkdir -p mesa/src/compiler/air
  for f in "$HERE"/air/*; do ln -sf "$f" "mesa/src/compiler/air/$(basename "$f")"; done
fi
[ -d "$EAGL_LIBDRM" ] || git clone -q --depth 1 --branch libdrm-2.4.124 https://gitlab.freedesktop.org/mesa/drm.git "$EAGL_LIBDRM"

"$BG_GPU/freedreno-bergamota/build.sh" "$D/drm-ios" >/dev/null
mkdir -p pc-ios drm-ios-link
cp drm-ios/libdrm.2.arm64e.dylib drm-ios-link/libdrm.2.dylib
ln -sf libdrm.2.dylib drm-ios-link/libdrm.dylib
cat > pc-ios/libdrm.pc <<EOP
Name: libdrm
Description: Bergamota libdrm stand-in (gpu/freedreno-bergamota)
Version: 2.4.124
Cflags: -I$EAGL_LIBDRM/include/drm -I$EAGL_LIBDRM
Libs: -L$D/drm-ios-link -ldrm
EOP
sed -e "s#pkg_config_path = .*#pkg_config_path = ['$D/pc-ios']#" \
    -e "s#pkg_config_libdir = .*#pkg_config_libdir = '$D/pc-ios'#" "$EAGL_CROSS" > ios.cross
if ! grep -q pkg_config_libdir ios.cross; then
  printf "pkg_config_libdir = '%s/pc-ios'\n" "$D" >> ios.cross
fi
[ -d build-ios ] || meson setup build-ios mesa --cross-file ios.cross --buildtype=release --wrap-mode=nofallback -Dgallium-drivers=softpipe,freedreno -Dfreedreno-kmds=msm \
  -Dgallium-xa=disabled -Dtools= -Dvulkan-drivers= -Dllvm=disabled -Dglx=disabled -Degl=disabled -Dgbm=disabled -Dplatforms= -Dosmesa=false \
  -Dopengl=true -Dgles1=disabled -Dgles2=enabled -Dshared-glapi=enabled -Dvalgrind=disabled -Dlibunwind=disabled -Dzstd=disabled -Dxmlconfig=disabled \
  -Dbuild-tests=false -Dglvnd=disabled -Dlmsensors=disabled -Dgallium-opencl=disabled -Dgallium-rusticl=false -Dshader-cache=disabled -Dprefix=/ > setup-ios.log
ninja -j"${JOBS:-$(nproc 2>/dev/null || sysctl -n hw.ncpu)}" -C build-ios src/gallium/drivers/freedreno/libbgair.dylib
LIBBGAIR="build-ios/src/gallium/drivers/freedreno/libbgair.dylib"
for rp in $(otool -l "$LIBBGAIR" | awk '/cmd LC_RPATH/{f=1;next} f && $1=="path"{print $2; f=0}'); do
  [ "$rp" = "@loader_path" ] || install_name_tool -delete_rpath "$rp" "$LIBBGAIR"
done
otool -l "$LIBBGAIR" | awk '/cmd LC_RPATH/{f=1;next} f && $1=="path"{print $2; f=0}' | grep -qx "@loader_path" || \
  install_name_tool -add_rpath "@loader_path" "$LIBBGAIR"
ls -l "$LIBBGAIR"
