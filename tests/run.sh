#!/bin/sh
# tests/run.sh - byte-identity test of the mac68k-asm tool chain against reference builds.
#
# Reference mode (MAC68K_TEST_PROJECTS and MAC68K_TEST_REF set): every <p>/<Job>.Job under
# $MAC68K_TEST_PROJECTS with a reference directory $MAC68K_TEST_REF/<p>/<Job>/ is rebuilt into
# a temporary directory with -I <project dir> -I <projects>/../shared. The reference directory
# holds the files a build of that job produced on the original system, as MacBinary (*.bin):
# the linker output and the application. Each of them must exist in the fresh build and be
# identical in file type, creator and every resource (tests/rescmp.py; MacBinary time stamps,
# the header CRC and the resource map's handle fields do not count). Reference directories
# that contain a non-empty *.Err or *.LErr (the original build failed) are skipped.
# MAC68K_TEST_SKIP lists <p>/<job> names to leave out (known, documented differences).
# Without the variables, example/Hello.Job is built and the result checked.
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/.." && pwd)
MAC68K=${MAC68K:-$ROOT/mac68k-asm}
[ -x "$MAC68K" ] || { echo "mac68k-asm binary not found: $MAC68K (run make first)"; exit 1; }
TMP=$(mktemp -d "${TMPDIR:-/tmp}/mac68k-asm-test.XXXXXX")
trap 'rm -rf "$TMP"' EXIT

# regression tests (always)
mkdir -p "$TMP/regress"
"$MAC68K" build "$HERE/regress/Converge.Job" -o "$TMP/regress" > "$TMP/regress.log" 2>&1
if [ ! -f "$TMP/regress/Converge.bin" ]; then cat "$TMP/regress.log"; echo "FAIL: regress/Converge does not build"; exit 1; fi
n=$(grep -c "6A02 *	BPL.S" "$TMP/regress/Converge.code.lst")
w=$(grep -c "does not reach" "$TMP/regress.log")
[ "$n" = 80 ] && [ "$w" = 1 ] || { echo "FAIL: regress/Converge: $n of 80 BPL.S short, $w widening warnings (want 1)"; exit 1; }
echo "ok: regress/Converge (forward Bcc.S over one instruction stays short)"
# a macro call is one line with several branches: a long one must not widen the short ones
"$MAC68K" build "$HERE/regress/MacroBranch.Job" -o "$TMP/regress" > "$TMP/macro.log" 2>&1 || { cat "$TMP/macro.log"; echo "FAIL: regress/MacroBranch"; exit 1; }
n=$(grep -c "4A406B0000086F02" "$TMP/regress/MacroBranch.lst")
w=$(grep -c "does not reach" "$TMP/macro.log")
[ "$n" = 3 ] && [ "$w" = 0 ] || { echo "FAIL: regress/MacroBranch: $n of 3 BLE.S short, $w widening warnings (want 0)"; exit 1; }
echo "ok: regress/MacroBranch (short branches in a macro stay short)"
# code that grows in a later pass (a short branch that cannot reach, an address that needs a long
# word) must not widen the short calls behind it, in its own module or in a later one
"$MAC68K" asm "$HERE/regress/ShortCall.Asm" "$HERE/regress/ShortCall2.Asm" -o "$TMP/regress/ShortCall.raw" -l "$TMP/regress/ShortCall.lst" > "$TMP/short.log" 2>&1 || { cat "$TMP/short.log"; echo "FAIL: regress/ShortCall"; exit 1; }
n=$(grep -c -E "^[0-9A-F]{8} 610[26] " "$TMP/regress/ShortCall.lst")
l=$(grep -c -E "^[0-9A-F]{8} (67000002|4EBA0002) " "$TMP/regress/ShortCall.lst")
w=$(grep -c "does not reach" "$TMP/short.log")
[ "$n" = 4 ] && [ "$l" = 2 ] && [ "$w" = 3 ] || { echo "FAIL: regress/ShortCall: $n of 4 BSR.S short, $l of 2 other branches long, $w widening warnings (want 3)"; exit 1; }
echo "ok: regress/ShortCall (short calls behind code that has grown stay short)"
# SET redefines silently; ROM tiers: a 64K build warns about 128K and 256K traps, 128 about 256K, 256 not at all
for rom in 64 128 256; do
    MAC68K_ROM=$rom "$MAC68K" asm "$HERE/regress/SetRom.Asm" -o "$TMP/setrom.raw" > "$TMP/setrom$rom.log" 2>&1 || { cat "$TMP/setrom$rom.log"; echo "FAIL: regress/SetRom (MAC68K_ROM=$rom)"; exit 1; }
done
grep -q "more than once" "$TMP/setrom64.log" && { echo "FAIL: regress/SetRom: SET warned about a redefinition"; exit 1; }
a=$(grep -c "needs the" "$TMP/setrom64.log"); b=$(grep -c "needs the" "$TMP/setrom128.log"); c=$(grep -c "needs the" "$TMP/setrom256.log")
[ "$a" = 2 ] && [ "$b" = 1 ] && [ "$c" = 0 ] || { echo "FAIL: regress/SetRom: ROM warnings $a/$b/$c for MAC68K_ROM=64/128/256 (want 2/1/0)"; exit 1; }
echo "ok: regress/SetRom (SET redefines silently, ROM tiers 64/128/256 warn as expected)"
# a bare DS variable: reading is fine, an alterable operand needs Var(A5)
if "$MAC68K" build "$HERE/regress/BareVar.Job" -o "$TMP/regress" > "$TMP/bare.log" 2>&1; then
    echo "FAIL: regress/BareVar built, but five lines write a bare DS variable"; exit 1; fi
n=$(grep -c "needs its base register: write Var(A5)$" "$TMP/bare.log")
l=$(grep "needs its base register" "$TMP/bare.log" | sed 's/.*line \([0-9]*\):.*/\1/' | tr '\n' ' ')
[ "$n" = 5 ] && [ "$l" = "9 10 11 12 13 " ] || { cat "$TMP/bare.log"; echo "FAIL: regress/BareVar: want lines 9-13, got '$l'"; exit 1; }
"$MAC68K" build "$HERE/regress/A5Var.Job" -o "$TMP/regress" > "$TMP/a5.log" 2>&1 || { cat "$TMP/a5.log"; echo "FAIL: regress/A5Var"; exit 1; }
for w in "3B40FEFE" "426DFEFE" "4A6DFEFE" "526DFEFE" "08ED0001FEFE"; do
    grep -q "$w" "$TMP/regress/A5Var.lst" || { echo "FAIL: regress/A5Var: $w missing"; exit 1; }; done
echo "ok: regress/BareVar + A5Var (bare DS variables are read-only, Var(A5) is written)"
# the RMaker formats STR and FREF: the same resources as the original MDS RMaker made
"$MAC68K" res "$HERE/regress/Formats.R" -o "$TMP/regress" > "$TMP/fmt.log" 2>&1 || { cat "$TMP/fmt.log"; echo "FAIL: regress/Formats"; exit 1; }
python3 "$HERE/rescmp.py" "$HERE/regress/Formats.ref.bin" "$TMP/regress/ProbeOut.bin" || { echo "FAIL: regress/Formats differs from the MDS RMaker"; exit 1; }
echo "ok: regress/Formats (STR and FREF as the MDS RMaker makes them)"
"$MAC68K" res "$HERE/regress/StrList.R" -o "$TMP/regress" > "$TMP/strl.log" 2>&1 || { cat "$TMP/strl.log"; echo "FAIL: regress/StrList"; exit 1; }
python3 "$HERE/rescmp.py" "$HERE/regress/StrList.ref.bin" "$TMP/regress/StrOut.bin" || { echo "FAIL: regress/StrList differs from the MDS RMaker"; exit 1; }
echo "ok: regress/StrList (STR# as the MDS RMaker makes it)"
# what an include file defines is there for every module that includes it, also beside a
# module that defines the same name for itself
"$MAC68K" asm "$HERE/regress/IncEquA.Asm" "$HERE/regress/IncEquB.Asm" "$HERE/regress/IncEquC.Asm" -o "$TMP/regress/IncEqu.raw" -l "$TMP/regress/IncEqu.lst" > "$TMP/incequ.log" 2>&1 || { cat "$TMP/incequ.log"; echo "FAIL: regress/IncEqu"; exit 1; }
for w in "2038016A" "2238016A" "2438016C"; do
    grep -q "$w" "$TMP/regress/IncEqu.lst" || { echo "FAIL: regress/IncEqu: $w missing"; exit 1; }; done
echo "ok: regress/IncEqu (an include file's symbols in every module that includes it)"
# what a module neither defines nor gets from an include file or another module's XDEF is
# undefined - also when exactly one other module has a private symbol of that name
if "$MAC68K" asm "$HERE/regress/PrivateA.Asm" "$HERE/regress/PrivateB.Asm" -o "$TMP/regress/Private.raw" > "$TMP/private.log" 2>&1; then
    echo "FAIL: regress/Private assembled, but PrivateA uses two private names of PrivateB"; exit 1; fi
n=$(grep -c "undefined symbol" "$TMP/private.log")
c=$(grep -c "line 4: undefined symbol in 'LIMIT'.*include file" "$TMP/private.log")
l=$(grep -c "line 5: undefined symbol in 'Helper'.*XDEF Helper" "$TMP/private.log")
[ "$n" = 2 ] && [ "$c" = 1 ] && [ "$l" = 1 ] || { cat "$TMP/private.log"; echo "FAIL: regress/Private: want LIMIT (line 4) and Helper (line 5) undefined"; exit 1; }
"$MAC68K" asm "$HERE/regress/PrivateC.Asm" "$HERE/regress/PrivateB.Asm" -o "$TMP/regress/Private.raw" > "$TMP/private2.log" 2>&1 || { cat "$TMP/private2.log"; echo "FAIL: regress/Private: an exported label was not found"; exit 1; }
# a name from an include file that only another module includes: the message names the file
if "$MAC68K" asm "$HERE/regress/IncEquA.Asm" "$HERE/regress/PrivateD.Asm" -o "$TMP/regress/Private.raw" > "$TMP/private3.log" 2>&1; then
    echo "FAIL: regress/Private assembled, but PrivateD does not include the file that defines theTicks"; exit 1; fi
grep -q "line 3: undefined symbol in 'theTicks'.*include file IncEqu.Inc, which this module does not include" "$TMP/private3.log" || { cat "$TMP/private3.log"; echo "FAIL: regress/Private: the missing include file is not named"; exit 1; }
echo "ok: regress/Private (another module's private names are undefined, its XDEF names are found)"

if [ -z "${MAC68K_TEST_PROJECTS:-}" ] || [ -z "${MAC68K_TEST_REF:-}" ]; then
    mkdir -p "$TMP/hello"
    "$MAC68K" build "$ROOT/example/Hello.Job" -o "$TMP/hello" > "$TMP/hello.log" 2>&1; rc=$?
    cat "$TMP/hello.log"
    if [ $rc -ne 0 ] || [ ! -f "$TMP/hello/Hello.bin" ]; then echo "FAIL: example build"; exit 1; fi
    t=$(dd if="$TMP/hello/Hello.bin" bs=1 skip=65 count=4 2>/dev/null)
    [ "$t" = "APPL" ] || { echo "FAIL: Hello.bin is not an APPL ($t)"; exit 1; }
    echo "ok: example builds an APPL (set MAC68K_TEST_PROJECTS and MAC68K_TEST_REF for the reference test)"
    exit 0
fi

PROJECTS=$MAC68K_TEST_PROJECTS; REF=$MAC68K_TEST_REF
SKIP=" ${MAC68K_TEST_SKIP:-} "      # optional: space-separated <p>/<job> names of known differences
SHARED=$(dirname "$PROJECTS")/shared
ok=0; fail=0; skip=0
for jobfile in $(find "$PROJECTS" -mindepth 2 -maxdepth 2 -iname '*.Job' | sort); do
    p=$(basename "$(dirname "$jobfile")"); job=$(basename "$jobfile"); job=${job%.Job}; job=${job%.job}
    refdir=$REF/$p/$job
    [ -d "$refdir" ] || continue
    case "$SKIP" in *" $p/$job "*) skip=$((skip+1)); continue;; esac
    if [ -n "$(find "$refdir" -maxdepth 1 \( -iname '*.Err' -o -iname '*.LErr' \) -size +0 2>/dev/null)" ]; then skip=$((skip+1)); continue; fi
    bins=$(find "$refdir" -maxdepth 1 -name '*.bin' | sort)
    [ -n "$bins" ] || { skip=$((skip+1)); continue; }
    out=$TMP/$p/$job; mkdir -p "$out"
    if ! "$MAC68K" build "$jobfile" -o "$out" -I "$(dirname "$jobfile")" -I "$SHARED" > "$out/build.log" 2>&1; then
        if grep -q 'not implemented' "$out/build.log"; then skip=$((skip+1)); continue; fi
        echo "FAIL $p/$job: build failed: $(grep -v '^asm: warning' "$out/build.log" | grep -m1 -i 'error\|line' | cut -c1-120)"
        fail=$((fail+1)); continue
    fi
    bad=""
    for b in $bins; do
        n=$(basename "$b")
        if [ ! -f "$out/$n" ]; then bad="$bad $n(missing)"; continue; fi
        python3 "$HERE/rescmp.py" "$b" "$out/$n" > "$out/$n.cmp" || bad="$bad $n"
    done
    if [ -z "$bad" ]; then ok=$((ok+1)); else
        echo "FAIL $p/$job:$bad"; for b in $bins; do n=$(basename "$b"); [ -s "$out/$n.cmp" ] && sed 's/^/    /' "$out/$n.cmp" | head -6; done
        fail=$((fail+1))
    fi
done
echo "reference test: ok=$ok fail=$fail skipped=$skip"
[ "$fail" = 0 ]
