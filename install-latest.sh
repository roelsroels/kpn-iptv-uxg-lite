#!/bin/sh
# Resolve one stable release, then hand off to its version-pinned installer.
set -eu

repository=https://github.com/roelsroels/kpn-iptv-uxg-lite
raw=https://raw.githubusercontent.com/roelsroels/kpn-iptv-uxg-lite

fail() { printf 'kpn-iptv installer: %s\n' "$*" >&2; exit 1; }

# Read GitHub's redirect without following it. Only accept a tag in this repo.
release=$(curl --proto '=https' -fsSI --connect-timeout 5 --max-time 15 \
    -o /dev/null -w '%{redirect_url}' "$repository/releases/latest") ||
    fail 'could not look up the latest stable release on GitHub'
case $release in
    "$repository/releases/tag/"*) tag=${release#"$repository/releases/tag/"} ;;
    *) fail 'GitHub did not return a release tag for this repository' ;;
esac
case $tag in *[!v.0-9]*) fail 'GitHub did not return a stable version tag' ;; esac
printf '%s\n' "$tag" | grep -Exq 'v(0|[1-9][0-9]{0,8})\.(0|[1-9][0-9]{0,8})\.(0|[1-9][0-9]{0,8})' ||
    fail 'GitHub did not return a stable version tag'

installer=$(curl --proto '=https' --proto-redir '=https' -fsSL \
    --connect-timeout 10 --max-time 60 "$raw/$tag/install.sh") ||
    fail "could not download the installer for $tag"
[ -n "$installer" ] || fail "the installer for $tag is empty"
exec sh -c "$installer" -- "$@"
