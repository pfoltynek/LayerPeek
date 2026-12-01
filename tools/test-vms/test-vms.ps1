<#
.SYNOPSIS
    Test VMs of the Linux matrix of T-270 (T-280, docs/test-vms.md): create, build and test, verify, window, snapshots.
.DESCRIPTION
    One VM per matrix row and desktop (layerpeek-<row>-<desktop>); its session (Wayland, X11) is switched in place. The
    provider is the hypervisor of this host: Incus on Linux (T-281), Hyper-V on Windows (T-282); -Provider overrides it.
    Commands:
      check           what this host still needs for the provider
      list            every cell of the matrix and the state of its VM
      create          a new VM of the cell: desktop, autologin into the session, prerequisites, .NET SDK, PowerShell and
                      Pester, browser; snapshot 'provisioned' (10-25 min)
      session         switches the autologin of an existing VM to -Session and restarts it
      build           the committed state of -Ref (default the current branch) as a git bundle into the VM: dotnet build
                      and dotnet test like CI (allocation-sensitive tests in their own processes); exit code of the tests
      verify          tools/linux-verify.ps1 -Unattended in the graphical session of the VM (after build); the report
                      comes back into the state folder
      copy-appimage   an AppImage of artifacts/release (or -Path) into ~/Applications in the VM
      console         the window of the VM
      snapshot        a snapshot (-Snapshot, default 'provisioned')
      restore         back to a snapshot (-Snapshot, default 'provisioned')
      stop / start    shuts the VM down / starts it
      delete          removes the VM (the state folder with its password stays)
    Windows guest W1 (matrix.json windowsGuests, T-284, Incus only): create -Row W1 -Iso <Windows 11 ISO> -VirtioIso
    <virtio-win ISO> (unattended setup, about an hour), build, verify (tools/windows-verify.ps1 -Unattended), console,
    snapshot, restore, stop, start, delete; build and verify run in the logged-on session (scheduled task), not over SSH.
    Secrets: the password of the VM user (and the SSH key under Hyper-V) live only in the state folder of the VM
    ($XDG_STATE_HOME/LayerPeek/test-vms/<vm> on Linux, %LOCALAPPDATA%\LayerPeek\test-vms\<vm> on Windows).
.EXAMPLE
    pwsh tools/test-vms/test-vms.ps1 list
    pwsh tools/test-vms/test-vms.ps1 create -Row M1 -Desktop kde
    pwsh tools/test-vms/test-vms.ps1 build -Row M1 -Desktop kde
    pwsh tools/test-vms/test-vms.ps1 session -Row M1 -Desktop kde -Session x11
    pwsh tools/test-vms/test-vms.ps1 create -Row M2 -Desktop gnome -WithChrome
    pwsh tools/test-vms/test-vms.ps1 create -Row W1 -Iso ~/Downloads/Win11_x64.iso -VirtioIso ~/Downloads/virtio-win.iso
#>
#Requires -Version 7.2
[CmdletBinding()]
param(
    [Parameter(Mandatory, Position = 0)]
    [ValidateSet('check', 'list', 'create', 'session', 'build', 'verify', 'copy-appimage', 'console', 'snapshot', 'restore', 'stop', 'start', 'delete')]
    [string] $Command,
    [string] $Row,
    [ValidateSet('gnome', 'kde')] [string] $Desktop,
    [ValidateSet('wayland', 'x11')] [string] $Session = 'wayland',
    [string] $Provider,
    [string] $Ref,
    [string] $Snapshot = 'provisioned',
    [string] $Path,
    [string[]] $Only,
    [switch] $WithChrome,
    [string] $Iso,
    [string] $VirtioIso,
    [string] $Language
)
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'TestVms.psm1') -Force

if (-not $Provider) { $Provider = Get-TestVmDefaultProvider }
$module = Import-TestVmProvider -Name $Provider
$matrix = Get-TestVmMatrix

function Assert-Ready {
    $problems = @(Invoke-TestVmProviderFunction -Provider $module -Function Test-TestVmProviderPrerequisites)
    if ($problems.Count) {
        $problems | ForEach-Object { Write-Host "  - $_" }
        throw "This host is not ready for the $Provider provider (test-vms.ps1 check)."
    }
}

if ($Command -eq 'check') {
    $problems = @(Invoke-TestVmProviderFunction -Provider $module -Function Test-TestVmProviderPrerequisites)
    if ($module.ExportedFunctions.ContainsKey('Test-TestVmWindowsPrerequisites')) {
        @(Invoke-TestVmProviderFunction -Provider $module -Function Test-TestVmWindowsPrerequisites) | ForEach-Object { Write-Host "  - (only for the Windows guest W1) $_" }
    }
    if ($problems.Count) { $problems | ForEach-Object { Write-Host "  - $_" }; exit 1 }
    Write-Host "Ready: provider $Provider, state in $(Get-TestVmStateRoot)."
    exit 0
}
if ($Command -eq 'list') {
    Get-TestVmList -Provider $module -Matrix $matrix | Format-Table -AutoSize | Out-Host
    exit 0
}

if (-not $Row) { throw "$Command needs -Row (M1..M5 with -Desktop gnome or kde, or W1)." }
$cell = Get-TestVmCell -Matrix $matrix -Row $Row -Desktop $Desktop -Session $Session
$state = Get-TestVmStateDirectory -Name $cell.Name
$exists = { [bool] (Invoke-TestVmProviderFunction -Provider $module -Function Get-TestVmInstanceState -Parameters @{ Name = $cell.Name }) }
if ($Command -ne 'create' -and -not (& $exists)) { throw "$($cell.Name) does not exist: test-vms.ps1 create -Row $Row$(if ($Desktop) { " -Desktop $Desktop" })" }

if ($cell.IsWindows) {
    switch ($Command) {
        'create' {
            Assert-Ready
            if (-not $Iso -or -not $VirtioIso) { throw 'create -Row W1 needs -Iso (the standard Windows 11 ISO of microsoft.com/software-download/windows11) and -VirtioIso (virtio-win.iso of fedorapeople.org/groups/virt/virtio-win).' }
            New-TestVmWindows -Provider $module -Cell $cell -Iso $Iso -VirtioIso $VirtioIso -Language $Language
            exit 0
        }
        'build' { exit (Invoke-TestVmWindowsBuild -Provider $module -Cell $cell -Ref $Ref) }
        'verify' { exit (Invoke-TestVmWindowsVerify -Provider $module -Cell $cell -Only $Only) }
        { $_ -in 'session', 'copy-appimage' } { throw "$Command is for the Linux VMs only." }
    }
}
if ($Command -in 'session', 'build', 'verify', 'copy-appimage') {
    # These run commands in the VM: start it first (a stopped VM is the normal state between runs).
    Invoke-TestVmProviderFunction -Provider $module -Function Start-TestVmInstance -Parameters @{ Name = $cell.Name; StateDirectory = $state }
    Invoke-TestVmProviderFunction -Provider $module -Function Wait-TestVmReady -Parameters @{ Name = $cell.Name; StateDirectory = $state }
}

switch ($Command) {
    'create' { Assert-Ready; New-TestVm -Provider $module -Cell $cell -WithChrome:$WithChrome }
    'session' { Switch-TestVmSession -Provider $module -Cell $cell }
    'build' { exit (Invoke-TestVmBuild -Provider $module -Cell $cell -Ref $Ref) }
    'verify' { exit (Invoke-TestVmVerify -Provider $module -Cell $cell -Only $Only) }
    'copy-appimage' { Copy-TestVmAppImage -Provider $module -Cell $cell -Path $Path }
    'console' { Invoke-TestVmProviderFunction -Provider $module -Function Show-TestVmConsole -Parameters @{ Name = $cell.Name; StateDirectory = $state } }
    'snapshot' { Invoke-TestVmProviderFunction -Provider $module -Function Checkpoint-TestVmInstance -Parameters @{ Name = $cell.Name; Snapshot = $Snapshot; StateDirectory = $state } }
    'restore' { Invoke-TestVmProviderFunction -Provider $module -Function Restore-TestVmInstance -Parameters @{ Name = $cell.Name; Snapshot = $Snapshot; StateDirectory = $state } }
    'stop' { Invoke-TestVmProviderFunction -Provider $module -Function Stop-TestVmInstance -Parameters @{ Name = $cell.Name; StateDirectory = $state } }
    'start' { Invoke-TestVmProviderFunction -Provider $module -Function Start-TestVmInstance -Parameters @{ Name = $cell.Name; StateDirectory = $state } }
    'delete' {
        Invoke-TestVmProviderFunction -Provider $module -Function Remove-TestVmInstance -Parameters @{ Name = $cell.Name; StateDirectory = $state }
        Write-TestVmStep "$($cell.Name) removed (state folder kept: $state)"
    }
}
