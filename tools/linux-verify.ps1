<#
.SYNOPSIS
    User-run verification of the open Linux acceptance criteria (T-271, the items of T-270): environment and matrix row,
    build and tests on the host and in the build container, AOT smoke and glibc, the keyring, the AppImage update, a real
    AppImage with the application menu, notifications, the KWin window rule, autostart after a real login and the
    uninstall, with a report and evidence under artifacts/verify/<timestamp>/.

.DESCRIPTION
    Run it in your own desktop session. Every check says which task criterion it closes (-ListChecks). Kinds:
      - Auto: the environment (distribution, desktop, session, Plasma/GNOME versions, the tray host, Secret Service and
        notification server on the session bus, FUSE) and the row of the T-270 matrix it covers; dotnet build and test on
        the host and in the build container (build/linux/ci.sh); the AOT smoke (scripts/aot-smoke.ps1 backs up and
        restores the profile itself); glibc of the release publish; at the end the before/after comparison of the
        watched profile places (tools/profile-snapshot.ps1);
      - Permission: the Secret Service integration tests (the in-memory "session" collection only), the AppImage update
        end-to-end test, the verification AppImage in ~/Applications/LayerPeek-verify and its uninstall;
      - Manual: the first start (menu entry, autostart, tray icon), a notification and its click, "always on top" of the
        mini preview, a real printer and camera, autostart after a real logout and login.
    The verification AppImage (linux.install ... linux.uninstall) moves your LayerPeek folders aside first
    (~/.config|.local/share|.local/state|.cache/LayerPeek, renamed to <folder>.aot-smoke-backup next to them, with the
    journal ~/.local/share/LayerPeek.verify-install-journal.json, the mechanism of scripts/aot-smoke.ps1) and keeps your
    menu entries, icons and autostart file of LayerPeek and the list of your LayerPeek keyring items from before;
    linux.uninstall (also in a later run, e.g. after the logout for linux.autostart-login) has you use Uninstall… of the
    app, checks that nothing is left and restores everything, removing the keyring items the run added. -RestoreOnly
    finishes an interrupted restore.

    Results: PASS (automatic), FAIL, SKIP (with the reason), MANUAL (you confirmed it with y). Exit code 1 when any check
    failed, 2 when the script could not run.

.PARAMETER Unattended
    Never asks anything: Permission and Manual checks are SKIP with the reason. For test runs (also inside dotnet test).

.PARAMETER Only
    Check ids or wildcards to run (comma-separated or an array).

.PARAMETER Skip
    Check ids or wildcards not to run.

.PARAMETER ListChecks
    Lists the checks and exits.

.PARAMETER SelfTest
    Runs the engine with stand-in checks in a temporary folder and validates the check list; works on any OS.

.PARAMETER RestoreOnly
    Only restores what linux.install moved aside (after an interrupted run); starts and stops nothing.

.PARAMETER OutputRoot
    Folder of the run folders; default artifacts/verify in the repository.

.EXAMPLE
    pwsh tools/linux-verify.ps1 -ListChecks
    pwsh tools/linux-verify.ps1
    pwsh tools/linux-verify.ps1 -Unattended
    pwsh tools/linux-verify.ps1 -Only linux.install,linux.first-start
    pwsh tools/linux-verify.ps1 -Only linux.autostart-login,linux.uninstall
#>
#Requires -Version 7.2
[CmdletBinding()]
param(
    [switch] $Unattended,
    [string[]] $Only,
    [string[]] $Skip,
    [switch] $ListChecks,
    [switch] $SelfTest,
    [switch] $RestoreOnly,
    [string] $OutputRoot
)

$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'VerifyTools.psm1') -Force
Import-Module (Join-Path $PSScriptRoot '..' 'scripts' 'ReleaseTools' 'ReleaseTools.psm1') -Force

$script:Repo = [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
$script:DotnetEnv = @{ DOTNET_CLI_UI_LANGUAGE = 'en'; DOTNET_NOLOGO = '1'; DOTNET_CLI_TELEMETRY_OPTOUT = '1' }
$script:Runtime = 'linux-x64'
$script:VerifyFolderName = 'LayerPeek-verify'

function Get-AppVersion { Get-SourceVersion -PropsPath (Join-Path $script:Repo 'Directory.Build.props') }

function Get-XdgBase([string] $Variable, [string[]] $Default) {
    # An XDG base directory: the variable when it holds an absolute path, else its default under the home folder.
    $value = [Environment]::GetEnvironmentVariable($Variable)
    if ($value -and [System.IO.Path]::IsPathFullyQualified($value)) { return $value }
    Join-Path ([Environment]::GetFolderPath('UserProfile')) @Default
}

function Get-LinuxInstallPaths {
    $data = Get-XdgBase 'XDG_DATA_HOME' '.local', 'share'
    $config = Get-XdgBase 'XDG_CONFIG_HOME' '.config'
    $folder = Join-Path ([Environment]::GetFolderPath('UserProfile')) 'Applications' $script:VerifyFolderName
    [pscustomobject]@{
        AppImageFolder = $folder
        AppImage       = Join-Path $folder (Get-LinuxAppImageFileName -Version (Get-AppVersion) -Runtime $script:Runtime)
        Applications   = Join-Path $data 'applications'
        Icons          = Join-Path $data 'icons' 'hicolor'
        Autostart      = Join-Path $config 'autostart' 'LayerPeek.desktop'
        # The folders of the app (AppDataPaths, T-254): data, state (logs), settings and cache.
        Folders        = @(
            (Join-Path $data 'LayerPeek'),
            (Join-Path (Get-XdgBase 'XDG_STATE_HOME' '.local', 'state') 'LayerPeek'),
            (Join-Path $config 'LayerPeek'),
            (Join-Path (Get-XdgBase 'XDG_CACHE_HOME' '.cache') 'LayerPeek'))
        Journal        = Join-Path $data 'LayerPeek.verify-install-journal.json'
        State          = Join-Path $data 'LayerPeek.verify-install-state.json'
    }
}

function Get-LinuxInstallProfile {
    <# .SYNOPSIS The folders linux.install moves aside, in the form of Get-SmokeProfile (Backup-SmokeProfile / Restore-SmokeProfile). #>
    $paths = Get-LinuxInstallPaths
    [pscustomobject]@{ Folders = $paths.Folders; Preferences = @(); Defaults = $null; Journal = $paths.Journal }
}

function Get-LinuxDesktopFiles {
    <# .SYNOPSIS The menu entries, icons and autostart file of LayerPeek that exist now (full paths). #>
    $paths = Get-LinuxInstallPaths
    @(
        if (Test-Path -LiteralPath $paths.Applications) { Get-ChildItem -LiteralPath $paths.Applications -File -Filter 'LayerPeek*.desktop' | ForEach-Object FullName }
        if (Test-Path -LiteralPath $paths.Icons) { Get-ChildItem -LiteralPath $paths.Icons -Recurse -File -Filter 'LayerPeek.*' | ForEach-Object FullName }
        if (Test-Path -LiteralPath $paths.Autostart) { $paths.Autostart }
    ) | Sort-Object
}

function Invoke-Gdbus([string[]] $Arguments) {
    # 'gdbus call --session ...'; the answer as one string, $null on any error (no gdbus, no bus, no such name).
    try { $text = (& gdbus call --session @Arguments 2>$null) -join "`n"; if ($LASTEXITCODE -eq 0) { $text } else { $null } }
    catch { $null }
}

function Test-BusName([string] $Name) {
    ConvertFrom-VerifyGdbusBoolean (Invoke-Gdbus @('--dest', 'org.freedesktop.DBus', '--object-path', '/org/freedesktop/DBus', '--method', 'org.freedesktop.DBus.NameHasOwner', $Name))
}

function Get-BusNameProcess([string] $Name) {
    # The executable name of the process that owns a bus name (/proc/<pid>/cmdline), or $null.
    $answer = Invoke-Gdbus @('--dest', 'org.freedesktop.DBus', '--object-path', '/org/freedesktop/DBus', '--method', 'org.freedesktop.DBus.GetConnectionUnixProcessID', $Name)
    if ("$answer" -notmatch '\(uint32 (\d+),\)') { return $null }
    # The executable of its command line (comm is cut at 15 characters: gnome-keyring-d).
    $cmdline = "/proc/$($Matches[1])/cmdline"
    $first = if (Test-Path -LiteralPath $cmdline) { ([System.IO.File]::ReadAllText($cmdline) -split [char] 0)[0] } else { '' }
    if ($first) { Split-Path -Leaf $first } else { "pid $($Matches[1])" }
}

function Get-LinuxSecretItemPaths {
    <#
    .SYNOPSIS
        The object paths of the Secret Service items of LayerPeek (attribute service=LayerPeek, the items of the app),
        sorted; empty without a running Secret Service (never started through D-Bus activation).
    #>
    if (-not (Test-BusName 'org.freedesktop.secrets')) { return @() }
    $found = Invoke-Gdbus @('--dest', 'org.freedesktop.secrets', '--object-path', '/org/freedesktop/secrets', '--method', 'org.freedesktop.Secret.Service.SearchItems', "{'service': 'LayerPeek'}")
    @([regex]::Matches("$found", "'(/org/freedesktop/secrets/[^']+)'") | ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique)
}

function Remove-LinuxSecretItem([string] $Path) {
    # Item.Delete; an item of a locked collection may ask for a prompt, which this script does not show (left, reported).
    $answer = Invoke-Gdbus @('--dest', 'org.freedesktop.secrets', '--object-path', $Path, '--method', 'org.freedesktop.Secret.Item.Delete')
    "$answer" -match "objectpath '/'"
}

function Get-LinuxEnvironment {
    <# .SYNOPSIS What the report says about this Linux session (T-270 matrix, T-256, T-258, T-259, T-265); only reads. #>
    $osRelease = ConvertFrom-VerifyOsRelease @(if (Test-Path -LiteralPath '/etc/os-release') { Get-Content -LiteralPath '/etc/os-release' })
    $versionOf = {
        param([string] $Command, [string[]] $Arguments)
        if (-not (Get-Command $Command -ErrorAction SilentlyContinue)) { return 'not installed' }
        try { ((& $Command @Arguments 2>$null) | Select-Object -First 1) -join '' } catch { 'unknown' }
    }
    $watcher = Test-BusName 'org.kde.StatusNotifierWatcher'
    $hostRegistered = if ($watcher) {
        ConvertFrom-VerifyGdbusBoolean (Invoke-Gdbus @('--dest', 'org.kde.StatusNotifierWatcher', '--object-path', '/StatusNotifierWatcher', '--method', 'org.freedesktop.DBus.Properties.Get', 'org.kde.StatusNotifierWatcher', 'IsStatusNotifierHostRegistered'))
    }
    $notifications = if (Test-BusName 'org.freedesktop.Notifications') {
        $info = Invoke-Gdbus @('--dest', 'org.freedesktop.Notifications', '--object-path', '/org/freedesktop/Notifications', '--method', 'org.freedesktop.Notifications.GetServerInformation')
        if ("$info" -match "^\('([^']*)', '([^']*)', '([^']*)'") { "$($Matches[1]) $($Matches[3]) ($($Matches[2]))" } else { 'running' }
    }
    $fuse = @('fusermount3', 'fusermount' | ForEach-Object { (Get-Command $_ -ErrorAction SilentlyContinue).Source } | Where-Object { $_ })
    $matrix = Get-VerifyLinuxMatrixRow -OsRelease $osRelease -Desktop "$env:XDG_CURRENT_DESKTOP" -Session "$env:XDG_SESSION_TYPE"
    $environment = [ordered]@{
        Distribution     = if ($osRelease['PRETTY_NAME']) { $osRelease['PRETTY_NAME'] } else { 'unknown' }
        Kernel           = & $versionOf 'uname' @('-r')
        Glibc            = & $versionOf 'ldd' @('--version')
        Desktop          = if ($env:XDG_CURRENT_DESKTOP) { $env:XDG_CURRENT_DESKTOP } else { 'unknown' }
        Session          = if ($env:XDG_SESSION_TYPE) { $env:XDG_SESSION_TYPE } else { 'unknown' }
        Plasma           = & $versionOf 'plasmashell' @('--version')
        KWin             = & $versionOf $(if ($env:XDG_SESSION_TYPE -eq 'x11') { 'kwin_x11' } else { 'kwin_wayland' }) @('--version')
        # The KDE Frameworks version is that of kded (kded6 on Plasma 6, kded5 on Plasma 5).
        Frameworks       = & $versionOf $(if (Get-Command 'kded6' -ErrorAction SilentlyContinue) { 'kded6' } else { 'kded5' }) @('--version')
        Gnome            = & $versionOf 'gnome-shell' @('--version')
        TrayHost         = if ($watcher) { "StatusNotifierWatcher $(Get-BusNameProcess 'org.kde.StatusNotifierWatcher'), host registered: $hostRegistered" } else { 'no StatusNotifierWatcher (no tray icons)' }
        SecretService    = if (Test-BusName 'org.freedesktop.secrets') { "running ($(Get-BusNameProcess 'org.freedesktop.secrets'))" } else { 'not running' }
        Notifications    = if ($notifications) { $notifications } else { 'no notification server' }
        Fuse             = if ($fuse.Count) { "$($fuse -join ', '); /dev/fuse $(if (Test-Path -LiteralPath '/dev/fuse') { 'present' } else { 'missing' })" } else { 'no fusermount3 / fusermount' }
    }
    [pscustomobject]@{ Environment = $environment; Matrix = $matrix }
}

function Invoke-DotnetTest($Context, [string] $Label, [string[]] $Arguments, [hashtable] $Environment = @{}) {
    $variables = $script:DotnetEnv.Clone()
    foreach ($key in $Environment.Keys) { $variables[$key] = $Environment[$key] }
    $result = Invoke-VerifyTool -Context $Context -Label $Label -FilePath 'dotnet' -ArgumentList (@('test') + $Arguments) -Environment $variables -Show
    [pscustomobject]@{ ExitCode = $result.ExitCode; Totals = (Get-VerifyTestTotals $result.Output); Skipped = @(Get-VerifySkippedTests $result.Output) }
}

function Format-Totals($Totals) { "total $($Totals.Total), passed $($Totals.Passed), failed $($Totals.Failed), skipped $($Totals.Skipped)" }

function Invoke-ChildPwsh($Context, [string] $Label, [string[]] $Arguments) {
    $pwsh = @(Get-PwshCommand)
    Invoke-VerifyTool -Context $Context -Label $Label -FilePath $pwsh[0] -ArgumentList (@($pwsh | Select-Object -Skip 1) + @('-NoProfile') + $Arguments) -Environment $script:DotnetEnv -Show
}

function Start-Simulator($Context) {
    if ($Context.Shared.ContainsKey('Simulator')) { return $Context.Shared.Simulator }
    $build = Invoke-VerifyTool -Context $Context -Label 'build-simulator' -FilePath 'dotnet' -ArgumentList @('build', (Join-Path $script:Repo 'tools' 'PrusaSimulator' 'PrusaSimulator.csproj'), '-c', 'Debug') -Environment $script:DotnetEnv
    if ($build.ExitCode -ne 0) { throw 'dotnet build of the PrusaSimulator failed.' }
    $folder = Join-Path $Context.RunFolder 'tmp' "simulator-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
    $null = New-Item -ItemType Directory -Force -Path $folder
    $out = Join-Path $folder 'stdout.txt'
    $empty = Join-Path $folder 'stdin.txt'
    [System.IO.File]::WriteAllText($empty, '')
    $dll = Join-Path $script:Repo 'tools' 'PrusaSimulator' 'bin' 'Debug' 'net11.0' 'PrusaSimulator.dll'
    # Console input from an empty file: the simulator keeps running and never reads the answers meant for this script.
    $process = Start-Process -FilePath 'dotnet' -ArgumentList @("`"$dll`"", '--port', '0', '--camera-port', '0', '--scenario', 'printing') -RedirectStandardOutput $out -RedirectStandardInput $empty -NoNewWindow -PassThru
    Add-VerifyCleanup $Context 'simulator' { param($p) if (-not $p.HasExited) { $p.Kill($true); $p.WaitForExit() } } -State $process
    if (-not (Wait-VerifyCondition -TimeoutSeconds 60 -Condition { (Test-Path -LiteralPath $out) -and (Select-String -LiteralPath $out -Pattern 'Camera:' -Quiet) })) { throw 'The simulator did not start.' }
    $text = Get-Content -LiteralPath $out -Raw
    $simulator = [pscustomobject]@{
        BaseUri  = ([regex]::Match($text, 'Address:\s+(\S+)')).Groups[1].Value
        User     = ([regex]::Match($text, 'User name:\s+(\S+)')).Groups[1].Value
        Password = ([regex]::Match($text, 'Password:\s+(\S+)')).Groups[1].Value
        Camera   = ([regex]::Match($text, 'Camera:\s+(\S+)')).Groups[1].Value
    }
    $Context.Shared.Simulator = $simulator
    $simulator
}

function Set-SimulatorScenario($Simulator, [string] $Scenario) {
    $null = Invoke-RestMethod -Method Post -Uri "$($Simulator.BaseUri.TrimEnd('/'))/_simulator/scenario/$Scenario" -TimeoutSec 10
}

function Get-LayerPeekProcesses { @(Get-Process -Name 'LayerPeek' -ErrorAction SilentlyContinue) }

function Get-ProcessAppImage([System.Diagnostics.Process] $Process) {
    # The APPIMAGE variable of a running process (/proc/<pid>/environ, the user's own processes only), or $null.
    try {
        $bytes = [System.IO.File]::ReadAllBytes("/proc/$($Process.Id)/environ")
        foreach ($entry in [System.Text.Encoding]::UTF8.GetString($bytes).Split([char] 0)) { if ($entry.StartsWith('APPIMAGE=')) { return $entry.Substring(9) } }
    }
    catch { }
    $null
}

function Get-VerifyAppProcess {
    $paths = Get-LinuxInstallPaths
    Get-LayerPeekProcesses | Where-Object { (Get-ProcessAppImage $_) -eq $paths.AppImage } | Sort-Object StartTime | Select-Object -First 1
}

function Wait-NoLayerPeek($Context, [string] $Why) {
    if ((Get-LayerPeekProcesses).Count -eq 0) { return }
    Write-VerifyStep $Context "LayerPeek is running: quit it (tray menu > Quit) $Why." 'Yellow'
    if (-not (Wait-VerifyCondition -TimeoutSeconds 180 -Condition { (Get-LayerPeekProcesses).Count -eq 0 })) { Skip-VerifyCheck 'LayerPeek kept running.' }
}

function Assert-Installed {
    $paths = Get-LinuxInstallPaths
    if (-not (Test-Path -LiteralPath $paths.State)) { Skip-VerifyCheck 'no verification AppImage: run -Only linux.install first.' }
    if (-not (Test-Path -LiteralPath $paths.AppImage)) { throw "The verification install is incomplete: no $($paths.AppImage). Run -Only linux.uninstall to clean up." }
    $paths
}

function Start-VerifyApp($Context) {
    $paths = Assert-Installed
    $running = Get-VerifyAppProcess
    if ($running) { return $running }
    Wait-NoLayerPeek $Context 'so that the verification AppImage starts fresh'
    $null = Start-Process -FilePath $paths.AppImage -PassThru
    if (-not (Wait-VerifyCondition -TimeoutSeconds 60 -Condition { Get-VerifyAppProcess })) { throw "The AppImage $($paths.AppImage) did not start (FUSE? see linux.fuse)." }
    Get-VerifyAppProcess
}

function Backup-LinuxInstall {
    <#
    .SYNOPSIS
        What linux.install keeps before the AppImage runs: the state file (the menu entries, icons and autostart file of
        LayerPeek with their content, the keyring items of LayerPeek), then the folders moved aside (journal).
    #>
    $paths = Get-LinuxInstallPaths
    $state = [ordered]@{
        Installed   = [DateTimeOffset]::Now.ToString('o')
        Files       = @(Get-LinuxDesktopFiles | ForEach-Object { [ordered]@{ Path = $_; Content = [Convert]::ToBase64String([System.IO.File]::ReadAllBytes($_)) } })
        SecretItems = @(Get-LinuxSecretItemPaths)
    }
    $null = New-Item -ItemType Directory -Force -Path (Split-Path -Parent $paths.State)
    [System.IO.File]::WriteAllText($paths.State, ($state | ConvertTo-Json -Depth 4))
    Backup-SmokeProfile -SmokeProfile (Get-LinuxInstallProfile)
}

function Restore-LinuxInstall {
    <#
    .SYNOPSIS
        Puts back what linux.install moved and kept: removes the menu entries, icons and autostart file of the run and
        writes back the ones of before, deletes the keyring items the run added, the verification AppImage folder, and
        moves the folders back (journal). Returns notes.
    #>
    $paths = Get-LinuxInstallPaths
    $notes = [System.Collections.Generic.List[string]]::new()
    if (Test-Path -LiteralPath $paths.State) {
        $state = Get-Content -LiteralPath $paths.State -Raw | ConvertFrom-Json
        $saved = @($state.Files | Where-Object { $_ })
        foreach ($file in @(Get-LinuxDesktopFiles)) {
            if (-not ($saved | Where-Object { $_.Path -ceq $file })) { $notes.Add("removed $file") }
            Remove-Item -LiteralPath $file -Force
        }
        foreach ($file in $saved) {
            $null = New-Item -ItemType Directory -Force -Path (Split-Path -Parent $file.Path)
            [System.IO.File]::WriteAllBytes($file.Path, [Convert]::FromBase64String($file.Content))
        }
        if ($saved.Count) { $notes.Add("put back $($saved.Count) menu entry, icon and autostart file(s) of before") }
        foreach ($item in @(Get-LinuxSecretItemPaths | Where-Object { @($state.SecretItems) -notcontains $_ })) {
            if (Remove-LinuxSecretItem $item) { $notes.Add("removed the keyring item $item") } else { $notes.Add("could not remove the keyring item $item (delete the LayerPeek/… item by hand)") }
        }
        Remove-Item -LiteralPath $paths.State -Force
    }
    if ((Split-Path -Leaf $paths.AppImageFolder) -ceq $script:VerifyFolderName -and (Test-Path -LiteralPath $paths.AppImageFolder)) {
        Remove-Item -LiteralPath $paths.AppImageFolder -Recurse -Force
        $notes.Add("deleted $($paths.AppImageFolder)")
    }
    if (Restore-SmokeProfile -SmokeProfile (Get-LinuxInstallProfile)) { $notes.Add('restored ~/.config, ~/.local/share, ~/.local/state and ~/.cache /LayerPeek') }
    $notes.ToArray()
}

function Get-LeftEntries {
    # Menu entries and autostart of the verification AppImage that are still there (marker = its path).
    $paths = Get-LinuxInstallPaths
    @(foreach ($file in @(Get-LinuxDesktopFiles | Where-Object { $_ -like '*.desktop' })) {
            if ((Get-VerifyDesktopEntryValues ([System.IO.File]::ReadAllText($file)))['X-LayerPeek-AppImage'] -ceq $paths.AppImage) { $file }
        })
}

function Save-ProfileSnapshot([string] $Path) {
    # The functions of tools/profile-snapshot.ps1 (dot-sourced here, in this function's scope only).
    . (Join-Path $PSScriptRoot 'profile-snapshot.ps1')
    Save-ProfileState -Path $Path -State (Get-ProfileState)
}

function Compare-ProfileSnapshot([string] $Path) {
    . (Join-Path $PSScriptRoot 'profile-snapshot.ps1')
    Compare-ProfileState -Before (Read-ProfileState -Path $Path) -After (Get-ProfileState)
}

# ---------------------------------------------------------------------------------------------------------------------
# The checks
# ---------------------------------------------------------------------------------------------------------------------

$checks = @(
    New-VerifyCheck -Id 'linux.environment' -Kind Auto -Title 'environment of this session and its row of the T-270 matrix (distribution, desktop, session, tray host, keyring, notifications)' `
        -Closes 'T-270 (řádek matice M1–M5 × GNOME/KDE × Wayland/X11 a verze prostředí do zprávy)', 'T-258 (krit. „Výsledek na každé distribuci a prostředí matice“: která služba Secret Service běží)', 'T-256 (hostitel StatusNotifierItem v této relaci)' -Action {
        param($c)
        $found = Get-LinuxEnvironment
        $null = Save-VerifyEvidence -Context $c -Name 'environment.txt' -Content (@("Matrix row: $($found.Matrix.Text)") + @($found.Environment.Keys | ForEach-Object { "${_}: $($found.Environment[$_])" }))
        $missing = @(
            if ($found.Environment.TrayHost -like 'no *') { 'no tray host (StatusNotifierWatcher)' }
            if ($found.Environment.SecretService -eq 'not running') { 'no Secret Service' }
            if ($found.Environment.Notifications -like 'no *') { 'no notification server' }
        )
        New-VerifyResult PASS "$($found.Matrix.Text)$(if ($missing.Count) { "; $($missing -join ', ')" }) (environment.txt)."
    }

    New-VerifyCheck -Id 'linux.fuse' -Kind Auto -Title 'FUSE for the AppImage (fusermount3 or fusermount and /dev/fuse)' `
        -Closes 'T-265 (krit. „AppImage se spustí na všech distribucích matice; požadavek FUSE zjištěný pro každou“)' -Action {
        param($c)
        $tools = @('fusermount3', 'fusermount' | ForEach-Object { (Get-Command $_ -ErrorAction SilentlyContinue).Source } | Where-Object { $_ })
        $device = Test-Path -LiteralPath '/dev/fuse'
        $null = Save-VerifyEvidence -Context $c -Name 'fuse.txt' -Content @("tools: $($tools -join ', ')", "/dev/fuse: $device")
        if ($tools.Count -eq 0) { return New-VerifyResult FAIL 'no fusermount3 / fusermount: install fuse3 (or start the AppImage with --appimage-extract-and-run).' }
        if (-not $device) { return New-VerifyResult FAIL '/dev/fuse is missing (no FUSE kernel module): start the AppImage with --appimage-extract-and-run.' }
        New-VerifyResult PASS "$($tools -join ', ') and /dev/fuse present: the AppImage mounts itself."
    }

    New-VerifyCheck -Id 'linux.build' -Kind Auto -Title 'dotnet build Debug and Release on this host without warnings' `
        -Closes 'T-253 (krit. „docs/prerequisites.md má oddíl Linux … postup vede k úspěšnému dotnet build a dotnet test“)' -Action {
        param($c)
        $problems = [System.Collections.Generic.List[string]]::new()
        foreach ($configuration in 'Debug', 'Release') {
            $result = Invoke-VerifyTool -Context $c -Label "build-$($configuration.ToLowerInvariant())" -FilePath 'dotnet' -ArgumentList @('build', (Join-Path $script:Repo 'LayerPeek.slnx'), '-c', $configuration) -Environment $script:DotnetEnv
            $warnings = @(Get-VerifyBuildWarnings $result.Output)
            if ($result.ExitCode -ne 0) { $problems.Add("dotnet build -c $configuration failed (exit code $($result.ExitCode))") }
            elseif ($warnings.Count -gt 0) { $problems.Add("dotnet build -c $configuration has $($warnings.Count) warning(s): $($warnings[0])") }
        }
        if ($problems.Count -gt 0) { return New-VerifyResult FAIL ($problems -join '; ') }
        New-VerifyResult PASS 'Debug and Release: 0 warnings, 0 errors.'
    }

    New-VerifyCheck -Id 'linux.test' -Kind Auto -Title 'full dotnet test on this host without failures' `
        -Closes 'T-253 (krit. „docs/prerequisites.md má oddíl Linux … postup vede k úspěšnému dotnet build a dotnet test“)' -Action {
        param($c)
        $run = Invoke-DotnetTest $c 'dotnet-test' @('--solution', (Join-Path $script:Repo 'LayerPeek.slnx'))
        if (-not $run.Totals) { return New-VerifyResult FAIL "no test results (build failed?), exit code $($run.ExitCode)." }
        $null = Save-VerifyEvidence -Context $c -Name 'skipped.txt' -Content ($run.Skipped | ForEach-Object { "$($_.Name)`n    $($_.Reason)" })
        if ($run.Totals.Failed -gt 0 -or $run.ExitCode -ne 0) { return New-VerifyResult FAIL "$(Format-Totals $run.Totals); exit code $($run.ExitCode)." }
        New-VerifyResult PASS "$(Format-Totals $run.Totals) (skipped tests with reasons in skipped.txt)"
    }

    New-VerifyCheck -Id 'linux.container' -Kind Auto -Title 'build, tests and AOT publish in the build container (build/linux/container.sh, the CI minimum job)' `
        -Closes 'T-253 (krit. „Buildovací kontejner … projdou se stejným výsledkem jako na hostiteli“)', 'T-267 (lokální běh jobu linux-minimum)' -Action {
        param($c)
        # Without an engine there is nothing to check (the test VMs of the matrix have none): SKIP, not FAIL. The
        # container gives the same result on every distribution, so one machine with Podman or Docker covers it.
        $engine = if ($env:LAYERPEEK_CONTAINER_ENGINE) { $env:LAYERPEEK_CONTAINER_ENGINE } else {
            @('podman', 'docker') | Where-Object { Get-Command $_ -CommandType Application -ErrorAction SilentlyContinue } | Select-Object -First 1
        }
        if (-not $engine) { return New-VerifyResult SKIP 'no Podman or Docker on this host (docs/prerequisites.md); the container gives the same result everywhere, run this check on a machine that has one.' }
        $result = Invoke-VerifyTool -Context $c -Label 'container-ci' -FilePath 'bash' -ArgumentList @((Join-Path $script:Repo 'build' 'linux' 'container.sh'), '--', 'bash', 'build/linux/ci.sh', 'minimum') -Environment $script:DotnetEnv -Show
        $glibc = @($result.Output | Where-Object { "$_" -match 'Newest glibc needed' } | Select-Object -Last 1)
        if ($result.ExitCode -ne 0) { return New-VerifyResult FAIL "build/linux/ci.sh minimum failed in the container (exit code $($result.ExitCode)); see container-ci.txt (Podman or Docker, docs/prerequisites.md)." }
        New-VerifyResult PASS "build/linux/ci.sh minimum passed in the container$(if ($glibc) { "; $($glibc[0].ToString().Trim())" })."
    }

    New-VerifyCheck -Id 'linux.aot-smoke' -Kind Auto -Title 'Native AOT publish linux-x64 without warnings and smoke start on this host (scripts/aot-smoke.ps1)' `
        -Closes 'T-264 (krit. „Publikovaná binárka nastartuje na Ubuntu 24.04 i na Arch/CachyOS, smoke test projde“)' -Action {
        param($c)
        $result = Invoke-ChildPwsh $c 'aot-smoke' @('-File', (Join-Path $script:Repo 'scripts' 'aot-smoke.ps1'), '-Runtime', $script:Runtime)
        $warnings = @(Get-VerifyBuildWarnings $result.Output)
        if ($result.ExitCode -ne 0) { return New-VerifyResult FAIL "aot-smoke.ps1 failed (exit code $($result.ExitCode)); needs clang and lld (docs/prerequisites.md)." }
        if ($warnings.Count -gt 0) { return New-VerifyResult FAIL "the AOT publish has $($warnings.Count) warning(s): $($warnings[0])" }
        New-VerifyResult PASS 'published without warnings; the AOT executable kept running; profile restored by aot-smoke.ps1.'
    }

    New-VerifyCheck -Id 'linux.glibc' -Kind Auto -Title 'the release publish needs at most glibc 2.39 (Ubuntu 24.04)' `
        -Closes 'T-264 (krit. minimální glibc 2.39 publikované binárky)' -Action {
        param($c)
        $folder = Join-Path $script:Repo 'artifacts' 'release' (Get-AppVersion) 'publish' $script:Runtime
        if (-not (Test-Path -LiteralPath $folder)) { Skip-VerifyCheck "no release publish $folder; build it first: pwsh scripts/release-build.ps1 -SkipFeedSignature" }
        $glibc = Get-GlibcRequirementProblems -Directory $folder
        $null = Save-VerifyEvidence -Context $c -Name 'glibc.txt' -Content (@("newest glibc needed: $($glibc.Newest)", "files: $($glibc.Files)") + @($glibc.Problems))
        if ($glibc.Problems.Count -gt 0) { return New-VerifyResult FAIL "$($glibc.Problems[0])$(if ($glibc.Problems.Count -gt 1) { " (+$($glibc.Problems.Count - 1) more, glibc.txt)" })" }
        New-VerifyResult PASS "$($glibc.Files) file(s), newest glibc needed $($glibc.Newest) (at most 2.39)."
    }

    New-VerifyCheck -Id 'linux.keyring' -Kind Permission -Permission 'the Secret Service integration tests write, read, replace and delete test items (prefix LayerPeek.Tests.<run>) in the in-memory "session" collection of your keyring, never in your login keyring' `
        -Title 'the keyring of this desktop through Secret Service (SecretServiceIntegrationTests)' `
        -Closes 'T-258 (krit. „Na Linuxu s GNOME Keyring i KWallet jde heslo tiskárny uložit, přečíst, přepsat a smazat“ na této kombinaci matice)', 'T-258 (krit. „Výsledek na každé distribuci a prostředí matice“)' -Action {
        param($c)
        $run = Invoke-DotnetTest $c 'secret-service' @('--project', (Join-Path $script:Repo 'tests' 'LayerPeek.App.Tests'), '--', '--filter-class', '*SecretServiceIntegrationTests') @{ LAYERPEEK_SECRET_SERVICE_TESTS = '1' }
        if (-not $run.Totals) { return New-VerifyResult FAIL "no test results (build failed?), exit code $($run.ExitCode)." }
        if ($run.Totals.Failed -gt 0 -or $run.ExitCode -ne 0) { return New-VerifyResult FAIL "$(Format-Totals $run.Totals); see secret-service.txt." }
        if ($run.Totals.Passed -eq 0) { Skip-VerifyCheck "the Secret Service tests did not run: $(@($run.Skipped | Select-Object -First 1 | ForEach-Object Reason))" }
        New-VerifyResult PASS "$(Format-Totals $run.Totals); Secret Service: $(Get-BusNameProcess 'org.freedesktop.secrets')."
    }

    New-VerifyCheck -Id 'linux.update-e2e' -Kind Permission -Permission 'the end-to-end test starts two AppImages built from this tree in a temporary folder and updates one through a local test feed (a window may appear for a moment)' `
        -Title 'AppImage update through Velopack on this distribution (LinuxUpdateE2ETests, LAYERPEEK_E2E=1)' `
        -Closes 'T-265 (aktualizace AppImage přes Velopack na této distribuci, testovací feed)' -Action {
        param($c)
        $run = Invoke-DotnetTest $c 'update-e2e' @('--project', (Join-Path $script:Repo 'tests' 'LayerPeek.App.Tests'), '--', '--filter-class', '*LinuxUpdateE2ETests') @{ LAYERPEEK_E2E = '1' }
        if (-not $run.Totals) { return New-VerifyResult FAIL "no test results (build failed?), exit code $($run.ExitCode)." }
        if ($run.Totals.Failed -gt 0 -or $run.ExitCode -ne 0) { return New-VerifyResult FAIL "$(Format-Totals $run.Totals); see update-e2e.txt." }
        if ($run.Totals.Passed -eq 0) { Skip-VerifyCheck "the update test did not run: $(@($run.Skipped | Select-Object -First 1 | ForEach-Object Reason))" }
        New-VerifyResult PASS "$(Format-Totals $run.Totals): the AppImage replaced itself with the new version."
    }

    New-VerifyCheck -Id 'linux.install' -Kind Permission -Permission 'the release AppImage is copied to ~/Applications/LayerPeek-verify and runs with an empty profile (your LayerPeek folders, menu entries and autostart file are moved aside until linux.uninstall)' `
        -Title 'the release AppImage in a folder of your profile (stays for linux.first-start ... linux.uninstall)' `
        -Closes 'T-265 (krit. „AppImage se spustí na všech distribucích matice“, podklad)', 'T-269 (postup instalace z příručky, kapitola 2.3: uložení do ~/Applications a povolení spouštění)' -Action {
        param($c)
        $paths = Get-LinuxInstallPaths
        if (Test-Path -LiteralPath $paths.State) { return New-VerifyResult PASS 'already installed by an earlier run of this script (linux.uninstall removes it).' }
        $version = Get-AppVersion
        $source = Join-Path $script:Repo 'artifacts' 'release' $version 'dist' (Get-LinuxAppImageFileName -Version $version -Runtime $script:Runtime)
        if (-not (Test-Path -LiteralPath $source)) { Skip-VerifyCheck "no AppImage $source; build it first: pwsh scripts/release-build.ps1 -SkipFeedSignature" }
        Wait-NoLayerPeek $c 'before the install'
        Backup-LinuxInstall
        $null = New-Item -ItemType Directory -Force -Path $paths.AppImageFolder
        Copy-Item -LiteralPath $source -Destination $paths.AppImage -Force
        [System.IO.File]::SetUnixFileMode($paths.AppImage, [System.IO.UnixFileMode] '0755')
        New-VerifyResult PASS "copied $version to $($paths.AppImage) (executable); your LayerPeek folders and entries are moved aside. Remove it with -Only linux.uninstall."
    }

    New-VerifyCheck -Id 'linux.first-start' -Kind Manual -Title 'first start: the window "Set up LayerPeek" adds the menu entry and the autostart file; the tray icon and menu work' `
        -Closes 'T-265 (krit. „První spuštění nabídne přidání do nabídky aplikací … v Nastavení jde přidání vrátit“)', 'T-266 (krit. „Zapnutí volby vytvoří platný .desktop soubor“)', 'T-256 (krit. „Ikona se stavem a průběhem a celé menu fungují na všech kombinacích matice“, tato kombinace)' -Action {
        param($c)
        $paths = Assert-Installed
        $menuEntry = Join-Path $paths.Applications 'LayerPeek.desktop'
        $miniEntry = Join-Path $paths.Applications 'LayerPeek.MiniPreview.desktop'
        $null = Start-VerifyApp $c
        Write-VerifyStep $c 'The window "Set up LayerPeek" appears: leave both options ticked and click Apply. Waiting up to 3 minutes for the menu entry and the autostart file.' 'Yellow'
        $written = Wait-VerifyCondition -TimeoutSeconds 180 -Condition { (Test-Path -LiteralPath $menuEntry) -and (Test-Path -LiteralPath $paths.Autostart) }
        $problems = [System.Collections.Generic.List[string]]::new()
        if (-not $written) { $problems.Add('no menu entry and autostart file within 3 minutes') }
        foreach ($entry in @(@($menuEntry, $false), @($miniEntry, $false), @($paths.Autostart, $true))) {
            if (-not (Test-Path -LiteralPath $entry[0])) { $problems.Add("missing $($entry[0])"); continue }
            $text = [System.IO.File]::ReadAllText($entry[0])
            $null = Save-VerifyEvidence -Context $c -Name "$(Split-Path -Leaf (Split-Path -Parent $entry[0]))-$(Split-Path -Leaf $entry[0])" -Content $text
            foreach ($problem in @(Get-VerifyDesktopEntryProblems -Text $text -AppImage $paths.AppImage -Autostart:$entry[1])) { $problems.Add("$(Split-Path -Leaf $entry[0]): $problem") }
        }
        $icons = @(Get-LinuxDesktopFiles | Where-Object { $_ -like "$($paths.Icons)*" })
        $null = Save-VerifyEvidence -Context $c -Name 'icons.txt' -Content $icons
        if ($icons.Count -eq 0) { $problems.Add("no LayerPeek icon under $($paths.Icons)") }
        if (-not (Confirm-VerifyStep $c 'Is the LayerPeek icon in the panel, and does its menu open with all items?')) { $problems.Add('no tray icon or menu (user)') }
        if (-not (Confirm-VerifyStep $c 'Is LayerPeek in the application menu of your desktop with its icon (search for LayerPeek)?')) { $problems.Add('no application menu entry (user)') }
        if ($problems.Count -gt 0) { return New-VerifyResult FAIL ($problems -join '; ') }
        New-VerifyResult MANUAL "menu entries, autostart file and $($icons.Count) icon(s) written for $($paths.AppImage); tray icon, menu and application menu confirmed."
    }

    New-VerifyCheck -Id 'linux.notification' -Kind Manual -Title 'a notification of the simulator printer in the language of the app, and its click opens the printer web' `
        -Closes 'T-259 (krit. „Notifikace všech typů se na prostředích matice zobrazí s textem v jazyce aplikace“, tato kombinace)', 'T-259 (krit. „Klik na notifikaci otevře web tiskárny“)' -Action {
        param($c)
        $null = Start-VerifyApp $c
        $simulator = Start-Simulator $c
        Set-SimulatorScenario $simulator 'printing'
        Write-VerifyStep $c "Add the simulator printer in Settings (tray menu > Add printer…): address $(([uri] $simulator.BaseUri).Authority), user $($simulator.User), password $($simulator.Password) (test values of the simulator, not a secret; the keyring item is removed by linux.uninstall)."
        $null = Read-VerifyText -Context $c -Question 'Press Enter when the printer shows as printing'
        Set-SimulatorScenario $simulator 'paused'
        $shown = Confirm-VerifyStep $c 'The printer is paused now: did a notification "paused" appear, in the language of LayerPeek?'
        $click = $shown -and (Confirm-VerifyStep $c 'Click the notification (or its entry in the notification history): did the printer web open in the browser?')
        Set-SimulatorScenario $simulator 'printing'
        if (-not $shown) { return New-VerifyResult FAIL 'no notification appeared (user).' }
        if (-not $click) { return New-VerifyResult FAIL 'the click did not open the printer web (user).' }
        New-VerifyResult MANUAL 'the notification appeared in the language of the app and its click opened the printer web.'
    }

    New-VerifyCheck -Id 'linux.mini-preview' -Kind Manual -Title 'the mini preview stays on top (KDE: window rule of manual 5.2, GNOME: Alt+Space, X11: the pin button)' `
        -Closes 'T-260 (krit. „Pravidlo okna KWin vždy navrchu ověřené na KDE Plasma 6 i Plasma 5.27 … a popsané pro T-269“)', 'T-269 (postup z příručky, kapitola 5.2)' -Action {
        param($c)
        $null = Start-VerifyApp $c
        $simulator = Start-Simulator $c
        $session = Get-VerifyLinuxMatrixRow -OsRelease ([ordered]@{}) -Desktop "$env:XDG_CURRENT_DESKTOP" -Session "$env:XDG_SESSION_TYPE"
        Write-VerifyStep $c "In Settings > Printers > the simulator printer > Camera: switch the camera on with the address $($simulator.Camera), Save; then in the printer's submenu choose Show camera and switch to the mini preview."
        $how = if ($session.Session -eq 'X11') { 'click the pin button in the mini preview' }
        elseif ($session.Desktop -eq 'KDE') { 'create the window rule of the user manual, chapter 5.2 (Alt+F3 > More Actions > Configure Special Window Settings…, class LayerPeek.MiniPreview, Keep above other windows: Force, Yes)' }
        else { 'press Alt+Space in the mini preview and choose Always on Top' }
        Write-VerifyStep $c "Then $how." 'Yellow'
        if (-not (Confirm-VerifyStep $c 'Does the mini preview stay on top when you click into another window over it?')) { return New-VerifyResult FAIL "the mini preview did not stay on top ($($session.Desktop) $($session.Session), user)." }
        $null = Confirm-VerifyStep $c 'Did the steps of the user manual (chapter 5.2) match what your desktop shows? (n = note the differences in T-270)'
        New-VerifyResult MANUAL "the mini preview stays on top on $($session.Desktop) $($session.Session) ($how)."
    }

    New-VerifyCheck -Id 'linux.real-printer' -Kind Manual -Title 'a real printer and camera: camera window, snapshot, recording, dashcam and timelapse' `
        -Closes 'T-262 (krit. „Okno kamery, náhled v Nastavení, snímek, nahrávání, dashcam a timelapse fungují na Linuxu proti skutečné kameře“)', 'T-263 (rozsah „skutečná kamera tiskárny“)' -Action {
        param($c)
        if (-not (Read-VerifyAnswer -Context $c -Question 'Is a real Prusa printer with a camera reachable from this computer?')) { Skip-VerifyCheck 'no real printer and camera at hand.' }
        $null = Start-VerifyApp $c
        Write-VerifyStep $c 'Add the real printer and its camera in Settings (the password goes to the keyring; linux.uninstall removes the items this run added).'
        $problems = @(
            if (-not (Confirm-VerifyStep $c 'Test camera in Settings shows a snapshot, and the camera window shows the live picture?')) { 'camera window / snapshot' }
            if (-not (Confirm-VerifyStep $c 'Start recording, wait a minute, Stop recording: does Play last recording play it?')) { 'recording' }
            if (-not (Confirm-VerifyStep $c 'With the dashcam on: does Save the last 2 min save a playable file?')) { 'dashcam' }
            if (-not (Confirm-VerifyStep $c 'Start timelapse, wait a few minutes, Stop timelapse: does Play last timelapse play it?')) { 'timelapse' }
        )
        if ($problems.Count -gt 0) { return New-VerifyResult FAIL "does not work with the real camera (user): $($problems -join ', ')." }
        New-VerifyResult MANUAL 'camera window, snapshot, recording, dashcam and timelapse work with the real printer and camera.'
    }

    New-VerifyCheck -Id 'linux.autostart-login' -Kind Manual -Title 'autostart after a real logout and login (the verification AppImage, two runs)' `
        -Closes 'T-266 (krit. „Zapnutí volby vytvoří platný .desktop soubor … po přihlášení se aplikace spustí s ikonou v panelu“)', 'T-256 (autostart dřív než panel: ikona se objeví)' -Action {
        param($c)
        $paths = Assert-Installed
        if (-not (Read-VerifyAnswer -Context $c -Question 'Have you logged out and in since linux.first-start (with Start after I log in on)?')) {
            Write-VerifyStep $c 'Do now: log out and in again; then run: pwsh tools/linux-verify.ps1 -Only linux.autostart-login,linux.uninstall' 'Yellow'
            Skip-VerifyCheck 'pending: log out and in, then run -Only linux.autostart-login again.'
        }
        $problems = @(if (Test-Path -LiteralPath $paths.Autostart) { Get-VerifyDesktopEntryProblems -Text ([System.IO.File]::ReadAllText($paths.Autostart)) -AppImage $paths.AppImage -Autostart } else { "no $($paths.Autostart)" })
        $shell = Get-Process -Name 'plasmashell', 'gnome-shell' -ErrorAction SilentlyContinue | Sort-Object StartTime | Select-Object -First 1
        $app = Get-VerifyAppProcess
        $null = Save-VerifyEvidence -Context $c -Name 'autostart.txt' -Content @("problems: $($problems -join '; ')", "shell: $(if ($shell) { "$($shell.ProcessName) started $($shell.StartTime.ToString('o'))" } else { 'not found' })", "LayerPeek: $(if ($app) { "$($app.Id) started $($app.StartTime.ToString('o'))" } else { 'not running' })")
        if ($problems.Count -gt 0) { return New-VerifyResult FAIL "the autostart file: $($problems -join '; ')" }
        if (-not $app) { return New-VerifyResult FAIL 'the verification AppImage is not running after the login.' }
        if ($shell -and $app.StartTime -lt $shell.StartTime.AddSeconds(-30)) { return New-VerifyResult FAIL 'LayerPeek runs since before the login (not started by autostart).' }
        if (-not (Confirm-VerifyStep $c 'Did the tray icon appear by itself after the login?')) { return New-VerifyResult FAIL 'no tray icon after the login (user).' }
        New-VerifyResult MANUAL "started by the autostart file at the login ($($app.StartTime.ToString('HH:mm:ss'))$(if ($shell) { ", $($shell.ProcessName) $($shell.StartTime.ToString('HH:mm:ss'))" }))."
    }

    New-VerifyCheck -Id 'linux.uninstall' -Kind Permission -Permission 'uninstalling the verification AppImage (Uninstall… of the app) and restoring your LayerPeek folders, menu entries, autostart file and keyring items' `
        -Title 'Uninstall… leaves no menu entry and no autostart file; the profile is restored' `
        -Closes 'T-265 (krit. „Odinstalovat … po smazání souboru nezůstane v nabídce ani autostartu nic“)' -Action {
        param($c)
        $paths = Get-LinuxInstallPaths
        if (-not (Test-Path -LiteralPath $paths.State) -and -not (Test-Path -LiteralPath $paths.Journal)) { Skip-VerifyCheck 'no verification install (linux.install) to remove.' }
        $problems = [System.Collections.Generic.List[string]]::new()
        $button = $false
        if ((Test-Path -LiteralPath $paths.AppImage) -and (Read-VerifyAnswer -Context $c -Question 'Use Uninstall… of the app now (n = the script removes the entries itself)?')) {
            $null = Start-VerifyApp $c
            Write-VerifyStep $c 'In LayerPeek open Settings > Startup and updates > Uninstall… and confirm Uninstall and quit. Waiting up to 3 minutes for LayerPeek to quit.' 'Yellow'
            if (-not (Wait-VerifyCondition -TimeoutSeconds 180 -Condition { -not (Get-VerifyAppProcess) })) { $problems.Add('LayerPeek did not quit after Uninstall…') }
            $left = @(Get-LeftEntries)
            $null = Save-VerifyEvidence -Context $c -Name 'left.txt' -Content $left
            foreach ($item in $left) { $problems.Add("left after Uninstall…: $item") }
            $button = $true
        }
        $running = Get-VerifyAppProcess
        if ($running) { $running | Stop-Process -Force; $null = Wait-VerifyCondition -TimeoutSeconds 30 -Condition { -not (Get-VerifyAppProcess) } }
        $notes = @(Restore-LinuxInstall)
        $null = Save-VerifyEvidence -Context $c -Name 'restore.txt' -Content $notes
        if ($problems.Count -gt 0) { return New-VerifyResult FAIL ($problems -join '; ') }
        if (-not $button) { Skip-VerifyCheck "Uninstall… not tried; the profile was restored by the script ($($notes -join '; '))." }
        New-VerifyResult PASS "Uninstall… left no menu entry and no autostart file; $($notes -join '; ')."
    }

    New-VerifyCheck -Id 'linux.profile-unchanged' -Kind Auto -Final -Title 'the watched places of the user profile are unchanged after the run (tools/profile-snapshot.ps1)' `
        -Closes 'T-268 (kontrola systémových změn na Linuxu: složky XDG, autostart, nabídka aplikací, klíčenka)' -Action {
        param($c)
        $before = $c.Shared.ProfileBefore
        if (Test-Path -LiteralPath (Get-LinuxInstallPaths).State) { Skip-VerifyCheck 'the verification AppImage stays installed (your profile is moved aside until linux.uninstall).' }
        if (-not $before -or -not (Test-Path -LiteralPath $before)) { Skip-VerifyCheck 'no snapshot from the start of the run (the verification install was pending then).' }
        $comparison = Compare-ProfileSnapshot -Path $before
        $null = Save-VerifyEvidence -Context $c -Name 'profile-before.json' -Path $before
        $null = Save-VerifyEvidence -Context $c -Name 'profile-changes.txt' -Content (@($comparison.Changes) + @($comparison.NotChecked | ForEach-Object { "not checked: $_" }))
        Remove-Item -LiteralPath $before -Force
        if ($comparison.Changes.Count -eq 0) { return New-VerifyResult PASS "no change$(if ($comparison.NotChecked.Count) { " (not checked: $($comparison.NotChecked -join ', '))" })." }
        New-VerifyResult FAIL "$($comparison.Changes.Count) change(s): $($comparison.Changes[0]) (profile-changes.txt)"
    }
)

# Test seam (as tools/windows-verify.ps1, T-129; tools/linux-verify.Tests.ps1): a file dot-sourced here may replace the
# checks and the functions that reach the user profile (Get-LinuxInstallPaths, Get-LinuxSecretItemPaths,
# Remove-LinuxSecretItem, Get-LinuxEnvironment, Save-ProfileSnapshot), so that the Pester tests run the real main part of
# this script against a sandbox. Never set in a real run. Only a file inside a temp folder of the tests is loaded.
$script:StandIns = $null
if ($env:LAYERPEEK_VERIFY_STANDINS) {
    $script:StandIns = Resolve-VerifyStandInsPath -Path $env:LAYERPEEK_VERIFY_STANDINS -AllowedRoots @($env:LAYERPEEK_PESTER_TESTS_TEMP, [System.IO.Path]::GetTempPath()) -BasePath (Get-Location).ProviderPath
    if (-not $script:StandIns) {
        Write-Host "LAYERPEEK_VERIFY_STANDINS=$($env:LAYERPEEK_VERIFY_STANDINS) is not inside the temp folder of the tests (LAYERPEEK_PESTER_TESTS_TEMP or $([System.IO.Path]::GetTempPath())): refused, no check was run. Unset the variable for a real verification." -ForegroundColor Red
        exit 2
    }
    Write-Host "STAND-INS: $($script:StandIns) (test run, not a real verification)" -ForegroundColor Yellow
    . $script:StandIns
}

# ---------------------------------------------------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------------------------------------------------

if ($ListChecks) {
    Format-VerifyCheckList -Checks $checks -AsText | Write-Output
    exit 0
}

if ($SelfTest) {
    $problems = @(Invoke-VerifySelfTest -TempRoot ([System.IO.Path]::GetTempPath())) + @(Test-VerifyCheckDefinitions -Checks $checks -TasksRoot (Join-Path $script:Repo 'tasks'))
    foreach ($check in $checks) { if ($check.Id -notlike 'linux.*') { $problems += "The check $($check.Id) is not a linux.* check." } }
    if ($problems.Count -gt 0) {
        Write-Output 'SELF-TEST FAILED:'
        $problems | ForEach-Object { Write-Output "  $_" }
        exit 1
    }
    Write-Output "SELF-TEST PASSED: engine, both modes and $($checks.Count) check definitions."
    exit 0
}

if (-not $IsLinux) {
    Write-Host 'tools/linux-verify.ps1 runs on Linux only (use tools/windows-verify.ps1 on Windows, tools/macos-verify.ps1 on macOS).' -ForegroundColor Red
    exit 2
}

if ($RestoreOnly) {
    $notes = @(Restore-LinuxInstall)
    Write-Host $(if ($notes.Count) { $notes -join "`n" } else { 'Nothing to restore.' })
    exit 0
}

try { $selected = @(Select-VerifyChecks -Checks $checks -Only $Only -Skip $Skip) }
catch { Write-Host $_.Exception.Message -ForegroundColor Red; exit 2 }
if ($selected.Count -eq 0) { Write-Host 'No check selected.' -ForegroundColor Red; exit 2 }

$root = if ($OutputRoot) { $OutputRoot } else { Join-Path $script:Repo 'artifacts' 'verify' }
$runFolder = New-VerifyRunFolder -Root $root
$context = New-VerifyContext -RunFolder $runFolder -Unattended:$Unattended
$found = Get-LinuxEnvironment
Write-Host "LayerPeek Linux verification ($($context.Unattended ? 'unattended' : 'interactive')), $($selected.Count) check(s); $($found.Matrix.Text); report in $runFolder"
$pending = Test-Path -LiteralPath (Get-LinuxInstallPaths).State
if (-not $pending -and ($selected | Where-Object { $_.Id -eq 'linux.profile-unchanged' })) {
    # Outside the repository (profile-snapshot.ps1 refuses a file inside it), as tools/macos-verify.ps1 does.
    $context.Shared.ProfileBefore = Join-Path ([System.IO.Path]::GetTempPath()) "layerpeek-verify-profile-$(Split-Path -Leaf $runFolder).json"
    Save-ProfileSnapshot -Path $context.Shared.ProfileBefore
}

# In the repository: dotnet takes global.json (the SDK and the Microsoft.Testing.Platform runner that knows
# 'dotnet test --solution') from the working folder; started elsewhere (e.g. pwsh ~/LayerPeek/tools/linux-verify.ps1
# from the home folder, found in a test VM, T-277) dotnet test fell back to VSTest and failed with MSB1001.
Push-Location -LiteralPath $script:Repo
try { $results = Invoke-VerifyRun -Checks $selected -Context $context }
finally { Pop-Location }
$info = Get-VerifyRunInfo -RepoRoot $script:Repo -Script 'tools/linux-verify.ps1' -Unattended:$Unattended -Selected @($selected.Id) -StandIns $script:StandIns
$info.MatrixRow = $found.Matrix.Text
$info.Environment = $found.Environment
$report = Write-VerifyReport -Folder $runFolder -Info $info -Results $results
Write-Host ''
Format-VerifySummary -Results $results | ForEach-Object { Write-Host $_ }
Write-Host "Report: $($report.Markdown)"
if (Test-Path -LiteralPath (Get-LinuxInstallPaths).State) {
    Write-Host 'The verification AppImage stays (with your profile moved aside) until: pwsh tools/linux-verify.ps1 -Only linux.uninstall' -ForegroundColor Yellow
}
elseif ($pending) { Write-Host 'The verification AppImage was removed and your profile restored.' }
exit (Get-VerifyExitCode -Results $results)
