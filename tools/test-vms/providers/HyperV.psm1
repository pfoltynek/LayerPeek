<#
.SYNOPSIS
    Provider of the test VMs for Windows hosts: Hyper-V (T-278, docs/test-vms.md, interface "Rozhraní poskytovatele").
.DESCRIPTION
    The cloud image of the row (matrix.json cloudImage.x64, checksum checked) is converted to a dynamic VHDX by qemu-img
    (QEMU for Windows, GPL-2.0, a host tool only) and grown to the disk size; cloud-init gets a NoCloud seed as a small
    FAT32 VHDX labelled CIDATA (no oscdimg needed) with an admin user 'layerpeek' that has a passwordless sudo and the SSH
    key of this VM (generated into the state folder, never into the repository). Commands and files go over ssh / scp
    (OpenSSH client of Windows) as that user; commands of the test user run through sudo systemd-run like in Incus. The
    address comes from Get-VMNetworkAdapter (needs the Hyper-V KVP daemon in the guest, which the seed installs) or, until
    then, from the neighbour cache of the host by the MAC address. Generation 2 with Secure Boot (template
    MicrosoftUEFICertificateAuthority) except for Arch (no signed boot loader); the 'Default Switch' (NAT). Needs an
    elevated PowerShell (Mount-VHD) or the group "Hyper-V Administrators" plus administrator rights for the seed.
    Untried on a real Hyper-V host when written (2026-11-30); T-278 tries it.
    Programs: qemu-img from PATH or $env:LAYERPEEK_QEMU_IMG; ssh, scp, ssh-keygen of Windows.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot '..' 'TestVms.psm1') -Scope Local -Function Invoke-TestVmNative, Write-TestVmStep, ConvertTo-TestVmShellArgument, Get-TestVmStateRoot

$script:AdminUser = 'layerpeek'
$script:Switch = if ($env:LAYERPEEK_HYPERV_SWITCH) { $env:LAYERPEEK_HYPERV_SWITCH } else { 'Default Switch' }

function Get-QemuImg {
    if ($env:LAYERPEEK_QEMU_IMG) { return $env:LAYERPEEK_QEMU_IMG }
    $command = Get-Command qemu-img -ErrorAction SilentlyContinue
    if ($command) { return $command.Source }
    foreach ($candidate in "$env:ProgramFiles\qemu\qemu-img.exe", "${env:ProgramFiles(x86)}\qemu\qemu-img.exe") {
        if ($candidate -and (Test-Path -LiteralPath $candidate)) { return $candidate }
    }
    $null
}

function Test-TestVmProviderPrerequisites {
    <# .SYNOPSIS The problems that keep this host from running the VMs, each with what to do; empty when ready. #>
    $problems = [System.Collections.Generic.List[string]]::new()
    if (-not $IsWindows) { $problems.Add('Hyper-V runs on Windows only.'); return $problems }
    if (-not (Get-Command Get-VM -ErrorAction SilentlyContinue)) {
        $problems.Add('Hyper-V is not enabled: Windows 10/11 Pro, Enterprise or Education; as administrator "Enable-WindowsOptionalFeature -Online -FeatureName Microsoft-Hyper-V -All", then restart.')
        return $problems
    }
    $principal = [Security.Principal.WindowsPrincipal] [Security.Principal.WindowsIdentity]::GetCurrent()
    if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        $problems.Add('Run test-vms.ps1 in an elevated PowerShell 7 (Run as administrator): creating the cloud-init seed mounts a VHDX (Mount-VHD).')
    }
    if (-not (Get-VMSwitch -Name $script:Switch -ErrorAction SilentlyContinue)) {
        $problems.Add("No virtual switch '$script:Switch' (Hyper-V creates 'Default Switch' itself; or set LAYERPEEK_HYPERV_SWITCH).")
    }
    if (-not (Get-QemuImg)) {
        $problems.Add('qemu-img is missing: install QEMU for Windows (https://qemu.weilnetz.de/w64/, or "winget install SoftwareFreedomConservancy.QEMU") or set LAYERPEEK_QEMU_IMG.')
    }
    foreach ($tool in 'ssh', 'scp', 'ssh-keygen') {
        if (-not (Get-Command $tool -ErrorAction SilentlyContinue)) {
            $problems.Add("$tool is missing: add the Windows capability OpenSSH.Client (Settings > System > Optional features).")
        }
    }
    $problems
}

function Get-TestVmInstanceState {
    param([Parameter(Mandatory)] [string] $Name, [string] $StateDirectory)
    $vm = Get-VM -Name $Name -ErrorAction SilentlyContinue
    if ($vm) { "$($vm.State)" } else { $null }
}

# ---------------------------------------------------------------------------------------------------------------------
# Image and seed
# ---------------------------------------------------------------------------------------------------------------------

function Get-TestVmCloudImage {
    <#
    .SYNOPSIS
        The cloud image of the row in the image cache (downloaded once, the checksum checked against the checksum file
        of the distribution) as a VHDX; returns the path of the cached VHDX.
    #>
    param([Parameter(Mandatory)] $Image)
    $cache = Join-Path (Get-TestVmStateRoot) 'images'
    $null = New-Item -ItemType Directory -Path $cache -Force
    $fileName = [System.IO.Path]::GetFileName(([uri] $Image.url).AbsolutePath)
    $file = Join-Path $cache $fileName
    $vhdx = "$file.vhdx"
    if (Test-Path -LiteralPath $vhdx) { return $vhdx }
    if (-not (Test-Path -LiteralPath $file)) {
        Write-TestVmStep "download $($Image.url)"
        $partial = "$file.partial"
        Invoke-WebRequest -Uri $Image.url -OutFile $partial -UseBasicParsing
        Move-Item -LiteralPath $partial -Destination $file -Force
    }
    $sums = (Invoke-WebRequest -Uri $Image.checksums -UseBasicParsing).Content
    if ($sums -is [byte[]]) { $sums = [System.Text.Encoding]::UTF8.GetString($sums) }
    $expected = Get-TestVmChecksum -Text $sums -FileName $fileName
    if (-not $expected) { throw "No checksum of $fileName in $($Image.checksums)." }
    $actual = (Get-FileHash -LiteralPath $file -Algorithm $Image.checksumType.ToUpperInvariant()).Hash
    if ($actual -ne $expected) {
        Remove-Item -LiteralPath $file -Force
        throw "Checksum of $fileName does not match $($Image.checksums) (the download was removed; try again)."
    }
    Write-TestVmStep "qemu-img convert $fileName -> VHDX"
    $code = Invoke-TestVmNative -FilePath (Get-QemuImg) -ArgumentList @('convert', '-O', 'vhdx', '-o', 'subformat=dynamic', $file, "$vhdx.partial")
    if ($code -ne 0) { throw "qemu-img convert failed with exit code $code." }
    Move-Item -LiteralPath "$vhdx.partial" -Destination $vhdx -Force
    $vhdx
}

function Get-TestVmChecksum {
    <#
    .SYNOPSIS
        The checksum of a file in a checksum file: lines "<hash> *<file>" or "<hash>  <file>" (Ubuntu, Debian, Arch) or
        BSD style "SHA256 (<file>) = <hash>".
    #>
    param([Parameter(Mandatory)] [string] $Text, [Parameter(Mandatory)] [string] $FileName)
    foreach ($line in $Text -split "`r?`n") {
        if ($line -match '^\s*([0-9a-fA-F]{64,128})\s+\*?(\S+)\s*$' -and [System.IO.Path]::GetFileName($Matches[2]) -eq $FileName) { return $Matches[1].ToUpperInvariant() }
        if ($line -match '^\s*SHA\d+\s+\((.+)\)\s*=\s*([0-9a-fA-F]{64,128})\s*$' -and $Matches[1] -eq $FileName) { return $Matches[2].ToUpperInvariant() }
    }
    $null
}

function Get-TestVmKvpPackage {
    <# .SYNOPSIS The package of the Hyper-V KVP daemon (guest address for Get-VMNetworkAdapter) per distribution family. #>
    param([Parameter(Mandatory)] [string] $Family)
    switch ($Family) { 'ubuntu' { 'linux-cloud-tools-virtual' } 'debian' { 'hyperv-daemons' } 'arch' { 'hyperv' } default { $null } }
}

function New-TestVmCloudInitData {
    <# .SYNOPSIS user-data and meta-data of the NoCloud seed (the admin user with the public key and sudo, the KVP daemon). #>
    param([Parameter(Mandatory)] [string] $Name, [Parameter(Mandatory)] [string] $PublicKey, [string] $Family)
    $package = Get-TestVmKvpPackage -Family $Family
    $userData = @(
        '#cloud-config'
        "hostname: $Name"
        'users:'
        '  - default'
        "  - name: $script:AdminUser"
        '    sudo: "ALL=(ALL) NOPASSWD:ALL"'
        '    shell: /bin/bash'
        '    lock_passwd: true'
        '    ssh_authorized_keys:'
        "      - $($PublicKey.Trim())"
        'ssh_pwauth: false'
    )
    if ($package) {
        # The unit name differs per distribution (Ubuntu hv-kvp-daemon, Debian hyperv-daemons.hv-kvp-daemon, Arch hv_kvp_daemon).
        $userData += @('packages:', "  - $package", 'runcmd:',
            '  - [ sh, -c, "for u in hv-kvp-daemon hyperv-daemons.hv-kvp-daemon hv_kvp_daemon; do systemctl enable --now $u.service 2>/dev/null; done; true" ]')
    }
    [pscustomobject]@{
        UserData = ($userData -join "`n") + "`n"
        MetaData = "instance-id: $Name-$([guid]::NewGuid().ToString('N').Substring(0, 8))`nlocal-hostname: $Name`n"
    }
}

function New-TestVmSeedDisk {
    <# .SYNOPSIS The NoCloud seed: a 64 MB VHDX with one FAT32 volume labelled CIDATA holding user-data and meta-data. #>
    param([Parameter(Mandatory)] [string] $Path, [Parameter(Mandatory)] [pscustomobject] $Data)
    if (Test-Path -LiteralPath $Path) { Remove-Item -LiteralPath $Path -Force }
    $null = New-VHD -Path $Path -SizeBytes 64MB -Dynamic
    $disk = Mount-VHD -Path $Path -Passthru | Get-Disk
    try {
        $null = Initialize-Disk -Number $disk.Number -PartitionStyle MBR
        $partition = New-Partition -DiskNumber $disk.Number -UseMaximumSize -AssignDriveLetter
        $null = Format-Volume -Partition $partition -FileSystem FAT32 -NewFileSystemLabel CIDATA -Confirm:$false
        $root = "$($partition.DriveLetter):\"
        [System.IO.File]::WriteAllText((Join-Path $root 'user-data'), $Data.UserData, [System.Text.UTF8Encoding]::new($false))
        [System.IO.File]::WriteAllText((Join-Path $root 'meta-data'), $Data.MetaData, [System.Text.UTF8Encoding]::new($false))
    }
    finally { Dismount-VHD -Path $Path }
}

function New-TestVmInstance {
    <# .SYNOPSIS A generation 2 VM from the cloud image of the row with the cloud-init seed, the SSH key in the state folder. #>
    param([Parameter(Mandatory)] [string] $Name, [Parameter(Mandatory)] [pscustomobject] $Cell, [Parameter(Mandatory)] [string] $StateDirectory)
    $image = $Cell.CloudImage.x64
    if (-not $image) { throw "Row $($Cell.Row) has no x64 cloud image in matrix.json." }
    $key = Join-Path $StateDirectory 'id_ed25519'
    if (-not (Test-Path -LiteralPath $key)) {
        $code = Invoke-TestVmNative -FilePath ssh-keygen -ArgumentList @('-q', '-t', 'ed25519', '-N', '', '-C', "layerpeek-test-vm-$Name", '-f', $key) -Quiet
        if ($code -ne 0 -or -not (Test-Path -LiteralPath $key)) { throw "ssh-keygen failed with exit code $code." }
    }
    Remove-Item -LiteralPath (Join-Path $StateDirectory 'known_hosts') -Force -ErrorAction SilentlyContinue
    $source = Get-TestVmCloudImage -Image $image
    $disk = Join-Path $StateDirectory "$Name.vhdx"
    Copy-Item -LiteralPath $source -Destination $disk -Force
    Resize-VHD -Path $disk -SizeBytes ([int64] $Cell.DiskGiB * 1GB)
    $seed = Join-Path $StateDirectory 'seed.vhdx'
    New-TestVmSeedDisk -Path $seed -Data (New-TestVmCloudInitData -Name $Name -PublicKey (Get-Content -Raw -LiteralPath "$key.pub") -Family $Cell.Family)
    Write-TestVmStep "New-VM $Name (generation 2, $($Cell.Cpu) CPU, $($Cell.MemoryGiB) GiB, disk $($Cell.DiskGiB) GiB, '$script:Switch')"
    $null = New-VM -Name $Name -Generation 2 -MemoryStartupBytes ([int64] $Cell.MemoryGiB * 1GB) -VHDPath $disk -SwitchName $script:Switch -Path $StateDirectory
    Set-VMProcessor -VMName $Name -Count $Cell.Cpu
    Set-VMMemory -VMName $Name -DynamicMemoryEnabled $false
    Set-VM -Name $Name -CheckpointType Standard -AutomaticCheckpointsEnabled $false
    if ($Cell.Family -eq 'arch') {
        Set-VMFirmware -VMName $Name -EnableSecureBoot Off
    }
    else {
        Set-VMFirmware -VMName $Name -EnableSecureBoot On -SecureBootTemplate MicrosoftUEFICertificateAuthority
    }
    $null = Add-VMHardDiskDrive -VMName $Name -Path $seed
    Set-VMFirmware -VMName $Name -FirstBootDevice (Get-VMHardDiskDrive -VMName $Name | Where-Object Path -eq $disk)
}

# ---------------------------------------------------------------------------------------------------------------------
# Running
# ---------------------------------------------------------------------------------------------------------------------

function Start-TestVmInstance {
    param([Parameter(Mandatory)] [string] $Name, [string] $StateDirectory)
    if ((Get-TestVmInstanceState -Name $Name) -ne 'Running') { Start-VM -Name $Name }
}

function Stop-TestVmInstance {
    <# .SYNOPSIS Shuts the guest down (integration services), within 2 minutes, else turns it off. #>
    param([Parameter(Mandatory)] [string] $Name, [string] $StateDirectory)
    if ((Get-TestVmInstanceState -Name $Name) -ne 'Running') { return }
    $job = Start-Job { param($n) Stop-VM -Name $n -Force } -ArgumentList $Name
    if (-not (Wait-Job $job -Timeout 120)) {
        Write-TestVmStep "$Name did not shut down within 2 minutes, turning it off"
        Stop-VM -Name $Name -TurnOff -Force
    }
    Remove-Job $job -Force
}

function Get-TestVmAddress {
    <# .SYNOPSIS The IPv4 address of the VM: from the KVP integration service, else from the neighbour cache by MAC. #>
    param([Parameter(Mandatory)] [string] $Name)
    $adapter = Get-VMNetworkAdapter -VMName $Name | Select-Object -First 1
    $address = @($adapter.IPAddresses | Where-Object { $_ -match '^\d+\.\d+\.\d+\.\d+$' -and $_ -notlike '169.254.*' }) | Select-Object -First 1
    if ($address) { return $address }
    if ($adapter.MacAddress -and $adapter.MacAddress -ne '000000000000') {
        $mac = ($adapter.MacAddress -replace '(..)(?!$)', '$1-').ToUpperInvariant()
        $neighbour = Get-NetNeighbor -LinkLayerAddress $mac -AddressFamily IPv4 -ErrorAction SilentlyContinue |
            Where-Object { $_.State -ne 'Unreachable' } | Select-Object -First 1
        if ($neighbour) { return $neighbour.IPAddress }
    }
    $null
}

function Get-TestVmSshArguments {
    param([Parameter(Mandatory)] [string] $StateDirectory)
    @('-i', (Join-Path $StateDirectory 'id_ed25519'), '-o', 'StrictHostKeyChecking=accept-new',
        '-o', "UserKnownHostsFile=$(Join-Path $StateDirectory 'known_hosts')", '-o', 'BatchMode=yes',
        '-o', 'ConnectTimeout=10', '-o', 'ServerAliveInterval=60', '-o', 'LogLevel=ERROR')
}

function Get-TestVmTarget {
    param([Parameter(Mandatory)] [string] $Name)
    $address = Get-TestVmAddress -Name $Name
    if (-not $address) { throw "$Name has no IPv4 address yet (Get-VMNetworkAdapter, Get-NetNeighbor)." }
    "$script:AdminUser@$address"
}

function Invoke-TestVmSsh {
    <# .SYNOPSIS One command line over ssh as the admin user; returns the exit code. #>
    param([Parameter(Mandatory)] [string] $Name, [Parameter(Mandatory)] [string] $StateDirectory, [Parameter(Mandatory)] [string] $CommandLine, [string] $LogPath, [switch] $Quiet)
    $arguments = (Get-TestVmSshArguments -StateDirectory $StateDirectory) + @((Get-TestVmTarget -Name $Name), $CommandLine)
    $parameters = @{ FilePath = 'ssh'; ArgumentList = $arguments; Quiet = $Quiet }
    if ($LogPath) { $parameters.LogPath = $LogPath }
    Invoke-TestVmNative @parameters
}

function Wait-TestVmReady {
    <# .SYNOPSIS Waits for an address and SSH (up to 10 min) and for cloud-init. #>
    param([Parameter(Mandatory)] [string] $Name, [Parameter(Mandatory)] [string] $StateDirectory, [int] $TimeoutSeconds = 600)
    $deadline = [DateTime]::UtcNow.AddSeconds($TimeoutSeconds)
    while ($true) {
        if ((Get-TestVmAddress -Name $Name) -and (Invoke-TestVmSsh -Name $Name -StateDirectory $StateDirectory -CommandLine 'true' -Quiet) -eq 0) { break }
        if ([DateTime]::UtcNow -gt $deadline) { throw "$Name did not answer over SSH within $TimeoutSeconds s (window: test-vms.ps1 console)." }
        Start-Sleep -Seconds 5
    }
    $null = Invoke-TestVmSsh -Name $Name -StateDirectory $StateDirectory -CommandLine 'cloud-init status --wait' -Quiet
}

function ConvertTo-TestVmCommandLine {
    <# .SYNOPSIS The arguments as one shell command line (each quoted). #>
    param([Parameter(Mandatory)] [string[]] $Arguments)
    ($Arguments | ForEach-Object { ConvertTo-TestVmShellArgument -Argument $_ }) -join ' '
}

function Invoke-TestVmCommand {
    <#
    .SYNOPSIS
        Runs a command in the VM as root or as a user (sudo systemd-run --wait --pipe, its own unit like in Incus). Output
        to the host (and -LogPath); returns the exit code.
    #>
    param(
        [Parameter(Mandatory)] [string] $Name,
        [Parameter(Mandatory)] [string] $User,
        [Parameter(Mandatory)] [string[]] $Arguments,
        [Parameter(Mandatory)] [string] $StateDirectory,
        [string] $LogPath
    )
    $run = @('sudo', '-n', 'systemd-run', '--wait', '--pipe', '--collect', '--quiet')
    $prefix = ConvertTo-TestVmCommandLine -Arguments $run
    if ($User -ne 'root') {
        $user_ = ConvertTo-TestVmShellArgument -Argument $User
        $prefix += " --uid=`$(id -u $user_) --gid=`$(id -g $user_) --working-directory=/home/$user_"
    }
    $commandLine = "$prefix -- $(ConvertTo-TestVmCommandLine -Arguments $Arguments)"
    Invoke-TestVmSsh -Name $Name -StateDirectory $StateDirectory -CommandLine $commandLine -LogPath $LogPath
}

function Copy-TestVmFile {
    <# .SYNOPSIS A host file into the VM with mode and owner: scp to /tmp as the admin user, then sudo install. #>
    param(
        [Parameter(Mandatory)] [string] $Name,
        [Parameter(Mandatory)] [string] $Path,
        [Parameter(Mandatory)] [string] $Destination,
        [string] $Mode = '0644',
        [string] $Owner = 'root',
        [Parameter(Mandatory)] [string] $StateDirectory
    )
    $temporary = "/tmp/layerpeek-$([guid]::NewGuid().ToString('N'))"
    $arguments = (Get-TestVmSshArguments -StateDirectory $StateDirectory) + @('-q', $Path, "$(Get-TestVmTarget -Name $Name):$temporary")
    $code = Invoke-TestVmNative -FilePath scp -ArgumentList $arguments
    if ($code -ne 0) { throw "scp of $(Split-Path -Leaf $Path) to $Name failed with exit code $code." }
    $owner_ = ConvertTo-TestVmShellArgument -Argument $Owner
    $install = "sudo -n install -D -m $(ConvertTo-TestVmShellArgument -Argument $Mode) -o $owner_ -g `$(id -g $owner_) $temporary $(ConvertTo-TestVmShellArgument -Argument $Destination); code=`$?; rm -f $temporary; exit `$code"
    $code = Invoke-TestVmSsh -Name $Name -StateDirectory $StateDirectory -CommandLine $install
    if ($code -ne 0) { throw "Installing $Destination in $Name failed with exit code $code." }
}

function Receive-TestVmFile {
    <# .SYNOPSIS A file of the VM to the host (copied readable for the admin user first, then scp). #>
    param([Parameter(Mandatory)] [string] $Name, [Parameter(Mandatory)] [string] $Path, [Parameter(Mandatory)] [string] $Destination, [Parameter(Mandatory)] [string] $StateDirectory)
    $temporary = "/tmp/layerpeek-$([guid]::NewGuid().ToString('N'))"
    $code = Invoke-TestVmSsh -Name $Name -StateDirectory $StateDirectory -CommandLine "sudo -n install -m 0600 -o $script:AdminUser $(ConvertTo-TestVmShellArgument -Argument $Path) $temporary"
    if ($code -ne 0) { throw "No $Path in $Name." }
    try {
        $arguments = (Get-TestVmSshArguments -StateDirectory $StateDirectory) + @('-q', "$(Get-TestVmTarget -Name $Name):$temporary", $Destination)
        $code = Invoke-TestVmNative -FilePath scp -ArgumentList $arguments
        if ($code -ne 0) { throw "scp of $Path from $Name failed with exit code $code." }
    }
    finally { $null = Invoke-TestVmSsh -Name $Name -StateDirectory $StateDirectory -CommandLine "rm -f $temporary" -Quiet }
}

function Checkpoint-TestVmInstance {
    <# .SYNOPSIS A standard checkpoint (keeps the running session), replacing one of the same name. #>
    param([Parameter(Mandatory)] [string] $Name, [Parameter(Mandatory)] [string] $Snapshot, [string] $StateDirectory)
    Get-VMSnapshot -VMName $Name -Name $Snapshot -ErrorAction SilentlyContinue | Remove-VMSnapshot
    Checkpoint-VM -Name $Name -SnapshotName $Snapshot
}

function Restore-TestVmInstance {
    param([Parameter(Mandatory)] [string] $Name, [Parameter(Mandatory)] [string] $Snapshot, [string] $StateDirectory)
    Restore-VMSnapshot -VMName $Name -Name $Snapshot -Confirm:$false
}

function Show-TestVmConsole {
    <# .SYNOPSIS The window of the VM (Virtual Machine Connection; the basic session, not Enhanced Session). #>
    param([Parameter(Mandatory)] [string] $Name, [string] $StateDirectory)
    Start-TestVmInstance -Name $Name
    Start-Process vmconnect.exe -ArgumentList 'localhost', $Name
}

function Remove-TestVmInstance {
    <# .SYNOPSIS Removes the VM, its checkpoints and disks (the state folder keeps the password and the key). #>
    param([Parameter(Mandatory)] [string] $Name, [Parameter(Mandatory)] [string] $StateDirectory)
    if (Get-VM -Name $Name -ErrorAction SilentlyContinue) {
        Stop-VM -Name $Name -TurnOff -Force -ErrorAction SilentlyContinue
        Get-VMSnapshot -VMName $Name -ErrorAction SilentlyContinue | Remove-VMSnapshot
        Remove-VM -Name $Name -Force
    }
    foreach ($file in "$Name.vhdx", 'seed.vhdx', 'known_hosts') {
        Remove-Item -LiteralPath (Join-Path $StateDirectory $file) -Force -ErrorAction SilentlyContinue
    }
    Remove-Item -LiteralPath (Join-Path $StateDirectory $Name) -Recurse -Force -ErrorAction SilentlyContinue
}

Export-ModuleMember -Function Test-TestVmProviderPrerequisites, Get-TestVmInstanceState, New-TestVmInstance,
    Start-TestVmInstance, Stop-TestVmInstance, Wait-TestVmReady, Invoke-TestVmCommand, Copy-TestVmFile,
    Receive-TestVmFile, Checkpoint-TestVmInstance, Restore-TestVmInstance, Show-TestVmConsole, Remove-TestVmInstance,
    Get-TestVmChecksum, New-TestVmCloudInitData, ConvertTo-TestVmCommandLine, Get-TestVmKvpPackage
