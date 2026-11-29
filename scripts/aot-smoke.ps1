<#
.SYNOPSIS
    Native AOT smoke check: publishes the app, starts the native executable and verifies it keeps running.

.DESCRIPTION
    Catches failures that only show up in the AOT-published binary (e.g. missing compiled XAML),
    which dotnet build / dotnet test cannot detect. Publishes to a temporary directory outside the
    repository; the process and the directory are always cleaned up. With -PublishDir it checks an existing publish
    folder instead (used by scripts/release-build.ps1) and leaves that folder as it is.
    On Windows it also checks that the app created its Start menu shortcut for notifications (T-010)
    and restores the previous shortcut (or removes it) afterwards, and so the registration of its toast activator
    (HKCU\Software\Classes\CLSID\{CLSID}, LocalServer32 = the exe, T-068, T-133).
    The Release exe has no test mode, so it would write into the real data, log and cache folders of the app
    (macOS ~/Library/Application Support/LayerPeek, ~/Library/Logs/LayerPeek and ~/Library/Caches/LayerPeek, Windows
    %APPDATA%\LayerPeek, %LOCALAPPDATA%\LayerPeek\logs and %LOCALAPPDATA%\LayerPeek\cache, T-196; never the FFmpeg build
    cache LayerPeek.Build) and on macOS into what the system keeps under the bundle identifier (T-019:
    ~/Library/Saved Application State/<id>.savedState, ~/Library/Caches/<id>, ~/Library/HTTPStorages/<id> and the defaults
    domains <id> and LayerPeek in ~/Library/Preferences; Linux, T-264: the XDG folders of the app $XDG_DATA_HOME/LayerPeek,
    $XDG_STATE_HOME/LayerPeek with its logs, $XDG_CONFIG_HOME/LayerPeek and $XDG_CACHE_HOME/LayerPeek). Right before the exe starts, the script writes a journal and moves
    the existing folders aside (renamed to <folder>.aot-smoke-backup next to them, T-095) and exports and deletes the
    existing defaults domains (through defaults, never as files: cfprefsd owns them); afterwards it deletes what the exe
    created and moves or imports them back. The app therefore starts with an empty profile and the user's data is never
    touched. After a crash of the script the next run (or -RestoreOnly) finishes the restore first.
    On macOS it also checks that the app runs without a Dock icon (LaunchServices type UIElement, T-019), and when the exe
    is the one inside LayerPeek.app (-PublishDir <app>/Contents/MacOS), it removes the LaunchServices registration of the
    bundle that the start created (only when the bundle was not registered before).
    Toasts the app shows during the run are cleared afterwards only when the notification center provably held no
    toasts of the app before the run and no other instance started meanwhile; otherwise they are left there (the
    user's own toasts are never removed) and a warning is printed. Refuses to run while LayerPeek is already running.
    With -CleanEnvironment (macOS, T-217) the exe starts without the developer's environment (env -i: only HOME, the
    system PATH and TMPDIR; no DOTNET_ROOT, DOTNET_*, DYLD_* or Homebrew), and its output and log must report no native
    library that failed to load (FFmpeg, Avalonia, SkiaSharp).
    macOS: run it with an awake display (e.g. under caffeinate -d -u, which only keeps the display awake). While every
    display sleeps the app waits for one before its UI starts (T-096), so the run would check only that wait, not the UI.

.PARAMETER Runtime
    Runtime identifier (win-x64, win-arm64, osx-arm64, linux-x64). Defaults to the current OS/architecture. Windows RIDs that are
    not released (e.g. win-x86) are refused. win-arm64 runs on a Windows ARM64 device only (T-227): on Windows x64 the
    script says so and publishes and starts nothing (Windows on x64 cannot run ARM64 binaries); release-build.ps1 then
    records the smoke test of win-arm64 as not verified by running.

.PARAMETER PublishDir
    Existing Native AOT publish folder to check instead of publishing. The folder is not modified or deleted
    (the app's output is captured in a separate temporary folder).

.PARAMETER Seconds
    How long the app must stay alive after start. Default 10.

.PARAMETER CleanEnvironment
    macOS only (T-217): starts the exe through /usr/bin/env -i with only HOME, PATH=/usr/bin:/bin:/usr/sbin:/sbin and
    TMPDIR, as on a Mac without Homebrew and the .NET SDK, and fails when its output or the log it wrote reports a native
    library that failed to load. Used by tools/macos-verify.ps1 (mac.release-bundle) on the app copied from the .dmg.

.PARAMETER SkipShellIntegration
    For automated tests of this script only (scripts/ReleaseTools/ReleaseTools.Tests.ps1): skips the running-instance
    check, the Start menu shortcut check and its backup/restore, and the toast history handling, so that nothing of the
    real user profile is read or changed. Requires -ProfileRoot. A real smoke check must not use it.

.PARAMETER RestoreOnly
    Only finishes the restore of an interrupted smoke run (moves the backed up data and log folders back, deletes what
    the exe created); publishes and starts nothing.

.PARAMETER ProfileRoot
    For automated tests of this script only: a stand-in profile folder whose data/LayerPeek and logs/LayerPeek take the
    place of the real data and log folders of the app.

.EXAMPLE
    pwsh scripts/aot-smoke.ps1
    pwsh scripts/aot-smoke.ps1 -Runtime osx-arm64 -Seconds 15
    pwsh scripts/aot-smoke.ps1 -PublishDir artifacts/release/0.1.0/publish/win-x64
    pwsh scripts/aot-smoke.ps1 -PublishDir /tmp/copy/LayerPeek.app/Contents/MacOS -CleanEnvironment
    pwsh scripts/aot-smoke.ps1 -RestoreOnly
#>
#Requires -Version 7.2
[CmdletBinding()]
param(
    [string] $Runtime,
    [string] $PublishDir,
    [ValidateRange(1, 600)] [int] $Seconds = 10,
    [switch] $CleanEnvironment,
    [switch] $SkipShellIntegration,
    [switch] $RestoreOnly,
    [string] $ProfileRoot
)

$ErrorActionPreference = 'Stop'
# Arguments of every smoke start of the app (T-020): skip the notification center of macOS for this run.
$SmokeAppArguments = @('--layerpeek-smoke-skip-notification-center')

if (-not $Runtime) {
    $os = if ($IsWindows) { 'win' } elseif ($IsMacOS) { 'osx' } elseif ($IsLinux) { 'linux' } else { throw 'Unsupported OS; pass -Runtime explicitly.' }
    $arch = [System.Runtime.InteropServices.RuntimeInformation]::OSArchitecture.ToString().ToLowerInvariant()
    $Runtime = "$os-$arch"
}

# A running instance of the app (there is no single-instance guard) would share the Start menu shortcut and the
# notification history with the smoke run, and its toasts could be cleared below: refuse instead.
if (-not $SkipShellIntegration -and (Get-Process -Name 'LayerPeek' -ErrorAction SilentlyContinue)) {
    Write-Host 'AOT smoke check NOT RUN: LayerPeek is already running. Quit it and run the check again.' -ForegroundColor Red
    exit 1
}
if ($CleanEnvironment -and -not $IsMacOS) {
    Write-Host 'AOT smoke check NOT RUN: -CleanEnvironment is for macOS only.' -ForegroundColor Red
    exit 1
}
# The tests of this script must never move the real data of the app.
if ($SkipShellIntegration -and -not $ProfileRoot) {
    Write-Host 'AOT smoke check NOT RUN: -SkipShellIntegration (tests) needs a stand-in -ProfileRoot.' -ForegroundColor Red
    exit 1
}

Import-Module (Join-Path $PSScriptRoot 'ReleaseTools' 'ReleaseTools.psm1') -Force
# The data, log and cache folders of the app: moved aside while the Release exe (no test mode) runs, then moved back.
$smokeProfile = Get-SmokeProfile -ProfileRoot $ProfileRoot
try {
    if (Restore-SmokeProfile -SmokeProfile $smokeProfile) {
        Write-Host 'Restored the data, log and cache folders of the app (and its macOS preferences, saved state and caches) from an interrupted smoke run.' -ForegroundColor Yellow
    }
    elseif ($RestoreOnly) {
        Write-Host 'Nothing to restore: no interrupted smoke run.'
    }
}
catch {
    Write-Host "AOT smoke check NOT RUN: the folders of an interrupted smoke run could not be restored: $_" -ForegroundColor Red
    exit 1
}
if ($RestoreOnly) { exit 0 }
# Windows: only the released RIDs (win-x64, win-arm64 since T-226); macOS RIDs are not restricted here.
$windowsRuntimes = @((Get-ReleaseRuntimeConfig).GetEnumerator() | Where-Object { $_.Value.Os -eq 'windows' } | ForEach-Object Key)
if ($Runtime -like 'win-*' -and $windowsRuntimes -notcontains $Runtime) {
    Write-Host "AOT smoke check NOT RUN: runtime '$Runtime' is not a released Windows runtime ($($windowsRuntimes -join ', '))." -ForegroundColor Red
    exit 1
}
# T-226: Windows on x64 cannot run ARM64 binaries (only the reverse is emulated), so a win-arm64 build is smoke-tested on
# an ARM64 device (T-227); here nothing is published or started.
if ($Runtime -eq 'win-arm64' -and -not ($IsWindows -and (Get-HostArchitecture) -eq 'arm64')) {
    $hostOs = if ($IsWindows) { 'windows' } elseif ($IsMacOS) { 'macos' } elseif ($IsLinux) { 'linux' } else { 'unknown' }
    $hostArchitecture = Get-HostArchitecture
    $machine = "$hostOs-$hostArchitecture"
    $why = if ($IsWindows) { "Windows on $hostArchitecture cannot run ARM64 binaries" } else { 'win-arm64 binaries run on Windows on ARM64 only' }
    Write-Host "AOT smoke check NOT RUN: runtime 'win-arm64' cannot run on this machine ($machine): $why. Run it on a Windows ARM64 device (T-227)." -ForegroundColor Yellow
    exit 1
}
# Physical path: dotnet restore breaks on symlinked paths (Resolve-PhysicalPath).
$project = Resolve-PhysicalPath (Join-Path $PSScriptRoot '..' 'src' 'LayerPeek.App')
# The smoke run owns (and deletes) only the folders it creates: the temporary publish folder and the log folder.
$ownsPublishDir = -not $PublishDir
$publishFolder = if ($ownsPublishDir) {
    Join-Path ([System.IO.Path]::GetTempPath()) "layerpeek-aot-smoke-$([guid]::NewGuid().ToString('N'))"
}
elseif (Test-Path -LiteralPath $PublishDir -PathType Container) {
    (Resolve-Path -LiteralPath $PublishDir).ProviderPath
}
else {
    Write-Host "AOT smoke check NOT RUN: publish folder not found: $PublishDir" -ForegroundColor Red
    exit 1
}
$logDir = Join-Path ([System.IO.Path]::GetTempPath()) "layerpeek-aot-smoke-log-$([guid]::NewGuid().ToString('N'))"
$exeName = if ($Runtime.StartsWith('win')) { 'LayerPeek.exe' } else { 'LayerPeek' }
$process = $null
$profileMoved = $false
$exitCode = 1
# The app creates its Start menu shortcut for notifications (T-010) pointing to the temporary exe: restore the previous state afterwards.
$shortcut = if ($IsWindows -and -not $SkipShellIntegration) { Join-Path ([Environment]::GetFolderPath('Programs')) 'LayerPeek.lnk' } else { $null }
$shortcutBackup = if ($shortcut -and (Test-Path -LiteralPath $shortcut)) { [System.IO.File]::ReadAllBytes($shortcut) } else { $null }
# Likewise the registration of its toast activator (T-068): the exe writes its own path into LocalServer32, so Windows
# would start the published (or deleted temporary) exe for a click on a toast of the installed app (T-133). Restored
# exactly afterwards; removed when there was none.
$activatorSubKey = if ($IsWindows -and -not $SkipShellIntegration) { Get-ProductionToastActivatorSubKey -AppEnvironmentPath (Join-Path $project 'Composition' 'AppEnvironment.cs') } else { $null }
$activatorBackup = if ($activatorSubKey) { Get-RegistryTreeState -SubKey $activatorSubKey } else { $null }
# Toasts the app shows during the run (it uses the real settings, so e.g. a printer error at start) stay in the
# notification center. Windows PowerShell 5.1 is used because pwsh cannot load WinRT types.
# Returns the number of the app's toasts in the notification center, or $null when it cannot be read reliably
# (then nothing is ever cleared).
function Get-ToastHistoryCount {
    try {
        $lines = @(powershell.exe -NoProfile -NonInteractive -Command '$ErrorActionPreference = ''Stop''; [void][Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType=WindowsRuntime]; @([Windows.UI.Notifications.ToastNotificationManager]::History.GetHistory("LayerPeek")).Count' 2>$null)
        $count = 0
        if ($LASTEXITCODE -eq 0 -and $lines.Count -eq 1 -and [int]::TryParse([string]$lines[0], [ref]$count) -and $count -ge 0) {
            return $count
        }
    }
    catch {
    }
    return $null
}
function Clear-ToastHistory {
    powershell.exe -NoProfile -NonInteractive -Command '$ErrorActionPreference = ''Stop''; [void][Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType=WindowsRuntime]; [Windows.UI.Notifications.ToastNotificationManager]::History.Clear("LayerPeek")' 2>$null | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "clearing the notification history failed with exit code $LASTEXITCODE" }
}
$toastsBefore = if ($IsWindows -and -not $SkipShellIntegration) { Get-ToastHistoryCount } else { $null }
# macOS (T-019): the exe inside LayerPeek.app registers the bundle with LaunchServices when it starts.
$lsregister = '/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister'
$bundle = $null
$bundleWasRegistered = $true
if ($IsMacOS -and -not $SkipShellIntegration -and -not $ownsPublishDir) {
    $contents = Split-Path -Parent (Resolve-Path -LiteralPath $PublishDir -ErrorAction SilentlyContinue).ProviderPath
    if ((Split-Path -Leaf $PublishDir) -ceq 'MacOS' -and $contents -and (Split-Path -Leaf $contents) -ceq 'Contents' -and (Split-Path -Parent $contents).EndsWith('.app')) {
        # LaunchServices records the physical path (e.g. /private/var/folders for a bundle in the temp folder, T-217).
        $bundle = Resolve-PhysicalPath (Split-Path -Parent $contents)
        $bundleWasRegistered = Get-LaunchServicesRegistration -DumpOutput @(& $lsregister -dump 2>$null) -BundlePath $bundle
    }
}

try {
    if ($ownsPublishDir) {
        Write-Host "Publishing $Runtime to $publishFolder ..."
        dotnet publish $project -c Release -r $Runtime -o $publishFolder
        if ($LASTEXITCODE -ne 0) { throw "dotnet publish failed with exit code $LASTEXITCODE." }
    }
    else {
        Write-Host "Checking the existing publish folder $publishFolder ..."
    }

    $exe = Join-Path $publishFolder $exeName
    if (-not (Test-Path -LiteralPath $exe -PathType Leaf)) { throw "Published executable not found: $exe" }
    if ($Runtime -like 'win-*') {
        # T-224: the exe and every DLL are of the RID's architecture (a native file of another one fails only on load).
        $architecture = Get-PublishArchitectureCheck -Directory $publishFolder -Runtime $Runtime
        if ($architecture.Problems.Count -gt 0) { throw "The publish folder does not match $($Runtime): $($architecture.Problems -join ' ')" }
        Write-Host "Architecture: $($architecture.Files.Count) PE file(s), all $($architecture.Expected)."
    }

    # Outside the publish folder, so that an existing (release) publish folder stays unchanged.
    $null = New-Item -ItemType Directory -Path $logDir
    $stdout = Join-Path $logDir 'smoke-stdout.txt'
    $stderr = Join-Path $logDir 'smoke-stderr.txt'
    Write-Host "Starting $exeName, expecting it to run for $Seconds s ..."
    # Last step before the start: the folders stay moved aside as briefly as possible. Set before the call, so that a
    # backup that fails half way is restored too.
    $profileMoved = $true
    Backup-SmokeProfile -SmokeProfile $smokeProfile
    # T-020 (user decision 2026-10-29): the run never opens the notification center of macOS, so nothing lands in the
    # notification settings of the developer (AppEnvironment.SkipNotificationCenterArgument; ignored on Windows).
    if ($CleanEnvironment) {
        # T-217: env -i execs the exe in place (same process id), with nothing of this shell's environment. Start-Process
        # joins the arguments into one command line, so arguments with spaces are quoted.
        $envArguments = Get-SmokeCleanEnvironmentArguments -Executable $exe -Arguments $SmokeAppArguments -HomePath ([Environment]::GetFolderPath('UserProfile')) -TempPath ([System.IO.Path]::GetTempPath())
        $quoted = @($envArguments | ForEach-Object { if ($_ -match '[\s"]') { '"' + $_.Replace('"', '\"') + '"' } else { $_ } })
        Write-Host 'Clean environment: env -i HOME, PATH=/usr/bin:/bin:/usr/sbin:/sbin and TMPDIR only.'
        $process = Start-Process -FilePath '/usr/bin/env' -ArgumentList $quoted -PassThru -RedirectStandardOutput $stdout -RedirectStandardError $stderr
    }
    else {
        $process = Start-Process -FilePath $exe -ArgumentList $SmokeAppArguments -PassThru -RedirectStandardOutput $stdout -RedirectStandardError $stderr
    }

    if ($process.WaitForExit($Seconds * 1000)) {
        $output = (Get-Content $stdout, $stderr -Raw -ErrorAction SilentlyContinue) -join [Environment]::NewLine
        throw "App exited after start with code $($process.ExitCode).$([Environment]::NewLine)$output"
    }

    if ($IsMacOS -and -not $SkipShellIntegration) {
        # T-019: a menu bar app without a Dock icon (LSUIElement in Info.plist, the accessory policy of Avalonia).
        $type = Get-LaunchServicesAppType -ListOutput @(& /usr/bin/lsappinfo list 2>$null) -ProcessId $process.Id
        if ($type -cne 'UIElement') { throw "The app is not an agent app without a Dock icon: LaunchServices type '$type', expected 'UIElement'." }
        Write-Host 'The app runs without a Dock icon (LaunchServices type UIElement).'
    }

    if ($CleanEnvironment) {
        # T-217: stopped first, so that the output and the log are complete; read before the restore deletes the log.
        $process.Kill($true)
        $process.WaitForExit()
        $logFiles = @(Get-ChildItem -LiteralPath $smokeProfile.Folders[1] -Recurse -File -Force -ErrorAction SilentlyContinue | ForEach-Object FullName)
        $lines = @(@($stdout, $stderr) + $logFiles | Where-Object { Test-Path -LiteralPath $_ } | ForEach-Object { Get-Content -LiteralPath $_ })
        $loadErrors = @(Get-SmokeNativeLoadErrors $lines)
        if ($loadErrors.Count -gt 0) { throw "A native library failed to load: $($loadErrors[0])" }
        Write-Host "No native library failed to load (output and $($logFiles.Count) log file(s) of the app checked)."
    }

    if ($shortcut) {
        # Proves the source-generated COM interop (IShellLinkW, IPropertyStore) works in the AOT binary.
        $target = if (Test-Path -LiteralPath $shortcut) { (New-Object -ComObject WScript.Shell).CreateShortcut($shortcut).TargetPath } else { $null }
        if ($target -ne $exe) { throw "Start menu shortcut for notifications was not created for $exe (found: '$target')." }
        Write-Host "Start menu shortcut for notifications points to the published exe."
    }

    Write-Host "AOT smoke check PASSED: app is still running after $Seconds s." -ForegroundColor Green
    $exitCode = 0
}
catch {
    Write-Host "AOT smoke check FAILED: $_" -ForegroundColor Red
    $exitCode = 1
}
finally {
    if ($process -and -not $process.HasExited) {
        $process.Kill($true)
        $process.WaitForExit()
    }
    # Right after the exe ended: nothing writes into the folders any more.
    if ($profileMoved -and $IsMacOS -and -not $ProfileRoot) {
        # T-019: what the exe wrote into its preferences (key names only), before the restore removes it.
        foreach ($preference in $smokeProfile.Preferences) {
            $read = @(& /usr/bin/defaults read $preference.Domain 2>$null)
            if ($LASTEXITCODE -eq 0) { Write-Host "Preferences the app wrote ($($preference.Domain)): $((Get-SmokePreferenceKeys $read) -join ', ')" }
        }
    }
    if ($profileMoved) {
        try {
            $null = Restore-SmokeProfile -SmokeProfile $smokeProfile
        }
        catch {
            Write-Host "The data and log folders of the app were NOT restored: $_ Run 'pwsh scripts/aot-smoke.ps1 -RestoreOnly' (the backup is next to them, *.aot-smoke-backup)." -ForegroundColor Red
            $exitCode = 1
        }
    }
    if ($bundle -and -not $bundleWasRegistered -and $process -and (Get-LaunchServicesRegistration -DumpOutput @(& $lsregister -dump 2>$null) -BundlePath $bundle)) {
        # The registration this start created (the user's LaunchServices database keeps no trace of the smoke run).
        & $lsregister -u $bundle 2>$null
        if (Get-LaunchServicesRegistration -DumpOutput @(& $lsregister -dump 2>$null) -BundlePath $bundle) {
            Write-Host "The LaunchServices registration of $bundle could not be removed (lsregister -u $bundle)." -ForegroundColor Yellow
        }
        else {
            Write-Host "Removed the LaunchServices registration of $bundle that the start created."
        }
    }
    if ($ownsPublishDir -and (Test-Path -LiteralPath $publishFolder)) {
        Remove-Item -LiteralPath $publishFolder -Recurse -Force -ErrorAction SilentlyContinue
    }
    if (Test-Path -LiteralPath $logDir) {
        Remove-Item -LiteralPath $logDir -Recurse -Force -ErrorAction SilentlyContinue
    }
    # Shortcut first: it must be restored even when the toast cleanup below fails.
    if ($shortcut) {
        if ($shortcutBackup) {
            [System.IO.File]::WriteAllBytes($shortcut, $shortcutBackup)
        }
        elseif (Test-Path -LiteralPath $shortcut) {
            Remove-Item -LiteralPath $shortcut -Force -ErrorAction SilentlyContinue
        }
    }
    if ($activatorSubKey) {
        try {
            if ((Format-RegistryTreeState (Get-RegistryTreeState -SubKey $activatorSubKey)) -cne (Format-RegistryTreeState $activatorBackup)) {
                Restore-RegistryTreeState -SubKey $activatorSubKey -State $activatorBackup
                Write-Host "Restored the toast activator registration HKCU\$activatorSubKey ($(if ($null -eq $activatorBackup) { 'removed: there was none' } else { 'as before the run' }))."
            }
        }
        catch {
            Write-Host "The toast activator registration HKCU\$activatorSubKey was NOT restored: $_ Starting the installed LayerPeek once registers it again." -ForegroundColor Red
            $exitCode = 1
        }
    }
    # Toasts are cleared only when the history was known to be empty before the run and no other instance of the app
    # started meanwhile; in every other case they are left alone (the user's own toasts are never removed).
    if ($process -and $IsWindows -and -not $SkipShellIntegration) {
        try {
            if ($toastsBefore -ne 0) {
                $reason = if ($null -eq $toastsBefore) { 'its previous content could not be read' } else { 'it already held toasts of the app' }
                Write-Host "Toasts shown during the smoke run (if any) were left in the notification center: $reason." -ForegroundColor Yellow
            }
            elseif (Get-Process -Name 'LayerPeek' -ErrorAction SilentlyContinue) {
                Write-Host 'Toasts were not cleared: another LayerPeek instance started during the smoke run.' -ForegroundColor Yellow
            }
            else {
                Clear-ToastHistory
            }
        }
        catch {
            Write-Host "Toasts shown during the smoke run were not cleared: $_" -ForegroundColor Yellow
        }
    }
}

exit $exitCode
