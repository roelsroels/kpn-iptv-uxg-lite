#!/bin/sh
# Stage the versioned KPN IPTV files. Cutover is a separate manual step.
set -eu

version=v0.3.0
base_url=https://raw.githubusercontent.com/roelsroels/kpn-iptv-uxg-lite/$version
script_path=/usr/local/sbin/kpn-iptv
unit_path=/etc/systemd/system/kpn-iptv.service
recovery_unit=/etc/systemd/system/kpn-iptv-recover.service
persistent=/persistent
cache=$persistent/kpn-iptv

fail() { printf 'kpn-iptv installer: %s\n' "$*" >&2; exit 1; }

cleanup() {
    rm -f "$stage/kpn-iptv" "$stage/kpn-iptv.service" "$stage/install.sh" \
        "$stage/kpn-iptv-recover.service" "$stage/SHA256SUMS"
    rmdir "$stage"
}

guide() {
    printf '%s\n' \
        "KPN IPTV $version | UXG-Lite | WAN VLAN 4 -> br100" \
        '  (no option)       Check prerequisites and stage files. No outage.' \
        '  --status          Read-only diagnostics: services, lease, multicast and logs.' \
        '  --enable-recovery Opt in after a successful trial. Cache the working release offline.' \
        '  --recover         Restore missing files from the opted-in cache and start IPTV.' \
        '  --help            Show this runbook.' \
        '  From the curl one-liner, pass options with: sh -c "$installer" -- --status' \
        '' \
        'FIRST CUTOVER (skip if kpn-iptv is already working):' \
        '  Stop and disable other IPTV proxies and their boot hooks, including UniFi IPTV.' \
        '  If an unmanaged iptv interface remains, reboot during a maintenance window.' \
        '  Start: systemctl start kpn-iptv.service' \
        '  Check the lease and routes with --status. Tune both boxes to the same live channel,' \
        '  switch one box to another channel, and check the other keeps playing.' \
        '  When the trial passes: systemctl enable kpn-iptv.service' \
        '  If DHCP never gets a lease after retries, use --status and roll back if needed.' \
        '' \
        'AFTER A FIRMWARE UPGRADE:' \
        '  If recovery was enabled and its boot unit survived, missing files are restored offline.' \
        '  Check: journalctl -b -u kpn-iptv-recover.service -u kpn-iptv.service --no-pager -n 60' \
        "  If the boot unit was lost: sh $cache/install.sh --recover" \
        '  If the cache was lost too, rerun the pinned curl installer and repeat the checks.' \
        '  If improxy is missing, stop and check the firmware; no substitute is installed.' \
        '' \
        'STOP KPN IPTV (will interrupt live TV):' \
        '  If installed: systemctl disable --now kpn-iptv-recover.service' \
        '  systemctl disable --now kpn-iptv.service' \
        '  To roll back an update, restore your saved KPN IPTV files and recovery cache.'
}

status() {
    printf '%s\n' "KPN IPTV $version | diagnostics (read-only)"
    printf 'improxy: %s\n' "$(command -v improxy || printf 'missing')"
    if command -v findmnt >/dev/null; then
        printf '%s\n' '--- Recovery partition ---'
        findmnt --mountpoint "$persistent" -o TARGET,FSTYPE,OPTIONS || printf 'No mount at %s.\n' "$persistent"
    fi
    if [ -x "$script_path" ]; then "$script_path" check || :; else printf '%s\n' 'KPN IPTV script is not installed.'; fi
    systemctl show --no-pager -p Id -p LoadState -p ActiveState -p UnitFileState -p NRestarts \
        kpn-iptv.service kpn-iptv-recover.service || :
    printf '%s\n' '--- WAN VLAN 4 address and routes ---'
    ip -4 addr show dev iptv || :
    ip -4 route show dev iptv || :
    printf '%s\n' '--- Multicast: tune a live channel and look for iptv -> br100 ---'
    ip -4 -s mroute show || :
    printf '%s\n' '--- Current boot logs ---'
    journalctl -b -u kpn-iptv.service -u kpn-iptv-recover.service --no-pager -n 40 || :
}

check_target() {
    if [ -L "$2" ]; then fail "refusing to replace symbolic link $2"; fi
    if [ -e "$2" ]; then
        [ -f "$2" ] && cmp -s "$1" "$2" || fail "refusing to overwrite $2; back up and review the existing file first"
    fi
}

check_device() {
    [ "$(id -u)" = 0 ] || fail 'run from your root shell on the gateway'
    [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = aarch64 ] || fail 'this installer is for the ARM64 UXG-Lite, not your workstation'
}

download() {
    for dep in curl mktemp; do
        command -v "$dep" >/dev/null || fail "missing $dep"
    done
    umask 077
    stage=$(mktemp -d)
    trap cleanup EXIT
    trap 'exit 1' HUP INT TERM
    for item do
        curl --proto '=https' --proto-redir '=https' -fsSL --retry 2 \
            --connect-timeout 10 --max-time 60 -o "$stage/$item" "$base_url/$item" || fail "download failed for $item; no changes made"
        [ -s "$stage/$item" ] || fail "downloaded an empty $item"
    done
}

check_files() {
    sh -n "$1/kpn-iptv"
    sh "$1/kpn-iptv" check
    check_target "$1/kpn-iptv" "$script_path"
    check_target "$1/kpn-iptv.service" "$unit_path"
    if [ -e "$script_path" ]; then
        [ -x "$script_path" ] || fail "existing $script_path is not executable"
    fi
}

assert_stopped() {
    running=$(systemctl list-units --no-legend --plain --full --state=active,activating,deactivating,reloading "$1") || fail "could not check $1"
    [ -z "$running" ] || fail "$1 is running or transitioning; no files changed"
}

stage_files() {
    check_files "$1"
    files_added=false
    if [ ! -e "$script_path" ] || [ ! -e "$unit_path" ]; then
        assert_stopped kpn-iptv.service
        [ -e "$script_path" ] || install -m 0755 "$1/kpn-iptv" "$script_path"
        [ -e "$unit_path" ] || install -m 0644 "$1/kpn-iptv.service" "$unit_path"
        files_added=true
    fi
}

assert_iptv_available() {
    # The installed service already owns these resources if it is running.
    if systemctl is-active --quiet kpn-iptv.service; then return; fi
    if pgrep -x improxy >/dev/null || pgrep -x igmpproxy >/dev/null; then
        fail 'another IGMP proxy is running; recovery will not take over'
    fi
    if ip link show dev iptv >/dev/null 2>&1; then
        fail 'iptv already exists; recovery will not replace an existing interface'
    fi
}

check_cache_path() {
    [ ! -L "$cache" ] || fail "refusing symbolic link $cache"
    command -v findmnt >/dev/null || fail 'findmnt is required to verify the recovery partition'
    # UXG-Lite 6.0.19 mounts its ext4 persistent partition here. A plain
    # directory on the root overlay must not pass as the persistent mount.
    backing=$(findmnt -nr --mountpoint "$persistent" -o FSTYPE,OPTIONS) || fail "no dedicated filesystem mounted at $persistent; offline recovery was not enabled"
    [ "${backing%% *}" = ext4 ] || fail "expected an ext4 recovery partition at $persistent; found $backing"
    case ,${backing#* }, in *,rw,*) ;; *) fail "$persistent is not mounted read-write" ;; esac
    if [ -e "$cache" ]; then
        [ -d "$cache" ] && [ "$(stat -c '%u:%a' "$cache")" = 0:700 ] || fail "$cache must be a root-owned directory with mode 0700"
    fi
}

enable_recovery() {
    check_cache_path
    systemctl is-enabled --quiet kpn-iptv.service && systemctl is-active --quiet kpn-iptv.service || fail 'after testing live TV, enable the running kpn-iptv.service before opting in'
    [ -n "$(ip -4 -o addr show dev iptv scope global)" ] || fail 'no IPv4 lease on iptv; finish the live trial before opting in'
    download kpn-iptv kpn-iptv.service install.sh kpn-iptv-recover.service
    check_files "$stage"
    [ -x "$script_path" ] && [ -f "$unit_path" ] || fail 'the tested files must already be installed'
    sh -n "$stage/install.sh"
    check_target "$stage/kpn-iptv-recover.service" "$recovery_unit"
    (cd "$stage" && sha256sum kpn-iptv kpn-iptv.service install.sh kpn-iptv-recover.service) > "$stage/SHA256SUMS"
    for item in kpn-iptv kpn-iptv.service install.sh kpn-iptv-recover.service SHA256SUMS; do
        check_target "$stage/$item" "$cache/$item"
    done
    if [ ! -d "$cache" ]; then install -d -m 0700 "$cache"; fi
    for item in kpn-iptv kpn-iptv.service install.sh kpn-iptv-recover.service SHA256SUMS; do
        [ -e "$cache/$item" ] || install -m 0600 "$stage/$item" "$cache/$item"
    done
    [ -e "$recovery_unit" ] || install -m 0644 "$stage/kpn-iptv-recover.service" "$recovery_unit"
    systemctl daemon-reload
    systemctl enable kpn-iptv-recover.service
    printf '%s\n' "Offline boot recovery enabled using $cache. Running IPTV was not interrupted." \
        "If the boot unit disappears: sh $cache/install.sh --recover"
}

recover() {
    check_cache_path
    [ -d "$cache" ] || fail "no offline cache at $cache; use the pinned installer"
    for item in kpn-iptv kpn-iptv.service install.sh kpn-iptv-recover.service SHA256SUMS; do
        [ -f "$cache/$item" ] && [ ! -L "$cache/$item" ] || fail "missing or invalid cached file: $item"
    done
    (cd "$cache" && sha256sum -c SHA256SUMS) || fail 'cached files did not match their checksums'
    assert_iptv_available
    check_target "$cache/kpn-iptv-recover.service" "$recovery_unit"
    stage_files "$cache"
    if [ ! -e "$recovery_unit" ]; then
        install -m 0644 "$cache/kpn-iptv-recover.service" "$recovery_unit"
        files_added=true
    fi
    if [ "$files_added" = true ]; then systemctl daemon-reload; fi
    for unit in kpn-iptv-recover.service kpn-iptv.service; do
        systemctl is-enabled --quiet "$unit" || systemctl enable "$unit"
    done
    if systemctl is-active --quiet kpn-iptv.service; then
        printf '%s\n' 'Offline recovery check passed; IPTV is already running.'
    else
        systemctl --no-block start kpn-iptv.service
        printf '%s\n' 'Offline recovery passed. IPTV startup requested; check the lease and live multicast with --status.'
    fi
}

main() {
    [ "$#" -le 1 ] || fail 'use --help for options'
    case ${1:-} in
        --help|-h) guide; return ;;
        --status) status; return ;;
        ''|--enable-recovery|--recover) ;;
        *) fail 'unknown option; use --help' ;;
    esac
    check_device
    case ${1:-} in
        --enable-recovery) enable_recovery ;;
        --recover) recover ;;
        '')
            ip link show dev eth1 >/dev/null 2>&1 || fail 'expected WAN interface eth1 is missing'
            ip link show dev br100 >/dev/null 2>&1 || fail 'expected IPTV bridge br100 is missing'
            download kpn-iptv kpn-iptv.service
            stage_files "$stage"
            systemctl daemon-reload
            printf '%s\n\n' "KPN IPTV $version staged. No services stopped, started or enabled."
            guide ;;
    esac
}

main "$@"
