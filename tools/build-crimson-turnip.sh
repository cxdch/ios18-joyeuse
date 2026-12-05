#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Out-of-tree builder for optional ry-diffusion/Crimson (chlorophyll branch, GPL/LGPL) + Mesa 26.2.5 Turnip (Adreno 618/630).
# Builds entirely inside research/crimson-build/ (gitignored) so cxdch/ios18-joyeuse remains MIT + xnu/ APSL-2.0.
#
# Usage:
#   tools/build-crimson-turnip.sh [turnip|crimson|inject|all]
#
# Env:
#   CRIMSON_WORK     scratch root (default: <repo>/research/crimson-build)
#   CRIMSON_REPO     git URL (default: https://github.com/ry-diffusion/Crimson.git)
#   CRIMSON_BRANCH   git branch (default: chlorophyll)
#   MESA_TURNIP_TAG  Mesa tag for Turnip (default: mesa-26.2.5)
#   RUST_TOOLCHAIN   rustup toolchain with arm64e-apple-ios (default: 1.98.0; requires rust-src for -Zbuild-std)
set -euo pipefail

REPO="$(cd "$(dirname "$0")/.." && pwd)"
if [ "$(uname -s)" = Linux ] && [ -d "$REPO/tools/linux-ios-bin" ]; then
  export PATH="$REPO/tools/linux-ios-bin:$PATH"
fi
if [ -x "$HOME/ios-venv/bin/meson" ]; then
  export PATH="$HOME/ios-venv/bin:$PATH"
fi
if [ -d "$HOME/.cargo/bin" ]; then
  export PATH="$HOME/.cargo/bin:$PATH"
fi

MODE="${1:-all}"
WORK="${CRIMSON_WORK:-$REPO/research/crimson-build}"
CRIMSON_REPO="${CRIMSON_REPO:-https://github.com/ry-diffusion/Crimson.git}"
CRIMSON_BRANCH="${CRIMSON_BRANCH:-chlorophyll}"
MESA_TAG="${MESA_TURNIP_TAG:-mesa-26.2.5}"
RUST_TOOLCHAIN="${RUST_TOOLCHAIN:-1.98.0}"
SRC="$WORK/crimson"
OUT="$WORK/out"
MESA_SRC="$WORK/mesa-src-$MESA_TAG"
LIBDRM_SRC="${GPU_EAGL_LIBDRM:-$REPO/research/eagl-work/libdrm}"

mkdir -p "$WORK" "$OUT"

fetch_sources() {
  if [ ! -d "$SRC" ]; then
    echo "[crimson] cloning $CRIMSON_REPO ($CRIMSON_BRANCH) into $SRC..."
    git clone --depth 1 --branch "$CRIMSON_BRANCH" "$CRIMSON_REPO" "$SRC"
  fi
  if [ ! -d "$LIBDRM_SRC" ]; then
    echo "[crimson] cloning libdrm-2.4.124 into $LIBDRM_SRC..."
    git clone --depth 1 --branch libdrm-2.4.124 https://gitlab.freedesktop.org/mesa/drm.git "$LIBDRM_SRC"
  fi
}

build_turnip() {
  fetch_sources
  command -v glslangValidator >/dev/null || { echo "error: glslangValidator missing (install glslang-tools / brew install glslang)" >&2; exit 1; }
  local D="$WORK/mesa-crimson26"
  if [ ! -d "$MESA_SRC" ]; then
    echo "[turnip] cloning Mesa $MESA_TAG into $MESA_SRC..."
    git clone --depth 1 --branch "$MESA_TAG" https://gitlab.freedesktop.org/mesa/mesa.git "$MESA_SRC"
  fi
  mkdir -p "$D"
  cd "$D"
  if [ ! -d mesa ]; then
    git clone -q --shared "$MESA_SRC" mesa
    git -C mesa apply "$SRC/ios/turnip/patches/mesa-26.2.5-turnip-ios.patch"
  fi
  "$REPO/gpu/freedreno-bergamota/build.sh" "$D/drm-ios" >/dev/null
  mkdir -p pc-ios drm-ios-link
  cp -f drm-ios/libdrm.2.arm64e.dylib drm-ios-link/libdrm.2.dylib
  ln -sf libdrm.2.dylib drm-ios-link/libdrm.dylib
  cat > pc-ios/libdrm.pc <<EOP
Name: libdrm
Description: Bergamota libdrm stand-in (gpu/freedreno-bergamota, dynamic A618/A630)
Version: 2.4.124
Cflags: -I$LIBDRM_SRC/include/drm -I$LIBDRM_SRC
Libs: -L$D/drm-ios-link -ldrm
EOP
  local XCRUN SDK BISON
  XCRUN="$(command -v xcrun)"
  SDK="$("$XCRUN" --sdk iphoneos --show-sdk-path)"
  if command -v brew >/dev/null 2>&1; then
    BISON="$(brew --prefix bison)/bin/bison"
  else
    BISON="$(command -v bison)"
  fi
  cat > ios.cross <<EOT
[binaries]
c = ['$XCRUN','--sdk','iphoneos','clang','-arch','arm64e']
cpp = ['$XCRUN','--sdk','iphoneos','clang++','-arch','arm64e']
objc = ['$XCRUN','--sdk','iphoneos','clang','-arch','arm64e']
ar = ['$XCRUN','--sdk','iphoneos','ar']
strip = ['$XCRUN','--sdk','iphoneos','strip']
ranlib = ['$XCRUN','--sdk','iphoneos','ranlib']
bison = '$BISON'
pkg-config = '$(command -v pkg-config)'

[built-in options]
pkg_config_path = ['$D/pc-ios']
c_args = ['-miphoneos-version-min=18.0','-isysroot','$SDK']
cpp_args = ['-miphoneos-version-min=18.0','-isysroot','$SDK']
c_link_args = ['-miphoneos-version-min=18.0','-isysroot','$SDK']
cpp_link_args = ['-miphoneos-version-min=18.0','-isysroot','$SDK']

[host_machine]
system = 'darwin'
subsystem = 'ios'
cpu_family = 'aarch64'
cpu = 'arm64e'
endian = 'little'

[properties]
pkg_config_libdir = ['$D/pc-ios']
needs_exe_wrapper = true
EOT
  if [ ! -d build-ios ]; then
    meson setup build-ios mesa --cross-file ios.cross --buildtype=release --wrap-mode=nofallback -Dgallium-drivers= -Dvulkan-drivers=freedreno \
      -Dfreedreno-kmds=msm -Dvulkan-layers= -Dplatforms= -Dllvm=disabled -Dopengl=false -Dgles1=disabled -Dgles2=disabled -Dglx=disabled \
      -Degl=disabled -Dgbm=disabled -Dtools= -Dvalgrind=disabled -Dlibunwind=disabled -Dzstd=disabled -Dxmlconfig=disabled -Dexpat=disabled \
      -Dglvnd=disabled -Dlmsensors=disabled -Dbuild-tests=false -Dshader-cache=enabled -Dvideo-codecs= -Dperfetto=false -Dspirv-tools=disabled \
      -Ddisplay-info=disabled -Dprefix=/ > setup-ios.log
  fi
  ninja -j"${JOBS:-$(nproc 2>/dev/null || sysctl -n hw.ncpu)}" -C build-ios src/freedreno/vulkan/libvulkan_freedreno.dylib
  cp -f build-ios/src/freedreno/vulkan/libvulkan_freedreno.dylib "$OUT/libturnip.dylib"
  xcrun install_name_tool -id @rpath/libturnip.dylib "$OUT/libturnip.dylib"
  xcrun strip -x "$OUT/libturnip.dylib"
  python3 -I "$REPO/tools/renegade/pacstrip.py" --sign "$OUT/libturnip.dylib" >/dev/null
  cp -f "$D/drm-ios/libdrm.2.dylib" "$OUT/libdrm.2.dylib"
  echo "[turnip] built $OUT/libturnip.dylib (supports dynamic Adreno 618 0x06010800 & Adreno 630 via libdrm.2.dylib)"
}

build_inject() {
  fetch_sources
  BERGAMOTA="$REPO" "$SRC/ios/inject/build.sh" "$OUT"
}

build_crimson() {
  fetch_sources
  local B="$WORK/bridge" M="$SRC/ios/metal2" LLVM_AS
  mkdir -p "$B"
  LLVM_AS="${LLVM_AS:-$(command -v llvm-as-18 2>/dev/null || command -v llvm-as 2>/dev/null || ls /opt/homebrew/opt/llvm*/bin/llvm-as 2>/dev/null | head -1 || true)}"
  [ -n "$LLVM_AS" ] || { echo "error: llvm-as missing (install llvm-18 / brew install llvm)" >&2; exit 1; }
  "$LLVM_AS" -o "$B/runtime_examples.air" "$SRC/crates/metal2vulkan-validation/fixtures/public/examples/runtime_examples.ll"
  "$LLVM_AS" -o "$B/function_constant.air" "$SRC/crates/metal2vulkan-validation/fixtures/public/kernel_function_constant_gate_fold.ll"
  cat > "$B/Cargo.toml" <<EOT
[package]
name = "native-metal-bridge"
version = "0.1.0"
edition = "2024"
rust-version = "1.98"
[workspace]
[lib]
crate-type = ["staticlib"]
path = "$M/bridge/NativeMetalBridge.rs"
[dependencies]
metal2vulkan = { path = "$SRC/crates/metal2vulkan", features = ["ash"] }
metal2vulkan-runtime = { path = "$SRC/crates/metal2vulkan-runtime" }
libc = "0.2"
sha2 = { version = "0.10", features = ["asm"] }
[profile.release]
panic = "unwind"
debug = 1
lto = "fat"
codegen-units = 1
EOT
  local triple=arm64e-apple-ios SDK CC
  SDK="$(xcrun --sdk iphoneos --show-sdk-path)"
  CC="xcrun --sdk iphoneos clang -arch arm64e -miphoneos-version-min=18.0 -isysroot $SDK"
  RUSTC_BOOTSTRAP=1 NMB_FIXTURE_AIR="$B/runtime_examples.air" NMB_FC_AIR="$B/function_constant.air" \
    IPHONEOS_DEPLOYMENT_TARGET=18.0 CC_arm64e_apple_ios="$(xcrun --find clang)" \
    cargo +"$RUST_TOOLCHAIN" build --release -Zbuild-std=std,panic_unwind --manifest-path "$B/Cargo.toml" \
    --target "$triple" --target-dir "$B/target"
  local BRIDGE="$B/target/$triple/release/libnative_metal_bridge.a"
  $CC -x objective-c++ -std=c++17 -fobjc-arc -O2 -g -Wall -Wno-deprecated-declarations -Wno-unused-function \
    -Wno-unguarded-availability-new -I"$M" -dynamiclib -o "$OUT/libcrimson.dylib" \
    "$SRC/ios/crimson.mm" "$M/NativeBridgeMetalFrontend.mm" -x none "$BRIDGE" -Wl,-dead_strip -lc++ \
    -framework Foundation -framework Metal -framework QuartzCore -framework IOSurface -framework IOKit -framework CoreFoundation \
    -install_name /usr/local/lib/crimson/libcrimson.dylib -Wl,-rpath,@loader_path
  xcrun strip -x "$OUT/libcrimson.dylib"
  python3 -I "$REPO/tools/renegade/pacstrip.py" --sign "$OUT/libcrimson.dylib" >/dev/null
  echo "[crimson] built $OUT/libcrimson.dylib"
}

case "$MODE" in
  turnip)  build_turnip ;;
  inject)  build_inject ;;
  crimson) build_crimson ;;
  all)     build_turnip; build_inject; build_crimson ;;
  *) echo "usage: $0 [turnip|inject|crimson|all]" >&2; exit 2 ;;
esac
python3 "$REPO/tools/renegade/fixupcheck.py" "$OUT"
ls -la "$OUT"
