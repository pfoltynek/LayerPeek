<#
.SYNOPSIS
    Provider of the test VMs for Linux hosts: Incus VMs (T-281, docs/test-vms.md, interface "Rozhraní poskytovatele").
.DESCRIPTION
    Images images:<distribution>/cloud with cloud-init and the Incus agent: commands and files through the agent
    (incus exec, incus file push/pull), no SSH and no network into the VM needed. Lessons of the T-276 trial: long
    commands run in their own systemd unit (systemd-run), not in the cgroup of incus-agent (an OOM in the tests otherwise
    kills the agent and the connection); uid/gid of the user from 'id' in the VM (on Ubuntu the group of 'tester' is not
    1001); 'incus stop' with a timeout, then --force (Kubuntu 24.04 did not power off within 5 minutes); 10 GiB of memory.
    The program is 'incus' or $env:LAYERPEEK_INCUS (the Pester tests use a stand-in).
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot '..' 'TestVms.psm1') -Scope Local -Function Invoke-TestVmNative, Write-TestVmStep, Get-TestVmFreeSpaceProblem

function Get-IncusProgram { if ($env:LAYERPEEK_INCUS) { $env:LAYERPEEK_INCUS } else { 'incus' } }

function Invoke-Incus {
    <# .SYNOPSIS Runs incus; throws when it fails (unless -AllowFailure, then returns the exit code). #>
    param([Parameter(Mandatory)] [string[]] $Arguments, [switch] $AllowFailure, [switch] $Quiet, [string] $LogPath)
    $parameters = @{ FilePath = (Get-IncusProgram); ArgumentList = $Arguments; Quiet = $Quiet }
    if ($LogPath) { $parameters.LogPath = $LogPath }
    $code = Invoke-TestVmNative @parameters
    if ($code -ne 0 -and -not $AllowFailure) { throw "incus $($Arguments[0..([Math]::Min(2, $Arguments.Count - 1))] -join ' ') ... failed with exit code $code." }
    $code
}

function Get-IncusOutput {
    param([Parameter(Mandatory)] [string[]] $Arguments)
    $output = & (Get-IncusProgram) @Arguments 2>$null
    if ($LASTEXITCODE -ne 0) { return $null }
    ($output -join "`n").Trim()
}

function Get-IncusPoolSpaceProblem {
    <# .SYNOPSIS Too little free space in the storage pool of the root disk of the default profile; $null when enough or unknown. #>
    param([int] $RequiredGiB = 30)
    $pool = Get-IncusOutput @('profile', 'device', 'get', 'default', 'root', 'pool')
    if (-not $pool) { return $null }
    $info = Get-IncusOutput @('storage', 'info', $pool, '--bytes')
    if ($info -notmatch 'space used:\s*"?(\d+)' ) { return $null }
    $used = [int64] $Matches[1]
    if ($info -notmatch 'total space:\s*"?(\d+)') { return $null }
    Get-TestVmFreeSpaceProblem -FreeBytes ([int64] $Matches[1] - $used) -RequiredGiB $RequiredGiB -Where "in the Incus storage pool $pool" -Hint 'or free space in the pool: incus storage info'
}

function Test-TestVmProviderPrerequisites {
    <# .SYNOPSIS The problems that keep this host from running the VMs, each with what to do; empty when ready. #>
    $problems = [System.Collections.Generic.List[string]]::new()
    if (-not (Get-Command (Get-IncusProgram) -ErrorAction SilentlyContinue)) {
        $problems.Add('incus is not installed: install Incus (https://linuxcontainers.org/incus/docs/main/installing/) and run "incus admin init".')
        return $problems
    }
    if ($null -eq (Get-IncusOutput @('list', '--format', 'csv', '--columns', 'n'))) {
        $problems.Add('incus does not answer: add yourself to the group incus-admin (or incus) and log in again, check "incus list".')
    }
    else {
        $space = Get-IncusPoolSpaceProblem
        if ($space) { $problems.Add($space) }
    }
    if (-not (Test-Path '/dev/kvm')) { $problems.Add('/dev/kvm is missing: switch on hardware virtualization (VT-x / AMD-V) in the firmware.') }
    if (-not (Get-Command remote-viewer -ErrorAction SilentlyContinue)) {
        $problems.Add('remote-viewer (virt-viewer) is missing: needed only for the VM window (test-vms.ps1 console).')
    }
    $problems
}

function Get-TestVmInstanceState {
    <# .SYNOPSIS 'Running', 'Stopped' ... or $null when the VM does not exist. #>
    param([Parameter(Mandatory)] [string] $Name, [string] $StateDirectory)
    $state = Get-IncusOutput @('list', "^$([regex]::Escape($Name))$", '--format', 'csv', '--columns', 's')
    if (-not $state) { return $null }
    (Get-Culture).TextInfo.ToTitleCase($state.ToLowerInvariant())
}

function New-TestVmInstance {
    <# .SYNOPSIS incus init of the cloud image of the row (Secure Boot off: the Arch image has no signed boot loader). #>
    param([Parameter(Mandatory)] [string] $Name, [Parameter(Mandatory)] [pscustomobject] $Cell, [string] $StateDirectory)
    $space = Get-IncusPoolSpaceProblem
    if ($space) { throw $space }
    Write-TestVmStep "incus init images:$($Cell.IncusImage) $Name ($($Cell.Cpu) CPU, $($Cell.MemoryGiB) GiB, disk $($Cell.DiskGiB) GiB)"
    $null = Invoke-Incus @('init', "images:$($Cell.IncusImage)", $Name, '--vm', '-c', "limits.cpu=$($Cell.Cpu)",
        '-c', "limits.memory=$($Cell.MemoryGiB)GiB", '-c', 'security.secureboot=false', '-d', "root,size=$($Cell.DiskGiB)GiB")
}

function Start-TestVmInstance {
    param([Parameter(Mandatory)] [string] $Name, [string] $StateDirectory)
    if ((Get-TestVmInstanceState -Name $Name) -ne 'Running') { $null = Invoke-Incus @('start', $Name) }
}

function Stop-TestVmInstance {
    <# .SYNOPSIS A clean shutdown within 60 s, else forced. #>
    param([Parameter(Mandatory)] [string] $Name, [string] $StateDirectory)
    if ((Get-TestVmInstanceState -Name $Name) -ne 'Running') { return }
    if ((Invoke-Incus @('stop', $Name, '--timeout', '60') -AllowFailure -Quiet) -ne 0) {
        Write-TestVmStep "$Name did not stop within 60 s, forcing it"
        $null = Invoke-Incus @('stop', $Name, '--force')
    }
}

function Wait-TestVmReady {
    <# .SYNOPSIS Waits for the agent (up to 5 min) and for cloud-init. #>
    param([Parameter(Mandatory)] [string] $Name, [string] $StateDirectory, [int] $TimeoutSeconds = 300)
    $deadline = [DateTime]::UtcNow.AddSeconds($TimeoutSeconds)
    while ((Invoke-Incus @('exec', $Name, '--', 'true') -AllowFailure -Quiet) -ne 0) {
        if ([DateTime]::UtcNow -gt $deadline) { throw "The Incus agent of $Name did not answer within $TimeoutSeconds s." }
        Start-Sleep -Seconds 3
    }
    $null = Invoke-Incus @('exec', $Name, '--', 'cloud-init', 'status', '--wait') -AllowFailure -Quiet
}

function Get-TestVmUserIds {
    param([Parameter(Mandatory)] [string] $Name, [Parameter(Mandatory)] [string] $User)
    $uid = Get-IncusOutput @('exec', $Name, '--', 'id', '-u', $User)
    $gid = Get-IncusOutput @('exec', $Name, '--', 'id', '-g', $User)
    if (-not $uid -or -not $gid) { throw "No user $User in $Name." }
    [pscustomobject]@{ Uid = $uid; Gid = $gid }
}

function Invoke-TestVmCommand {
    <#
    .SYNOPSIS
        Runs a command in the VM as root or as a user, in its own systemd unit (systemd-run --wait --pipe), so an OOM in
        the tests does not take the agent down. Output to the host (and -LogPath); returns the exit code.
    #>
    param(
        [Parameter(Mandatory)] [string] $Name,
        [Parameter(Mandatory)] [string] $User,
        [Parameter(Mandatory)] [string[]] $Arguments,
        [string] $StateDirectory,
        [string] $LogPath
    )
    $run = @('exec', $Name, '--', 'systemd-run', '--wait', '--pipe', '--collect', '--quiet')
    if ($User -ne 'root') {
        $ids = Get-TestVmUserIds -Name $Name -User $User
        $run += @("--uid=$($ids.Uid)", "--gid=$($ids.Gid)", "--working-directory=/home/$User")
    }
    $run += '--'
    $run += $Arguments
    Invoke-Incus $run -AllowFailure -LogPath $LogPath
}

function Copy-TestVmFile {
    <# .SYNOPSIS A host file into the VM with mode and owner (without them it belongs to root, readable by root only). #>
    param(
        [Parameter(Mandatory)] [string] $Name,
        [Parameter(Mandatory)] [string] $Path,
        [Parameter(Mandatory)] [string] $Destination,
        [string] $Mode = '0644',
        [string] $Owner = 'root',
        [string] $StateDirectory
    )
    $ids = if ($Owner -eq 'root') { [pscustomobject]@{ Uid = '0'; Gid = '0' } } else { Get-TestVmUserIds -Name $Name -User $Owner }
    $null = Invoke-Incus @('file', 'push', '--create-dirs', '--mode', $Mode, '--uid', $ids.Uid, '--gid', $ids.Gid, $Path, "$Name$Destination") -Quiet
}

function Receive-TestVmFile {
    <# .SYNOPSIS A file of the VM to the host. #>
    param([Parameter(Mandatory)] [string] $Name, [Parameter(Mandatory)] [string] $Path, [Parameter(Mandatory)] [string] $Destination, [string] $StateDirectory)
    $null = Invoke-Incus @('file', 'pull', "$Name$Path", $Destination) -Quiet
}

function Checkpoint-TestVmInstance {
    <# .SYNOPSIS A snapshot (replaces one of the same name). #>
    param([Parameter(Mandatory)] [string] $Name, [Parameter(Mandatory)] [string] $Snapshot, [string] $StateDirectory)
    $null = Invoke-Incus @('snapshot', 'delete', $Name, $Snapshot) -AllowFailure -Quiet
    $null = Invoke-Incus @('snapshot', 'create', $Name, $Snapshot)
}

function Restore-TestVmInstance {
    param([Parameter(Mandatory)] [string] $Name, [Parameter(Mandatory)] [string] $Snapshot, [string] $StateDirectory)
    $null = Invoke-Incus @('snapshot', 'restore', $Name, $Snapshot)
}

function Show-TestVmConsole {
    <# .SYNOPSIS The window of the VM (SPICE through remote-viewer). #>
    param([Parameter(Mandatory)] [string] $Name, [string] $StateDirectory)
    Start-TestVmInstance -Name $Name
    $null = Invoke-Incus @('console', $Name, '--type=vga')
}

function Remove-TestVmInstance {
    param([Parameter(Mandatory)] [string] $Name, [string] $StateDirectory)
    if (Get-TestVmInstanceState -Name $Name) { $null = Invoke-Incus @('delete', $Name, '--force') }
    # The seed of a Windows guest whose setup did not finish (it carries the filled autounattend.xml).
    $pool = Get-IncusPool
    if ($pool -and $null -ne (Get-IncusOutput @('storage', 'volume', 'show', $pool, "custom/$Name-seed"))) {
        $null = Invoke-Incus @('storage', 'volume', 'delete', $pool, "custom/$Name-seed") -Quiet
    }
}

# ---------------------------------------------------------------------------------------------------------------------
# Windows guests (T-284; docs/test-vms.md, "Host Windows 11")
# ---------------------------------------------------------------------------------------------------------------------

function Get-IncusPool {
    if ($env:LAYERPEEK_TEST_VMS_POOL) { return $env:LAYERPEEK_TEST_VMS_POOL }
    Get-IncusOutput @('profile', 'device', 'get', 'default', 'root', 'pool')
}

function Test-TestVmWindowsPrerequisites {
    <# .SYNOPSIS What a Windows guest needs on top of Incus (repack of the ISO, seed, SSH); empty when ready. #>
    $problems = [System.Collections.Generic.List[string]]::new()
    $tools = [ordered]@{
        '7z' = '7z (p7zip) is missing: extracts the Windows ISO (package p7zip or 7zip).'
        'mkisofs' = 'mkisofs (cdrtools) is missing: writes the install ISO with -UDF and -eltorito-platform efi (package cdrtools; genisoimage lacks -eltorito-platform).'
        'ssh' = 'ssh (OpenSSH client) is missing.'
        'scp' = 'scp (OpenSSH client) is missing.'
        'ssh-keygen' = 'ssh-keygen (OpenSSH client) is missing.'
    }
    foreach ($tool in $tools.Keys) {
        if (-not (Get-Command $tool -CommandType Application -ErrorAction SilentlyContinue)) { $problems.Add($tools[$tool]) }
    }
    $problems
}

function Get-TestVmFileHashPrefix {
    param([Parameter(Mandatory)] [string] $Path)
    (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.Substring(0, 12).ToLowerInvariant()
}

function Import-IncusIsoVolume {
    param([Parameter(Mandatory)] [string] $Pool, [Parameter(Mandatory)] [string] $Path, [Parameter(Mandatory)] [string] $Volume)
    Write-TestVmStep "import $(Split-Path -Leaf $Path) as $Volume"
    $null = Invoke-Incus @('storage', 'volume', 'import', $Pool, $Path, $Volume, '--type=iso') -Quiet
}

function New-TestVmWindowsInstance {
    <#
    .SYNOPSIS
        A Windows 11 VM for an unattended setup: the install ISO repacked without root (7z + mkisofs, UDF for install.wim
        > 4 GiB, efisys_noprompt.bin so Setup starts without "Press any key") and kept per source ISO as an ISO volume,
        the virtio-win ISO, the seed ISO (from -SeedDirectory; deleted by Remove-TestVmWindowsMedia), UEFI with Secure
        Boot, vTPM, an NVMe disk with a higher boot priority than the ISO (after the first Setup reboot Windows boots, not
        Setup again), every ISO over USB (Windows PE has no virtio-scsi driver: "A media driver your computer needs is
        missing"). Not started.
    #>
    param(
        [Parameter(Mandatory)] [string] $Name,
        [Parameter(Mandatory)] [pscustomobject] $Cell,
        [Parameter(Mandatory)] [string] $StateDirectory,
        [Parameter(Mandatory)] [string] $Iso,
        [Parameter(Mandatory)] [string] $VirtioIso,
        [Parameter(Mandatory)] [string] $SeedDirectory
    )
    $problems = @(Test-TestVmWindowsPrerequisites)
    if ($problems) { throw ($problems -join ' ') }
    $pool = Get-IncusPool
    if (-not $pool) { throw 'No storage pool of the default profile (incus profile device get default root pool).' }
    $space = Get-IncusPoolSpaceProblem -RequiredGiB ($Cell.DiskGiB + 15)
    if ($space) { throw $space }
    $installVolume = "layerpeek-win-$(Get-TestVmFileHashPrefix -Path $Iso)"
    if ($null -eq (Get-IncusOutput @('storage', 'volume', 'show', $pool, "custom/$installVolume"))) {
        $work = Join-Path $StateDirectory "repack-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
        try {
            Write-TestVmStep "repack $(Split-Path -Leaf $Iso) for an unattended setup (a few minutes)"
            $null = New-Item -ItemType Directory -Path (Join-Path $work 'src') -Force
            $code = Invoke-TestVmNative -FilePath '7z' -ArgumentList @('x', '-y', "-o$(Join-Path $work 'src')", $Iso) -Quiet
            if ($code -ne 0) { throw "7z failed with exit code $code." }
            $image = Join-Path $work 'install.iso'
            $code = Invoke-TestVmNative -FilePath 'mkisofs' -Quiet -ArgumentList @('-quiet', '-iso-level', '3', '-UDF', '-J', '-joliet-long', '-D', '-N',
                '-relaxed-filenames', '-V', 'LP_WIN11', '-b', 'boot/etfsboot.com', '-no-emul-boot', '-boot-load-size', '8', '-hide', 'boot.catalog',
                '-eltorito-alt-boot', '-eltorito-platform', 'efi', '-b', 'efi/microsoft/boot/efisys_noprompt.bin', '-no-emul-boot', '-o', $image, (Join-Path $work 'src'))
            if ($code -ne 0) { throw "mkisofs failed with exit code $code." }
            Import-IncusIsoVolume -Pool $pool -Path $image -Volume $installVolume
        }
        finally { Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue }
    }
    $virtioVolume = "layerpeek-virtio-$(Get-TestVmFileHashPrefix -Path $VirtioIso)"
    if ($null -eq (Get-IncusOutput @('storage', 'volume', 'show', $pool, "custom/$virtioVolume"))) {
        Import-IncusIsoVolume -Pool $pool -Path $VirtioIso -Volume $virtioVolume
    }
    $seedIso = Join-Path $StateDirectory 'seed.iso'
    try {
        $code = Invoke-TestVmNative -FilePath 'mkisofs' -ArgumentList @('-quiet', '-J', '-r', '-V', 'LPSEED', '-o', $seedIso, $SeedDirectory) -Quiet
        if ($code -ne 0) { throw "mkisofs of the seed failed with exit code $code." }
        if ($null -ne (Get-IncusOutput @('storage', 'volume', 'show', $pool, "custom/$Name-seed"))) {
            $null = Invoke-Incus @('storage', 'volume', 'delete', $pool, "custom/$Name-seed") -Quiet
        }
        Import-IncusIsoVolume -Pool $pool -Path $seedIso -Volume "$Name-seed"
    }
    finally { Remove-Item -LiteralPath $seedIso -Force -ErrorAction SilentlyContinue }
    Write-TestVmStep "incus init --empty $Name ($($Cell.Cpu) CPU, $($Cell.MemoryGiB) GiB, NVMe $($Cell.DiskGiB) GiB, vTPM, Secure Boot)"
    $null = Invoke-Incus @('init', '--empty', '--vm', $Name, '-c', "limits.cpu=$($Cell.Cpu)", '-c', "limits.memory=$($Cell.MemoryGiB)GiB", '-c', 'image.os=Windows')
    $null = Invoke-Incus @('config', 'device', 'override', $Name, 'root', "size=$($Cell.DiskGiB)GiB", 'io.bus=nvme', 'boot.priority=20')
    $null = Invoke-Incus @('config', 'device', 'add', $Name, 'vtpm', 'tpm', 'path=/dev/tpm0')
    $null = Invoke-Incus @('config', 'device', 'add', $Name, 'install', 'disk', "pool=$pool", "source=$installVolume", 'boot.priority=10', 'io.bus=usb')
    $null = Invoke-Incus @('config', 'device', 'add', $Name, 'virtio', 'disk', "pool=$pool", "source=$virtioVolume", 'io.bus=usb')
    $null = Invoke-Incus @('config', 'device', 'add', $Name, 'seed', 'disk', "pool=$pool", "source=$Name-seed", 'io.bus=usb')
}

function Remove-TestVmWindowsMedia {
    <# .SYNOPSIS After the setup: VM stopped, install ISO and seed detached, the seed volume (filled autounattend.xml) deleted. #>
    param([Parameter(Mandatory)] [string] $Name, [string] $StateDirectory)
    Stop-TestVmInstance -Name $Name
    foreach ($device in 'install', 'seed') { $null = Invoke-Incus @('config', 'device', 'remove', $Name, $device) -AllowFailure -Quiet }
    $pool = Get-IncusPool
    $null = Invoke-Incus @('storage', 'volume', 'delete', $pool, "custom/$Name-seed") -AllowFailure -Quiet
}

function Get-TestVmAddress {
    <# .SYNOPSIS The IPv4 address of the VM from the DHCP leases of its network (the Windows guest has no Incus agent). #>
    param([Parameter(Mandatory)] [string] $Name, [string] $StateDirectory)
    $network = Get-IncusOutput @('config', 'device', 'get', $Name, 'eth0', 'network')
    if (-not $network) { $network = Get-IncusOutput @('profile', 'device', 'get', 'default', 'eth0', 'network') }
    $mac = Get-IncusOutput @('config', 'get', $Name, 'volatile.eth0.hwaddr')
    if (-not $network -or -not $mac) { return $null }
    $leases = Get-IncusOutput @('network', 'list-leases', $network, '--format', 'csv')
    foreach ($line in @($leases -split "`n")) {
        $fields = $line.Split(',')
        if ($fields.Count -ge 3 -and $fields[1].Trim() -ieq $mac.Trim() -and $fields[2] -match '^\d+\.\d+\.\d+\.\d+$') { return $fields[2] }
    }
    $null
}

Export-ModuleMember -Function Test-TestVmProviderPrerequisites, Get-TestVmInstanceState, New-TestVmInstance,
    Start-TestVmInstance, Stop-TestVmInstance, Wait-TestVmReady, Invoke-TestVmCommand, Copy-TestVmFile,
    Receive-TestVmFile, Checkpoint-TestVmInstance, Restore-TestVmInstance, Show-TestVmConsole, Remove-TestVmInstance,
    Test-TestVmWindowsPrerequisites, New-TestVmWindowsInstance, Remove-TestVmWindowsMedia, Get-TestVmAddress
