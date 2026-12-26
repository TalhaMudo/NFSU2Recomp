#!/bin/bash
# A new NFSU2 Unlimiter release, from GitHub to the North American engine, in one go.
#
#   tools/mods/ul_update.sh <plain NA v1.2 game folder> [tag]     (tag: default the latest release)
#
# 1. downloads the release's zip (out/ul_update/<tag>/), its SHA-256, extracts it;
#    stops if its script needs a newer Binarius than tools/mods/binarius builds
# 2. installs its data onto an APFS clone of the game folder (tools/mods/ul_install.sh)
# 3. lifts the plugin with no recorded sites (tools/mods/build_ul.sh ... -), links,
#    and runs the game once headless with ASIREC: the code the plugin patches
# 4. stops if the plugin imports a Win32 call the runtime doesn't have (runtime/asi.c
#    asi_nargs, runtime/win32_asi.c): that one needs writing by hand, then run again
# 5. builds again with that record (tools/mods/ul_record.txt), links, and runs the
#    game once more: every code patch honoured, no traps, no unresolved calls
# 6. writes launcher/UnlimiterRelease.swift (version, download, SHA-256s)
# Then: tools/verify/check.sh, a look in the game (Customize > Rims), ./pack.sh.
#
# The game folder is not changed.  out/ul_update/<tag>/game is the installed clone,
# for playing it by hand (NFSU2_DATA=... ./run.sh).
set -e
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"; cd "$ROOT"
GAME="$(cd "${1:?usage: ul_update.sh <plain NA v1.2 game folder> [tag]}" && pwd)"
EXE="$GAME/SPEED2.EXE"
[ "$(shasum -a 256 "$EXE" | cut -c1-64)" = f9dd86c054878ce6276beb07c1fd61874f7a1e4bf1f241b084c65b73e24168a7 ] \
  || { echo "$EXE is not the North American v1.2 SPEED2.EXE"; exit 1; }
[ ! -d "$GAME/scripts" ] || [ -z "$(ls -A "$GAME/scripts" 2>/dev/null)" ] \
  || echo "note: $GAME/scripts is not empty; the clone leaves it out"
API=https://api.github.com/repos/nlgxzef/NFSU2Unlimiter/releases
TAG="${2:-}"
if [ -z "$TAG" ]; then JSON=$(curl -fsSL "$API/latest"); else JSON=$(curl -fsSL "$API/tags/$TAG"); fi
read -r TAG URL SIZE NAME < <(printf '%s' "$JSON" | /usr/bin/python3 -I -c '
import json, sys
r = json.load(sys.stdin)
z = [a for a in r["assets"] if a["name"].lower().endswith(".zip")]
if len(z) != 1: sys.exit("the release has %d zip files" % len(z))
print(r["tag_name"], z[0]["browser_download_url"], z[0]["size"], z[0]["name"])')
[ -n "$URL" ] || { echo "no release found"; exit 1; }
VERSION="${TAG#v}"; VERSION="$(printf '%s' "$VERSION" | sed -E 's/\.0+([0-9])/.\1/g')"   # v4.0.0.0807 -> 4.0.0.807
W="$ROOT/out/ul_update/$TAG"; mkdir -p "$W"
echo "== NFSU2 Unlimiter $VERSION ($TAG): $NAME, $SIZE bytes"
[ -f "$W/$NAME" ] || curl -fL --progress-bar -o "$W/$NAME" "$URL"
[ "$(stat -f %z "$W/$NAME")" = "$SIZE" ] || { echo "the download is not $SIZE bytes"; exit 1; }
ZIPSHA=$(shasum -a 256 "$W/$NAME" | cut -c1-64)
rm -rf "$W/x"; mkdir -p "$W/x"; (cd "$W/x" && bsdtar -xf "../$NAME")
UL="$(dirname "$(find "$W/x" -name '_NFSU2_Unlimiter-Binarius.endlauncher' | head -1)")"
[ -f "$UL/_NFSU2_Unlimiter-Binarius.endlauncher" ] || { echo "no _NFSU2_Unlimiter-Binarius.endlauncher in $NAME"; exit 1; }
ASI="$(find "$UL" -iname 'NFSU2Unlimiter.asi' | head -1)"
[ -f "$ASI" ] || { echo "no NFSU2Unlimiter.asi in $NAME"; exit 1; }
ASISHA=$(shasum -a 256 "$ASI" | cut -c1-64)

# 1. the Binarius it needs, against the one modinstall says it is (Program.cs)
NEED=$(find "$UL" -iname '*.endscript' -exec grep -h -i -m1 -E '^[[:space:]]*version[[:space:]]' {} + \
       | awk '{print $2}' | sort -t. -k1,1n -k2,2n -k3,3n -k4,4n | tail -1)
HAVE=$(grep -oE 'Endscript\.Version\.Value = new System\.Version\([0-9, ]+\)' tools/mods/binarius/modinstall/Program.cs \
       | sed -E 's/.*\(([0-9, ]+)\)/\1/' | tr -d ' ' | tr ',' '.')
newer=$(printf '%s\n%s\n' "$HAVE" "$NEED" | sort -t. -k1,1n -k2,2n -k3,3n -k4,4n | tail -1)
if [ "$NEED" != "$HAVE" ] && [ "$newer" = "$NEED" ]; then
  echo "its script needs Binarius $NEED; tools/mods/binarius builds $HAVE: move the pins in"
  echo "tools/mods/binarius/build.sh to that release (and the version in modinstall/Program.cs), then run again"
  exit 1
fi
echo "   script for Binarius ${NEED:-?} (modinstall: $HAVE)"
[ -x out/binarius/modinstall/modinstall ] || bash tools/mods/binarius/build.sh

# 2. its data, onto a clone of the game
rm -rf "$W/game"; cp -cR "$GAME" "$W/game"; rm -rf "$W/game/scripts"
bash tools/mods/ul_install.sh "$UL" "$W/game" > "$W/install.log" 2>&1 || { tail -20 "$W/install.log"; exit 1; }
grep -E "errors after|error:|note:" "$W/install.log" | sed 's/^/   /'
grep -E "^ *error:" "$W/install.log" | grep -v -i speedreflect && { echo "the install reported errors (above)"; exit 1; }

run_once(){  # log [record]
  env ${2:+"ASIREC=$2"} NFSU2_DATA="$W/game" NOFOCUS=2 NOSOUND=1 NFSFULL=0 ALARM=30 ./run.sh headless > "$1" 2>&1 || true
}

# 3. pass 1: no sites; the run records what the plugin patches
bash tools/mods/build_ul.sh "$ASI" "$EXE" - > "$W/pass1.log" 2>&1 || { tail -20 "$W/pass1.log"; exit 1; }
grep -a -E "functions  |traps \(|MISSING" "$W/pass1.log" | sed 's/^/   /'
BUILD=na ./link.sh > "$W/link1.log" 2>&1 || { tail -20 "$W/link1.log"; exit 1; }
run_once "$W/record_run.log" "$W/record.txt"
grep -a -q "DllMain returned 1" "$W/record_run.log" || { grep -a "^asi:" "$W/record_run.log" | tail -20; echo "the plugin did not start"; exit 1; }

# 4. Win32 calls the runtime lacks
if grep -a -q "no argument count for" "$W/record_run.log"; then
  echo "the plugin imports calls the runtime doesn't have yet:"
  grep -a "no argument count for" "$W/record_run.log" | sed 's/^asi: no argument count for /   /'
  echo "add them to runtime/asi.c (asi_nargs) and runtime/win32_asi.c, then run this again"
  exit 1
fi
cp "$W/record.txt" tools/mods/ul_record.txt
echo "   $(wc -l < tools/mods/ul_record.txt | tr -d ' ') code ranges recorded"

# 5. pass 2: with the sites, then a check run
SKIP_UL_LIFT=1 bash tools/mods/build_ul.sh "$ASI" "$EXE" tools/mods/ul_record.txt > "$W/pass2.log" 2>&1 || { tail -20 "$W/pass2.log"; exit 1; }
BUILD=na ./link.sh > "$W/link2.log" 2>&1 || { tail -20 "$W/link2.log"; exit 1; }
run_once "$W/check_run.log"
grep -a -E "^asi: .*(loaded at|code patches)|indirect calls unresolved|unsupported instructions|traps:" "$W/check_run.log" | sed 's/^/   /'
grep -a -q "0 NOT HONOURED" "$W/check_run.log" || { echo "some code patches are not honoured (check_run.log)"; exit 1; }
grep -a -q "SOME UNBOUND" "$W/check_run.log" && { echo "some imports are unbound (check_run.log)"; exit 1; }
grep -a -q "indirect calls unresolved: 0" "$W/check_run.log" || { echo "unresolved indirect calls (check_run.log)"; exit 1; }

# 6. the launcher
cat > launcher/UnlimiterRelease.swift <<EOF
// Written by tools/mods/ul_update.sh: the NFSU2 Unlimiter release the North American
// engine's plugin code (gen/ul) was translated from.  Run that script for a new
// release instead of editing this file.
enum UnlimiterRelease {
    static let version = "$VERSION"
    static let tag = "$TAG"
    static let asset = "$NAME"
    static let size: Int64 = $(printf '%s' "$SIZE" | rev | sed -E 's/([0-9]{3})/\1_/g; s/_$//' | rev)
    static let zipSHA256 = "$ZIPSHA"
    static let pluginSHA256 = "$ASISHA"
}
EOF
echo "== done: NFSU2 Unlimiter $VERSION in the North American engine; launcher/UnlimiterRelease.swift written."
echo "   next: tools/verify/check.sh, the game by hand (NFSU2_DATA=$W/game ./run.sh), ./pack.sh"
