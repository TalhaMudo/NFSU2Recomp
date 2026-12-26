#!/bin/bash
# Binarius' script engine on macOS: installs Binary / Binarius mods (Unlimiter's data half, Detailed Map, ...).
#
#   tools/mods/binarius/build.sh        -> out/binarius/modinstall/modinstall
#
# 1. Clones nlgxzef's libraries at the commits of the Binarius v2.12 release into
#    out/binarius/src: Endscript, Darius = Nikki, CoreExtensions (MIT); Footman, the
#    managed JDLZ/HUFF/RAWW/COMP/RFPK codec Nikki uses since v2.12 (its repository has
#    no license file yet, nlgxzef/Footman#1; it goes out with the app until its
#    authors say otherwise); Binarius itself (GPL) only for its key list
#    Binary/Data/MainKeys/underground2.txt.
# 2. Applies patches/*.patch (macOS paths, Nikki data kept as read):
#    - Endscript unlock_memory / speedreflect: Path.Combine instead of "\"
#    - Nikki TPKBlock: the TPK's file name in the data is a Windows path
#    - Nikki CarTypeInfo: GeometryFileName with the game's "\", not the host's
#    - Nikki GCareerRace, Stage: unlock bytes and stage flags kept (Quick Race tracks)
#    - Nikki Texture: at most 8 mip levels, as the game loads
# 3. dotnet build of modinstall (needs the .NET SDK, 6 or later).
# 4. a self-contained single-file copy for the app (out/binarius/modinstall-app).
#
# Endscript version: modinstall says it is 2.12 (Program.cs), the version of these
# sources; a script that asks for more is refused, as Binarius refuses it.
set -e
ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"; cd "$ROOT"
HERE=tools/mods/binarius
OUT=out/binarius
mkdir -p "$OUT/src"

clone(){  # name commit
  local d="$OUT/src/$1"
  if [ ! -d "$d/.git" ]; then git clone -q "https://github.com/nlgxzef/$1.git" "$d"; fi
  git -C "$d" fetch -q --depth 1 origin "$2" 2>/dev/null || git -C "$d" fetch -q origin
  git -C "$d" checkout -q -f "$2"
  git -C "$d" clean -q -f -d
}
# Binarius v2.12 (2026-12-09)
clone Endscript      a54b4f15eba194db14774a456822ed33e03744c9
clone Darius         d11d67bbb15c25cf202b369056fc2e1af216b149
clone CoreExtensions 97beebb94711fbb13ab49eb8a75ffdd9138d8fad
clone Footman        e0ae36f7f238942acf695926605296cc3a6ef814
clone Binarius       3ef690aa96bd288db59538e5588e2fa7f660e3d5
git -C "$OUT/src/Endscript" apply "$ROOT/$HERE/patches/endscript.patch"
git -C "$OUT/src/Darius"    apply "$ROOT/$HERE/patches/darius.patch"

# the runner (its project file points at out/binarius/src)
mkdir -p "$OUT/modinstall-src"
cp "$HERE/modinstall/Program.cs" "$HERE/modinstall/modinstall.csproj" "$OUT/modinstall-src/"
DOTNET_CLI_TELEMETRY_OPTOUT=1 dotnet build "$OUT/modinstall-src/modinstall.csproj" -c Release \
    -p:PlatformTarget=AnyCPU -p:BinariusSrc="$ROOT/$OUT/src" -o "$OUT/modinstall" -nologo -v q
echo "built: $OUT/modinstall/modinstall"

# 4. the app's copy (pack.sh): .NET inside, one file, so players need no .NET.
#    PlatformTarget=AnyCPU: Nikki's project file asks for x86 in Release.
APPDIR="$OUT/modinstall-app"
rm -rf "$APPDIR.tmp"
DOTNET_CLI_TELEMETRY_OPTOUT=1 dotnet publish "$OUT/modinstall-src/modinstall.csproj" -c Release -r osx-arm64 \
    --self-contained true -p:PlatformTarget=AnyCPU -p:PublishSingleFile=true -p:EnableCompressionInSingleFile=true \
    -p:DebugType=none -p:GenerateDocumentationFile=false -p:BinariusSrc="$ROOT/$OUT/src" -o "$APPDIR.tmp" -nologo -v q
rm -rf "$APPDIR"; mkdir -p "$APPDIR/LICENSES"
cp "$APPDIR.tmp/modinstall" "$APPDIR/"
rm -rf "$APPDIR.tmp"
cp "$OUT/src/Endscript/LICENSE" "$APPDIR/LICENSES/Endscript.txt"
cp "$OUT/src/Darius/LICENSE" "$APPDIR/LICENSES/Darius.txt"
cp "$OUT/src/CoreExtensions/LICENSE.md" "$APPDIR/LICENSES/CoreExtensions.txt"
{ echo "Footman (https://github.com/nlgxzef/Footman), by 379Felipe & nlgxzef."
  echo "Its repository has no license file yet; asked in nlgxzef/Footman#1."
  echo "Included as part of Nikki (Darius) v2.12, which uses it; removed on its authors' request."
} > "$APPDIR/LICENSES/Footman.txt"
echo "built: $APPDIR/modinstall (for the app, .NET included)"
