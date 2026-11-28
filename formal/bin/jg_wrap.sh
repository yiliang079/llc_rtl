#!/usr/bin/env bash
# Run jg with hosts: files only so DESKTOP-ACC5DTS -> 127.0.0.1.
# WSL myhostname/mDNS returns fe80:: first and jg_bridge fails (EPF117).
set -euo pipefail
NSS=$(mktemp)
HOSTS=$(mktemp)
cat /etc/hosts >"$HOSTS"
if ! grep -q '[[:space:]]DESKTOP-ACC5DTS' "$HOSTS"; then
  printf '127.0.0.1 DESKTOP-ACC5DTS localhost\n' >>"$HOSTS"
fi
printf 'hosts: files\n' >"$NSS"
if ! unshare --user --map-root-user --mount true 2>/dev/null; then
  exec "$@"
fi
export LLC_JG_HOSTS="$HOSTS" LLC_JG_NSS="$NSS"
exec unshare --user --map-root-user --mount \
  bash -c 'mount --bind "$LLC_JG_HOSTS" /etc/hosts
           mount --bind "$LLC_JG_NSS" /etc/nsswitch.conf
           exec "$@"' \
  bash "$@"
