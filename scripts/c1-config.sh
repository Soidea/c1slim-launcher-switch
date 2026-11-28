#!/bin/sh
# Shared user-configuration parser for C1-Slim launcher switching.
# Pure POSIX shell: only sed/grep/tr are needed (busybox versions are fine).
# Sourced by /etc/app_daemon, /usr/data/c1/bin/c1-switch and
# /etc/init.d/S98c1-switch.
#
# Public API:
#   c1_config_defaults             reset all CFG_* to the documented defaults
#   c1_config_load [file]          parse JSON into CFG_*; return 1 on fallback
#   c1_ied_ensure_hotkey [hotkey]  make <hotkey> = /usr/data/c1/bin/c1-switch
#                                  the single managed line in ied's [Keys]
#
# After c1_config_load:
#   CFG_OK           1 = valid config loaded, 0 = default values in use
#   CFG_BOOT_DEFAULT one of c1store / c1pkg / original
#   CFG_HOTKEY       input-event-daemon key combination
#   CFG_CYCLE        space separated mode list
#   CFG_DEBOUNCE_MS  hotkey debounce in milliseconds

C1_CONFIG_FILE=/usr/data/c1/launcher-config.json
C1_IED_CONF=/etc/input-event-daemon.conf
C1_SWITCH_BIN=/usr/data/c1/bin/c1-switch
C1_JSON_FLAT=

c1_config_defaults() {
    CFG_OK=0
    CFG_BOOT_DEFAULT=c1store
    CFG_HOTKEY=HOME+BACK
    CFG_CYCLE='c1store c1pkg'
    CFG_DEBOUNCE_MS=3000
}

c1_valid_mode() {
    case "$1" in
        c1store|c1pkg|original) return 0 ;;
        *) return 1 ;;
    esac
}

# Flatten the JSON first so pretty-printed multi-line arrays can be matched
# with a single sed expression. All extraction helpers read $C1_JSON_FLAT.
c1_json_string() {
    printf '%s\n' "$C1_JSON_FLAT" |
        sed -n "s/.*\"$1\"[[:space:]]*:[[:space:]]*\"\([^\"]*\)\".*/\1/p" |
        head -n 1
}

c1_json_int() {
    printf '%s\n' "$C1_JSON_FLAT" |
        sed -n "s/.*\"$1\"[[:space:]]*:[[:space:]]*\([0-9][0-9]*\).*/\1/p" |
        head -n 1
}

c1_json_version() {
    # A truncated "version": 1 line must not make debounce_ms look like 1.
    printf '%s\n' "$C1_JSON_FLAT" |
        sed 's/}.*//' |
        sed -n 's/.*"version"[[:space:]]*:[[:space:]]*\([0-9][0-9]*\).*/\1/p' |
        head -n 1
}

c1_json_cycle() {
    printf '%s\n' "$C1_JSON_FLAT" |
        sed -n "s/.*\"cycle\"[[:space:]]*:[[:space:]]*\[\([^]]*\)\].*/\1/p" |
        head -n 1 |
        tr -d '"' |
        tr ',' ' ' |
        tr -s ' ' |
        sed 's/^ *//;s/ *$//'
}

c1_config_load() {
    c1_file=${1:-$C1_CONFIG_FILE}
    c1_ver=
    c1_boot=
    c1_hk=
    c1_cyc=
    c1_dbg=
    c1_found=0

    c1_config_defaults
    [ -r "$c1_file" ] || return 1
    C1_JSON_FLAT=$(tr '\n\r\t' '   ' < "$c1_file" 2>/dev/null)
    [ -n "$C1_JSON_FLAT" ] || return 1

    c1_ver=$(c1_json_version)
    c1_boot=$(c1_json_string boot_default)
    c1_hk=$(c1_json_string hotkey)
    c1_cyc=$(c1_json_cycle)
    c1_dbg=$(c1_json_int debounce_ms)

    # Any missing/invalid field makes the whole file unusable: fall back.
    case "$c1_ver" in ''|0|*[!0-9]*) return 1 ;; esac
    c1_valid_mode "$c1_boot" || return 1
    case "$c1_hk" in
        ''|*[!A-Z0-9+_]*) return 1 ;;
    esac
    [ -n "$c1_cyc" ] || return 1
    for c1_m in $c1_cyc; do
        c1_valid_mode "$c1_m" || return 1
    done
    case "$c1_dbg" in ''|0|*[!0-9]*) return 1 ;; esac

    CFG_BOOT_DEFAULT=$c1_boot
    CFG_HOTKEY=$c1_hk
    CFG_CYCLE=$c1_cyc
    CFG_DEBOUNCE_MS=$c1_dbg
    CFG_OK=1

    # boot_default must belong to the cycle; otherwise use its first entry.
    for c1_m in $CFG_CYCLE; do
        [ "$c1_m" = "$CFG_BOOT_DEFAULT" ] && c1_found=1
    done
    if [ "$c1_found" -eq 0 ]; then
        set -- $CFG_CYCLE
        CFG_BOOT_DEFAULT=$1
    fi
    return 0
}

c1_root_ro() {
    while IFS=' ' read -r c1_dev c1_mp c1_fs c1_opts c1_rest; do
        [ "$c1_mp" = / ] || continue
        case ",$c1_opts," in *,ro,*) return 0 ;; esac
    done < /proc/mounts
    return 1
}

# Keep exactly one managed hotkey line for c1-switch in ied's [Keys] section.
c1_ied_ensure_hotkey() {
    c1_hk=${1:-$CFG_HOTKEY}
    c1_conf=$C1_IED_CONF
    c1_entry="$c1_hk = $C1_SWITCH_BIN"

    [ -f "$c1_conf" ] || return 1
    c1_count=$(grep -F -c "$C1_SWITCH_BIN" "$c1_conf" 2>/dev/null)
    if [ "$c1_count" = 1 ] && grep -F -x "$c1_entry" "$c1_conf" >/dev/null 2>&1; then
        return 0
    fi

    c1_was_ro=0
    c1_root_ro && c1_was_ro=1
    [ "$c1_was_ro" -eq 1 ] && mount -o remount,rw /
    [ ! -f "$c1_conf.c1-original" ] && cp -f "$c1_conf" "$c1_conf.c1-original"

    c1_switch_re=$(printf '%s' "$C1_SWITCH_BIN" | sed 's|/|\\/|g')
    sed -i "/$c1_switch_re/d" "$c1_conf"
    if grep -q '^\[Keys\]' "$c1_conf" 2>/dev/null; then
        sed -i "/^\[Keys\]/a $c1_entry" "$c1_conf"
    else
        printf '[Keys]\n%s\n' "$c1_entry" >> "$c1_conf"
    fi
    sync
    [ "$c1_was_ro" -eq 1 ] && mount -o remount,ro /
    return 0
}
