#!/bin/sh
# Stage the versioned KPN IPTV files. Cutover is a separate manual step.
set -eu

version=v0.1.0
base_url=https://raw.githubusercontent.com/roelsroels/kpn-iptv-uxg-lite/$version
script_path=/usr/local/sbin/kpn-iptv
unit_path=/etc/systemd/system/kpn-iptv.service

fail() { printf 'kpn-iptv installer: %s\n' "$*" >&2; exit 1; }

cleanup() {
    rm -f "$stage/kpn-iptv" "$stage/kpn-iptv.service"
    rmdir "$stage"
}

check_target() {
    if [ -L "$2" ]; then fail "refusing to replace symbolic link $2"; fi
    if [ -e "$2" ]; then
        [ -f "$2" ] && cmp -s "$1" "$2" || fail "refusing to overwrite $2; back up and review the existing file first"
    fi
}

main() {
    [ "$#" -eq 0 ] || fail 'this installer takes no arguments'
    [ "$(id -u)" = 0 ] || fail 'run from your root shell on the gateway'
    [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = aarch64 ] || fail 'this installer is for the ARM64 UXG-Lite, not your workstation'

    for dep in curl ip systemctl install cmp mktemp; do
        command -v "$dep" >/dev/null || fail "missing $dep"
    done
    ip link show dev eth1 >/dev/null 2>&1 || fail 'expected WAN interface eth1 is missing'
    ip link show dev br100 >/dev/null 2>&1 || fail 'expected IPTV bridge br100 is missing'

    umask 077
    stage=$(mktemp -d)
    trap cleanup EXIT
    trap 'exit 1' HUP INT TERM
    for item in kpn-iptv kpn-iptv.service; do
        curl --proto '=https' --proto-redir '=https' -fsSL --retry 2 \
            --connect-timeout 10 --max-time 60 -o "$stage/$item" "$base_url/$item"
        [ -s "$stage/$item" ] || fail "downloaded an empty $item"
    done
    sh -n "$stage/kpn-iptv"
    sh "$stage/kpn-iptv" check

    check_target "$stage/kpn-iptv" "$script_path"
    check_target "$stage/kpn-iptv.service" "$unit_path"
    if [ -e "$script_path" ]; then
        [ -x "$script_path" ] || fail "existing $script_path is not executable"
    fi
    if [ ! -e "$script_path" ] || [ ! -e "$unit_path" ]; then
        running=$(systemctl list-units --no-legend --plain --full --state=active,activating,deactivating,reloading kpn-iptv.service) || fail 'could not check the service state'
        [ -z "$running" ] || fail 'kpn-iptv.service is running or transitioning; refusing to stage files'
        [ -e "$script_path" ] || install -m 0755 "$stage/kpn-iptv" "$script_path"
        [ -e "$unit_path" ] || install -m 0644 "$stage/kpn-iptv.service" "$unit_path"
    fi

    systemctl daemon-reload
    printf '%s\n' "KPN IPTV $version staged. No services stopped, started or enabled." \
        "For the manual cutover: https://github.com/roelsroels/kpn-iptv-uxg-lite#trial-installation"
}

main "$@"
