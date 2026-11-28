# KPN multicast IPTV on the UXG-Lite

A standalone service for KPN multicast IPTV on a UniFi UXG-Lite. It uses tools already supplied by the gateway firmware and does not install packages. The included configuration is for this layout:

- KPN IPTV: `eth1` → WAN VLAN `4` (`iptv`) → `improxy` → `br100` (local VLAN `100`).
- IPTV DHCP sends `IPTV_RG` (option 60) and requests classless routes (option 121). It ignores any offered default route and DNS. It adds one masquerade rule matching only traffic routed out of `iptv`.
- The proxy uses IPv4 IGMPv3 with quickleave enabled. The script does not change WAN VLAN 6, UniFi firewall policies, port profiles, or switch snooping settings.
- No parallel proxies: leave UniFi’s native IPTV proxy off while using this service. The script refuses to replace a pre-existing `iptv` interface. It marks the one it creates and removes only that interface and its own tagged NAT rule on stop.

See the [changelog](CHANGELOG.md) for the full release history.

## Trial installation

Trial during a maintenance window with local access. Stop and disable any other service or boot hook that manages IPTV on the gateway. Leave UniFi’s built-in IPTV proxy off while this service is in use.

Run this one-liner **as root on the UXG-Lite**, not on your workstation. It finds the [latest stable GitHub release](https://github.com/roelsroels/kpn-iptv-uxg-lite/releases/latest) and uses that exact tag for the installer and all of its downloads:

```sh
installer="$(curl -fsSL https://raw.githubusercontent.com/roelsroels/kpn-iptv-uxg-lite/main/install-latest.sh)" && sh -c "$installer"
```

The installer checks the configured WAN and bridge interfaces, `improxy`, and the DHCP client before installing anything. It stages the script, systemd unit, and default config (only if absent), then prints the CLI runbook. The default mode does not start, stop, or enable any service. To inspect before running or to install a specific version, select a tag from [Releases](https://github.com/roelsroels/kpn-iptv-uxg-lite/releases), download its `install.sh` from the tagged source, and run `sh install.sh` after review. Use `sh install.sh --help` for the runbook or `sh install.sh --status` for read-only diagnostics. If using the one-liner, pass options as `sh -c "$installer" -- --status` in the same shell.

<details>
<summary>Manual copy, without the installer</summary>

Copy `kpn-iptv`, `kpn-iptv.service`, and `kpn-iptv.conf` from the same release to the router. For a fresh installation, run from that directory as root:

```sh
sh ./kpn-iptv check ./kpn-iptv.conf &&
    [ ! -e /etc/kpn-iptv.conf ] && [ ! -L /etc/kpn-iptv.conf ] &&
    install -m 0644 kpn-iptv.conf /etc/kpn-iptv.conf &&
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

Tune both boxes to the same live channel in multicast mode, then switch channels on one. Verify the other keeps playing and the multicast routing table shows traffic from the IPTV interface toward the bridge. Also test different live channels, playback after standby, replay, and normal internet access. If changing channels on one box interrupts the other, try `QUICKLEAVE=disable` in the config and retest.

If the trial passes, run `systemctl enable kpn-iptv.service`. Check service startup after a subsequent reboot. Keep an off-router copy: UniFi firmware updates may remove custom system files.

## Commands on the gateway

`kpn-iptv` is the executable at `/usr/local/sbin/kpn-iptv`. systemd uses it to start the service; from the shell, run `kpn-iptv` for help, `kpn-iptv check` to validate the config and dependencies, or `kpn-iptv status` for diagnostics. `kpn-iptv check-updates` checks GitHub without installing anything.

Interactive root help and status can show an update notice. The check has a three-second timeout and is cached for one hour, even if GitHub is unreachable. It never starts an upgrade. Service startup, DHCP, recovery, and non-interactive help/status never check GitHub.

The files in `/persistent/kpn-iptv` are a separate recovery copy. Its `install.sh` is executable by root. Keep it even while the PATH command is working: firmware can remove files under `/usr/local`. If the persistent partition is mounted `noexec`, use `sh /persistent/kpn-iptv/install.sh` with the same options.

## Gateway configuration

Edit `/etc/kpn-iptv.conf` as root. The [example file](kpn-iptv.conf) lists all settings: WAN and bridge interfaces, VLAN, IGMP and quickleave, DHCP, routes, and timing. Use one unquoted `KEY=value` per line; blank lines and lines beginning with `#` are allowed. The file is parsed as data, not executed. Set `UPDATE_CACHE_SECONDS=0` to disable passive update notices without disabling `kpn-iptv check-updates` or `kpn-iptv upgrade`.

After editing, validate and restart when a brief TV interruption is OK:

```sh
kpn-iptv check && systemctl restart kpn-iptv.service
```

After verifying live TV, rerun `sh /persistent/kpn-iptv/install.sh --enable-recovery` if you opted into offline recovery. It updates the saved config without restarting IPTV. Keep a separate copy of your config off the gateway.

## After a firmware upgrade

### Enable offline recovery before upgrading

Once live multicast has been tested and `kpn-iptv.service` is running and enabled, opt in from the gateway's root shell. If you installed the latest release, use:

```sh
installer="$(curl -fsSL https://raw.githubusercontent.com/roelsroels/kpn-iptv-uxg-lite/main/install-latest.sh)" && sh -c "$installer" -- --enable-recovery
```

If you are running an older release, download the `install.sh` from that tag and run `sh install.sh --enable-recovery` instead. The installer checks that the installed IPTV files match the release and `/persistent` is a dedicated, writable ext4 mount. It saves the checksummed release and current config under `/persistent/kpn-iptv` and enables the separate recovery boot unit without restarting IPTV.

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

If your installed command requires a version argument or has no upgrade command, use the latest-release installer with `--upgrade`:

```sh
installer="$(curl -fsSL https://raw.githubusercontent.com/roelsroels/kpn-iptv-uxg-lite/main/install-latest.sh)" && sh -c "$installer" -- --upgrade
```

The upgrade requires a working KPN IPTV service, a writable `/persistent` mount, and `flock`. It fetches and checks the new files before stopping anything. It backs up the existing program, main unit, config and recovery cache (if present) in a private directory under `/persistent`. Upgrading from v0.3.3 or older creates the config with the previous stock settings. An existing `/etc/kpn-iptv.conf` is preserved as-is, and the recovery copy is updated if recovery was enabled. The upgrade preserves which units are enabled at boot and checks for a DHCP lease and the proxy. Tune a live channel to confirm TV playback.

If the new service fails to become ready, the installer automatically tries to restore the previous version and start it. It prints an offline `--rollback PATH` command using the exact saved directory, which you can also run later. Keep that backup until the new version is verified. This updates KPN IPTV only; it does not update UniFi firmware.

## Stop KPN IPTV

```sh
systemctl disable --now kpn-iptv-recover.service  # only if opted in
systemctl disable --now kpn-iptv.service
```

Stopping the service interrupts live TV. Disable the recovery unit first so it won’t start IPTV again on the next boot.

## Local checks

Run `sh -n kpn-iptv`, `sh -n install-latest.sh`, and `sh tests.sh` from this directory. The tests use fake router commands; they never change host networking.
