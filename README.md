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
installer="$(curl -fsSL https://raw.githubusercontent.com/roelsroels/kpn-iptv-uxg-lite/v0.1.0/install.sh)" && sh -c "$installer"
```

The installer checks for `eth1`, `br100`, `improxy`, and the DHCP client before installing anything. It stages the script and systemd unit, reloads systemd's unit definitions, and leaves both services' running and boot states unchanged. It refuses to overwrite modified or older files. To inspect before running, download [the pinned installer](https://github.com/roelsroels/kpn-iptv-uxg-lite/blob/v0.1.0/install.sh) first and run `sh install.sh` after review.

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

Run `/usr/local/sbin/kpn-iptv check` before starting the service. This is a read-only software check and can also be run as `sh ./kpn-iptv check` from the copied source if the installed script is gone. It checks for `improxy` and the other dependencies, including standalone or BusyBox `udhcpc`.

The service runs the same check before changing any network settings. If `improxy` is missing, it logs the reason and does not repeatedly restart or try to download a replacement. Restore a copy compatible with the current firmware and rerun the check. If the upgrade also removed the custom files, restore the script and unit, run `systemctl daemon-reload`, and confirm that no other IPTV proxy is running before restarting the service.

## Roll back

```sh
systemctl disable --now kpn-iptv.service
systemctl enable --now udm-iptv.service
```

Restore any original boot hook you paused for testing. The original package and `/etc/udm-iptv.conf` were not changed by this installation.

## Local checks

Run `sh -n kpn-iptv` and `sh tests.sh` from this directory. The tests use fake router commands; they never change host networking.
