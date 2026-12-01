#!/usr/bin/env bash
# Shared guest layer of the test VMs (T-280, docs/test-vms.md; prototype tried on all 10 matrix VMs in T-276).
# Runs as root inside a fresh cloud-image VM of any hypervisor (tools/test-vms/test-vms.ps1 create). Installs the desktop
# of one matrix cell, an autologin user, the build prerequisites of docs/prerequisites.md, the .NET SDK of global.json,
# PowerShell 7 with Pester and a browser for the E2E tests for that user.
#   provision.sh --desktop gnome|kde --session wayland|x11 --user NAME --password-file FILE --sdk VERSION [--with-chrome]
#   provision.sh --switch-session --desktop gnome|kde --session wayland|x11 --user NAME
# --switch-session only rewrites the autologin of a provisioned VM (restart the VM afterwards).
# --with-chrome: Ubuntu has Chromium only as a snap, which the E2E tests cannot use; this installs Google Chrome from
# its .deb (proprietary, test VM only). Without it the browser tests are skipped there.
# Exit codes: 2 bad arguments or unsupported distribution, 3 the session does not exist on this distribution.
set -euo pipefail

desktop='' session='' user='' password_file='' sdk='' with_chrome=0 switch_only=0
pwsh_version=7.6.10
while [ $# -gt 0 ]; do
    case "$1" in
        --desktop) desktop=$2; shift 2 ;;
        --session) session=$2; shift 2 ;;
        --user) user=$2; shift 2 ;;
        --password-file) password_file=$2; shift 2 ;;
        --sdk) sdk=$2; shift 2 ;;
        --with-chrome) with_chrome=1; shift ;;
        --switch-session) switch_only=1; shift ;;
        *) echo "unknown argument: $1" >&2; exit 2 ;;
    esac
done
: "${desktop:?--desktop}" "${session:?--session}" "${user:?--user}"
[ "$switch_only" = 1 ] || : "${password_file:?--password-file}" "${sdk:?--sdk}"
case "$desktop" in gnome|kde) ;; *) echo "unknown desktop: $desktop" >&2; exit 2 ;; esac
case "$session" in wayland|x11) ;; *) echo "unknown session: $session" >&2; exit 2 ;; esac

. /etc/os-release
VERSION_ID=${VERSION_ID:-rolling}  # Arch has none
family=$ID
case " $ID ${ID_LIKE:-} " in *' arch '*) family=arch ;; *' debian '*|*' ubuntu '*) [ "$ID" = ubuntu ] || family=debian ;; esac

log() { printf '[provision %s] %s\n' "$(date +%T)" "$*"; }

ensure_network() {
    # Ubuntu's network-manager ships /usr/lib/netplan/00-network-manager-all.yaml (renderer NetworkManager): the next
    # daemon-reload (the systemd upgrade inside the desktop install) regenerates netplan for NetworkManager and removes the
    # systemd-networkd configuration, so a restarted networkd drops the address while NetworkManager leaves the interface
    # unmanaged until a reboot (T-282 trial 2026-12-01 on Hyper-V: no address, SSH gone). 'netplan apply' hands the
    # interface over now; the address may change (another DHCP client id), the Hyper-V provider looks it up again.
    ip -4 route show default 2>/dev/null | grep -q . && return 0
    command -v netplan >/dev/null 2>&1 || return 0
    log 'no IPv4 default route: netplan apply'
    netplan apply || true
    local i
    for i in $(seq 1 45); do
        ip -4 route show default 2>/dev/null | grep -q . && { log "network back: $(ip -4 -br address | grep -v '^lo ' | tr -s ' ' | tr '\n' ';')"; return 0; }
        sleep 2
    done
    log 'still no IPv4 default route after netplan apply'
}

install_packages() {
    # Three tries: a slow or broken mirror fails a whole transaction (pacman tries the next mirror on the next run).
    local try
    for try in 1 2 3; do
        ensure_network
        case "$family" in
            ubuntu|debian)
                export DEBIAN_FRONTEND=noninteractive
                apt-get update -q && apt-get install -y -q "$@" && return 0 ;;
            arch)
                pacman -Syu --noconfirm --needed "$@" && return 0 ;;
        esac
        log "package install failed (try $try of 3)"
        sleep 10
    done
    return 1
}

if [ "$family" = arch ] && ! grep -q '^Server = https://geo.mirror.pkgbuild.com/' /etc/pacman.d/mirrorlist; then
    # The cloud image lists mirrors.kernel.org first, which timed out in the T-276 trial: the Arch GeoIP mirror first.
    sed -i '1i Server = https://geo.mirror.pkgbuild.com/$repo/os/$arch' /etc/pacman.d/mirrorlist
fi

if [ "$switch_only" = 0 ]; then
# --- desktop of the matrix cell -------------------------------------------------------------------------------------
log "desktop $desktop ($ID $VERSION_ID)"
case "$family:$desktop" in
    ubuntu:gnome) install_packages ubuntu-desktop-minimal ;;
    ubuntu:kde)   install_packages kubuntu-desktop
                  # Kubuntu 24.04 (Plasma 5.27) logs into X11 and has no Wayland session without this package.
                  # (Kubuntu 26.04+ has it in plasma-workspace; 'apt-cache show' also succeeds for a package only referred to.)
                  case "$(apt-cache policy plasma-workspace-wayland | awk '/Candidate:/ {print $2}')" in
                      ''|'(none)') ;;
                      *) install_packages plasma-workspace-wayland ;;
                  esac
                  # Kubuntu 26.04+ logs into Wayland only; the X11 session (Plasma <= 6.7) is an extra package.
                  case "$(apt-cache policy plasma-session-x11 | awk '/Candidate:/ {print $2}')" in
                      ''|'(none)') ;;
                      *) install_packages plasma-session-x11 kwin-x11 ;;
                  esac ;;
    debian:gnome) install_packages task-gnome-desktop gnome-shell-extension-appindicator ;;
    debian:kde)   install_packages task-kde-desktop ;;
    arch:gnome)   install_packages gnome gnome-shell-extension-appindicator ;;
    arch:kde)     install_packages plasma-meta sddm konsole dolphin ;;
    *) echo "unsupported: $family $desktop" >&2; exit 2 ;;
esac
ensure_network

# --- build prerequisites (docs/prerequisites.md, Linux) -------------------------------------------------------------
log 'build prerequisites'
case "$family" in
    ubuntu|debian)
        icu=$(apt-cache search --names-only '^libicu[0-9]+$' | awk '{print $1}' | sort -V | tail -1)
        install_packages curl git "$icu" zlib1g zlib1g-dev libfontconfig1 libx11-6 libice6 libsm6 libwayland-client0 \
            libxkbcommon0 libdbus-1-3 clang lld make nasm pkg-config diffutils xz-utils binutils dbus-daemon \
            squashfs-tools tzdata
        case "$ID:$VERSION_ID" in ubuntu:24.04) install_packages libfuse2t64 ;; esac ;;
    arch)
        install_packages curl git icu zlib fontconfig libx11 libice libsm wayland libxkbcommon dbus clang lld make nasm \
            pkgconf diffutils xz binutils squashfs-tools fuse2 ;;
esac

# --- browser for the E2E tests (prerequisites.md: the distribution's Chromium; Ubuntu only Google Chrome) ------------
case "$family" in
    debian) log 'browser chromium'; install_packages chromium ;;
    arch)   log 'browser chromium'; install_packages chromium ;;
    ubuntu) if [ "$with_chrome" = 1 ]; then
                log 'browser google-chrome (.deb)'
                curl -fsSL https://dl.google.com/linux/direct/google-chrome-stable_current_amd64.deb -o /tmp/google-chrome.deb
                install_packages /tmp/google-chrome.deb
                rm -f /tmp/google-chrome.deb
            else
                log 'no browser (Ubuntu has Chromium only as a snap; --with-chrome installs Google Chrome)'
            fi ;;
esac

# --- user with autologin into the session of the cell ---------------------------------------------------------------
log "user $user"
id "$user" >/dev/null 2>&1 || useradd --create-home --shell /bin/bash "$user"
for group in sudo wheel; do getent group "$group" >/dev/null && usermod -aG "$group" "$user"; done
printf '%s:%s\n' "$user" "$(cat "$password_file")" | chpasswd
rm -f "$password_file"
fi
id "$user" >/dev/null 2>&1 || { echo "no user $user (provision the VM first)" >&2; exit 2; }

case "$desktop:$session" in
    gnome:wayland) xsession=ubuntu; [ "$family" = ubuntu ] || xsession=gnome ;;
    gnome:x11)     xsession=ubuntu-xorg; [ "$family" = ubuntu ] || xsession=gnome-xorg ;;
    kde:wayland)   xsession=plasma; [ -e /usr/share/wayland-sessions/plasmawayland.desktop ] && xsession=plasmawayland ;;
    kde:x11)       xsession=plasmax11; [ -e /usr/share/xsessions/plasmax11.desktop ] || xsession=plasma ;;
esac
case "$session" in wayland) session_dir=/usr/share/wayland-sessions ;; *) session_dir=/usr/share/xsessions ;; esac
if [ ! -e "$session_dir/$xsession.desktop" ]; then
    echo "no $session session $xsession on $ID $VERSION_ID: $(ls "$session_dir" 2>/dev/null | tr '\n' ' ')" >&2
    exit 3
fi
log "session $xsession"
if [ "$desktop" = gnome ]; then
    case "$family" in ubuntu) gdm=/etc/gdm3/custom.conf ;; debian) gdm=/etc/gdm3/daemon.conf ;; *) gdm=/etc/gdm/custom.conf ;; esac
    mkdir -p "$(dirname "$gdm")"
    printf '[daemon]\nAutomaticLoginEnable=True\nAutomaticLogin=%s\nWaylandEnable=%s\n' "$user" \
        "$([ "$session" = wayland ] && echo true || echo false)" > "$gdm"
    install -d /var/lib/AccountsService/users
    printf '[User]\nSession=%s\nSystemAccount=false\n' "$xsession" > "/var/lib/AccountsService/users/$user"
    systemctl enable gdm 2>/dev/null || systemctl enable gdm3 2>/dev/null || true
    install -d /etc/dconf/profile /etc/dconf/db/local.d
    printf 'user-db:user\nsystem-db:local\n' > /etc/dconf/profile/user
    # No screen lock, blanking or suspend: GNOME disables extensions on the lock screen, so the AppIndicator extension
    # (the tray host) is inactive once the idle VM locks itself (T-281 trial); the window stays usable for manual checks.
    printf "[org/gnome/desktop/session]\nidle-delay=uint32 0\n\n[org/gnome/desktop/screensaver]\nlock-enabled=false\n\n[org/gnome/settings-daemon/plugins/power]\nsleep-inactive-ac-type='nothing'\n" \
        > /etc/dconf/db/local.d/00-layerpeek-idle
    if [ "$family" != ubuntu ]; then
        # Debian and Arch ship the AppIndicator extension disabled: switch it on by default for every user (dconf system
        # database). "GNOME without the extension" of T-270 is checked by switching it off by hand.
        # The UUID differs: Debian packages it as ubuntu-appindicators@ubuntu.com, Arch as appindicatorsupport@rgcjonas.gmail.com.
        uuid=$(basename "$(ls -d /usr/share/gnome-shell/extensions/*appindicator* | head -1)")
        printf "[org/gnome/shell]\nenabled-extensions=['%s']\n" "$uuid" > /etc/dconf/db/local.d/00-layerpeek-extensions
    fi
    dconf update
else
    install -d /etc/sddm.conf.d
    printf '[Autologin]\nUser=%s\nSession=%s\n' "$user" "$xsession" > /etc/sddm.conf.d/autologin.conf
    systemctl enable sddm 2>/dev/null || true
    # No screen lock, blanking or suspend (system defaults in /etc/xdg; Plasma 6 powerdevilrc, Plasma 5
    # powermanagementprofilesrc).
    install -d /etc/xdg
    printf '[Daemon]\nAutolock=false\nLockOnResume=false\nTimeout=0\n' > /etc/xdg/kscreenlockerrc
    printf '[AC][Display]\nDimDisplayWhenIdle=false\nTurnOffDisplayWhenIdle=false\n\n[AC][SuspendAndShutdown]\nAutoSuspendAction=0\n' > /etc/xdg/powerdevilrc
    printf '[AC][DPMSControl]\nidleTime=0\n\n[AC][DimDisplay]\nidleTime=0\n' > /etc/xdg/powermanagementprofilesrc
fi
systemctl set-default graphical.target
[ "$switch_only" = 0 ] || { log "done (session $session)"; exit 0; }

# --- .NET SDK, PowerShell 7 and Pester for the user (prerequisites.md: per user in ~/.dotnet) ------------------------
# PowerShell as a dotnet global tool like prerequisites.md (7.6.x needs the .NET 10 runtime next to it; 7.7.0 does not
# start on Linux as a tool). Installed from the home folder: global.json of the repository would pick another SDK.
log ".NET SDK $sdk, PowerShell $pwsh_version, Pester"
runuser -u "$user" -- env HOME="$(getent passwd "$user" | cut -d: -f6)" bash -c "
    set -e
    cd ~
    curl -fsSL https://dot.net/v1/dotnet-install.sh -o /tmp/dotnet-install.sh
    bash /tmp/dotnet-install.sh --version '$sdk' --install-dir ~/.dotnet >/dev/null
    bash /tmp/dotnet-install.sh --runtime dotnet --channel 10.0 --install-dir ~/.dotnet >/dev/null
    export DOTNET_ROOT=\$HOME/.dotnet PATH=\$HOME/.dotnet:\$HOME/.dotnet/tools:\$PATH DOTNET_CLI_TELEMETRY_OPTOUT=1 DOTNET_NOLOGO=1
    dotnet tool list --global | grep -qi '^powershell ' || dotnet tool install --global PowerShell --version '$pwsh_version' >/dev/null
    pwsh -NoProfile -Command 'if (-not (Get-Module -ListAvailable Pester | Where-Object Version -ge 5.0.0)) { Install-Module Pester -Scope CurrentUser -MinimumVersion 5.0.0 -Force }'
    grep -q DOTNET_ROOT ~/.bashrc || printf 'export DOTNET_ROOT=\$HOME/.dotnet\nexport PATH=\$HOME/.dotnet:\$HOME/.dotnet/tools:\$PATH\nexport DOTNET_CLI_TELEMETRY_OPTOUT=1\n' >> ~/.bashrc
"
log done
