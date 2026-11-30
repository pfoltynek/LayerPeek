#!/usr/bin/env bash
# Shared guest layer of the test VMs (T-276, docs/test-vms.md): runs a command of the test user inside the user's
# graphical session (the autologin session), e.g. tools/linux-verify.ps1 (test-vms.ps1 verify). Takes the session's
# display, desktop and session type from the systemd user manager (GNOME and Plasma export them there at login).
#   run-in-session.sh COMMAND [ARGUMENT...]
# Exit code 4 when the user has no graphical session (yet).
set -uo pipefail
uid=$(id -u)
export XDG_RUNTIME_DIR=/run/user/$uid DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$uid/bus
export DOTNET_ROOT=$HOME/.dotnet PATH=$HOME/.dotnet:$HOME/.dotnet/tools:$PATH DOTNET_CLI_TELEMETRY_OPTOUT=1 DOTNET_NOLOGO=1
for _ in $(seq 60); do
    environment=$(systemctl --user show-environment 2>/dev/null) || environment=''
    case "$environment" in *WAYLAND_DISPLAY=*|*DISPLAY=*) break ;; esac
    sleep 2
done
found=0
while IFS= read -r line; do
    case "$line" in
        WAYLAND_DISPLAY=*|DISPLAY=*|XAUTHORITY=*|XDG_CURRENT_DESKTOP=*|XDG_SESSION_TYPE=*|XDG_SESSION_DESKTOP=*|DESKTOP_SESSION=*|KDE_FULL_SESSION=*|KDE_SESSION_VERSION=*)
            export "${line?}"; found=1 ;;
    esac
done <<< "$environment"
[ "$found" = 1 ] || { echo "no graphical session of $(id -un) (is the autologin session up?)" >&2; exit 4; }
exec "$@"
