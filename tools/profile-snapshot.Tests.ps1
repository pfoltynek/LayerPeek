<#
.SYNOPSIS
    Pester 5+ tests of the before/after check of the user profile (tools/profile-snapshot.ps1, T-095).

.DESCRIPTION
    The script is dot-sourced (its main part does not run) and its functions are tested against stand-in folders in a
    temporary folder and fake outputs of sfltool, security and cmdkey: nothing of the real user profile, the Login Items,
    the Keychain or the Credential Manager is read.

    Temporary files live in one folder under $env:LAYERPEEK_PESTER_TESTS_TEMP (set by the xUnit wrapper
    tests/LayerPeek.Scripts.Tests, which also deletes it after a crash) or under the system temp folder.
    AfterAll deletes the folder.

.EXAMPLE
    Invoke-Pester tools/profile-snapshot.Tests.ps1 -Output Detailed
#>
#Requires -Version 7.2

BeforeAll {
    . (Join-Path $PSScriptRoot 'profile-snapshot.ps1')

    $base = if ($env:LAYERPEEK_PESTER_TESTS_TEMP) { $env:LAYERPEEK_PESTER_TESTS_TEMP } else { [System.IO.Path]::GetTempPath() }
    $script:TempRoot = Join-Path $base "layerpeek-ps-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
    $null = New-Item -ItemType Directory -Path $script:TempRoot

    function New-File([string] $Path, [string] $Content = 'x') {
        $null = New-Item -ItemType Directory -Force -Path (Split-Path -Parent $Path)
        [System.IO.File]::WriteAllText($Path, $Content)
    }

    # A stand-in profile: the data folder exists with a file, the log folder and the launch agents do not.
    function New-StandIn {
        $root = Join-Path $script:TempRoot ([guid]::NewGuid().ToString('N').Substring(0, 8))
        $locations = [ordered]@{
            Data         = Join-Path $root 'Application Support' 'LayerPeek'
            Logs         = Join-Path $root 'Logs' 'LayerPeek'
            LaunchAgents = Join-Path $root 'LaunchAgents'
        }
        New-File (Join-Path $locations.Data 'settings.json') '{"a":1}'
        $locations
    }

    function Read-StandIn([System.Collections.IDictionary] $Locations, [string[]] $Login = @(), [string[]] $Keychain = @()) {
        Get-ProfileState -Locations $Locations -LoginItems { , [string[]] $Login }.GetNewClosure() -LaunchServices { , [string[]] @() } -Credentials { $Keychain }.GetNewClosure()
    }

    function Invoke-Quiet([scriptblock] $Action) {
        $output = & $Action 6>&1
        [pscustomobject]@{ Code = @($output)[-1]; Text = (@($output | Select-Object -SkipLast 1) | Out-String) }
    }
}

AfterAll {
    if ($script:TempRoot -and (Test-Path -LiteralPath $script:TempRoot)) { Remove-Item -LiteralPath $script:TempRoot -Recurse -Force }
}

Describe 'Folder state' {
    It 'tells a missing folder from an empty one' {
        $standIn = New-StandIn
        @(Get-FolderState -Path $standIn.Logs) | Should -BeExactly @('(missing)')
        $null = New-Item -ItemType Directory -Path $standIn.Logs
        @(Get-FolderState -Path $standIn.Logs) | Should -BeExactly @('(exists)')
    }
    It 'lists folders and files with size and SHA-256, sorted, with / as separator' {
        $standIn = New-StandIn
        New-File (Join-Path $standIn.Data 'images' 'a.png') 'png'
        $hash = (Get-FileHash -LiteralPath (Join-Path $standIn.Data 'settings.json') -Algorithm SHA256).Hash.ToLowerInvariant()
        $lines = @(Get-FolderState -Path $standIn.Data)
        $lines[0] | Should -BeExactly '(exists)'
        $lines | Should -Contain 'images/'
        $lines | Should -Contain "settings.json  7  $hash"
        @($lines | Where-Object { $_ -like 'images/a.png  3  *' }).Count | Should -Be 1
    }
    It 'lists a watched file (a Preferences plist) with its size and SHA-256' {
        $standIn = New-StandIn
        $plist = Join-Path (Split-Path -Parent $standIn.Data) 'io.example.app.plist'
        @(Get-FolderState -Path $plist) | Should -BeExactly @('(missing)')
        New-File $plist 'bplist'
        $hash = (Get-FileHash -LiteralPath $plist -Algorithm SHA256).Hash.ToLowerInvariant()
        @(Get-FolderState -Path $plist) | Should -BeExactly @("(file)  6  $hash")
    }
    It 'only reads: the stand-in folder is the same afterwards' {
        $standIn = New-StandIn
        $before = @(Get-ChildItem -LiteralPath $standIn.Data -Recurse -Force | ForEach-Object { "$($_.FullName)|$($_.LastWriteTimeUtc.Ticks)" })
        $null = Read-StandIn $standIn
        @(Get-ChildItem -LiteralPath $standIn.Data -Recurse -Force | ForEach-Object { "$($_.FullName)|$($_.LastWriteTimeUtc.Ticks)" }) | Should -BeExactly $before
        Test-Path -LiteralPath $standIn.Logs | Should -BeFalse
        Test-Path -LiteralPath $standIn.LaunchAgents | Should -BeFalse
    }
}

Describe 'Before/after comparison' {
    It 'reports no change and exit code 0 for the same state' {
        $script:StandIn = New-StandIn
        $file = Join-Path $script:TempRoot "same-$([guid]::NewGuid().ToString('N')).json"
        (Invoke-Quiet { Invoke-Main -Save $file -ReadState { Read-StandIn $script:StandIn } }).Code | Should -Be 0
        $result = Invoke-Quiet { Invoke-Main -Compare $file -ReadState { Read-StandIn $script:StandIn } }
        $result.Code | Should -Be 0
        $result.Text | Should -Match 'No change'
    }
    It 'reports every change with a non-zero exit code: <Name>' -ForEach @(
        @{ Name = 'a new file'; Change = { param($s) New-File (Join-Path $s.Data 'new.txt') }; Expected = 'Data: \+ new\.txt  1  ' }
        @{ Name = 'a changed file'; Change = { param($s) New-File (Join-Path $s.Data 'settings.json') '{"a":2}' }; Expected = 'Data: - settings\.json  7  ' }
        @{ Name = 'a deleted file'; Change = { param($s) Remove-Item -LiteralPath (Join-Path $s.Data 'settings.json') }; Expected = 'Data: - settings\.json' }
        @{ Name = 'a created empty folder'; Change = { param($s) $null = New-Item -ItemType Directory -Path $s.Logs }; Expected = 'Logs: \+ \(exists\)' }
        @{ Name = 'a launch agent'; Change = { param($s) New-File (Join-Path $s.LaunchAgents 'com.example.plist') }; Expected = 'LaunchAgents: \+ com\.example\.plist' }
    ) {
        $script:StandIn = New-StandIn
        $file = Join-Path $script:TempRoot "change-$([guid]::NewGuid().ToString('N')).json"
        $null = Invoke-Quiet { Invoke-Main -Save $file -ReadState { Read-StandIn $script:StandIn } }
        & $Change $script:StandIn
        $result = Invoke-Quiet { Invoke-Main -Compare $file -ReadState { Read-StandIn $script:StandIn } }
        $result.Code | Should -Be 1
        $result.Text | Should -Match $Expected
    }
    It 'reports a new Login Item and a new saved password' {
        $standIn = New-StandIn
        $before = Read-StandIn $standIn
        $after = Read-StandIn $standIn -Login 'URL: file:///Applications/LayerPeek.app/' -Keychain 'LayerPeek/printer-1  x1'
        $changes = (Compare-ProfileState -Before $before -After $after).Changes
        $changes | Should -Contain 'Login Items: + URL: file:///Applications/LayerPeek.app/'
        # The place is named after the OS the test runs on (Credential Manager on Windows, Keychain on macOS).
        $changes | Should -Contain "$(Get-CredentialsPlace): + LayerPeek/printer-1  x1"
    }
    It 'never reports a place that could not be read as a change, but names it' {
        $standIn = New-StandIn
        $before = Get-ProfileState -Locations $standIn -LoginItems { $null } -LaunchServices { , [string[]] @() } -Credentials { @() }
        $after = Read-StandIn $standIn -Login 'LayerPeek'
        $result = Compare-ProfileState -Before $before -After $after
        $result.Changes | Should -BeNullOrEmpty
        $result.NotChecked | Should -BeExactly @('Login Items')
    }
    It 'keeps an empty list apart from "not readable" through the saved file' {
        $standIn = New-StandIn
        $file = Join-Path $script:TempRoot "empty-$([guid]::NewGuid().ToString('N')).json"
        Save-ProfileState -Path $file -State (Get-ProfileState -Locations $standIn -LoginItems { , [string[]] @() } -LaunchServices { , [string[]] @() } -Credentials { @() })
        $read = Read-ProfileState -Path $file
        , $read['Login Items'] | Should -BeOfType [string[]]
        $read['Login Items'].Count | Should -Be 0
        $read[(Get-CredentialsPlace)].Count | Should -Be 0
        (Compare-ProfileState -Before $read -After $read).NotChecked | Should -BeNullOrEmpty
    }
    It 'refuses a snapshot file inside the repository' {
        { Save-ProfileState -Path (Join-Path $script:RepoRoot 'snapshot.json') -State ([ordered]@{}) } | Should -Throw '*outside the repository*'
        Test-Path -LiteralPath (Join-Path $script:RepoRoot 'snapshot.json') | Should -BeFalse
    }
}

Describe 'Places of the bundle identifier (T-019)' {
    It 'reads the bundle identifier of build/macos/Info.plist' {
        Get-BundleIdentifier | Should -Match '^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$'
        $plist = Join-Path $script:TempRoot "info-$([guid]::NewGuid().ToString('N')).plist"
        New-File $plist "<plist><dict><key>CFBundleIdentifier</key>`n  <string>io.example.app</string></dict></plist>"
        Get-BundleIdentifier -PlistPath $plist | Should -BeExactly 'io.example.app'
    }
    It 'watches Preferences, Saved Application State, Caches and HTTPStorages of the bundle identifier on macOS' -Skip:(-not $IsMacOS) {
        $locations = Get-WatchedLocations -HomeDirectory '/Users/u' -BundleIdentifier 'io.example.app'
        $locations['Preferences/io.example.app.plist'] | Should -BeExactly '/Users/u/Library/Preferences/io.example.app.plist'
        $locations['Preferences/LayerPeek.plist'] | Should -BeExactly '/Users/u/Library/Preferences/LayerPeek.plist'
        $locations['Saved Application State/io.example.app.savedState'] | Should -BeExactly '/Users/u/Library/Saved Application State/io.example.app.savedState'
        $locations['Caches/io.example.app'] | Should -BeExactly '/Users/u/Library/Caches/io.example.app'
        $locations['HTTPStorages/io.example.app'] | Should -BeExactly '/Users/u/Library/HTTPStorages/io.example.app'
    }
    It 'keeps only the path, identifier and name lines of LaunchServices that mention LayerPeek, without record ids' {
        $dump = @(
            'bundle id:                  5432'
            'path:                       /Volumes/Data/x/artifacts/release/0.2.0/app/osx-arm64/LayerPeek.app (0x1abc)'
            'name:                       LayerPeek'
            'identifier:                 io.github.pfoltynek.LayerPeek (0x8000)'
            'reg date:                   2026-10-29 10:00:00'
            'path:                       /Applications/Safari.app (0x12)'
        )
        $entries = Get-LaunchServicesEntries -Dump { $dump }.GetNewClosure()
        $entries | Should -BeExactly @(
            'identifier: io.github.pfoltynek.LayerPeek'
            'name: LayerPeek'
            'path: /Volumes/Data/x/artifacts/release/0.2.0/app/osx-arm64/LayerPeek.app')
        $none = Get-LaunchServicesEntries -Dump { 'path: /Applications/Safari.app' }
        $null -eq $none | Should -BeFalse
        $none.Count | Should -Be 0
        $null -eq (Get-LaunchServicesEntries -Dump { }) | Should -BeTrue
    }
    It 'reports a new registration of the app with LaunchServices' {
        $standIn = New-StandIn
        $before = Read-StandIn $standIn
        $after = Get-ProfileState -Locations $standIn -LoginItems { , [string[]] @() } -LaunchServices { , [string[]] @('path: /x/LayerPeek.app') } -Credentials { @() }
        (Compare-ProfileState -Before $before -After $after).Changes | Should -Contain 'LaunchServices: + path: /x/LayerPeek.app'
    }
}

Describe 'System stores (fake outputs)' {
    It 'keeps only the LayerPeek and Prusa service names of the Keychain, with their count' {
        $dump = @(
            'keychain: "/Users/u/Library/Keychains/login.keychain-db"'
            '    "acct"<blob>="maker"'
            '    "svce"<blob>="LayerPeek/printer-1"'
            '    "svce"<blob>="LayerPeek/printer-1"'
            '    "svce"<blob>="Prusa Connect"'
            '    "svce"<blob>="com.example.other"'
            '    "desc"<blob>="LayerPeek secret description"'
        )
        @(Get-MacKeychainServices -DumpKeychain { $dump }.GetNewClosure()) | Should -BeExactly @('LayerPeek/printer-1  x2', 'Prusa Connect  x1')
    }
    It 'treats an sfltool run without authorization as not readable and an empty match as an empty list' {
        Get-MacLoginItems -DumpBtm { } | Should -BeNullOrEmpty
        $null -eq (Get-MacLoginItems -DumpBtm { }) | Should -BeTrue
        $none = Get-MacLoginItems -DumpBtm { '========================', ' #1:', '   Name: Other' }
        $null -eq $none | Should -BeFalse
        $none.Count | Should -Be 0
        @(Get-MacLoginItems -DumpBtm { ' #1:', '   URL: file:///Applications/LayerPeek.app/  ' }) | Should -BeExactly @('URL: file:///Applications/LayerPeek.app/')
    }
    It 'reads the LayerPeek target names of cmdkey in any language' {
        $english = @('Currently stored credentials:', '    Target: LegacyGeneric:target=LayerPeek/printer-1', '    Type: Generic', '    Target: LegacyGeneric:target=other')
        $czech = @('Aktuálně uložená pověření:', '    Cíl: LegacyGeneric:target=LayerPeek/printer-2', '    Uživatel: maker')
        @(Get-WindowsCredentialTargets -ListCredentials { $english }.GetNewClosure()) | Should -BeExactly @('LayerPeek/printer-1')
        @(Get-WindowsCredentialTargets -ListCredentials { $czech }.GetNewClosure()) | Should -BeExactly @('LayerPeek/printer-2')
    }
}

Describe 'Linux places (T-274)' {
    It 'takes an absolute XDG variable and ignores a relative or empty one' {
        $homeDir = '/home/maker'
        Get-XdgBaseDirectory -Variable 'XDG_DATA_HOME' -HomeDirectory $homeDir -GetVariable { '/data' } | Should -Be '/data'
        Get-XdgBaseDirectory -Variable 'XDG_DATA_HOME' -HomeDirectory $homeDir -GetVariable { 'relative/data' } | Should -Be (Join-Path $homeDir '.local' 'share')
        Get-XdgBaseDirectory -Variable 'XDG_CONFIG_HOME' -HomeDirectory $homeDir -GetVariable { $null } | Should -Be (Join-Path $homeDir '.config')
        Get-XdgBaseDirectory -Variable 'XDG_STATE_HOME' -HomeDirectory $homeDir -GetVariable { '' } | Should -Be (Join-Path $homeDir '.local' 'state')
        Get-XdgBaseDirectory -Variable 'XDG_CACHE_HOME' -HomeDirectory $homeDir -GetVariable { $null } | Should -Be (Join-Path $homeDir '.cache')
    }
    It 'watches the XDG folders of LayerPeek, the autostart folder and the menu entries and icons on Linux' -Skip:(-not $IsLinux) {
        $homeDir = Join-Path $script:TempRoot 'home'
        $locations = Get-WatchedLocations -HomeDirectory $homeDir
        $data = Get-XdgBaseDirectory -Variable 'XDG_DATA_HOME' -HomeDirectory $homeDir
        $config = Get-XdgBaseDirectory -Variable 'XDG_CONFIG_HOME' -HomeDirectory $homeDir
        @($locations.Keys) | Should -BeExactly @('$XDG_DATA_HOME/LayerPeek', '$XDG_CONFIG_HOME/LayerPeek', '$XDG_STATE_HOME/LayerPeek', '$XDG_CACHE_HOME/LayerPeek', '$XDG_CONFIG_HOME/autostart', '$XDG_DATA_HOME/applications/LayerPeek*', '$XDG_DATA_HOME/icons/hicolor/**/LayerPeek*')
        $locations['$XDG_DATA_HOME/LayerPeek'] | Should -Be (Join-Path $data 'LayerPeek')
        $locations['$XDG_CONFIG_HOME/autostart'] | Should -Be (Join-Path $config 'autostart')
        $locations['$XDG_DATA_HOME/icons/hicolor/**/LayerPeek*'].Path | Should -Be (Join-Path $data 'icons' 'hicolor')
        $locations['$XDG_DATA_HOME/icons/hicolor/**/LayerPeek*'].Filter | Should -Be 'LayerPeek*'
    }
    It 'lists only the LayerPeek files of a shared folder, in every subfolder' {
        $root = Join-Path $script:TempRoot ([guid]::NewGuid().ToString('N').Substring(0, 8))
        $icons = Join-Path $root 'icons' 'hicolor'
        New-File (Join-Path $icons '16x16' 'apps' 'LayerPeek.png') 'png'
        New-File (Join-Path $icons '16x16' 'apps' 'other-app.png') 'other'
        New-File (Join-Path $icons 'scalable' 'apps' 'LayerPeek.svg') 'svg'
        $location = [pscustomobject]@{ Path = $icons; Filter = 'LayerPeek*' }
        $state = Get-ProfileState -Locations ([ordered]@{ Icons = $location }) -LoginItems $null -LaunchServices $null -Credentials $null
        $state.Icons | Should -HaveCount 3
        $state.Icons[0] | Should -Be '(exists)'
        $state.Icons[1] | Should -BeLike '16x16/apps/LayerPeek.png  3  *'
        $state.Icons[2] | Should -BeLike 'scalable/apps/LayerPeek.svg  3  *'
        @(Get-FolderState -Path (Join-Path $root 'applications') -Filter 'LayerPeek*') | Should -BeExactly @('(missing)')
        # Another app's icon is no change of LayerPeek; a new LayerPeek icon is.
        New-File (Join-Path $icons '32x32' 'apps' 'other-app.png') 'other'
        (Compare-ProfileState -Before $state -After (Get-ProfileState -Locations ([ordered]@{ Icons = $location }) -LoginItems $null -LaunchServices $null -Credentials $null)).Changes | Should -BeNullOrEmpty
        New-File (Join-Path $icons '32x32' 'apps' 'LayerPeek.png') 'png'
        (Compare-ProfileState -Before $state -After (Get-ProfileState -Locations ([ordered]@{ Icons = $location }) -LoginItems $null -LaunchServices $null -Credentials $null)).Changes | Should -HaveCount 1
    }
}

Describe 'Secret Service of Linux (fake gdbus, T-274)' {
    BeforeAll {
        # A stand-in for "gdbus call --session <arguments>": the answers by method (and object path), and every call.
        function New-FakeGdbus([hashtable] $Answers) {
            $calls = [System.Collections.Generic.List[string]]::new()
            $call = {
                param([string[]] $arguments)
                $method = $arguments[[array]::IndexOf($arguments, '--method') + 1]
                $path = $arguments[[array]::IndexOf($arguments, '--object-path') + 1]
                $calls.Add("$method $path")
                if ($Answers.ContainsKey("$method $path")) { return $Answers["$method $path"] }
                $Answers[$method]
            }.GetNewClosure()
            [pscustomobject]@{ Call = $call; Calls = $calls }
        }
    }
    It 'lists the account attributes of the LayerPeek items, sorted, and reads nothing else' {
        $fake = New-FakeGdbus @{
            'org.freedesktop.DBus.NameHasOwner'                                     = '(true,)'
            'org.freedesktop.Secret.Service.SearchItems'                            = "([objectpath '/org/freedesktop/secrets/collection/login/7'], [objectpath '/org/freedesktop/secrets/collection/login/3'])"
            'org.freedesktop.DBus.Properties.Get /org/freedesktop/secrets/collection/login/7' = "(<{'account': 'PRINTER-2/PASSWORD', 'service': 'LayerPeek', 'xdg:schema': 'org.freedesktop.Secret.Generic'}>,)"
            'org.freedesktop.DBus.Properties.Get /org/freedesktop/secrets/collection/login/3' = "(<{'service': 'LayerPeek', 'account': 'PRINTER-1/APIKEY'}>,)"
        }
        @(Get-LinuxSecretServiceItems -Call $fake.Call) | Should -BeExactly @('LayerPeek/PRINTER-1/APIKEY', 'LayerPeek/PRINTER-2/PASSWORD')
        @($fake.Calls | ForEach-Object { ($_ -split ' ')[0] } | Sort-Object -Unique) | Should -BeExactly @('org.freedesktop.DBus.NameHasOwner', 'org.freedesktop.DBus.Properties.Get', 'org.freedesktop.Secret.Service.SearchItems')
    }
    It 'is not readable without a running Secret Service and then never asks it (no D-Bus activation)' {
        $fake = New-FakeGdbus @{ 'org.freedesktop.DBus.NameHasOwner' = '(false,)' }
        $result = @(Get-LinuxSecretServiceItems -Call $fake.Call)
        $result.Count | Should -Be 1
        $result[0] | Should -BeNullOrEmpty
        @($fake.Calls) | Should -BeExactly @('org.freedesktop.DBus.NameHasOwner /org/freedesktop/DBus')
        $broken = @(Get-LinuxSecretServiceItems -Call { throw 'gdbus: not found' })
        $broken.Count | Should -Be 1
    }
    It 'keeps "no LayerPeek item" apart from "not readable" in the state' {
        $none = New-FakeGdbus @{ 'org.freedesktop.DBus.NameHasOwner' = '(true,)'; 'org.freedesktop.Secret.Service.SearchItems' = '(@ao [], @ao [])' }
        $standIn = New-StandIn
        $items = @(Get-LinuxSecretServiceItems -Call $none.Call)
        $empty = Get-ProfileState -Locations $standIn -LoginItems $null -LaunchServices $null -Credentials { $items }.GetNewClosure()
        $unreadable = Get-ProfileState -Locations $standIn -LoginItems $null -LaunchServices $null -Credentials { $null }
        $place = Get-CredentialsPlace
        $null -eq $empty[$place] | Should -BeFalse
        $empty[$place].Count | Should -Be 0
        $null -eq $unreadable[$place] | Should -BeTrue
        (Compare-ProfileState -Before $empty -After $unreadable).NotChecked | Should -Contain $place
    }
    It 'lists an item whose attributes cannot be read by its object path' {
        $fake = New-FakeGdbus @{
            'org.freedesktop.DBus.NameHasOwner'          = '(true,)'
            'org.freedesktop.Secret.Service.SearchItems' = "(@ao [], [objectpath '/org/freedesktop/secrets/collection/login/9'])"
        }
        @(Get-LinuxSecretServiceItems -Call $fake.Call) | Should -BeExactly @('LayerPeek/(attributes not readable) /org/freedesktop/secrets/collection/login/9')
    }
}
