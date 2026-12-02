<#
.SYNOPSIS
    Pester 5+ tests of tools/linux-verify.ps1 (T-275): the pure Linux helpers of tools/VerifyTools.psm1 (every OS) and the
    main part of the script with stand-in checks (Linux): interactive answers through standard input, -Unattended, the
    verification install kept between runs, an interruption in the middle of a run and -RestoreOnly.

.DESCRIPTION
    Nothing real changes on the system: the script gets a stand-in file through LAYERPEEK_VERIFY_STANDINS that replaces
    the checks and points the XDG folders, the menu entries, icons, autostart file and the keyring items into a sandbox
    folder. The stand-in checks still use the script's own backup and restore (Backup-LinuxInstall,
    Restore-LinuxInstall), so the restore of -RestoreOnly is the real one.

    Temporary files live in one folder under $env:LAYERPEEK_PESTER_TESTS_TEMP (set by the xUnit wrapper
    tests/LayerPeek.Scripts.Tests) or under the system temp folder; AfterAll deletes it.

.EXAMPLE
    Invoke-Pester tools/linux-verify.Tests.ps1 -Output Detailed
#>
#Requires -Version 7.2

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..' 'scripts' 'ReleaseTools' 'ReleaseTools.psm1') -Force
    Import-Module (Join-Path $PSScriptRoot 'VerifyTools.psm1') -Force

    $base = if ($env:LAYERPEEK_PESTER_TESTS_TEMP) { $env:LAYERPEEK_PESTER_TESTS_TEMP } else { [System.IO.Path]::GetTempPath() }
    $script:TempRoot = Join-Path $base "layerpeek-lv-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
    $null = New-Item -ItemType Directory -Path $script:TempRoot
    $script:Script = Join-Path $PSScriptRoot 'linux-verify.ps1'

    # Dot-sourced by linux-verify.ps1 ($PSScriptRoot = the sandbox). Single-quoted: nothing is expanded here.
    $script:StandIns = @'
$script:Sandbox = $PSScriptRoot

function Get-LinuxInstallPaths {
    $data = Join-Path $script:Sandbox 'share'
    $config = Join-Path $script:Sandbox 'config'
    $folder = Join-Path $script:Sandbox 'Applications' 'LayerPeek-verify'
    [pscustomobject]@{
        AppImageFolder = $folder
        AppImage       = Join-Path $folder 'LayerPeek-1.2.3-linux-x64.AppImage'
        Applications   = Join-Path $data 'applications'
        Icons          = Join-Path $data 'icons' 'hicolor'
        Autostart      = Join-Path $config 'autostart' 'LayerPeek.desktop'
        Folders        = @((Join-Path $data 'LayerPeek'), (Join-Path $script:Sandbox 'state' 'LayerPeek'), (Join-Path $config 'LayerPeek'), (Join-Path $script:Sandbox 'cache' 'LayerPeek'))
        Journal        = Join-Path $data 'LayerPeek.verify-install-journal.json'
        State          = Join-Path $data 'LayerPeek.verify-install-state.json'
    }
}

function Get-LinuxSecretItemPaths {
    $file = Join-Path $script:Sandbox 'keyring.txt'
    @(if (Test-Path -LiteralPath $file) { Get-Content -LiteralPath $file | Where-Object { $_ } | Sort-Object })
}

function Remove-LinuxSecretItem([string] $Path) {
    $left = @(Get-LinuxSecretItemPaths | Where-Object { $_ -cne $Path })
    [System.IO.File]::WriteAllLines((Join-Path $script:Sandbox 'keyring.txt'), [string[]] $left)
    $true
}

function Get-LinuxEnvironment {
    [pscustomobject]@{
        Environment = [ordered]@{ Distribution = 'Stand-in Linux'; Desktop = 'KDE'; Session = 'wayland' }
        Matrix      = [pscustomobject]@{ Row = 'M5'; Desktop = 'KDE'; Session = 'Wayland'; Text = 'M5 KDE Wayland (stand-in)' }
    }
}

function Write-Ran([string] $Id) { [System.IO.File]::AppendAllText((Join-Path $script:Sandbox 'ran.txt'), "$Id`n") }

function Write-File([string] $Path, [string] $Text) {
    $null = New-Item -ItemType Directory -Force -Path (Split-Path -Parent $Path)
    [System.IO.File]::WriteAllText($Path, $Text)
}

$checks = @(
    New-VerifyCheck -Id 'linux.fake-auto' -Kind Auto -Title 'stand-in auto' -Closes 'T-275 stand-in' -Action {
        param($c)
        Write-Ran 'linux.fake-auto'
        $null = Save-VerifyEvidence -Context $c -Name 'auto.txt' -Content 'stand-in evidence'
        New-VerifyResult PASS 'stand-in auto ran'
    }
    New-VerifyCheck -Id 'linux.fake-permission' -Kind Permission -Permission 'a stand-in permission' -Title 'stand-in permission' -Closes 'T-275 stand-in' -Action {
        Write-Ran 'linux.fake-permission'
        New-VerifyResult PASS 'stand-in permission ran'
    }
    New-VerifyCheck -Id 'linux.fake-declined' -Kind Permission -Permission 'a stand-in to decline' -Title 'stand-in declined' -Closes 'T-275 stand-in' -Action {
        Write-Ran 'linux.fake-declined'
        New-VerifyResult PASS 'must not run'
    }
    New-VerifyCheck -Id 'linux.fake-install' -Kind Permission -Permission 'a stand-in install into the sandbox' -Title 'stand-in install' -Closes 'T-275 stand-in' -Action {
        Write-Ran 'linux.fake-install'
        $paths = Get-LinuxInstallPaths
        Backup-LinuxInstall
        # What the AppImage and its first start would leave: the file, its data, menu entries, icons, autostart, a keyring item.
        Write-File $paths.AppImage 'appimage'
        Write-File (Join-Path $paths.Folders[0] 'app-menu-offered') ''
        Write-File (Join-Path $paths.Folders[2] 'settings.json') '{"installed":true}'
        Write-File (Join-Path $paths.Applications 'LayerPeek.desktop') "[Desktop Entry]`nX-LayerPeek-AppImage=$($paths.AppImage)`n"
        Write-File (Join-Path $paths.Applications 'LayerPeek.MiniPreview.desktop') "[Desktop Entry]`nX-LayerPeek-AppImage=$($paths.AppImage)`n"
        Write-File (Join-Path $paths.Icons '64x64' 'apps' 'LayerPeek.png') 'new icon'
        Write-File $paths.Autostart "[Desktop Entry]`nX-LayerPeek-AppImage=$($paths.AppImage)`n"
        [System.IO.File]::AppendAllText((Join-Path $script:Sandbox 'keyring.txt'), "/org/freedesktop/secrets/collection/login/99`n")
        New-VerifyResult PASS 'stand-in installed'
    }
    New-VerifyCheck -Id 'linux.fake-manual' -Kind Manual -Title 'stand-in manual' -Closes 'T-275 stand-in' -Action {
        param($c)
        Write-Ran 'linux.fake-manual'
        if (Confirm-VerifyStep $c 'Did the stand-in tray icon appear?') { return New-VerifyResult MANUAL 'stand-in icon seen' }
        New-VerifyResult FAIL 'no stand-in icon (user).'
    }
    New-VerifyCheck -Id 'linux.fake-interrupt' -Kind Auto -Title 'stand-in interruption (the terminal is closed)' -Closes 'T-275 stand-in' -Action {
        Write-Ran 'linux.fake-interrupt'
        Stop-Process -Id $PID -Force
    }
    New-VerifyCheck -Id 'linux.fake-uninstall' -Kind Permission -Permission 'removing the stand-in install' -Title 'stand-in uninstall' -Closes 'T-275 stand-in' -Action {
        param($c)
        Write-Ran 'linux.fake-uninstall'
        $left = @(Get-LeftEntries)
        $notes = @(Restore-LinuxInstall)
        $null = Save-VerifyEvidence -Context $c -Name 'left.txt' -Content $left
        $null = Save-VerifyEvidence -Context $c -Name 'restore.txt' -Content $notes
        New-VerifyResult PASS "stand-in uninstalled; $($notes -join '; ')."
    }
)
'@

    function New-Sandbox {
        $sandbox = Join-Path $script:TempRoot ([guid]::NewGuid().ToString('N').Substring(0, 8))
        foreach ($folder in @(@('share', 'LayerPeek'), @('config', 'LayerPeek'), @('state', 'LayerPeek', 'logs'), @('share', 'applications'), @('share', 'icons', 'hicolor', '64x64', 'apps'), @('config', 'autostart'), @('out'))) {
            $null = New-Item -ItemType Directory -Force -Path (Join-Path $sandbox @folder)
        }
        # The "user profile" of before: settings, a log, the menu entry and icon of the user's own AppImage, another
        # app's autostart file and icon (never touched), one keyring item of LayerPeek; no cache folder, no autostart of LayerPeek.
        [System.IO.File]::WriteAllText((Join-Path $sandbox 'config' 'LayerPeek' 'settings.json'), '{"user":true}')
        [System.IO.File]::WriteAllText((Join-Path $sandbox 'state' 'LayerPeek' 'logs' 'app.log'), 'user log')
        [System.IO.File]::WriteAllText((Join-Path $sandbox 'share' 'applications' 'LayerPeek.desktop'), "[Desktop Entry]`nX-LayerPeek-AppImage=/home/user/Applications/LayerPeek.AppImage`n")
        [System.IO.File]::WriteAllText((Join-Path $sandbox 'share' 'icons' 'hicolor' '64x64' 'apps' 'LayerPeek.png'), 'user icon')
        [System.IO.File]::WriteAllText((Join-Path $sandbox 'share' 'icons' 'hicolor' '64x64' 'apps' 'other.png'), 'other icon')
        [System.IO.File]::WriteAllText((Join-Path $sandbox 'config' 'autostart' 'other.desktop'), '[Desktop Entry]')
        [System.IO.File]::WriteAllText((Join-Path $sandbox 'keyring.txt'), "/org/freedesktop/secrets/collection/login/1`n")
        [System.IO.File]::WriteAllText((Join-Path $sandbox 'standins.ps1'), $script:StandIns)
        $sandbox
    }

    function Get-ProfileSnapshot([string] $Sandbox) {
        $lines = foreach ($folder in 'share', 'config', 'state', 'cache', 'Applications') {
            $path = Join-Path $Sandbox $folder
            if (-not (Test-Path -LiteralPath $path)) { continue }
            Get-ChildItem -LiteralPath $path -Recurse -Force -File | Sort-Object FullName | ForEach-Object {
                "$([System.IO.Path]::GetRelativePath($Sandbox, $_.FullName))=$([System.IO.File]::ReadAllText($_.FullName))"
            }
        }
        $keyring = @(Get-Content -LiteralPath (Join-Path $Sandbox 'keyring.txt') | Where-Object { $_ } | Sort-Object)
        (@($lines) + @("keyring=$($keyring -join ',')")) -join "`n"
    }

    function Get-Ran([string] $Sandbox) {
        $file = Join-Path $Sandbox 'ran.txt'
        @(if (Test-Path -LiteralPath $file) { Get-Content -LiteralPath $file | Where-Object { $_ } })
    }

    function Invoke-Verify([string] $Sandbox, [string[]] $Arguments, [string[]] $Answers = @()) {
        $command = @(Get-PwshCommand)
        $prefix = @($command | Select-Object -Skip 1)
        $saved = $env:LAYERPEEK_VERIFY_STANDINS
        $env:LAYERPEEK_VERIFY_STANDINS = Join-Path $Sandbox 'standins.ps1'
        try {
            $stdin = if ($Answers.Count -gt 0) { $Answers } else { @('') }
            $output = @($stdin | & $command[0] @prefix -NoProfile -File $script:Script @Arguments -OutputRoot (Join-Path $Sandbox 'out') 2>&1 | ForEach-Object { "$_" })
            $exitCode = $LASTEXITCODE
        }
        finally { $env:LAYERPEEK_VERIFY_STANDINS = $saved }
        $runs = @(Get-ChildItem -LiteralPath (Join-Path $Sandbox 'out') -Directory -ErrorAction SilentlyContinue | Sort-Object Name)
        [pscustomobject]@{ ExitCode = $exitCode; Output = $output; Text = $output -join "`n"; RunFolder = $(if ($runs) { $runs[-1].FullName } else { $null }) }
    }
}

AfterAll {
    if ($script:TempRoot -and (Test-Path -LiteralPath $script:TempRoot)) { Remove-Item -LiteralPath $script:TempRoot -Recurse -Force }
}

Describe 'Linux environment and matrix row (pure)' {
    It 'reads /etc/os-release with quoted and unquoted values' {
        $values = ConvertFrom-VerifyOsRelease @('NAME="Ubuntu"', 'VERSION_ID="24.04"', 'ID=ubuntu', '# comment', 'PRETTY_NAME="Ubuntu 24.04.3 LTS"', 'BROKEN', "ID_LIKE='debian'")
        $values['ID'] | Should -Be 'ubuntu'
        $values['VERSION_ID'] | Should -Be '24.04'
        $values['PRETTY_NAME'] | Should -Be 'Ubuntu 24.04.3 LTS'
        $values['ID_LIKE'] | Should -Be 'debian'
        $values.Contains('BROKEN') | Should -BeFalse
    }
    It 'finds the row <Row> for <Id> <Version> on <Desktop> <Session>' -ForEach @(
        @{ Id = 'ubuntu'; Version = '24.04'; Like = 'debian'; Desktop = 'KDE'; Session = 'wayland'; Row = 'M1'; Text = 'M1 KDE Wayland' }
        @{ Id = 'ubuntu'; Version = '24.04'; Like = 'debian'; Desktop = 'ubuntu:GNOME'; Session = 'x11'; Row = 'M1'; Text = 'M1 GNOME X11' }
        @{ Id = 'ubuntu'; Version = '26.04'; Like = 'debian'; Desktop = 'GNOME'; Session = 'wayland'; Row = 'M2'; Text = 'M2 GNOME Wayland' }
        @{ Id = 'ubuntu'; Version = '26.10'; Like = 'debian'; Desktop = 'KDE'; Session = 'wayland'; Row = 'M3'; Text = 'M3 KDE Wayland' }
        @{ Id = 'debian'; Version = '13'; Like = ''; Desktop = 'GNOME'; Session = 'wayland'; Row = 'M4'; Text = 'M4 GNOME Wayland' }
        @{ Id = 'cachyos'; Version = ''; Like = 'arch'; Desktop = 'KDE'; Session = 'wayland'; Row = 'M5'; Text = 'M5 KDE Wayland' }
        @{ Id = 'endeavouros'; Version = ''; Like = 'arch'; Desktop = 'GNOME'; Session = 'x11'; Row = 'M5'; Text = 'M5 GNOME X11' }
    ) {
        $matrix = Get-VerifyLinuxMatrixRow -OsRelease ([ordered]@{ ID = $Id; VERSION_ID = $Version; ID_LIKE = $Like; PRETTY_NAME = 'Name' }) -Desktop $Desktop -Session $Session
        $matrix.Row | Should -Be $Row
        $matrix.Text | Should -Be "$Text (Name)"
    }
    It 'says when a combination is outside the matrix' {
        (Get-VerifyLinuxMatrixRow -OsRelease ([ordered]@{ ID = 'ubuntu'; VERSION_ID = '22.04'; PRETTY_NAME = 'Ubuntu 22.04' }) -Desktop 'GNOME' -Session 'wayland').Text | Should -Be 'outside the matrix: Ubuntu 22.04, GNOME Wayland'
        (Get-VerifyLinuxMatrixRow -OsRelease ([ordered]@{ ID = 'fedora'; VERSION_ID = '43' }) -Desktop '' -Session '').Row | Should -BeNullOrEmpty
        (Get-VerifyLinuxMatrixRow -OsRelease ([ordered]@{ ID = 'debian'; PRETTY_NAME = 'Debian' }) -Desktop 'XFCE' -Session 'x11').Text | Should -Be 'M4 XFCE X11 (Debian) (the matrix has GNOME and KDE only)'
    }
    It 'reads the boolean answers of gdbus' {
        ConvertFrom-VerifyGdbusBoolean '(true,)' | Should -BeTrue
        ConvertFrom-VerifyGdbusBoolean '(<false>,)' | Should -BeFalse
        ConvertFrom-VerifyGdbusBoolean $null | Should -BeNullOrEmpty
        ConvertFrom-VerifyGdbusBoolean 'Error: GDBus.Error:org.freedesktop.DBus.Error.ServiceUnknown' | Should -BeNullOrEmpty
    }
}

Describe 'Desktop entries of the AppImage (pure, T-266/T-259)' {
    BeforeAll {
        $script:AppImage = '/home/maker/Applications/LayerPeek-verify/LayerPeek-1.2.3-linux-x64.AppImage'
        function New-Entry([string] $AppImage, [string[]] $Extra = @()) {
            (@('[Desktop Entry]', 'Type=Application', 'Name=LayerPeek', "Exec=$(ConvertTo-VerifyDesktopExecArgument $AppImage)", "TryExec=$($AppImage.Replace('\', '\\'))", "X-LayerPeek-AppImage=$AppImage") + $Extra + @('', '[Desktop Action other]', 'Exec=other')) -join "`n"
        }
    }
    It 'quotes Exec as the app does (QuoteExecArgument)' {
        ConvertTo-VerifyDesktopExecArgument '/a b/c.AppImage' | Should -BeExactly '"/a b/c.AppImage"'
        ConvertTo-VerifyDesktopExecArgument '/a"$`b' | Should -BeExactly '"/a\\"\\$\\`b"'
        ConvertTo-VerifyDesktopExecArgument '/a\b%c' | Should -BeExactly '"/a\\\\b%%c"'
    }
    It 'accepts the menu entry and the autostart file the app writes' {
        @(Get-VerifyDesktopEntryProblems -Text (New-Entry $script:AppImage) -AppImage $script:AppImage) | Should -HaveCount 0
        @(Get-VerifyDesktopEntryProblems -Text (New-Entry $script:AppImage @('X-GNOME-Autostart-enabled=true')) -AppImage $script:AppImage -Autostart) | Should -HaveCount 0
    }
    It 'reports an entry of another file, a switched-off autostart and missing keys' {
        @(Get-VerifyDesktopEntryProblems -Text (New-Entry '/old/LayerPeek.AppImage') -AppImage $script:AppImage) | Should -Contain "X-LayerPeek-AppImage=/old/LayerPeek.AppImage, expected $($script:AppImage)"
        $off = @(Get-VerifyDesktopEntryProblems -Text (New-Entry $script:AppImage @('X-GNOME-Autostart-enabled=false', 'Hidden=true')) -AppImage $script:AppImage -Autostart)
        $off | Should -Contain 'Hidden=true (switched off)'
        $off | Should -Contain 'X-GNOME-Autostart-enabled=false, expected true'
        @(Get-VerifyDesktopEntryProblems -Text "[Desktop Entry]`nType=Application" -AppImage $script:AppImage) | Should -Contain 'no Exec'
        @(Get-VerifyDesktopEntryProblems -Text '' -AppImage $script:AppImage) | Should -Be @('no [Desktop Entry] group')
    }
}

Describe 'linux-verify.ps1 on another OS' -Skip:$IsLinux {
    It 'refuses to run its checks with exit code 2' {
        $command = @(Get-PwshCommand)
        $output = @(& $command[0] @($command | Select-Object -Skip 1) -NoProfile -NonInteractive -File $script:Script -Unattended -OutputRoot (Join-Path $script:TempRoot 'out-other') 2>&1 | ForEach-Object { "$_" }) -join "`n"
        $LASTEXITCODE | Should -Be 2
        $output | Should -Match 'runs on Linux only'
    }
}

Describe 'linux-verify.ps1 interactive run (stand-in checks)' -Skip:(-not $IsLinux) {
    It 'asks before Permission and Manual checks, runs only what was allowed and restores the profile in the same run' {
        $sandbox = New-Sandbox
        $before = Get-ProfileSnapshot $sandbox
        # Questions in check order: permission y, declined n, install y, manual n, uninstall y.
        $run = Invoke-Verify $sandbox @('-Skip', 'linux.fake-interrupt') @('y', 'n', 'y', 'n', 'y')

        $run.ExitCode | Should -Be 1 -Because $run.Text
        $run.Text | Should -Match 'LayerPeek Linux verification \(interactive\), 6 check\(s\); M5 KDE Wayland \(stand-in\)'
        Get-Ran $sandbox | Should -Be @('linux.fake-auto', 'linux.fake-permission', 'linux.fake-install', 'linux.fake-manual', 'linux.fake-uninstall')
        $run.Text | Should -Match ([regex]::Escape('Summary: PASS 4, FAIL 1, SKIP 1, MANUAL 0'))
        $run.Text | Should -Not -Match 'The verification AppImage stays'

        $markdown = Get-Content -LiteralPath (Join-Path $run.RunFolder 'report.md') -Raw
        $json = Get-Content -LiteralPath (Join-Path $run.RunFolder 'report.json') -Raw | ConvertFrom-Json
        $json.Run.Script | Should -Be 'tools/linux-verify.ps1'
        $json.Run.MatrixRow | Should -Be 'M5 KDE Wayland (stand-in)'
        $json.Run.Environment.Distribution | Should -Be 'Stand-in Linux'
        $markdown | Should -Match ([regex]::Escape('- Matrix row (T-270): M5 KDE Wayland (stand-in)'))
        $markdown | Should -Match ([regex]::Escape('- Environment: Distribution Stand-in Linux; Desktop KDE; Session wayland'))
        $restore = Get-Content -LiteralPath (Join-Path $run.RunFolder 'evidence' 'linux.fake-uninstall' 'restore.txt')
        $restore | Should -Contain 'removed the keyring item /org/freedesktop/secrets/collection/login/99'
        $restore | Should -Contain 'put back 2 menu entry, icon and autostart file(s) of before'
        # The entries of the verification AppImage, found before the restore.
        @(Get-Content -LiteralPath (Join-Path $run.RunFolder 'evidence' 'linux.fake-uninstall' 'left.txt')) | Should -HaveCount 3
        Get-ProfileSnapshot $sandbox | Should -Be $before
    }

    It 'never asks and never runs Permission or Manual checks with -Unattended' {
        $sandbox = New-Sandbox
        $before = Get-ProfileSnapshot $sandbox
        $run = Invoke-Verify $sandbox @('-Unattended', '-Skip', 'linux.fake-interrupt') @('y', 'y', 'y', 'y', 'y')

        $run.ExitCode | Should -Be 0 -Because $run.Text
        Get-Ran $sandbox | Should -Be @('linux.fake-auto')
        $run.Text | Should -Match ([regex]::Escape('Summary: PASS 1, FAIL 0, SKIP 5, MANUAL 0'))
        $run.Text | Should -Match 'SKIP\s+linux\.fake-permission\s+needs a permission or a system change'
        $run.Text | Should -Match 'SKIP\s+linux\.fake-manual\s+needs a human step or judgement'
        Get-ProfileSnapshot $sandbox | Should -Be $before
    }

    It 'keeps the install between runs and says so, until the uninstall run restores the profile' {
        $sandbox = New-Sandbox
        $before = Get-ProfileSnapshot $sandbox
        $install = Invoke-Verify $sandbox @('-Only', 'linux.fake-install') @('y')
        $install.ExitCode | Should -Be 0 -Because $install.Text
        $install.Text | Should -Match 'The verification AppImage stays \(with your profile moved aside\) until: pwsh tools/linux-verify.ps1 -Only linux.uninstall'

        $uninstall = Invoke-Verify $sandbox @('-Only', 'linux.fake-uninstall') @('y')
        $uninstall.ExitCode | Should -Be 0 -Because $uninstall.Text
        $uninstall.Text | Should -Match 'The verification AppImage was removed and your profile restored\.'
        Get-ProfileSnapshot $sandbox | Should -Be $before
    }

    It 'finishes the restore with -RestoreOnly after a run interrupted in the middle' {
        $sandbox = New-Sandbox
        $before = Get-ProfileSnapshot $sandbox
        $run = Invoke-Verify $sandbox @('-Only', 'linux.fake-install,linux.fake-interrupt,linux.fake-uninstall') @('y', 'y')

        $run.ExitCode | Should -Not -Be 0 -Because $run.Text
        Get-Ran $sandbox | Should -Be @('linux.fake-install', 'linux.fake-interrupt')
        Test-Path -LiteralPath (Join-Path $run.RunFolder 'report.md') | Should -BeFalse
        Test-Path -LiteralPath (Join-Path $sandbox 'share' 'LayerPeek.verify-install-journal.json') | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $sandbox 'config' 'LayerPeek.aot-smoke-backup' 'settings.json') | Should -BeTrue
        Get-ProfileSnapshot $sandbox | Should -Not -Be $before

        $restore = Invoke-Verify $sandbox @('-RestoreOnly')
        $restore.ExitCode | Should -Be 0 -Because $restore.Text
        $restore.Text | Should -Match 'removed the keyring item /org/freedesktop/secrets/collection/login/99'
        $restore.Text | Should -Match 'restored ~/\.config, ~/\.local/share, ~/\.local/state and ~/\.cache /LayerPeek'
        Get-ProfileSnapshot $sandbox | Should -Be $before
        Test-Path -LiteralPath (Join-Path $sandbox 'Applications' 'LayerPeek-verify') | Should -BeFalse

        $again = Invoke-Verify $sandbox @('-RestoreOnly')
        $again.ExitCode | Should -Be 0
        $again.Text | Should -Match 'Nothing to restore\.'
    }
}
