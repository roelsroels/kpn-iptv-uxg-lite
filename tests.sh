#!/bin/sh
set -eu
script=$(cd "$(dirname "$0")" && pwd)/kpn-iptv
tmp=$(mktemp -d)
trap 'rm -r "$tmp"' EXIT
trap 'exit 1' HUP INT TERM
export RUNTIME_DIRECTORY=$tmp/run MOCK=$tmp
export SOURCE_DIR=$(dirname "$script")
export REAL_INSTALL=$(command -v install)
installer=$SOURCE_DIR/install.sh
mkdir "$RUNTIME_DIRECTORY" "$tmp/bin"

cat > "$tmp/bin/mock" <<'MOCK_TOOL'
#!/bin/sh
set -eu
tool=${0##*/}
printf '%s %s\n' "$tool" "$*" >> "$MOCK/log"
case "$tool:$*" in
    'id:-u') printf '%s\n' 0 ;;
    'uname:-s') printf '%s\n' Linux ;;
    'uname:-m') printf '%s\n' aarch64 ;;
    curl:*)
        dest=
        while [ "$#" -gt 1 ]; do
            if [ "$1" = -o ]; then dest=$2; shift; fi
            shift
        done
        case "${1:-}" in
            https://github.com/roelsroels/kpn-iptv-uxg-lite/releases/latest)
                [ "${MOCK_RELEASE:-v0.3.3}" != offline ] || exit 28
                printf '%s' "${MOCK_REDIRECT:-https://github.com/roelsroels/kpn-iptv-uxg-lite/releases/tag/${MOCK_RELEASE:-v0.3.3}}"
                exit 0 ;;
            https://raw.githubusercontent.com/roelsroels/kpn-iptv-uxg-lite/v0.3.3/kpn-iptv|https://raw.githubusercontent.com/roelsroels/kpn-iptv-uxg-lite/v0.3.3/kpn-iptv.service|https://raw.githubusercontent.com/roelsroels/kpn-iptv-uxg-lite/v0.3.3/install.sh|https://raw.githubusercontent.com/roelsroels/kpn-iptv-uxg-lite/v0.3.3/kpn-iptv-recover.service|https://raw.githubusercontent.com/roelsroels/kpn-iptv-uxg-lite/v0.3.10/install.sh) ;;
            *) exit 1 ;;
        esac
        payload=${1##*/}
        if [ -z "$dest" ]; then
            [ "$payload" = install.sh ]
            printf '%s\n' '[ "$#" -eq 1 ] && [ "$1" = --upgrade ] && printf "%s\n" "Pinned upgrade dispatched"'
            exit 0
        fi
        if [ "$payload" = kpn-iptv.service ] && [ -f "$MOCK/download-fails" ]; then exit 22; fi
        cp "$SOURCE_DIR/$payload" "$dest" ;;
    'systemctl:list-units '*' kpn-iptv.service')
        if [ -f "$MOCK/service-running" ]; then printf '%s\n' 'kpn-iptv.service loaded active running'; fi ;;
    'systemctl:is-enabled --quiet kpn-iptv.service') test -f "$MOCK/service-enabled" ;;
    'systemctl:is-active --quiet kpn-iptv.service') test -f "$MOCK/service-running" ;;
    'systemctl:is-enabled --quiet kpn-iptv-recover.service') test -f "$MOCK/recovery-enabled" ;;
    'systemctl:enable kpn-iptv.service') touch "$MOCK/service-enabled" ;;
    'systemctl:enable kpn-iptv-recover.service') touch "$MOCK/recovery-enabled" ;;
    'systemctl:--no-block start kpn-iptv.service') : ;;
    'systemctl:stop kpn-iptv-recover.service') : ;;
    'systemctl:stop kpn-iptv.service') rm -f "$MOCK/service-running" "$MOCK/improxy-running" "$MOCK/router/lease" ;;
    'systemctl:reset-failed kpn-iptv.service') : ;;
    'systemctl:start kpn-iptv.service')
        touch "$MOCK/service-running"
        if [ ! -f "$MOCK/reject-new-start" ] || grep -qF '# previous version fixture' "$MOCK/router/bin/kpn-iptv"; then
            touch "$MOCK/improxy-running"
            printf '%s\n' '10.252.0.9/16' > "$MOCK/router/lease"
        fi ;;
    'systemctl:show '*) : ;;
    'systemctl:daemon-reload') : ;;
    'findmnt:-nr --mountpoint '*)
        test "$3" = "$MOCK/router/persistent"
        test "$4" = -o && test "$5" = FSTYPE,OPTIONS
        test ! -f "$MOCK/missing-mount" || exit 1
        if [ -f "$MOCK/readonly-mount" ]; then printf '%s\n' 'ext4 ro,noatime'; else printf '%s\n' 'ext4 rw,noatime'; fi ;;
    'findmnt:--mountpoint '*) printf '%s\n' '/persistent ext4 rw,noatime' ;;
    stat:*) test -d "$3" && printf '%s\n' '0:700' ;;
    journalctl:*) : ;;
    install:*)
        for target do :; done
        case "$target" in
            "$MOCK"/router/*) exec "$REAL_INSTALL" "$@" ;;
            /usr/local/sbin/kpn-iptv) test "$2" = 0755 && cmp -s "$3" "$SOURCE_DIR/kpn-iptv" ;;
            /etc/systemd/system/kpn-iptv.service) test "$2" = 0644 && cmp -s "$3" "$SOURCE_DIR/kpn-iptv.service" ;;
            *) exit 1 ;;
        esac ;;
    'pgrep:-x improxy'|'pgrep:-x igmpproxy') test -f "$MOCK/$2-running" ;;
    'ip:-d -o link show dev iptv')
        test -f "$MOCK/link" || exit 1
        if test -f "$MOCK/owned"; then
            printf '%s\n' '7: iptv@eth1: <UP> mtu 1500 \    alias kpn-iptv:managed \    vlan protocol 802.1Q id 4'
        else
            printf '%s\n' '7: iptv@eth1: <UP> mtu 1500'
        fi ;;
    'ip:link show dev iptv') test -f "$MOCK/link" ;;
    'ip:link add link eth1 name iptv type vlan id 4') touch "$MOCK/link" ;;
    'ip:link set dev iptv alias kpn-iptv:managed') touch "$MOCK/owned" ;;
    'ip:link delete dev iptv') rm -f "$MOCK/link" "$MOCK/owned" ;;
    'ip:-4 -o addr show dev br100 scope global') printf '%s\n' '1: br100 inet 192.0.2.1/24' ;;
    'ip:-4 -o addr show dev iptv scope global') printf '%s\n' '7: iptv inet 10.252.0.9/16' ;;
    'ip:-4 route add '*) test ! -f "$MOCK/route-fails" ;;
    ip:*) : ;;
    'iptables:-w 5 -t nat -C '*) test -f "$MOCK/nat" ;;
    'iptables:-w 5 -t nat -A '*) touch "$MOCK/nat" ;;
    'iptables:-w 5 -t nat -D '*) rm -f "$MOCK/nat" ;;
    'busybox:--list') printf '%s\n' ash udhcpc ;;
    'flock:-n 9') test ! -f "$MOCK/locked" ;;
    'sleep:2') : ;;
    udhcpc:*)
        while [ "$1" != -s ]; do shift; done
        interface=iptv ip=10.252.0.9 mask=16 staticroutes='10.0.0.0/8 10.252.0.1' \
            sh "$2" bound
        exec sleep 4 ;;
    improxy:*) cp "$2" "$MOCK/proxy-config" ;;
    *) exit 1 ;;
esac
MOCK_TOOL
chmod u+x "$tmp/bin/mock"
for tool in ip iptables systemctl pgrep udhcpc improxy busybox curl id uname install findmnt stat journalctl; do ln -s mock "$tmp/bin/$tool"; done
export PATH="$tmp/bin:$PATH"

log_has() { grep -qF -- "$1" "$tmp/log"; }
not_logged() { if log_has "$1"; then printf 'Unexpected: %s\n' "$1" >&2; exit 1; fi; }
reject() { if "$@"; then printf 'Expected failure: %s\n' "$*" >&2; exit 1; fi; }

# Non-interactive help is offline; an explicit tag bypasses update discovery.
: > "$tmp/log"
sh "$script" > "$tmp/cli-help"
grep -qxF 'KPN IPTV v0.3.3 | https://github.com/roelsroels/kpn-iptv-uxg-lite' "$tmp/cli-help"
grep -qF 'kpn-iptv status' "$tmp/cli-help"
test ! -s "$tmp/log"
reject sh "$script" upgrade main
reject sh "$script" upgrade '../v0.3.3'
not_logged 'curl '
sh "$script" upgrade v0.3.3 | grep -qxF 'Pinned upgrade dispatched'
log_has '/v0.3.3/install.sh'
not_logged '/releases/latest'

# Discovery skips equal and older tags, and fails closed on a bad redirect.
: > "$tmp/log"
sh "$script" upgrade | grep -qF 'No newer stable release'
MOCK_RELEASE=v0.3.2 sh "$script" upgrade | grep -qF 'No newer stable release'
reject env MOCK_RELEASE=offline sh "$script" upgrade
reject env MOCK_RELEASE=v0.4.0-rc.1 sh "$script" upgrade
reject env MOCK_REDIRECT=https://example.invalid/releases/tag/v0.3.10 sh "$script" upgrade
MOCK_RELEASE=v0.3.10 sh "$script" check-updates | grep -qF 'Update available:'
not_logged 'raw.githubusercontent.com'
MOCK_RELEASE=v0.3.10 sh "$script" upgrade | grep -qxF 'Pinned upgrade dispatched'
log_has '/v0.3.10/install.sh'

# Exercise the passive cache without a terminal or touching /run.
sed -e "s|^update_cache=.*|update_cache=$tmp/update-cache|" \
    -e '/^case \${1:-help} in/,$d' "$script" > "$tmp/update-functions"
(
    . "$tmp/update-functions"
    : > "$tmp/log"
    [ "$(MOCK_RELEASE=v0.3.10 cached_release)" = v0.3.10 ]
    [ "$(MOCK_RELEASE=v1.0.0 cached_release)" = v0.3.10 ]
    [ "$(grep -cF '/releases/latest' "$tmp/log")" -eq 1 ]
    printf '%s\n' '1 v0.3.10' > "$update_cache/latest"
    reject env MOCK_RELEASE=offline sh -c '. "$1"; cached_release' -- "$tmp/update-functions"
    reject env MOCK_RELEASE=v1.0.0 sh -c '. "$1"; cached_release' -- "$tmp/update-functions"
    [ "$(grep -cF '/releases/latest' "$tmp/log")" -eq 2 ]
)

# Missing improxy is reported before any network or systemd commands run.
sh_bin=$(command -v sh)
mv "$tmp/bin/improxy" "$tmp/bin/improxy.saved"
: > "$tmp/log"
for action in check run; do
    status=0
    PATH="$tmp/bin" "$sh_bin" "$script" "$action" > "$tmp/check-output" 2>&1 || status=$?
    test "$status" -eq 78
    grep -qF 'improxy is missing or not executable' "$tmp/check-output"
    test ! -s "$tmp/log"
done
mv "$tmp/bin/improxy.saved" "$tmp/bin/improxy"
sh "$script" check
test ! -s "$tmp/log"

# Simulate the gateway's BusyBox-only DHCP without relying on workstation tools.
mv "$tmp/bin/udhcpc" "$tmp/bin/udhcpc.saved"
for tool in awk grep sed cmp seq; do
    ln -s "$(command -v "$tool")" "$tmp/bin/$tool"
done
PATH="$tmp/bin" "$sh_bin" "$script" check | grep -qF 'busybox udhcpc'
mv "$tmp/bin/udhcpc.saved" "$tmp/bin/udhcpc"

# The installer must not change anything if a download fails or the new
# service is running. On success it only stages files and reloads definitions.
touch "$tmp/download-fails"
: > "$tmp/log"
reject sh "$installer"
not_logged 'install -m'
not_logged 'systemctl daemon-reload'
rm "$tmp/download-fails"
mv "$tmp/bin/improxy" "$tmp/bin/improxy.saved"
for tool in sh mktemp rm rmdir cp; do ln -s "$(command -v "$tool")" "$tmp/bin/$tool"; done
: > "$tmp/log"
reject env PATH="$tmp/bin" "$sh_bin" "$installer"
not_logged 'install -m'
not_logged 'systemctl daemon-reload'
mv "$tmp/bin/improxy.saved" "$tmp/bin/improxy"
touch "$tmp/service-running"
reject sh "$installer"
not_logged 'install -m'
not_logged 'systemctl daemon-reload'
rm "$tmp/service-running"
sh "$installer"
log_has 'install -m 0755'
log_has 'install -m 0644'
log_has 'systemctl daemon-reload'
for action in start stop restart enable disable; do not_logged "systemctl $action"; done
not_logged 'ip link add'

# Existing proxies and interfaces are protected by separate checks.
for proxy in improxy igmpproxy; do
    touch "$tmp/$proxy-running"
    reject sh "$script" run
    not_logged 'ip link add'
    rm "$tmp/$proxy-running"
done
touch "$tmp/link"
: > "$tmp/log"
reject sh "$script" run
sh "$script" cleanup
not_logged 'ip link delete'
test -f "$tmp/link"
rm "$tmp/link"

# Full startup to the proxy command; the mock proxy intentionally exits.
: > "$tmp/log"
reject sh "$script" run
log_has 'ip link add link eth1 name iptv type vlan id 4'
log_has '-O staticroutes -V IPTV_RG'
log_has '-o iptv -m comment --comment kpn-iptv:managed -j MASQUERADE'
grep -qx 'igmp enable version 3' "$tmp/proxy-config"
grep -qx 'quickleave enable' "$tmp/proxy-config"
grep -qx 'downstream br100' "$tmp/proxy-config"
grep -qx 'upstream iptv' "$tmp/proxy-config"

# Ignore offered default routes and DNS; install classless routes only.
export interface=iptv ip=10.252.0.9 mask=16
export router=10.252.0.1 dns=192.0.2.53
export staticroutes='0.0.0.0/0 10.252.0.1 213.75.0.0/16 10.252.0.1'
: > "$tmp/log"
sh "$script" renew
log_has 'route flush dev iptv proto 242'
log_has 'route add 213.75.0.0/16 via 10.252.0.1 dev iptv proto 242'
not_logged 'route add 0.0.0.0/0'
not_logged 'addr flush'
: > "$tmp/log"
sh "$script" renew
not_logged 'route add'
not_logged 'route flush'

# Reject commands presented as routes and reject events on another interface.
: > "$tmp/log"
reject env staticroutes='not-a-network 10.252.0.1' sh "$script" renew
reject env interface=eth1 sh "$script" deconfig
not_logged 'route flush'
not_logged 'addr flush'
test -s "$RUNTIME_DIRECTORY/lease"

# /32 leases can reach an off-subnet gateway. Failed route changes invalidate
# the ready marker instead of advertising a partially installed lease.
: > "$tmp/log"
mask=32 sh "$script" renew
log_has 'addr add 10.252.0.9/32 broadcast + dev iptv'
log_has 'metric 425 onlink'
touch "$tmp/route-fails"
reject env staticroutes='195.121.0.0/16 10.252.0.1' sh "$script" renew
test ! -e "$RUNTIME_DIRECTORY/lease"
rm "$tmp/route-fails"

sh "$script" deconfig
sh "$script" cleanup
test ! -e "$tmp/link"
test ! -e "$tmp/nat"
log_has 'ip link delete dev iptv'
printf '%s\n' 'KPN IPTV mock tests passed'

# Run the recovery path against a temporary, simulated router filesystem.
router=$tmp/router
mkdir -p "$router/bin" "$router/systemd" "$router/persistent"
sed -e "s|^script_path=.*|script_path=$router/bin/kpn-iptv|" \
    -e "s|^unit_path=.*|unit_path=$router/systemd/kpn-iptv.service|" \
    -e "s|^recovery_unit=.*|recovery_unit=$router/systemd/kpn-iptv-recover.service|" \
    -e "s|^lease_path=.*|lease_path=$router/lease|" \
    -e "s|^persistent=.*|persistent=$router/persistent|" "$installer" > "$router/install.sh"
cache=$router/persistent/kpn-iptv
grep -qx 'RequiresMountsFor=/persistent/kpn-iptv' "$SOURCE_DIR/kpn-iptv-recover.service"
grep -qx 'ExecStart=/bin/sh /persistent/kpn-iptv/install.sh --recover' "$SOURCE_DIR/kpn-iptv-recover.service"
cp "$script" "$router/bin/kpn-iptv"
chmod u+x "$router/bin/kpn-iptv"
cp "$SOURCE_DIR/kpn-iptv.service" "$router/systemd/kpn-iptv.service"

: > "$tmp/log"
sh "$router/install.sh" --help > "$tmp/help-output"
grep -qxF 'KPN IPTV v0.3.3 | https://github.com/roelsroels/kpn-iptv-uxg-lite' "$tmp/help-output"
grep -qF 'AFTER A FIRMWARE UPGRADE' "$tmp/help-output"
test ! -s "$tmp/log"
sh "$router/install.sh" --status | grep -qF 'Current boot logs'
not_logged 'curl '
not_logged 'install -m'
not_logged 'systemctl enable'

touch "$tmp/service-enabled"
reject sh "$router/install.sh" --enable-recovery
test ! -e "$cache"
touch "$tmp/service-running"
touch "$tmp/missing-mount"
reject sh "$router/install.sh" --enable-recovery
test ! -e "$cache"
rm "$tmp/missing-mount"
touch "$tmp/readonly-mount"
reject sh "$router/install.sh" --enable-recovery
test ! -e "$cache"
rm "$tmp/readonly-mount"
: > "$tmp/log"
sh "$router/install.sh" --enable-recovery
test -s "$cache/SHA256SUMS"
test -x "$cache/install.sh"
test ! -x "$cache/kpn-iptv"
test -s "$router/systemd/kpn-iptv-recover.service"
log_has 'systemctl enable kpn-iptv-recover.service'
not_logged 'systemctl start'
not_logged 'systemctl --no-block start'

# A normal boot does not rewrite or restart an intact, running installation.
: > "$tmp/log"
sh "$router/install.sh" --recover
not_logged 'curl '
not_logged 'install -m'
not_logged 'systemctl daemon-reload'
not_logged 'systemctl --no-block start'

# Simulate firmware removing the installed script, units and enable symlinks.
rm "$router/bin/kpn-iptv" "$router/systemd/kpn-iptv.service" \
    "$router/systemd/kpn-iptv-recover.service" "$tmp/service-running" \
    "$tmp/service-enabled" "$tmp/recovery-enabled"
: > "$tmp/log"
sh "$router/install.sh" --recover
cmp "$script" "$router/bin/kpn-iptv"
cmp "$SOURCE_DIR/kpn-iptv.service" "$router/systemd/kpn-iptv.service"
cmp "$SOURCE_DIR/kpn-iptv-recover.service" "$router/systemd/kpn-iptv-recover.service"
log_has 'systemctl --no-block start kpn-iptv.service'
not_logged 'curl '

# A conflicting proxy, unmanaged interface, or damaged cache must fail without changing files.
: > "$tmp/log"
touch "$tmp/improxy-running"
reject sh "$router/install.sh" --recover
rm "$tmp/improxy-running"
touch "$tmp/link"
reject sh "$router/install.sh" --recover
not_logged 'ip link delete'
rm "$tmp/link"
printf '%s\n' '# local edit' >> "$router/bin/kpn-iptv"
reject sh "$router/install.sh" --recover
grep -qF '# local edit' "$router/bin/kpn-iptv"
cp "$script" "$router/bin/kpn-iptv"
ln -s "$(command -v sha256sum)" "$tmp/bin/sha256sum"
mv "$tmp/bin/improxy" "$tmp/bin/improxy.saved"
if PATH="$tmp/bin" "$sh_bin" "$router/install.sh" --recover > "$tmp/restore-output" 2>&1; then exit 1; fi
grep -qF 'improxy is missing or not executable' "$tmp/restore-output"
mv "$tmp/bin/improxy.saved" "$tmp/bin/improxy"
printf '%s\n' '# damaged' >> "$cache/kpn-iptv"
reject sh "$router/install.sh" --recover
not_logged 'install -m'
not_logged 'systemctl --no-block start'
printf '%s\n' 'KPN IPTV offline recovery mock tests passed'

# A running previous release and its matching offline cache.
for tool in flock sleep; do ln -s mock "$tmp/bin/$tool"; done
cp "$script" "$router/bin/kpn-iptv"
printf '%s\n' '# previous version fixture' >> "$router/bin/kpn-iptv"
cp "$router/bin/kpn-iptv" "$cache/kpn-iptv"
chmod 0600 "$cache/install.sh"
(cd "$cache" && sha256sum kpn-iptv kpn-iptv.service install.sh kpn-iptv-recover.service > SHA256SUMS)
cp "$cache/SHA256SUMS" "$tmp/previous-checksums"
systemctl start kpn-iptv.service

: > "$tmp/log"
touch "$tmp/locked"
reject sh "$router/install.sh" --upgrade
rm "$tmp/locked"
touch "$tmp/download-fails"
reject sh "$router/install.sh" --upgrade
rm "$tmp/download-fails"
not_logged 'systemctl stop'
grep -qF '# previous version fixture' "$router/bin/kpn-iptv"

# A failed new startup automatically restores the program and matching cache.
: > "$tmp/log"
touch "$tmp/reject-new-start"
reject sh "$router/install.sh" --upgrade
rm "$tmp/reject-new-start"
grep -qF '# previous version fixture' "$router/bin/kpn-iptv"
cmp "$tmp/previous-checksums" "$cache/SHA256SUMS"
test ! -x "$cache/install.sh"
test -s "$router/lease"
test -f "$tmp/service-enabled" && test -f "$tmp/recovery-enabled"
not_logged 'systemctl disable'

: > "$tmp/log"
sh "$router/install.sh" --upgrade > "$tmp/upgrade-output"
cat "$tmp/upgrade-output"
cmp "$script" "$router/bin/kpn-iptv"
cmp "$script" "$cache/kpn-iptv"
test -x "$cache/install.sh"
(cd "$cache" && sha256sum -c SHA256SUMS)
test -s "$router/lease"
not_logged 'systemctl disable'
backup=$(sed -n 's/^Backup saved: //p' "$tmp/upgrade-output")
test -x "$backup/install.sh"

: > "$tmp/log"
sh "$router/install.sh" --upgrade | grep -qF 'Already up to date'
not_logged 'systemctl stop'
sh "$router/install.sh" --rollback "$backup"
grep -qF '# previous version fixture' "$router/bin/kpn-iptv"
cmp "$tmp/previous-checksums" "$cache/SHA256SUMS"
test ! -x "$cache/install.sh"
test -s "$router/lease"
printf '%s\n' 'KPN IPTV upgrade and rollback mock tests passed'
