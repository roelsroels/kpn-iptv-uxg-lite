# KPN multicast IPTV on the UXG-Lite

A standalone service for KPN multicast IPTV on a UniFi UXG-Lite. It uses tools already supplied by the gateway firmware. It does not install packages and is not intended for other providers or network layouts.

- KPN IPTV: `eth1` → WAN VLAN `4` (`iptv`) → `improxy` → `br100` (local VLAN `100`).
- IPTV DHCP sends `IPTV_RG` (option 60) and requests classless routes (option 121). It ignores any offered default route and DNS. It adds one masquerade rule matching only traffic routed out of `iptv`.
- The proxy uses IPv4 IGMPv3 with quickleave enabled. The script does not change WAN VLAN 6, UniFi firewall policies, port profiles, or switch snooping settings.
- No parallel proxies: leave UniFi’s native IPTV proxy off while using this service. The script refuses to replace a pre-existing `iptv` interface. It marks the one it creates and removes only that interface and its own tagged NAT rule on stop.

## Trial installation

Trial during a maintenance window with local access. Stop and disable any other service or boot hook that manages IPTV on the gateway. Leave UniFi’s built-in IPTV proxy off while this service is in use.

Run this one-liner **as root on the UXG-Lite**, not on your workstation. The URL pins the installer and both installed files to the same release:

```sh
installer="$(curl -fsSL https://raw.githubusercontent.com/roelsroels/kpn-iptv-uxg-lite/v0.3.3/install.sh)" && sh -c "$installer"
```

The installer checks for `eth1`, `br100`, `improxy`, and the DHCP client before installing anything. It stages the script and systemd unit, then prints the CLI runbook. The default mode does not start, stop, or enable any service and refuses to overwrite differing files. To inspect before running, download [the pinned installer](https://github.com/roelsroels/kpn-iptv-uxg-lite/blob/v0.3.3/install.sh) first and run `sh install.sh` after review. Use `sh install.sh --help` for the runbook or `sh install.sh --status` for read-only diagnostics. If using the one-liner, pass options as `sh -c "$installer" -- --status` in the same shell.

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

Once the installer passes, check `ip link show dev iptv` before starting the service. If another IPTV setup left that interface behind after stopping, reboot during your maintenance window to clear it. Otherwise no reboot is needed. Start and check the service:

```sh
systemctl start kpn-iptv.service
journalctl -u kpn-iptv.service -b --no-pager -n 40
ip -4 addr show dev iptv
ip -4 route show dev iptv
ip -4 mroute show
```

Tune both boxes to the same live channel in multicast mode, then switch channels on one. Verify the other keeps playing and the multicast routing table shows traffic from the IPTV interface toward the bridge. Also test different live channels, playback after standby, replay, and normal internet access. If changing channels on one box interrupts the other, try setting `quickleave disable` in the script and retest before making the change permanent.

If the trial passes, run `systemctl enable kpn-iptv.service`. Check service startup after a subsequent reboot. Keep an off-router copy: UniFi firmware updates may remove custom system files.

## Commands on the gateway

`kpn-iptv` is the executable at `/usr/local/sbin/kpn-iptv`. systemd uses it to start the service; from the shell, run `kpn-iptv` for help, `kpn-iptv check` for dependencies, or `kpn-iptv status` for diagnostics. `kpn-iptv check-updates` checks GitHub without installing anything.

Interactive root help and status can show an update notice. The check has a three-second timeout and is cached for one hour, even if GitHub is unreachable. It never starts an upgrade. Service startup, DHCP, recovery, and non-interactive help/status never check GitHub.

The files in `/persistent/kpn-iptv` are a separate recovery copy. Its `install.sh` is executable by root. Keep it even while the PATH command is working: firmware can remove files under `/usr/local`. If the persistent partition is mounted `noexec`, use `sh /persistent/kpn-iptv/install.sh` with the same options.

## After a firmware upgrade

### Enable offline recovery before upgrading

Once live multicast has been tested and `kpn-iptv.service` is running and enabled, opt in from the gateway's root shell:

```sh
installer="$(curl -fsSL https://raw.githubusercontent.com/roelsroels/kpn-iptv-uxg-lite/v0.3.3/install.sh)" && sh -c "$installer" -- --enable-recovery
```

The installer checks that the installed IPTV files match the release and `/persistent` is a dedicated, writable ext4 mount. It saves checksummed working files under `/persistent/kpn-iptv` and enables the separate recovery boot unit without restarting IPTV.

On the UXG-Lite 6.0.19 image, `/persistent` is the separate partition UniFi also uses for package recovery. `/data` can just be a directory on the root overlay.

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

## Upgrade KPN IPTV

When you can briefly interrupt live TV, run `kpn-iptv upgrade` as root. It checks the latest stable GitHub release and installs it only if it is newer. If the check fails or there is no newer release, nothing restarts. Use `kpn-iptv upgrade VERSION` to select a specific tag. The updater always downloads a tagged installer, not a floating branch.

From v0.3.2, use `kpn-iptv upgrade v0.3.3` once to get the automatic lookup. For versions without a PATH upgrade command, run the tagged installer with `--upgrade`:

```sh
installer="$(curl -fsSL https://raw.githubusercontent.com/roelsroels/kpn-iptv-uxg-lite/v0.3.3/install.sh)" && sh -c "$installer" -- --upgrade
```

The upgrade requires a working KPN IPTV service, a writable `/persistent` mount, and `flock`. It fetches and checks the new files before stopping anything. It saves the existing program, main unit and recovery cache (if present) in a private directory under `/persistent`, then replaces them together and restarts IPTV. It preserves which units are enabled at boot. It checks for a DHCP lease and the proxy, not whether a TV is displaying the multicast stream; tune a live channel to confirm that separately.

If the new service fails to become ready, the installer automatically tries to restore the previous version and start it. It prints an offline `--rollback PATH` command using the exact saved directory, which you can also run later. Keep that backup until the new version is verified. This updates KPN IPTV only; it does not update UniFi firmware.

## Stop KPN IPTV

```sh
systemctl disable --now kpn-iptv-recover.service  # only if opted in
systemctl disable --now kpn-iptv.service
```

Stopping the service interrupts live TV. Disable the recovery unit first so it won’t start IPTV again on the next boot.

## Local checks

Run `sh -n kpn-iptv` and `sh tests.sh` from this directory. The tests use fake router commands; they never change host networking.
