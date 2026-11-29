#!/bin/sh
# Offline verification: sh -n + config parsing (v1/v2) + dispatcher fallback.
# Usage: sh scripts/test-config.sh
set -e
root=$(cd "$(dirname "$0")/.." && pwd)
sh -n "$root/scripts/c1-config.sh"
sh -n "$root/scripts/app_daemon.dispatcher"
sh -n "$root/scripts/c1-switch"
sh -n "$root/scripts/S98c1-switch"
sh -n "$root/scripts/S95c1-appstore"
echo 'sh -n: all scripts OK'

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# --- config fixtures -------------------------------------------------------
# v1: no enabled field -> all three modes enabled
printf '%s\n' '{"version":1,"boot_default":"c1pkg","hotkey":"HOME+ENTER","cycle":["c1store","c1pkg","original"],"debounce_ms":2500}' > "$tmp/good.json"
printf '%s\n' '{"version":1,' '  "boot_default": "c1pkg",' '  "hotkey": "VOLUMEUP+BACK",' '  "cycle": ["c1pkg", "c1store"],' '  "debounce_ms": 1500' '}' > "$tmp/pretty.json"
printf '%s\n' '{"version":1,"boot_default":"c1pkg","hotkey":"HOME+BACK","cycle":["c1store","original"],"debounce_ms":3000}' > "$tmp/correct.json"
printf '%s\n' '{ this is not json' > "$tmp/broken.json"
printf '%s\n' '{"version":1,"boot_default":"bogus","hotkey":"HOME+BACK","cycle":["c1store"],"debounce_ms":3000}' > "$tmp/badmode.json"
printf '%s\n' '{"version":1,"boot_default":"c1store","hotkey":"HOME+BACK","cycle":[],"debounce_ms":3000}' > "$tmp/emptycycle.json"

# v2 fixtures
printf '%s\n' '{"version":2,"boot_default":"c1store","hotkey":"HOME+BACK","enabled":["c1store","c1pkg"],"cycle":["c1store","c1pkg"],"debounce_ms":3000}' > "$tmp/v2.json"
printf '%s\n' '{"version":2,' '  "boot_default": "c1pkg",' '  "hotkey": "HOME+BACK",' '  "enabled": ["c1pkg", "original"],' '  "cycle": ["c1store", "c1pkg", "original"],' '  "debounce_ms": 3000' '}' > "$tmp/v2-pretty.json"
printf '%s\n' '{"version":2,"boot_default":"original","hotkey":"HOME+BACK","enabled":["c1pkg"],"cycle":["c1store","c1pkg"],"debounce_ms":3000}' > "$tmp/v2-correct.json"
printf '%s\n' '{"version":2,"boot_default":"c1store","hotkey":"HOME+BACK","enabled":[],"cycle":["c1store"],"debounce_ms":3000}' > "$tmp/v2-empty-enabled.json"
printf '%s\n' '{"version":2,"boot_default":"c1store","hotkey":"HOME+BACK","enabled":["c1store"],"cycle":[],"debounce_ms":3000}' > "$tmp/v2-empty-cycle.json"
printf '%s\n' '{"version":2,"boot_default":"c1store","hotkey":"HOME+BACK","enabled":["c1store","bogus"],"cycle":["c1store"],"debounce_ms":3000}' > "$tmp/v2-bad-enabled.json"
printf '%s\n' '{"version":2,"boot_default":"c1store","hotkey":"HOME+BACK","enabled":["c1store","c1pkg"],"cycle":["c1store"],"debounce_ms":0}' > "$tmp/v2-debounce-zero.json"

. "$root/scripts/c1-config.sh"

check() {
    label=$1 expected=$2 actual=$3
    if [ "$expected" = "$actual" ]; then
        echo "ok   $label: $actual"
    else
        echo "FAIL $label: expected [$expected], got [$actual]" >&2
        exit 1
    fi
}

# --- v1 compatibility -----------------------------------------------------
c1_config_load "$tmp/good.json"
check version 1 "$CFG_OK"
check boot_default c1pkg "$CFG_BOOT_DEFAULT"
check hotkey HOME+ENTER "$CFG_HOTKEY"
check 'v1 enabled default' 'c1store c1pkg original' "$CFG_ENABLED"
check cycle 'c1store c1pkg original' "$CFG_CYCLE"
check debounce_ms 2500 "$CFG_DEBOUNCE_MS"

c1_config_load "$tmp/pretty.json"
check pretty_cycle 'c1pkg c1store' "$CFG_CYCLE"
check pretty_hotkey VOLUMEUP+BACK "$CFG_HOTKEY"
check 'pretty enabled default' 'c1store c1pkg original' "$CFG_ENABLED"

c1_config_load "$tmp/correct.json"
# v1: enabled defaults to all modes, so boot_default=c1pkg is valid (no correction).
check corrected_boot_default c1pkg "$CFG_BOOT_DEFAULT"

# --- v2 parsing -----------------------------------------------------------
c1_config_load "$tmp/v2.json"
check 'v2 ok' 1 "$CFG_OK"
check 'v2 enabled' 'c1store c1pkg' "$CFG_ENABLED"
check 'v2 cycle' 'c1store c1pkg' "$CFG_CYCLE"
check 'v2 boot' c1store "$CFG_BOOT_DEFAULT"

c1_config_load "$tmp/v2-pretty.json"
check 'v2 pretty enabled' 'c1pkg original' "$CFG_ENABLED"
check 'v2 pretty cycle filtered' 'c1pkg original' "$CFG_CYCLE"
check 'v2 pretty boot in enabled' c1pkg "$CFG_BOOT_DEFAULT"

# boot_default outside enabled -> first enabled; cycle filtered to subset
c1_config_load "$tmp/v2-correct.json"
check 'v2 corrected boot' c1pkg "$CFG_BOOT_DEFAULT"
check 'v2 corrected cycle' 'c1pkg' "$CFG_CYCLE"

# empty enabled -> whole file invalid -> defaults
c1_config_load "$tmp/v2-empty-enabled.json" && result=0 || result=$?
check 'v2 empty-enabled rc' 1 "$result"
check 'v2 empty-enabled fallback enabled' 'c1store c1pkg' "$CFG_ENABLED"
check 'v2 empty-enabled fallback cycle' 'c1store c1pkg' "$CFG_CYCLE"

# empty cycle -> enabled list
c1_config_load "$tmp/v2-empty-cycle.json"
check 'v2 empty-cycle -> enabled' 'c1store' "$CFG_CYCLE"

# debounce_ms=0 is legal (c1-switch clamps to 1s minimum)
c1_config_load "$tmp/v2-debounce-zero.json"
check 'v2 debounce-zero ok' 1 "$CFG_OK"
check 'v2 debounce-zero value' 0 "$CFG_DEBOUNCE_MS"

# invalid enabled mode -> fallback
c1_config_load "$tmp/v2-bad-enabled.json" && result=0 || result=$?
check 'v2 bad-enabled rc' 1 "$result"
check 'v2 bad-enabled fallback enabled' 'c1store c1pkg' "$CFG_ENABLED"

# --- fallback for broken files -------------------------------------------
# Empty cycle is no longer an error: per v2 it becomes the enabled list.
c1_config_load "$tmp/emptycycle.json"
check 'v1 empty-cycle -> enabled' 'c1store c1pkg original' "$CFG_CYCLE"
for bad in "$tmp/broken.json" "$tmp/badmode.json" "$tmp/nonexistent.json"; do
    c1_config_load "$bad" && result=0 || result=$?
    check "fallback $(basename "$bad") rc" 1 "$result"
    check "fallback $(basename "$bad") boot" c1store "$CFG_BOOT_DEFAULT"
    check "fallback $(basename "$bad") enabled" 'c1store c1pkg' "$CFG_ENABLED"
    check "fallback $(basename "$bad") cycle" 'c1store c1pkg' "$CFG_CYCLE"
    check "fallback $(basename "$bad") debounce" 3000 "$CFG_DEBOUNCE_MS"
done

# --- cycle rotation -------------------------------------------------------
next_mode() {
    cycle=$1 current=$2
    set -- $cycle
    next=$1
    found=0
    for mode in $cycle; do
        if [ "$found" -eq 1 ]; then
            next=$mode
            break
        fi
        [ "$mode" = "$current" ] && found=1
    done
    printf '%s\n' "$next"
}

check 'cycle c1store->c1pkg' c1pkg "$(next_mode 'c1store c1pkg' c1store)"
check 'cycle c1pkg->c1store' c1store "$(next_mode 'c1store c1pkg' c1pkg)"
check 'cycle last->first' c1store "$(next_mode 'c1store c1pkg original' original)"
check 'cycle middle' original "$(next_mode 'c1store c1pkg original' c1pkg)"
check 'cycle unknown->first' c1store "$(next_mode 'c1store c1pkg' bogus)"
check 'single-item cycle' c1pkg "$(next_mode 'c1pkg' c1pkg)"

# --- dispatcher fallback simulation --------------------------------------
# Run the dispatcher in a subshell with fake binaries. The stock loop and
# "sleep forever" paths are intercepted by a fake sleep that exits with a
# marker, so no real waiting or launcher is ever started.
tmp_bin=$tmp/bin
mkdir -p "$tmp_bin"
# Fake launcher binaries record a marker in a file (their stdout is redirected
# to /dev/null by the dispatcher) and kill the dispatcher (their parent) so
# the infinite service loop never actually loops in the test.
make_fake() {
    path=$1 marker=$2
    printf '%s\n' '#!/bin/sh' "printf '%s\\n' '$marker' >> /tmp/c1-test-marker.log" \
        'exit 0' > "$path"
    chmod +x "$path"
}
make_fake "$tmp_bin/mpenMain" ORIGINAL-STARTED
make_fake "$tmp_bin/sleep" SLEEP-FOREVER

run_dispatcher() {
    # $1 = target mode, rest = env overrides (VAR=value)
    target=$1
    shift
    printf '%s\n' "$target" > "$tmp/runtime-target"
    rm -f /tmp/c1-test-marker.log
    set +e
    env PATH="$tmp_bin:$PATH" \
        C1_TEST_ONCE=1 \
        C1_RUNTIME_FILE="$tmp/runtime-target" \
        C1_LEGACY_BOOT_FILE="$tmp/no-such-legacy" \
        C1_CONFIG_FILE="$tmp/no-such-config" \
        C1_LAUNCHER_BIN="$tmp/missing-launcher" \
        C1_PTYBRIDGE_BIN="$tmp/missing-bridge" \
        C1_PKG_BIN="$tmp/missing-pkg" \
        C1_ORIGINAL_BIN="$tmp_bin/mpenMain" \
        C1_SLEEP_BIN="$tmp_bin/sleep" \
        "$@" sh "$root/scripts/app_daemon.dispatcher" >/dev/null 2>&1
    set -e
    cat /tmp/c1-test-marker.log 2>/dev/null || :
}

read_marker() {
    # Prints the marker recorded by the fake binary, or NOT-STARTED.
    head -n 1 /tmp/c1-test-marker.log 2>/dev/null || :
}

# All target modes with missing binaries must reach the stock loop.
run_dispatcher c1store
check 'c1store missing -> original' ORIGINAL-STARTED "$(read_marker)"
run_dispatcher c1pkg
check 'c1pkg missing -> original' ORIGINAL-STARTED "$(read_marker)"
run_dispatcher original
check 'original target -> original' ORIGINAL-STARTED "$(read_marker)"

# working c1store binary -> exec path
make_fake "$tmp/launcher-ok" C1STORE-STARTED
run_dispatcher c1store C1_LAUNCHER_BIN="$tmp/launcher-ok"
check 'c1store available -> launcher' C1STORE-STARTED "$(read_marker)"

# working c1pkg bridge/pkg -> exec path
make_fake "$tmp/bridge-ok" C1PKG-STARTED
make_fake "$tmp/pkg-ok" C1PKG-STARTED
run_dispatcher c1pkg C1_PTYBRIDGE_BIN="$tmp/bridge-ok" C1_PKG_BIN="$tmp/pkg-ok"
check 'c1pkg available -> bridge' C1PKG-STARTED "$(read_marker)"

# original binary also missing -> quiet sleep loop (no echo spam)
run_dispatcher c1store C1_ORIGINAL_BIN="$tmp/missing-original"
check 'no binaries -> quiet sleep' SLEEP-FOREVER "$(read_marker)"

echo 'ALL TESTS PASSED'
