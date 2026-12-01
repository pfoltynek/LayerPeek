<#
.SYNOPSIS
    Shared host layer of the Linux test VMs (T-276, docs/test-vms.md): the matrix of T-270 (matrix.json), names, the
    secret of a VM, the steps of create / build / verify, independent of the hypervisor.
.DESCRIPTION
    A provider (providers/Incus.psm1 on Linux, providers/HyperV.psm1 on Windows, T-277 / T-278) creates and runs the
    VM; this module only calls the functions of the provider interface (Invoke-TestVmProviderFunction). The steps inside
    the VM are the bash scripts of guest/ (provision.sh, build-and-test.sh, run-in-session.sh), the same under every
    hypervisor. Secrets (the password of the VM user, the SSH key of Hyper-V) live only in the state folder of the VM
    (Get-TestVmStateRoot) and go into the VM as files; never on a command line, never in a log.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$script:Root = $PSScriptRoot
$script:Repo = (Resolve-Path (Join-Path $PSScriptRoot '..' '..')).Path
$script:GuestDirectory = '/opt/test-vms'
$script:ProviderFunctions = @(
    'Test-TestVmProviderPrerequisites', 'Get-TestVmInstanceState', 'New-TestVmInstance', 'Start-TestVmInstance',
    'Stop-TestVmInstance', 'Wait-TestVmReady', 'Invoke-TestVmCommand', 'Copy-TestVmFile', 'Receive-TestVmFile',
    'Checkpoint-TestVmInstance', 'Restore-TestVmInstance', 'Show-TestVmConsole', 'Remove-TestVmInstance')
$script:WindowsProviderFunctions = @('New-TestVmWindowsInstance', 'Remove-TestVmWindowsMedia', 'Get-TestVmAddress')

# ---------------------------------------------------------------------------------------------------------------------
# Matrix
# ---------------------------------------------------------------------------------------------------------------------

function Get-TestVmMatrix {
    <# .SYNOPSIS The matrix of T-270 from matrix.json. #>
    param([string] $Path = (Join-Path $script:Root 'matrix.json'))
    Get-Content -Raw -LiteralPath $Path | ConvertFrom-Json -AsHashtable
}

function Get-TestVmName {
    <# .SYNOPSIS The VM of a row and desktop: layerpeek-<row>-<desktop> (lower case), e.g. layerpeek-m1-kde. #>
    param([Parameter(Mandatory)] [string] $Row, [Parameter(Mandatory)] [string] $Desktop)
    "layerpeek-$($Row.ToLowerInvariant())-$($Desktop.ToLowerInvariant())"
}

function Get-TestVmCell {
    <#
    .SYNOPSIS
        One cell of the matrix (row, desktop, session) with everything the steps need. Throws with the sessions the row
        has when the session is not in the matrix (e.g. X11 on Ubuntu 26.04 GNOME).
    #>
    param(
        [Parameter(Mandatory)] [System.Collections.IDictionary] $Matrix,
        [Parameter(Mandatory)] [string] $Row,
        [ValidateSet('gnome', 'kde', '')] [string] $Desktop,
        [ValidateSet('wayland', 'x11')] [string] $Session = 'wayland'
    )
    $windows = @($Matrix.windowsGuests | Where-Object { $_ -and $_.row -eq $Row.ToUpperInvariant() })
    if ($windows.Count -eq 1) { return Get-TestVmWindowsCell -Matrix $Matrix -Entry $windows[0] }
    if (-not $Desktop) { throw "Row $Row needs -Desktop (gnome, kde)." }
    $entry = @($Matrix.rows | Where-Object { $_.row -eq $Row.ToUpperInvariant() })
    if ($entry.Count -ne 1) { throw "No row $Row in the matrix (rows: $(@($Matrix.rows.row) -join ', '))." }
    $entry = $entry[0]
    $desktopEntry = $entry.desktops[$Desktop.ToLowerInvariant()]
    if (-not $desktopEntry) { throw "Row $($entry.row) has no desktop $Desktop." }
    $sessionName = $desktopEntry.sessions[$Session.ToLowerInvariant()]
    if (-not $sessionName) {
        throw "$($entry.row) $($desktopEntry.name) has no $Session session (it has: $(@($desktopEntry.sessions.Keys) -join ', ')); see docs/test-vms.md."
    }
    $defaults = $Matrix.defaults
    [pscustomobject]@{
        Row          = $entry.row
        RowName      = $entry.name
        Family       = $entry.family
        Desktop      = $Desktop.ToLowerInvariant()
        DesktopName  = $desktopEntry.name
        Session      = $Session.ToLowerInvariant()
        SessionName  = $sessionName
        Name         = Get-TestVmName -Row $entry.row -Desktop $Desktop
        IncusImage   = $entry.incus
        CloudImage   = $entry.cloudImage
        Cpu          = [int] $defaults.cpu
        MemoryGiB    = [int] $defaults.memoryGiB
        DiskGiB      = [int] $defaults.diskGiB
        User         = $defaults.user
        IsWindows    = $false
    }
}

function Get-TestVmWindowsCell {
    <# .SYNOPSIS The Windows guest of matrix.json windowsGuests (W1, T-280): no desktop or session, one VM per row. #>
    param([Parameter(Mandatory)] [System.Collections.IDictionary] $Matrix, [Parameter(Mandatory)] [System.Collections.IDictionary] $Entry)
    [pscustomobject]@{
        Row         = $Entry.row
        RowName     = $Entry.name
        Family      = 'windows'
        Desktop     = $null
        DesktopName = 'Windows'
        Session     = $null
        SessionName = 'Windows'
        Name        = "layerpeek-$($Entry.row.ToLowerInvariant())"
        ImageName   = $Entry.imageName
        GenericKey  = $Entry.genericKey
        Cpu         = [int] $Entry.cpu
        MemoryGiB   = [int] $Entry.memoryGiB
        DiskGiB     = [int] $Entry.diskGiB
        User        = $Matrix.defaults.user
        IsWindows   = $true
    }
}

function Get-TestVmCells {
    <# .SYNOPSIS Every cell of the matrix (each row x desktop x session). #>
    param([Parameter(Mandatory)] [System.Collections.IDictionary] $Matrix)
    foreach ($entry in $Matrix.rows) {
        foreach ($desktop in @($entry.desktops.Keys | Sort-Object)) {
            foreach ($session in @($entry.desktops[$desktop].sessions.Keys | Sort-Object { $_ -ne 'wayland' }, { $_ })) {
                Get-TestVmCell -Matrix $Matrix -Row $entry.row -Desktop $desktop -Session $session
            }
        }
    }
}

# ---------------------------------------------------------------------------------------------------------------------
# State folder and secrets
# ---------------------------------------------------------------------------------------------------------------------

function Get-TestVmStateRoot {
    <#
    .SYNOPSIS
        The folder of the VM state outside the repository (passwords, keys, logs): $XDG_STATE_HOME/LayerPeek/test-vms
        (~/.local/state) on Linux, %LOCALAPPDATA%\LayerPeek\test-vms on Windows, ~/Library/Application
        Support/LayerPeek/test-vms on macOS. LAYERPEEK_TEST_VMS_STATE overrides it (tests).
    #>
    if ($env:LAYERPEEK_TEST_VMS_STATE) { return $env:LAYERPEEK_TEST_VMS_STATE }
    if ($IsWindows) { return Join-Path $env:LOCALAPPDATA 'LayerPeek' 'test-vms' }
    if ($IsMacOS) { return Join-Path $HOME 'Library' 'Application Support' 'LayerPeek' 'test-vms' }
    $state = if ($env:XDG_STATE_HOME) { $env:XDG_STATE_HOME } else { Join-Path $HOME '.local' 'state' }
    Join-Path $state 'LayerPeek' 'test-vms'
}

function Get-TestVmStateDirectory {
    <# .SYNOPSIS The private folder of one VM (created, mode 0700 off Windows). #>
    param([Parameter(Mandatory)] [string] $Name)
    $directory = Join-Path (Get-TestVmStateRoot) $Name
    if (-not (Test-Path -LiteralPath $directory)) {
        $null = New-Item -ItemType Directory -Path $directory -Force
    }
    if (-not $IsWindows) {
        [System.IO.File]::SetUnixFileMode((Split-Path $directory), [System.IO.UnixFileMode] 'UserRead, UserWrite, UserExecute')
        [System.IO.File]::SetUnixFileMode($directory, [System.IO.UnixFileMode] 'UserRead, UserWrite, UserExecute')
    }
    $directory
}

function New-TestVmSecretFile {
    <#
    .SYNOPSIS
        Writes a new random secret into a file only the user can read and returns its path. An existing file is kept
        (the VM keeps its password across a re-create). The secret is never returned or printed. 20 lowercase letters
        that sit on the same keys in the QWERTY, QWERTZ and AZERTY layouts (no a, m, q, w, y, z, no digits: the Czech
        layout types letters on the digit row), about 86 bits: typed by hand into a VM window whose keyboard layout may
        differ from the host's and which cannot show what was typed.
    #>
    param([Parameter(Mandatory)] [string] $Path)
    if (-not (Test-Path -LiteralPath $Path)) {
        $alphabet = 'bcdefghijklnoprstuvx'
        $secret = -join (1..20 | ForEach-Object { $alphabet[[System.Security.Cryptography.RandomNumberGenerator]::GetInt32($alphabet.Length)] })
        $stream = [System.IO.File]::Open($Path, [System.IO.FileMode]::CreateNew, [System.IO.FileAccess]::Write)
        try {
            if (-not $IsWindows) { [System.IO.File]::SetUnixFileMode($Path, [System.IO.UnixFileMode] 'UserRead, UserWrite') }
            $text = [System.Text.Encoding]::ASCII.GetBytes($secret + "`n")
            $stream.Write($text, 0, $text.Length)
        }
        finally { $stream.Dispose() }
    }
    $Path
}

# ---------------------------------------------------------------------------------------------------------------------
# Provider
# ---------------------------------------------------------------------------------------------------------------------

function Get-TestVmDefaultProvider {
    <# .SYNOPSIS The provider of this host: Incus on Linux, HyperV on Windows (macOS: T-279, not decided yet). #>
    if ($IsLinux) { return 'Incus' }
    if ($IsWindows) { return 'HyperV' }
    throw 'No test VM provider for macOS yet (T-279: x64 on Apple Silicon is an open question).'
}

function Import-TestVmProvider {
    <#
    .SYNOPSIS
        Imports providers/<Name>.psm1 and checks that it exports every function of the interface (docs/test-vms.md).
        -Module takes an already loaded module instead (the stand-in provider of the Pester tests).
    #>
    param([string] $Name, [psmoduleinfo] $Module)
    if (-not $Module) {
        $path = Join-Path $script:Root 'providers' "$Name.psm1"
        if (-not (Test-Path -LiteralPath $path)) { throw "Unknown provider '$Name' (providers: $((Get-ChildItem (Join-Path $script:Root 'providers') -Filter *.psm1).BaseName -join ', '))." }
        $Module = Import-Module $path -Force -PassThru -Scope Local
    }
    $missing = @($script:ProviderFunctions | Where-Object { -not $Module.ExportedFunctions.ContainsKey($_) })
    if ($missing.Count) { throw "Provider $($Module.Name) lacks: $($missing -join ', ')." }
    $Module
}

function Invoke-TestVmProviderFunction {
    <# .SYNOPSIS Calls one function of the provider interface. #>
    param(
        [Parameter(Mandatory)] [psmoduleinfo] $Provider,
        [Parameter(Mandatory)] [string] $Function,
        [hashtable] $Parameters = @{}
    )
    # The interface, the optional functions for Windows guests (T-280) and the check of their tools.
    $known = $script:ProviderFunctions + $script:WindowsProviderFunctions + @('Test-TestVmWindowsPrerequisites')
    if ($Function -notin $known) { throw "Not a provider function: $Function" }
    if (-not $Provider.ExportedFunctions.ContainsKey($Function)) { throw "The provider $($Provider.Name) has no $Function." }
    & $Provider.ExportedFunctions[$Function] @Parameters
}

# ---------------------------------------------------------------------------------------------------------------------
# Steps
# ---------------------------------------------------------------------------------------------------------------------

function Get-TestVmSdkVersion {
    <# .SYNOPSIS The .NET SDK of global.json. #>
    param([string] $GlobalJson = (Join-Path $script:Repo 'global.json'))
    (Get-Content -Raw -LiteralPath $GlobalJson | ConvertFrom-Json).sdk.version
}

function Get-TestVmFreeSpaceProblem {
    <#
    .SYNOPSIS
        A message when -FreeBytes is less than -RequiredGiB, else $null; used by the providers in check and create. A
        provisioned VM after build and tests takes 15-20 GB and its snapshot grows with later changes, hence 30 GiB (T-278
        trial 2026-12-01: a full host disk cut the VM off in the middle of provision.sh, create failed only after 15 min).
    #>
    param([Parameter(Mandatory)] [int64] $FreeBytes, [Parameter(Mandatory)] [string] $Where, [int] $RequiredGiB = 30, [string] $Hint)
    if ($FreeBytes -ge [int64] $RequiredGiB * 1GB) { return $null }
    "Only $([Math]::Round($FreeBytes / 1GB, 1)) GiB free $Where; a VM needs about $RequiredGiB GiB (delete VMs that are not needed: test-vms.ps1 delete$(if ($Hint) { "; $Hint" }))."
}

function Write-TestVmStep {
    param([Parameter(Mandatory)] [string] $Text)
    Write-Host "[test-vms $(Get-Date -Format HH:mm:ss)] $Text"
}

function Invoke-TestVmGuestCommand {
    <#
    .SYNOPSIS Runs a command in the VM through the provider; throws with the log path when it fails (unless -AllowFailure).
    #>
    param(
        [Parameter(Mandatory)] [psmoduleinfo] $Provider,
        [Parameter(Mandatory)] [string] $Name,
        [Parameter(Mandatory)] [string] $User,
        [Parameter(Mandatory)] [string[]] $Arguments,
        [Parameter(Mandatory)] [string] $StateDirectory,
        [string] $LogPath,
        [switch] $AllowFailure
    )
    $parameters = @{ Name = $Name; User = $User; Arguments = $Arguments; StateDirectory = $StateDirectory }
    if ($LogPath) { $parameters.LogPath = $LogPath }
    $code = [int] (Invoke-TestVmProviderFunction -Provider $Provider -Function Invoke-TestVmCommand -Parameters $parameters | Select-Object -Last 1)
    if ($code -ne 0 -and -not $AllowFailure) {
        throw "'$($Arguments -join ' ')' failed in $Name with exit code $code$(if ($LogPath) { " (log: $LogPath)" })."
    }
    $code
}

function Copy-TestVmGuestScripts {
    <# .SYNOPSIS The scripts of guest/ into /opt/test-vms of the VM (root, mode 0755). #>
    param([Parameter(Mandatory)] [psmoduleinfo] $Provider, [Parameter(Mandatory)] [string] $Name, [Parameter(Mandatory)] [string] $StateDirectory)
    $null = Invoke-TestVmGuestCommand -Provider $Provider -Name $Name -User root -Arguments @('mkdir', '-p', $script:GuestDirectory) -StateDirectory $StateDirectory
    foreach ($script in 'provision.sh', 'build-and-test.sh', 'run-in-session.sh') {
        Invoke-TestVmProviderFunction -Provider $Provider -Function Copy-TestVmFile -Parameters @{
            Name = $Name; Path = (Join-Path $script:Root 'guest' $script); Destination = "$script:GuestDirectory/$script"
            Mode = '0755'; Owner = 'root'; StateDirectory = $StateDirectory
        }
    }
}

function New-TestVm {
    <#
    .SYNOPSIS
        create: a new VM of a matrix cell, provisioned (desktop, autologin into the session, prerequisites, .NET SDK,
        PowerShell and Pester, browser), restarted into its graphical session, with the snapshot 'provisioned'.
    #>
    param(
        [Parameter(Mandatory)] [psmoduleinfo] $Provider,
        [Parameter(Mandatory)] [pscustomobject] $Cell,
        [switch] $WithChrome
    )
    $name = $Cell.Name
    if (Invoke-TestVmProviderFunction -Provider $Provider -Function Get-TestVmInstanceState -Parameters @{ Name = $name }) {
        throw "$name already exists: test-vms.ps1 delete -Row $($Cell.Row) -Desktop $($Cell.Desktop) first."
    }
    $state = Get-TestVmStateDirectory -Name $name
    $log = Join-Path $state 'provision.log'
    Write-TestVmStep "create $name ($($Cell.RowName), $($Cell.DesktopName), $($Cell.Session)); state and logs: $state"
    Invoke-TestVmProviderFunction -Provider $Provider -Function New-TestVmInstance -Parameters @{
        Name = $name; Cell = $Cell; StateDirectory = $state
    }
    Invoke-TestVmProviderFunction -Provider $Provider -Function Start-TestVmInstance -Parameters @{ Name = $name; StateDirectory = $state }
    Invoke-TestVmProviderFunction -Provider $Provider -Function Wait-TestVmReady -Parameters @{ Name = $name; StateDirectory = $state }
    Copy-TestVmGuestScripts -Provider $Provider -Name $name -StateDirectory $state
    $password = New-TestVmSecretFile -Path (Join-Path $state 'password')
    Invoke-TestVmProviderFunction -Provider $Provider -Function Copy-TestVmFile -Parameters @{
        Name = $name; Path = $password; Destination = '/root/test-vm-password'; Mode = '0600'; Owner = 'root'; StateDirectory = $state
    }
    Write-TestVmStep "provision (desktop, prerequisites, .NET SDK $(Get-TestVmSdkVersion), PowerShell, Pester; 10-25 min); log: $log"
    $arguments = @('bash', "$script:GuestDirectory/provision.sh", '--desktop', $Cell.Desktop, '--session', $Cell.Session,
        '--user', $Cell.User, '--password-file', '/root/test-vm-password', '--sdk', (Get-TestVmSdkVersion))
    if ($WithChrome) { $arguments += '--with-chrome' }
    $null = Invoke-TestVmGuestCommand -Provider $Provider -Name $name -User root -Arguments $arguments -StateDirectory $state -LogPath $log
    Write-TestVmStep 'restart into the graphical session'
    Restart-TestVm -Provider $Provider -Name $name -StateDirectory $state
    $null = Invoke-TestVmGuestCommand -Provider $Provider -Name $name -User $Cell.User -Arguments @("$script:GuestDirectory/run-in-session.sh", 'true') -StateDirectory $state
    Invoke-TestVmProviderFunction -Provider $Provider -Function Checkpoint-TestVmInstance -Parameters @{ Name = $name; Snapshot = 'provisioned'; StateDirectory = $state }
    Write-TestVmStep "done: $name logged into $($Cell.SessionName); the password of '$($Cell.User)' is in $password"
}

function Restart-TestVm {
    param([Parameter(Mandatory)] [psmoduleinfo] $Provider, [Parameter(Mandatory)] [string] $Name, [Parameter(Mandatory)] [string] $StateDirectory)
    Invoke-TestVmProviderFunction -Provider $Provider -Function Stop-TestVmInstance -Parameters @{ Name = $Name; StateDirectory = $StateDirectory }
    Invoke-TestVmProviderFunction -Provider $Provider -Function Start-TestVmInstance -Parameters @{ Name = $Name; StateDirectory = $StateDirectory }
    Invoke-TestVmProviderFunction -Provider $Provider -Function Wait-TestVmReady -Parameters @{ Name = $Name; StateDirectory = $StateDirectory }
}

function Switch-TestVmSession {
    <# .SYNOPSIS session: switches the autologin of a provisioned VM to the session of the cell and restarts it. #>
    param([Parameter(Mandatory)] [psmoduleinfo] $Provider, [Parameter(Mandatory)] [pscustomobject] $Cell)
    $state = Get-TestVmStateDirectory -Name $Cell.Name
    Copy-TestVmGuestScripts -Provider $Provider -Name $Cell.Name -StateDirectory $state
    $null = Invoke-TestVmGuestCommand -Provider $Provider -Name $Cell.Name -User root -StateDirectory $state -Arguments @(
        'bash', "$script:GuestDirectory/provision.sh", '--switch-session', '--desktop', $Cell.Desktop, '--session', $Cell.Session, '--user', $Cell.User)
    Restart-TestVm -Provider $Provider -Name $Cell.Name -StateDirectory $state
    Write-TestVmStep "$($Cell.Name) logs into $($Cell.SessionName) now"
}

function New-TestVmBundle {
    <# .SYNOPSIS A git bundle of one ref of the repository (committed state only; nothing uncommitted goes into the VM). #>
    param([Parameter(Mandatory)] [string] $Ref, [Parameter(Mandatory)] [string] $Path, [string] $Repository = $script:Repo)
    $null = & git -C $Repository rev-parse --verify --quiet "$Ref^{commit}"
    if ($LASTEXITCODE -ne 0) { throw "No commit '$Ref' in $Repository." }
    & git -C $Repository bundle create $Path $Ref 2>&1 | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "git bundle create failed for '$Ref' (a ref name is needed, e.g. a branch, not a commit hash)." }
    $Path
}

function Get-TestVmCurrentRef {
    param([string] $Repository = $script:Repo)
    $ref = (& git -C $Repository rev-parse --abbrev-ref HEAD).Trim()
    if ($ref -eq 'HEAD') { throw 'Detached HEAD: give -Ref with a branch name.' }
    $ref
}

function Invoke-TestVmBuild {
    <#
    .SYNOPSIS
        build: the ref (default: the current branch) as a git bundle into the VM, then build-and-test.sh as the test user
        (clone or fetch, dotnet build, dotnet test like CI). Returns the exit code; the log is in the state folder.
    #>
    param(
        [Parameter(Mandatory)] [psmoduleinfo] $Provider,
        [Parameter(Mandatory)] [pscustomobject] $Cell,
        [string] $Ref
    )
    if (-not $Ref) { $Ref = Get-TestVmCurrentRef }
    $state = Get-TestVmStateDirectory -Name $Cell.Name
    $bundle = New-TestVmBundle -Ref $Ref -Path (Join-Path $state 'layerpeek.bundle')
    $remoteBundle = "/home/$($Cell.User)/layerpeek.bundle"
    try {
        Copy-TestVmGuestScripts -Provider $Provider -Name $Cell.Name -StateDirectory $state
        Invoke-TestVmProviderFunction -Provider $Provider -Function Copy-TestVmFile -Parameters @{
            Name = $Cell.Name; Path = $bundle; Destination = $remoteBundle; Mode = '0644'; Owner = $Cell.User; StateDirectory = $state
        }
    }
    finally { Remove-Item -LiteralPath $bundle -Force -ErrorAction SilentlyContinue }
    $log = Join-Path $state "build-$(Get-Date -Format yyyyMMdd-HHmmss).log"
    Write-TestVmStep "build $Ref in $($Cell.Name) (dotnet build, dotnet test); log: $log"
    $code = Invoke-TestVmGuestCommand -Provider $Provider -Name $Cell.Name -User $Cell.User -StateDirectory $state -LogPath $log -AllowFailure `
        -Arguments @('bash', "$script:GuestDirectory/build-and-test.sh", $remoteBundle, $Ref)
    Write-TestVmStep "build $Ref in $($Cell.Name): exit $code"
    $code
}

function Invoke-TestVmVerify {
    <#
    .SYNOPSIS
        verify: tools/linux-verify.ps1 -Unattended in the graphical session of the VM (after a build, which put the
        repository there); the report folder comes back to <state>/verify/. Returns the exit code of the script.
    #>
    param(
        [Parameter(Mandatory)] [psmoduleinfo] $Provider,
        [Parameter(Mandatory)] [pscustomobject] $Cell,
        [string[]] $Only
    )
    $state = Get-TestVmStateDirectory -Name $Cell.Name
    $home_ = "/home/$($Cell.User)"
    $output = "$home_/verify"
    $arguments = @("$script:GuestDirectory/run-in-session.sh", 'pwsh', '-NoProfile', '-File', "$home_/LayerPeek/tools/linux-verify.ps1", '-Unattended', '-OutputRoot', $output)
    if ($Only) { $arguments += @('-Only', ($Only -join ',')) }
    Copy-TestVmGuestScripts -Provider $Provider -Name $Cell.Name -StateDirectory $state
    $log = Join-Path $state "verify-$(Get-Date -Format yyyyMMdd-HHmmss).log"
    Write-TestVmStep "linux-verify.ps1 -Unattended in the session of $($Cell.Name); log: $log"
    $code = Invoke-TestVmGuestCommand -Provider $Provider -Name $Cell.Name -User $Cell.User -Arguments $arguments -StateDirectory $state -LogPath $log -AllowFailure
    $archive = "/tmp/layerpeek-verify.tar.gz"
    $null = Invoke-TestVmGuestCommand -Provider $Provider -Name $Cell.Name -User $Cell.User -StateDirectory $state -AllowFailure `
        -Arguments @('tar', '-czf', $archive, '-C', $home_, 'verify')
    $local = Join-Path $state 'verify.tar.gz'
    Invoke-TestVmProviderFunction -Provider $Provider -Function Receive-TestVmFile -Parameters @{ Name = $Cell.Name; Path = $archive; Destination = $local; StateDirectory = $state }
    $target = Join-Path $state 'verify'
    $null = New-Item -ItemType Directory -Path $target -Force
    & tar -xzf $local -C $state
    Remove-Item -LiteralPath $local -Force
    Write-TestVmStep "linux-verify.ps1 in $($Cell.Name): exit $code; reports: $target"
    $code
}

function Copy-TestVmAppImage {
    <# .SYNOPSIS copy-appimage: an AppImage of artifacts/release (the newest, or -Path) into ~/Applications of the test user. #>
    param(
        [Parameter(Mandatory)] [psmoduleinfo] $Provider,
        [Parameter(Mandatory)] [pscustomobject] $Cell,
        [string] $Path
    )
    if (-not $Path) {
        $Path = Get-ChildItem -Path (Join-Path $script:Repo 'artifacts' 'release') -Filter '*.AppImage' -Recurse -ErrorAction SilentlyContinue |
            Sort-Object LastWriteTime | Select-Object -Last 1 -ExpandProperty FullName
        if (-not $Path) { throw 'No AppImage under artifacts/release (pwsh scripts/release-build.ps1 builds one); or give -Path.' }
    }
    $state = Get-TestVmStateDirectory -Name $Cell.Name
    $destination = "/home/$($Cell.User)/Applications/$(Split-Path -Leaf $Path)"
    $null = Invoke-TestVmGuestCommand -Provider $Provider -Name $Cell.Name -User $Cell.User -Arguments @('mkdir', '-p', "/home/$($Cell.User)/Applications") -StateDirectory $state
    Invoke-TestVmProviderFunction -Provider $Provider -Function Copy-TestVmFile -Parameters @{
        Name = $Cell.Name; Path = $Path; Destination = $destination; Mode = '0755'; Owner = $Cell.User; StateDirectory = $state
    }
    Write-TestVmStep "$(Split-Path -Leaf $Path) -> $($Cell.Name):$destination"
}

# ---------------------------------------------------------------------------------------------------------------------
# Windows guests (T-280): unattended setup from the standard ISO, SSH, build and checks in the logged-on session
# ---------------------------------------------------------------------------------------------------------------------

$script:WindowsGuest = Join-Path $script:Root 'guest' 'windows'

function Get-TestVmWindowsIsoLanguage {
    <# .SYNOPSIS The first UI language of a Windows ISO (sources/lang.ini; Setup accepts only a language the image has), through 7z. #>
    param([Parameter(Mandatory)] [string] $Iso)
    $text = (& 7z x -so $Iso 'sources/lang.ini' 2>$null) -join "`n"
    $inSection = $false
    foreach ($line in $text -split "`r?`n") {
        if ($line -match '^\s*\[Available UI Languages\]') { $inSection = $true; continue }
        if ($line -match '^\s*\[') { $inSection = $false }
        if ($inSection -and $line -match '^\s*([A-Za-z]{2,3}-[A-Za-z0-9-]+)\s*=') { return $Matches[1] }
    }
    throw "No language in sources/lang.ini of $Iso (set -Language)."
}

function New-TestVmWindowsSeed {
    <#
    .SYNOPSIS
        The content of the seed ISO in -Directory: autounattend.xml filled in (computer name, language, image, key, user,
        password), provision.ps1, the public key as authorized_keys, seed.json. The password is read from its file in
        this process and written only into autounattend.xml (never a command line or a log); the caller deletes the folder.
    #>
    param(
        [Parameter(Mandatory)] [string] $Directory,
        [Parameter(Mandatory)] [pscustomobject] $Cell,
        [Parameter(Mandatory)] [string] $Language,
        [Parameter(Mandatory)] [string] $PasswordPath,
        [Parameter(Mandatory)] [string] $PublicKeyPath,
        [string] $PowerShellVersion = '7.6.10'
    )
    $null = New-Item -ItemType Directory -Path $Directory -Force
    $escape = { param($v) [System.Security.SecurityElement]::Escape([string] $v) }
    $values = [ordered]@{
        '@COMPUTER@' = (($Cell.Name -replace '[^A-Za-z0-9-]', '') -replace '^(.{15}).*$', '$1')
        '@LANGUAGE@' = $Language
        '@IMAGE@'    = $Cell.ImageName
        '@KEY@'      = $Cell.GenericKey
        '@USER@'     = $Cell.User
        '@PASSWORD@' = (Get-Content -Raw -LiteralPath $PasswordPath).Trim()
    }
    $xml = Get-Content -Raw -LiteralPath (Join-Path $script:WindowsGuest 'autounattend.xml')
    foreach ($key in $values.Keys) { $xml = $xml.Replace($key, (& $escape $values[$key])) }
    if ($xml -match '@[A-Z]+@') { throw "autounattend.xml still has the placeholder $($Matches[0])." }
    $utf8 = [System.Text.UTF8Encoding]::new($false)
    [System.IO.File]::WriteAllText((Join-Path $Directory 'autounattend.xml'), $xml, $utf8)
    Copy-Item -LiteralPath (Join-Path $script:WindowsGuest 'provision.ps1') -Destination $Directory
    Copy-Item -LiteralPath $PublicKeyPath -Destination (Join-Path $Directory 'authorized_keys')
    $seed = [ordered]@{ sdk = (Get-TestVmSdkVersion); powershellVersion = $PowerShellVersion } | ConvertTo-Json -Compress
    [System.IO.File]::WriteAllText((Join-Path $Directory 'seed.json'), $seed + "`n", $utf8)
    [System.IO.File]::WriteAllText((Join-Path $Directory 'layerpeek-seed.txt'), "LayerPeek test VM seed (T-280)`n", $utf8)
    $Directory
}

function ConvertTo-TestVmEncodedCommand {
    <# .SYNOPSIS A PowerShell script as -EncodedCommand (UTF-16LE base64): no quoting through ssh, cmd and the task scheduler. #>
    param([Parameter(Mandatory)] [string] $Script)
    [Convert]::ToBase64String([System.Text.Encoding]::Unicode.GetBytes($Script))
}

function Get-TestVmWindowsSshArguments {
    param([Parameter(Mandatory)] [string] $StateDirectory)
    @('-i', (Join-Path $StateDirectory 'id_ed25519'), '-o', 'StrictHostKeyChecking=accept-new',
        '-o', "UserKnownHostsFile=$(Join-Path $StateDirectory 'known_hosts')", '-o', 'BatchMode=yes',
        '-o', 'ConnectTimeout=10', '-o', 'ServerAliveInterval=60', '-o', 'LogLevel=ERROR')
}

function Invoke-TestVmWindowsCommand {
    <#
    .SYNOPSIS
        A PowerShell script over SSH in the Windows guest (Windows PowerShell 5.1, the DefaultShell of provision.ps1), as
        the test user (an administrator). Returns ExitCode and Output; never throws for a failing script.
    #>
    param(
        [Parameter(Mandatory)] [string] $Address,
        [Parameter(Mandatory)] [string] $StateDirectory,
        [Parameter(Mandatory)] [string] $User,
        [Parameter(Mandatory)] [string] $Script
    )
    $arguments = (Get-TestVmWindowsSshArguments -StateDirectory $StateDirectory) +
        @("$User@$Address", "powershell -NoProfile -NonInteractive -EncodedCommand $(ConvertTo-TestVmEncodedCommand -Script $Script)")
    $output = @(& ssh @arguments 2>$null)
    [pscustomobject]@{ ExitCode = $LASTEXITCODE; Output = @($output | ForEach-Object { "$_".TrimEnd("`r") }) }
}

function Copy-TestVmWindowsFile {
    <# .SYNOPSIS Host files into the home folder of the test user in the Windows guest (scp). #>
    param([Parameter(Mandatory)] [string] $Address, [Parameter(Mandatory)] [string] $StateDirectory, [Parameter(Mandatory)] [string] $User, [Parameter(Mandatory)] [string[]] $Path)
    $arguments = (Get-TestVmWindowsSshArguments -StateDirectory $StateDirectory) + @('-q') + $Path + @("$User@${Address}:C:/Users/$User/")
    & scp @arguments
    if ($LASTEXITCODE -ne 0) { throw "scp to $Address failed with exit code $LASTEXITCODE." }
}

function Wait-TestVmWindowsReady {
    <#
    .SYNOPSIS
        Waits until the guest answers over SSH (address from the provider) and -Condition (a PowerShell expression)
        prints True; returns the address.
    #>
    param(
        [Parameter(Mandatory)] [psmoduleinfo] $Provider,
        [Parameter(Mandatory)] [pscustomobject] $Cell,
        [Parameter(Mandatory)] [string] $StateDirectory,
        [string] $Condition = '$true',
        [int] $TimeoutSeconds = 600,
        [int] $IntervalSeconds = 10
    )
    $deadline = [DateTime]::UtcNow.AddSeconds($TimeoutSeconds)
    while ($true) {
        $address = Invoke-TestVmProviderFunction -Provider $Provider -Function Get-TestVmAddress -Parameters @{ Name = $Cell.Name; StateDirectory = $StateDirectory }
        if ($address) {
            $result = Invoke-TestVmWindowsCommand -Address $address -StateDirectory $StateDirectory -User $Cell.User -Script "if ($Condition) { 'True' } else { 'False' }"
            if ($result.ExitCode -eq 0 -and $result.Output -contains 'True') {
                Set-Content -LiteralPath (Join-Path $StateDirectory 'address') -Value $address
                return $address
            }
        }
        if ([DateTime]::UtcNow -gt $deadline) { throw "$($Cell.Name) did not get ready within $TimeoutSeconds s (window: test-vms.ps1 console -Row $($Cell.Row))." }
        Start-Sleep -Seconds $IntervalSeconds
    }
}

function Assert-TestVmWindowsProvider {
    param([Parameter(Mandatory)] [psmoduleinfo] $Provider)
    $missing = @($script:WindowsProviderFunctions | Where-Object { -not $Provider.ExportedFunctions.ContainsKey($_) })
    if ($missing) { throw "The provider $($Provider.Name) has no Windows guests (missing: $($missing -join ', ')); T-280 has them for Incus." }
}

function New-TestVmWindows {
    <#
    .SYNOPSIS
        create for a Windows guest (W1, T-280): the standard Windows 11 ISO repacked for an unattended setup (the
        provider), a seed with autounattend.xml and provision.ps1, setup and provisioning without a click (about an
        hour), then the install media out, the snapshot 'provisioned' and the VM started again.
    #>
    param(
        [Parameter(Mandatory)] [psmoduleinfo] $Provider,
        [Parameter(Mandatory)] [pscustomobject] $Cell,
        [Parameter(Mandatory)] [string] $Iso,
        [Parameter(Mandatory)] [string] $VirtioIso,
        [string] $Language,
        [int] $TimeoutMinutes = 150
    )
    Assert-TestVmWindowsProvider -Provider $Provider
    foreach ($file in $Iso, $VirtioIso) { if (-not (Test-Path -LiteralPath $file)) { throw "No file $file." } }
    $name = $Cell.Name
    if (Invoke-TestVmProviderFunction -Provider $Provider -Function Get-TestVmInstanceState -Parameters @{ Name = $name }) {
        throw "$name already exists: test-vms.ps1 delete -Row $($Cell.Row) first."
    }
    $state = Get-TestVmStateDirectory -Name $name
    if (-not $Language) { $Language = Get-TestVmWindowsIsoLanguage -Iso $Iso }
    Write-TestVmStep "create $name ($($Cell.RowName), $Language); state: $state"
    $password = New-TestVmSecretFile -Path (Join-Path $state 'password')
    $key = Join-Path $state 'id_ed25519'
    if (-not (Test-Path -LiteralPath $key)) {
        & ssh-keygen -q -t ed25519 -N '' -C "layerpeek-test-vm-$name" -f $key
        if ($LASTEXITCODE -ne 0) { throw "ssh-keygen failed with exit code $LASTEXITCODE." }
    }
    Remove-Item -LiteralPath (Join-Path $state 'known_hosts'), (Join-Path $state 'address') -Force -ErrorAction SilentlyContinue
    $seed = Join-Path $state "seed-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
    try {
        $null = New-TestVmWindowsSeed -Directory $seed -Cell $Cell -Language $Language -PasswordPath $password -PublicKeyPath "$key.pub"
        if (-not $IsWindows) { [System.IO.File]::SetUnixFileMode($seed, [System.IO.UnixFileMode] 'UserRead, UserWrite, UserExecute') }
        Invoke-TestVmProviderFunction -Provider $Provider -Function New-TestVmWindowsInstance -Parameters @{
            Name = $name; Cell = $Cell; StateDirectory = $state; Iso = $Iso; VirtioIso = $VirtioIso; SeedDirectory = $seed
        }
    }
    finally { if (Test-Path -LiteralPath $seed) { Remove-Item -LiteralPath $seed -Recurse -Force } }
    $started = [DateTime]::UtcNow
    Invoke-TestVmProviderFunction -Provider $Provider -Function Start-TestVmInstance -Parameters @{ Name = $name; StateDirectory = $state }
    Write-TestVmStep "setup and provision.ps1 without a click (about an hour); window: test-vms.ps1 console -Row $($Cell.Row); log in the VM: C:\layerpeek-provision.log"
    $address = Wait-TestVmWindowsReady -Provider $Provider -Cell $Cell -StateDirectory $state -Condition 'Test-Path C:\layerpeek-provision.done' -TimeoutSeconds ($TimeoutMinutes * 60) -IntervalSeconds 20
    Write-TestVmStep "provisioned at $address after $([int] ([DateTime]::UtcNow - $started).TotalMinutes) min; install media and seed out"
    Invoke-TestVmProviderFunction -Provider $Provider -Function Remove-TestVmWindowsMedia -Parameters @{ Name = $name; StateDirectory = $state }
    Invoke-TestVmProviderFunction -Provider $Provider -Function Checkpoint-TestVmInstance -Parameters @{ Name = $name; Snapshot = 'provisioned'; StateDirectory = $state }
    Invoke-TestVmProviderFunction -Provider $Provider -Function Start-TestVmInstance -Parameters @{ Name = $name; StateDirectory = $state }
    $address = Wait-TestVmWindowsReady -Provider $Provider -Cell $Cell -StateDirectory $state
    Write-TestVmStep "done: $name at $address, logged on as '$($Cell.User)'; the password is in $password"
}

function Invoke-TestVmWindowsSessionScript {
    <#
    .SYNOPSIS
        Runs a PowerShell 7 script in the logged-on session of the test user through a scheduled task (interactive
        token, not elevated), not in the SSH session: a session from SSH key authentication has no Windows credential
        store, and an elevated token gets error 1312 from CredWrite (T-272 trial 2026-11-30). Waits for its exit code,
        copies the transcript to -LogPath and returns the exit code.
    #>
    param(
        [Parameter(Mandatory)] [string] $Address,
        [Parameter(Mandatory)] [pscustomobject] $Cell,
        [Parameter(Mandatory)] [string] $StateDirectory,
        [Parameter(Mandatory)] [string] $TaskName,
        [Parameter(Mandatory)] [string] $Script,
        [Parameter(Mandatory)] [string] $LogPath,
        [int] $TimeoutHours = 3
    )
    $userHome = "C:\Users\$($Cell.User)"
    $exitFile = "$userHome\$TaskName.exit"
    $logFile = "$userHome\$TaskName.log"
    # Start-Transcript, not *>: the output of dotnet goes to the host (Out-Host), which *> does not capture.
    $inner = "Start-Transcript -Path '$logFile' | Out-Null`n$Script`n`$code = `$LASTEXITCODE`nStop-Transcript | Out-Null`nSet-Content -Path '$exitFile' -Value `$code"
    $register = @"
`$ErrorActionPreference = 'Stop'
Remove-Item '$exitFile', '$logFile' -ErrorAction SilentlyContinue
`$action = New-ScheduledTaskAction -Execute 'C:\Program Files\PowerShell\7\pwsh.exe' -Argument '-NoProfile -ExecutionPolicy Bypass -EncodedCommand $(ConvertTo-TestVmEncodedCommand -Script $inner)'
`$principal = New-ScheduledTaskPrincipal -UserId '$($Cell.User)' -LogonType Interactive -RunLevel Limited
`$settings = New-ScheduledTaskSettingsSet -ExecutionTimeLimit (New-TimeSpan -Hours $TimeoutHours)
Register-ScheduledTask -TaskName '$TaskName' -Action `$action -Principal `$principal -Settings `$settings -Force | Out-Null
Start-ScheduledTask -TaskName '$TaskName'
"@
    # An interactive task starts only while the user is logged on: right after a boot SSH answers before the auto logon
    # has finished, and Start-ScheduledTask then does nothing (no error, task state Ready; T-280 trial 2026-12-01).
    $session = "[bool] (@(quser 2>`$null) -match '^\s*>?$($Cell.User)\s+console\s+\d+\s+Active')"
    $deadline = [DateTime]::UtcNow.AddMinutes(5)
    while (-not ((Invoke-TestVmWindowsCommand -Address $Address -StateDirectory $StateDirectory -User $Cell.User -Script $session).Output -contains 'True')) {
        if ([DateTime]::UtcNow -gt $deadline) { throw "$($Cell.User) is not logged on in $($Cell.Name) after 5 minutes (auto logon; window: test-vms.ps1 console -Row $($Cell.Row))." }
        Start-Sleep -Seconds 10
    }
    $result = Invoke-TestVmWindowsCommand -Address $Address -StateDirectory $StateDirectory -User $Cell.User -Script $register
    if ($result.ExitCode -ne 0) { throw "Starting the task $TaskName in $($Cell.Name) failed: $($result.Output -join ' ')" }
    $deadline = [DateTime]::UtcNow.AddMinutes(2)
    $check = "(Test-Path -Path '$logFile') -or (Test-Path -Path '$exitFile') -or ((Get-ScheduledTask -TaskName '$TaskName').State -eq 'Running')"
    while (-not ((Invoke-TestVmWindowsCommand -Address $Address -StateDirectory $StateDirectory -User $Cell.User -Script "[bool] ($check)").Output -contains 'True')) {
        if ([DateTime]::UtcNow -gt $deadline) { throw "The task $TaskName did not start in the session of $($Cell.User) in $($Cell.Name)." }
        Start-Sleep -Seconds 5
    }
    Write-TestVmStep "$TaskName runs in the session of $($Cell.User); log in the VM: $logFile"
    $deadline = [DateTime]::UtcNow.AddHours($TimeoutHours).AddMinutes(5)
    $code = $null
    while ($null -eq $code -and [DateTime]::UtcNow -lt $deadline) {
        Start-Sleep -Seconds 15
        $poll = Invoke-TestVmWindowsCommand -Address $Address -StateDirectory $StateDirectory -User $Cell.User -Script "Get-Content -Path '$exitFile' -ErrorAction SilentlyContinue"
        $text = @($poll.Output | Where-Object { $_ -match '^-?\d+$' }) | Select-Object -First 1
        if ($poll.ExitCode -eq 0 -and $text) { $code = [int] $text }
    }
    $log = Invoke-TestVmWindowsCommand -Address $Address -StateDirectory $StateDirectory -User $Cell.User -Script "Get-Content -Path '$logFile' -Encoding UTF8 -ErrorAction SilentlyContinue"
    Set-Content -LiteralPath $LogPath -Value $log.Output -Encoding utf8
    if ($null -eq $code) { Write-TestVmStep "${TaskName}: no result after $TimeoutHours h"; return 1 }
    $code
}

function Invoke-TestVmWindowsBuild {
    <#
    .SYNOPSIS
        build for a Windows guest: the ref as a git bundle and guest/windows/build-and-test.ps1 into the VM, run in the
        logged-on session (Invoke-TestVmWindowsSessionScript); prints the summary lines, returns the exit code.
    #>
    param([Parameter(Mandatory)] [psmoduleinfo] $Provider, [Parameter(Mandatory)] [pscustomobject] $Cell, [string] $Ref)
    Assert-TestVmWindowsProvider -Provider $Provider
    if (-not $Ref) { $Ref = Get-TestVmCurrentRef }
    $state = Get-TestVmStateDirectory -Name $Cell.Name
    Invoke-TestVmProviderFunction -Provider $Provider -Function Start-TestVmInstance -Parameters @{ Name = $Cell.Name; StateDirectory = $state }
    $address = Wait-TestVmWindowsReady -Provider $Provider -Cell $Cell -StateDirectory $state
    $bundle = New-TestVmBundle -Ref $Ref -Path (Join-Path $state 'layerpeek.bundle')
    try { Copy-TestVmWindowsFile -Address $address -StateDirectory $state -User $Cell.User -Path @($bundle, (Join-Path $script:WindowsGuest 'build-and-test.ps1')) }
    finally { Remove-Item -LiteralPath $bundle -Force -ErrorAction SilentlyContinue }
    $log = Join-Path $state "build-$(Get-Date -Format yyyyMMdd-HHmmss).log"
    Write-TestVmStep "build $Ref in $($Cell.Name) (dotnet build, dotnet test in the session); log: $log"
    $userHome = "C:\Users\$($Cell.User)"
    $code = Invoke-TestVmWindowsSessionScript -Address $address -Cell $Cell -StateDirectory $state -TaskName 'LayerPeekBuildAndTest' -LogPath $log `
        -Script "& '$userHome\build-and-test.ps1' -Bundle '$userHome\layerpeek.bundle' -Ref '$Ref'"
    Get-Content -LiteralPath $log | Where-Object { $_ -match '^(build|test|allocation tests):|Warning\(s\)|Error\(s\)|^\s+(total|failed|succeeded|skipped):' } | Out-Host
    Write-TestVmStep "build $Ref in $($Cell.Name): exit $code"
    $code
}

function Receive-TestVmWindowsVerify {
    <#
    .SYNOPSIS
        The report folder C:\Users\<user>\verify of the guest into <state>/verify: tar.exe of Windows (forward slashes;
        a zip of Compress-Archive in Windows PowerShell 5.1 has backslashes, which tar and unzip on Linux keep in the
        file names), scp, tar on the host.
    #>
    param([Parameter(Mandatory)] [string] $Address, [Parameter(Mandatory)] [pscustomobject] $Cell, [Parameter(Mandatory)] [string] $StateDirectory)
    $userHome = "C:\Users\$($Cell.User)"
    $result = Invoke-TestVmWindowsCommand -Address $Address -StateDirectory $StateDirectory -User $Cell.User `
        -Script "& tar.exe -czf '$userHome\verify.tar.gz' -C '$userHome' verify; exit `$LASTEXITCODE"
    if ($result.ExitCode -ne 0) { Write-TestVmStep "no report folder to copy ($($result.Output -join ' '))"; return }
    $local = Join-Path $StateDirectory 'verify.tar.gz'
    & scp @((Get-TestVmWindowsSshArguments -StateDirectory $StateDirectory) + @('-q', "$($Cell.User)@${Address}:C:/Users/$($Cell.User)/verify.tar.gz", $local))
    if ($LASTEXITCODE -ne 0) { Write-TestVmStep "scp of the report failed with exit code $LASTEXITCODE"; return }
    & tar -xzf $local -C $StateDirectory
    Remove-Item -LiteralPath $local -Force
}

function Invoke-TestVmWindowsVerify {
    <#
    .SYNOPSIS
        verify for a Windows guest: tools/windows-verify.ps1 -Unattended in the logged-on session (after a build, which
        put the repository there); the report folder comes back to <state>/verify/. Returns the exit code.
    #>
    param([Parameter(Mandatory)] [psmoduleinfo] $Provider, [Parameter(Mandatory)] [pscustomobject] $Cell, [string[]] $Only)
    Assert-TestVmWindowsProvider -Provider $Provider
    $state = Get-TestVmStateDirectory -Name $Cell.Name
    Invoke-TestVmProviderFunction -Provider $Provider -Function Start-TestVmInstance -Parameters @{ Name = $Cell.Name; StateDirectory = $state }
    $address = Wait-TestVmWindowsReady -Provider $Provider -Cell $Cell -StateDirectory $state
    $userHome = "C:\Users\$($Cell.User)"
    $only = if ($Only) { " -Only $(($Only | ForEach-Object { "'$_'" }) -join ',')" } else { '' }
    $log = Join-Path $state "verify-$(Get-Date -Format yyyyMMdd-HHmmss).log"
    Write-TestVmStep "windows-verify.ps1 -Unattended in the session of $($Cell.Name); log: $log"
    $code = Invoke-TestVmWindowsSessionScript -Address $address -Cell $Cell -StateDirectory $state -TaskName 'LayerPeekVerify' -LogPath $log `
        -Script "Set-Location '$userHome\LayerPeek'; & '$userHome\LayerPeek\tools\windows-verify.ps1' -Unattended -OutputRoot '$userHome\verify'$only"
    Receive-TestVmWindowsVerify -Address $address -Cell $Cell -StateDirectory $state
    Write-TestVmStep "windows-verify.ps1 in $($Cell.Name): exit $code; reports: $(Join-Path $state 'verify')"
    $code
}

function Get-TestVmList {
    <# .SYNOPSIS list: every cell of the matrix with the state of its VM. #>
    param([Parameter(Mandatory)] [psmoduleinfo] $Provider, [Parameter(Mandatory)] [System.Collections.IDictionary] $Matrix)
    $states = @{}
    foreach ($cell in Get-TestVmCells -Matrix $Matrix) {
        if (-not $states.ContainsKey($cell.Name)) {
            $states[$cell.Name] = Invoke-TestVmProviderFunction -Provider $Provider -Function Get-TestVmInstanceState -Parameters @{ Name = $cell.Name }
        }
        [pscustomobject]@{
            Cell    = "$($cell.Row)-$($cell.Desktop)-$($cell.Session)"
            Vm      = $cell.Name
            State   = if ($states[$cell.Name]) { $states[$cell.Name] } else { '-' }
            Desktop = $cell.DesktopName
            Session = $cell.SessionName
            System  = $cell.RowName
        }
    }
    foreach ($entry in @($Matrix.windowsGuests | Where-Object { $_ })) {
        $cell = Get-TestVmWindowsCell -Matrix $Matrix -Entry $entry
        $state = Invoke-TestVmProviderFunction -Provider $Provider -Function Get-TestVmInstanceState -Parameters @{ Name = $cell.Name }
        [pscustomobject]@{
            Cell = $cell.Row; Vm = $cell.Name; State = if ($state) { $state } else { '-' }; Desktop = 'Windows'; Session = '-'; System = $cell.RowName
        }
    }
}

function ConvertTo-TestVmShellArgument {
    <# .SYNOPSIS One argument for a POSIX shell command line (ssh): in single quotes, ' written as '\''. #>
    param([Parameter(Mandatory)] [AllowEmptyString()] [string] $Argument)
    if ($Argument -match '^[A-Za-z0-9_./:=,@%+-]+$') { return $Argument }
    "'" + $Argument.Replace("'", "'\''") + "'"
}

function Invoke-TestVmNative {
    <#
    .SYNOPSIS
        Runs a host program, its output (stdout and stderr) to the host and, with -LogPath, appended to a log; returns
        the exit code. Used by the providers.
    #>
    param([Parameter(Mandatory)] [string] $FilePath, [string[]] $ArgumentList = @(), [string] $LogPath, [switch] $Quiet)
    if ($LogPath) {
        & $FilePath @ArgumentList 2>&1 | ForEach-Object { "$_" } | Tee-Object -FilePath $LogPath -Append | Out-Host
    }
    elseif ($Quiet) {
        & $FilePath @ArgumentList *> $null
    }
    else {
        & $FilePath @ArgumentList 2>&1 | ForEach-Object { "$_" } | Out-Host
    }
    $LASTEXITCODE
}

Export-ModuleMember -Function Get-TestVmMatrix, Get-TestVmName, Get-TestVmCell, Get-TestVmCells, Get-TestVmStateRoot,
    Get-TestVmStateDirectory, New-TestVmSecretFile, Get-TestVmDefaultProvider, Import-TestVmProvider,
    Invoke-TestVmProviderFunction, Get-TestVmSdkVersion, New-TestVm, Switch-TestVmSession, New-TestVmBundle,
    Get-TestVmCurrentRef, Invoke-TestVmBuild, Invoke-TestVmVerify, Copy-TestVmAppImage, Get-TestVmList,
    ConvertTo-TestVmShellArgument, Invoke-TestVmNative, Write-TestVmStep, Restart-TestVm, Get-TestVmFreeSpaceProblem,
    Get-TestVmWindowsCell, Get-TestVmWindowsIsoLanguage, New-TestVmWindowsSeed, ConvertTo-TestVmEncodedCommand,
    Invoke-TestVmWindowsCommand, Copy-TestVmWindowsFile, Wait-TestVmWindowsReady, New-TestVmWindows,
    Invoke-TestVmWindowsSessionScript, Invoke-TestVmWindowsBuild, Invoke-TestVmWindowsVerify, Receive-TestVmWindowsVerify
