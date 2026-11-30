#!/usr/bin/env bash
# Prototype (T-272, docs/test-vms.md): creates a Windows 11 Pro test VM in Incus on a Linux host, fully unattended. T-280 replaces it with the Incus provider of tools/test-vms/test-vms.ps1.
#   make-windows-vm.sh NAME WINDOWS_ISO VIRTIO_ISO
# WINDOWS_ISO: the standard Windows 11 ISO ("Download Windows 11 Disk Image (ISO)" on
# https://www.microsoft.com/software-download/windows11; the links there are per session, so the script downloads
# nothing from Microsoft). The edition is Windows 11 Pro (LAYERPEEK_WINDOWS_IMAGE), installed with Microsoft's generic
# installation key of the edition (LAYERPEEK_WINDOWS_KEY): installed, not activated. VIRTIO_ISO: virtio-win.iso (Fedora, https://fedorapeople.org/groups/virt/virtio-win/).
# Needs: incus, mkisofs (cdrtools: -UDF, -eltorito-platform), 7z (p7zip), openssl, ssh-keygen; no root.
# Secrets: the password of the VM user and the SSH key live only in $XDG_STATE_HOME/LayerPeek/test-vms/NAME (mode 0700);
# the seed ISO that carries the filled autounattend.xml is deleted from Incus and the disk after the setup.
set -euo pipefail
name=${1:?name} windows_iso=${2:?Windows ISO} virtio_iso=${3:?virtio-win ISO}
repo=$(cd "$(dirname "$0")/../../.." && pwd)
guest=$repo/tools/test-vms/guest/windows
pool=${LAYERPEEK_TEST_VMS_POOL:-$(incus profile device get default root pool)}
state=${XDG_STATE_HOME:-$HOME/.local/state}/LayerPeek/test-vms/$name
user=tester
sdk=$(sed -n 's/.*"version": *"\([^"]*\)".*/\1/p' "$repo/global.json" | head -1)
pwsh_version=7.6.10
image=${LAYERPEEK_WINDOWS_IMAGE:-Windows 11 Pro}
# The language of the ISO (Setup accepts only a language the image has), from sources/lang.ini of the ISO.
language=${LAYERPEEK_WINDOWS_LANGUAGE:-$(7z x -so "$windows_iso" sources/lang.ini 2>/dev/null | tr -d '\r' |
    awk -F' *= *' '/^\[Available UI Languages\]/ {f=1; next} /^\[/ {f=0} f && NF {print $1; exit}')}
[ -n "$language" ] || { echo "No language in sources/lang.ini of $windows_iso; set LAYERPEEK_WINDOWS_LANGUAGE" >&2; exit 2; }
# Microsoft's generic installation key of Windows 10/11 Pro (installs the edition, never activates it).
key=${LAYERPEEK_WINDOWS_KEY:-VK7JG-NPHTM-C97JM-9MPGT-3V66T}
t0=$(date +%s)
step() { echo "[$(( $(date +%s) - t0 ))s] $*"; }

incus info "$name" >/dev/null 2>&1 && { echo "VM $name already exists" >&2; exit 2; }
umask 077
mkdir -p "$state"

# 1. Install ISO rebuilt without root: extracted with 7z and written again by mkisofs (UDF for install.wim > 4 GiB)
# with efisys_noprompt.bin as the UEFI boot image, so Setup starts without "Press any key to boot from CD". No
# drivers are injected (distrobuilder repack-windows would need root): the NVMe disk needs none and setup runs
# offline; provision.ps1 installs the virtio drivers from VIRTIO_ISO at the first logon. Cached per source ISO.
iso_volume="layerpeek-win-$(sha256sum "$windows_iso" | cut -c1-12)"
if ! incus storage volume show "$pool" "$iso_volume" >/dev/null 2>&1; then
    step "repack $windows_iso"
    work=$(mktemp -d "$state/repack.XXXXXX")
    7z x -y -o"$work/src" "$windows_iso" >/dev/null
    mkisofs -quiet -iso-level 3 -UDF -J -joliet-long -D -N -relaxed-filenames -V LP_WIN11 \
        -b boot/etfsboot.com -no-emul-boot -boot-load-size 8 -hide boot.catalog \
        -eltorito-alt-boot -eltorito-platform efi -b efi/microsoft/boot/efisys_noprompt.bin -no-emul-boot \
        -o "$work/install.iso" "$work/src" 2>/dev/null
    incus storage volume import "$pool" "$work/install.iso" "$iso_volume" --type=iso
    rm -rf "${work:?}"
fi
virtio_volume="layerpeek-virtio-$(sha256sum "$virtio_iso" | cut -c1-12)"
incus storage volume show "$pool" "$virtio_volume" >/dev/null 2>&1 || incus storage volume import "$pool" "$virtio_iso" "$virtio_volume" --type=iso

# 2. Password and SSH key of this VM, only in the state folder.
[ -f "$state/password" ] || { openssl rand -base64 18 | tr -d '/+=\n' | cut -c1-16; echo 'Aa1-'; } | tr -d '\n' > "$state/password"
[ -f "$state/id_ed25519" ] || ssh-keygen -q -t ed25519 -N '' -C "layerpeek-test-vm-$name" -f "$state/id_ed25519"

# 3. Seed ISO: filled autounattend.xml, provision.ps1, seed.json, the public key.
step 'seed ISO'
seed=$(mktemp -d "$state/seed.XXXXXX")
trap 'rm -rf "${seed:?}"' EXIT
# The values go to sed through a script file in the private seed folder, never on a command line (ps would show them).
printf 's/@COMPUTER@/%s/\ns/@LANGUAGE@/%s/g\ns/@IMAGE@/%s/\ns/@KEY@/%s/\ns/@USER@/%s/g\ns/@PASSWORD@/%s/g\n' \
    "$(echo "$name" | tr -cd 'A-Za-z0-9-' | cut -c1-15)" "$language" "$image" "$key" "$user" "$(cat "$state/password")" > "$seed/fill.sed"
sed -f "$seed/fill.sed" "$guest/autounattend.xml" > "$seed/autounattend.xml"
rm -f "$seed/fill.sed"
cp "$guest/provision.ps1" "$seed/"
cp "$state/id_ed25519.pub" "$seed/authorized_keys"
printf '{ "sdk": "%s", "powershellVersion": "%s" }\n' "$sdk" "$pwsh_version" > "$seed/seed.json"
echo 'LayerPeek test VM seed (T-272)' > "$seed/layerpeek-seed.txt"
mkisofs -quiet -J -r -V LPSEED -o "$state/seed.iso" "$seed"
rm -rf "${seed:?}"
incus storage volume import "$pool" "$state/seed.iso" "$name-seed" --type=iso
rm -f "$state/seed.iso"

# 4. The VM: UEFI with Secure Boot (Incus default), vTPM, NVMe disk.
step 'create VM'
incus init --empty --vm "$name" -c limits.cpu=4 -c limits.memory=8GiB -c image.os=Windows
# The disk first: empty, the firmware skips it and boots the ISO; after the first Setup reboot it boots Windows
# (the ISO boots Setup without a key prompt, so ISO first would install again and again).
incus config device override "$name" root size=80GiB io.bus=nvme boot.priority=20
incus config device add "$name" vtpm tpm path=/dev/tpm0
# The ISOs over USB: Windows PE has no virtio-scsi driver (the Incus default bus of ISO volumes) and would stop at
# "A media driver your computer needs is missing"; USB mass storage it has built in.
incus config device add "$name" install disk pool="$pool" source="$iso_volume" boot.priority=10 io.bus=usb
incus config device add "$name" virtio disk pool="$pool" source="$virtio_volume" io.bus=usb
incus config device add "$name" seed disk pool="$pool" source="$name-seed" io.bus=usb
incus start "$name"
step "started; window: incus console $name --type=vga"

# 5. Wait for provision.ps1 (C:\layerpeek-provision.done), reachable over SSH on the lease of the Incus bridge.
network=$(incus config device get "$name" eth0 network 2>/dev/null || incus profile device get default eth0 network)
mac=$(incus config get "$name" volatile.eth0.hwaddr)
ssh_opts=(-i "$state/id_ed25519" -o StrictHostKeyChecking=accept-new -o UserKnownHostsFile="$state/known_hosts" -o ConnectTimeout=5 -o BatchMode=yes)
for _ in $(seq 360); do
    ip=$(incus network list-leases "$network" -f csv | awk -F, -v mac="$mac" 'tolower($2)==tolower(mac) && $3 ~ /\./ {print $3; exit}')
    if [ -n "$ip" ] && ssh "${ssh_opts[@]}" "$user@$ip" 'Test-Path C:\layerpeek-provision.done' 2>/dev/null | grep -q True; then
        echo "$ip" > "$state/address"
        step "provisioned at $ip"
        break
    fi
    sleep 20
done
[ -f "$state/address" ] || { step 'FAIL: not provisioned after 2 hours (log in the VM: C:\layerpeek-provision.log)'; exit 1; }

# 6. Install media out, snapshot of the clean state.
incus stop --timeout 120 "$name" || incus stop --force "$name"
incus config device remove "$name" install
incus config device remove "$name" seed
incus storage volume delete "$pool" "$name-seed"
incus snapshot create "$name" provisioned
incus start "$name"
step "done; ssh -i $state/id_ed25519 $user@$(cat "$state/address")"
