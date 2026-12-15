#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Out-of-tree builder for Arcturus Engine (oosexgang/hakios-xnu-kernel graphics/arcturus) adapted for
# Adreno 618 (0x06010800, SM7125 / joyeuse) and the BergamotaAdreno630 IOKit ABI.
#
# Builds entirely inside research/arcturus-build/ (gitignored) with thermal-safe parallelism
# (JOBS=2, nice -n 10) and builds only Mesa 25.0.7's compiler static archives + generated register headers.
#
# Usage:
#   tools/build-arcturus-a618.sh [fetch|host-test|mesa|ios|all]
set -euo pipefail

REPO="$(cd "$(dirname "$0")/.." && pwd)"
WORK="${ARCTURUS_WORK:-$REPO/research/arcturus-build}"
MODE="${1:-all}"
JOBS="${JOBS:-2}"

UPSTREAM_REPO="${ARCTURUS_UPSTREAM_REPO:-https://github.com/oosexgang/hakios-xnu-kernel.git}"
UPSTREAM_BRANCH="${ARCTURUS_UPSTREAM_BRANCH:-common}"
PATCH_FILE="$REPO/tools/arcturus/a618-bergamota.patch"

MESA_VER="25.0.7"
MESA_SHA256="592272df3cf01e85e7db300c449df5061092574d099da275d19e97ef0510f8a6"
MESA_URL="https://archive.mesa3d.org/mesa-${MESA_VER}.tar.xz"

UPSTREAM_DIR="$WORK/hakios-xnu-kernel"
SRC_DIR="$WORK/src"
MESA_DIR="$WORK/mesa"
MESA_SRC="$MESA_DIR/mesa-${MESA_VER}"
MESA_BUILD="$MESA_DIR/build-arm64e"
OUT_DIR="$WORK/out"
RES_DIR="$WORK/clang-res"

THEOS_BIN="${THEOS_BIN:-$HOME/theos/toolchain/linux/iphone/bin}"
IOS_CC="$REPO/tools/linux-ios-bin/ios-clang"
IOS_CXX="$REPO/tools/linux-ios-bin/ios-clang++"
PAC_PATCH="$REPO/tools/linux-ios-bin/patch-arm64e-abi.py"

if [ "$(uname -s)" = Linux ] && [ -d "$REPO/tools/linux-ios-bin" ]; then
  export PATH="$REPO/tools/linux-ios-bin:$PATH"
fi

detect_sdk() {
  local cand
  for cand in \
    "${IOS_SDK:-}" \
    "$REPO/research/ios18-sdk/iPhoneOS18.7.sdk" \
    "/home/cxdch/Documents/mercuryresearch/sdk/iPhoneOS.sdk" \
    "$HOME/theos/sdks/iPhoneOS18.7.sdk" \
    "$HOME/theos/sdks/iPhoneOS16.5.sdk"; do
    if [ -n "$cand" ] && [ -d "$cand" ]; then
      echo "$cand"
      return 0
    fi
  done
  xcrun --sdk iphoneos --show-sdk-path 2>/dev/null || return 1
}

setup_clang_resource_dir() {
  local clang_bin="${IOS_CLANG_BIN:-clang-18}"
  local base_res base_inc ptrauth_src f
  base_res="$("$clang_bin" -print-resource-dir)"
  base_inc="$base_res/include"
  if [ -f "$base_inc/ptrauth.h" ]; then
    RES_DIR="$base_res"
    return 0
  fi
  ptrauth_src=""
  for f in /usr/lib/clang/*/include/ptrauth.h; do
    [ -f "$f" ] && ptrauth_src="$f"
  done
  [ -n "$ptrauth_src" ] || { echo "error: ptrauth.h not found in /usr/lib/clang/*/include" >&2; exit 1; }
  rm -rf "$RES_DIR"
  mkdir -p "$RES_DIR/include"
  for f in "$base_inc"/*; do
    ln -sf "$f" "$RES_DIR/include/$(basename "$f")"
  done
  ln -sf "$ptrauth_src" "$RES_DIR/include/ptrauth.h"
  if [ -d "$base_res/lib" ]; then
    ln -sfn "$base_res/lib" "$RES_DIR/lib"
  fi
}

sha256_file() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$@"
  else
    shasum -a 256 "$@"
  fi
}

check_sha256() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum -c --quiet
  else
    shasum -a 256 -c -s
  fi
}

step_fetch() {
  mkdir -p "$WORK" "$MESA_DIR" "$OUT_DIR"
  [ -f "$PATCH_FILE" ] || { echo "error: missing patch $PATCH_FILE" >&2; exit 1; }

  if [ ! -d "$UPSTREAM_DIR/.git" ]; then
    echo "[arcturus] sparse-cloning $UPSTREAM_REPO ($UPSTREAM_BRANCH)..."
    git clone --depth 1 --filter=blob:none --sparse --branch "$UPSTREAM_BRANCH" "$UPSTREAM_REPO" "$UPSTREAM_DIR"
    git -C "$UPSTREAM_DIR" sparse-checkout set graphics/arcturus darwin/userland
  fi

  local want_stamp have_stamp
  want_stamp="$(sha256_file "$PATCH_FILE" | cut -d' ' -f1)"
  have_stamp="$(cat "$SRC_DIR/.a618-patch-stamp" 2>/dev/null || true)"
  if [ ! -f "$SRC_DIR/Makefile" ] || [ "$have_stamp" != "$want_stamp" ]; then
    echo "[arcturus] populating $SRC_DIR and applying a618-bergamota.patch..."
    rm -rf "$SRC_DIR"
    cp -a "$UPSTREAM_DIR/graphics/arcturus" "$SRC_DIR"
    patch -d "$SRC_DIR" -p1 --batch --no-backup-if-mismatch -i "$PATCH_FILE"
    printf '%s\n' "$want_stamp" > "$SRC_DIR/.a618-patch-stamp"
  fi

  local mesa_patches=(
    air-frontend.patch
    air-ir3.patch
    freedreno-darwin.patch
    darwin-sdk.patch
    ir3-round-default.patch
    ir3-shift-split.patch
    ir3-ssbo-subdword.patch
  )
  local mesa_stamp have_mesa_stamp p
  mesa_stamp="$(cd "$SRC_DIR/tools/mesa" && cat "${mesa_patches[@]}" | sha256_file | cut -d' ' -f1)"
  have_mesa_stamp="$(cat "$MESA_SRC/.arcturus-patches" 2>/dev/null || true)"
  if [ ! -d "$MESA_SRC" ] || [ "$have_mesa_stamp" != "$mesa_stamp" ]; then
    local tarball="$MESA_DIR/mesa-${MESA_VER}.tar.xz"
    if [ ! -f "$tarball" ]; then
      echo "[mesa] fetching $MESA_URL..."
      curl -fL --retry 3 -o "$tarball.tmp" "$MESA_URL"
      mv -f "$tarball.tmp" "$tarball"
    fi
    (cd "$MESA_DIR" && echo "$MESA_SHA256  mesa-${MESA_VER}.tar.xz" | check_sha256)
    rm -rf "$MESA_SRC" "$MESA_BUILD"
    echo "[mesa] unpacking and patching mesa-${MESA_VER}..."
    tar -xJf "$tarball" -C "$MESA_DIR"
    for p in "${mesa_patches[@]}"; do
      patch -s --batch --no-backup-if-mismatch -d "$MESA_SRC" -p1 < "$SRC_DIR/tools/mesa/$p"
    done
    printf '%s\n' "$mesa_stamp" > "$MESA_SRC/.arcturus-patches"
  fi

  rm -rf "$MESA_SRC/src/compiler/air" "$MESA_SRC/src/hakios-drm"
  cp -a "$SRC_DIR/tools/mesa/air" "$MESA_SRC/src/compiler/air"
  cp -a "$SRC_DIR/tools/mesa/hakios-drm" "$MESA_SRC/src/hakios-drm"
}

step_host_test() {
  [ -f "$SRC_DIR/Makefile" ] || step_fetch
  echo "[test] running host unit tests (JOBS=$JOBS)..."
  nice -n 10 make -C "$SRC_DIR" test -j"$JOBS"
}

mesa_archives_list() {
  printf 'src/compiler/air/libair.a '
  awk '/^MESA_ARCHIVE_PATHS *=/ { on = 1; next }
       on { line = $0; more = line ~ /\\[ \t]*$/; sub(/\\[ \t]*$/, "", line); print line; if (!more) exit }' \
    "$SRC_DIR/tools/kernels.mk" | tr -s ' \t\n' ' '
}

step_mesa() {
  [ -d "$MESA_SRC" ] || step_fetch
  command -v meson >/dev/null || { echo "error: meson not found" >&2; exit 1; }
  command -v ninja >/dev/null || { echo "error: ninja not found" >&2; exit 1; }
  command -v bison >/dev/null || { echo "error: bison not found" >&2; exit 1; }
  command -v flex >/dev/null || { echo "error: flex not found" >&2; exit 1; }

  local sdk python_bin cross_ini
  sdk="$(detect_sdk)" || { echo "error: iPhoneOS SDK not found (set IOS_SDK)" >&2; exit 1; }
  export IOS_SDK="$sdk"
  setup_clang_resource_dir

  if python3 -c 'import mako, yaml, packaging' 2>/dev/null; then
    python_bin="$(command -v python3)"
  else
    if [ ! -x "$MESA_DIR/venv/bin/python3" ]; then
      python3 -m venv "$MESA_DIR/venv"
      "$MESA_DIR/venv/bin/pip" -q install mako pyyaml packaging
    fi
    python_bin="$MESA_DIR/venv/bin/python3"
    export PATH="$MESA_DIR/venv/bin:$PATH"
  fi
  echo "[mesa] using SDK=$sdk, python=$python_bin, resource-dir=$RES_DIR"

  cross_ini="$MESA_DIR/cross-arm64e.ini"
  cat > "$cross_ini" <<INI
[binaries]
c = ['$IOS_CC', '-arch', 'arm64e', '-isysroot', '$sdk', '-resource-dir', '$RES_DIR', '-D_DARWIN_C_SOURCE']
cpp = ['$IOS_CXX', '-arch', 'arm64e', '-isysroot', '$sdk', '-resource-dir', '$RES_DIR', '-D_DARWIN_C_SOURCE', '-fuse-cxa-atexit']
objc = ['$IOS_CC', '-arch', 'arm64e', '-isysroot', '$sdk', '-resource-dir', '$RES_DIR', '-D_DARWIN_C_SOURCE']
ar = '$THEOS_BIN/ar'
ranlib = '$THEOS_BIN/ranlib'
strip = '$THEOS_BIN/strip'
bison = '$(command -v bison)'
flex = '$(command -v flex)'
pkg-config = 'false'

[host_machine]
system = 'darwin'
subsystem = 'ios'
cpu_family = 'aarch64'
cpu = 'arm64e'
endian = 'little'

[properties]
needs_exe_wrapper = true
INI

  if [ ! -f "$MESA_BUILD/build.ninja" ]; then
    echo "[mesa] configuring compiler-only build in $MESA_BUILD..."
    meson setup "$MESA_BUILD" "$MESA_SRC" --cross-file "$cross_ini" --wrap-mode=nofallback \
      --prefix=/arcturus --libdir=lib --buildtype=release -Db_ndebug=true \
      -Dplatforms= -Dgallium-drivers=softpipe,freedreno -Dfreedreno-kmds=msm -Dvulkan-drivers= -Dglx=disabled \
      -Degl=disabled -Dgbm=disabled -Dosmesa=true -Dllvm=disabled -Dshared-glapi=enabled -Dgles1=disabled \
      -Dgles2=enabled -Dopengl=true -Dzstd=disabled -Dxmlconfig=disabled -Dexpat=disabled -Dshader-cache=disabled \
      -Dvalgrind=disabled -Dlibunwind=disabled -Dglvnd=disabled -Dvideo-codecs= -Dtools= -Dgallium-vdpau=disabled \
      -Dgallium-va=disabled -Dgallium-xa=disabled -Dlmsensors=disabled -Dbuild-tests=false \
      > "$MESA_DIR/meson-setup-arm64e.log"
  fi

  local archives=()
  # shellcheck disable=SC2207
  archives=($(mesa_archives_list))
  local reg_headers=(
    src/freedreno/registers/adreno/a6xx.xml.h
    src/freedreno/registers/adreno/adreno_pm4.xml.h
    src/freedreno/registers/adreno/adreno_common.xml.h
  )

  echo "[mesa] building ${#archives[@]} compiler archives + register headers (JOBS=$JOBS)..."
  nice -n 10 ninja -j"$JOBS" -C "$MESA_BUILD" "${archives[@]}" "${reg_headers[@]}" > "$MESA_DIR/ninja-arm64e.log"

  local abs_archives=() a
  for a in "${archives[@]}"; do
    [ -s "$MESA_BUILD/$a" ] || { echo "error: missing $MESA_BUILD/$a (see $MESA_DIR/ninja-arm64e.log)" >&2; exit 1; }
    abs_archives+=("$MESA_BUILD/$a")
  done
  python3 "$PAC_PATCH" "${abs_archives[@]}"
  echo "[mesa] built ${#archives[@]} arm64e archives cleanly"
}

step_ios() {
  [ -f "$MESA_BUILD/src/compiler/air/libair.a" ] || step_mesa

  local sdk tmpmk mesa_libs bundle obj_dir
  sdk="$(detect_sdk)" || { echo "error: iPhoneOS SDK not found (set IOS_SDK)" >&2; exit 1; }
  export IOS_SDK="$sdk"
  setup_clang_resource_dir

  local ios_cxx_cmd="$IOS_CXX -arch arm64e -miphoneos-version-min=18.0 -isysroot $sdk -resource-dir $RES_DIR -Wno-error=fuse-ld-path"
  local ios_cc_cmd="$IOS_CC -arch arm64e -miphoneos-version-min=18.0 -isysroot $sdk -resource-dir $RES_DIR -Wno-error=fuse-ld-path"

  echo "[ios] building libarcturus-engine.a and arcturus-engine-probe (JOBS=$JOBS)..."
  nice -n 10 make -C "$SRC_DIR" ios MESA=1 IOS_ARCH=arm64e \
    IOS_MESA_SRC="$MESA_SRC" \
    IOS_MESA_BUILD="$MESA_BUILD" \
    SDK="$sdk" \
    IOS_CXX="$ios_cxx_cmd" \
    IOS_AR="$THEOS_BIN/ar rcs" \
    -j"$JOBS"

  python3 "$PAC_PATCH" "$SRC_DIR/out/ios/libarcturus-engine.a"

  tmpmk="$(mktemp /tmp/arcturus-mesa-libs.XXXXXX.mk)"
  trap 'rm -f "$tmpmk"' RETURN
  printf 'include tools/compiler.mk\nprint:\n\t@echo $(ARCTURUS_ENGINE_IOS_MESA_LIBS)\n' > "$tmpmk"
  mesa_libs="$(make -s -C "$SRC_DIR" -f "$tmpmk" IOS_ARCH=arm64e IOS_MESA_SRC="$MESA_SRC" IOS_MESA_BUILD="$MESA_BUILD" print)"

  mkdir -p "$OUT_DIR"
  obj_dir="$WORK/obj-ios"
  bundle="$OUT_DIR/ArcturusEngine.bundle"
  rm -rf "$bundle" "$obj_dir"
  mkdir -p "$bundle" "$obj_dir"

  echo "[ios] compiling ArcturusEngineCA.m and linking ArcturusEngine.bundle..."
  # shellcheck disable=SC2086
  $ios_cc_cmd -O2 -Wall -Wno-deprecated-declarations -fno-objc-arc \
    -DHM_IMAGE_ROOT='"/usr/local/lib/arcturus"' \
    -I"$SRC_DIR/include" -I"$SRC_DIR/runtime" \
    -c "$SRC_DIR/runtime/ArcturusEngineCA.m" -o "$obj_dir/ArcturusEngineCA.o"
  # shellcheck disable=SC2086
  $ios_cc_cmd -O2 -Wall -I"$SRC_DIR/runtime" \
    -c "$SRC_DIR/runtime/ca_paths.c" -o "$obj_dir/ca_paths.o"
  # shellcheck disable=SC2086
  $ios_cc_cmd -bundle -o "$bundle/ArcturusEngine" \
    "$obj_dir/ArcturusEngineCA.o" "$obj_dir/ca_paths.o" \
    "$SRC_DIR/out/ios/libarcturus-engine.a" $mesa_libs \
    -framework Foundation -framework IOKit -framework IOSurface -framework Metal -lobjc -lc++

  cp -f "$SRC_DIR/runtime/ArcturusEngine.plist" "$bundle/Info.plist"
  cp -f "$SRC_DIR/out/ios/arcturus-engine-probe" "$OUT_DIR/arcturus-engine-probe"
  cp -f "$SRC_DIR/out/ios/libarcturus-engine.a" "$OUT_DIR/libarcturus-engine.a"

  "$THEOS_BIN/strip" -x "$bundle/ArcturusEngine" "$OUT_DIR/arcturus-engine-probe"
  python3 -I "$REPO/tools/renegade/pacstrip.py" --sign "$bundle/ArcturusEngine"
  python3 -I "$REPO/tools/renegade/pacstrip.py" --sign "$OUT_DIR/arcturus-engine-probe"

  python3 "$REPO/tools/renegade/fixupcheck.py" "$OUT_DIR"
  python3 -I "$SRC_DIR/tools/check-a6xx.py" "$MESA_BUILD/src/freedreno/registers/adreno"

  ls -lh "$OUT_DIR/arcturus-engine-probe" "$bundle/ArcturusEngine" "$bundle/Info.plist" "$OUT_DIR/libarcturus-engine.a"
}

case "$MODE" in
  fetch)     step_fetch ;;
  host-test) step_host_test ;;
  mesa)      step_mesa ;;
  ios)       step_ios ;;
  all)
    step_fetch
    step_host_test
    step_mesa
    step_ios
    ;;
  *)
    echo "usage: $0 [fetch|host-test|mesa|ios|all]" >&2
    exit 2
    ;;
esac
