#!/bin/sh
# Stage the versioned KPN IPTV files. Cutover is a separate manual step.
set -eu

version=v0.3.4
repository=https://github.com/roelsroels/kpn-iptv-uxg-lite
base_url=https://raw.githubusercontent.com/roelsroels/kpn-iptv-uxg-lite/$version
script_path=/usr/local/sbin/kpn-iptv
config_path=/etc/kpn-iptv.conf
unit_path=/etc/systemd/system/kpn-iptv.service
recovery_unit=/etc/systemd/system/kpn-iptv-recover.service
persistent=/persistent
cache=$persistent/kpn-iptv
lease_path=/run/kpn-iptv/lease
payload_files='kpn-iptv kpn-iptv.service install.sh kpn-iptv-recover.service'
cache_files="$payload_files kpn-iptv.conf SHA256SUMS"

fail() { printf 'kpn-iptv installer: %s\n' "$*" >&2; exit 1; }
title() { printf 'KPN IPTV %s | %s\n' "$version" "$repository"; }
cache_mode() { case $1 in install.sh) printf '0700\n' ;; *) printf '0600\n' ;; esac; }

cleanup() {
    rm -f "$stage/kpn-iptv" "$stage/kpn-iptv.service" "$stage/install.sh" \
        "$stage/kpn-iptv-recover.service" "$stage/kpn-iptv.conf" "$stage/SHA256SUMS"
    rmdir "$stage"
}

guide() {
    title
    printf '%s\n' \
        "  UXG-Lite | Gateway settings: $config_path" \
        '  (no option)       Check prerequisites and stage files. No outage.' \
        '  --upgrade         Upgrade the running service. Briefly interrupts live TV.' \
        '  --rollback PATH   Restore the backup printed by --upgrade. Interrupts live TV.' \
        '  --status          Read-only diagnostics: services, lease, multicast and logs.' \
        '  --enable-recovery Cache the tested release and settings offline, or refresh the saved settings.' \
        '  --recover         Restore missing files from the opted-in cache and start IPTV.' \
        '  --help            Show this runbook.' \
        '  From the curl one-liner, pass options with: sh -c "$installer" -- --status' \
        '  Once installed, kpn-iptv upgrade finds the latest stable release. Use check-updates for a preview.' \
        '' \
        'FIRST CUTOVER (skip if kpn-iptv is already working):' \
        '  Stop and disable other IPTV proxies and their boot hooks, including UniFi IPTV.' \
        '  If the configured IPTV interface remains, reboot during a maintenance window.' \
        '  Start: systemctl start kpn-iptv.service' \
        '  Check the lease and routes with --status. Tune both boxes to the same live channel,' \
        '  switch one box to another channel, and check the other keeps playing.' \
        '  When the trial passes: systemctl enable kpn-iptv.service' \
        '  If DHCP never gets a lease after retries, use --status and roll back if needed.' \
        '' \
        'UPGRADE KPN IPTV (when a brief TV interruption is OK):' \
        '  Fetch the new release’s installer, then run: sh -c "$installer" -- --upgrade' \
        '  It keeps your settings, backs up the working files and cache, and restarts IPTV.' \
        '  If startup fails, it tries to restore the backup automatically.' \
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
        '  To roll back an update, use the --rollback command the upgrade printed.'
}

status() {
    title
    printf '%s\n' 'Diagnostics (read-only)'
    printf 'improxy: %s\n' "$(command -v improxy || printf 'missing')"
    if command -v findmnt >/dev/null; then
        printf '%s\n' '--- Recovery partition ---'
        findmnt --mountpoint "$persistent" -o TARGET,FSTYPE,OPTIONS || printf 'No mount at %s.\n' "$persistent"
    fi
    if [ -x "$script_path" ]; then "$script_path" check || :; else printf '%s\n' 'KPN IPTV script is not installed.'; fi
    systemctl show --no-pager -p Id -p LoadState -p ActiveState -p UnitFileState -p NRestarts \
        kpn-iptv.service kpn-iptv-recover.service || :
    printf '%s\n' '--- IPTV interfaces, routes and live multicast ---'
    if [ -x "$script_path" ]; then "$script_path" network-status || :; fi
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
    config=$(effective_config "$1") || exit 1
    sh "$1/kpn-iptv" check "$config"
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
    if [ ! -e "$script_path" ] || [ ! -e "$unit_path" ] || [ ! -e "$config_path" ]; then
        assert_stopped kpn-iptv.service
        [ -e "$config_path" ] || install -m 0644 "$1/kpn-iptv.conf" "$config_path"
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
    iface=$(sh "$1" interface "$2") || exit 1
    if ip link show dev "$iface" >/dev/null 2>&1; then
        fail "$iface already exists; recovery will not replace an existing interface"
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
    lock_maintenance
    systemctl is-enabled --quiet kpn-iptv.service && systemctl is-active --quiet kpn-iptv.service || fail 'after testing live TV, enable the running kpn-iptv.service before opting in'
    iptv_ready || fail 'no ready IPTV service; finish the live trial before opting in'
    file_required "$config_path"
    download $payload_files
    check_files "$stage"
    [ -x "$script_path" ] && [ -f "$unit_path" ] || fail 'the tested files must already be installed'
    sh -n "$stage/install.sh"
    check_target "$stage/kpn-iptv-recover.service" "$recovery_unit"
    cp "$config_path" "$stage/kpn-iptv.conf"
    sh "$stage/kpn-iptv" check "$stage/kpn-iptv.conf" >/dev/null
    (cd "$stage" && sha256sum $payload_files kpn-iptv.conf) > "$stage/SHA256SUMS"
    if [ -d "$cache" ]; then verify_cache "$cache"; fi
    for item in $payload_files; do
        check_target "$stage/$item" "$cache/$item"
    done
    if [ ! -d "$cache" ]; then install -d -m 0700 "$cache"; fi
    for item in $payload_files; do
        [ -e "$cache/$item" ] || install -m "$(cache_mode "$item")" "$stage/$item" "$cache/$item"
    done
    install -m 0600 "$stage/kpn-iptv.conf" "$cache/kpn-iptv.conf"
    install -m 0600 "$stage/SHA256SUMS" "$cache/SHA256SUMS"
    chmod 0700 "$cache/install.sh"
    [ -e "$recovery_unit" ] || install -m 0644 "$stage/kpn-iptv-recover.service" "$recovery_unit"
    systemctl daemon-reload
    systemctl enable kpn-iptv-recover.service
    printf '%s\n' "Offline boot recovery enabled using $cache. Running IPTV was not interrupted." \
        "Settings saved from $config_path." \
        "If the boot unit disappears: sh $cache/install.sh --recover"
}

recover() {
    check_cache_path
    [ -d "$cache" ] || fail "no offline cache at $cache; use the pinned installer"
    verify_cache "$cache"
    cache_has_config "$cache" || fail 'no verified configuration in the offline cache'
    config=$(effective_config "$cache") || exit 1
    assert_iptv_available "$cache/kpn-iptv" "$config"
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

file_required() {
    [ -f "$1" ] && [ ! -L "$1" ] || fail "expected a regular file: $1"
}

effective_config() {
    if [ -e "$config_path" ] || [ -L "$config_path" ]; then
        file_required "$config_path"
        printf '%s\n' "$config_path"
    else
        printf '%s\n' "$1/kpn-iptv.conf"
    fi
}

cache_has_config() {
    grep -Eq '^[a-fA-F0-9]{64} [ *]kpn-iptv\.conf$' "$1/SHA256SUMS"
}

files_in_cache() {
    if cache_has_config "$1"; then
        printf '%s\n' "$cache_files"
    else
        printf '%s\n' "$payload_files SHA256SUMS"
    fi
}

verify_cache() {
    file_required "$1/SHA256SUMS"
    # A v0.3.3 cache has no configuration file. Only trust files explicitly
    # covered by the manifest; ignore a leftover config after a rollback.
    for entry in $(files_in_cache "$1"); do
        file_required "$1/$entry"
        if [ "$entry" != SHA256SUMS ]; then
            awk -v file="$entry" 'length($1) == 64 && $1 !~ /[^[:xdigit:]]/ && ($2 == file || $2 == "*" file) && NF == 2 {n++} END {exit n != 1}' "$1/SHA256SUMS" || fail "missing or duplicate checksum for $entry"
        fi
    done
    if [ -e "$1/kpn-iptv.conf" ] || [ -L "$1/kpn-iptv.conf" ]; then file_required "$1/kpn-iptv.conf"; fi
    (cd "$1" && sha256sum -c SHA256SUMS) || fail 'cached files did not match their checksums'
}

lock_maintenance() {
    command -v flock >/dev/null || fail 'flock is required for upgrades and rollbacks'
    umask 077
    [ ! -L "$persistent/.kpn-iptv-maintenance.lock" ] || fail 'refusing a symbolic link for the maintenance lock'
    exec 9>>"$persistent/.kpn-iptv-maintenance.lock"
    flock -n 9 || fail 'another KPN IPTV maintenance command is running'
}

validate_installed() {
    file_required "$script_path"
    file_required "$unit_path"
    if [ -e "$config_path" ] || [ -L "$config_path" ]; then file_required "$config_path"; fi
    if [ -e "$recovery_unit" ] || [ -L "$recovery_unit" ]; then file_required "$recovery_unit"; fi
    if [ -d "$cache" ]; then
        for item in $cache_files; do
            if [ -e "$cache/$item" ] || [ -L "$cache/$item" ]; then file_required "$cache/$item"; fi
        done
    elif systemctl is-enabled --quiet kpn-iptv-recover.service; then
        fail 'recovery is enabled but its cache is missing; repair it before upgrading'
    fi
}

iptv_ready() {
    systemctl is-active --quiet kpn-iptv.service && [ -s "$lease_path" ] && read -r cidr < "$lease_path" && \
        (ip -4 -o addr show scope global 2>/dev/null | awk -v cidr="$cidr" '$4 == cidr {ok=1} END {exit !ok}') && \
        pgrep -x improxy >/dev/null
}

wait_for_iptv() {
    elapsed=0
    while [ "$elapsed" -lt "$1" ]; do
        if iptv_ready; then return 0; fi
        if [ "$((elapsed % 20))" -eq 0 ]; then printf '%s\n' 'Waiting for the KPN DHCP lease and IGMP proxy…'; fi
        sleep 2
        elapsed=$((elapsed + 2))
    done
    journalctl -b -u kpn-iptv.service --no-pager -n 25 >&2 || :
    return 1
}

# Called in conditionals: propagate every failed write or service operation.
switch_release() {
    limit=90
    if [ -f "$1/kpn-iptv.conf" ]; then
        # Older scripts do not expose this command. Use their original limit.
        candidate=$(sh "$1/kpn-iptv" startup-timeout "$1/kpn-iptv.conf" 2>/dev/null) || candidate=
        case $candidate in ''|*[!0-9]*) ;; *) limit=$candidate ;; esac
    fi
    if [ -f "$recovery_unit" ]; then systemctl stop kpn-iptv-recover.service || return 1; fi
    systemctl stop kpn-iptv.service || return 1
    # Upgrade staging already contains the live settings. Only rollback may
    # replace an existing config with a different, explicitly saved copy.
    if [ -f "$1/kpn-iptv.conf" ] && { [ ! -e "$config_path" ] || [ "$1" != "${stage:-}" ]; }; then
        cmp -s "$1/kpn-iptv.conf" "$config_path" || install -m 0644 "$1/kpn-iptv.conf" "$config_path" || return 1
    fi
    install -m 0755 "$1/kpn-iptv" "$script_path" || return 1
    install -m 0644 "$1/kpn-iptv.service" "$unit_path" || return 1
    if [ -d "$cache" ]; then
        for item in $(files_in_cache "$2"); do
            if [ "$2" = "${stage:-}" ]; then
                install -m "$(cache_mode "$item")" "$2/$item" "$cache/$item" || return 1
            else
                cp -p "$2/$item" "$cache/$item" || return 1
            fi
        done
    fi
    systemctl daemon-reload || return 1
    systemctl reset-failed kpn-iptv.service || :
    systemctl start kpn-iptv.service || return 1
    wait_for_iptv "$limit"
}

upgrade_exit() {
    outcome=$?
    trap - EXIT
    trap '' HUP INT TERM
    printf '\nUpgrade did not finish. Restoring the saved files from %s.\n' "$backup" >&2
    if switch_release "$backup" "$backup/cache"; then
        printf '%s\n' 'Previous IPTV service restored.' >&2
    else
        printf '%s\n' "Automatic rollback could not verify startup. The backup is intact: $backup" >&2
    fi
    cleanup
    [ "$outcome" -ne 0 ] || outcome=1
    exit "$outcome"
}

upgrade() {
    check_cache_path
    lock_maintenance
    validate_installed
    iptv_ready || fail 'start and verify the installed IPTV service before upgrading'
    if [ -d "$cache" ]; then verify_cache "$cache"; fi
    download $payload_files kpn-iptv.conf
    sh -n "$stage/install.sh"
    sh -n "$stage/kpn-iptv"
    if [ -f "$config_path" ]; then cp "$config_path" "$stage/kpn-iptv.conf"; fi
    sh "$stage/kpn-iptv" check "$stage/kpn-iptv.conf"
    sh "$stage/kpn-iptv" preflight "$stage/kpn-iptv.conf"
    check_target "$stage/kpn-iptv-recover.service" "$recovery_unit"
    (cd "$stage" && sha256sum $payload_files kpn-iptv.conf) > "$stage/SHA256SUMS"

    matching=true
    cmp -s "$stage/kpn-iptv" "$script_path" && cmp -s "$stage/kpn-iptv.service" "$unit_path" || matching=false
    cmp -s "$stage/kpn-iptv.conf" "$config_path" || matching=false
    if [ -d "$cache" ]; then
        for item in $cache_files; do cmp -s "$stage/$item" "$cache/$item" || matching=false; done
    fi
    if [ "$matching" = true ]; then printf '%s\n' 'Already up to date; nothing restarted.'; return; fi

    backup=$(mktemp -d "$persistent/kpn-iptv-backup.XXXXXXXX")
    cp -p "$script_path" "$backup/kpn-iptv"
    cp -p "$unit_path" "$backup/kpn-iptv.service"
    if [ -f "$config_path" ]; then cp -p "$config_path" "$backup/kpn-iptv.conf"; fi
    install -m 0700 "$stage/install.sh" "$backup/install.sh"
    if [ -d "$cache" ]; then
        install -d -m 0700 "$backup/cache"
        for item in $(files_in_cache "$cache"); do cp -p "$cache/$item" "$backup/cache/$item"; done
    fi
    printf '%s\n' "Backup saved: $backup" \
        "Offline rollback: sh $backup/install.sh --rollback $backup" \
        'Restarting IPTV now. Live TV will pause briefly.'
    trap upgrade_exit EXIT
    if ! switch_release "$stage" "$stage"; then fail 'new release did not become ready'; fi
    trap cleanup EXIT
    printf '%s\n' "Updated to $version. DHCP and IGMP are ready; verify a live multicast channel." \
        "Settings: $config_path" \
        'Boot enablement was not changed.'
}

rollback() {
    check_cache_path
    lock_maintenance
    validate_installed
    suffix=${1#"$persistent/kpn-iptv-backup."}
    [ "$suffix" != "$1" ] || fail "use a backup path printed by --upgrade under $persistent"
    case $suffix in ''|*[!a-zA-Z0-9]*) fail 'invalid backup directory name' ;; esac
    [ -d "$1" ] && [ ! -L "$1" ] && [ "$(stat -c '%u:%a' "$1")" = 0:700 ] || fail 'backup must be a root-owned directory with mode 0700'
    file_required "$1/kpn-iptv"
    file_required "$1/kpn-iptv.service"
    sh -n "$1/kpn-iptv"
    if [ -e "$1/kpn-iptv.conf" ] || [ -L "$1/kpn-iptv.conf" ]; then
        file_required "$1/kpn-iptv.conf"
        sh "$1/kpn-iptv" check "$1/kpn-iptv.conf"
    else
        sh "$1/kpn-iptv" check
    fi
    if [ -d "$cache" ]; then
        [ ! -L "$1/cache" ] || fail 'invalid saved cache directory'
        verify_cache "$1/cache"
    elif [ -e "$1/cache" ]; then
        fail 'recovery cache layout differs from the backup; restore it manually'
    fi
    printf '%s\n' 'Restoring the saved IPTV files. Live TV will pause briefly.'
    switch_release "$1" "$1/cache" || fail 'rollback could not verify startup; backup retained'
    printf '%s\n' 'Previous IPTV service restored; verify a live multicast channel.'
}

main() {
    if [ "${1:-}" = --rollback ]; then
        [ "$#" -eq 2 ] || fail 'use --rollback PATH with a backup printed by --upgrade'
        check_device
        title
        rollback "$2"
        return
    fi
    [ "$#" -le 1 ] || fail 'use --help for options'
    case ${1:-} in
        --help|-h) guide; return ;;
        --status) status; return ;;
        ''|--enable-recovery|--recover|--upgrade) ;;
        *) fail 'unknown option; use --help' ;;
    esac
    check_device
    title
    case ${1:-} in
        --upgrade) upgrade ;;
        --enable-recovery) enable_recovery ;;
        --recover) recover ;;
        '')
            download kpn-iptv kpn-iptv.service kpn-iptv.conf
            config=$(effective_config "$stage") || exit 1
            sh "$stage/kpn-iptv" preflight "$config"
            stage_files "$stage"
            systemctl daemon-reload
            printf '%s\n\n' "KPN IPTV $version staged. Settings: $config_path. No services stopped, started or enabled."
            guide ;;
    esac
}

main "$@"
