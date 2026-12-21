#!/bin/sh
# Jamra for FreeBSD 14 or NetBSD 10 (x86_64), built from Linux or macOS with zig 0.15:
# build/SYSTEM/jamra-VERSION-SYSTEM-x86_64.tar.gz (the program, its icon, a menu entry, install.sh).
#   sh tools/bsd.sh freebsd | netbsd
# Needs Nim, zig 0.15 and retroui's sources (RETRO_ZIG, RETROUI as in windows.sh).
# On the system itself: pkg install libX11 (FreeBSD), pkgin install libX11 (NetBSD).
set -e
here="$(cd "$(dirname "$0")/.." && pwd)"
cd "$here"
kit="${RETROUI:-$here/../retroui}"
[ -f "$kit/tools/zigcc.sh" ] || { echo "bsd.sh: retroui's sources not found at $kit (set RETROUI)"; exit 1; }
v="$(sh tools/version.sh)"
case "${1:-}" in
  freebsd) sys=freebsd; target=x86_64-freebsd.14.0 ;;
  netbsd) sys=netbsd; target=x86_64-netbsd.10.1 ;;
  *) echo "bsd.sh: freebsd or netbsd"; exit 1 ;;
esac
if [ -z "${RETRO_ZIG:-}" ]; then
  RETRO_ZIG="$(python3 -c 'import ziglang, os; print(os.path.join(os.path.dirname(ziglang.__file__), "zig"))' 2>/dev/null || command -v zig || true)"
fi
export RETRO_ZIG RETRO_ZIG_TARGET="$target"
out="build/$sys"
name="jamra-$v-$sys-x86_64"
rm -rf "$out/$name"
mkdir -p "$out/$name"
nim c -d:release --hints:off --os:"$sys" --cpu:amd64 --cc:clang --clang.exe:"$kit/tools/zigcc.sh" \
  --clang.linkerexe:"$kit/tools/zigcc.sh" --passL:-s --nimcache:"$out/cache" -o:"$out/$name/jamra" src/jamra.nim
cp assets/icon.png "$out/$name/jamra.png"
cp LICENSE NOTICE.md "$out/$name/"
cat > "$out/$name/jamra.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Jamra
Comment=A Hacker News reader
Exec=jamra %u
Icon=jamra
Categories=Network;News;
Terminal=false
EOF
cat > "$out/$name/install.sh" <<'EOF'
#!/bin/sh
# Puts Jamra under a prefix (/usr/local, or the one given: sh install.sh ~/.local).
set -e
p="${1:-/usr/local}"
d="$(cd "$(dirname "$0")" && pwd)"
mkdir -p "$p/bin" "$p/share/applications" "$p/share/icons/hicolor/256x256/apps"
install -m 755 "$d/jamra" "$p/bin/jamra"
install -m 644 "$d/jamra.desktop" "$p/share/applications/jamra.desktop"
install -m 644 "$d/jamra.png" "$p/share/icons/hicolor/256x256/apps/jamra.png"
echo "Jamra is in $p/bin/jamra"
EOF
chmod +x "$out/$name/install.sh"
tar -C "$out" -czf "$out/$name.tar.gz" "$name"
ls -l "$out/$name.tar.gz"
