#!/bin/sh
set -eu
script=$(cd "$(dirname "$0")" && pwd)/kpn-iptv
tmp=$(mktemp -d)
trap 'rm -r "$tmp"' EXIT
trap 'exit 1' HUP INT TERM
export RUNTIME_DIRECTORY=$tmp/run MOCK=$tmp
export SOURCE_DIR=$(dirname "$script")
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
        while [ "$1" != -o ]; do shift; done
        case "$3" in
            https://raw.githubusercontent.com/roelsroels/kpn-iptv-uxg-lite/v0.1.0/kpn-iptv|https://raw.githubusercontent.com/roelsroels/kpn-iptv-uxg-lite/v0.1.0/kpn-iptv.service) ;;
            *) exit 1 ;;
        esac
        payload=${3##*/}
        if [ "$payload" = kpn-iptv.service ] && [ -f "$MOCK/download-fails" ]; then exit 22; fi
        cp "$SOURCE_DIR/$payload" "$2" ;;
    'systemctl:list-units '*)
        if [ -f "$MOCK/service-running" ]; then printf '%s\n' 'kpn-iptv.service loaded active running'; fi ;;
    'systemctl:daemon-reload') : ;;
    'systemctl:is-active --quiet udm-iptv.service') test -f "$MOCK/old-active" ;;
    'install:-m 0755 '*)
        test "$4" = /usr/local/sbin/kpn-iptv
        cmp -s "$3" "$SOURCE_DIR/kpn-iptv" ;;
    'install:-m 0644 '*)
        test "$4" = /etc/systemd/system/kpn-iptv.service
        cmp -s "$3" "$SOURCE_DIR/kpn-iptv.service" ;;
    pgrep:*) exit 1 ;;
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
    'ip:-4 route add '*) test ! -f "$MOCK/route-fails" ;;
    ip:*) : ;;
    'iptables:-w 5 -t nat -C '*) test -f "$MOCK/nat" ;;
    'iptables:-w 5 -t nat -A '*) touch "$MOCK/nat" ;;
    'iptables:-w 5 -t nat -D '*) rm -f "$MOCK/nat" ;;
    'busybox:--list') printf '%s\n' ash udhcpc ;;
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
for tool in ip iptables systemctl pgrep udhcpc improxy busybox curl id uname install; do ln -s mock "$tmp/bin/$tool"; done
export PATH="$tmp/bin:$PATH"

log_has() { grep -qF -- "$1" "$tmp/log"; }
not_logged() { if log_has "$1"; then printf 'Unexpected: %s\n' "$1" >&2; exit 1; fi; }
reject() { if "$@"; then printf 'Expected failure: %s\n' "$*" >&2; exit 1; fi; }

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

# Original service and existing interface are protected by separate checks.
touch "$tmp/old-active"
reject sh "$script" run
not_logged 'ip link add'
rm "$tmp/old-active"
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
