#!/usr/bin/env bash
# Prototype (T-272, docs/test-vms.md): creates, provisions and checks one Linux matrix VM in Incus. T-277 replaces it
# with the Incus provider of tools/test-vms/test-vms.ps1.
#   make-linux-vm.sh NAME INCUS_IMAGE DESKTOP     e.g. make-linux-vm.sh layerpeek-m4-kde debian/13/cloud kde
# The password of the VM user is generated into $XDG_STATE_HOME/LayerPeek/test-vms/NAME.password (mode 0600).
set -uo pipefail
name=$1 image=$2 desktop=$3
state=${XDG_STATE_HOME:-$HOME/.local/state}/LayerPeek/test-vms; mkdir -p "$state"; here=$state
repo=$(cd "$(dirname "$0")/../../.." && pwd)
sdk=$(sed -n 's/.*"version": *"\([^"]*\)".*/\1/p' "$repo/global.json" | head -1)
t0=$(date +%s)
step() { echo "[$(( $(date +%s) - t0 ))s] $*"; }
wait_agent() { for _ in $(seq 100); do incus exec "$name" -- true 2>/dev/null && return 0; sleep 3; done; return 1; }

step "init $image"
incus init "images:$image" "$name" --vm -c limits.cpu=4 -c limits.memory=10GiB -c security.secureboot=false \
    -d root,size=40GiB || { step 'FAIL init'; exit 1; }
incus start "$name" && wait_agent || { step 'FAIL agent'; exit 1; }
incus exec "$name" -- cloud-init status --wait >/dev/null 2>&1
step 'agent up'
incus exec "$name" -- mkdir -p /opt/test-vms
incus file push --mode 0755 "$repo/tools/test-vms/guest/provision.sh" "$repo/tools/test-vms/guest/build-and-test.sh" "$name/opt/test-vms/"
(umask 077; [ -f "$state/$name.password" ] || openssl rand -base64 16 > "$state/$name.password")
incus file push --mode 0600 "$state/$name.password" "$name/root/vm-password"
step 'provision'
incus exec "$name" -- bash /opt/test-vms/provision.sh --desktop "$desktop" --session wayland --user tester \
    --password-file /root/vm-password --sdk "$sdk" > "$here/provision-$name.log" 2>&1
rc=$?
grep -a '^\[provision\|^no ' "$here/provision-$name.log"
[ $rc -eq 0 ] || { step "FAIL provision exit $rc"; tail -20 "$here/provision-$name.log"; exit 1; }
step 'restart'
incus restart --timeout 60 "$name" 2>/dev/null || incus restart --force "$name"
wait_agent
sid=''
for _ in $(seq 40); do
    sid=$(incus exec "$name" -- loginctl list-sessions --no-legend 2>/dev/null | awk '$3=="tester" {print $1; exit}')
    [ -n "$sid" ] && break; sleep 4
done
[ -n "$sid" ] || { step 'FAIL no session'; exit 1; }
sleep 20
incus exec "$name" -- loginctl show-session "$sid" -p Type -p State
uid=$(incus exec "$name" -- id -u tester)
incus exec "$name" --user "$uid" --env XDG_RUNTIME_DIR=/run/user/$uid --env DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$uid/bus -- \
    gdbus call --session --dest org.freedesktop.DBus --object-path /org/freedesktop/DBus \
    --method org.freedesktop.DBus.NameHasOwner org.kde.StatusNotifierWatcher | sed 's/^/SNI watcher: /'
incus exec "$name" -- bash -c '. /etc/os-release; echo "os: $PRETTY_NAME"; gnome-shell --version 2>/dev/null; QT_QPA_PLATFORM=offscreen plasmashell --version 2>/dev/null; QT_QPA_PLATFORM=offscreen kwin_wayland --version 2>/dev/null; ls /usr/share/wayland-sessions /usr/share/xsessions 2>/dev/null | tr "\n" " "; echo; df -h --output=used / | tail -1'
step 'DONE'
