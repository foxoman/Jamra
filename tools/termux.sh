#!/bin/sh
# Jamra for Termux (aarch64): a program run from Termux's shell, its window on Termux:X11, and
# its package build/termux/jamra-termux_VERSION_aarch64.deb (pkg install ./jamra-termux_..._aarch64.deb).
#
# Built from Linux or macOS with clang + lld and the Android sysroot retroapk carries: the one it
# unpacked into ~/.retro/android-sysroot, else the kit's own archive of it, unpacked here (retroapk
# builds with the NDK where there is one, as on GitHub's machines, and then unpacks nothing);
# RETRO_SYSROOT_DIR names another. In Termux itself none of this is needed:
#   pkg install x11-repo && pkg install termux-x11-nightly libx11 nim clang
#   nim c -d:release -o:$PREFIX/bin/jamra src/jamra.nim
set -e
here="$(cd "$(dirname "$0")/.." && pwd)"
cd "$here"
v="$(sh tools/version.sh)"
sys="${RETRO_SYSROOT_DIR:-$(ls -d "$HOME"/.retro/android-sysroot/api24-* 2>/dev/null | head -n 1)}"
packed="$here/../retroui/tools/android/sysroot.tar.gz"
if [ -z "$sys" ] && [ -f "$packed" ]; then
  sys="$here/build/termux/sysroot"
  rm -rf "$sys"
  mkdir -p "$sys"
  tar xzf "$packed" -C "$sys"
fi
[ -f "$sys/usr/lib/aarch64-linux-android/24/crtbegin_dynamic.o" ] || {
  echo "termux.sh: no Android sysroot (clone retroui beside this folder, or set RETRO_SYSROOT_DIR)"; exit 1; }
lib="$sys/usr/lib/aarch64-linux-android/24"
rt="$sys/usr/lib/aarch64-linux-android/libclang_rt.builtins-aarch64-android.a"
prefix=/data/data/com.termux/files/usr
out="$here/build/termux"
mkdir -p "$out/toolchain"

# the compiler and the linker, as Termux's own clang builds a program: for Android 7 and newer,
# position-independent, 16 KB pages, Termux's libraries found by the program itself
cat > "$out/toolchain/cc" <<EOF
#!/bin/sh
exec clang --target=aarch64-linux-android24 --sysroot="$sys" -fPIE -DANDROID "\$@"
EOF
cat > "$out/toolchain/ld" <<EOF
#!/bin/sh
exec clang --target=aarch64-linux-android24 --sysroot="$sys" -fuse-ld=lld -nostdlib -pie \\
  -Wl,-z,max-page-size=16384 -Wl,-z,noexecstack -Wl,-plugin-opt=-emulated-tls \\
  -Wl,--dynamic-linker=/system/bin/linker64 -Wl,--enable-new-dtags -Wl,-rpath,$prefix/lib \\
  -L"$lib" "$lib/crtbegin_dynamic.o" "\$@" "$rt" -lc -lm -ldl "$rt" "$lib/crtend_android.o"
EOF
chmod +x "$out/toolchain/cc" "$out/toolchain/ld"

# (-d:useFork: Android 7's libc has no posix_spawn)
nim c -d:release -d:useFork --os:android --cpu:arm64 --cc:clang --clang.exe:"$out/toolchain/cc" \
  --clang.linkerexe:"$out/toolchain/ld" --passL:-Wl,--gc-sections --passC:-ffunction-sections \
  --passC:-fdata-sections --passL:-s --hints:off --nimcache:"$out/cache" -o:"$out/jamra" src/jamra.nim

# the package: the program, its entry in a desktop's menu, its icon
pkg="$out/pkg"
rm -rf "$pkg"
mkdir -p "$pkg/DEBIAN" "$pkg$prefix/bin" "$pkg$prefix/share/applications" \
  "$pkg$prefix/share/icons/hicolor/256x256/apps" "$pkg$prefix/share/doc/jamra"
cp "$out/jamra" "$pkg$prefix/bin/jamra"
chmod 755 "$pkg$prefix/bin/jamra"
cp assets/icon.png "$pkg$prefix/share/icons/hicolor/256x256/apps/jamra.png"
cp LICENSE NOTICE.md "$pkg$prefix/share/doc/jamra/"
cat > "$pkg$prefix/share/applications/jamra.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Jamra
Comment=A Hacker News reader
Exec=jamra %u
Icon=jamra
Categories=Network;News;
Terminal=false
EOF
size="$(du -sk "$pkg/data" | cut -f1)"
cat > "$pkg/DEBIAN/control" <<EOF
Package: jamra
Version: $v
Architecture: aarch64
Maintainer: Sultan Al Isaiee <sultan@foxoman.net>
Installed-Size: $size
Depends: libx11
Recommends: termux-x11-nightly, openssl
Homepage: https://github.com/foxoman/Jamra
Description: A Hacker News reader
 Jamra reads Hacker News: feeds, discussions, search, saved and offline
 stories, an account. Made with Retro Nim UI; its window opens on Termux:X11.
EOF
dpkg-deb --root-owner-group -Zxz --build "$pkg" "$out/jamra-termux_${v}_aarch64.deb" > /dev/null
ls -l "$out/jamra-termux_${v}_aarch64.deb"
