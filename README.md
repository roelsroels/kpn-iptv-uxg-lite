# KPN multicast IPTV on the UXG-Lite

A single-purpose alternative to [Fabian Mastenbroek’s udm-iptv](https://github.com/fabianishere/udm-iptv). It uses tools already on the gateway, without provider profiles or package changes. It is written for this setup and is not a general-purpose replacement.

- KPN IPTV: `eth1` → WAN VLAN `4` (`iptv`) → `improxy` → `br100` (local VLAN `100`).
- IPTV DHCP sends `IPTV_RG` (option 60) and requests classless routes (option 121). It ignores any offered default route and DNS. It adds one masquerade rule, matching only traffic routed out of `iptv`, equivalent to the current `0.0.0.0/0` rule.
- The proxy uses IPv4 IGMPv3, with quickleave **enabled** as in the existing configuration. The script does not change WAN VLAN 6, UniFi firewall policies, port profiles, or switch snooping settings.
- No parallel proxies: leave UniFi’s native IPTV proxy off while using this service. The script refuses to replace a pre-existing `iptv` interface. It marks the one it creates and removes only that interface and its own tagged NAT rule on stop.

## Trial installation

The files have been tested against simulated router commands, not deployed on a live UXG-Lite. Trial during a maintenance window with local access and keep the original package installed. If a custom boot hook starts or reinstalls `udm-iptv`, disable that hook for the trial too.

Run this one-liner **as root on the UXG-Lite**, not on your workstation. The URL pins the installer and both installed files to the same release:

```sh
installer="$(curl -fsSL https://raw.githubusercontent.com/roelsroels/kpn-iptv-uxg-lite/v0.2.1/install.sh)" && sh -c "$installer"
```

The installer checks for `eth1`, `br100`, `improxy`, and the DHCP client before installing anything. It stages the script and systemd unit, then prints the full CLI runbook. It leaves both services' running and boot states unchanged and refuses to overwrite modified files. To inspect before running, download [the pinned installer](https://github.com/roelsroels/kpn-iptv-uxg-lite/blob/v0.2.1/install.sh) first and run `sh install.sh` after review. Use `sh install.sh --help` for the runbook or `sh install.sh --status` for read-only diagnostics. If using the one-liner, pass options as `sh -c "$installer" -- --status` in the same shell.

<details>
<summary>Manual copy, without the installer</summary>

Copy `kpn-iptv` and `kpn-iptv.service` from the same release to the router. From that directory as root:

```sh
sh ./kpn-iptv check &&
    install -m 0755 kpn-iptv /usr/local/sbin/kpn-iptv &&
    install -m 0644 kpn-iptv.service /etc/systemd/system/kpn-iptv.service &&
    systemctl daemon-reload
```

</details>

Only if the check passes and you're ready for the outage, run `systemctl disable udm-iptv.service && reboot`. The reboot clears any old runtime `iptv` interface or routes. Neither TV service starts automatically on this trial boot. Reconnect, then:

```sh
systemctl start kpn-iptv.service
journalctl -u kpn-iptv.service -b --no-pager -n 40
ip -4 addr show dev iptv
ip -4 route show dev iptv
ip -4 mroute show
```

Tune both boxes to the same live channel in multicast mode, then switch channels on one. Verify the other keeps playing and the multicast routing table shows traffic from the IPTV interface toward the bridge. Also test different live channels, playback after standby, replay, and normal internet access. If changing channels on one box interrupts the other, try setting `quickleave disable` in the script and retest before making the change permanent.

If the trial passes, run `systemctl enable kpn-iptv.service`. Check service startup after a subsequent reboot. Keep an off-router copy: UniFi firmware updates may remove custom system files.

## After a firmware upgrade

### Enable offline recovery before upgrading

Once live multicast has been tested and `kpn-iptv.service` is running and enabled, opt in from the gateway's root shell:

```sh
installer="$(curl -fsSL https://raw.githubusercontent.com/roelsroels/kpn-iptv-uxg-lite/v0.2.1/install.sh)" && sh -c "$installer" -- --enable-recovery
```

This release keeps the same IPTV script and main unit as v0.1.0 and v0.2.0. The installer checks that Fabian’s service is stopped and not enabled, the installed IPTV files match the release, and `/persistent` is a dedicated, writable ext4 mount. It saves checksummed working files under `/persistent/kpn-iptv` and enables a separate recovery boot unit without restarting IPTV.

On the UXG-Lite 6.0.19 image, `/persistent` is the separate partition UniFi also uses for package recovery. `/data` can just be a directory on the root overlay. If v0.2.0 declined recovery because of `/data`, use the v0.2.1 command above; the failed check made no changes. If you previously enabled a v0.2.0 recovery unit, disable it and back up its unit file before switching paths. The installer won't overwrite it.

To verify the mount yourself: `findmnt --mountpoint /persistent -o TARGET,SOURCE,FSTYPE,OPTIONS`.

### Check or recover after upgrading

If the boot unit and cache survive, it restores missing files from the pinned local copy and starts IPTV if it is not already running. It does not fetch new code, install packages, overwrite modified files, or replace `improxy`. Recovery is intended for ordinary firmware upgrades, not factory resets. A real firmware upgrade has not yet been tested; keep an off-gateway copy.

```sh
journalctl -b -u kpn-iptv-recover.service -u kpn-iptv.service --no-pager -n 60
sh /persistent/kpn-iptv/install.sh --status
```

- **Boot unit gone, cache intact:** run `sh /persistent/kpn-iptv/install.sh --recover` to restore the files and boot units offline.
- **Cache gone too:** rerun the pinned installer and repeat the trial checks and recovery opt-in.
- **`improxy` missing:** the service and recovery stop with an error. Check the new firmware rather than installing a different proxy automatically.

## Roll back

```sh
systemctl disable --now kpn-iptv-recover.service  # only if opted in
systemctl disable --now kpn-iptv.service
systemctl enable --now udm-iptv.service
```

Restore any original boot hook you paused for testing. The original package and `/etc/udm-iptv.conf` were not changed by this installation.

## Local checks

Run `sh -n kpn-iptv` and `sh tests.sh` from this directory. The tests use fake router commands; they never change host networking.
