# Changelog

Changes to KPN multicast IPTV for the UniFi UXG-Lite, from the initial commit onward. For the current installation and upgrade instructions, see the [README](README.md).

## Unreleased

## [v0.3.5] — 2026-12-13

- Added this changelog and linked it from the README. No changes to multicast IPTV behaviour.
- Added a version-independent installation command that finds the latest stable GitHub release and uses that tag for all installation files.

## [v0.3.4] — 2026-11-28

- Moved gateway settings into `/etc/kpn-iptv.conf`: interfaces and VLAN, IGMP and quickleave, DHCP, routes, timing, and passive update checks. The service validates the file without executing it and uses a snapshot of the settings until the next restart.
- Fresh installs and upgrades from older versions create the config with the previous defaults if it is missing. Upgrades preserve existing settings.
- Included the config in upgrade backups and opt-in offline recovery. Recovery restores a missing config without overwriting a surviving one; rerunning `--enable-recovery` refreshes the saved copy without restarting IPTV.

## [v0.3.3] — 2026-11-28

- Made `kpn-iptv upgrade` find the latest stable GitHub release and install it only if it is newer. Explicit version tags still work.
- Added `kpn-iptv check-updates` for a read-only check. Interactive root help and status can show a cached update notice; service startup, recovery, and non-interactive commands do not perform passive checks.

## [v0.3.2] — 2026-11-28

- Added help, status, pinned upgrade, and recovery commands to the existing `kpn-iptv` executable on the gateway’s PATH. The CLI banner shows the installed version and repository URL.
- Made the cached recovery installer executable by root. Running it through `sh` remains supported, including when the partition is mounted `noexec`.

## [v0.3.1] — 2026-11-28

- Added installer-managed upgrades and offline rollback. The installer checks new files before stopping IPTV, saves the previous files and recovery cache to `/persistent`, and preserves boot enablement.
- Added a DHCP lease and IGMP proxy readiness check after restart. If startup fails, the installer tries to restore the previous release and prints a manual rollback command.
- Prevented concurrent upgrade and rollback operations and skipped the restart when the installed files already match.
- Added a version and repository banner to the installer.

## [v0.3.0] — 2026-11-28

- Removed migration instructions, runtime checks, and service ordering tied to a particular previous IPTV setup. The installer and recovery are standalone.
- Kept the safeguards against a second IGMP proxy or an existing IPTV interface. Updated the CLI runbook for testing, stopping, and recovering KPN IPTV.

## [v0.2.1] — 2026-11-28

- Moved offline recovery from `/data` to `/persistent/kpn-iptv` because `/data` can reside on the root overlay. Recovery now requires a dedicated, writable ext4 mount at `/persistent`.
- Updated the recovery boot unit and diagnostics to use the new location.

## [v0.2.0] — 2026-11-28

- Added a CLI runbook and read-only diagnostics covering service state, the IPTV lease, routes, multicast traffic, and logs.
- Added opt-in recovery for firmware upgrades. After a successful trial, `--enable-recovery` saves checksummed release files and enables a separate boot unit that restores missing files without downloading anything. Manual offline recovery is available if the boot unit disappears.

## [v0.1.0] — 2026-11-28

- First tagged release. Added the version-pinned one-line installer for the ARM64 UXG-Lite. It checks prerequisites and stages the script and systemd unit without starting, stopping, or enabling the service.

## Initial development — 2026-11-28

- [Initial submission][initial]: Added the KPN multicast IPTV service for WAN VLAN 4 to LAN bridge `br100`, using a standalone or BusyBox `udhcpc` client for KPN DHCP option 121 routes, IPv4 IGMPv3, and an IPTV-only NAT rule. It ignores DHCP default routes and DNS and removes only the interface and NAT rule it owns. Included manual setup instructions and mocked network tests.
- [Firmware preflight][preflight]: Added `kpn-iptv check`, expanded prerequisite checks, and provided a clear startup error when the firmware’s `improxy` is missing or not executable.

[v0.3.5]: https://github.com/roelsroels/kpn-iptv-uxg-lite/releases/tag/v0.3.5
[v0.3.4]: https://github.com/roelsroels/kpn-iptv-uxg-lite/releases/tag/v0.3.4
[v0.3.3]: https://github.com/roelsroels/kpn-iptv-uxg-lite/releases/tag/v0.3.3
[v0.3.2]: https://github.com/roelsroels/kpn-iptv-uxg-lite/releases/tag/v0.3.2
[v0.3.1]: https://github.com/roelsroels/kpn-iptv-uxg-lite/releases/tag/v0.3.1
[v0.3.0]: https://github.com/roelsroels/kpn-iptv-uxg-lite/releases/tag/v0.3.0
[v0.2.1]: https://github.com/roelsroels/kpn-iptv-uxg-lite/releases/tag/v0.2.1
[v0.2.0]: https://github.com/roelsroels/kpn-iptv-uxg-lite/releases/tag/v0.2.0
[v0.1.0]: https://github.com/roelsroels/kpn-iptv-uxg-lite/releases/tag/v0.1.0
[initial]: https://github.com/roelsroels/kpn-iptv-uxg-lite/commit/1215bdca892899e8f5b044a1148103448d13e8d9
[preflight]: https://github.com/roelsroels/kpn-iptv-uxg-lite/commit/163491e4ad7dd8c8b2a1aee1b140f1655dc9f349
