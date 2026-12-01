<#
.SYNOPSIS
    Provider of the test VMs for Linux hosts: Incus VMs (T-277, docs/test-vms.md, interface "Rozhraní poskytovatele").
.DESCRIPTION
    Images images:<distribution>/cloud with cloud-init and the Incus agent: commands and files through the agent
    (incus exec, incus file push/pull), no SSH and no network into the VM needed. Lessons of the T-272 trial: long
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
    $pool = Get-IncusOutput @('profile', 'device', 'get', 'default', 'root', 'pool')
    if (-not $pool) { return $null }
    $info = Get-IncusOutput @('storage', 'info', $pool, '--bytes')
    if ($info -notmatch 'space used:\s*"?(\d+)' ) { return $null }
    $used = [int64] $Matches[1]
    if ($info -notmatch 'total space:\s*"?(\d+)') { return $null }
    Get-TestVmFreeSpaceProblem -FreeBytes ([int64] $Matches[1] - $used) -Where "in the Incus storage pool $pool" -Hint 'or free space in the pool: incus storage info'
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
}

Export-ModuleMember -Function Test-TestVmProviderPrerequisites, Get-TestVmInstanceState, New-TestVmInstance,
    Start-TestVmInstance, Stop-TestVmInstance, Wait-TestVmReady, Invoke-TestVmCommand, Copy-TestVmFile,
    Receive-TestVmFile, Checkpoint-TestVmInstance, Restore-TestVmInstance, Show-TestVmConsole, Remove-TestVmInstance
