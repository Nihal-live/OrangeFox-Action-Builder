#!/usr/bin/env bash
set -Eeuo pipefail

ROOT="$PWD"
KERNEL_REPO="${KERNEL_REPO:-https://github.com/Nihal-live/Erabous_Kernel.git}"
KERNEL_BRANCH="${KERNEL_BRANCH:-main}"
DEFCONFIG="${KERNEL_DEFCONFIG:-vendor/xiaomi/miatoll_defconfig}"
NEUTRON_TAG="${NEUTRON_TAG:-06092026}"
NEUTRON_DIR="$HOME/neutron-clang"
export CCACHE_DIR="$HOME/.ccache-kernel"
LOG="$ROOT/kernel_build.log"
exec > >(tee -a "$LOG") 2>&1
trap 'rc=$?; echo "Kernel job failed at line ${LINENO} (exit $rc)"; df -h /; exit "$rc"' ERR

echo "Building $KERNEL_REPO@$KERNEL_BRANCH for miatoll"
df -h /
sudo apt-get update -qq
sudo apt-get install -y -qq bc bison flex libssl-dev libelf-dev zip zstd ccache clang lld llvm gcc-aarch64-linux-gnu g++-aarch64-linux-gnu
sudo apt-get clean
sudo rm -rf /var/lib/apt/lists/*
df -h /

TARBALL="${TMPDIR:-/tmp}/neutron-clang-${NEUTRON_TAG}.tar.zst"
if [ ! -x "$NEUTRON_DIR/bin/clang" ]; then
  curl -fL --retry 4 --retry-delay 4 -o "$TARBALL" "https://github.com/Neutron-Toolchains/clang-build-catalogue/releases/download/${NEUTRON_TAG}/neutron-clang-${NEUTRON_TAG}.tar.zst"
  mkdir -p "$NEUTRON_DIR"
  tar --use-compress-program=unzstd -xf "$TARBALL" -C "$NEUTRON_DIR"
  if [ ! -x "$NEUTRON_DIR/bin/clang" ]; then
    found=$(find "$NEUTRON_DIR" -maxdepth 4 -type f -path '*/bin/clang' | head -1)
    [ -n "$found" ] || { echo "Neutron archive has no clang"; exit 1; }
    NEUTRON_DIR=$(dirname "$(dirname "$found")")
  fi
fi
export PATH="$NEUTRON_DIR/bin:$PATH"
for t in clang clang++ ld.lld llvm-ar llvm-nm llvm-objcopy llvm-objdump llvm-readelf llvm-strip llvm-size; do
  [ -x "$NEUTRON_DIR/bin/$t" ] || { echo "Neutron missing $t"; exit 1; }
done
clang --version | head -2

# Fail early if this Neutron release cannot accept Erabous' Polly flags.
POLLY=(-mllvm -polly -mllvm -polly-ast-use-context -mllvm -polly-detect-keep-going -mllvm -polly-invariant-load-hoisting -mllvm -polly-vectorizer=stripmine -mllvm -polly-loopfusion-greedy=1 -mllvm -polly-reschedule=1 -mllvm -polly-postopts=1 -mllvm -polly-scheduling=dynamic -mllvm -polly-scheduling-chunksize=1 -mllvm -polly-run-dce)
printf 'int f(int a,int b){return a*b+1;}\n' >/tmp/polly.c
clang -target aarch64-linux-gnu -O2 "${POLLY[@]}" -c /tmp/polly.c -o /tmp/polly.o

mkdir -p "$CCACHE_DIR" /tmp/ccache-bin
ccache --set-config=max_size=2G
ccache --set-config=compression=true
for t in clang clang++; do ln -sf "$(command -v ccache)" "/tmp/ccache-bin/$t"; done
export PATH="/tmp/ccache-bin:$PATH"
ccache -z

git clone --depth 1 --branch "$KERNEL_BRANCH" "$KERNEL_REPO" "$ROOT/kernel_src"
cd "$ROOT/kernel_src"
git log -1 --oneline
bash "$ROOT/ports/yuki-touchscreen/install.sh" "$PWD"
sed -i '/^[[:space:]]*source "drivers\/kernelsu\/Kconfig"[[:space:]]*$/d' drivers/Kconfig
sed -i '/CONFIG_KSU.*kernelsu/d' drivers/Makefile
make O=out ARCH=arm64 "$DEFCONFIG"
./scripts/config --file out/.config \
  --enable TOUCHSCREEN_COMMON --enable TOUCHSCREEN_FTS_SPI \
  --enable EROFS_FS --enable EROFS_FS_XATTR --enable EROFS_FS_POSIX_ACL \
  --enable EROFS_FS_SECURITY --enable EROFS_FS_ZIP \
  --enable RD_GZIP --enable RD_BZIP2 --enable RD_LZMA --enable RD_XZ --enable RD_LZO --enable RD_LZ4 \
  --enable HZ_300 --enable IOSCHED_DEADLINE --enable CPU_FREQ_GOV_SCHEDUTIL --enable BLK_DEV_THROTTLING \
  --disable KSU --disable KSU_SUSFS --disable TOUCHSCREEN_NT36xxx_HOSTDL_SPI --disable TOUCHSCREEN_AAABBB_TOUCHFEATURE
make O=out ARCH=arm64 olddefconfig
for option in CONFIG_EROFS_FS CONFIG_EROFS_FS_ZIP CONFIG_RD_GZIP CONFIG_RD_BZIP2 CONFIG_RD_LZMA CONFIG_RD_XZ CONFIG_RD_LZO CONFIG_RD_LZ4; do
  grep -qx "${option}=y" out/.config || { echo "Required config missing: $option"; exit 1; }
done
! grep -Eq '^CONFIG_KSU(_[A-Z0-9_]+)?=(y|m)$' out/.config
./scripts/config --file out/.config --enable DEBUG_INFO_DWARF4 --disable DEBUG_INFO_DWARF5 || true
make O=out ARCH=arm64 olddefconfig

make O=out ARCH=arm64 LLVM=1 LLVM_IAS=1 \
  CC=/tmp/ccache-bin/clang HOSTCC=/tmp/ccache-bin/clang HOSTCXX="$NEUTRON_DIR/bin/clang++" \
  CLANG_TRIPLE=aarch64-linux-gnu- CROSS_COMPILE=aarch64-linux-gnu- \
  LD="$NEUTRON_DIR/bin/ld.lld" AR="$NEUTRON_DIR/bin/llvm-ar" \
  NM="$NEUTRON_DIR/bin/llvm-nm" OBJCOPY="$NEUTRON_DIR/bin/llvm-objcopy" \
  OBJDUMP="$NEUTRON_DIR/bin/llvm-objdump" READELF="$NEUTRON_DIR/bin/llvm-readelf" \
  STRIP="$NEUTRON_DIR/bin/llvm-strip" OBJSIZE="$NEUTRON_DIR/bin/llvm-size" \
  CONFIG_NO_ERROR_ON_MISMATCH=y -j2 Image.gz-dtb

IMAGE=out/arch/arm64/boot/Image.gz-dtb
[ -s "$IMAGE" ] || { echo 'Image.gz-dtb missing'; exit 1; }
mkdir -p "$ROOT/kernel_out/dtbs"
cp -v "$IMAGE" "$ROOT/kernel_out/"
find out/arch/arm64/boot/dts -name '*atoll*.dtb' -exec cp -v {} "$ROOT/kernel_out/dtbs/" \; 2>/dev/null || true
ccache -s
rm -rf "$ROOT/kernel_src"
df -h /
