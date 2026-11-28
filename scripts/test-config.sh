#!/bin/sh
# Offline verification: sh -n + config parsing + cycle rotation simulation.
# Usage: sh scripts/test-config.sh
set -e
root=$(cd "$(dirname "$0")/.." && pwd)
sh -n "$root/scripts/c1-config.sh"
sh -n "$root/scripts/app_daemon.dispatcher"
sh -n "$root/scripts/c1-switch"
sh -n "$root/scripts/S98c1-switch"
echo 'sh -n: all scripts OK'

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

printf '%s\n' '{"version":1,"boot_default":"c1pkg","hotkey":"HOME+ENTER","cycle":["c1store","c1pkg","original"],"debounce_ms":2500}' > "$tmp/good.json"
printf '%s\n' '{"version":1,' '  "boot_default": "c1pkg",' '  "hotkey": "VOLUMEUP+BACK",' '  "cycle": ["c1pkg", "c1store"],' '  "debounce_ms": 1500' '}' > "$tmp/pretty.json"
printf '%s\n' '{"version":1,"boot_default":"c1pkg","hotkey":"HOME+BACK","cycle":["c1store","original"],"debounce_ms":3000}' > "$tmp/correct.json"
printf '%s\n' '{ this is not json' > "$tmp/broken.json"
printf '%s\n' '{"version":1,"boot_default":"bogus","hotkey":"HOME+BACK","cycle":["c1store"],"debounce_ms":3000}' > "$tmp/badmode.json"
printf '%s\n' '{"version":1,"boot_default":"c1store","hotkey":"HOME+BACK","cycle":[],"debounce_ms":3000}' > "$tmp/emptycycle.json"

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

c1_config_load "$tmp/good.json"
check version 1 "$CFG_OK"
check boot_default c1pkg "$CFG_BOOT_DEFAULT"
check hotkey HOME+ENTER "$CFG_HOTKEY"
check cycle 'c1store c1pkg original' "$CFG_CYCLE"
check debounce_ms 2500 "$CFG_DEBOUNCE_MS"

c1_config_load "$tmp/pretty.json"
check pretty_cycle 'c1pkg c1store' "$CFG_CYCLE"
check pretty_hotkey VOLUMEUP+BACK "$CFG_HOTKEY"

c1_config_load "$tmp/correct.json"
check corrected_boot_default c1store "$CFG_BOOT_DEFAULT"

for bad in "$tmp/broken.json" "$tmp/badmode.json" "$tmp/emptycycle.json" "$tmp/nonexistent.json"; do
    c1_config_load "$bad" && result=0 || result=$?
    check "fallback $(basename "$bad") rc" 1 "$result"
    check "fallback $(basename "$bad") boot" c1store "$CFG_BOOT_DEFAULT"
    check "fallback $(basename "$bad") cycle" 'c1store c1pkg' "$CFG_CYCLE"
    check "fallback $(basename "$bad") debounce" 3000 "$CFG_DEBOUNCE_MS"
done

# Cycle rotation: mirror the selection algorithm from c1-switch.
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

echo 'ALL TESTS PASSED'
