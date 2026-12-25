#!/usr/bin/env bash
# nim.sh DIR: Nim into DIR (its bin/ holds nim), all from GitHub, which these builds need anyway:
#   1. the Nim team's own ready build of the release's very commit (github.com/nim-lang/nightlies),
#      its checksum checked: a few seconds, on a Mac too;
#   2. where that cannot be had, the compiler built from the release's sources: some minutes.
# (nim-lang.org's download, which setup-nim-action asks for, answered with something that is no
# archive on 25 December 2026, and every job of the run stopped there.)
#
# A newer Nim: its version, its commit (git ls-remote --tags https://github.com/nim-lang/Nim), the
# date in that commit's tag (git ls-remote --tags https://github.com/nim-lang/nightlies "*COMMIT")
# and the four checksums.
set -euo pipefail
version=2.4.4
commit=fb70e19b9ad56e973408e95ddbf90eced9c41ce9
built=2026-12-14
case "$(uname -s)-$(uname -m)" in
  Linux-x86_64)  system=linux_x64;    sum=8b6b8f7c633d2dd90051dbf22ab3b7cbac24a59d33dcf9a6426dceac2ac4ecd2 ;;
  Linux-aarch64) system=linux_arm64;  sum=b951de829180147c75f53cc253b0e10129a538d986de26d11096412612df879b ;;
  Darwin-arm64)  system=macosx_arm64; sum=5b68349437c9fad75e567863e0f0a5932829fd17a1dd40241cf78ab884056890 ;;
  Darwin-x86_64) system=macosx_x64;   sum=d1466f9227667db62a19b01c4c7511c803186c30ef4b7ad9d1d632143e91887b ;;
  *) system=""; sum="" ;;
esac
builds="${NIM_BUILDS:-https://github.com/nim-lang/nightlies/releases/download}"   # (a test's own)

dir="$1"
mkdir -p "$(dirname "$dir")"
dir="$(cd "$(dirname "$dir")" && pwd)/$(basename "$dir")"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

sha256() { if command -v sha256sum > /dev/null; then sha256sum "$1"; else shasum -a 256 "$1"; fi | cut -d' ' -f1; }

ready_build() {
  [ -n "$system" ] || return 1
  local line="${version%.*}"                       # 2.4, in the tag 2-4
  local url="$builds/$built-version-${line/./-}-$commit/nim-$version-$system.tar.xz"
  echo "Nim $version: $url"
  curl -fsSL --connect-timeout 15 --max-time 180 --retry 4 --retry-delay 3 -o "$work/nim.tar.xz" "$url" || return 1
  if [ "$(sha256 "$work/nim.tar.xz")" != "$sum" ]; then
    echo "Nim $version: not the file expected ($(wc -c < "$work/nim.tar.xz") bytes)"; return 1
  fi
  mkdir "$work/nim" && tar xJf "$work/nim.tar.xz" -C "$work/nim" --strip-components=1
}

from_sources() {
  echo "::warning::Nim $version is built from its sources: its ready build could not be had"
  rm -rf "$work/nim"
  git -c advice.detachedHead=false clone -q --depth 1 -b "v$version" https://github.com/nim-lang/Nim "$work/nim"
  [ "$(git -C "$work/nim" rev-parse HEAD)" = "$commit" ] || { echo "::error::Nim v$version is not $commit"; return 1; }
  # (build_all.sh's own steps, without the tools it ends with: nothing here uses them)
  (cd "$work/nim" && sh -ec '
    . ci/funs.sh
    nimBuildCsourcesIfNeeded
    bin/nim c --noNimblePath --skipUserCfg --skipParentCfg --hints:off koch
    ./koch boot -d:release --skipUserCfg --skipParentCfg --hints:off
  ' > "$work/build.log" 2>&1) || { tail -30 "$work/build.log"; return 1; }
}

ready_build || from_sources
rm -rf "$dir"
mv "$work/nim" "$dir"
"$dir/bin/nim" --version | head -1
