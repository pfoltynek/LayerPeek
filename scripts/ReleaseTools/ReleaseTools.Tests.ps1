<#
.SYNOPSIS
    Pester 5+ tests of the release helpers (scripts/ReleaseTools/ReleaseTools.psm1).

.DESCRIPTION
    Covers the decisions of the release scripts: version source, tag, CHANGELOG.md section, runtime selection, remote
    selection (-Repo), git state checks (dirty tree, missing tag, tag not matching the version, tag missing or different
    on the remote, commit not on main), build marker, checksums, archives (without debug symbols), upload plan and
    publish checks. The git checks run against throw-away repositories: a bare "origin" and clones in a temporary
    folder, with an isolated git configuration. No network, no GitHub, gh is never called.

    Temporary files live in one folder under $env:LAYERPEEK_PESTER_TESTS_TEMP (set by the xUnit wrapper
    tests/LayerPeek.Scripts.Tests, which also deletes it after a crash) or under the system temp folder.
    AfterAll deletes the folder and restores the environment.

.EXAMPLE
    Invoke-Pester scripts/ReleaseTools/ReleaseTools.Tests.ps1 -Output Detailed
#>
#Requires -Version 7.2

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot 'ReleaseTools.psm1') -Force

    $script:RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..' '..')).ProviderPath
    $base = if ($env:LAYERPEEK_PESTER_TESTS_TEMP) { $env:LAYERPEEK_PESTER_TESTS_TEMP } else { [System.IO.Path]::GetTempPath() }
    # Short name: git repositories live below it (Windows path length limit).
    $script:TempRoot = Join-Path $base "layerpeek-rt-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
    $null = New-Item -ItemType Directory -Path $script:TempRoot

    # Git environment isolated from the user's configuration (hooks, signing, default branch); restored in AfterAll.
    $script:GitEnvironment = @{
        GIT_CONFIG_NOSYSTEM = '1'
        GIT_CONFIG_GLOBAL   = (Join-Path $script:TempRoot 'gitconfig')
        GIT_AUTHOR_NAME     = 'Release Tests'
        GIT_AUTHOR_EMAIL    = 'release-tests@example.invalid'
        GIT_COMMITTER_NAME  = 'Release Tests'
        GIT_COMMITTER_EMAIL = 'release-tests@example.invalid'
        GIT_TERMINAL_PROMPT = '0'
    }
    $script:SavedEnvironment = @{}
    foreach ($name in $script:GitEnvironment.Keys) {
        $script:SavedEnvironment[$name] = [Environment]::GetEnvironmentVariable($name)
        [Environment]::SetEnvironmentVariable($name, $script:GitEnvironment[$name])
    }
    [System.IO.File]::WriteAllText($script:GitEnvironment.GIT_CONFIG_GLOBAL, '')

    # Synthetic runtime tables (-Config) for the generic runtime rules, independent of the real table (T-226: win-x64 and
    # win-arm64 on Windows, both uploadable, user decision 2026-11-16; osx-arm64 on macOS).
    $script:TwoWindowsRuntimes = [ordered]@{
        'test-a' = [pscustomobject]@{ Os = 'windows'; Default = $true; Uploadable = $true; BlockedReason = $null }
        'test-b' = [pscustomobject]@{ Os = 'windows'; Default = $true; Uploadable = $true; BlockedReason = $null }
    }
    $script:BlockedRuntimeConfig = [ordered]@{
        'win-x64'      = [pscustomobject]@{ Os = 'windows'; Default = $true; Uploadable = $true; BlockedReason = $null }
        'test-blocked' = [pscustomobject]@{ Os = 'windows'; Default = $false; Uploadable = $false; BlockedReason = 'test only' }
        'osx-arm64'    = [pscustomobject]@{ Os = 'macos'; Default = $true; Uploadable = $true; BlockedReason = $null }
    }

    function New-TempFile {
        param([Parameter(Mandatory)] [string] $Name, [Parameter(Mandatory)] [AllowEmptyString()] [string] $Content)
        $path = Join-Path $script:TempRoot $Name
        $null = New-Item -ItemType Directory -Force -Path (Split-Path -Parent $path)
        [System.IO.File]::WriteAllText($path, $Content, [System.Text.UTF8Encoding]::new($false))
        $path
    }

    function G {
        # git in a test repository; throws on failure. Avoid '-a'/'-m' style flags: PowerShell binds them to parameters.
        param([Parameter(Mandatory)] [string] $Repo, [Parameter(ValueFromRemainingArguments)] [string[]] $Arguments)
        $output = & git -C $Repo @Arguments 2>&1
        if ($LASTEXITCODE -ne 0) { throw "git $($Arguments -join ' ') failed: $output" }
        @($output | ForEach-Object { "$_" })
    }

    function Assert-Problems {
        # Exactly one problem matches each regex pattern, and there are no other problems.
        param([AllowNull()] [AllowEmptyCollection()] [string[]] $Problems, [string[]] $Patterns = @())
        $list = @($Problems | Where-Object { $_ })
        foreach ($pattern in $Patterns) {
            if (@($list | Where-Object { $_ -match $pattern }).Count -ne 1) { throw "Expected one problem matching '$pattern', got: $($list -join ' / ')" }
        }
        $unexpected = @($list | Where-Object { $p = $_; -not ($Patterns | Where-Object { $p -match $_ }) })
        if ($unexpected.Count -gt 0) { throw "Unexpected problems: $($unexpected -join ' / ')" }
    }

    function New-StandInFile([string] $Path, [string] $Content) {
        $null = New-Item -ItemType Directory -Force -Path (Split-Path -Parent $Path)
        [System.IO.File]::WriteAllText($Path, $Content)
    }

    # A minimal PE image (T-224): DOS header ("MZ", e_lfanew at 0x3C), the "PE\0\0" signature and the COFF file header,
    # whose first field is the machine type. Enough for the architecture check, which reads only these fields.
    function New-PeStandIn([string] $Path, [int] $Machine, [int] $HeaderOffset = 0x80) {
        $bytes = [byte[]]::new($HeaderOffset + 24)
        $bytes[0] = 0x4D; $bytes[1] = 0x5A
        [BitConverter]::GetBytes([int] $HeaderOffset).CopyTo($bytes, 0x3C)
        $bytes[$HeaderOffset] = 0x50; $bytes[$HeaderOffset + 1] = 0x45
        [BitConverter]::GetBytes([uint16] $Machine).CopyTo($bytes, $HeaderOffset + 4)
        $null = New-Item -ItemType Directory -Force -Path (Split-Path -Parent $Path)
        [System.IO.File]::WriteAllBytes($Path, $bytes)
    }

    # A stand-in user profile for the AOT smoke check: data (settings, an image) and logs of the app, plus a neighbour
    # folder that must never be touched.
    function New-SmokeStandInProfile {
        $root = Join-Path $script:TempRoot "smoke-profile-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
        New-StandInFile (Join-Path $root 'data' 'LayerPeek' 'settings.json') '{"printers":[]}'
        New-StandInFile (Join-Path $root 'data' 'LayerPeek' 'images' 'a.png') 'png'
        New-StandInFile (Join-Path $root 'logs' 'LayerPeek' 'LayerPeek.log') 'user log'
        New-StandInFile (Join-Path $root 'data' 'Other' 'keep.txt') 'other app'
        # T-019: what macOS keeps under the bundle identifier, and a defaults domain of the app (a file of the stand-in).
        New-StandInFile (Join-Path $root 'state' "$script:StandInBundleId.savedState" 'windows.plist') 'state'
        New-StandInFile (Join-Path $root 'prefs' "$script:StandInBundleId.plist") 'user prefs'
        New-StandInFile (Join-Path $root 'prefs' 'com.example.other.plist') 'other prefs'
        # Like ~/Library/Caches and ~/Library/HTTPStorages, which always exist.
        $null = New-Item -ItemType Directory -Path (Join-Path $root 'caches'), (Join-Path $root 'http')
        # T-196: the FFmpeg build cache next to the cache of the app; never moved or deleted.
        New-StandInFile (Join-Path $root 'caches' 'LayerPeek.Build' 'ffmpeg' 'osx-arm64-key' 'libavcodec.dylib') 'ffmpeg build'
        $root
    }
    # The identifier of build/macos/Info.plist: aot-smoke.ps1 -ProfileRoot uses it too.
    $script:StandInBundleId = Get-MacBundleIdentifier (Join-Path $PSScriptRoot '..' '..' 'build' 'macos' 'Info.plist')

    # Every folder and file below $Root with the content hash: equal before and after = nothing changed.
    function Get-TreeState([string] $Root) {
        $prefix = $Root.TrimEnd([System.IO.Path]::DirectorySeparatorChar).Length + 1
        @(Get-ChildItem -LiteralPath $Root -Recurse -Force | ForEach-Object {
                $relative = $_.FullName.Substring($prefix).Replace('\', '/')
                if ($_.PSIsContainer) { "$relative/" } else { "$relative $((Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash)" }
            } | Sort-Object -CaseSensitive)
    }

    function Assert-ThrowsMatching {
        param([Parameter(Mandatory)] [scriptblock] $Body, [Parameter(Mandatory)] [string] $Pattern)
        $message = $null
        try { & $Body } catch { $message = "$_" }
        if ($null -eq $message) { throw "Did not throw (expected '$Pattern')." }
        if ($message -notmatch $Pattern) { throw "Threw '$message', expected a message matching '$Pattern'." }
    }

    function Copy-With([object] $Source, [hashtable] $Changes) {
        $copy = $Source.PSObject.Copy()
        foreach ($key in $Changes.Keys) { $copy.$key = $Changes[$key] }
        $copy
    }
}

AfterAll {
    foreach ($name in $script:SavedEnvironment.Keys) { [Environment]::SetEnvironmentVariable($name, $script:SavedEnvironment[$name]) }
    if ($script:TempRoot -and (Test-Path -LiteralPath $script:TempRoot)) { Remove-Item -LiteralPath $script:TempRoot -Recurse -Force }
}

Describe 'Version and tag' {
    It 'reads the Version element from Directory.Build.props' {
        $props = New-TempFile 'v1/Directory.Build.props' '<Project><PropertyGroup><Version>0.1.0</Version><Nullable>enable</Nullable></PropertyGroup></Project>'
        Get-SourceVersion $props | Should -BeExactly '0.1.0'
    }
    It 'reads a valid version from the real Directory.Build.props' {
        Test-ReleaseVersion (Get-SourceVersion (Join-Path $script:RepoRoot 'Directory.Build.props')) | Should -BeTrue
    }
    It 'refuses a missing Version element' {
        $props = New-TempFile 'v2/Directory.Build.props' '<Project><PropertyGroup><Nullable>enable</Nullable></PropertyGroup></Project>'
        Assert-ThrowsMatching { Get-SourceVersion $props } 'exactly one <Version>.*found 0'
    }
    It 'refuses two Version elements' {
        $props = New-TempFile 'v3/Directory.Build.props' '<Project><PropertyGroup><Version>0.1.0</Version></PropertyGroup><PropertyGroup><Version>0.2.0</Version></PropertyGroup></Project>'
        Assert-ThrowsMatching { Get-SourceVersion $props } 'found 2'
    }
    It 'refuses the version <_>, which is not X.Y.Z' -ForEach '1.0', '1.0.0-beta', '01.0.0', 'v1.0.0', '1.0.0.0' {
        $props = New-TempFile "v4/$_/Directory.Build.props" "<Project><PropertyGroup><Version>$_</Version></PropertyGroup></Project>"
        Assert-ThrowsMatching { Get-SourceVersion $props } 'not in the form X.Y.Z'
    }
    It 'converts between tag and version' {
        ConvertTo-ReleaseTag '0.1.0' | Should -BeExactly 'v0.1.0'
        Get-VersionFromTag 'v1.12.3' | Should -BeExactly '1.12.3'
    }
    It 'does not read a version from the tag <_>' -ForEach '0.1.0', 'v0.1', 'v0.1.0-rc1', 'release-0.1.0', '' {
        Get-VersionFromTag $_ | Should -BeNullOrEmpty
    }
    It 'marks 0.x as a pre-release and 1.x not' {
        Test-PrereleaseVersion '0.1.0' | Should -BeTrue
        Test-PrereleaseVersion '0.12.3' | Should -BeTrue
        Test-PrereleaseVersion '1.0.0' | Should -BeFalse
        Test-PrereleaseVersion '10.0.0' | Should -BeFalse
    }
}

Describe 'Runtimes' {
    It 'builds win-x64 and win-arm64 on Windows, osx-arm64 on macOS and linux-x64 on Linux by default (T-226, T-255)' {
        Resolve-ReleaseRuntimes -HostOs windows | Should -BeExactly @('win-x64', 'win-arm64')
        Resolve-ReleaseRuntimes -HostOs macos | Should -BeExactly @('osx-arm64')
        Resolve-ReleaseRuntimes -HostOs linux | Should -BeExactly @('linux-x64')
    }
    It 'validates, normalizes and de-duplicates explicit runtimes' {
        Resolve-ReleaseRuntimes -Requested 'win-x64', 'WIN-X64', 'win-x64' -HostOs windows | Should -BeExactly @('win-x64')
        Resolve-ReleaseRuntimes -Requested 'test-b', 'TEST-A', 'test-b' -HostOs windows -Config $script:TwoWindowsRuntimes | Should -BeExactly @('test-b', 'test-a')
    }
    It 'accepts a comma-separated list (pwsh -File passes it as one string)' {
        Resolve-ReleaseRuntimes -Requested 'test-a, test-b' -HostOs windows -Config $script:TwoWindowsRuntimes | Should -BeExactly @('test-a', 'test-b')
    }
    It 'refuses a runtime of the other OS with a clear message' {
        Assert-ThrowsMatching { Resolve-ReleaseRuntimes -Requested 'osx-arm64' -HostOs windows } "'osx-arm64' cannot be built on windows: Native AOT does not compile across operating systems"
        Assert-ThrowsMatching { Resolve-ReleaseRuntimes -Requested 'win-x64' -HostOs macos } 'cannot be built on macos'
        Assert-ThrowsMatching { Resolve-ReleaseRuntimes -Requested 'linux-x64' -HostOs windows } "'linux-x64' cannot be built on windows"
        Assert-ThrowsMatching { Resolve-ReleaseRuntimes -Requested 'osx-arm64' -HostOs linux } "'osx-arm64' cannot be built on linux"
    }
    It 'refuses unknown runtimes (osx-x64 is not released)' {
        Assert-ThrowsMatching { Resolve-ReleaseRuntimes -Requested 'osx-x64' -HostOs macos } "Unknown runtime 'osx-x64'"
        Assert-ThrowsMatching { Resolve-ReleaseRuntimes -Requested 'linux-arm64' -HostOs linux } "Unknown runtime 'linux-arm64'"
    }
    It 'builds win-arm64 on Windows only, alone or with win-x64 (T-226)' {
        Resolve-ReleaseRuntimes -Requested 'win-arm64' -HostOs windows | Should -BeExactly @('win-arm64')
        Resolve-ReleaseRuntimes -Requested 'win-arm64,win-x64' -HostOs windows | Should -BeExactly @('win-arm64', 'win-x64')
        Assert-ThrowsMatching { Resolve-ReleaseRuntimes -Requested 'win-arm64' -HostOs macos } "'win-arm64' cannot be built on macos"
        Assert-ThrowsMatching { Resolve-ReleaseRuntimes -Requested 'win-x86' -HostOs windows } "Unknown runtime 'win-x86'. Released runtimes: win-x64, win-arm64, osx-arm64, linux-x64\."
    }
    It 'releases win-x64, win-arm64 and osx-arm64, all built by default and uploadable (win-arm64 since the user decision 2026-11-16)' {
        $config = Get-ReleaseRuntimeConfig
        @($config.Keys) | Should -BeExactly @('win-x64', 'win-arm64', 'osx-arm64', 'linux-x64')
        foreach ($rid in @($config.Keys | Where-Object { $_ -cne 'linux-x64' })) {
            $config[$rid].Default | Should -BeTrue -Because $rid
            $config[$rid].Uploadable | Should -BeTrue -Because $rid
            $config[$rid].BlockedReason | Should -BeNullOrEmpty -Because $rid
        }
        $config['win-arm64'].Os | Should -BeExactly 'windows'
    }
    It 'builds linux-x64 by default on Linux but never uploads it until the Linux release exists (T-255, T-266)' {
        $linux = (Get-ReleaseRuntimeConfig)['linux-x64']
        $linux.Os | Should -BeExactly 'linux'
        $linux.Default | Should -BeTrue
        $linux.Uploadable | Should -BeFalse
        $linux.BlockedReason | Should -Match 'first Linux release comes only after the whole Linux breakdown T-254 to T-270 and T-274 to T-284'
        @(Get-UploadableReleaseRuntimes -HostOs linux) | Should -BeNullOrEmpty
        Assert-ThrowsMatching { Get-ReleaseBuildRuntimeArguments -Os linux } 'No runtime of linux may be uploaded'
    }
    It 'releases nothing from Linux: release.ps1 and release-upload.ps1 refuse it (T-255)' {
        { Assert-ReleaseHostOs -HostOs windows -Script 'release.ps1' } | Should -Not -Throw
        { Assert-ReleaseHostOs -HostOs macos -Script 'release.ps1' } | Should -Not -Throw
        Assert-ThrowsMatching { Assert-ReleaseHostOs -HostOs linux -Script 'release-upload.ps1' } 'release-upload\.ps1 runs on Windows and macOS only: Linux is not released yet.*T-254 to T-270 and T-274 to T-284.*release-build\.ps1 builds and packs linux-x64'
        foreach ($name in 'release.ps1', 'release-upload.ps1') {
            [System.IO.File]::ReadAllText((Join-Path $script:RepoRoot 'scripts' $name)) | Should -Match ([regex]::Escape("Assert-ReleaseHostOs -HostOs (Get-HostOs) -Script '$name'"))
        }
    }
    It 'lists the RIDs a release build of an OS may upload, and the -Runtime it needs for that (T-226)' {
        Get-UploadableReleaseRuntimes -HostOs windows | Should -BeExactly @('win-x64', 'win-arm64')
        Get-UploadableReleaseRuntimes -HostOs macos | Should -BeExactly @('osx-arm64')
        # Every default RID is uploadable (win-arm64 since 2026-11-16), so the build for the upload is the default build.
        @(Get-ReleaseBuildRuntimeArguments -Os windows) | Should -BeNullOrEmpty
        @(Get-ReleaseBuildRuntimeArguments -Os macos) | Should -BeNullOrEmpty
        @(Get-ReleaseBuildRuntimeArguments -Os windows -Config $script:BlockedRuntimeConfig) | Should -BeNullOrEmpty
        Get-UploadableReleaseRuntimes -HostOs windows -Config $script:TwoWindowsRuntimes | Should -BeExactly @('test-a', 'test-b')
        $partly = [ordered]@{
            'test-a' = [pscustomobject]@{ Os = 'windows'; Default = $true; Uploadable = $true; BlockedReason = $null }
            'test-c' = [pscustomobject]@{ Os = 'windows'; Default = $true; Uploadable = $false; BlockedReason = 'test only' }
            'test-b' = [pscustomobject]@{ Os = 'windows'; Default = $true; Uploadable = $true; BlockedReason = $null }
        }
        # pwsh -File passes the list as one argument.
        Get-ReleaseBuildRuntimeArguments -Os windows -Config $partly | Should -BeExactly @('-Runtime', 'test-a,test-b')
        $none = [ordered]@{ 'test-c' = [pscustomobject]@{ Os = 'windows'; Default = $true; Uploadable = $false; BlockedReason = 'test only' } }
        @(Get-UploadableReleaseRuntimes -HostOs windows -Config $none) | Should -BeNullOrEmpty
        Assert-ThrowsMatching { Get-ReleaseBuildRuntimeArguments -Os windows -Config $none } 'No runtime of windows may be uploaded'
    }
    It 'names the RID of this machine (T-226: the tools of an ARM64 device use win-arm64)' {
        Get-HostRuntime -HostOs windows -HostArchitecture x64 | Should -BeExactly 'win-x64'
        Get-HostRuntime -HostOs windows -HostArchitecture arm64 | Should -BeExactly 'win-arm64'
        Get-HostRuntime -HostOs macos -HostArchitecture arm64 | Should -BeExactly 'osx-arm64'
        Get-HostRuntime -HostOs linux -HostArchitecture x64 | Should -BeExactly 'linux-x64'
        Assert-ThrowsMatching { Get-HostRuntime -HostOs windows -HostArchitecture x86 } 'No runtime for windows x86'
        Get-HostRuntime | Should -BeExactly (Get-HostRuntime -HostOs (Get-HostOs) -HostArchitecture (Get-HostArchitecture))
    }
    It 'smoke-tests only the RID of this OS and architecture' {
        Test-RuntimeRunnable -Runtime win-x64 -HostOs windows -HostArchitecture x64 | Should -BeTrue
        Test-RuntimeRunnable -Runtime win-x64 -HostOs windows -HostArchitecture arm64 | Should -BeFalse
        Test-RuntimeRunnable -Runtime win-arm64 -HostOs windows -HostArchitecture arm64 | Should -BeTrue
        Test-RuntimeRunnable -Runtime win-arm64 -HostOs windows -HostArchitecture x64 | Should -BeFalse
        Test-RuntimeRunnable -Runtime osx-arm64 -HostOs macos -HostArchitecture arm64 | Should -BeTrue
        Test-RuntimeRunnable -Runtime win-x64 -HostOs macos -HostArchitecture x64 | Should -BeFalse
        Test-RuntimeRunnable -Runtime linux-x64 -HostOs linux -HostArchitecture x64 | Should -BeTrue
        Test-RuntimeRunnable -Runtime linux-x64 -HostOs linux -HostArchitecture arm64 | Should -BeFalse
        Test-RuntimeRunnable -Runtime linux-x64 -HostOs windows -HostArchitecture x64 | Should -BeFalse
    }
    It 'builds, tests and publishes Linux in the build container and exports the publish folder (T-255)' {
        $commands = @(Get-LinuxContainerBuildCommands -Version 1.2.3 -Runtimes linux-x64)
        $commands.Count | Should -Be 3
        $commands[0].Arguments | Should -BeExactly @('dotnet', 'build', 'LayerPeek.slnx', '-c', 'Release', '-warnaserror')
        $commands[1].Arguments | Should -BeExactly @('dotnet', 'test', '--solution', 'LayerPeek.slnx', '-c', 'Release', '--no-build')
        $commands[2].Runtime | Should -BeExactly 'linux-x64'
        $commands[2].Arguments[0..3] | Should -BeExactly @('--export', 'artifacts/release/1.2.3/publish/linux-x64', '--', 'bash')
        $commands[2].Arguments[-1] | Should -BeExactly "rm -rf 'artifacts/release/1.2.3/publish/linux-x64' && dotnet publish src/LayerPeek.App/LayerPeek.App.csproj -c Release -r linux-x64 -o 'artifacts/release/1.2.3/publish/linux-x64' -warnaserror"
        $script = [System.IO.File]::ReadAllText((Join-Path $script:RepoRoot 'scripts' 'release-build.ps1'))
        $script | Should -Match ([regex]::Escape('Get-LinuxContainerBuildCommands -Version $version -Runtimes $runtimes'))
        $script | Should -Match ([regex]::Escape('Get-GlibcRequirementProblems -Directory $publishDir'))
    }
    It 'asks for Podman or Docker before a Linux build (T-255)' {
        $saved = $env:LAYERPEEK_CONTAINER_ENGINE
        try {
            $env:LAYERPEEK_CONTAINER_ENGINE = 'docker'
            Get-LinuxContainerEngine | Should -BeExactly 'docker'
            @(Get-NativeToolchainProblems -Runtimes linux-x64 -HostOs linux) | Should -BeNullOrEmpty
        }
        finally { $env:LAYERPEEK_CONTAINER_ENGINE = $saved }
    }
    It 'names the archives and checksum files' {
        Get-ArchiveFileName -Version 0.1.0 -Runtime win-x64 | Should -BeExactly 'LayerPeek-0.1.0-win-x64.zip'
        Get-ArchiveFileName -Version 0.1.0 -Runtime win-arm64 | Should -BeExactly 'LayerPeek-0.1.0-win-arm64.zip'
        Get-ArchiveFileName -Version 0.1.0 -Runtime osx-arm64 | Should -BeExactly 'LayerPeek-0.1.0-osx-arm64.tar.gz'
        Get-ChecksumFileName windows | Should -BeExactly 'SHA256SUMS-windows.txt'
        Get-ChecksumFileName linux | Should -BeExactly 'SHA256SUMS-linux.txt'
    }
}

Describe 'glibc of a Linux publish (T-255)' {
    BeforeAll {
        # objdump -T lines: references (*UND*) to glibc, a definition of the library itself and other libraries.
        $script:ObjdumpLines = @(
            'LayerPeek:     file format elf64-x86-64',
            'DYNAMIC SYMBOL TABLE:',
            '0000000000000000      DF *UND*  0000000000000000 (GLIBC_2.2.5) malloc',
            '0000000000000000      DF *UND*  0000000000000000 (GLIBC_2.34) pthread_create',
            '0000000000000000      DF *UND*  0000000000000000 (GLIBC_2.17) clock_gettime',
            '0000000000000000  w   D  *UND*  0000000000000000 (GLIBC_2.38) __isoc23_strtol',
            '0000000000000000      DF *UND*  0000000000000000  Base        hb_blob_create',
            '00000000000a1b20 g    DF .text  0000000000000040 (GLIBC_2.99) a_definition_not_a_need',
            '0000000000000000      DF *UND*  0000000000000000 (GLIBC_PRIVATE) __libc_private')
    }
    It 'reads the glibc versions a file needs, only from its undefined symbols' {
        Get-GlibcSymbolVersions -ObjdumpLines $script:ObjdumpLines | Should -Be @([version] '2.2.5', [version] '2.17', [version] '2.34', [version] '2.38')
        @(Get-GlibcSymbolVersions -ObjdumpLines @()) | Should -BeNullOrEmpty
    }
    It 'accepts a publish folder that needs glibc 2.39 at most and names every file that needs a newer one' {
        $folder = Join-Path $TestDrive 'glibc-publish'
        $null = New-Item -ItemType Directory -Path $folder
        foreach ($name in 'LayerPeek', 'libSkiaSharp.so', 'libavcodec.so.63', 'LayerPeek.dbg', 'README.txt') { Set-Content -LiteralPath (Join-Path $folder $name) -Value $name }
        # The stand-in objdump: the file name decides the newest version it needs.
        $standIn = Join-Path $TestDrive 'objdump-standin.ps1'
        Set-Content -LiteralPath $standIn -Value @'
# objdump -T <file>: the file is the last argument ($args, so that -T is no parameter of this script).
$version = switch -Wildcard (Split-Path -Leaf $args[-1]) { 'LayerPeek' { '2.34' } 'libSkiaSharp.so' { '2.39' } 'libavcodec.so.63' { '2.41' } default { throw "unexpected $($args[-1])" } }
"0000000000000000      DF *UND*  0000000000000000 (GLIBC_$version) something"
$global:LASTEXITCODE = 0
'@
        $result = Get-GlibcRequirementProblems -Directory $folder -Objdump $standIn
        $result.Files | Should -Be 3
        $result.Newest | Should -Be ([version] '2.41')
        $result.Problems | Should -HaveCount 1
        $result.Problems[0] | Should -Match '^libavcodec\.so\.63 needs glibc 2\.41, newer than 2\.39 \(Ubuntu 24\.04\)'
        (Get-GlibcRequirementProblems -Directory $folder -Objdump $standIn -Maximum '2.41').Problems | Should -BeNullOrEmpty
    }
    It 'refuses a folder without the executable and libraries' {
        $empty = Join-Path $TestDrive 'glibc-empty'
        $null = New-Item -ItemType Directory -Path $empty
        (Get-GlibcRequirementProblems -Directory $empty).Problems | Should -Match 'No executable and no shared library'
    }
}

Describe 'CHANGELOG.md' {
    BeforeAll {
        $script:Changelog = @'
# Changelog

## [Unreleased]

- not yet

## [0.2.0] - 2026-11-02

### Added

- Second thing.

## [0.1.0] - 2026-10-21

### Added

- First release.

[Unreleased]: https://example.invalid/compare/v0.2.0...HEAD
[0.2.0]: https://example.invalid/compare/v0.1.0...v0.2.0
'@
    }
    It 'extracts the section of a version' {
        $path = New-TempFile 'c1/CHANGELOG.md' $script:Changelog
        Get-ChangelogSection $path '0.2.0' | Should -BeExactly "### Added`n`n- Second thing."
    }
    It 'leaves the link reference definitions out of the last section' {
        $path = New-TempFile 'c2/CHANGELOG.md' $script:Changelog
        Get-ChangelogSection $path '0.1.0' | Should -BeExactly "### Added`n`n- First release."
    }
    It 'refuses a missing section or file' {
        $path = New-TempFile 'c3/CHANGELOG.md' $script:Changelog
        Assert-ThrowsMatching { Get-ChangelogSection $path '0.3.0' } "no section '## \[0.3.0\] - YYYY-MM-DD'"
        Assert-ThrowsMatching { Get-ChangelogSection (Join-Path $script:TempRoot 'missing.md') '0.1.0' } 'Changelog not found'
    }
    It 'refuses the heading <_> without a valid release date' -ForEach '## [0.1.0]', '## [0.1.0] - unreleased', '## [0.1.0] - Unreleased', '## [0.1.0] - RRRR-MM-DD', '## [0.1.0] - 2026-13-01' {
        $path = New-TempFile "c4/$([guid]::NewGuid().ToString('N')).md" "$_`n`n- Text.`n"
        Assert-ThrowsMatching { Get-ChangelogSection $path '0.1.0' } 'has no release date'
    }
    It 'refuses an empty section (sub-headings and comments only)' {
        $path = New-TempFile 'c5/CHANGELOG.md' "## [0.1.0] - 2026-10-21`n`n<!-- todo -->`n### Added`n`n## [0.0.9] - 2026-10-01`n`n- x`n"
        Assert-ThrowsMatching { Get-ChangelogSection $path '0.1.0' } 'is empty'
    }
    It 'refuses a duplicated section' {
        $path = New-TempFile 'c6/CHANGELOG.md' "## [0.1.0] - 2026-10-21`n- a`n## [0.1.0] - 2026-10-22`n- b`n"
        Assert-ThrowsMatching { Get-ChangelogSection $path '0.1.0' } '2 sections'
    }
    It 'does not treat the dots of the version as regex wildcards' {
        $path = New-TempFile 'c7/CHANGELOG.md' "## [0x1x0] - 2026-10-21`n- a`n"
        Assert-ThrowsMatching { Get-ChangelogSection $path '0.1.0' } 'no section'
    }
    It 'refuses the placeholder of the real CHANGELOG.md and reads it once dated' {
        $real = Join-Path $script:RepoRoot 'CHANGELOG.md'
        $version = Get-SourceVersion (Join-Path $script:RepoRoot 'Directory.Build.props')
        $content = [System.IO.File]::ReadAllText($real)
        $escaped = [regex]::Escape($version)
        $content | Should -Match "(?m)^## \[$escaped\] - "
        if ($content -match "(?m)^## \[$escaped\] - unreleased\s*$") {
            Assert-ThrowsMatching { Get-ChangelogSection $real $version } 'has no release date.*unreleased'
        }
        $dated = $content -replace "(?m)^## \[$escaped\] - .*$", "## [$version] - 2026-10-21"
        $notes = Get-ChangelogSection (New-TempFile 'c8/CHANGELOG.md' $dated) $version
        $notes | Should -Not -BeNullOrEmpty
        $notes | Should -Not -Match '(?m)^\[(Unreleased|\d+\.\d+\.\d+)\]:'
    }
}

Describe 'Git state checks (pure)' {
    BeforeAll {
        $script:Head = 'a' * 40
        $script:GoodState = [pscustomobject]@{
            Head = $script:Head; StatusLines = @(); HeadTags = @('v0.1.0'); RemoteTagCommit = $script:Head; OnMain = $true
            Remote = 'origin'; MainBranch = 'main'; RemoteErrors = @(); RemoteQueried = $true
        }
    }
    It 'accepts a clean, tagged, pushed commit on main' {
        Assert-Problems (Get-ReleaseGitProblems -State $script:GoodState -Version '0.1.0')
    }
    It 'refuses a dirty tree (untracked files included)' {
        Assert-Problems (Get-ReleaseGitProblems -State (Copy-With $script:GoodState @{ StatusLines = @('?? new.txt', ' M a.cs') }) -Version '0.1.0') 'not clean \(2 changed or untracked files: \?\? new.txt'
    }
    It 'refuses a commit without the tag' {
        Assert-Problems (Get-ReleaseGitProblems -State (Copy-With $script:GoodState @{ HeadTags = @('some-other-tag') }) -Version '0.1.0') 'HEAD has no tag v0.1.0'
    }
    It 'refuses a tag not matching the version' {
        Assert-Problems (Get-ReleaseGitProblems -State (Copy-With $script:GoodState @{ HeadTags = @('v0.2.0') }) -Version '0.1.0') 'HEAD is tagged v0.2.0 but the version .* is 0.1.0'
    }
    It 'refuses a tag missing on the remote' {
        Assert-Problems (Get-ReleaseGitProblems -State (Copy-With $script:GoodState @{ RemoteTagCommit = $null }) -Version '0.1.0') 'not on origin.*git push origin v0.1.0'
    }
    It 'refuses a tag pointing elsewhere on the remote' {
        Assert-Problems (Get-ReleaseGitProblems -State (Copy-With $script:GoodState @{ RemoteTagCommit = 'b' * 40 }) -Version '0.1.0') 'on origin points to b{40}, but HEAD is a{40}'
    }
    It 'refuses a commit not on main' {
        Assert-Problems (Get-ReleaseGitProblems -State (Copy-With $script:GoodState @{ OnMain = $false }) -Version '0.1.0') 'not contained in origin/main'
    }
    It 'reports an unreachable remote instead of a missing tag' {
        Assert-Problems (Get-ReleaseGitProblems -State (Copy-With $script:GoodState @{ RemoteTagCommit = $null; OnMain = $null; RemoteErrors = @('git ls-remote origin failed: x'); RemoteQueried = $false }) -Version '0.1.0') 'ls-remote origin failed'
    }
    It 'still reports a missing or moved tag when the remote answered but its main branch is missing' {
        $noMain = @{ OnMain = $null; RemoteErrors = @('Branch main does not exist on origin.'); RemoteQueried = $true }
        Assert-Problems (Get-ReleaseGitProblems -State (Copy-With $script:GoodState ($noMain + @{ RemoteTagCommit = $null })) -Version '0.1.0') 'Branch main does not exist', 'Tag v0.1.0 is not on origin'
        Assert-Problems (Get-ReleaseGitProblems -State (Copy-With $script:GoodState ($noMain + @{ RemoteTagCommit = 'b' * 40 })) -Version '0.1.0') 'Branch main does not exist', 'points to b{40}'
    }
}

Describe 'Remote selection (-Repo)' {
    BeforeAll {
        $script:Remotes = [ordered]@{
            origin = 'https://github.com/pfoltynek/LayerPeek.git'
            trial  = 'git@github.com:pfoltynek/LayerPeek-release-trial.git'
            mirror = 'https://example.com/pfoltynek/LayerPeek-release-trial.git'
        }
    }
    It 'uses origin and its repository by default' {
        $target = Resolve-ReleaseRemote -Remotes $script:Remotes
        $target.Remote | Should -BeExactly 'origin'
        $target.Repository | Should -BeExactly 'pfoltynek/LayerPeek'
        $target.Problem | Should -BeNullOrEmpty
    }
    It 'uses the remote of the -Repo repository, so that checks and release concern the same repository' {
        $target = Resolve-ReleaseRemote -Remotes $script:Remotes -Repository 'pfoltynek/LayerPeek-release-trial'
        $target.Remote | Should -BeExactly 'trial'
        $target.Repository | Should -BeExactly 'pfoltynek/LayerPeek-release-trial'
        $target.Problem | Should -BeNullOrEmpty
    }
    It 'refuses a -Repo without a git remote, with the command to add one' {
        $target = Resolve-ReleaseRemote -Remotes $script:Remotes -Repository 'someone/else'
        $target.Remote | Should -BeNullOrEmpty
        $target.Problem | Should -Match 'No git remote points to github.com/someone/else.*git remote add trial https://github.com/someone/else.git'
    }
    It 'refuses a -Repo with two git remotes' {
        $remotes = [ordered]@{ a = 'https://github.com/o/r.git'; b = 'git@github.com:o/r.git' }
        (Resolve-ReleaseRemote -Remotes $remotes -Repository 'o/r').Problem | Should -Match 'Several git remotes .*: a, b'
    }
    It 'refuses a malformed -Repo and a missing or non-GitHub origin' {
        (Resolve-ReleaseRemote -Remotes $script:Remotes -Repository 'not a repo').Problem | Should -Match 'not in the form owner/name'
        (Resolve-ReleaseRemote -Remotes ([ordered]@{ trial = 'https://github.com/o/r.git' })).Problem | Should -Match 'origin is not configured'
        (Resolve-ReleaseRemote -Remotes ([ordered]@{ origin = 'https://example.com/o/r.git' })).Problem | Should -Match 'origin is not a GitHub repository'
    }
    It 'parses GitHub remote URLs' {
        Get-GitHubRepository 'https://github.com/pfoltynek/LayerPeek.git' | Should -BeExactly 'pfoltynek/LayerPeek'
        Get-GitHubRepository 'git@github.com:owner/repo.git' | Should -BeExactly 'owner/repo'
        Get-GitHubRepository 'https://github.com/owner/repo' | Should -BeExactly 'owner/repo'
        Get-GitHubRepository 'https://example.com/owner/repo.git' | Should -BeNullOrEmpty
    }
}

Describe 'Git state checks (throw-away repositories)' {
    BeforeAll {
        $script:Origin = Join-Path $script:TempRoot 'origin.git'
        $script:Work = Join-Path $script:TempRoot 'work'
        $null = & git init --quiet --bare --initial-branch=main $script:Origin 2>&1
        if ($LASTEXITCODE -ne 0) { throw 'git init --bare failed' }
        $null = & git clone --quiet $script:Origin $script:Work 2>&1
        if ($LASTEXITCODE -ne 0) { throw 'git clone failed' }
        $null = G $script:Work checkout --quiet -b main
        [System.IO.File]::WriteAllText((Join-Path $script:Work 'a.txt'), 'one')
        $null = G $script:Work add a.txt
        $null = G $script:Work commit --quiet --message one
        $null = G $script:Work push --quiet origin main
        $script:First = G $script:Work rev-parse HEAD | Select-Object -First 1

        function State([string] $Tag = 'v0.1.0', [string] $Remote = 'origin') { Get-ReleaseGitState -RepoRoot $script:Work -Tag $Tag -Remote $Remote }
    }

    It 'refuses an untagged commit on main: no tag, not on origin' {
        Assert-Problems (Get-ReleaseGitProblems -State (State) -Version '0.1.0') 'HEAD has no tag v0.1.0', 'not on origin'
    }
    It 'refuses a local annotated tag until it is pushed' {
        $null = G $script:Work tag --annotate --message 'Release 0.1.0' v0.1.0
        Assert-Problems (Get-ReleaseGitProblems -State (State) -Version '0.1.0') 'not on origin'
    }
    It 'accepts a pushed annotated tag on main (the peeled commit is compared)' {
        $null = G $script:Work push --quiet origin v0.1.0
        $state = State
        $state.RemoteTagCommit | Should -BeExactly $script:First
        $state.OnMain | Should -BeTrue
        Assert-Problems (Get-ReleaseGitProblems -State $state -Version '0.1.0')
    }
    It 'refuses a version bumped without a new tag' {
        Assert-Problems (Get-ReleaseGitProblems -State (State 'v0.2.0') -Version '0.2.0') 'HEAD is tagged v0.1.0 but the version .* is 0.2.0', 'v0.2.0 is not on origin'
    }
    It 'checks only the local facts with -LocalOnly: no remote query, no remote problem (release-build.ps1 -SignOnly, T-197)' {
        $local = Get-ReleaseGitState -RepoRoot $script:Work -Tag 'v0.1.0' -Remote 'no-such-remote' -LocalOnly
        $local.RemoteQueried | Should -BeFalse
        @($local.RemoteErrors) | Should -BeNullOrEmpty
        Assert-Problems (Get-ReleaseGitProblems -State $local -Version '0.1.0')
        Assert-Problems (Get-ReleaseGitProblems -State (Get-ReleaseGitState -RepoRoot $script:Work -Tag 'v0.2.0' -LocalOnly) -Version '0.2.0') 'HEAD is tagged v0.1.0 but the version .* is 0.2.0'
    }
    It 'refuses an untracked file' {
        [System.IO.File]::WriteAllText((Join-Path $script:Work 'untracked.txt'), 'x')
        try { Assert-Problems (Get-ReleaseGitProblems -State (State) -Version '0.1.0') 'not clean \(1 .*untracked.txt' }
        finally { Remove-Item -LiteralPath (Join-Path $script:Work 'untracked.txt') -Force }
    }
    It 'refuses a modified tracked file' {
        [System.IO.File]::WriteAllText((Join-Path $script:Work 'a.txt'), 'changed')
        try { Assert-Problems (Get-ReleaseGitProblems -State (State) -Version '0.1.0') 'not clean' }
        finally { $null = G $script:Work checkout --quiet -- a.txt }
    }
    It 'refuses a tag moved on origin' {
        $null = G $script:Work checkout --quiet -b other
        [System.IO.File]::WriteAllText((Join-Path $script:Work 'b.txt'), 'two')
        $null = G $script:Work add b.txt
        $null = G $script:Work commit --quiet --message two
        $second = G $script:Work rev-parse HEAD | Select-Object -First 1
        $null = G $script:Work push --quiet --force origin "$($second):refs/tags/v0.1.0"
        $null = G $script:Work checkout --quiet main
        try { Assert-Problems (Get-ReleaseGitProblems -State (State) -Version '0.1.0') "points to $second, but HEAD is $($script:First)" }
        finally { $null = G $script:Work push --quiet --force origin 'refs/tags/v0.1.0:refs/tags/v0.1.0' }
        Assert-Problems (Get-ReleaseGitProblems -State (State) -Version '0.1.0')
    }
    It 'refuses a tagged and pushed commit outside main' {
        $null = G $script:Work checkout --quiet other
        try {
            $null = G $script:Work tag v0.3.0
            $null = G $script:Work push --quiet origin v0.3.0
            $state = State 'v0.3.0'
            $state.OnMain | Should -BeFalse
            Assert-Problems (Get-ReleaseGitProblems -State $state -Version '0.3.0') 'not contained in origin/main'
        }
        finally { $null = G $script:Work checkout --quiet main }
    }
    It 'refuses with a fetch hint when origin/main has commits not fetched yet, and changes no refs' {
        $other = Join-Path $script:TempRoot 'other'
        $null = & git clone --quiet $script:Origin $other 2>&1
        if ($LASTEXITCODE -ne 0) { throw 'git clone failed' }
        [System.IO.File]::WriteAllText((Join-Path $other 'c.txt'), 'three')
        $null = G $other add c.txt
        $null = G $other commit --quiet --message three
        $null = G $other push --quiet origin main
        $newMain = G $other rev-parse HEAD | Select-Object -First 1
        $refsBefore = (G $script:Work show-ref) -join "`n"
        Assert-Problems (Get-ReleaseGitProblems -State (State) -Version '0.1.0') "origin/main \($newMain\) is not in the local repository. Run: git fetch origin"
        (G $script:Work show-ref) -join "`n" | Should -BeExactly $refsBefore
        $null = G $script:Work fetch --quiet origin
        Assert-Problems (Get-ReleaseGitProblems -State (State) -Version '0.1.0')
    }
    It 'checks the tag and main of another remote (trial repository) independently of origin' {
        $trial = Join-Path $script:TempRoot 'trial.git'
        $null = & git init --quiet --bare --initial-branch=main $trial 2>&1
        if ($LASTEXITCODE -ne 0) { throw 'git init --bare failed' }
        $null = G $script:Work remote add trial $trial
        try {
            Assert-Problems (Get-ReleaseGitProblems -State (State -Remote trial) -Version '0.1.0') 'Branch main does not exist on trial', 'Tag v0.1.0 is not on trial'
            $null = G $script:Work push --quiet trial main v0.1.0
            Assert-Problems (Get-ReleaseGitProblems -State (State -Remote trial) -Version '0.1.0')
        }
        finally { $null = G $script:Work remote remove trial }
    }
    It 'checks only local facts when no remote could be resolved' {
        Assert-Problems (Get-ReleaseGitProblems -State (State -Remote '') -Version '0.1.0') 'not checked: there is no remote'
    }
    It 'reports an unreachable origin as a remote error' {
        $null = G $script:Work remote set-url origin (Join-Path $script:TempRoot 'does-not-exist.git')
        try { Assert-Problems (Get-ReleaseGitProblems -State (State) -Version '0.1.0') 'ls-remote origin failed' }
        finally { $null = G $script:Work remote set-url origin $script:Origin }
    }
}

Describe 'Archives and checksums' {
    BeforeAll {
        $script:Publish = Join-Path $script:TempRoot 'publish'
        $null = New-Item -ItemType Directory -Path (Join-Path $script:Publish 'sub'), (Join-Path $script:Publish 'App.dSYM' 'Contents')
        [System.IO.File]::WriteAllText((Join-Path $script:Publish 'app.exe'), 'binary')
        [System.IO.File]::WriteAllText((Join-Path $script:Publish 'app.pdb'), 'symbols')
        [System.IO.File]::WriteAllText((Join-Path $script:Publish 'sub' 'lib.dll'), 'library')
        [System.IO.File]::WriteAllText((Join-Path $script:Publish 'sub' 'lib.PDB'), 'symbols')
        [System.IO.File]::WriteAllText((Join-Path $script:Publish 'App.dSYM' 'Contents' 'Info.plist'), 'symbols')
        $script:Dist = Join-Path $script:TempRoot 'dist'
        $null = New-Item -ItemType Directory -Path $script:Dist
    }
    It 'treats <_> as a debug symbol' -ForEach 'a.pdb', 'sub/b.PDB', 'App.dSYM/Contents/Info.plist', 'x\\App.dSYM\\y' {
        Test-ArchiveExcluded $_ | Should -BeTrue
    }
    It 'does not treat <_> as a debug symbol' -ForEach 'app.exe', 'pdb/readme.txt', 'a.pdb.txt', 'dSYM.txt' {
        Test-ArchiveExcluded $_ | Should -BeFalse
    }
    It 'zips the publish folder content without the folder itself and without debug symbols' {
        $zip = New-ReleaseArchive -SourceDirectory $script:Publish -Destination (Join-Path $script:Dist 'a-win-x64.zip')
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        $archive = [System.IO.Compression.ZipFile]::OpenRead($zip)
        try { @($archive.Entries | ForEach-Object FullName | Sort-Object) | Should -BeExactly @('app.exe', 'sub/lib.dll') }
        finally { $archive.Dispose() }
        Assert-ThrowsMatching { New-ReleaseArchive -SourceDirectory $script:Publish -Destination $zip } 'already exists'
    }
    It 'tars the publish folder content without the folder itself and without debug symbols' {
        $tgz = New-ReleaseArchive -SourceDirectory $script:Publish -Destination (Join-Path $script:Dist 'a-osx-arm64.tar.gz')
        $entries = @(& (Get-TarCommand) -tzf $tgz | Where-Object { $_ -and -not $_.EndsWith('/') } | ForEach-Object { $_ -replace '^\./', '' } | Sort-Object)
        $entries | Should -BeExactly @('app.exe', 'sub/lib.dll')
    }
    It 'refuses to archive a folder with nothing but debug symbols' {
        $symbolsOnly = Join-Path $script:TempRoot 'symbols-only'
        $null = New-Item -ItemType Directory -Path $symbolsOnly
        [System.IO.File]::WriteAllText((Join-Path $symbolsOnly 'a.pdb'), 'x')
        Assert-ThrowsMatching { New-ReleaseArchive -SourceDirectory $symbolsOnly -Destination (Join-Path $script:TempRoot 'empty.zip') } 'Nothing to archive'
    }
    It 'writes SHA256SUMS in sha256sum format matching Get-FileHash and detects tampering' {
        $sums = Write-Sha256Sums -Directory $script:Dist -FileName 'SHA256SUMS-windows.txt' -Files 'a-win-x64.zip', 'a-osx-arm64.tar.gz'
        [System.IO.File]::ReadAllText($sums) | Should -Not -Match "`r"
        $entries = Read-Sha256Sums $sums
        @($entries.Keys) | Should -BeExactly @('a-osx-arm64.tar.gz', 'a-win-x64.zip')
        $entries['a-win-x64.zip'] | Should -BeExactly (Get-FileHash -LiteralPath (Join-Path $script:Dist 'a-win-x64.zip') -Algorithm SHA256).Hash.ToLowerInvariant()
        Assert-Problems (Get-Sha256SumsProblems $sums)
        [System.IO.File]::AppendAllText((Join-Path $script:Dist 'a-win-x64.zip'), 'x')
        Assert-Problems (Get-Sha256SumsProblems $sums) 'a-win-x64.zip does not match'
        Remove-Item -LiteralPath (Join-Path $script:Dist 'a-osx-arm64.tar.gz')
        Assert-Problems (Get-Sha256SumsProblems $sums) 'a-win-x64.zip does not match', 'a-osx-arm64.tar.gz is listed .* but missing'
    }
    It 'refuses malformed checksum files' {
        Assert-ThrowsMatching { Read-Sha256Sums (New-TempFile 's1.txt' "abc  file.zip`n") } 'Malformed'
        Assert-ThrowsMatching { Read-Sha256Sums (New-TempFile 's2.txt' "$('0' * 64)  ../file.zip`n") } 'Malformed'
        Assert-ThrowsMatching { Read-Sha256Sums (New-TempFile 's3.txt' "$('0' * 64)  f.zip`n$('1' * 64)  f.zip`n") } 'Duplicate'
    }
}

Describe 'Build marker' {
    BeforeAll {
        $script:Head = 'a' * 40
        $script:Info = [pscustomobject]@{
            Version = '0.1.0'; Commit = $script:Head; Dirty = $false; Runtimes = @('win-x64'); ChecksumFile = 'SHA256SUMS-windows.txt'
            Files = @(
                [pscustomobject]@{ Name = 'P-0.1.0-win-x64.zip'; Runtime = 'win-x64'; Sha256 = '0' * 64 },
                [pscustomobject]@{ Name = 'releases.win-x64.json'; Runtime = 'win-x64'; Sha256 = '1' * 64 },
                [pscustomobject]@{ Name = 'releases.win-x64.json.sig'; Runtime = 'win-x64'; Sha256 = '2' * 64 }
            )
            FeedSignature = [pscustomobject]@{ Status = 'signed'; PublicKeySha256 = 'f' * 64 }
        }
        $script:DistNames = @('P-0.1.0-win-x64.zip', 'releases.win-x64.json', 'releases.win-x64.json.sig', 'SHA256SUMS-windows.txt')
        function Problems($Info, [string[]] $Dist = $script:DistNames) { Get-BuildInfoProblems -BuildInfo $Info -Version '0.1.0' -Head $script:Head -DistFiles $Dist }
    }
    It 'accepts a build of HEAD from a clean tree' {
        Assert-Problems (Problems $script:Info)
    }
    It 'refuses missing build output' {
        Assert-Problems (Get-BuildInfoProblems -BuildInfo $null -Version '0.1.0' -Head $script:Head -DistFiles @()) 'No build output'
    }
    It 'refuses a build of another commit or version or from a dirty tree' {
        Assert-Problems (Problems (Copy-With $script:Info @{ Commit = 'c' * 40 })) 'from commit c{40}, HEAD is a{40}'
        Assert-Problems (Problems (Copy-With $script:Info @{ Version = '0.0.9' })) 'version 0.0.9'
        Assert-Problems (Problems (Copy-With $script:Info @{ Dirty = $true })) 'uncommitted or untracked'
    }
    It 'refuses a build containing a runtime that must not be uploaded' {
        $problems = Get-BuildInfoProblems -BuildInfo (Copy-With $script:Info @{ Runtimes = @('win-x64', 'test-blocked') }) -Version '0.1.0' -Head $script:Head -DistFiles $script:DistNames -Config $script:BlockedRuntimeConfig
        Assert-Problems $problems 'contains test-blocked, which must not be uploaded: test only'
    }
    It 'refuses a build containing an unknown runtime' {
        Assert-Problems (Problems (Copy-With $script:Info @{ Runtimes = @('win-x64', 'win-x86') })) "unknown runtime 'win-x86'"
    }
    It 'accepts a build containing win-arm64 next to win-x64 (uploadable, user decision 2026-11-16)' {
        $arm = @(
            [pscustomobject]@{ Name = 'P-0.1.0-win-arm64.zip'; Runtime = 'win-arm64'; Sha256 = '3' * 64 },
            [pscustomobject]@{ Name = 'releases.win-arm64.json'; Runtime = 'win-arm64'; Sha256 = '4' * 64 },
            [pscustomobject]@{ Name = 'releases.win-arm64.json.sig'; Runtime = 'win-arm64'; Sha256 = '5' * 64 }
        )
        $both = Copy-With $script:Info @{ Runtimes = @('win-x64', 'win-arm64'); Files = @($script:Info.Files) + $arm }
        Assert-Problems (Problems $both (@($script:DistNames) + @($arm.Name)))
    }
    It 'names the build that leaves out a default RID that must not be uploaded (generic rule, T-226)' {
        $partly = [ordered]@{
            'win-x64'    = [pscustomobject]@{ Os = 'windows'; Default = $true; Uploadable = $true; BlockedReason = $null }
            'test-later' = [pscustomobject]@{ Os = 'windows'; Default = $true; Uploadable = $false; BlockedReason = 'test only' }
        }
        $problems = Get-BuildInfoProblems -BuildInfo (Copy-With $script:Info @{ Runtimes = @('win-x64', 'test-later') }) -Version '0.1.0' -Head $script:Head -DistFiles $script:DistNames -Config $partly
        Assert-Problems $problems '^Build output contains test-later, which must not be uploaded: test only\. Rebuild without it: pwsh scripts/release-build\.ps1 -Runtime win-x64$'
    }
    It 'reports missing build output instead of failing when there is no dist folder (Get-ReleaseBuildOutput)' {
        $output = Get-ReleaseBuildOutput -RepoRoot (Join-Path $script:TempRoot 'no-build') -Version '0.1.0' -Head $script:Head
        Assert-Problems $output.Problems 'No build output for version 0\.1\.0'
        @($output.Files) | Should -BeNullOrEmpty
    }
    It 'refuses files added to or missing in dist' {
        Assert-Problems (Problems $script:Info ($script:DistNames + 'old.zip')) 'not produced by the build: old.zip'
        Assert-Problems (Problems $script:Info @('releases.win-x64.json', 'releases.win-x64.json.sig', 'SHA256SUMS-windows.txt')) 'missing in dist: P-0.1.0-win-x64.zip'
    }
    It 'refuses a trial build of release-build.ps1 -SkipFeedSignature (T-181)' {
        $trial = Copy-With $script:Info @{
            FeedSignature = [pscustomobject]@{ Status = 'skipped'; PublicKeySha256 = $null }
            Files         = @($script:Info.Files | Where-Object Name -CNE 'releases.win-x64.json.sig')
        }
        Assert-Problems (Problems $trial @($script:DistNames | Where-Object { $_ -cne 'releases.win-x64.json.sig' })) `
            'made with -SkipFeedSignature \(a trial build\)', 'releases\.win-x64\.json without its signature releases\.win-x64\.json\.sig'
    }
    It 'refuses a build marker without the feed signature status (built before T-181) or with an unknown one' {
        $old = $script:Info.PSObject.Copy()
        $old.PSObject.Properties.Remove('FeedSignature')
        Assert-Problems (Problems $old) 'has no update feed signature \(made before T-181\?\)'
        Assert-Problems (Problems (Copy-With $script:Info @{ FeedSignature = [pscustomobject]@{ Status = 'maybe' } })) 'has no update feed signature'
        Assert-Problems (Problems (Copy-With $script:Info @{ FeedSignature = $null })) 'has no update feed signature'
    }
    It 'refuses a build whose signing did not finish and names -SignOnly (pending record, T-197)' {
        $pending = Copy-With $script:Info @{
            FeedSignature = [pscustomobject]@{ Status = 'pending'; PublicKeySha256 = 'f' * 64 }
            Files         = @($script:Info.Files | Where-Object Name -CNE 'releases.win-x64.json.sig')
        }
        Assert-Problems (Problems $pending @('P-0.1.0-win-x64.zip', 'releases.win-x64.json')) `
            'is not signed yet: the signing at the end of release-build\.ps1 did not finish .*release-build\.ps1 -SignOnly', 'releases\.win-x64\.json without its signature',
            'missing in dist: SHA256SUMS-windows\.txt'
    }
    It 'refuses a signed build whose feed has no signature file (T-181)' {
        $unsigned = Copy-With $script:Info @{ Files = @($script:Info.Files | Where-Object Name -CNE 'releases.win-x64.json.sig') }
        Assert-Problems (Problems $unsigned @($script:DistNames | Where-Object { $_ -cne 'releases.win-x64.json.sig' })) 'releases\.win-x64\.json without its signature'
    }
}

Describe 'Sign only an existing dist (T-197, pure)' {
    BeforeAll {
        $script:SignHead = 'a' * 40
        $script:Pending = [pscustomobject]@{
            Version = '0.1.0'; Commit = $script:SignHead; Dirty = $false; Os = 'macos'; Runtimes = @('osx-arm64'); ChecksumFile = 'SHA256SUMS-macos.txt'
            Files = @(
                [pscustomobject]@{ Name = 'LayerPeek-0.1.0-osx-arm64.dmg'; Runtime = 'osx-arm64'; Step = 'app'; Sha256 = '0' * 64 },
                [pscustomobject]@{ Name = 'releases.osx-arm64.json'; Runtime = 'osx-arm64'; Step = 'app'; Sha256 = '1' * 64 }
            )
            FeedSignature = [pscustomobject]@{ Status = 'pending'; PublicKeySha256 = 'f' * 64 }
            Smoke = [pscustomobject]@{ 'osx-arm64' = 'passed' }; CreatedUtc = '2026-11-11T10:00:00.0000000Z'
        }
        $script:PendingDist = @(
            [pscustomobject]@{ Name = 'LayerPeek-0.1.0-osx-arm64.dmg'; Sha256 = '0' * 64 },
            [pscustomobject]@{ Name = 'releases.osx-arm64.json'; Sha256 = '1' * 64 }
        )
        function SignProblems($Info = $script:Pending, [object[]] $Dist = $script:PendingDist, [string] $Os = 'macos') {
            Get-SignOnlyProblems -BuildInfo $Info -Version '0.1.0' -Head $script:SignHead -Os $Os -DistFiles $Dist
        }
        function DistFile([string] $Name, [string] $Hash) { [pscustomobject]@{ Name = $Name; Sha256 = $Hash } }
        $script:Rebuild = 'Nothing was signed; build again with the signing key'
    }
    It 'accepts the unchanged dist of a pending build record of HEAD' {
        Assert-Problems (SignProblems)
    }
    It 'refuses a missing, incomplete, signed, trial or unknown record without looking further' {
        Assert-Problems (SignProblems $null) 'There is no build record \(build-info\.json\) of version 0\.1\.0 to sign'
        $incomplete = $script:Pending.PSObject.Copy()
        $incomplete.PSObject.Properties.Remove('Files')
        Assert-Problems (SignProblems $incomplete) 'incomplete \(no Files\)'
        Assert-Problems (SignProblems (Copy-With $script:Pending @{ FeedSignature = [pscustomobject]@{ Status = 'signed'; PublicKeySha256 = 'f' * 64 } }) @()) 'already signed .* never signed again'
        Assert-Problems (SignProblems (Copy-With $script:Pending @{ FeedSignature = [pscustomobject]@{ Status = 'skipped'; PublicKeySha256 = $null } })) 'trial build of -SkipFeedSignature; it cannot be signed afterwards'
        Assert-Problems (SignProblems (Copy-With $script:Pending @{ FeedSignature = [pscustomobject]@{ Status = 'Pending' } })) "no pending signature \(FeedSignature\.Status 'Pending'\)"
        Assert-Problems (SignProblems (Copy-With $script:Pending @{ FeedSignature = $null })) "no pending signature \(FeedSignature\.Status ''\)"
    }
    It 'refuses another version, commit or OS and a build from a dirty tree' {
        Assert-Problems (SignProblems (Copy-With $script:Pending @{ Version = '0.0.9' })) 'of version 0\.0\.9, the source is 0\.1\.0', $script:Rebuild
        Assert-Problems (SignProblems (Copy-With $script:Pending @{ Commit = 'c' * 40 })) 'built from commit c{40}, HEAD is a{40}', $script:Rebuild
        Assert-Problems (SignProblems (Copy-With $script:Pending @{ Dirty = $true })) 'uncommitted or untracked files; it can never be uploaded', $script:Rebuild
        Assert-Problems (SignProblems -Os 'windows') 'built on macos, this machine is windows', 'contains osx-arm64, a runtime of macos', "checksum file 'SHA256SUMS-macos\.txt', expected SHA256SUMS-windows\.txt", $script:Rebuild
    }
    It 'refuses a record without runtimes, with an unknown runtime or without the fingerprint of the checked key' {
        Assert-Problems (SignProblems (Copy-With $script:Pending @{ Runtimes = @() })) 'names no runtime', $script:Rebuild
        Assert-Problems (SignProblems (Copy-With $script:Pending @{ Runtimes = @('osx-arm64', 'win-x86') })) "unknown runtime 'win-x86'", 'no update feed releases\.win-x86\.json', $script:Rebuild
        Assert-Problems (SignProblems (Copy-With $script:Pending @{ Runtimes = @('osx-arm64', 'win-arm64') })) 'contains win-arm64, a runtime of windows', 'no update feed releases\.win-arm64\.json', $script:Rebuild
        Assert-Problems (SignProblems (Copy-With $script:Pending @{ FeedSignature = [pscustomobject]@{ Status = 'pending'; PublicKeySha256 = $null } })) 'does not name the public key', $script:Rebuild
        Assert-Problems (SignProblems (Copy-With $script:Pending @{ FeedSignature = [pscustomobject]@{ Status = 'pending'; PublicKeySha256 = 'F' * 64 } })) 'does not name the public key', $script:Rebuild
    }
    It 'refuses a record listing what only the signing writes, a file twice or no feed' {
        $sig = DistFile 'releases.osx-arm64.json.sig' ('2' * 64)
        $withSig = Copy-With $script:Pending @{ Files = @($script:Pending.Files) + [pscustomobject]@{ Name = $sig.Name; Runtime = 'osx-arm64'; Step = 'feed-signature'; Sha256 = $sig.Sha256 } }
        Assert-Problems (SignProblems $withSig (@($script:PendingDist) + $sig)) 'lists releases\.osx-arm64\.json\.sig, which only the signing writes', $script:Rebuild
        $twice = Copy-With $script:Pending @{ Files = @($script:Pending.Files) + $script:Pending.Files[0] }
        Assert-Problems (SignProblems $twice) 'lists a file twice', $script:Rebuild
        $noFeed = Copy-With $script:Pending @{ Files = @($script:Pending.Files[0]) }
        Assert-Problems (SignProblems $noFeed @($script:PendingDist[0])) 'has no update feed releases\.osx-arm64\.json of osx-arm64 to sign', $script:Rebuild
        $path = Copy-With $script:Pending @{ Files = @($script:Pending.Files) + [pscustomobject]@{ Name = '../x.zip'; Runtime = 'osx-arm64'; Step = 'app'; Sha256 = '3' * 64 } }
        Assert-Problems (SignProblems $path (@($script:PendingDist) + (DistFile '../x.zip' ('3' * 64)))) 'without a plain file name', $script:Rebuild
    }
    It 'refuses a changed, a missing and an added file in dist' {
        Assert-Problems (SignProblems -Dist @((DistFile 'LayerPeek-0.1.0-osx-arm64.dmg' ('9' * 64)), $script:PendingDist[1])) 'changed after the build \(SHA-256 differs from the build record\): LayerPeek-0\.1\.0-osx-arm64\.dmg', $script:Rebuild
        Assert-Problems (SignProblems -Dist @($script:PendingDist[1])) 'missing in dist/: LayerPeek-0\.1\.0-osx-arm64\.dmg', $script:Rebuild
        Assert-Problems (SignProblems -Dist (@($script:PendingDist) + (DistFile '.DS_Store' ('4' * 64)))) 'not produced by the build: \.DS_Store', $script:Rebuild
        # A signature or checksum file left by an earlier signing attempt is a file the record does not list.
        Assert-Problems (SignProblems -Dist (@($script:PendingDist) + (DistFile 'releases.osx-arm64.json.sig' ('2' * 64)) + (DistFile 'SHA256SUMS-macos.txt' ('5' * 64)))) `
            'not produced by the build: releases\.osx-arm64\.json\.sig, SHA256SUMS-macos\.txt', $script:Rebuild
        Assert-Problems (SignProblems -Dist @()) 'missing in dist/: LayerPeek-0\.1\.0-osx-arm64\.dmg, releases\.osx-arm64\.json', $script:Rebuild
    }
}

Describe 'Upload plan' {
    BeforeAll {
        $script:Local = @(
            [pscustomobject]@{ Name = 'new.zip'; Sha256 = '1' * 64 },
            [pscustomobject]@{ Name = 'same.zip'; Sha256 = '2' * 64 },
            [pscustomobject]@{ Name = 'changed.zip'; Sha256 = '3' * 64 },
            [pscustomobject]@{ Name = 'nodigest.zip'; Sha256 = '4' * 64 }
        )
        $script:Remote = @(
            [pscustomobject]@{ name = 'same.zip'; digest = "sha256:$('2' * 64)" },
            [pscustomobject]@{ name = 'changed.zip'; digest = "sha256:$('9' * 64)" },
            [pscustomobject]@{ name = 'nodigest.zip'; digest = $null },
            [pscustomobject]@{ name = 'SHA256SUMS-macos.txt'; digest = "sha256:$('5' * 64)" }
        )
        function Summary($Plan) { @($Plan | ForEach-Object { "$($_.Name)=$($_.Action)" }) }
    }
    It 'uploads new files, skips identical ones and reports different ones as conflicts' {
        Summary (Get-UploadPlan -LocalFiles $script:Local -RemoteAssets $script:Remote) | Should -BeExactly @('new.zip=Upload', 'same.zip=Skip', 'changed.zip=Conflict', 'nodigest.zip=Conflict')
    }
    It 'replaces only different files with -Force' {
        Summary (Get-UploadPlan -LocalFiles $script:Local -RemoteAssets $script:Remote -Force) | Should -BeExactly @('new.zip=Upload', 'same.zip=Skip', 'changed.zip=Replace', 'nodigest.zip=Replace')
    }
    It 'uploads everything into a new release' {
        @(Get-UploadPlan -LocalFiles $script:Local -RemoteAssets @() | ForEach-Object Action) | Should -BeExactly @('Upload', 'Upload', 'Upload', 'Upload')
    }
}

Describe 'Publish checks' {
    BeforeAll {
        $script:WinSums = [ordered]@{ 'P-0.1.0-win-x64.zip' = '1' * 64; 'releases.win-x64.json' = 'a' * 64; 'releases.win-x64.json.sig' = 'c' * 64
            'P-0.1.0-win-arm64.zip' = '4' * 64; 'releases.win-arm64.json' = 'e' * 64; 'releases.win-arm64.json.sig' = 'f' * 64 }
        $script:MacSums = [ordered]@{ 'P-0.1.0-osx-arm64.tar.gz' = '2' * 64; 'releases.osx-arm64.json' = 'b' * 64; 'releases.osx-arm64.json.sig' = 'd' * 64 }
        # The first seven are the Windows files (win-x64 and win-arm64, T-226), the rest the macOS files.
        $script:Complete = @(
            [pscustomobject]@{ name = 'P-0.1.0-win-x64.zip'; digest = "sha256:$('1' * 64)" },
            [pscustomobject]@{ name = 'SHA256SUMS-windows.txt'; digest = "sha256:$('7' * 64)" },
            [pscustomobject]@{ name = 'releases.win-x64.json'; digest = "sha256:$('a' * 64)" },
            [pscustomobject]@{ name = 'releases.win-x64.json.sig'; digest = "sha256:$('c' * 64)" },
            [pscustomobject]@{ name = 'P-0.1.0-win-arm64.zip'; digest = "sha256:$('4' * 64)" },
            [pscustomobject]@{ name = 'releases.win-arm64.json'; digest = "sha256:$('e' * 64)" },
            [pscustomobject]@{ name = 'releases.win-arm64.json.sig'; digest = "sha256:$('f' * 64)" },
            [pscustomobject]@{ name = 'P-0.1.0-osx-arm64.tar.gz'; digest = "sha256:$('2' * 64)" },
            [pscustomobject]@{ name = 'SHA256SUMS-macos.txt'; digest = "sha256:$('8' * 64)" },
            [pscustomobject]@{ name = 'releases.osx-arm64.json'; digest = "sha256:$('b' * 64)" },
            [pscustomobject]@{ name = 'releases.osx-arm64.json.sig'; digest = "sha256:$('d' * 64)" }
        )
        $script:BothSums = [ordered]@{ 'SHA256SUMS-windows.txt' = $script:WinSums; 'SHA256SUMS-macos.txt' = $script:MacSums }
        function Release([object[]] $Assets, [bool] $Draft = $true) { [pscustomobject]@{ isDraft = $Draft; assets = $Assets; url = 'https://example.invalid' } }
    }
    It 'accepts a complete draft' {
        Assert-Problems (Get-PublishProblems -Release (Release $script:Complete) -Tag v0.1.0 -ExpectedOs windows, macos -Checksums $script:BothSums)
    }
    It 'refuses a missing or already published release' {
        Assert-Problems (Get-PublishProblems -Release $null -Tag v0.1.0 -ExpectedOs windows -Checksums @{}) 'no release for v0.1.0'
        Assert-Problems (Get-PublishProblems -Release (Release $script:Complete $false) -Tag v0.1.0 -ExpectedOs windows, macos -Checksums $script:BothSums) 'already published'
    }
    It 'refuses a draft without the macOS files unless incomplete releases are allowed' {
        $windowsOnly = @($script:Complete | Select-Object -First 7)
        $sums = [ordered]@{ 'SHA256SUMS-windows.txt' = $script:WinSums }
        Assert-Problems (Get-PublishProblems -Release (Release $windowsOnly) -Tag v0.1.0 -ExpectedOs windows, macos -Checksums $sums) 'no SHA256SUMS-macos.txt'
        Assert-Problems (Get-PublishProblems -Release (Release $windowsOnly) -Tag v0.1.0 -ExpectedOs @() -Checksums $sums)
    }
    It 'refuses missing, different and unlisted files' {
        $assets = @($script:Complete | Where-Object name -NE 'P-0.1.0-osx-arm64.tar.gz') + @(
            [pscustomobject]@{ name = 'stray.txt'; digest = "sha256:$('3' * 64)" }
        )
        $assets[0] = [pscustomobject]@{ name = 'P-0.1.0-win-x64.zip'; digest = "sha256:$('6' * 64)" }
        Assert-Problems (Get-PublishProblems -Release (Release $assets) -Tag v0.1.0 -ExpectedOs windows, macos -Checksums $script:BothSums) `
            'P-0.1.0-osx-arm64.tar.gz is listed .* but not uploaded', 'Uploaded P-0.1.0-win-x64.zip does not match', 'stray.txt is uploaded but not listed'
    }
    It 'refuses a Windows release without the win-arm64 files (uploadable, user decision 2026-11-16)' {
        # A Windows build of win-x64 only (release-build.ps1 -Runtime win-x64): installations of win-arm64 would find no update.
        $x64Only = @($script:Complete | Where-Object { $_.name -notmatch 'win-arm64' })
        $winSums = [ordered]@{}
        foreach ($name in @($script:WinSums.Keys | Where-Object { $_ -notmatch 'win-arm64' })) { $winSums[$name] = $script:WinSums[$name] }
        $sums = [ordered]@{ 'SHA256SUMS-windows.txt' = $winSums; 'SHA256SUMS-macos.txt' = $script:MacSums }
        Assert-Problems (Get-PublishProblems -Release (Release $x64Only) -Tag v0.1.0 -ExpectedOs windows, macos -Checksums $sums) `
            '^Release v0\.1\.0 has no releases\.win-arm64\.json: installations of win-arm64 would not find the update\.$'
    }
    It 'refuses every file of a RID that must not be released, also when it is listed (generic rule, T-055, T-226)' {
        $blockedConfig = [ordered]@{
            'win-x64'      = [pscustomobject]@{ Os = 'windows'; Default = $true; Uploadable = $true; BlockedReason = $null }
            'win-arm64'    = [pscustomobject]@{ Os = 'windows'; Default = $true; Uploadable = $true; BlockedReason = $null }
            'test-blocked' = [pscustomobject]@{ Os = 'windows'; Default = $true; Uploadable = $false; BlockedReason = 'test only' }
            'osx-arm64'    = [pscustomobject]@{ Os = 'macos'; Default = $true; Uploadable = $true; BlockedReason = $null }
        }
        # The complete draft has no file of the blocked RID, and its feed is not expected.
        Assert-Problems (Get-PublishProblems -Release (Release $script:Complete) -Tag v0.1.0 -ExpectedOs windows, macos -Checksums $script:BothSums -Config $blockedConfig)
        $extra = [ordered]@{ 'P-0.1.0-test-blocked.zip' = '5' * 64; 'P-0.1.0-test-blocked-Setup.exe' = '6' * 64; 'releases.test-blocked.json' = '9' * 64; 'releases.test-blocked.json.sig' = '0' * 64 }
        $winSums = [ordered]@{}
        foreach ($name in $script:WinSums.Keys) { $winSums[$name] = $script:WinSums[$name] }
        foreach ($name in $extra.Keys) { $winSums[$name] = $extra[$name] }
        $assets = @($script:Complete) + @($extra.Keys | ForEach-Object { [pscustomobject]@{ name = $_; digest = "sha256:$($extra[$_])" } })
        $sums = [ordered]@{ 'SHA256SUMS-windows.txt' = $winSums; 'SHA256SUMS-macos.txt' = $script:MacSums }
        $blocked = 'belongs to test-blocked, which must not be released: test only\.$'
        Assert-Problems (Get-PublishProblems -Release (Release $assets) -Tag v0.1.0 -ExpectedOs windows, macos -Checksums $sums -Config $blockedConfig) `
            "^P-0\.1\.0-test-blocked\.zip $blocked", "^P-0\.1\.0-test-blocked-Setup\.exe $blocked", "^releases\.test-blocked\.json $blocked", "^releases\.test-blocked\.json\.sig $blocked"
    }
    It 'refuses a draft without the Velopack feed of a released RID (T-058: <Feed>)' -ForEach @(
        @{ Feed = 'releases.win-x64.json' },
        @{ Feed = 'releases.win-arm64.json' },
        @{ Feed = 'releases.osx-arm64.json' }
    ) {
        $feed = $Feed
        $assets = @($script:Complete | Where-Object name -CNE $feed)
        $sums = [ordered]@{ 'SHA256SUMS-windows.txt' = [ordered]@{}; 'SHA256SUMS-macos.txt' = [ordered]@{} }
        foreach ($name in $script:WinSums.Keys) { $sums['SHA256SUMS-windows.txt'][$name] = $script:WinSums[$name] }
        foreach ($name in $script:MacSums.Keys) { $sums['SHA256SUMS-macos.txt'][$name] = $script:MacSums[$name] }
        $sums[$(if ($feed -match 'win') { 'SHA256SUMS-windows.txt' } else { 'SHA256SUMS-macos.txt' })].Remove($feed)
        Assert-Problems (Get-PublishProblems -Release (Release $assets) -Tag v0.1.0 -ExpectedOs windows, macos -Checksums $sums) "no $([regex]::Escape($feed)): installations of"
        # Allowed incomplete (a trial release): only the uploaded files are checked.
        Assert-Problems (Get-PublishProblems -Release (Release $assets) -Tag v0.1.0 -ExpectedOs @() -Checksums $sums)
    }
    It 'refuses a feed without its signature releases.<RID>.json.sig, also with no OS expected (T-181: <Feed>)' -ForEach @(
        @{ Feed = 'releases.win-x64.json'; SumsFile = 'SHA256SUMS-windows.txt' },
        @{ Feed = 'releases.win-arm64.json'; SumsFile = 'SHA256SUMS-windows.txt' },
        @{ Feed = 'releases.osx-arm64.json'; SumsFile = 'SHA256SUMS-macos.txt' }
    ) {
        $feed = $Feed
        $assets = @($script:Complete | Where-Object name -CNE "$feed.sig")
        $sums = [ordered]@{ 'SHA256SUMS-windows.txt' = [ordered]@{}; 'SHA256SUMS-macos.txt' = [ordered]@{} }
        foreach ($name in $script:WinSums.Keys) { $sums['SHA256SUMS-windows.txt'][$name] = $script:WinSums[$name] }
        foreach ($name in $script:MacSums.Keys) { $sums['SHA256SUMS-macos.txt'][$name] = $script:MacSums[$name] }
        $sums[$SumsFile].Remove("$feed.sig")
        $pattern = "Release v0\.1\.0 has $([regex]::Escape($feed)) but no $([regex]::Escape($feed))\.sig: installed apps that verify the update feed would refuse"
        Assert-Problems (Get-PublishProblems -Release (Release $assets) -Tag v0.1.0 -ExpectedOs windows, macos -Checksums $sums) $pattern
        Assert-Problems (Get-PublishProblems -Release (Release $assets) -Tag v0.1.0 -ExpectedOs @() -Checksums $sums) $pattern
    }
    It 'refuses a draft without the files of an OS and says where to upload them (immutable releases, T-200)' {
        $macOnly = @($script:Complete | Select-Object -Skip 7)
        Assert-Problems (Get-PublishProblems -Release (Release $macOnly) -Tag v0.1.0 -ExpectedOs windows, macos -Checksums ([ordered]@{ 'SHA256SUMS-macos.txt' = $script:MacSums })) `
            'has no SHA256SUMS-windows\.txt: the windows build is not uploaded yet\. Upload it on the windows machine first \(pwsh scripts/release\.ps1 -Version 0\.1\.0\); published releases are immutable \(T-180\)'
        Assert-Problems (Get-PublishProblems -Release (Release $script:Complete $false) -Tag v0.1.0 -ExpectedOs windows, macos -Checksums $script:BothSums) 'already published'
    }
}

Describe 'Immutable releases: retired switches, releases of a tag, files of each OS (pure, T-200)' {
    It 'explains the retired switch <_> with the flow on both machines' -ForEach 'AddToPublished', 'AllowIncomplete' {
        $text = Get-RetiredSwitchProblem -Switch $_ -Version '1.2.0'
        $text | Should -Match "^-$_ is no longer supported \(T-200\)"
        $text | Should -Match 'releases are immutable since 1\.0\.0 \(T-180\)'
        $text | Should -Match 'run pwsh scripts/release\.ps1 -Version 1\.2\.0 on the Windows machine and on the Mac, in either order; the run that completes the draft offers to publish'
        $text | Should -Match '^[\x20-\x7E]+$' -Because 'the messages stay ASCII (child process output)'
        Get-RetiredSwitchProblem -Switch $_ | Should -Match 'release\.ps1 -Version X\.Y\.Z'
    }
    It 'refuses more than one release for a tag only' {
        $one = [pscustomobject]@{ tagName = 'v1.2.0'; isDraft = $true }
        Get-DuplicateReleaseProblems -Tag v1.2.0 -Releases @() | Should -BeNullOrEmpty
        Get-DuplicateReleaseProblems -Tag v1.2.0 -Releases $null | Should -BeNullOrEmpty
        Get-DuplicateReleaseProblems -Tag v1.2.0 -Releases @($one) | Should -BeNullOrEmpty
        $two = @(Get-DuplicateReleaseProblems -Tag v1.2.0 -Releases @($one, [pscustomobject]@{ tagName = 'v1.2.0'; isDraft = $false }))
        $two.Count | Should -Be 1
        $two[0] | Should -Match 'GitHub has 2 releases for v1\.2\.0 \(1 draft\(s\);.*keep the one with the files and delete the other one'
    }
    It 'reports the files of each OS by its checksum file' {
        $release = [pscustomobject]@{ isDraft = $true; assets = @([pscustomobject]@{ name = 'SHA256SUMS-macos.txt' }, [pscustomobject]@{ name = 'LayerPeek-1.2.0-win-x64.zip' }) }
        $status = @(Get-ReleaseOsStatus -Release $release -ExpectedOs macos, windows)
        @($status | ForEach-Object { "$($_.Name)=$($_.Uploaded)" }) | Should -BeExactly @('macOS=True', 'Windows=False')
        @(Get-ReleaseOsStatus -Release $null -ExpectedOs windows | ForEach-Object Uploaded) | Should -BeExactly @($false)
        Get-ExpectedReleaseOs | Should -BeExactly @('macos', 'windows')
        (@(Get-ReleaseOsStatus -Release $release -ExpectedOs linux))[0].Name | Should -BeExactly 'Linux'
        (@(Get-ReleaseOsStatus -Release $release -ExpectedOs linux))[0].ChecksumFile | Should -BeExactly 'SHA256SUMS-linux.txt'
    }
    It 'runs release.ps1 under caffeinate on the Mac only' {
        Get-ReleaseRunCommand -Version 1.2.0 -Os macos | Should -BeExactly 'caffeinate -d -i -u pwsh scripts/release.ps1 -Version 1.2.0'
        Get-ReleaseRunCommand -Version 1.2.0 -Os macos -DryRun | Should -BeExactly 'pwsh scripts/release.ps1 -Version 1.2.0 -DryRun'
        Get-ReleaseRunCommand -Version 1.2.0 -Os windows -Repository o/trial | Should -BeExactly 'pwsh scripts/release.ps1 -Version 1.2.0 -Repo o/trial'
    }
}

Describe 'Files that make an OS visible in a release' {
    It 'tells the files that make an OS visible from the packages (<Name> = <Expected>)' -ForEach @(
        @{ Name = 'SHA256SUMS-windows.txt'; Expected = $true }
        @{ Name = 'SHA256SUMS-macos.txt'; Expected = $true }
        @{ Name = 'releases.win-x64.json'; Expected = $true }
        @{ Name = 'releases.osx-arm64.json'; Expected = $true }
        @{ Name = 'assets.osx-arm64.json'; Expected = $true }
        @{ Name = 'RELEASES-win-x64'; Expected = $true }
        @{ Name = 'releases.win-x64.json.sig'; Expected = $false }
        @{ Name = 'releases.osx-arm64.json.sig'; Expected = $false }
        @{ Name = 'LayerPeek-0.1.0-win-x64.zip'; Expected = $false }
        @{ Name = 'LayerPeek-0.1.0-win-x64-Setup.exe'; Expected = $false }
        @{ Name = 'LayerPeek-0.1.0-osx-arm64-full.nupkg'; Expected = $false }
        @{ Name = 'LayerPeek-0.1.0-osx-arm64.dmg'; Expected = $false }
    ) {
        Test-ReleaseMarkerFileName $Name | Should -Be $Expected
    }
}

Describe 'Update feed signature (T-181)' {
    BeforeAll {
        # The shared test vector of the C# tests (tests/Shared/Fixtures/UpdateFeed): the PowerShell side must agree with
        # LayerPeek.Core.Updates.UpdateFeedVerifier in both directions.
        $script:Vector = Join-Path $script:RepoRoot 'tests' 'Shared' 'Fixtures' 'UpdateFeed'
        $script:VectorFeed = [System.IO.File]::ReadAllBytes((Join-Path $script:Vector 'releases.osx-arm64.json'))
        $script:VectorSignature = [System.IO.File]::ReadAllBytes((Join-Path $script:Vector 'releases.osx-arm64.json.sig'))
        $script:TestPublic = ConvertFrom-FeedPublicKeyPem ([System.IO.File]::ReadAllText((Join-Path $script:Vector 'test-feed-key.public.pem')))
        $script:EncryptedKeyPath = Join-Path $script:Vector 'test-feed-key.private.encrypted.pem'
        $script:PlainKeyPath = Join-Path $script:Vector 'test-feed-key.private.pem'
        $script:TestPassword = 'layerpeek-test-only'
        $script:KeysSourcePath = Join-Path $script:RepoRoot 'src' 'LayerPeek.App' 'Installer' 'UpdateFeedKeys.cs'
        function SecurePassword([string] $Text = $script:TestPassword) { ConvertTo-SecureString $Text -AsPlainText -Force }
        function Open-TestKey { Import-FeedSigningKey -EncryptedPem (Read-FeedSigningKeyFile $script:EncryptedKeyPath) -Password (SecurePassword) }
        function Ascii([string] $Text) { , [System.Text.Encoding]::ASCII.GetBytes($Text) }
        function Verify([byte[]] $Feed = $script:VectorFeed, [string] $Runtime = 'osx-arm64', [byte[]] $Signature = $script:VectorSignature, [object[]] $Keys = @($script:TestPublic)) {
            Test-UpdateFeedSignature -Feed $Feed -Runtime $Runtime -SignatureFile $Signature -TrustedKeys $Keys
        }
        function Get-KeyListSource([string[]] $Pems, [string] $Extra = '') {
            # A minimal UpdateFeedKeys.cs with the given keys in Production, written like the real one (raw string literals).
            $items = @($Pems | ForEach-Object { "        `"`"`"`n" + (($_.Trim() -split "`n" | ForEach-Object { "        $($_.Trim())" }) -join "`n") + "`n        `"`"`"," })
            "internal static class UpdateFeedKeys`n{`n    public static readonly IReadOnlyList<string> Production =`n    [`n$($items -join "`n")$Extra`n    ];`n}`n"
        }
        # Another P-256 key that nobody trusts, and a key of another curve. (Variable names unlike the -ForEach keys below:
        # PowerShell variables ignore case.)
        $otherKey = [System.Security.Cryptography.ECDsa]::Create([System.Security.Cryptography.ECCurve+NamedCurves]::nistP256)
        try { $script:OtherPublic = ConvertFrom-FeedPublicKeyPem $otherKey.ExportSubjectPublicKeyInfoPem() } finally { $otherKey.Dispose() }
        $curve384Key = [System.Security.Cryptography.ECDsa]::Create([System.Security.Cryptography.ECCurve+NamedCurves]::nistP384)
        try { $script:P384Pem = $curve384Key.ExportSubjectPublicKeyInfoPem() } finally { $curve384Key.Dispose() }

        # What must never appear in output, logs or files: the password, every base64 line of both private key files (so
        # also no copy of the encrypted file) and the private scalar D.
        $script:Secrets = [System.Collections.Generic.List[string]]::new()
        $script:Secrets.Add($script:TestPassword)
        foreach ($file in $script:EncryptedKeyPath, $script:PlainKeyPath) {
            foreach ($line in [System.IO.File]::ReadAllLines($file)) { if ($line -cmatch '^[A-Za-z0-9+/=]{16,}$') { $script:Secrets.Add($line) } }
        }
        $secretKey = Open-TestKey
        try {
            $d = $secretKey.ExportParameters($true).D
            $script:Secrets.Add([Convert]::ToBase64String($d))
            $script:Secrets.Add([Convert]::ToHexString($d))
        }
        finally { $secretKey.Dispose() }
        function Assert-NoSecret([AllowEmptyString()] [string] $Text, [string] $Where) {
            foreach ($secret in $script:Secrets) { if ($Text.Contains($secret, [StringComparison]::OrdinalIgnoreCase)) { throw "A secret of the test key appears in $Where." } }
        }
        function Assert-NoSecretInFolder([string] $Folder) {
            foreach ($file in @(Get-ChildItem -LiteralPath $Folder -Recurse -File -Force)) {
                Assert-NoSecret ([System.IO.File]::ReadAllText($file.FullName)) $file.FullName
            }
        }
    }

    It 'verifies the signature of the shared test vector (made by PowerShell, verified by the C# tests too)' {
        Verify | Should -BeTrue
    }
    It 'refuses the vector for a changed feed, another RID or another key, and accepts it during a rotation' {
        $changed = [byte[]] $script:VectorFeed.Clone()
        $changed[20] = $changed[20] -bxor 1
        Verify -Feed $changed | Should -BeFalse
        Verify -Runtime 'win-x64' | Should -BeFalse
        Verify -Keys @($script:OtherPublic) | Should -BeFalse
        Verify -Keys @() | Should -BeFalse
        Verify -Keys @($script:OtherPublic, $script:TestPublic) | Should -BeTrue
    }
    It 'reads the signature file like the app: whitespace around it ignored, anything else malformed (never throws)' {
        $base64 = [System.Text.Encoding]::ASCII.GetString($script:VectorSignature).Trim()
        Verify -Signature (Ascii " `t$base64`r`n`n") | Should -BeTrue
        Verify -Signature (Ascii $base64) | Should -BeTrue
        $sixtyThree = [Convert]::ToBase64String([byte[]]::new(63))
        foreach ($bad in @('', ' ', "`n", "$base64$base64", ($base64.Substring(0, 87) + '*'), ($base64 -replace '\+', '-' -replace '/', '_'),
                $sixtyThree, "$base64 x", ((' ' * 200) + $base64))) {
            Verify -Signature (Ascii $bad) | Should -BeFalse -Because "signature file '$bad'"
        }
        Verify -Signature ([byte[]]::new(0)) | Should -BeFalse
        Verify -Signature (Ascii ($base64 + (' ' * 170))) | Should -BeFalse -Because 'more than 256 bytes'
    }
    It 'builds the signed data like the app: domain prefix, RID, LF, then the exact feed bytes' {
        $data = Get-UpdateFeedSignedData -Feed (Ascii "{`"a`":1}`n") -Runtime 'osx-arm64'
        $data.GetType() | Should -Be ([byte[]])
        [System.Text.Encoding]::ASCII.GetString($data) | Should -BeExactly "LayerPeek-feed-v1`nosx-arm64`n{`"a`":1}`n"
        foreach ($runtime in 'osx/arm64', 'a b', ('x' * 65), 'ü') {
            Assert-ThrowsMatching { Get-UpdateFeedSignedData -Feed (Ascii 'x') -Runtime $runtime } 'must be a RID'
        }
    }
    It 'signs in PowerShell so that the public key of the test vector verifies it (<_>)' -ForEach 'osx-arm64', 'win-x64' {
        $runtime = $_
        $key = Open-TestKey
        try {
            $first = New-UpdateFeedSignature -Key $key -Feed $script:VectorFeed -Runtime $runtime
            $second = New-UpdateFeedSignature -Key $key -Feed $script:VectorFeed -Runtime $runtime
        }
        finally { $key.Dispose() }
        $first | Should -Match '^[A-Za-z0-9+/]{86}==$'
        # ECDSA signatures are randomized: two signatures differ, both verify.
        $second | Should -Not -BeExactly $first
        foreach ($signature in $first, $second) {
            Verify -Runtime $runtime -Signature (Ascii "$signature`n") | Should -BeTrue
            Verify -Runtime ($runtime -eq 'win-x64' ? 'osx-arm64' : 'win-x64') -Signature (Ascii "$signature`n") | Should -BeFalse
        }
    }
    It 'reads the trusted keys from the source of the app: the Debug test key is the fixture key, never a production key' {
        $source = [System.IO.File]::ReadAllText($script:KeysSourcePath)
        $test = @(Get-TrustedFeedKeys $source -ListName 'Test')
        $test.Count | Should -Be 1
        $test[0].Sha256 | Should -BeExactly $script:TestPublic.Sha256
        # Throws when the production list changes shape, so a change can never read as "no keys" silently.
        $production = @(Get-TrustedFeedKeys $source)
        @($production | Where-Object Sha256 -EQ $script:TestPublic.Sha256) | Should -BeNullOrEmpty -Because 'the test key must never sign a release'
    }
    It 'parses a production list with two keys during a rotation, comments included' {
        $source = Get-KeyListSource @($script:OtherPublic.Pem, $script:TestPublic.Pem) "`n        // the old key goes in 1.2.0"
        @(Get-TrustedFeedKeys $source | ForEach-Object Sha256) | Should -BeExactly @($script:OtherPublic.Sha256, $script:TestPublic.Sha256)
        @(Get-TrustedFeedKeys (Get-KeyListSource @())) | Should -BeNullOrEmpty
    }
    It 'refuses a key list it cannot read completely (<Case>)' -ForEach @(
        @{ Case = 'no list'; Source = 'internal static class UpdateFeedKeys { }'; Pattern = 'UpdateFeedKeys\.Production .* was not found' }
        @{ Case = 'a reference to a constant'; Source = "public static readonly IReadOnlyList<string> Production = [ Key2026, ];"; Pattern = 'entries other than raw string PEM literals' }
        @{ Case = 'a private key'; Plain = $true; Pattern = 'must be one PEM PUBLIC KEY' }
        @{ Case = 'a P-384 key'; P384 = $true; Pattern = 'must be an ECDSA P-256 public key' }
        @{ Case = 'a key twice'; Twice = $true; Pattern = 'lists a key twice' }
        @{ Case = 'two declarations (#if DEBUG / #else)'; Conditional = $true; Pattern = 'UpdateFeedKeys\.Production is declared 2 times .*cannot tell which one a Release build trusts' }
    ) {
        $text = if ($Plain) { Get-KeyListSource @([System.IO.File]::ReadAllText($script:PlainKeyPath)) }
        elseif ($P384) { Get-KeyListSource @($script:P384Pem) }
        elseif ($Twice) { Get-KeyListSource @($script:TestPublic.Pem, $script:TestPublic.Pem) }
        elseif ($Conditional) { "#if DEBUG`n" + (Get-KeyListSource @($script:OtherPublic.Pem)) + "#else`n" + (Get-KeyListSource @($script:TestPublic.Pem)) + "#endif`n" }
        else { $Source }
        Assert-ThrowsMatching { Get-TrustedFeedKeys $text } $Pattern
    }
    It 'refuses an empty trusted list and a signing key the list does not trust' {
        Assert-Problems (Get-FeedSigningTrustProblems -TrustedKeys @()) 'UpdateFeedKeys\.Production\) trusts no key yet.*-SkipFeedSignature'
        Assert-Problems (Get-FeedSigningTrustProblems -TrustedKeys @() -PublicKey $script:TestPublic.SubjectPublicKeyInfo) 'trusts no key yet'
        Assert-Problems (Get-FeedSigningTrustProblems -TrustedKeys @($script:OtherPublic) -PublicKey $script:TestPublic.SubjectPublicKeyInfo) `
            "The signing key \(public key SHA-256 $($script:TestPublic.Sha256)\) is not trusted by .* which trusts $($script:OtherPublic.Sha256)"
        Assert-Problems (Get-FeedSigningTrustProblems -TrustedKeys @($script:OtherPublic, $script:TestPublic) -PublicKey $script:TestPublic.SubjectPublicKeyInfo)
        Assert-Problems (Get-FeedSigningTrustProblems -TrustedKeys @($script:TestPublic))
    }
    It 'checks the fingerprint of a build record against the trusted list like a public key (T-197)' {
        Assert-Problems (Get-FeedSigningTrustProblems -TrustedKeys @() -PublicKeySha256 $script:TestPublic.Sha256) 'trusts no key yet'
        Assert-Problems (Get-FeedSigningTrustProblems -TrustedKeys @($script:OtherPublic) -PublicKeySha256 $script:TestPublic.Sha256) `
            "The signing key \(public key SHA-256 $($script:TestPublic.Sha256)\) is not trusted by"
        Assert-Problems (Get-FeedSigningTrustProblems -TrustedKeys @($script:OtherPublic, $script:TestPublic) -PublicKeySha256 $script:TestPublic.Sha256)
    }
    It 'refuses a missing, unencrypted or foreign key file' {
        Assert-ThrowsMatching { Read-FeedSigningKeyFile (Join-Path $script:TempRoot 'no-such-key.pem') } 'does not exist\. Is the key medium connected\?'
        Assert-ThrowsMatching { Read-FeedSigningKeyFile $script:PlainKeyPath } 'is an unencrypted private key.*encrypted PKCS#8 PEM'
        Assert-ThrowsMatching { Read-FeedSigningKeyFile (Join-Path $script:Vector 'test-feed-key.public.pem') } 'expected one encrypted PKCS#8 PEM'
        $large = New-TempFile 'large-key.pem' ('A' * 20000)
        Assert-ThrowsMatching { Read-FeedSigningKeyFile $large } 'is no update feed signing key'
        Read-FeedSigningKeyFile $script:EncryptedKeyPath | Should -Match '-----BEGIN ENCRYPTED PRIVATE KEY-----'
    }
    It 'refuses a wrong password without repeating it' {
        $message = $null
        try { $null = Import-FeedSigningKey -EncryptedPem (Read-FeedSigningKeyFile $script:EncryptedKeyPath) -Password (SecurePassword 'wrong-password-4711') }
        catch { $message = "$_" }
        $message | Should -Match 'cannot be decrypted: wrong password, or the key file is damaged'
        $message | Should -Not -Match 'wrong-password-4711'
    }
    It 'signs every feed of the build in dist, verifies each with the trusted keys and leaves no secret in output or files' {
        $dist = Join-Path $script:TempRoot 'sign-dist'
        $null = New-Item -ItemType Directory -Path $dist
        [System.IO.File]::WriteAllBytes((Join-Path $dist 'releases.osx-arm64.json'), $script:VectorFeed)
        [System.IO.File]::WriteAllText((Join-Path $dist 'releases.win-x64.json'), '{"Assets":[]}')
        [System.IO.File]::WriteAllText((Join-Path $dist 'LayerPeek-0.1.0-osx-arm64.dmg'), 'dmg')
        $output = @(& {
                $key = Open-TestKey
                try { Add-UpdateFeedSignatures -Key $key -DistDirectory $dist -Runtimes 'osx-arm64', 'win-x64' -TrustedKeys @($script:OtherPublic, $script:TestPublic) }
                finally { $key.Dispose() }
            } *>&1)
        @($output | ForEach-Object { Split-Path -Leaf "$_" }) | Should -BeExactly @('releases.osx-arm64.json.sig', 'releases.win-x64.json.sig')
        foreach ($rid in 'osx-arm64', 'win-x64') {
            $signature = [System.IO.File]::ReadAllBytes((Join-Path $dist "releases.$rid.json.sig"))
            [System.Text.Encoding]::ASCII.GetString($signature) | Should -Match '^[A-Za-z0-9+/]{86}==\n$'
            Verify -Feed ([System.IO.File]::ReadAllBytes((Join-Path $dist "releases.$rid.json"))) -Runtime $rid -Signature $signature | Should -BeTrue
        }
        Assert-NoSecret ($output | Out-String) 'the output of Add-UpdateFeedSignatures'
        Assert-NoSecretInFolder $dist
        @(Get-ChildItem -LiteralPath $dist -File | ForEach-Object Name | Sort-Object) | Should -BeExactly @('LayerPeek-0.1.0-osx-arm64.dmg', 'releases.osx-arm64.json', 'releases.osx-arm64.json.sig', 'releases.win-x64.json', 'releases.win-x64.json.sig')
    }
    It 'refuses a missing feed and an existing signature, and deletes a signature the trusted keys do not verify' {
        $dist = Join-Path $script:TempRoot 'sign-refuse'
        $null = New-Item -ItemType Directory -Path $dist
        [System.IO.File]::WriteAllBytes((Join-Path $dist 'releases.osx-arm64.json'), $script:VectorFeed)
        $key = Open-TestKey
        try {
            Assert-ThrowsMatching { Add-UpdateFeedSignatures -Key $key -DistDirectory $dist -Runtimes 'win-x64' -TrustedKeys @($script:TestPublic) } 'no update feed releases\.win-x64\.json of win-x64'
            Assert-ThrowsMatching { Add-UpdateFeedSignatures -Key $key -DistDirectory $dist -Runtimes 'osx-arm64' -TrustedKeys @($script:OtherPublic) } 'does not verify with the keys of src/LayerPeek\.App/Installer/UpdateFeedKeys\.cs; nothing was signed'
            Test-Path -LiteralPath (Join-Path $dist 'releases.osx-arm64.json.sig') | Should -BeFalse
            [System.IO.File]::WriteAllText((Join-Path $dist 'releases.osx-arm64.json.sig'), 'old')
            Assert-ThrowsMatching { Add-UpdateFeedSignatures -Key $key -DistDirectory $dist -Runtimes 'osx-arm64' -TrustedKeys @($script:TestPublic) } 'Release file already exists'
        }
        finally { $key.Dispose() }
    }
    It 'creates a key pair (encrypted private key, public key for UpdateFeedKeys.Production) that signs verifiable feeds' {
        $folder = Join-Path $script:TempRoot 'new-key'
        $null = New-Item -ItemType Directory -Path $folder
        $private = Join-Path $folder 'feed-key.pem'
        $public = Join-Path $folder 'feed-key.public.pem'
        $password = 'correct horse battery staple'
        Assert-ThrowsMatching { New-UpdateFeedSigningKey -Path $private -PublicKeyPath $public -Password (SecurePassword 'too-short') } 'at least 16 characters'
        @(Get-ChildItem -LiteralPath $folder) | Should -BeNullOrEmpty
        $created = New-UpdateFeedSigningKey -Path $private -PublicKeyPath $public -Password (SecurePassword $password)
        $trusted = ConvertFrom-FeedPublicKeyPem ([System.IO.File]::ReadAllText($public))
        $created.PublicKeySha256 | Should -BeExactly $trusted.Sha256
        (ConvertFrom-FeedPublicKeyPem $created.PublicKeyPem).Sha256 | Should -BeExactly $trusted.Sha256
        $text = Read-FeedSigningKeyFile $private
        $text | Should -Not -Match 'BEGIN PRIVATE KEY'
        if (-not $IsWindows) { (Get-Item -LiteralPath $private).UnixFileMode | Should -Be ([System.IO.UnixFileMode]'UserRead, UserWrite') }
        $key = Import-FeedSigningKey -EncryptedPem $text -Password (SecurePassword $password)
        try { $signature = New-UpdateFeedSignature -Key $key -Feed $script:VectorFeed -Runtime 'osx-arm64' }
        finally { $key.Dispose() }
        Verify -Signature (Ascii $signature) -Keys @($trusted) | Should -BeTrue
        Assert-ThrowsMatching { New-UpdateFeedSigningKey -Path $private -PublicKeyPath (Join-Path $folder 'other.pem') -Password (SecurePassword $password) } 'already exists; a key file is never overwritten'
    }
    It 'uploads every feed signature before the feeds, with the packages (Get-UploadBatches)' {
        $paths = @('d/LayerPeek-0.1.0-osx-arm64.dmg', 'd/releases.osx-arm64.json', 'd/releases.osx-arm64.json.sig', 'd/SHA256SUMS-macos.txt',
            'd/assets.osx-arm64.json', 'd/LayerPeek-0.1.0-osx-arm64-full.nupkg', 'd/RELEASES-osx-arm64')
        $batches = @(Get-UploadBatches -Paths $paths)
        $batches.Count | Should -Be 2
        @($batches[0].Files | Split-Path -Leaf) | Should -BeExactly @('LayerPeek-0.1.0-osx-arm64.dmg', 'releases.osx-arm64.json.sig', 'LayerPeek-0.1.0-osx-arm64-full.nupkg')
        @($batches[1].Files | Split-Path -Leaf) | Should -BeExactly @('releases.osx-arm64.json', 'SHA256SUMS-macos.txt', 'assets.osx-arm64.json', 'RELEASES-osx-arm64')
        @(Get-UploadBatches -Paths @('d/releases.osx-arm64.json')).Count | Should -Be 1
        @(Get-UploadBatches -Paths @()) | Should -BeNullOrEmpty
    }
    Context 'the key twice: checked before the build, read and decrypted again for signing (decision of question 17)' {
        BeforeAll {
            function New-SigningSetup([string] $Name) {
                # A key folder (the "key medium") with a copy of the encrypted test key, and a dist folder with one feed.
                $root = Join-Path $script:TempRoot $Name
                $medium = Join-Path $root 'medium'
                $dist = Join-Path $root 'dist'
                $null = New-Item -ItemType Directory -Path $medium, $dist
                $keyPath = Join-Path $medium 'feed-key.pem'
                Copy-Item -LiteralPath $script:EncryptedKeyPath -Destination $keyPath
                [System.IO.File]::WriteAllBytes((Join-Path $dist 'releases.osx-arm64.json'), $script:VectorFeed)
                [pscustomobject]@{ Root = $root; Medium = $medium; Dist = $dist; KeyPath = $keyPath }
            }
            function Assert-Disposed([System.Security.SecureString] $Password) {
                { $null = $Password.Copy() } | Should -Throw -Because 'every password copy is disposed right after use'
            }
        }
        BeforeEach {
            # Every password "typed" into a prompt (the test password), kept here to prove that the scripts dispose it.
            $script:Typed = [System.Collections.Generic.List[System.Security.SecureString]]::new()
            $script:WrongFirst = $false
            Mock Read-Host -ModuleName ReleaseTools -ParameterFilter { $AsSecureString } {
                $text = if ($script:WrongFirst -and $script:Typed.Count -eq 0) { 'wrong-password-4711' } else { $script:TestPassword }
                $typed = ConvertTo-SecureString $text -AsPlainText -Force
                $script:Typed.Add($typed)
                $typed
            }
        }

        It 'checks the key before the build and keeps neither the key, its text nor the password' {
            $setup = New-SigningSetup 'twice-check'
            $output = @(& { Confirm-FeedSigningKey -KeyPath $setup.KeyPath -TrustedKeys @($script:OtherPublic, $script:TestPublic) } *>&1)
            $checked = @($output | Where-Object { $_ -is [pscustomobject] })
            $checked.Count | Should -Be 1
            @($checked[0].PSObject.Properties.Name) | Should -BeExactly @('KeyPath', 'PublicKeySha256')
            $checked[0].KeyPath | Should -BeExactly $setup.KeyPath
            $checked[0].PublicKeySha256 | Should -BeExactly $script:TestPublic.Sha256
            Assert-NoSecret ($output | Out-String) 'the output of Confirm-FeedSigningKey'
            Should -Invoke Read-Host -ModuleName ReleaseTools -ParameterFilter { $AsSecureString } -Times 1 -Exactly
            Assert-Disposed $script:Typed[0]
        }
        It 'disposes the decrypted key and the copy of a given password, and leaves the given password to its owner' {
            $setup = New-SigningSetup 'twice-dispose'
            $script:Opened = [System.Collections.Generic.List[object]]::new()
            Mock Import-FeedSigningKey -ModuleName ReleaseTools {
                $key = [System.Security.Cryptography.ECDsa]::Create()
                $key.ImportFromEncryptedPem($EncryptedPem, $script:TestPassword)
                $script:Opened.Add([pscustomobject]@{ Key = $key; Password = $Password })
                $key
            }
            $given = SecurePassword
            try {
                $checked = Confirm-FeedSigningKey -KeyPath $setup.KeyPath -TrustedKeys @($script:TestPublic) -Password $given
                $null = Invoke-FeedSigning -KeyPath $checked.KeyPath -ExpectedPublicKeySha256 $checked.PublicKeySha256 -TrustedKeys @($script:TestPublic) `
                    -DistDirectory $setup.Dist -Runtimes 'osx-arm64' -Password $given
                $script:Opened.Count | Should -Be 2 -Because 'the key is decrypted once to check it and once to sign'
                foreach ($opened in $script:Opened) {
                    { $null = $opened.Key.ExportSubjectPublicKeyInfo() } | Should -Throw -Because 'the key is disposed after each step'
                    [object]::ReferenceEquals($opened.Password, $given) | Should -BeFalse -Because 'the scripts work on a copy'
                    Assert-Disposed $opened.Password
                }
                $given.Length | Should -Be $script:TestPassword.Length -Because 'the caller disposes its own password'
                Should -Invoke Read-Host -ModuleName ReleaseTools -Times 0 -Exactly
            }
            finally { $given.Dispose() }
        }
        It 'reads the key file again and asks for the password a second time to sign' {
            $setup = New-SigningSetup 'twice-sign'
            Mock Read-FeedSigningKeyFile -ModuleName ReleaseTools { [System.IO.File]::ReadAllText($Path) }
            $checked = Confirm-FeedSigningKey -KeyPath $setup.KeyPath -TrustedKeys @($script:TestPublic)
            Should -Invoke Read-FeedSigningKeyFile -ModuleName ReleaseTools -Times 1 -Exactly
            $output = @(& { Invoke-FeedSigning -KeyPath $checked.KeyPath -ExpectedPublicKeySha256 $checked.PublicKeySha256 -TrustedKeys @($script:TestPublic) -DistDirectory $setup.Dist -Runtimes 'osx-arm64' } *>&1)
            Should -Invoke Read-FeedSigningKeyFile -ModuleName ReleaseTools -ParameterFilter { $Path -ceq $setup.KeyPath } -Times 2 -Exactly
            Should -Invoke Read-Host -ModuleName ReleaseTools -ParameterFilter { $AsSecureString -and $Prompt -match 'second time: sign the update feeds' } -Times 1 -Exactly
            Should -Invoke Read-Host -ModuleName ReleaseTools -ParameterFilter { $AsSecureString } -Times 2 -Exactly
            $script:Typed.Count | Should -Be 2
            foreach ($typed in $script:Typed) { Assert-Disposed $typed }
            $signature = [System.IO.File]::ReadAllBytes((Join-Path $setup.Dist 'releases.osx-arm64.json.sig'))
            Verify -Signature $signature | Should -BeTrue
            Assert-NoSecret ($output | Out-String) 'the output of Invoke-FeedSigning'
            Assert-NoSecretInFolder $setup.Dist
        }
        It 'names the purpose of the signing in the password prompt (release-build.ps1 -SignOnly asks once, T-197)' {
            $setup = New-SigningSetup 'twice-purpose'
            $null = Invoke-FeedSigning -KeyPath $setup.KeyPath -ExpectedPublicKeySha256 $script:TestPublic.Sha256 -TrustedKeys @($script:TestPublic) -DistDirectory $setup.Dist -Runtimes 'osx-arm64' -Purpose 'sign the update feeds of the finished build'
            Should -Invoke Read-Host -ModuleName ReleaseTools -ParameterFilter { $AsSecureString -and $Prompt -match '\(sign the update feeds of the finished build\)$' } -Times 1 -Exactly
            Should -Invoke Read-Host -ModuleName ReleaseTools -ParameterFilter { $AsSecureString } -Times 1 -Exactly
            Verify -Signature ([System.IO.File]::ReadAllBytes((Join-Path $setup.Dist 'releases.osx-arm64.json.sig'))) | Should -BeTrue
        }
        It 'lets a wrongly typed password be typed again, but tries a given password only once' {
            $setup = New-SigningSetup 'twice-retype'
            $checked = Confirm-FeedSigningKey -KeyPath $setup.KeyPath -TrustedKeys @($script:TestPublic) -Password (SecurePassword)
            $script:WrongFirst = $true
            $output = @(& { Invoke-FeedSigning -KeyPath $checked.KeyPath -ExpectedPublicKeySha256 $checked.PublicKeySha256 -TrustedKeys @($script:TestPublic) -DistDirectory $setup.Dist -Runtimes 'osx-arm64' } *>&1)
            ($output | Out-String) | Should -Match 'cannot be decrypted: wrong password.*Try again \(1 of 3 attempts failed\)'
            Assert-NoSecret ($output | Out-String) 'the output of Invoke-FeedSigning'
            $output | Should -Not -Match 'wrong-password-4711'
            $script:Typed.Count | Should -Be 2
            foreach ($typed in $script:Typed) { Assert-Disposed $typed }
            Test-Path -LiteralPath (Join-Path $setup.Dist 'releases.osx-arm64.json.sig') | Should -BeTrue
            Remove-Item -LiteralPath (Join-Path $setup.Dist 'releases.osx-arm64.json.sig')
            Assert-ThrowsMatching { Invoke-FeedSigning -KeyPath $checked.KeyPath -ExpectedPublicKeySha256 $checked.PublicKeySha256 -TrustedKeys @($script:TestPublic) -DistDirectory $setup.Dist -Runtimes 'osx-arm64' -Password (SecurePassword 'wrong-password-4711') } 'cannot be decrypted: wrong password'
            Should -Invoke Read-Host -ModuleName ReleaseTools -ParameterFilter { $AsSecureString } -Times 2 -Exactly
        }
        It 'refuses a key file at the end that is not the key checked before the build, and signs nothing' {
            $setup = New-SigningSetup 'twice-swapped'
            $checked = Confirm-FeedSigningKey -KeyPath $setup.KeyPath -TrustedKeys @($script:TestPublic) -Password (SecurePassword)
            # Another key with the same password at the same path (another medium), even one the app trusts.
            Remove-Item -LiteralPath $setup.KeyPath
            $other = New-UpdateFeedSigningKey -Path $setup.KeyPath -PublicKeyPath (Join-Path $setup.Root 'other.public.pem') -Password (SecurePassword)
            $trustedOther = ConvertFrom-FeedPublicKeyPem $other.PublicKeyPem
            $message = $null
            try { $null = Invoke-FeedSigning -KeyPath $checked.KeyPath -ExpectedPublicKeySha256 $checked.PublicKeySha256 -TrustedKeys @($script:TestPublic, $trustedOther) -DistDirectory $setup.Dist -Runtimes 'osx-arm64' -Password (SecurePassword) }
            catch { $message = "$_" }
            $message | Should -Match "\(public key SHA-256 $($other.PublicKeySha256)\) is not the key checked before the build \(public key SHA-256 $($script:TestPublic.Sha256)\).*Nothing was signed"
            Assert-NoSecret $message 'the error'
            Test-Path -LiteralPath (Join-Path $setup.Dist 'releases.osx-arm64.json.sig') | Should -BeFalse
        }
        It 'waits for a key medium disconnected before signing: asks to connect it and tries again' {
            $setup = New-SigningSetup 'twice-reconnect'
            $checked = Confirm-FeedSigningKey -KeyPath $setup.KeyPath -TrustedKeys @($script:TestPublic) -Password (SecurePassword)
            Remove-Item -LiteralPath $setup.KeyPath
            $script:Retries = 0
            $script:Reconnect = $setup
            Mock Read-Host -ModuleName ReleaseTools -ParameterFilter { -not $AsSecureString } {
                # The first Enter comes before the medium is connected again, the second after it.
                $script:Retries++
                if ($script:Retries -ge 2) { Copy-Item -LiteralPath $script:EncryptedKeyPath -Destination $script:Reconnect.KeyPath }
                ''
            }
            $output = @(& { Invoke-FeedSigning -KeyPath $checked.KeyPath -ExpectedPublicKeySha256 $checked.PublicKeySha256 -TrustedKeys @($script:TestPublic) -DistDirectory $setup.Dist -Runtimes 'osx-arm64' -Password (SecurePassword) } *>&1)
            $script:Retries | Should -Be 2
            Should -Invoke Read-Host -ModuleName ReleaseTools -ParameterFilter { -not $AsSecureString -and $Prompt -match 'is not there \(key medium disconnected\?\)\. Connect the key medium and press Enter to try again' } -Times 2 -Exactly
            Verify -Signature ([System.IO.File]::ReadAllBytes((Join-Path $setup.Dist 'releases.osx-arm64.json.sig'))) | Should -BeTrue
            Assert-NoSecret ($output | Out-String) 'the output of Invoke-FeedSigning'
        }
        It 'stops with a clear message when the key medium is missing at the end and the user aborts (<Case>)' -ForEach @(
            @{ Case = 'non-interactive session'; Answer = 'throw'; Pattern = 'is not there for signing \(key medium disconnected\?\) and this session is not interactive, so the script cannot wait for it\. The packages are built, but the update feeds are not signed and this build cannot be uploaded yet\. Connect the key medium and sign the finished build without building it again: pwsh scripts/release-build\.ps1 -SignOnly' }
            @{ Case = 'end of the input'; Answer = 'null'; Pattern = 'this session is not interactive, so the script cannot wait for it' }
            @{ Case = 'abort'; Answer = ' Abort '; Pattern = 'Signing aborted: the update feed signing key .* is not there\. The packages are built, but the update feeds are not signed.*release-build\.ps1 -SignOnly' }
        ) {
            $setup = New-SigningSetup "twice-missing-$($Answer.Trim())"
            $checked = Confirm-FeedSigningKey -KeyPath $setup.KeyPath -TrustedKeys @($script:TestPublic) -Password (SecurePassword)
            Remove-Item -LiteralPath $setup.KeyPath
            $script:Answer = $Answer
            Mock Read-Host -ModuleName ReleaseTools -ParameterFilter { -not $AsSecureString } {
                switch ($script:Answer) { 'throw' { throw 'PowerShell is in NonInteractive mode. Read and Prompt functionality is not available.' } 'null' { $null } default { $script:Answer } }
            }
            Assert-ThrowsMatching { Invoke-FeedSigning -KeyPath $checked.KeyPath -ExpectedPublicKeySha256 $checked.PublicKeySha256 -TrustedKeys @($script:TestPublic) -DistDirectory $setup.Dist -Runtimes 'osx-arm64' -Password (SecurePassword) } $Pattern
            Should -Invoke Read-Host -ModuleName ReleaseTools -ParameterFilter { -not $AsSecureString } -Times 1 -Exactly
            Test-Path -LiteralPath (Join-Path $setup.Dist 'releases.osx-arm64.json.sig') | Should -BeFalse
        }
    }

    It 'marks a build of -SkipFeedSignature in build-info.json and signs the feeds before the checksum file (release-build.ps1)' {
        $script = [System.IO.File]::ReadAllText((Join-Path $script:RepoRoot 'scripts' 'release-build.ps1'))
        $script | Should -Match "Status = 'skipped'"
        $script | Should -Match "FeedSignature = \`$feedSigning \? \[ordered\]@\{ Status = 'pending'"
        # The signing (a function, shared with -SignOnly, T-197) comes before the checksum file; in the build it runs after
        # packaging, right after the pending build record is written.
        $script.IndexOf('Invoke-FeedSigning ') | Should -BeLessThan $script.IndexOf('Write-Sha256Sums')
        $main = $script.Substring($script.IndexOf('foreach ($step in @($packagingSteps'))
        $main.IndexOf('Write-BuildInfo $buildInfo $releaseDir') | Should -BeGreaterThan 0
        $main.IndexOf('Add-FeedSignatureFiles ') | Should -BeGreaterThan $main.IndexOf('Write-BuildInfo $buildInfo $releaseDir')
        $main.IndexOf('Complete-BuildOutput ') | Should -BeGreaterThan $main.IndexOf('Add-FeedSignatureFiles ')
        # The key is checked before the long build, and only its path and fingerprint are kept until the signing (question 17).
        $script.IndexOf('$feedSigning = Get-FeedSigning') | Should -BeLessThan $script.IndexOf("Invoke-Native 'dotnet build (Release)'")
        $script.IndexOf('Confirm-FeedSigningKey ') | Should -BeLessThan $script.IndexOf("Invoke-Native 'dotnet build (Release)'")
        $script | Should -Match '\[pscustomobject\]@\{ KeyPath = \$checked\.KeyPath; PublicKeySha256 = \$checked\.PublicKeySha256; TrustedKeys = \$trusted \}'
        foreach ($kept in 'EncryptedPem', 'Import-FeedSigningKey', 'Read-FeedSigningKeyFile', '.Password', 'Copy()') {
            $script.Contains($kept) | Should -BeFalse -Because "release-build.ps1 must not hold the key or the password itself ($kept)"
        }
    }

    Context 'release-build.ps1: the signing key before the build (sandbox repository)' -Skip:(-not ($IsWindows -or $IsMacOS)) {
        BeforeAll {
            # A throw-away repository with only what release-build.ps1 reads before the build: the scripts, the version and
            # UpdateFeedKeys.cs (its Production list set per test). There is no build/FFmpeg.targets (T-199: nothing is
            # fetched), no solution, no package list and no tool manifest there, so a run that gets past the key check stops
            # right after it, before anything is fetched, built or deleted.
            $script:Sandbox = Join-Path $script:TempRoot 'sign-repo'
            $null = New-Item -ItemType Directory -Path (Join-Path $script:Sandbox 'scripts' 'ReleaseTools'), (Join-Path $script:Sandbox 'src' 'LayerPeek.App' 'Installer')
            Copy-Item -LiteralPath (Join-Path $script:RepoRoot 'scripts' 'release-build.ps1') -Destination (Join-Path $script:Sandbox 'scripts')
            Copy-Item -LiteralPath (Join-Path $script:RepoRoot 'scripts' 'ReleaseTools' 'ReleaseTools.psm1') -Destination (Join-Path $script:Sandbox 'scripts' 'ReleaseTools')
            Copy-Item -LiteralPath (Join-Path $script:RepoRoot 'Directory.Build.props') -Destination $script:Sandbox
            $script:SandboxKeys = Join-Path $script:Sandbox 'src' 'LayerPeek.App' 'Installer' 'UpdateFeedKeys.cs'
            $script:RealKeysSource = [System.IO.File]::ReadAllText((Join-Path $script:RepoRoot 'src' 'LayerPeek.App' 'Installer' 'UpdateFeedKeys.cs'))
            $null = G $script:Sandbox init --quiet
            $null = G $script:Sandbox add --all
            $null = G $script:Sandbox commit --quiet --message 'sandbox'
            $script:SandboxBuild = Join-Path $script:Sandbox 'scripts' 'release-build.ps1'
            $script:KeyHash = Get-FileSha256 $script:EncryptedKeyPath

            function Set-SandboxProductionKeys([string[]] $Pems) {
                # The real UpdateFeedKeys.cs with another Production list (raw string literals, as written in the app).
                $items = @($Pems | ForEach-Object { "        `"`"`"`n" + (($_.Trim() -split "`n" | ForEach-Object { "        $($_.Trim())" }) -join "`n") + "`n        `"`"`"," })
                $list = if ($items.Count -gt 0) { "[`n$($items -join "`n")`n    ];" } else { '[];' }
                $text = [regex]::Replace($script:RealKeysSource, '(?s)(IReadOnlyList<string>\s+Production\s*=\s*)\[.*?\];', { param($m) $m.Groups[1].Value + $list })
                [System.IO.File]::WriteAllText($script:SandboxKeys, $text)
            }
            function Invoke-SandboxBuild {
                # The build script in a child pwsh. -Password goes in as a SecureString made in the child from an environment
                # variable of this test only (the test password is public); -KeyVariable sets LAYERPEEK_FEED_SIGNING_KEY.
                param([string[]] $Arguments = @(), [string] $Password, [string] $KeyVariable)
                $saved = @{}
                $environment = @{ LAYERPEEK_FEED_SIGNING_KEY = $KeyVariable; LAYERPEEK_TEST_FEED_KEY_PASSWORD = $Password }
                foreach ($name in $environment.Keys) { $saved[$name] = [Environment]::GetEnvironmentVariable($name); [Environment]::SetEnvironmentVariable($name, $environment[$name]) }
                try {
                    $quoted = @($Arguments | ForEach-Object { if ($_ -cmatch '^-[A-Za-z]+$') { $_ } else { "'$($_ -replace "'", "''")'" } }) -join ' '
                    $passwordArgument = if ($Password) { '-FeedSigningKeyPassword (ConvertTo-SecureString $env:LAYERPEEK_TEST_FEED_KEY_PASSWORD -AsPlainText -Force)' } else { '' }
                    $command = "& '$($script:SandboxBuild -replace "'", "''")' $quoted $passwordArgument; exit `$LASTEXITCODE"
                    $output = Invoke-Pwsh -NoProfile -NonInteractive -Command $command 2>&1 | Out-String
                    [pscustomobject]@{ ExitCode = $LASTEXITCODE; Output = $output }
                }
                finally {
                    foreach ($name in $saved.Keys) { [Environment]::SetEnvironmentVariable($name, $saved[$name]) }
                }
            }
            function Assert-NothingBuilt {
                Test-Path -LiteralPath (Join-Path $script:Sandbox 'artifacts') | Should -BeFalse
                Get-FileSha256 $script:EncryptedKeyPath | Should -BeExactly $script:KeyHash
                Assert-NoSecretInFolder (Join-Path $script:Sandbox 'scripts')
            }
        }
        BeforeEach { Set-SandboxProductionKeys @($script:TestPublic.Pem) }

        It 'fails without a key, before anything is built' {
            $result = Invoke-SandboxBuild
            $result.ExitCode | Should -Be 1 -Because $result.Output
            $result.Output | Should -Match 'Release build FAILED: No update feed signing key\. Connect the key medium and pass -FeedSigningKey <path> or set LAYERPEEK_FEED_SIGNING_KEY'
            $result.Output | Should -Match '-SkipFeedSignature'
            Assert-NothingBuilt
        }
        It 'refuses -SkipFeedSignature together with a key' {
            $result = Invoke-SandboxBuild @('-SkipFeedSignature', '-FeedSigningKey', $script:EncryptedKeyPath)
            $result.ExitCode | Should -Be 1 -Because $result.Output
            $result.Output | Should -Match 'do not pass -FeedSigningKey or -FeedSigningKeyPassword with it'
            Assert-NothingBuilt
        }
        It 'refuses a missing key file (environment variable) and an unencrypted key (parameter)' {
            $missing = Invoke-SandboxBuild -KeyVariable (Join-Path $script:TempRoot 'unplugged' 'key.pem')
            $missing.ExitCode | Should -Be 1 -Because $missing.Output
            $missing.Output | Should -Match 'does not exist\. Is the key medium connected\?'
            $plain = Invoke-SandboxBuild @('-FeedSigningKey', $script:PlainKeyPath)
            $plain.ExitCode | Should -Be 1 -Because $plain.Output
            $plain.Output | Should -Match 'is an unencrypted private key'
            Assert-NoSecret $plain.Output 'the build output'
            Assert-NothingBuilt
        }
        It 'refuses every key while UpdateFeedKeys.Production is empty, without asking for the password' {
            Set-SandboxProductionKeys @()
            $result = Invoke-SandboxBuild @('-FeedSigningKey', $script:EncryptedKeyPath)
            $result.ExitCode | Should -Be 1 -Because $result.Output
            $result.Output | Should -Match 'UpdateFeedKeys\.Production\) trusts no key yet'
            $result.Output | Should -Not -Match 'not interactive'
            Assert-NothingBuilt
        }
        It 'refuses a key that the app does not trust, without printing a secret' {
            Set-SandboxProductionKeys @($script:OtherPublic.Pem)
            $result = Invoke-SandboxBuild @('-FeedSigningKey', $script:EncryptedKeyPath) -Password $script:TestPassword
            $result.ExitCode | Should -Be 1 -Because $result.Output
            $result.Output | Should -Match "The signing key \(public key SHA-256 $($script:TestPublic.Sha256)\) is not trusted by"
            Assert-NoSecret $result.Output 'the build output'
            Assert-NothingBuilt
        }
        It 'needs the password: refuses a wrong one and a non-interactive run without one' {
            $wrong = Invoke-SandboxBuild @('-FeedSigningKey', $script:EncryptedKeyPath) -Password 'wrong-password-4711'
            $wrong.ExitCode | Should -Be 1 -Because $wrong.Output
            $wrong.Output | Should -Match 'cannot be decrypted: wrong password'
            $wrong.Output | Should -Not -Match 'wrong-password-4711'
            $none = Invoke-SandboxBuild -KeyVariable $script:EncryptedKeyPath
            $none.ExitCode | Should -Be 1 -Because $none.Output
            $none.Output | Should -Match 'this session is not interactive.*-FeedSigningKeyPassword'
            Assert-NothingBuilt
        }
        It 'accepts a trusted key before the build and prints only the SHA-256 of its public key, never a secret' {
            $result = Invoke-SandboxBuild @('-FeedSigningKey', $script:EncryptedKeyPath) -Password $script:TestPassword
            $result.Output | Should -Match "Update feed signing key accepted \(public key SHA-256 $($script:TestPublic.Sha256), trusted by UpdateFeedKeys\.Production\)\. Keep the key medium connected: the feeds are signed with it at the end of the build, and the password is asked for again then\."
            $result.Output | Should -Not -Match 'may be disconnected'
            # The sandbox has nothing to build: the run stops right after the key check.
            $result.ExitCode | Should -Be 1 -Because $result.Output
            $result.Output | Should -Match 'Release build FAILED'
            Assert-NoSecret $result.Output 'the build output'
            Assert-NothingBuilt
        }
    }
}

Describe 'Velopack packaging (T-017)' {
    BeforeAll {
        $script:VpkArguments = Get-VelopackPackArguments -Version '0.1.0' -Runtime 'win-x64' -PublishDirectory 'P:\publish\win-x64' `
            -OutputDirectory 'P:\velopack\out' -ReleaseNotesFile 'P:\velopack\notes.md' -IconFile 'P:\repo\app-icon.ico'
        function Option([string[]] $Arguments, [string] $Name) {
            $index = [array]::IndexOf($Arguments, $Name)
            if ($index -lt 0) { throw "Option $Name is missing: $($Arguments -join ' ')" }
            if (@($Arguments | Where-Object { $_ -ceq $Name }).Count -ne 1) { throw "Option $Name is given more than once." }
            $Arguments[$index + 1]
        }
    }
    It 'runs vpk pack without its own update check' {
        $script:VpkArguments[0..2] | Should -BeExactly @('vpk', '--skip-updates', 'pack')
    }
    It 'packs the app as LayerPeek with the AppUserModelID of the app (<Name> <Value>)' -ForEach @(
        @{ Name = '--packId'; Value = 'LayerPeek' },
        @{ Name = '--packTitle'; Value = 'LayerPeek' },
        @{ Name = '--aumid'; Value = 'LayerPeek' },
        @{ Name = '--mainExe'; Value = 'LayerPeek.exe' },
        @{ Name = '--shortcuts'; Value = 'StartMenuRoot' },
        @{ Name = '--delta'; Value = 'None' },
        @{ Name = '--packVersion'; Value = '0.1.0' },
        @{ Name = '--packDir'; Value = 'P:\publish\win-x64' },
        @{ Name = '--outputDir'; Value = 'P:\velopack\out' },
        @{ Name = '--releaseNotes'; Value = 'P:\velopack\notes.md' },
        @{ Name = '--icon'; Value = 'P:\repo\app-icon.ico' }
    ) {
        Option $script:VpkArguments $Name | Should -BeExactly $Value
    }
    It 'uses the RID as channel and runtime (<_>)' -ForEach 'win-x64' {
        $arguments = Get-VelopackPackArguments -Version '0.1.0' -Runtime $_ -PublishDirectory 'p' -OutputDirectory 'o' -ReleaseNotesFile 'n' -IconFile 'i'
        Option $arguments '--channel' | Should -BeExactly $_
        Option $arguments '-r' | Should -BeExactly $_
    }
    It 'makes no Portable.zip, no desktop or Startup shortcut and signs nothing' {
        $script:VpkArguments | Should -Contain '--noPortable'
        ($script:VpkArguments -join ' ') | Should -Not -Match 'Desktop|Startup|--sign|--msi|--framework'
    }
    It 'names Setup.exe like the archive and keeps the names of the feed files' {
        $map = Get-VelopackOutputMap -Version '0.1.0' -Runtime 'win-x64'
        @($map.Keys) | Should -BeExactly @('LayerPeek-0.1.0-win-x64-full.nupkg', 'releases.win-x64.json', 'assets.win-x64.json', 'RELEASES-win-x64', 'LayerPeek-win-x64-Setup.exe')
        @($map.Values) | Should -BeExactly @('LayerPeek-0.1.0-win-x64-full.nupkg', 'releases.win-x64.json', 'assets.win-x64.json', 'RELEASES-win-x64', 'LayerPeek-0.1.0-win-x64-Setup.exe')
        Get-VelopackSetupFileName -Version '0.2.0' -Runtime 'win-x64' | Should -BeExactly 'LayerPeek-0.2.0-win-x64-Setup.exe'
    }
    It 'gives Linux the AppImage named per version, the feed and the package (T-266)' {
        $map = Get-VelopackOutputMap -Version '1.2.3' -Runtime 'linux-x64'
        @($map.Keys) | Should -BeExactly @('LayerPeek-1.2.3-linux-x64-full.nupkg', 'releases.linux-x64.json', 'assets.linux-x64.json', 'RELEASES-linux-x64', 'LayerPeek-linux-x64.AppImage')
        @($map.Values) | Should -BeExactly @('LayerPeek-1.2.3-linux-x64-full.nupkg', 'releases.linux-x64.json', 'assets.linux-x64.json', 'RELEASES-linux-x64', 'LayerPeek-1.2.3-linux-x64.AppImage')
        @(Get-VelopackWorkFileNames 'linux-x64') | Should -BeNullOrEmpty
    }
    It 'packs the AppImage in the build container with the release notes as base64 (T-266)' {
        $arguments = @(Get-LinuxAppImagePackArguments -Version '1.2.3' -Runtime 'linux-x64' -ReleaseNotes "### Added`n`n- Linux.`n")
        $arguments[0..5] | Should -BeExactly @('--export', 'artifacts/release/1.2.3/velopack-linux-x64', '--', 'bash', '-c', "rm -rf 'artifacts/release/1.2.3/velopack-linux-x64' && bash build/linux/pack-appimage.sh `"`$@`"")
        $arguments[6..9] | Should -BeExactly @('pack-appimage', '1.2.3', 'linux-x64', 'artifacts/release/1.2.3/publish/linux-x64')
        $arguments[10] | Should -BeExactly 'artifacts/release/1.2.3/velopack-linux-x64'
        [System.Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($arguments[11])) | Should -BeExactly "### Added`n`n- Linux.`n"
        $arguments[12..13] | Should -BeExactly @((Get-VelopackSettings).Title, (Get-VelopackSettings).Authors)
        Test-Path -LiteralPath (Join-Path $script:RepoRoot 'build' 'linux' 'pack-appimage.sh') -PathType Leaf | Should -BeTrue
    }
    It 'checks the AppDir of the AppImage: updater, manifest, both .desktop files, icons, no debug symbols (T-266)' {
        $appDir = Join-Path $TestDrive 'squashfs-root'
        $bin = Join-Path $appDir 'usr' 'bin'
        $null = New-Item -ItemType Directory -Path $bin, (Join-Path $appDir 'usr' 'share' 'applications')
        foreach ($name in 'LayerPeek', 'UpdateNix') { Set-Content -LiteralPath (Join-Path $bin $name) -Value $name }
        Set-Content -LiteralPath (Join-Path $bin 'sq.version') -Value '<package><metadata><id>LayerPeek</id><version>1.2.3</version><channel>linux-x64</channel><mainExe>usr/bin/LayerPeek</mainExe></metadata></package>'
        foreach ($name in 'AppRun', 'LayerPeek.png') { Set-Content -LiteralPath (Join-Path $appDir $name) -Value $name }
        $assets = Join-Path $script:RepoRoot 'build' 'linux' 'appimage'
        Copy-Item -LiteralPath (Join-Path $assets 'LayerPeek.desktop') -Destination $appDir
        foreach ($name in 'LayerPeek.desktop', 'LayerPeek.MiniPreview.desktop') { Copy-Item -LiteralPath (Join-Path $assets $name) -Destination (Join-Path $appDir 'usr' 'share' 'applications') }
        $icons = Join-Path $appDir 'usr' 'share' 'icons'
        $null = New-Item -ItemType Directory -Path $icons
        Copy-Item -LiteralPath (Join-Path $assets 'icons' 'hicolor') -Destination $icons -Recurse
        $null = New-Item -ItemType Directory -Path (Join-Path $icons 'hicolor' 'scalable' 'apps')
        Set-Content -LiteralPath (Join-Path $icons 'hicolor' 'scalable' 'apps' 'LayerPeek.svg') -Value 'svg'

        @(Get-LinuxAppDirProblems -AppDir $appDir -Version '1.2.3' -Runtime 'linux-x64' -RepoRoot $script:RepoRoot) | Should -BeNullOrEmpty

        Set-Content -LiteralPath (Join-Path $bin 'LayerPeek.dbg') -Value 'symbols'
        Remove-Item -LiteralPath (Join-Path $bin 'UpdateNix'), (Join-Path $icons 'hicolor' '24x24' 'apps' 'LayerPeek.png')
        Add-Content -LiteralPath (Join-Path $appDir 'usr' 'share' 'applications' 'LayerPeek.MiniPreview.desktop') -Value 'Changed=1'
        Copy-Item -LiteralPath (Join-Path $assets 'LayerPeek.MiniPreview.desktop') -Destination $appDir
        $problems = @(Get-LinuxAppDirProblems -AppDir $appDir -Version '1.2.4' -Runtime 'linux-x64' -RepoRoot $script:RepoRoot) -join "`n"
        $problems | Should -Match 'no usr/bin/UpdateNix'
        $problems | Should -Match 'debug symbols: LayerPeek\.dbg'
        $problems | Should -Match 'no icon of 24 px'
        $problems | Should -Match 'LayerPeek\.MiniPreview\.desktop differs'
        $problems | Should -Match '2 \.desktop files at its root'
        $problems | Should -Match "sq\.version has version '1\.2\.3', expected '1\.2\.4'"
    }
    It 'accepts only the pinned AppImage runtime: commit, libfuse version and vpk (T-266)' {
        $pins = Get-AppImageRuntimeSettings
        $pins.Commit | Should -Match '^[0-9a-f]{40}$'
        $pins.VpkVersion | Should -BeExactly ((Get-Content -LiteralPath (Join-Path $script:RepoRoot '.config' 'dotnet-tools.json') -Raw | ConvertFrom-Json -AsHashtable).tools.vpk.version)
        $runtime = [System.Text.Encoding]::Latin1.GetBytes("ELF...`0FUSE library version %s`0$($pins.LibfuseVersion)`0squashfuse 0.5.2`0")
        $version = "AppImage runtime version: https://github.com/AppImage/type2-runtime/commit/$($pins.Commit.Substring(0, 7))"
        @(Get-AppImageRuntimeProblems -VersionOutput $version -RuntimeBytes $runtime -VpkVersion $pins.VpkVersion) | Should -BeNullOrEmpty
        $problems = @(Get-AppImageRuntimeProblems -VersionOutput 'AppImage runtime version: https://github.com/AppImage/type2-runtime/commit/abcdef1' `
            -RuntimeBytes ([System.Text.Encoding]::Latin1.GetBytes("`03.17.4`0")) -VpkVersion '9.9.9') -join "`n"
        $problems | Should -Match 'vpk is 9\.9\.9, but the AppImage runtime is pinned for vpk'
        $problems | Should -Match 'not the pinned commit'
        $problems | Should -Match "holds no libfuse $([regex]::Escape($pins.LibfuseVersion))"
    }
    It 'packs the source of the AppImage runtime and of libfuse with a README (T-266, LGPL)' {
        $pins = Get-AppImageRuntimeSettings
        @($pins.Inputs | ForEach-Object Name) | Should -BeExactly @("type2-runtime-$($pins.Commit).tar.gz", "fuse-$($pins.LibfuseVersion).tar.xz")
        foreach ($sourceInput in $pins.Inputs) { $sourceInput.Sha256 | Should -Match '^[0-9a-f]{64}$' }
        $inputs = foreach ($sourceInput in $pins.Inputs) { $path = Join-Path $TestDrive $sourceInput.Name; Set-Content -LiteralPath $path -Value 'x'; $path }
        $archive = Join-Path $TestDrive 'dist' (Get-AppImageRuntimeSourceFileName -Version '1.2.3')
        $null = New-Item -ItemType Directory -Path (Split-Path -Parent $archive)
        New-AppImageRuntimeSourceArchive -Files $inputs -AppVersion '1.2.3' -Destination $archive -WorkDirectory (Join-Path $TestDrive 'rt-work') | Should -BeExactly $archive
        Split-Path -Leaf $archive | Should -BeExactly 'appimage-runtime-source-1.2.3-linux.tar.xz'
        $entries = @(& (Get-TarCommand) -tJf $archive | ForEach-Object { "$_".TrimEnd('/') } | Sort-Object -CaseSensitive)
        $entries | Should -Be (@('appimage-runtime-source-1.2.3-linux', 'appimage-runtime-source-1.2.3-linux/README.txt') + @($pins.Inputs | ForEach-Object { "appimage-runtime-source-1.2.3-linux/$($_.Name)" }) | Sort-Object -CaseSensitive)
        $readme = Get-AppImageRuntimeSourceReadme -AppVersion '1.2.3'
        $readme | Should -Match ([regex]::Escape("AppImage/type2-runtime at commit $($pins.Commit)"))
        $readme | Should -Match 'GNU Lesser General Public License version 2\.1'
        $readme | Should -Match 'patches/libfuse/mount\.c\.diff'
        Test-Path -LiteralPath (Join-Path $TestDrive 'rt-work') | Should -BeFalse
        [System.IO.File]::ReadAllText((Join-Path $script:RepoRoot 'scripts' 'release-build.ps1')) | Should -Match "Name\s+=\s+'appimage-runtime-source'\s+Os\s+=\s+@\('linux'\)"
    }
    It 'gives macOS the feed and the package but no installer (T-058)' {
        $map = Get-VelopackOutputMap -Version '0.1.0' -Runtime 'osx-arm64'
        @($map.Keys) | Should -BeExactly @('LayerPeek-0.1.0-osx-arm64-full.nupkg', 'releases.osx-arm64.json', 'assets.osx-arm64.json', 'RELEASES-osx-arm64')
        @($map.Values) | Should -BeExactly @($map.Keys)
        Get-VelopackPortableFileName 'osx-arm64' | Should -BeExactly 'LayerPeek-osx-arm64-Portable.zip'
        @(Get-VelopackWorkFileNames 'osx-arm64') | Should -BeExactly @('LayerPeek-osx-arm64-Portable.zip')
        @(Get-VelopackWorkFileNames 'win-x64') | Should -BeNullOrEmpty
    }
    It 'packs the finished macOS app, signed ad hoc by vpk with the entitlements of T-108 (T-058, <Name> <Value>)' -ForEach @(
        @{ Name = '--packId'; Value = 'LayerPeek' },
        @{ Name = '--packTitle'; Value = 'LayerPeek' },
        @{ Name = '--mainExe'; Value = 'LayerPeek' },
        @{ Name = '--packDir'; Value = '/w/bundle/LayerPeek.app' },
        @{ Name = '--channel'; Value = 'osx-arm64' },
        @{ Name = '-r'; Value = 'osx-arm64' },
        @{ Name = '--delta'; Value = 'None' },
        @{ Name = '--signAppIdentity'; Value = '-' },
        @{ Name = '--signEntitlements'; Value = '/repo/build/macos/LayerPeek.entitlements' },
        @{ Name = '--releaseNotes'; Value = '/w/notes.md' },
        @{ Name = '--outputDir'; Value = '/w/out' },
        @{ Name = '--packVersion'; Value = '0.3.1' }
    ) {
        $arguments = Get-VelopackMacPackArguments -Version '0.3.1' -Runtime 'osx-arm64' -AppPath '/w/bundle/LayerPeek.app' -OutputDirectory '/w/out' `
            -ReleaseNotesFile '/w/notes.md' -Entitlements '/repo/build/macos/LayerPeek.entitlements'
        Option $arguments $Name | Should -BeExactly $Value
    }
    It 'makes no .pkg and keeps the bundle of the app step (no --plist, --icon or --bundleId) on macOS (T-058)' {
        $arguments = Get-VelopackMacPackArguments -Version '0.3.1' -Runtime 'osx-arm64' -AppPath 'a' -OutputDirectory 'o' -ReleaseNotesFile 'n' -Entitlements 'e'
        $arguments[0..2] | Should -BeExactly @('vpk', '--skip-updates', 'pack')
        $arguments | Should -Contain '--noInst'
        $arguments | Should -Not -Contain '--noPortable'
        ($arguments -join ' ') | Should -Not -Match '--plist|--icon|--bundleId|--signDisableDeep|--notaryProfile|--aumid|--shortcuts'
    }
    It 'keeps Portable.zip of macOS in the work folder and refuses a .pkg (T-058)' {
        $work = Join-Path $script:TempRoot 'vpk-mac'
        $dist = Join-Path $script:TempRoot 'vpk-mac-dist'
        $null = New-Item -ItemType Directory -Path $work, $dist
        $names = @((Get-VelopackOutputMap -Version '0.3.1' -Runtime 'osx-arm64').Keys) + (Get-VelopackPortableFileName 'osx-arm64')
        foreach ($name in $names) { [System.IO.File]::WriteAllText((Join-Path $work $name), $name) }

        $copied = @(Copy-VelopackOutput -VelopackDirectory $work -OutputDirectory $dist -Version '0.3.1' -Runtime 'osx-arm64')

        @($copied | ForEach-Object { Split-Path -Leaf $_ }) | Should -BeExactly @((Get-VelopackOutputMap -Version '0.3.1' -Runtime 'osx-arm64').Values)
        Test-Path -LiteralPath (Join-Path $dist 'LayerPeek-osx-arm64-Portable.zip') | Should -BeFalse
        Get-ChildItem -LiteralPath $dist -File | Remove-Item
        [System.IO.File]::WriteAllText((Join-Path $work 'LayerPeek-osx-arm64.pkg'), 'x')
        Assert-ThrowsMatching { Copy-VelopackOutput -VelopackDirectory $work -OutputDirectory $dist -Version '0.3.1' -Runtime 'osx-arm64' } 'unexpected files.*\.pkg'
        Remove-Item -LiteralPath (Join-Path $work 'LayerPeek-osx-arm64.pkg'), (Join-Path $work 'LayerPeek-osx-arm64-Portable.zip')
        Assert-ThrowsMatching { Copy-VelopackOutput -VelopackDirectory $work -OutputDirectory $dist -Version '0.3.1' -Runtime 'osx-arm64' } 'did not create LayerPeek-osx-arm64-Portable.zip'
    }
    It 'reads the Velopack manifest of the app and reports a missing updater or another version (T-058)' {
        $app = Join-Path $script:TempRoot 'vpk-manifest' 'LayerPeek.app'
        $macOS = Join-Path $app 'Contents' 'MacOS'
        $null = New-Item -ItemType Directory -Path $macOS
        $nuspec = '<?xml version="1.0" encoding="utf-8"?><package xmlns="http://schemas.microsoft.com/packaging/2010/07/nuspec.xsd"><metadata><id>LayerPeek</id><version>0.3.1</version><channel>osx-arm64</channel></metadata></package>'
        [System.IO.File]::WriteAllText((Join-Path $macOS 'sq.version'), $nuspec)
        Assert-Problems (Get-MacVelopackBundleProblems -AppPath $app -Version '0.3.1' -Runtime 'osx-arm64') 'no Contents/MacOS/UpdateMac'
        New-StandInFile (Join-Path $macOS 'UpdateMac') 'updater'
        Assert-Problems (Get-MacVelopackBundleProblems -AppPath $app -Version '0.3.1' -Runtime 'osx-arm64')
        Assert-Problems (Get-MacVelopackBundleProblems -AppPath $app -Version '0.3.2' -Runtime 'osx-arm64') "has version '0.3.1', expected '0.3.2'"
        Remove-Item -LiteralPath (Join-Path $macOS 'sq.version')
        Assert-Problems (Get-MacVelopackBundleProblems -AppPath $app -Version '0.3.1' -Runtime 'osx-arm64') 'no Contents/MacOS/sq.version'
    }
    It 'gives every file of win-x64 and osx-arm64 its own name (both are in one release, T-113)' {
        $windows = @((Get-VelopackOutputMap -Version '0.1.0' -Runtime 'win-x64').Values) + (Get-ArchiveFileName -Version '0.1.0' -Runtime 'win-x64')
        $macos = @((Get-VelopackOutputMap -Version '0.1.0' -Runtime 'osx-arm64').Values)
        @($windows | Where-Object { $macos -contains $_ }) | Should -BeNullOrEmpty
    }
    It 'copies exactly the expected files into dist' {
        $work = Join-Path $script:TempRoot 'vpk-ok'
        $dist = Join-Path $script:TempRoot 'vpk-ok-dist'
        $null = New-Item -ItemType Directory -Path $work, $dist
        foreach ($name in (Get-VelopackOutputMap -Version '0.1.0' -Runtime 'win-x64').Keys) { [System.IO.File]::WriteAllText((Join-Path $work $name), $name) }

        $copied = @(Copy-VelopackOutput -VelopackDirectory $work -OutputDirectory $dist -Version '0.1.0' -Runtime 'win-x64')

        @($copied | ForEach-Object { Split-Path -Leaf $_ }) | Should -BeExactly @((Get-VelopackOutputMap -Version '0.1.0' -Runtime 'win-x64').Values)
        [System.IO.File]::ReadAllText((Join-Path $dist 'LayerPeek-0.1.0-win-x64-Setup.exe')) | Should -BeExactly 'LayerPeek-win-x64-Setup.exe'
        Assert-ThrowsMatching { Copy-VelopackOutput -VelopackDirectory $work -OutputDirectory $dist -Version '0.1.0' -Runtime 'win-x64' } 'already exists'
    }
    It 'refuses a Portable.zip, a delta or a missing file of vpk' {
        $work = Join-Path $script:TempRoot 'vpk-bad'
        $null = New-Item -ItemType Directory -Path $work
        foreach ($name in (Get-VelopackOutputMap -Version '0.1.0' -Runtime 'win-x64').Keys) { [System.IO.File]::WriteAllText((Join-Path $work $name), 'x') }
        [System.IO.File]::WriteAllText((Join-Path $work 'LayerPeek-win-x64-Portable.zip'), 'x')
        Assert-ThrowsMatching { Copy-VelopackOutput -VelopackDirectory $work -OutputDirectory $script:TempRoot -Version '0.1.0' -Runtime 'win-x64' } 'unexpected files.*Portable.zip'
        Remove-Item -LiteralPath (Join-Path $work 'LayerPeek-win-x64-Portable.zip'), (Join-Path $work 'RELEASES-win-x64')
        Assert-ThrowsMatching { Copy-VelopackOutput -VelopackDirectory $work -OutputDirectory $script:TempRoot -Version '0.1.0' -Runtime 'win-x64' } 'did not create RELEASES-win-x64'
    }
    It 'pins vpk to the version of the Velopack package (real repository files)' {
        Get-VelopackVersionProblems -PackagesPropsPath (Join-Path $script:RepoRoot 'Directory.Packages.props') -ToolManifestPath (Join-Path $script:RepoRoot '.config' 'dotnet-tools.json') |
            Should -BeNullOrEmpty
        $manifest = Get-Content -LiteralPath (Join-Path $script:RepoRoot '.config' 'dotnet-tools.json') -Raw | ConvertFrom-Json
        # vpk targets .NET 8-10; a machine with only .NET 11 needs the roll-forward (docs/prerequisites.md).
        $manifest.tools.vpk.rollForward | Should -BeTrue
    }
    It 'reports different versions of the package and the tool' {
        $props = New-TempFile 'vv/Directory.Packages.props' '<Project><ItemGroup><PackageVersion Include="Velopack" Version="1.2.161" /></ItemGroup></Project>'
        $tools = New-TempFile 'vv/dotnet-tools.json' '{ "version": 1, "isRoot": true, "tools": { "vpk": { "version": "1.3.0", "commands": ["vpk"] } } }'
        Assert-Problems (Get-VelopackVersionProblems -PackagesPropsPath $props -ToolManifestPath $tools) 'Velopack 1.2.161 .* vpk 1.3.0 .* differ'
        $none = New-TempFile 'vv/none.json' '{ "version": 1, "isRoot": true, "tools": { } }'
        Assert-Problems (Get-VelopackVersionProblems -PackagesPropsPath $props -ToolManifestPath $none) 'does not pin the vpk tool'
    }
    It 'reads the release notes of an undated section for the package only on request' {
        $path = New-TempFile 'vn/CHANGELOG.md' "## [0.1.0] - unreleased`n`n- First.`n"
        Get-ChangelogSection -Path $path -Version '0.1.0' -AllowUndated | Should -BeExactly '- First.'
        Assert-ThrowsMatching { Get-ChangelogSection -Path $path -Version '0.1.0' } 'has no release date'
    }
    It 'puts the Velopack files into the checksums and the upload plan like every other file' {
        $dist = Join-Path $script:TempRoot 'vpk-sums'
        $null = New-Item -ItemType Directory -Path $dist
        $names = @((Get-VelopackOutputMap -Version '0.1.0' -Runtime 'win-x64').Values) + 'LayerPeek-0.1.0-win-x64.zip'
        foreach ($name in $names) { [System.IO.File]::WriteAllText((Join-Path $dist $name), $name) }
        $sums = Write-Sha256Sums -Directory $dist -FileName 'SHA256SUMS-windows.txt' -Files $names
        @((Read-Sha256Sums $sums).Keys) | Should -BeExactly @($names | Sort-Object -CaseSensitive)
        Assert-Problems (Get-Sha256SumsProblems $sums)
        $local = @($names | ForEach-Object { [pscustomobject]@{ Name = $_; Sha256 = Get-FileSha256 (Join-Path $dist $_) } })
        @(Get-UploadPlan -LocalFiles $local -RemoteAssets @() | ForEach-Object { "$($_.Name)=$($_.Action)" }) | Should -BeExactly @($names | ForEach-Object { "$_=Upload" })
    }
    It 'refuses every Velopack file of a runtime that must not be uploaded (<_>)' -ForEach @(
        'LayerPeek-0.1.0-test-blocked-full.nupkg', 'releases.test-blocked.json', 'assets.test-blocked.json', 'RELEASES-test-blocked', 'LayerPeek-0.1.0-test-blocked-Setup.exe'
    ) {
        $name = $_
        $release = [pscustomobject]@{ isDraft = $true; url = 'https://example.invalid'; assets = @(
                [pscustomobject]@{ name = 'SHA256SUMS-windows.txt'; digest = "sha256:$('7' * 64)" },
                [pscustomobject]@{ name = $name; digest = "sha256:$('4' * 64)" }
            )
        }
        $sums = [ordered]@{ 'SHA256SUMS-windows.txt' = [ordered]@{ $name = '4' * 64 } }
        # Without expected OS: only the files are checked (a complete Windows draft would also need releases.win-x64.json).
        # A feed alone also lacks its signature (T-181).
        $patterns = @('belongs to test-blocked, which must not be released: test only')
        if ($name -ceq 'releases.test-blocked.json') { $patterns += 'has releases\.test-blocked\.json but no releases\.test-blocked\.json\.sig' }
        Assert-Problems (Get-PublishProblems -Release $release -Tag v0.1.0 -ExpectedOs @() -Checksums $sums -Config $script:BlockedRuntimeConfig) $patterns
    }
    It 'tells the files of a RID apart (<Name> / <Runtime> = <Expected>)' -ForEach @(
        @{ Name = 'releases.win-x64.json'; Runtime = 'osx-arm64'; Expected = $false },
        @{ Name = 'RELEASES-win-x64'; Runtime = 'win-x64'; Expected = $true },
        @{ Name = 'LayerPeek-0.1.0-win-x64-Setup.exe'; Runtime = 'win-x64'; Expected = $true },
        @{ Name = 'LayerPeek-0.1.0-osx-arm64.tar.gz'; Runtime = 'win-x64'; Expected = $false },
        @{ Name = 'SHA256SUMS-windows.txt'; Runtime = 'win-x64'; Expected = $false }
    ) {
        Test-RuntimeFileName -Name $Name -Runtime $Runtime | Should -Be $Expected
    }
    It 'adds the installer as a Windows packaging step of the build script' {
        $script = [System.IO.File]::ReadAllText((Join-Path $script:RepoRoot 'scripts' 'release-build.ps1'))
        $script | Should -Match "Name\s+=\s+'installer'\s+Os\s+=\s+@\('windows'\)"
        $script | Should -Match 'Get-VelopackPackArguments'
        $script | Should -Match 'Copy-VelopackOutput'
        # vpk's console output must not end up in the returned file list.
        $script | Should -Match 'dotnet @arguments \| Out-Host'
        $script | Should -Match 'Get-ChangelogSection .*-AllowUndated'
    }
}

Describe 'macOS packaging (T-019)' {
    It 'adds the app as the macOS packaging step of the build script, the .zip stays Windows only' {
        $script = [System.IO.File]::ReadAllText((Join-Path $script:RepoRoot 'scripts' 'release-build.ps1'))
        $script | Should -Match "Name\s+=\s+'archive'\s+Os\s+=\s+@\('windows'\)"
        $script | Should -Match "Name\s+=\s+'app'\s+Os\s+=\s+@\('macos'\)"
        foreach ($function in 'New-MacIcon', 'New-MacAppBundle', 'Get-MacBundleLibraryProblems', 'Get-VelopackMacPackArguments', 'Copy-VelopackOutput', 'Get-MacSignatureProblems', 'Get-MacVelopackBundleProblems', 'New-MacDiskImage', 'New-ReleaseArchive') { $script | Should -Match $function }
        # T-058 (Q9 a): vpk signs the bundle; the script does not sign it itself any more.
        $script | Should -Not -Match 'Invoke-MacAdHocSign'
        # T-026: the library check runs on the unsigned bundle, before vpk signs it.
        $script.IndexOf('Get-MacBundleLibraryProblems $app') | Should -BeLessThan $script.IndexOf('Get-VelopackMacPackArguments')
        # The console output of vpk and of the smoke run of the bundle must not end up in the returned file list.
        $script | Should -Match "-PublishDir \(Join-Path \`$signed 'Contents' 'MacOS'\) -Seconds \`$SmokeSeconds \| Out-Host"
        ([regex]::Matches($script, 'dotnet @arguments \| Out-Host')).Count | Should -Be 2
        $script | Should -Match '-Entitlements \(Get-MacEntitlementsPath\)'
        # T-097: the localizations are checked before the bundle is built, copied into it and linted before vpk signs it.
        $script.IndexOf('Get-MacLocalizationProblems') | Should -BeLessThan $script.IndexOf('New-MacAppBundle -PublishDirectory')
        $script | Should -Match '-LocalizationDirectory \$localizations'
        $script.IndexOf('Get-MacPlistLintProblems $app') | Should -BeGreaterThan $script.IndexOf('New-MacAppBundle -PublishDirectory')
        $script.IndexOf('Get-MacPlistLintProblems $app') | Should -BeLessThan $script.IndexOf('Get-VelopackMacPackArguments')
        # T-108 / T-058: the hardened runtime of the app of Portable.zip and of the .nupkg, before the smoke run of the bundle.
        $script | Should -Match 'Get-MacHardenedRuntimeProblems \$signed'
        $script | Should -Match "Get-MacHardenedRuntimeProblems \(Join-Path \`$packageFolder 'lib' 'app'\)"
        $script.IndexOf('Get-MacHardenedRuntimeProblems $signed') | Should -BeGreaterThan $script.IndexOf('Get-VelopackMacPackArguments')
        $script.IndexOf('Get-MacHardenedRuntimeProblems $signed') | Should -BeLessThan $script.IndexOf('-File $smokeScript')
        # The .dmg and the .tar.gz are made from the app of vpk.
        $script | Should -Match 'New-ReleaseArchive -SourceDirectory \$portableFolder'
        $script | Should -Match 'New-MacDiskImage -AppPath \$signed'
        # vpk is restored on macOS too.
        $script | Should -Match "hostOs -in 'windows', 'macos'"
    }
    BeforeAll {
        $script:PlistTemplate = Join-Path $script:RepoRoot 'build' 'macos' 'Info.plist'
        # A stand-in publish folder: the executable, a native library, debug symbols that must stay out.
        $script:MacPublish = Join-Path $script:TempRoot 'mac-publish'
        $machO = if ($IsMacOS) { '/usr/bin/true' } else { $null }
        foreach ($name in 'LayerPeek', 'libSkiaSharp.dylib') {
            $target = Join-Path $script:MacPublish $name
            $null = New-Item -ItemType Directory -Force -Path $script:MacPublish
            # Elsewhere a file with the Mach-O magic is enough (nothing is signed there).
            if ($machO) { Copy-Item -LiteralPath $machO -Destination $target }
            else { [System.IO.File]::WriteAllBytes($target, [byte[]](0xCF, 0xFA, 0xED, 0xFE, 0x0C, 0x00)) }
            # Executable like a real publish (Linux, T-255: the copy must keep the bit).
            if (-not $IsWindows) { [System.IO.File]::SetUnixFileMode($target, [System.IO.UnixFileMode]'UserRead, UserWrite, UserExecute, GroupRead, GroupExecute, OtherRead, OtherExecute') }
        }
        New-StandInFile (Join-Path $script:MacPublish 'LayerPeek.Core.pdb') 'pdb'
        New-StandInFile (Join-Path $script:MacPublish 'LayerPeek.dSYM' 'Contents' 'Info.plist') 'dsym'
        $script:MacIcon = Join-Path $script:TempRoot 'stand-in.icns'
        New-StandInFile $script:MacIcon 'icns'
        $script:Localizations = Join-Path $script:RepoRoot 'build' 'macos' 'Localizations'
    }
    It 'names the macOS files after the version and the RID' {
        $names = Get-MacReleaseFileNames -Version '1.2.3' -Runtime 'osx-arm64'
        $names.Archive | Should -BeExactly 'LayerPeek-1.2.3-osx-arm64.tar.gz'
        $names.DiskImage | Should -BeExactly 'LayerPeek-1.2.3-osx-arm64.dmg'
        Test-RuntimeFileName -Name $names.DiskImage -Runtime 'osx-arm64' | Should -BeTrue
    }
    It 'reads the bundle identifier of the template, the one the app knows' {
        $id = Get-MacBundleIdentifier $script:PlistTemplate
        $id | Should -Match '^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$'
        $code = Get-Content -LiteralPath (Join-Path $script:RepoRoot 'src' 'LayerPeek.App' 'Composition' 'AppEnvironment.cs') -Raw
        $code | Should -Match ([regex]::Escape("ProductionBundleIdentifier = `"$id`""))
    }
    It 'fills in the version and keeps LSUIElement' {
        $text = ConvertTo-MacInfoPlist -TemplateText (Get-Content -LiteralPath $script:PlistTemplate -Raw) -Version '1.2.3'
        $entries = Get-PlistEntries -Text $text
        $entries['CFBundleShortVersionString'].InnerText | Should -BeExactly '1.2.3'
        $entries['CFBundleVersion'].InnerText | Should -BeExactly '1.2.3'
        $entries['LSUIElement'].Name | Should -BeExactly 'true'
        $entries['CFBundleExecutable'].InnerText | Should -BeExactly 'LayerPeek'
        $entries['CFBundleIconFile'].InnerText | Should -BeExactly 'LayerPeek'
        $text | Should -Not -Match '@[A-Z_]+@'
    }
    It 'refuses a bad version, an unknown placeholder and a template that would show a Dock icon' {
        $template = Get-Content -LiteralPath $script:PlistTemplate -Raw
        Assert-ThrowsMatching { ConvertTo-MacInfoPlist -TemplateText $template -Version '1.2' } 'not a version'
        Assert-ThrowsMatching { ConvertTo-MacInfoPlist -TemplateText ($template.Replace('<string>LayerPeek</string>', '<string>@NAME@</string>')) -Version '1.2.3' } 'unknown placeholder'
        Assert-ThrowsMatching { ConvertTo-MacInfoPlist -TemplateText ($template.Replace('<key>LSUIElement</key>', '<key>LSUIElementX</key>')) -Version '1.2.3' } 'LSUIElement'
        Assert-ThrowsMatching { Get-PlistEntries -Text '<plist><dict><key>a</key></dict></plist>' } 'every key needs a value'
    }
    It 'scales the icon to every size of an iconset' {
        $sizes = Get-MacIconSizes
        $sizes.Count | Should -Be 10
        $sizes['icon_16x16.png'] | Should -Be 16
        $sizes['icon_512x512@2x.png'] | Should -Be 1024
    }
    It 'takes 16 and 32 px from their own PNGs and scales every other size from the master' {
        $plan = Get-MacIconPlan -MasterPng 'master.png' -ExactPngs @{ 16 = 'small-16.png'; 32 = 'small-32.png' }
        $plan.Count | Should -Be 10
        $plan['icon_16x16.png'].Source | Should -BeExactly 'small-16.png'
        $plan['icon_16x16.png'].Scale | Should -BeFalse
        foreach ($name in 'icon_16x16@2x.png', 'icon_32x32.png') {
            $plan[$name].Source | Should -BeExactly 'small-32.png'
            $plan[$name].Scale | Should -BeFalse
        }
        # From 48 px on the detailed variant, like the .ico of Windows (T-025).
        foreach ($name in 'icon_32x32@2x.png', 'icon_128x128.png', 'icon_512x512@2x.png') {
            $plan[$name].Source | Should -BeExactly 'master.png'
            $plan[$name].Scale | Should -BeTrue
        }
        $plan['icon_32x32@2x.png'].Pixels | Should -Be 64
        @((Get-MacIconPlan -MasterPng 'master.png').Values | Where-Object { -not $_.Scale }) | Should -BeNullOrEmpty
    }
    It 'uses the macOS variant of the app icon: the 1024 px master and the small variant for 16 and 32 px (T-098)' {
        $mac = Get-MacBundleSettings
        $mac.IconMaster | Should -BeExactly 'src/LayerPeek.App/Assets/AppIcon/app-icon-macos-1024.png'
        $mac.IconExact[16] | Should -BeExactly 'src/LayerPeek.App/Assets/AppIcon/app-icon-macos-16.png'
        $mac.IconExact[32] | Should -BeExactly 'src/LayerPeek.App/Assets/AppIcon/app-icon-macos-32.png'
        $mac.IconBody.Offset | Should -Be 100
        $mac.IconBody.Size | Should -Be 824
        @($mac.IconExact.Keys | Sort-Object) | Should -Be @(16, 32)
        foreach ($pixels in $mac.IconExact.Keys) {
            $size = Get-PngPixelSize (Join-Path $script:RepoRoot $mac.IconExact[$pixels])
            $size.Width | Should -Be $pixels
            $size.Height | Should -Be $pixels
        }
        (Get-PngPixelSize (Join-Path $script:RepoRoot $mac.IconMaster)).Width | Should -Be 1024
    }
    It 'reads the alpha channel of a 32-bit BMP top-down, whatever the row order (T-098)' {
        $bmp = {
            param([int] $Height, [byte[]] $Mask)
            # 2 x 2 px, V4 header (108 bytes) with BI_BITFIELDS; pixel alpha = 10 * (row from the top + 1) + column.
            $bytes = [byte[]]::new(14 + 108 + 16)
            $bytes[0] = 0x42; $bytes[1] = 0x4D
            [System.BitConverter]::GetBytes([int] 122).CopyTo($bytes, 10)
            [System.BitConverter]::GetBytes([int] 108).CopyTo($bytes, 14)
            [System.BitConverter]::GetBytes([int] 2).CopyTo($bytes, 18)
            [System.BitConverter]::GetBytes([int] $Height).CopyTo($bytes, 22)
            [System.BitConverter]::GetBytes([int16] 32).CopyTo($bytes, 28)
            [System.BitConverter]::GetBytes([int] 3).CopyTo($bytes, 30)
            $Mask.CopyTo($bytes, 66)
            $shift = [System.Array]::IndexOf($Mask, [byte] 0xFF)
            for ($row = 0; $row -lt 2; $row++) {
                $fromTop = if ($Height -gt 0) { 1 - $row } else { $row }
                for ($x = 0; $x -lt 2; $x++) { $bytes[122 + ((($row * 2) + $x) * 4) + $shift] = [byte] ((10 * ($fromTop + 1)) + $x) }
            }
            , $bytes
        }
        foreach ($height in 2, -2) {
            foreach ($mask in @([byte[]] (0, 0, 0, 0xFF), [byte[]] (0xFF, 0, 0, 0))) {
                $image = ConvertFrom-BmpAlpha (& $bmp $height $mask)
                $image.Width | Should -Be 2
                $image.Height | Should -Be 2
                $image.Alpha | Should -Be @(10, 11, 20, 21)
            }
        }
        Assert-ThrowsMatching { ConvertFrom-BmpAlpha ([byte[]] [char[]] 'GIF89a, not a bitmap at all, long enough to have a header.....') } 'Not a BMP'
        $noAlpha = & $bmp 2 ([byte[]] (0, 0, 0, 0xFF))
        [System.BitConverter]::GetBytes([int] 0).CopyTo($noAlpha, 30)
        Assert-ThrowsMatching { ConvertFrom-BmpAlpha $noAlpha } 'Not a 32-bit BMP with alpha'
    }
    It 'checks the body of a macOS icon image against Apple''s grid: 824 of 1024 px centred, only the shadow in the margin (T-098)' {
        $image = {
            param([int] $Size, [int] $Start, [int] $End, [byte] $Margin = 0)
            $alpha = [byte[]]::new($Size * $Size)
            for ($y = 0; $y -lt $Size; $y++) {
                for ($x = 0; $x -lt $Size; $x++) {
                    $alpha[($y * $Size) + $x] = if ($x -ge $Start -and $x -lt $End -and $y -ge $Start -and $y -lt $End) { 255 } else { $Margin }
                }
            }
            , $alpha
        }
        @(Get-MacIconBodyProblems -Width 1024 -Height 1024 -Alpha (& $image 1024 100 924 40)) | Should -BeNullOrEmpty
        @(Get-MacIconBodyProblems -Width 256 -Height 256 -Alpha (& $image 256 25 231)) | Should -BeNullOrEmpty
        # The small sizes on whole pixels: 12 px body at 16 px (1.56..14.44), 26 px at 32 px (3.13..28.88).
        @(Get-MacIconBodyProblems -Width 16 -Height 16 -Alpha (& $image 16 2 14)) | Should -BeNullOrEmpty
        @(Get-MacIconBodyProblems -Width 32 -Height 32 -Alpha (& $image 32 3 29)) | Should -BeNullOrEmpty
        # The old icon of T-025 (tile 960 of 1024 px) and a full-bleed square.
        $old = @(Get-MacIconBodyProblems -Width 1024 -Height 1024 -Alpha (& $image 1024 32 992) -Name 'old.png')
        $old.Count | Should -Be 4
        $old[0] | Should -BeExactly "old.png: the left edge of the body is at 32 px, Apple's grid puts it at 100 px."
        @(Get-MacIconBodyProblems -Width 32 -Height 32 -Alpha (& $image 32 0 32)).Count | Should -Be 4
        # An opaque margin (a background instead of the shadow) and a hole in the middle.
        @(Get-MacIconBodyProblems -Width 64 -Height 64 -Alpha (& $image 64 6 58 100)) -join ' ' | Should -Match 'margin around the body has alpha 100'
        $hole = & $image 64 6 58
        $hole[(32 * 64) + 32] = 0
        @(Get-MacIconBodyProblems -Width 64 -Height 64 -Alpha $hole) -join ' ' | Should -Match 'centre of the body is not opaque'
        @(Get-MacIconBodyProblems -Width 64 -Height 64 -Alpha ([byte[]]::new(64 * 64))) | Should -Be 'image has no opaque body.'
        @(Get-MacIconBodyProblems -Width 64 -Height 32 -Alpha ([byte[]]::new(64 * 32))) | Should -Match 'not square'
    }
    It 'reads the size of a PNG from its header and refuses anything else' {
        $notPng = Join-Path $script:TempRoot 'not-a.png'
        New-StandInFile $notPng 'GIF89a, not a PNG at all'
        Assert-ThrowsMatching { Get-PngPixelSize $notPng } 'Not a PNG'
    }
    It 'builds the bundle without debug symbols, with Info.plist, PkgInfo and the icon' {
        $destination = Join-Path $script:TempRoot "mac-app-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
        $null = New-Item -ItemType Directory -Path $destination
        $app = New-MacAppBundle -PublishDirectory $script:MacPublish -Destination $destination -Version '1.2.3' -PlistTemplate $script:PlistTemplate -IconFile $script:MacIcon
        $app | Should -BeExactly (Join-Path $destination 'LayerPeek.app')
        Get-TreeState $app | ForEach-Object { ($_ -split ' ')[0] } | Should -BeExactly @(
            'Contents/', 'Contents/Info.plist', 'Contents/MacOS/', 'Contents/MacOS/LayerPeek', 'Contents/MacOS/libSkiaSharp.dylib', 'Contents/PkgInfo', 'Contents/Resources/', 'Contents/Resources/LayerPeek.icns')
        Get-Content -LiteralPath (Join-Path $app 'Contents' 'PkgInfo') -Raw | Should -BeExactly 'APPL????'
        if (-not $IsWindows) {
            # The executable bit survives the copy.
            ((Get-Item -LiteralPath (Join-Path $app 'Contents' 'MacOS' 'LayerPeek')).UnixFileMode -band [System.IO.UnixFileMode]::UserExecute) | Should -Not -Be 0
        }
        Assert-ThrowsMatching { New-MacAppBundle -PublishDirectory $script:MacPublish -Destination $destination -Version '1.2.3' -PlistTemplate $script:PlistTemplate -IconFile $script:MacIcon } 'already exists'
    }
    It 'builds the bundle with the InfoPlist.strings of every app language in Contents/Resources (T-097)' {
        $destination = Join-Path $script:TempRoot "mac-l10n-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
        $null = New-Item -ItemType Directory -Path $destination
        $app = New-MacAppBundle -PublishDirectory $script:MacPublish -Destination $destination -Version '1.2.3' -PlistTemplate $script:PlistTemplate -IconFile $script:MacIcon -LocalizationDirectory $script:Localizations
        $languages = @(Get-AppLanguageCodes ([System.IO.File]::ReadAllText((Join-Path $script:RepoRoot 'src' 'LayerPeek.Core' 'Settings' 'AppLanguages.cs'))))
        $expected = @($languages | ForEach-Object { "Contents/Resources/$_.lproj/InfoPlist.strings" })
        $tree = @(Get-TreeState $app | ForEach-Object { ($_ -split ' ')[0] } | Where-Object { $_ -like '*.strings' })
        @($tree | Sort-Object -CaseSensitive) | Should -BeExactly @($expected | Sort-Object -CaseSensitive)
        foreach ($language in $languages) {
            $copy = [System.IO.File]::ReadAllBytes((Join-Path $app 'Contents' 'Resources' "$language.lproj" 'InfoPlist.strings'))
            $source = [System.IO.File]::ReadAllBytes((Join-Path $script:Localizations "$language.lproj" 'InfoPlist.strings'))
            [System.Linq.Enumerable]::SequenceEqual($copy, $source) | Should -BeTrue
        }
        # Without the folder (older callers) the bundle has no localizations.
        $plain = Join-Path $destination 'plain'
        $null = New-Item -ItemType Directory -Path $plain
        $app = New-MacAppBundle -PublishDirectory $script:MacPublish -Destination $plain -Version '1.2.3' -PlistTemplate $script:PlistTemplate -IconFile $script:MacIcon
        @(Get-TreeState $app | Where-Object { $_ -like '*.lproj*' }) | Should -BeNullOrEmpty
    }
    It 'has the Local Network text in the Info.plist and in every app language (T-097)' {
        $languages = @(Get-AppLanguageCodes ([System.IO.File]::ReadAllText((Join-Path $script:RepoRoot 'src' 'LayerPeek.Core' 'Settings' 'AppLanguages.cs'))))
        $languages | Should -BeExactly @('en', 'cs', 'sk', 'de', 'es', 'fr', 'it', 'pl')
        $plist = Get-Content -LiteralPath $script:PlistTemplate -Raw
        @(Get-MacLocalizationProblems -Directory $script:Localizations -PlistText $plist -Languages $languages) | Should -BeNullOrEmpty
        (Get-PlistEntries -Text $plist)['NSLocalNetworkUsageDescription'].InnerText | Should -Match 'local network'
        (ConvertFrom-StringsText ([System.IO.File]::ReadAllText((Join-Path $script:Localizations 'cs.lproj' 'InfoPlist.strings'))))['NSLocalNetworkUsageDescription'] | Should -Match 'místní síti'
        (Get-MacBundleSettings).LocalizedKeys | Should -BeExactly @('NSLocalNetworkUsageDescription')
    }
    It 'reports a missing, empty, extra or differing localization (T-097)' {
        $plist = Get-Content -LiteralPath $script:PlistTemplate -Raw
        $folder = Join-Path $script:TempRoot "mac-l10n-bad-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
        New-StandInFile (Join-Path $folder 'en.lproj' 'InfoPlist.strings') '"NSLocalNetworkUsageDescription" = "Something else.";'
        New-StandInFile (Join-Path $folder 'cs.lproj' 'InfoPlist.strings') "/* c */`n`"NSLocalNetworkUsageDescription`" = `" `";`n`"CFBundleName`" = `"X`";"
        New-StandInFile (Join-Path $folder 'xx.lproj' 'InfoPlist.strings') '"NSLocalNetworkUsageDescription" = "x";'
        New-StandInFile (Join-Path $folder 'de.lproj' 'InfoPlist.strings') '"NSLocalNetworkUsageDescription" = "unterminated'
        $problems = @(Get-MacLocalizationProblems -Directory $folder -PlistText $plist -Languages @('en', 'cs', 'sk', 'de', 'es', 'fr', 'it', 'pl'))
        @($problems | Where-Object { $_ -match 'CFBundleLocalizations|The Info\.plist has no' }) | Should -BeNullOrEmpty
        @($problems | Where-Object { $_ -match 'another English' }).Count | Should -Be 1
        @($problems | Where-Object { $_ -match 'cs\.lproj.InfoPlist\.strings has no text' }).Count | Should -Be 1
        @($problems | Where-Object { $_ -match 'has the key CFBundleName, which is not localized' }).Count | Should -Be 1
        @($problems | Where-Object { $_ -match 'Not a \.strings entry' }).Count | Should -Be 1
        @($problems | Where-Object { $_ -match 'has no (sk|es|fr|it|pl)\.lproj' }).Count | Should -Be 5
        @($problems | Where-Object { $_ -match 'xx\.lproj, which is not an app language' }).Count | Should -Be 1
        $problems.Count | Should -Be 10
        # The Info.plist must have the key and list the same languages.
        $without = $plist.Replace('<key>NSLocalNetworkUsageDescription</key>', '<key>NSLocalNetworkUsageDescriptionX</key>').Replace("`t`t<string>pl</string>`n", '')
        $problems = @(Get-MacLocalizationProblems -Directory $script:Localizations -PlistText $without -Languages @('en', 'cs', 'sk', 'de', 'es', 'fr', 'it', 'pl'))
        $problems | Should -Contain 'The Info.plist has no text NSLocalNetworkUsageDescription.'
        @($problems | Where-Object { $_ -match '^CFBundleLocalizations of the Info\.plist \(en, cs, sk, de, es, fr, it\) is not' }).Count | Should -Be 1
        # Nothing but <lang>.lproj/InfoPlist.strings may be in the folder.
        New-StandInFile (Join-Path $folder 'notes.txt') 'x'
        Assert-ThrowsMatching { Get-MacLocalizationFiles $folder } 'unexpected file notes\.txt'
    }
    It 'reads .strings entries with comments and escapes and refuses anything else (T-097)' {
        $entries = ConvertFrom-StringsText ("$([char] 0xFEFF)/* a */`n// b`n`"k1`" = `"l'état \`"x\`" \\ \n`";`n  `"k2`"=`"`";")
        @($entries.Keys) | Should -BeExactly @('k1', 'k2')
        $entries['k1'] | Should -BeExactly "l'état `"x`" \ `n"
        $entries['k2'] | Should -BeExactly ''
        @((ConvertFrom-StringsText '').Keys) | Should -BeNullOrEmpty
        Assert-ThrowsMatching { ConvertFrom-StringsText '"k" = "v"' } 'Not a \.strings entry'
        Assert-ThrowsMatching { ConvertFrom-StringsText 'k = "v";' } 'Not a \.strings entry'
        Assert-ThrowsMatching { ConvertFrom-StringsText '"k" = "a";"k" = "b";' } 'key k twice'
        Assert-ThrowsMatching { ConvertFrom-StringsText '"k" = "\q";' } 'Unknown escape'
        Assert-ThrowsMatching { Get-AppLanguageCodes 'public static class X { }' } 'was not found'
    }
    It 'refuses a publish folder without the executable' {
        $empty = Join-Path $script:TempRoot "mac-empty-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
        New-StandInFile (Join-Path $empty 'libSkiaSharp.dylib') 'x'
        Assert-ThrowsMatching { New-MacAppBundle -PublishDirectory $empty -Destination $script:TempRoot -Version '1.2.3' -PlistTemplate $script:PlistTemplate -IconFile $script:MacIcon } 'no executable LayerPeek'
    }
    It 'tells Mach-O binaries from other files' {
        $thin = Join-Path $script:TempRoot 'macho-thin'
        [System.IO.File]::WriteAllBytes($thin, [byte[]](0xCF, 0xFA, 0xED, 0xFE, 0x0C, 0x00))
        $universal = Join-Path $script:TempRoot 'macho-universal'
        [System.IO.File]::WriteAllBytes($universal, [byte[]](0xCA, 0xFE, 0xBA, 0xBE, 0x00, 0x00))
        $text = Join-Path $script:TempRoot 'macho-text'
        [System.IO.File]::WriteAllText($text, 'APPL????')
        $short = Join-Path $script:TempRoot 'macho-short'
        [System.IO.File]::WriteAllBytes($short, [byte[]](0xCF, 0xFA))
        Test-MachOFile $thin | Should -BeTrue
        Test-MachOFile $universal | Should -BeTrue
        Test-MachOFile $text | Should -BeFalse
        Test-MachOFile $short | Should -BeFalse
    }
    It 'signs the native libraries first and the bundle last, never the main executable on its own' {
        $destination = Join-Path $script:TempRoot "mac-order-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
        $null = New-Item -ItemType Directory -Path $destination
        $app = New-MacAppBundle -PublishDirectory $script:MacPublish -Destination $destination -Version '1.2.3' -PlistTemplate $script:PlistTemplate -IconFile $script:MacIcon
        $order = @(Get-MacSigningOrder $app)
        $order | Should -BeExactly @((Join-Path $app 'Contents' 'MacOS' 'libSkiaSharp.dylib'), (Resolve-Path -LiteralPath $app).ProviderPath)
    }
    It 'finds references to Homebrew and /usr/local, but not the own install name (T-026)' {
        $ffmpeg = @(
            '/x/LayerPeek.app/Contents/MacOS/libavformat.63.dylib:'
            "`t@loader_path/libavformat.63.dylib (compatibility version 63.0.0, current version 63.1.102)"
            "`t@loader_path/libavcodec.63.dylib (compatibility version 63.0.0, current version 63.1.102)"
            "`t/usr/lib/libSystem.B.dylib (compatibility version 1.0.0, current version 1359.0.0)"
            "`t/System/Library/Frameworks/CoreMedia.framework/Versions/A/CoreMedia (compatibility version 1.0.0, current version 3350.77.5)"
        )
        @(Get-MacForeignLibraryReferences -OtoolList $ffmpeg -InstallName '@loader_path/libavformat.63.dylib') | Should -BeNullOrEmpty
        $homebrew = $ffmpeg + "`t/opt/homebrew/opt/x264/lib/libx264.164.dylib (compatibility version 164.0.0, current version 164.0.0)" +
            "`t/usr/local/lib/libavcodec.62.dylib (compatibility version 62.0.0, current version 62.1.0)"
        @(Get-MacForeignLibraryReferences -OtoolList $homebrew -InstallName '@loader_path/libavformat.63.dylib') | Should -BeExactly @(
            '/opt/homebrew/opt/x264/lib/libx264.164.dylib', '/usr/local/lib/libavcodec.62.dylib')
        # libAvaloniaNative.dylib names itself /usr/local/lib/libAvalonia.Native.OSX.dylib (its identifier, loaded by path).
        $avalonia = @('/x/libAvaloniaNative.dylib:', "`t/usr/local/lib/libAvalonia.Native.OSX.dylib (compatibility version 0.0.0, current version 0.0.0)", "`t/usr/lib/libc++.1.dylib (compatibility version 1.0.0, current version 1700.255.5)")
        @(Get-MacForeignLibraryReferences -OtoolList $avalonia -InstallName '/usr/local/lib/libAvalonia.Native.OSX.dylib') | Should -BeNullOrEmpty
        @(Get-MacForeignLibraryReferences -OtoolList @() -InstallName '') | Should -BeNullOrEmpty
        (Get-MacBundleSettings).FFmpegLibraries | Should -BeExactly @('libavformat.63.dylib', 'libavcodec.63.dylib', 'libavutil.61.dylib', 'libswscale.10.dylib')
        (Get-MacBundleSettings).FFmpegLicense | Should -BeExactly 'FFmpeg-LICENSE.txt'
    }
    It 'signs ad hoc without a timestamp, with the hardened runtime and the entitlements only when given (T-108)' {
        Get-MacAdHocSignArguments '/x/LayerPeek.app/Contents/MacOS/libSkiaSharp.dylib' | Should -BeExactly @(
            '--force', '--sign', '-', '--timestamp=none', '--options', 'runtime', '/x/LayerPeek.app/Contents/MacOS/libSkiaSharp.dylib')
        Get-MacAdHocSignArguments '/x/LayerPeek.app' -Entitlements '/r/build/macos/LayerPeek.entitlements' | Should -BeExactly @(
            '--force', '--sign', '-', '--timestamp=none', '--options', 'runtime', '--entitlements', '/r/build/macos/LayerPeek.entitlements', '/x/LayerPeek.app')
    }
    It 'reads the code directory flags from codesign -d (T-108)' {
        $output = @(
            'Executable=/x/LayerPeek.app/Contents/MacOS/LayerPeek'
            'Identifier=io.github.pfoltynek.LayerPeek'
            'CodeDirectory v=20500 size=3131 flags=0x10002(adhoc,runtime) hashes=87+7 location=embedded'
            'Executable Segment flags=0x1'
        )
        Get-CodesignFlags $output | Should -Be 0x10002
        Get-CodesignFlags @('CodeDirectory v=20400 size=2995 flags=0x2(adhoc) hashes=87+3 location=embedded') | Should -Be 0x2
        Get-CodesignFlags @('Executable Segment flags=0x1') | Should -BeNullOrEmpty
        Get-CodesignFlags @() | Should -BeNullOrEmpty
    }
    It 'reads the granted entitlement keys; any other value than true does not count as granted (T-108)' {
        $xml = '<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "https://www.apple.com/DTDs/PropertyList-1.0.dtd"><plist version="1.0"><dict><key>com.apple.security.cs.disable-library-validation</key><true/><key>com.apple.security.cs.allow-jit</key><false/></dict></plist>'
        Get-EntitlementKeys $xml | Should -BeExactly @('com.apple.security.cs.allow-jit=false', 'com.apple.security.cs.disable-library-validation')
        @(Get-EntitlementKeys '') | Should -BeNullOrEmpty
        @(Get-EntitlementKeys '<plist version="1.0"><dict/></plist>') | Should -BeNullOrEmpty
        Assert-ThrowsMatching { Get-EntitlementKeys '<plist version="1.0"><array/></plist>' } 'not a plist with a dict'
    }
    It 'grants the main executable only what Native AOT and the ad-hoc signed libraries need (T-108)' {
        $mac = Get-MacBundleSettings
        $mac.EntitlementKeys | Should -BeExactly @('com.apple.security.cs.disable-library-validation')
        $file = Join-Path $script:RepoRoot $mac.Entitlements
        Get-MacEntitlementsPath | Should -BeExactly (Resolve-Path -LiteralPath $file).ProviderPath
        # The file grants exactly the expected keys: never the DYLD_* variables (finding N3), JIT, unsigned executable
        # memory or a debugger (get-task-allow).
        Get-EntitlementKeys ([System.IO.File]::ReadAllText($file)) | Should -BeExactly $mac.EntitlementKeys
    }
    It 'builds a compressed read-only HFS+ image named LayerPeek' {
        Get-MacDiskImageArguments -SourceFolder '/w/dmg' -Destination '/d/LayerPeek-1.2.3-osx-arm64.dmg' | Should -BeExactly @(
            'create', '-volname', 'LayerPeek', '-srcfolder', '/w/dmg', '-fs', 'HFS+', '-format', 'UDZO', '-imagekey', 'zlib-level=9', '-nospotlight', '-quiet', '/d/LayerPeek-1.2.3-osx-arm64.dmg')
    }
    It 'reads the LaunchServices type of a process (no Dock icon = UIElement)' {
        $list = @(
            ' 8) "LayerPeek" ASN:0x0-0x1a01a: '
            '    bundleID="io.github.pfoltynek.LayerPeek"'
            '    pid = 4242 token=[sess=100002 pid=4242 uid:501] type="UIElement" flavor=3 Version="0.2.0" fileType="APPL"'
            '    pid = 42 token=[sess=100002 pid=42 uid:501] type="Foreground" flavor=3'
        )
        Get-LaunchServicesAppType -ListOutput $list -ProcessId 4242 | Should -BeExactly 'UIElement'
        Get-LaunchServicesAppType -ListOutput $list -ProcessId 42 | Should -BeExactly 'Foreground'
        Get-LaunchServicesAppType -ListOutput $list -ProcessId 424 | Should -BeNullOrEmpty
        Get-LaunchServicesAppType -ListOutput @() -ProcessId 1 | Should -BeNullOrEmpty
    }
    It 'tells whether LaunchServices has the bundle at exactly this path' {
        $dump = @(
            'path:                       /w/release/0.2.0/app/osx-arm64/LayerPeek.app (0x1abc)'
            'path:                       /Applications/LayerPeek.app'
        )
        Get-LaunchServicesRegistration -DumpOutput $dump -BundlePath '/w/release/0.2.0/app/osx-arm64/LayerPeek.app' | Should -BeTrue
        Get-LaunchServicesRegistration -DumpOutput $dump -BundlePath '/Applications/LayerPeek.app/' | Should -BeTrue
        Get-LaunchServicesRegistration -DumpOutput $dump -BundlePath '/w/release/0.2.0/app/osx-arm64/LayerPeek.ap' | Should -BeFalse
        Get-LaunchServicesRegistration -DumpOutput @() -BundlePath '/Applications/LayerPeek.app' | Should -BeFalse
        # The real dump and list have empty lines.
        Get-LaunchServicesRegistration -DumpOutput @('', $dump[1]) -BundlePath '/Applications/LayerPeek.app' | Should -BeTrue
        Get-LaunchServicesAppType -ListOutput @('', '    pid = 7 type="UIElement"') -ProcessId 7 | Should -BeExactly 'UIElement'
        @(Get-SmokePreferenceKeys @('', '{', '}')) | Should -BeNullOrEmpty
    }
    Context 'on macOS (codesign, sips, iconutil, hdiutil; nothing is mounted)' -Skip:(-not $IsMacOS) {
        BeforeAll {
            # A bundle whose executable starts registers with LaunchServices in the user's database (T-108): every test
            # that starts one unregisters it, and nothing under the temporary root of the tests may stay registered.
            $script:Lsregister = '/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister'
            function Get-TestBundleRegistrations {
                $leaf = Split-Path -Leaf $script:TempRoot
                @(& $script:Lsregister -dump 2>$null | ForEach-Object { "$_" } |
                    Where-Object { $_ -cmatch '^path:\s+(.*?)(\s+\(0x[0-9a-f]+\))?$' -and $Matches[1].Contains("/$leaf/") } |
                    ForEach-Object { $_ -creplace '^path:\s+(.*?)(\s+\(0x[0-9a-f]+\))?$', '$1' } | Sort-Object -Unique)
            }
            function Remove-TestBundleRegistrations {
                foreach ($path in Get-TestBundleRegistrations) { & $script:Lsregister -u $path 2>$null }
            }
        }
        AfterAll {
            # The safety net for a test that failed before its own cleanup.
            Remove-TestBundleRegistrations
        }
        It 'signs a bundle ad hoc inside out and codesign verifies it strictly; a changed file breaks the seal' {
            $destination = Join-Path $script:TempRoot "mac-sign-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
            $null = New-Item -ItemType Directory -Path $destination
            $app = New-MacAppBundle -PublishDirectory $script:MacPublish -Destination $destination -Version '1.2.3' -PlistTemplate $script:PlistTemplate -IconFile $script:MacIcon
            @(Get-MacSignatureProblems $app).Count | Should -BeGreaterThan 0
            Invoke-MacAdHocSign $app
            @(Get-MacSignatureProblems $app) | Should -BeNullOrEmpty
            $details = (& /usr/bin/codesign -dv $app 2>&1) -join "`n"
            $details | Should -Match 'Signature=adhoc'
            $details | Should -Match ([regex]::Escape("Identifier=$(Get-MacBundleIdentifier $script:PlistTemplate)"))
            (& /usr/bin/codesign -dv (Join-Path $app 'Contents' 'MacOS' 'libSkiaSharp.dylib') 2>&1) -join "`n" | Should -Match 'Signature=adhoc'
            # T-108: the hardened runtime on the executable and the library, the entitlements on the executable only.
            @(Get-MacHardenedRuntimeProblems $app) | Should -BeNullOrEmpty
            (& /usr/bin/codesign -d --verbose=4 $app 2>&1) -join "`n" | Should -Match 'flags=0x10002\(adhoc,runtime\)'
            (& /usr/bin/codesign -d --verbose=4 (Join-Path $app 'Contents' 'MacOS' 'libSkiaSharp.dylib') 2>&1) -join "`n" | Should -Match 'flags=0x10002\(adhoc,runtime\)'
            @(Get-EntitlementKeys ((& /usr/bin/codesign -d --entitlements - --xml (Join-Path $app 'Contents' 'MacOS' 'libSkiaSharp.dylib') 2>$null) -join '')) | Should -BeNullOrEmpty
            # A check against another list of entitlements, and a bundle re-signed without the runtime, are reported.
            @(Get-MacHardenedRuntimeProblems $app -ExpectedEntitlements @('com.apple.security.cs.allow-jit'))[0] | Should -Match 'has the entitlements .*disable-library-validation.*expected exactly .*allow-jit'
            $null = & /usr/bin/codesign --force --sign - --timestamp=none (Join-Path $app 'Contents' 'MacOS' 'libSkiaSharp.dylib') 2>&1
            $problems = @(Get-MacHardenedRuntimeProblems $app)
            $problems.Count | Should -Be 1
            $problems[0] | Should -Match 'libSkiaSharp\.dylib is signed without the hardened runtime'
            Invoke-MacAdHocSign $app
            [System.IO.File]::AppendAllText((Join-Path $app 'Contents' 'Resources' 'LayerPeek.icns'), 'changed')
            @(Get-MacSignatureProblems $app).Count | Should -BeGreaterThan 0
        }
        It 'packs a bundle with vpk: ad hoc, hardened runtime and the entitlements of T-108 in Portable.zip and the .nupkg (T-058)' {
            Push-Location $script:RepoRoot
            try { $null = & dotnet vpk --help 2>&1; $restored = $LASTEXITCODE -eq 0 }
            finally { Pop-Location }
            if (-not $restored) { Set-ItResult -Skipped -Because 'vpk is not restored (dotnet tool restore)'; return }
            $destination = Join-Path $script:TempRoot "mac-vpk-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
            $null = New-Item -ItemType Directory -Path (Join-Path $destination 'bundle'), (Join-Path $destination 'out')
            $app = New-MacAppBundle -PublishDirectory $script:MacPublish -Destination (Join-Path $destination 'bundle') -Version '0.3.1' -PlistTemplate $script:PlistTemplate -IconFile $script:MacIcon
            $notes = New-TempFile "mac-vpk-notes-$([guid]::NewGuid().ToString('N').Substring(0, 8)).md" '- Notes.'
            $arguments = Get-VelopackMacPackArguments -Version '0.3.1' -Runtime 'osx-arm64' -AppPath $app -OutputDirectory (Join-Path $destination 'out') -ReleaseNotesFile $notes -Entitlements (Get-MacEntitlementsPath)
            Push-Location $script:RepoRoot
            try { $output = & dotnet @arguments 2>&1; $exit = $LASTEXITCODE }
            finally { Pop-Location }
            $exit | Should -Be 0 -Because ($output -join "`n")

            $dist = Join-Path $destination 'dist'
            $null = New-Item -ItemType Directory -Path $dist
            $feed = @(Copy-VelopackOutput -VelopackDirectory (Join-Path $destination 'out') -OutputDirectory $dist -Version '0.3.1' -Runtime 'osx-arm64')
            $feed.Count | Should -Be 4
            (Get-Content -LiteralPath (Join-Path $dist 'releases.osx-arm64.json') -Raw | ConvertFrom-Json).Assets[0].FileName | Should -BeExactly 'LayerPeek-0.3.1-osx-arm64-full.nupkg'
            $portable = Expand-ZipWithDitto -ZipPath (Join-Path $destination 'out' 'LayerPeek-osx-arm64-Portable.zip') -Destination (Join-Path $destination 'portable')
            $signed = Join-Path $portable 'LayerPeek.app'
            $package = Expand-ZipWithDitto -ZipPath (Join-Path $dist 'LayerPeek-0.3.1-osx-arm64-full.nupkg') -Destination (Join-Path $destination 'package')

            @(Get-MacSignatureProblems $signed) | Should -BeNullOrEmpty
            @(Get-MacVelopackBundleProblems -AppPath $signed -Version '0.3.1' -Runtime 'osx-arm64') | Should -BeNullOrEmpty
            @(Get-MacHardenedRuntimeProblems $signed) | Should -BeNullOrEmpty
            @(Get-MacHardenedRuntimeProblems (Join-Path $package 'lib' 'app')) | Should -BeNullOrEmpty
            (& /usr/bin/codesign -d --verbose=4 (Join-Path $signed 'Contents' 'MacOS' 'UpdateMac') 2>&1) -join "`n" | Should -Match 'flags=0x10002\(adhoc,runtime\)'
            # The Info.plist of the app step is kept (bundle identifier, LSUIElement, version).
            (& /usr/bin/plutil -extract CFBundleIdentifier raw (Join-Path $signed 'Contents' 'Info.plist')) | Should -BeExactly (Get-MacBundleIdentifier $script:PlistTemplate)
            (& /usr/bin/plutil -extract CFBundleShortVersionString raw (Join-Path $signed 'Contents' 'Info.plist')) | Should -BeExactly '0.3.1'
            # The .tar.gz of the app keeps the manifest link and verifies after unpacking.
            $archive = New-ReleaseArchive -SourceDirectory $portable -Destination (Join-Path $destination 'LayerPeek-0.3.1-osx-arm64.tar.gz')
            $unpacked = Join-Path $destination 'unpacked'
            $null = New-Item -ItemType Directory -Path $unpacked
            & /usr/bin/tar -xzf $archive -C $unpacked
            $LASTEXITCODE | Should -Be 0
            @(Get-MacSignatureProblems (Join-Path $unpacked 'LayerPeek.app')) | Should -BeNullOrEmpty
            (Get-Item -LiteralPath (Join-Path $unpacked 'LayerPeek.app' 'Contents' 'MacOS' 'sq.version')).LinkType | Should -BeExactly 'SymbolicLink'
        }
        It 'lints the Info.plist and the InfoPlist.strings of the bundle; signed with them it verifies strictly (T-097)' {
            $destination = Join-Path $script:TempRoot "mac-l10n-sign-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
            $null = New-Item -ItemType Directory -Path $destination
            $app = New-MacAppBundle -PublishDirectory $script:MacPublish -Destination $destination -Version '1.2.3' -PlistTemplate $script:PlistTemplate -IconFile $script:MacIcon -LocalizationDirectory $script:Localizations
            @(Get-MacPlistLintProblems $app) | Should -BeNullOrEmpty
            (& /usr/bin/plutil -extract NSLocalNetworkUsageDescription raw (Join-Path $app 'Contents' 'Info.plist')) | Should -Match 'local network'
            Invoke-MacAdHocSign $app
            @(Get-MacSignatureProblems $app) | Should -BeNullOrEmpty
            # The localizations are sealed resources: a change breaks the signature.
            $czech = Join-Path $app 'Contents' 'Resources' 'cs.lproj' 'InfoPlist.strings'
            (& /usr/bin/codesign -d --verbose=4 $app 2>&1) -join "`n" | Should -Match 'Sealed Resources'
            [System.IO.File]::AppendAllText($czech, "`n/* changed */`n")
            @(Get-MacSignatureProblems $app).Count | Should -BeGreaterThan 0
            # A broken file fails the lint.
            [System.IO.File]::AppendAllText($czech, '"broken" = ')
            $problems = @(Get-MacPlistLintProblems $app)
            $problems.Count | Should -Be 1
            $problems[0] | Should -Match 'plutil -lint failed for .*cs\.lproj/InfoPlist\.strings'
        }
        It 'requires the FFmpeg libraries in the bundle and signs them with it (T-026)' {
            $destination = Join-Path $script:TempRoot "mac-ffmpeg-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
            $null = New-Item -ItemType Directory -Path $destination
            $app = New-MacAppBundle -PublishDirectory $script:MacPublish -Destination $destination -Version '1.2.3' -PlistTemplate $script:PlistTemplate -IconFile $script:MacIcon
            $missing = @(Get-MacBundleLibraryProblems $app)
            $missing.Count | Should -Be 5
            $missing[0] | Should -Match 'no Contents/MacOS/libavformat\.63\.dylib'
            $missing[4] | Should -Match 'no Contents/Resources/FFmpeg-LICENSE\.txt'
            # From a publish folder like the real one: the libraries (Mach-O) go to Contents/MacOS, the licence (data, which
            # codesign would refuse there as unsigned code) to Contents/Resources.
            $publish = Join-Path $destination 'publish'
            Copy-Item -LiteralPath $script:MacPublish -Destination $publish -Recurse
            foreach ($name in (Get-MacBundleSettings).FFmpegLibraries) { Copy-Item -LiteralPath '/usr/bin/true' -Destination (Join-Path $publish $name) }
            New-StandInFile (Join-Path $publish 'FFmpeg-LICENSE.txt') 'GNU LESSER GENERAL PUBLIC LICENSE'
            $null = New-Item -ItemType Directory -Path (Join-Path $destination 'full')
            $app = New-MacAppBundle -PublishDirectory $publish -Destination (Join-Path $destination 'full') -Version '1.2.3' -PlistTemplate $script:PlistTemplate -IconFile $script:MacIcon
            $macOS = Join-Path $app 'Contents' 'MacOS'
            Test-Path -LiteralPath (Join-Path $app 'Contents' 'Resources' 'FFmpeg-LICENSE.txt') | Should -BeTrue
            Test-Path -LiteralPath (Join-Path $macOS 'FFmpeg-LICENSE.txt') | Should -BeFalse
            @(Get-MacBundleLibraryProblems $app) | Should -BeNullOrEmpty
            $order = @(Get-MacSigningOrder $app)
            $order[-1] | Should -BeExactly (Resolve-Path -LiteralPath $app).ProviderPath
            foreach ($name in 'libavcodec.63.dylib', 'libavformat.63.dylib', 'libavutil.61.dylib', 'libswscale.10.dylib') { $order | Should -Contain (Join-Path $macOS $name) }
            Invoke-MacAdHocSign $app
            @(Get-MacSignatureProblems $app) | Should -BeNullOrEmpty
            (& /usr/bin/codesign -dv (Join-Path $macOS 'libavformat.63.dylib') 2>&1) -join "`n" | Should -Match 'Signature=adhoc'
        }
        It 'loads the ad-hoc signed libraries of the bundle under the hardened runtime and ignores DYLD_INSERT_LIBRARIES (T-108)' {
            # The hardened runtime keeps DYLD_INSERT_LIBRARIES out only while System Integrity Protection and AMFI enforce it.
            # GitHub's macOS runners (macOS 26 and 27) run with SIP off (T-218), where dyld honours the variable for every
            # process and the check proves nothing. Only a plain "enabled." without AMFI boot arguments counts as enforcing.
            $sip = ((& /usr/bin/csrutil status 2>&1) -join ' ').Trim()
            $bootArgs = ((& /usr/sbin/nvram boot-args 2>$null) -join ' ')
            if ($sip -notmatch 'status: enabled\.$' -or $bootArgs -match 'amfi_get_out_of_my_way|amfi=') {
                Set-ItResult -Skipped -Because "dyld does not enforce the hardened runtime here ($sip$(if ($bootArgs) { "; nvram $bootArgs" }))"
                return
            }
            # A real executable and library (clang of the Xcode Command Line Tools, which the Native AOT build needs anyway):
            # the executable dlopens the library next to it, like the app loads Avalonia, Skia, HarfBuzz and FFmpeg.
            $destination = Join-Path $script:TempRoot "mac-runtime-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
            $publish = Join-Path $destination 'publish'
            $null = New-Item -ItemType Directory -Path $publish
            $sources = Join-Path $destination 'src'
            $null = New-Item -ItemType Directory -Path $sources
            [System.IO.File]::WriteAllText((Join-Path $sources 'main.c'), @'
#include <dlfcn.h>
#include <libgen.h>
#include <mach-o/dyld.h>
#include <stdio.h>
int main(void)
{
    char path[4096]; uint32_t size = sizeof path; char library[4200];
    if (_NSGetExecutablePath(path, &size) != 0) return 2;
    snprintf(library, sizeof library, "%s/libSkiaSharp.dylib", dirname(path));
    void *handle = dlopen(library, RTLD_NOW);
    if (!handle) { fprintf(stderr, "%s\n", dlerror()); return 3; }
    int (*answer)(void) = (int (*)(void))dlsym(handle, "answer");
    printf("loaded %d\n", answer ? answer() : -1);
    return 0;
}
'@)
            [System.IO.File]::WriteAllText((Join-Path $sources 'library.c'), 'int answer(void) { return 42; }')
            [System.IO.File]::WriteAllText((Join-Path $sources 'inject.c'), @'
#include <stdio.h>
#include <stdlib.h>
__attribute__((constructor)) static void injected(void)
{
    const char *path = getenv("LAYERPEEK_INJECT_LOG");
    FILE *file = path ? fopen(path, "a") : NULL;
    if (file) { fputs("injected\n", file); fclose(file); }
}
'@)
            & /usr/bin/xcrun clang -o (Join-Path $publish 'LayerPeek') (Join-Path $sources 'main.c') 2>&1 | Out-Null
            $LASTEXITCODE | Should -Be 0
            & /usr/bin/xcrun clang -dynamiclib -o (Join-Path $publish 'libSkiaSharp.dylib') (Join-Path $sources 'library.c') 2>&1 | Out-Null
            $LASTEXITCODE | Should -Be 0
            # Not $inject: PowerShell names are case-insensitive, the switch -Inject of Start-StandIn would hide it.
            $injectLibrary = Join-Path $destination 'inject.dylib'
            & /usr/bin/xcrun clang -dynamiclib -o $injectLibrary (Join-Path $sources 'inject.c') 2>&1 | Out-Null
            $LASTEXITCODE | Should -Be 0
            $null = New-Item -ItemType Directory -Path (Join-Path $destination 'bundle')
            $app = New-MacAppBundle -PublishDirectory $publish -Destination (Join-Path $destination 'bundle') -Version '1.2.3' -PlistTemplate $script:PlistTemplate -IconFile $script:MacIcon
            $exe = Join-Path $app 'Contents' 'MacOS' 'LayerPeek'
            $log = Join-Path $destination 'inject.log'
            function Start-StandIn([switch] $Inject) {
                $info = [System.Diagnostics.ProcessStartInfo]::new($exe)
                $info.RedirectStandardOutput = $true
                $info.RedirectStandardError = $true
                $info.UseShellExecute = $false
                if ($Inject) {
                    $info.Environment['DYLD_INSERT_LIBRARIES'] = $injectLibrary
                    $info.Environment['LAYERPEEK_INJECT_LOG'] = $log
                }
                $process = [System.Diagnostics.Process]::Start($info)
                $out = $process.StandardOutput.ReadToEnd() + $process.StandardError.ReadToEnd()
                $process.WaitForExit()
                # The exit code first, so that a failed check shows what the process printed.
                "$($process.ExitCode)|$out"
            }

            try {
                # Signed like the release: the library loads, the injected library does not.
                Invoke-MacAdHocSign $app
                @(Get-MacHardenedRuntimeProblems $app) | Should -BeNullOrEmpty
                Start-StandIn -Inject | Should -Match '^0\|loaded 42'
                Test-Path -LiteralPath $log | Should -BeFalse

                # Why disable-library-validation: without it dyld refuses the ad-hoc signed library (no Team ID).
                $none = Join-Path $destination 'none.entitlements'
                [System.IO.File]::WriteAllText($none, '<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict/></plist>')
                Invoke-MacAdHocSign $app -Entitlements $none
                Start-StandIn | Should -Match '(?s)^3\|.*different Team IDs'

                # The control: without the hardened runtime the same start loads the injected library (finding N3).
                $null = & /usr/bin/codesign --force --sign - --timestamp=none $app 2>&1
                Start-StandIn -Inject | Should -Match '^0\|loaded 42'
                Test-Path -LiteralPath $log | Should -BeTrue
            }
            finally {
                Remove-TestBundleRegistrations
            }
            @(Get-TestBundleRegistrations) | Should -BeNullOrEmpty
        }
        It 'makes the icns from the master PNG and removes its iconset' {
            $icon = Join-Path $script:TempRoot "icon-$([guid]::NewGuid().ToString('N').Substring(0, 8)).icns"
            New-MacIcon -MasterPng (Join-Path $script:RepoRoot (Get-MacBundleSettings).IconMaster) -Destination $icon | Should -BeExactly $icon
            (Get-Item -LiteralPath $icon).Length | Should -BeGreaterThan 1000
            [System.IO.File]::ReadAllBytes($icon)[0..3] | Should -BeExactly ([byte[]][char[]]'icns')
            Test-Path -LiteralPath ([System.IO.Path]::ChangeExtension($icon, 'iconset')) | Should -BeFalse
        }
        It 'puts the small variant into the 16 and 32 px images of the icns, not the scaled master' {
            $mac = Get-MacBundleSettings
            $exact = @{}
            foreach ($pixels in $mac.IconExact.Keys) { $exact[$pixels] = Join-Path $script:RepoRoot $mac.IconExact[$pixels] }
            $work = Join-Path $script:TempRoot "mac-icon-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
            $null = New-Item -ItemType Directory -Path $work
            $icon = New-MacIcon -MasterPng (Join-Path $script:RepoRoot $mac.IconMaster) -ExactPngs $exact -Destination (Join-Path $work 'LayerPeek.icns')
            # Back to an iconset; both sides through sips into the same format, so that only the pixels count.
            $back = Join-Path $work 'back.iconset'
            & /usr/bin/iconutil -c iconset $icon -o $back
            $LASTEXITCODE | Should -Be 0
            $pixels = {
                param([string] $Png)
                $bmp = Join-Path $work "$([guid]::NewGuid().ToString('N')).bmp"
                $null = & /usr/bin/sips -s format bmp $Png --out $bmp 2>&1
                $bytes = [System.IO.File]::ReadAllBytes($bmp)
                $offset = [System.BitConverter]::ToInt32($bytes, 10)
                , [byte[]] $bytes[$offset..($bytes.Length - 1)]
            }
            $same = { param([byte[]] $A, [byte[]] $B) [System.Linq.Enumerable]::SequenceEqual($A, $B) }
            # 16 pt @2x is kept as PNG: the same pixels as app-icon-macos-32.png.
            & $same (& $pixels (Join-Path $back 'icon_16x16@2x.png')) (& $pixels $exact[32]) | Should -BeTrue
            # 16 and 32 pt @1x are stored as ARGB: the same alpha everywhere, the same colour where opaque.
            foreach ($case in @(@{ Name = 'icon_16x16.png'; Pixels = 16 }, @{ Name = 'icon_32x32.png'; Pixels = 32 })) {
                [byte[]] $actual = & $pixels (Join-Path $back $case.Name)
                [byte[]] $expected = & $pixels $exact[$case.Pixels]
                $actual.Length | Should -Be ($case.Pixels * $case.Pixels * 4)
                $expected.Length | Should -Be $actual.Length
                $wrong = 0
                for ($i = 0; $i -lt $expected.Length; $i += 4) {
                    if ($actual[$i + 3] -ne $expected[$i + 3]) { $wrong++ }
                    elseif ($expected[$i + 3] -eq 255 -and ($actual[$i] -ne $expected[$i] -or $actual[$i + 1] -ne $expected[$i + 1] -or $actual[$i + 2] -ne $expected[$i + 2])) { $wrong++ }
                }
                $wrong | Should -Be 0 -Because "$($case.Name) is app-icon-macos-$($case.Pixels).png"
            }
            # 32 pt @2x (64 px) is the detailed variant scaled from the master, not the small one.
            $scaled = Join-Path $work 'scaled-64.png'
            $null = & /usr/bin/sips -z 64 64 (Join-Path $script:RepoRoot $mac.IconMaster) --out $scaled 2>&1
            & $same (& $pixels (Join-Path $back 'icon_32x32@2x.png')) (& $pixels $scaled) | Should -BeTrue
        }
        It 'has every image of the icns at its size with the body on Apple''s grid and the margin around it (T-098)' {
            $mac = Get-MacBundleSettings
            $exact = @{}
            foreach ($pixels in $mac.IconExact.Keys) { $exact[$pixels] = Join-Path $script:RepoRoot $mac.IconExact[$pixels] }
            $work = Join-Path $script:TempRoot "mac-icon-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
            $null = New-Item -ItemType Directory -Path $work
            $icon = New-MacIcon -MasterPng (Join-Path $script:RepoRoot $mac.IconMaster) -ExactPngs $exact -Destination (Join-Path $work 'LayerPeek.icns')
            $back = Join-Path $work 'back.iconset'
            & /usr/bin/iconutil -c iconset $icon -o $back
            $LASTEXITCODE | Should -Be 0
            $sizes = Get-MacIconSizes
            @(Get-ChildItem -LiteralPath $back -File | ForEach-Object Name | Sort-Object) | Should -Be @($sizes.Keys | Sort-Object)
            foreach ($name in $sizes.Keys) {
                $png = Join-Path $back $name
                $size = Get-PngPixelSize $png
                $size.Width | Should -Be $sizes[$name] -Because $name
                $size.Height | Should -Be $sizes[$name] -Because $name
                @(Get-MacIconImageProblems -Path $png -WorkDirectory $work) | Should -BeNullOrEmpty -Because $name
            }
            # The 1024 px image: a transparent border of 100 px around the 824 px body, apart from the drop shadow
            # (at most 22 % black, offset down) – the body is not the full canvas of the Windows icon (T-025).
            $bmp = Join-Path $work 'master.bmp'
            $null = & /usr/bin/sips -s format bmp (Join-Path $back 'icon_512x512@2x.png') --out $bmp 2>&1
            $master = ConvertFrom-BmpAlpha ([System.IO.File]::ReadAllBytes($bmp))
            $alpha = { param([int] $X, [int] $Y) [int] $master.Alpha[($Y * 1024) + $X] }
            & $alpha 512 99 | Should -BeLessThan 64
            & $alpha 512 100 | Should -Be 255
            & $alpha 99 512 | Should -BeLessThan 64
            & $alpha 100 512 | Should -Be 255
            & $alpha 923 512 | Should -Be 255
            & $alpha 924 512 | Should -BeLessThan 64
            & $alpha 512 923 | Should -Be 255
            & $alpha 512 924 | Should -BeLessThan 64
            (& $alpha 512 930) | Should -BeGreaterThan (& $alpha 512 93) -Because 'the shadow falls below the body'
            foreach ($corner in @(@(0, 0), @(1023, 0), @(0, 1023), @(1023, 1023), @(110, 110))) { & $alpha $corner[0] $corner[1] | Should -Be 0 }
        }
        It 'reproduces the committed macOS icon PNGs from their SVGs with tools/render-macos-icon.swift (T-098)' -Skip:(-not (Get-Command swift -ErrorAction SilentlyContinue)) {
            $work = Join-Path $script:TempRoot "mac-icon-render-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
            $null = New-Item -ItemType Directory -Path $work
            $null = & swift (Join-Path $script:RepoRoot 'tools' 'render-macos-icon.swift') --out $work 2>&1
            $LASTEXITCODE | Should -Be 0
            $assets = Join-Path $script:RepoRoot 'src' 'LayerPeek.App' 'Assets' 'AppIcon'
            foreach ($pixels in 1024, 32, 16) {
                $name = "app-icon-macos-$pixels.png"
                $rendered = [System.IO.File]::ReadAllBytes((Join-Path $work $name))
                $committed = [System.IO.File]::ReadAllBytes((Join-Path $assets $name))
                if ([System.Linq.Enumerable]::SequenceEqual($rendered, $committed)) { continue }
                # Not the same bytes (another macOS version may encode or anti-alias differently): the same pixels within
                # 2 per channel, decoded through sips into the same BMP format. Regenerate the PNGs when this fails.
                $decode = {
                    param([string] $Png)
                    $bmp = Join-Path $work "$([guid]::NewGuid().ToString('N')).bmp"
                    $null = & /usr/bin/sips -s format bmp $Png --out $bmp 2>&1
                    $bytes = [System.IO.File]::ReadAllBytes($bmp)
                    , [byte[]] $bytes[[System.BitConverter]::ToInt32($bytes, 10)..($bytes.Length - 1)]
                }
                [byte[]] $a = & $decode (Join-Path $work $name)
                [byte[]] $b = & $decode (Join-Path $assets $name)
                $a.Length | Should -Be ($pixels * $pixels * 4) -Because $name
                $b.Length | Should -Be $a.Length -Because $name
                $different = 0
                for ($i = 0; $i -lt $a.Length; $i++) { if ([Math]::Abs([int] $a[$i] - [int] $b[$i]) -gt 2) { $different++ } }
                $different | Should -Be 0 -Because "$name must be the rendering of its SVG (swift tools/render-macos-icon.swift)"
            }
        }
        It 'refuses a master that does not follow Apple''s grid (the full canvas of the Windows icon)' {
            $work = Join-Path $script:TempRoot "mac-icon-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
            $null = New-Item -ItemType Directory -Path $work
            # The 824 px body cropped and scaled to the whole canvas, like the tile of app-icon.svg.
            $cropped = Join-Path $work 'cropped.png'
            $fullBleed = Join-Path $work 'full-bleed.png'
            $null = & /usr/bin/sips --cropToHeightWidth 824 824 (Join-Path $script:RepoRoot (Get-MacBundleSettings).IconMaster) --out $cropped 2>&1
            $null = & /usr/bin/sips -z 1024 1024 $cropped --out $fullBleed 2>&1
            Assert-ThrowsMatching { New-MacIcon -MasterPng $fullBleed -Destination (Join-Path $work 'x.icns') } "does not follow Apple's grid: icon_16x16.png: the left edge"
            Test-Path -LiteralPath (Join-Path $work 'x.icns') | Should -BeFalse
            Test-Path -LiteralPath (Join-Path $work 'x.iconset') | Should -BeFalse
        }
        It 'refuses a small PNG of another size' {
            $work = Join-Path $script:TempRoot "mac-icon-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
            $null = New-Item -ItemType Directory -Path $work
            $small = Join-Path $script:RepoRoot (Get-MacBundleSettings).IconExact[32]
            Assert-ThrowsMatching { New-MacIcon -MasterPng $small -ExactPngs @{ 16 = $small } -Destination (Join-Path $work 'x.icns') } 'is 32 x 32 px'
            Test-Path -LiteralPath (Join-Path $work 'x.icns') | Should -BeFalse
            Test-Path -LiteralPath (Join-Path $work 'x.iconset') | Should -BeFalse
        }
        It 'makes a verified disk image with the signed app and the link to Applications, and an archive of the app without AppleDouble entries' {
            $work = Join-Path $script:TempRoot "mac-dmg-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
            $bundleFolder = Join-Path $work 'bundle'
            $null = New-Item -ItemType Directory -Path $bundleFolder
            $app = New-MacAppBundle -PublishDirectory $script:MacPublish -Destination $bundleFolder -Version '1.2.3' -PlistTemplate $script:PlistTemplate -IconFile $script:MacIcon
            Invoke-MacAdHocSign $app
            # An extended attribute on the app (like the quarantine flag of a download) must not reach the archive.
            & /usr/bin/xattr -w com.example.test yes (Join-Path $app 'Contents' 'Info.plist')
            $dmg = New-MacDiskImage -AppPath $app -Destination (Join-Path $work 'LayerPeek-1.2.3-osx-arm64.dmg') -WorkDirectory $work
            Test-Path -LiteralPath $dmg | Should -BeTrue
            Test-Path -LiteralPath (Join-Path $work 'dmg') | Should -BeFalse
            $info = (& /usr/bin/hdiutil imageinfo $dmg 2>&1) -join "`n"
            $info | Should -Match 'Format: UDZO'
            $tgz = New-ReleaseArchive -SourceDirectory $bundleFolder -Destination (Join-Path $work 'LayerPeek-1.2.3-osx-arm64.tar.gz')
            $entries = @(& /usr/bin/tar -tzf $tgz)
            $entries | Should -Contain './LayerPeek.app/Contents/MacOS/LayerPeek'
            $entries | Should -Contain './LayerPeek.app/Contents/_CodeSignature/CodeResources'
            @($entries | Where-Object { $_ -match '(^|/)\._' -or $_ -match '\.dSYM|\.pdb$' }) | Should -BeNullOrEmpty
            # Unpacked, the app is still validly signed.
            $unpacked = Join-Path $work 'unpacked'
            $null = New-Item -ItemType Directory -Path $unpacked
            & /usr/bin/tar -xzf $tgz -C $unpacked
            @(Get-MacSignatureProblems (Join-Path $unpacked 'LayerPeek.app')) | Should -BeNullOrEmpty
        }
    }
}

Describe 'Native AOT toolchain check (T-224)' {
    BeforeAll {
        # A stand-in vswhere (a script, no Visual Studio needed): prints an installation path for the components in
        # $Installed and exits with $ExitCode. Get-NativeToolchainProblems calls it like the real one.
        function New-StandInVswhere([string[]] $Installed, [int] $ExitCode = 0) {
            $path = Join-Path $script:TempRoot "vswhere-$([guid]::NewGuid().ToString('N').Substring(0, 8)).ps1"
            $list = ($Installed | ForEach-Object { "'$_'" }) -join ', '
            $text = "`$requires = `$args[[array]::IndexOf(`$args, '-requires') + 1]`nif (@($list) -contains `$requires) { 'C:\BuildTools' }`nexit $ExitCode`n"
            [System.IO.File]::WriteAllText($path, $text)
            $path
        }
        $script:X64Component = 'Microsoft.VisualStudio.Component.VC.Tools.x86.x64'
        $script:Arm64Component = 'Microsoft.VisualStudio.Component.VC.Tools.ARM64'
    }
    It 'knows the MSVC component of every Windows RID it builds' {
        Get-MsvcToolchainComponent win-x64 | Should -BeExactly $script:X64Component
        # The component Microsoft Learn names for cross-compiling to ARM64 ("C++ ARM64/ARM64EC build tools").
        Get-MsvcToolchainComponent win-arm64 | Should -BeExactly $script:Arm64Component
        Get-MsvcToolchainComponent win-x86 | Should -BeNullOrEmpty
    }
    It 'finds nothing missing when the components of all requested RIDs are installed' {
        $vswhere = New-StandInVswhere $script:X64Component, $script:Arm64Component
        Get-NativeToolchainProblems -Runtimes win-x64, win-arm64 -HostOs windows -VswherePath $vswhere | Should -BeNullOrEmpty
    }
    It 'reports the missing ARM64 component for win-arm64 only' {
        $vswhere = New-StandInVswhere $script:X64Component
        Get-NativeToolchainProblems -Runtimes win-x64 -HostOs windows -VswherePath $vswhere | Should -BeNullOrEmpty
        Assert-Problems (Get-NativeToolchainProblems -Runtimes win-x64, win-arm64 -HostOs windows -VswherePath $vswhere) `
            "^The MSVC component Microsoft\.VisualStudio\.Component\.VC\.Tools\.ARM64 needed for the win-arm64 AOT publish is not installed\. See docs/prerequisites\.md\.$"
    }
    It 'reports the missing x64 component for win-x64' {
        $vswhere = New-StandInVswhere $script:Arm64Component
        Assert-Problems (Get-NativeToolchainProblems -Runtimes win-x64, win-arm64 -HostOs windows -VswherePath $vswhere) 'VC\.Tools\.x86\.x64 needed for the win-x64 AOT publish'
    }
    It 'counts a failing vswhere as a missing component' {
        $vswhere = New-StandInVswhere $script:X64Component, $script:Arm64Component -ExitCode 87
        Assert-Problems (Get-NativeToolchainProblems -Runtimes win-x64, win-arm64 -HostOs windows -VswherePath $vswhere) 'needed for the win-x64 AOT', 'needed for the win-arm64 AOT'
    }
    It 'reports a missing vswhere once' {
        $missing = Join-Path $script:TempRoot 'no-such-folder' 'vswhere.exe'
        Assert-Problems (Get-NativeToolchainProblems -Runtimes win-x64, win-arm64 -HostOs windows -VswherePath $missing) '^Visual Studio Build Tools are missing \(.*vswhere\.exe not found\)\. See docs/prerequisites\.md\.$'
    }
    It 'reports a Windows RID without a known MSVC component instead of querying vswhere with nothing' {
        $vswhere = New-StandInVswhere $script:X64Component
        Assert-Problems (Get-NativeToolchainProblems -Runtimes win-x86 -HostOs windows -VswherePath $vswhere) "No MSVC component is known for 'win-x86'"
    }
}

Describe 'PE architecture of a publish folder (T-224)' {
    BeforeAll {
        function New-PublishStandIn([int] $Machine) {
            $root = Join-Path $script:TempRoot "pe-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
            New-PeStandIn (Join-Path $root 'LayerPeek.exe') $Machine
            New-PeStandIn (Join-Path $root 'libSkiaSharp.dll') $Machine
            New-PeStandIn (Join-Path $root 'av_libglesv2.DLL') $Machine -HeaderOffset 0x100
            # Not checked: no PE file types.
            New-StandInFile (Join-Path $root 'LayerPeek.pdb') 'symbols'
            New-StandInFile (Join-Path $root 'FFmpeg-LICENSE.txt') 'license'
            $root
        }
    }
    It 'reads the machine type <Name> of a PE header' -ForEach @(
        @{ Name = 'x64'; Machine = 0x8664 }
        @{ Name = 'ARM64'; Machine = 0xAA64 }
        @{ Name = 'x86'; Machine = 0x014C }
    ) {
        $path = Join-Path $script:TempRoot "machine-$Name.dll"
        New-PeStandIn $path $Machine
        Get-PeMachine $path | Should -Be $Machine
    }
    It 'reads no machine type from a file that is not a PE image (<Name>)' -ForEach @(
        @{ Name = 'text'; Bytes = [System.Text.Encoding]::ASCII.GetBytes('not a binary at all, just text that is long enough for a DOS header ......') }
        @{ Name = 'empty'; Bytes = [byte[]]::new(0) }
        @{ Name = 'MZ only'; Bytes = [byte[]](0x4D, 0x5A, 0, 0) }
    ) {
        $path = Join-Path $script:TempRoot "not-pe-$($Name.Replace(' ', '-')).dll"
        [System.IO.File]::WriteAllBytes($path, $Bytes)
        Get-PeMachine $path | Should -BeNullOrEmpty
    }
    It 'reads no machine type when e_lfanew points outside the file or at no PE signature' {
        $path = Join-Path $script:TempRoot 'bad-offset.dll'
        New-PeStandIn $path 0xAA64
        $bytes = [System.IO.File]::ReadAllBytes($path)
        [BitConverter]::GetBytes([int] 0x7FFF0000).CopyTo($bytes, 0x3C)
        [System.IO.File]::WriteAllBytes($path, $bytes)
        Get-PeMachine $path | Should -BeNullOrEmpty
        [BitConverter]::GetBytes([int] 0x40).CopyTo($bytes, 0x3C)
        [System.IO.File]::WriteAllBytes($path, $bytes)
        Get-PeMachine $path | Should -BeNullOrEmpty
    }
    It 'accepts a <Runtime> publish folder whose exe and DLLs are all <Name>' -ForEach @(
        @{ Runtime = 'win-arm64'; Name = 'ARM64'; Machine = 0xAA64 }
        @{ Runtime = 'win-x64'; Name = 'x64'; Machine = 0x8664 }
    ) {
        $root = New-PublishStandIn $Machine
        $check = Get-PublishArchitectureCheck -Directory $root -Runtime $Runtime
        $check.Problems | Should -BeNullOrEmpty
        $check.Expected | Should -BeExactly ('{0} (0x{1:X4})' -f $Name, $Machine)
        $check.Files | Should -BeExactly @('av_libglesv2.DLL', 'LayerPeek.exe', 'libSkiaSharp.dll')
    }
    It 'names every x64 or non-PE file in a win-arm64 publish folder, also in a subfolder' {
        $root = New-PublishStandIn 0xAA64
        New-PeStandIn (Join-Path $root 'avcodec-63.dll') 0x8664
        New-PeStandIn (Join-Path $root 'sub' 'native.dll') 0x014C
        New-StandInFile (Join-Path $root 'broken.dll') 'not a PE file'
        $check = Get-PublishArchitectureCheck -Directory $root -Runtime win-arm64
        Assert-Problems $check.Problems `
            '^avcodec-63\.dll is x64 \(0x8664\), expected ARM64 \(0xAA64\) for win-arm64\.$', `
            "^sub[\\/]native\.dll is x86 \(0x014C\), expected ARM64", `
            '^broken\.dll is not a PE image\.$'
    }
    It 'names an ARM64 exe in a win-x64 publish folder and an unknown machine type by its number' {
        $root = New-PublishStandIn 0x8664
        New-PeStandIn (Join-Path $root 'LayerPeek.exe') 0xAA64
        New-PeStandIn (Join-Path $root 'odd.dll') 0x1234
        Assert-Problems (Get-PublishArchitectureCheck -Directory $root -Runtime win-x64).Problems `
            '^LayerPeek\.exe is ARM64 \(0xAA64\), expected x64 \(0x8664\) for win-x64\.$', '^odd\.dll is 0x1234, expected x64'
    }
    It 'reports a missing exe' {
        $root = New-PublishStandIn 0xAA64
        Remove-Item -LiteralPath (Join-Path $root 'LayerPeek.exe')
        Assert-Problems (Get-PublishArchitectureCheck -Directory $root -Runtime win-arm64).Problems '^LayerPeek\.exe is missing in '
    }
    It 'refuses a runtime without a known PE machine type (<_>)' -ForEach 'osx-arm64', 'win-x86' {
        $root = New-PublishStandIn 0xAA64
        Assert-Problems (Get-PublishArchitectureCheck -Directory $root -Runtime $_).Problems "No PE machine type is known for runtime '$_' \(known: win-x64, win-arm64\)\."
    }
    It 'hands the RID of the app to the camera library (FFmpeg of that RID, T-225) and builds LayerPeek.Core once' {
        # The library is RID-agnostic (built without RuntimeIdentifier), so build/FFmpeg.targets would hand the libraries of
        # the host to a win-arm64 publish; the App (and the FFmpeg tests) pass their RID as LayerPeekAppRuntimeIdentifier,
        # build/FFmpeg.targets builds the libraries of that RID (win-arm64: cross build, T-225), and the library keeps the
        # property from its reference to Core (else Core is a second project instance, T-224 review).
        # Evaluation only (-getItem / -getProperty): nothing is built or written.
        function Evaluate([string] $Project, [string[]] $Arguments) {
            $path = Join-Path $script:RepoRoot 'src' $Project "$Project.csproj"
            $json = (& dotnet msbuild $path -nologo -nr:false @Arguments 2>&1) -join "`n"
            if ($LASTEXITCODE -ne 0) { throw "dotnet msbuild failed: $json" }
            $json
        }
        function Reference([string] $Project, [string] $Target, [string[]] $Arguments = @(), [string] $Folder = 'src') {
            $path = Join-Path $script:RepoRoot $Folder $Project "$Project.csproj"
            $json = (& dotnet msbuild $path -nologo -nr:false -getItem:ProjectReference @Arguments 2>&1) -join "`n"
            if ($LASTEXITCODE -ne 0) { throw "dotnet msbuild failed: $json" }
            $references = @(($json | ConvertFrom-Json).Items.ProjectReference | Where-Object Filename -EQ $Target)
            $references | Should -HaveCount 1
            $references[0]
        }
        foreach ($rid in 'win-arm64', 'win-x64', 'osx-arm64') {
            (Reference 'LayerPeek.App' 'LayerPeek.Camera.FFmpeg' "-p:RuntimeIdentifier=$rid").AdditionalProperties | Should -BeExactly "LayerPeekAppRuntimeIdentifier=$rid"
        }
        (Reference 'LayerPeek.App' 'LayerPeek.Camera.FFmpeg').AdditionalProperties | Should -BeNullOrEmpty
        # dotnet test -r win-arm64 on an ARM64 machine (T-227) gets the ARM64 libraries the same way.
        (Reference 'LayerPeek.Camera.FFmpeg.Tests' 'LayerPeek.Camera.FFmpeg' '-p:RuntimeIdentifier=win-arm64' -Folder 'tests').AdditionalProperties | Should -BeExactly 'LayerPeekAppRuntimeIdentifier=win-arm64'
        (Reference 'LayerPeek.Camera.FFmpeg.Tests' 'LayerPeek.Camera.FFmpeg' -Folder 'tests').AdditionalProperties | Should -BeNullOrEmpty
        $core = Reference 'LayerPeek.Camera.FFmpeg' 'LayerPeek.Core'
        $core.UndefineProperties | Should -BeExactly 'LayerPeekAppRuntimeIdentifier'
        $core.GlobalPropertiesToRemove | Should -BeExactly 'LayerPeekAppRuntimeIdentifier'
        # -getProperty of one property prints the bare value. On Windows win-arm64 now has FFmpeg (T-225), like win-x64.
        $default = (Evaluate 'LayerPeek.Camera.FFmpeg' '-getProperty:LayerPeekFFmpegEnabled').Trim()
        if ($IsWindows) {
            (Evaluate 'LayerPeek.Camera.FFmpeg' '-getProperty:LayerPeekFFmpegEnabled', '-p:LayerPeekAppRuntimeIdentifier=win-arm64').Trim() | Should -BeExactly 'true'
            (Evaluate 'LayerPeek.Camera.FFmpeg' '-getProperty:LayerPeekFFmpegEnabled', '-p:LayerPeekAppRuntimeIdentifier=win-x64').Trim() | Should -BeExactly 'true'
        }
        if ($IsWindows -and (Get-HostArchitecture) -eq 'x64') { $default | Should -BeExactly 'true' }
        # The selection per RID and host in detail: build/FFmpeg.Tests.ps1.
    }
    It 'is called by release-build.ps1 before the smoke test and by aot-smoke.ps1 before the start' {
        $build = Get-Content -LiteralPath (Join-Path $script:RepoRoot 'scripts' 'release-build.ps1') -Raw
        $build | Should -Match 'Get-PublishArchitectureCheck -Directory \$publishDir -Runtime \$rid'
        $build.IndexOf('Get-PublishArchitectureCheck') | Should -BeLessThan $build.IndexOf('Invoke-Native "AOT smoke test $rid"')
        $smoke = Get-Content -LiteralPath (Join-Path $script:RepoRoot 'scripts' 'aot-smoke.ps1') -Raw
        $smoke | Should -Match 'Get-PublishArchitectureCheck -Directory \$publishFolder -Runtime \$Runtime'
        $smoke.IndexOf('Get-PublishArchitectureCheck') | Should -BeLessThan $smoke.IndexOf('Backup-SmokeProfile -SmokeProfile')
    }
}

Describe 'Physical paths (symlinked working copy)' {
    BeforeAll {
        $script:LinkRoot = Join-Path $script:TempRoot 'links'
        $script:RealRepo = Join-Path $script:LinkRoot 'real' 'repo'
        $null = New-Item -ItemType Directory -Path (Join-Path $script:RealRepo 'src' 'App')
        if (-not $IsWindows) {
            # ~/SourceCode -> /Volumes/Data/SourceCode, here as an absolute and a relative link, the second through the first.
            $null = New-Item -ItemType SymbolicLink -Path (Join-Path $script:LinkRoot 'abs') -Target (Join-Path $script:LinkRoot 'real')
            $null = New-Item -ItemType SymbolicLink -Path (Join-Path $script:LinkRoot 'rel') -Target 'abs'
        }
    }
    It 'resolves every symbolic link in the path' -Skip:$IsWindows {
        $expected = Resolve-PhysicalPath (Join-Path $script:RealRepo 'src' 'App')
        Resolve-PhysicalPath (Join-Path $script:LinkRoot 'abs' 'repo' 'src' 'App') | Should -BeExactly $expected
        Resolve-PhysicalPath (Join-Path $script:LinkRoot 'rel' 'repo' 'src' 'App') | Should -BeExactly $expected
        # The temp folder itself lies below a link on macOS (/var -> /private/var).
        $expected | Should -BeExactly (& /bin/realpath (Join-Path $script:RealRepo 'src' 'App'))
    }
    It 'returns a path without any symbolic link segment' -Skip:$IsWindows {
        $path = Resolve-PhysicalPath (Join-Path $script:LinkRoot 'rel' 'repo')
        $current = ''
        foreach ($segment in $path.Split('/', [System.StringSplitOptions]::RemoveEmptyEntries)) {
            $current = "$current/$segment"
            (Get-Item -LiteralPath $current -Force).LinkTarget | Should -BeNullOrEmpty
        }
    }
    It 'keeps the Resolve-Path result on Windows' -Skip:(-not $IsWindows) {
        $path = Join-Path $script:RealRepo 'src' '..' 'src' 'App'
        Resolve-PhysicalPath $path | Should -BeExactly (Resolve-Path -LiteralPath $path).ProviderPath
    }
    It 'fails for a missing path' {
        { Resolve-PhysicalPath (Join-Path $script:LinkRoot 'missing') } | Should -Throw
    }
    It 'resolves the existing beginning of a missing path with -AllowMissing' -Skip:$IsWindows {
        $expected = Join-Path (Resolve-PhysicalPath $script:RealRepo) 'missing' 'deeper'
        Resolve-PhysicalPath (Join-Path $script:LinkRoot 'rel' 'repo' 'missing' 'deeper') -AllowMissing | Should -BeExactly $expected
    }
    It 'is used for every path the scripts hand to dotnet' {
        foreach ($name in 'release-build.ps1', 'release-upload.ps1', 'release-publish.ps1', 'release.ps1', 'aot-smoke.ps1') {
            $text = Get-Content -LiteralPath (Join-Path $script:RepoRoot 'scripts' $name) -Raw
            $text | Should -Match 'Resolve-PhysicalPath \(Join-Path \$PSScriptRoot' -Because $name
            $text | Should -Not -Match 'Resolve-Path \(Join-Path \$PSScriptRoot' -Because $name
        }
    }
}

Describe 'Child pwsh (any installation)' {
    BeforeAll {
        $script:FakeHome = Join-Path $script:TempRoot 'pwsh-home'
        $null = New-Item -ItemType Directory -Path $script:FakeHome
        $null = New-Item -ItemType File -Path (Join-Path $script:FakeHome 'pwsh.dll')
        $script:EmptyHome = Join-Path $script:TempRoot 'pwsh-home-empty'
        $null = New-Item -ItemType Directory -Path $script:EmptyHome
    }
    It 'starts an installed pwsh directly' {
        # Paths of the current OS: System.IO.Path splits only its own separators.
        $path = if ($IsWindows) { 'C:\Program Files\PowerShell\7\pwsh.exe' } else { '/usr/local/bin/pwsh' }
        @(Get-PwshCommand -ProcessPath $path -PowerShellHome $script:FakeHome) | Should -BeExactly @($path)
    }
    It 'starts pwsh.dll in the dotnet host for the dotnet global tool' {
        $command = @(Get-PwshCommand -ProcessPath '/opt/dotnet/dotnet' -PowerShellHome $script:FakeHome)
        $command.Count | Should -Be 2
        $command | Should -BeExactly @('/opt/dotnet/dotnet', (Join-Path $script:FakeHome 'pwsh.dll'))
    }
    It 'fails clearly when it cannot tell how to start pwsh' {
        { Get-PwshCommand -ProcessPath '/opt/dotnet/dotnet' -PowerShellHome $script:EmptyHome } | Should -Throw '*pwsh.dll*'
    }
    It 'runs the same PowerShell, passes the arguments and the exit code' {
        $output = Invoke-Pwsh -NoProfile -NonInteractive -Command '$PSVersionTable.PSVersion.ToString(); exit 7'
        $LASTEXITCODE | Should -Be 7
        $output | Should -BeExactly $PSVersionTable.PSVersion.ToString()
    }
    It 'passes pipeline input to the standard input of the child' {
        $output = 'first', 'second' | Invoke-Pwsh -NoProfile -NonInteractive -Command '$input | ForEach-Object { "got $_" }'
        $output | Should -BeExactly @('got first', 'got second')
    }
    It 'is used everywhere a script starts pwsh again' {
        foreach ($file in Get-ChildItem -LiteralPath (Join-Path $script:RepoRoot 'scripts') -Recurse -Include '*.ps1', '*.psm1') {
            Get-Content -LiteralPath $file.FullName -Raw | Should -Not -Match '&\s*\(\[Environment\]::ProcessPath\)' -Because $file.Name
        }
    }
}

Describe 'AOT smoke script with an existing publish folder' {
    BeforeAll {
        # A publish folder whose path holds wildcard characters ([ ]): it must be addressed literally.
        $script:SmokeDir = Join-Path $script:TempRoot 'publish [x64]'
        $null = New-Item -ItemType Directory -Path $script:SmokeDir
        # A stand-in "app" that exits right away: proves the executable was found and started, without the real app.
        $exeName = if ($IsWindows) { 'LayerPeek.exe' } else { 'LayerPeek' }
        $standIn = if ($IsWindows) { Join-Path $env:SystemRoot 'System32' 'hostname.exe' } else { '/usr/bin/true' }
        Copy-Item -LiteralPath $standIn -Destination (Join-Path $script:SmokeDir $exeName)
        $script:SmokeScript = Join-Path $script:RepoRoot 'scripts' 'aot-smoke.ps1'
    }
    It 'finds the executable in a folder with [ ] in its path and leaves the folder in place' {
        # -SkipShellIntegration: no running-instance check (other tests may start the real app meanwhile), no Start menu
        # shortcut and no toast history of the real user profile are read or changed; -ProfileRoot: a stand-in profile
        # instead of the real data and log folders.
        $profileRoot = New-SmokeStandInProfile
        $profileBefore = Get-TreeState $profileRoot
        $before = @(Get-ChildItem -LiteralPath $script:SmokeDir -Force | ForEach-Object Name)
        $output = Invoke-Pwsh -NoProfile -NonInteractive -File $script:SmokeScript -PublishDir $script:SmokeDir -Seconds 5 -SkipShellIntegration -ProfileRoot $profileRoot 2>&1 | Out-String
        $LASTEXITCODE | Should -Be 1
        # The stand-in exits at once, so the check fails because the app exited, not because nothing was found.
        $output | Should -Match 'App exited after start'
        $output | Should -Not -Match 'Published executable not found|already running|Toasts|shortcut|NOT restored'
        @(Get-ChildItem -LiteralPath $script:SmokeDir -Force | ForEach-Object Name) | Should -BeExactly $before
        Get-TreeState $profileRoot | Should -BeExactly $profileBefore
    }
    It 'refuses a Windows runtime that is not released (<_>) and starts nothing' -ForEach 'win-x86', 'WIN-X86' {
        $profileRoot = New-SmokeStandInProfile
        $profileBefore = Get-TreeState $profileRoot
        $output = Invoke-Pwsh -NoProfile -NonInteractive -File $script:SmokeScript -Runtime $_ -PublishDir $script:SmokeDir -Seconds 1 -SkipShellIntegration -ProfileRoot $profileRoot 2>&1 | Out-String
        $LASTEXITCODE | Should -Be 1
        $output | Should -Match "AOT smoke check NOT RUN: runtime '$_' is not a released Windows runtime \(win-x64, win-arm64\)\."
        $output | Should -Not -Match 'Publishing|Starting'
        Get-TreeState $profileRoot | Should -BeExactly $profileBefore
    }
    It 'says that win-arm64 cannot run on this x64 machine, and publishes and starts nothing (T-226)' -Skip:(-not ($IsWindows -and [System.Runtime.InteropServices.RuntimeInformation]::OSArchitecture -eq 'X64')) {
        $profileRoot = New-SmokeStandInProfile
        $profileBefore = Get-TreeState $profileRoot
        $before = @(Get-ChildItem -LiteralPath $script:SmokeDir -Force | ForEach-Object Name)
        foreach ($arguments in @(, @('-PublishDir', $script:SmokeDir)) + @(, @())) {
            $output = Invoke-Pwsh -NoProfile -NonInteractive -File $script:SmokeScript -Runtime win-arm64 @arguments -Seconds 1 -SkipShellIntegration -ProfileRoot $profileRoot 2>&1 | Out-String
            $LASTEXITCODE | Should -Be 1
            $output | Should -Match "AOT smoke check NOT RUN: runtime 'win-arm64' cannot run on this machine \(windows-x64\): Windows on x64 cannot run ARM64 binaries\. Run it on a Windows ARM64 device \(T-227\)\."
            $output | Should -Not -Match 'Publishing|Starting|FAILED'
        }
        @(Get-ChildItem -LiteralPath $script:SmokeDir -Force | ForEach-Object Name) | Should -BeExactly $before
        Get-TreeState $profileRoot | Should -BeExactly $profileBefore
    }
    It 'refuses a publish folder with a DLL of another architecture before it starts anything (T-224)' -Skip:(-not $IsWindows) {
        # The stand-in exe (hostname.exe of this x64 Windows) passes; the ARM64 DLL next to it does not.
        $publish = Join-Path $script:TempRoot "smoke-arch-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
        $null = New-Item -ItemType Directory -Path $publish
        Copy-Item -LiteralPath (Join-Path $script:SmokeDir 'LayerPeek.exe') -Destination $publish
        New-PeStandIn (Join-Path $publish 'libSkiaSharp.dll') 0xAA64
        $profileRoot = New-SmokeStandInProfile
        $profileBefore = Get-TreeState $profileRoot
        $output = Invoke-Pwsh -NoProfile -NonInteractive -File $script:SmokeScript -Runtime win-x64 -PublishDir $publish -Seconds 1 -SkipShellIntegration -ProfileRoot $profileRoot 2>&1 | Out-String
        $LASTEXITCODE | Should -Be 1
        $output | Should -Match 'FAILED: .*libSkiaSharp\.dll is ARM64 \(0xAA64\), expected x64 \(0x8664\) for win-x64\.'
        $output | Should -Not -Match 'Starting|App exited'
        Get-TreeState $profileRoot | Should -BeExactly $profileBefore
    }
    It 'refuses -SkipShellIntegration without a stand-in profile and moves nothing' {
        $output = Invoke-Pwsh -NoProfile -NonInteractive -File $script:SmokeScript -PublishDir $script:SmokeDir -Seconds 1 -SkipShellIntegration 2>&1 | Out-String
        $LASTEXITCODE | Should -Be 1
        $output | Should -Match 'needs a stand-in -ProfileRoot'
        $output | Should -Not -Match 'Starting'
    }
    It 'runs the exe with an empty profile and afterwards deletes what it wrote and moves the data back' -Skip:$IsWindows {
        # A stand-in "app" that writes into its data folder and keeps running: the smoke check passes, kills it and
        # restores the profile. (A shell script; Windows has no stand-in exe that writes a file.)
        $profileRoot = New-SmokeStandInProfile
        $profileBefore = Get-TreeState $profileRoot
        $publish = Join-Path $script:TempRoot "smoke-writer-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
        $null = New-Item -ItemType Directory -Path $publish
        $exe = Join-Path $publish 'LayerPeek'
        $data = (Get-SmokeProfile -ProfileRoot $profileRoot -BundleIdentifier $script:StandInBundleId).Folders[0]
        $seen = Join-Path $script:TempRoot "smoke-seen-$([guid]::NewGuid().ToString('N').Substring(0, 8)).txt"
        # Records what it found (an empty profile: no settings.json), then writes like the app and stays alive.
        $arguments = Join-Path $script:TempRoot "smoke-args-$([guid]::NewGuid().ToString('N').Substring(0, 8)).txt"
        $scriptText = "#!/bin/sh`nprintf '%s\n' `"`$@`" > '$arguments'`nls -A '$data' > '$seen' 2>&1`nmkdir -p '$data'`necho exe > '$data/settings.json'`necho exe > '$data/new.txt'`nexec sleep 60`n"
        [System.IO.File]::WriteAllText($exe, $scriptText)
        & chmod +x $exe
        $output = Invoke-Pwsh -NoProfile -NonInteractive -File $script:SmokeScript -PublishDir $publish -Seconds 2 -SkipShellIntegration -ProfileRoot $profileRoot 2>&1 | Out-String
        $LASTEXITCODE | Should -Be 0 -Because $output
        $output | Should -Match 'PASSED'
        # The exe saw no data of the user, and the user's data is back unchanged without what the exe wrote.
        Get-Content -LiteralPath $seen -Raw | Should -Match 'No such file'
        Get-TreeState $profileRoot | Should -BeExactly $profileBefore
        # T-020 (user decision 2026-10-29): every smoke start skips the notification center of macOS, with exactly this switch.
        @(Get-Content -LiteralPath $arguments) | Should -BeExactly @('--layerpeek-smoke-skip-notification-center')
    }
    It 'starts the exe without the developer environment with -CleanEnvironment (T-217)' -Skip:(-not $IsMacOS) {
        # A stand-in "app" that records its environment and keeps running; the folder has a space (quoted for env).
        $profileRoot = New-SmokeStandInProfile
        $profileBefore = Get-TreeState $profileRoot
        $publish = Join-Path $script:TempRoot "smoke clean-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
        $null = New-Item -ItemType Directory -Path $publish
        $seen = Join-Path $script:TempRoot "smoke-env-$([guid]::NewGuid().ToString('N').Substring(0, 8)).txt"
        $exe = Join-Path $publish 'LayerPeek'
        [System.IO.File]::WriteAllText($exe, "#!/bin/sh`n/usr/bin/env > '$seen'`nprintf '%s\n' `"`$@`" >> '$seen'`nexec sleep 60`n")
        & chmod +x $exe
        $saved = @{ DOTNET_ROOT = $env:DOTNET_ROOT; LAYERPEEK_T217_MARKER = $env:LAYERPEEK_T217_MARKER }
        try {
            # What a developer shell has, and the app must not get.
            $env:DOTNET_ROOT = '/opt/homebrew/opt/dotnet/libexec'
            $env:LAYERPEEK_T217_MARKER = 'leaked'
            $output = Invoke-Pwsh -NoProfile -NonInteractive -File $script:SmokeScript -PublishDir $publish -Seconds 2 -CleanEnvironment -SkipShellIntegration -ProfileRoot $profileRoot 2>&1 | Out-String
        }
        finally { foreach ($name in $saved.Keys) { [Environment]::SetEnvironmentVariable($name, $saved[$name]) } }
        $LASTEXITCODE | Should -Be 0 -Because $output
        $output | Should -Match 'PASSED'
        $output | Should -Match 'No native library failed to load'
        $lines = @(Get-Content -LiteralPath $seen)
        $lines | Should -Contain 'PATH=/usr/bin:/bin:/usr/sbin:/sbin'
        $lines | Should -Contain "HOME=$([Environment]::GetFolderPath('UserProfile'))"
        @($lines | Where-Object { $_ -like 'TMPDIR=*' }).Count | Should -Be 1
        $lines | Should -Contain '--layerpeek-smoke-skip-notification-center'
        @($lines | Where-Object { $_ -match '^(DOTNET_|DYLD_|LAYERPEEK_T217_MARKER=|HOMEBREW_)' }) | Should -BeNullOrEmpty
        Get-TreeState $profileRoot | Should -BeExactly $profileBefore
    }
    It 'fails -CleanEnvironment when the app reports a native library that failed to load (T-217)' -Skip:(-not $IsMacOS) {
        $profileRoot = New-SmokeStandInProfile
        $profileBefore = Get-TreeState $profileRoot
        $publish = Join-Path $script:TempRoot "smoke-dll-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
        $null = New-Item -ItemType Directory -Path $publish
        $exe = Join-Path $publish 'LayerPeek'
        # Like the app: the error lands in its log (the log folder of the stand-in profile) while it keeps running.
        $log = (Get-SmokeProfile -ProfileRoot $profileRoot -BundleIdentifier $script:StandInBundleId).Folders[1]
        [System.IO.File]::WriteAllText($exe, "#!/bin/sh`nmkdir -p '$log'`necho 'System.DllNotFoundException: Unable to load shared library libAvaloniaNative' > '$log/LayerPeek.log'`nexec sleep 60`n")
        & chmod +x $exe
        $output = Invoke-Pwsh -NoProfile -NonInteractive -File $script:SmokeScript -PublishDir $publish -Seconds 2 -CleanEnvironment -SkipShellIntegration -ProfileRoot $profileRoot 2>&1 | Out-String
        $LASTEXITCODE | Should -Be 1
        $output | Should -Match 'FAILED: A native library failed to load: System\.DllNotFoundException'
        Get-TreeState $profileRoot | Should -BeExactly $profileBefore
    }
    It 'refuses -CleanEnvironment outside macOS and starts nothing' -Skip:$IsMacOS {
        $profileRoot = New-SmokeStandInProfile
        $output = Invoke-Pwsh -NoProfile -NonInteractive -File $script:SmokeScript -PublishDir $script:SmokeDir -Seconds 1 -CleanEnvironment -SkipShellIntegration -ProfileRoot $profileRoot 2>&1 | Out-String
        $LASTEXITCODE | Should -Be 1
        $output | Should -Match 'CleanEnvironment is for macOS only'
        $output | Should -Not -Match 'Starting'
    }
    It 'passes the switch the app knows for skipping the notification center' {
        # The same text as AppEnvironment.SkipNotificationCenterArgument (T-020), so a rename cannot silently stop working.
        $environment = Get-Content -LiteralPath (Join-Path $script:RepoRoot 'src' 'LayerPeek.App' 'Composition' 'AppEnvironment.cs') -Raw
        $environment -match 'const string SkipNotificationCenterArgument = "(?<switch>[^"]+)";' | Should -BeTrue
        $switch = $Matches['switch']
        $switch | Should -BeExactly '--layerpeek-smoke-skip-notification-center'
        $smoke = Get-Content -LiteralPath $script:SmokeScript -Raw
        $smoke | Should -Match ([regex]::Escape("`$SmokeAppArguments = @('$switch')"))
        $smoke | Should -Match 'Start-Process -FilePath \$exe -ArgumentList \$SmokeAppArguments '
    }
    It '-RestoreOnly finishes the restore of an interrupted run and starts nothing' {
        $profileRoot = New-SmokeStandInProfile
        $profileBefore = Get-TreeState $profileRoot
        $smokeProfile = Get-SmokeProfile -ProfileRoot $profileRoot -BundleIdentifier $script:StandInBundleId
        Backup-SmokeProfile -SmokeProfile $smokeProfile
        # The exe wrote, then the script was killed before its restore.
        New-StandInFile (Join-Path $smokeProfile.Folders[0] 'settings.json') 'exe'
        New-StandInFile (Join-Path $smokeProfile.Folders[1] 'LayerPeek.log') 'exe log'
        $output = Invoke-Pwsh -NoProfile -NonInteractive -File $script:SmokeScript -RestoreOnly -SkipShellIntegration -ProfileRoot $profileRoot 2>&1 | Out-String
        $LASTEXITCODE | Should -Be 0 -Because $output
        $output | Should -Match 'Restored the data, log and cache folders'
        $output | Should -Not -Match 'Publishing|Starting'
        Get-TreeState $profileRoot | Should -BeExactly $profileBefore
        $output = Invoke-Pwsh -NoProfile -NonInteractive -File $script:SmokeScript -RestoreOnly -SkipShellIntegration -ProfileRoot $profileRoot 2>&1 | Out-String
        $LASTEXITCODE | Should -Be 0
        $output | Should -Match 'Nothing to restore'
    }
    It 'documents -SkipShellIntegration as a test-only switch' {
        $help = Get-Help $script:SmokeScript -Parameter SkipShellIntegration
        "$($help.description.Text)" | Should -Match 'tests'
    }
}

Describe 'AOT smoke backup of the data and log folders' {
    It 'names the data and log folders of the app, never the installation folder' {
        $smokeProfile = Get-SmokeProfile
        if ($IsMacOS) {
            # T-019: also what macOS keeps under the bundle identifier, and its defaults domains (never moved as files).
            $library = Join-Path ([Environment]::GetFolderPath('UserProfile')) 'Library'
            $id = Get-MacBundleIdentifier (Join-Path $script:RepoRoot 'build' 'macos' 'Info.plist')
            $smokeProfile.Folders | Should -BeExactly @(
                (Join-Path $library 'Application Support' 'LayerPeek'),
                (Join-Path $library 'Logs' 'LayerPeek'),
                (Join-Path $library 'Saved Application State' "$id.savedState"),
                (Join-Path $library 'Caches' $id),
                (Join-Path $library 'HTTPStorages' $id),
                (Join-Path $library 'Caches' 'LayerPeek'))
            @($smokeProfile.Preferences | ForEach-Object Domain) | Should -BeExactly @($id, 'LayerPeek')
            @($smokeProfile.Preferences | ForEach-Object Path) | Should -BeExactly @((Join-Path $library 'Preferences' "$id.plist"), (Join-Path $library 'Preferences' 'LayerPeek.plist'))
        }
        elseif ($IsLinux) {
            # T-255: the XDG folders of the app (AppDataPaths, T-255): data, state with the logs, settings, cache.
            $userHome = [Environment]::GetFolderPath('UserProfile')
            $xdg = { param($Variable, [string[]] $Default) $v = [Environment]::GetEnvironmentVariable($Variable); if ($v -and [System.IO.Path]::IsPathFullyQualified($v)) { $v } else { Join-Path $userHome @Default } }
            $smokeProfile.Folders | Should -BeExactly @(
                (Join-Path (& $xdg 'XDG_DATA_HOME' '.local', 'share') 'LayerPeek'),
                (Join-Path (& $xdg 'XDG_STATE_HOME' '.local', 'state') 'LayerPeek'),
                (Join-Path (& $xdg 'XDG_CONFIG_HOME' '.config') 'LayerPeek'),
                (Join-Path (& $xdg 'XDG_CACHE_HOME' '.cache') 'LayerPeek'))
            @($smokeProfile.Preferences).Count | Should -Be 0
            # Never the build cache of FFmpeg next to the cache of the app.
            $smokeProfile.Folders | Should -Not -Contain (Join-Path (& $xdg 'XDG_CACHE_HOME' '.cache') 'LayerPeek.Build')
        }
        else {
            $smokeProfile.Folders.Count | Should -Be 3
            @($smokeProfile.Preferences).Count | Should -Be 0
            $smokeProfile.Folders[0] | Should -BeExactly (Join-Path ([Environment]::GetFolderPath('ApplicationData')) 'LayerPeek')
            # Only the logs and the cache (T-196): %LOCALAPPDATA%\LayerPeek may hold the installed app (Velopack).
            $smokeProfile.Folders[1] | Should -BeExactly (Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'LayerPeek' 'logs')
            $smokeProfile.Folders[2] | Should -BeExactly (Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'LayerPeek' 'cache')
        }
        $smokeProfile.Journal | Should -BeExactly "$($smokeProfile.Folders[0]).aot-smoke-journal.json"
    }
    It 'moves existing folders aside, and afterwards deletes what the exe wrote and moves them back unchanged' {
        $root = New-SmokeStandInProfile
        $before = Get-TreeState $root
        $smokeProfile = Get-SmokeProfile -ProfileRoot $root -BundleIdentifier $script:StandInBundleId
        Backup-SmokeProfile -SmokeProfile $smokeProfile
        foreach ($folder in $smokeProfile.Folders) { Test-Path -LiteralPath $folder | Should -BeFalse }
        Test-Path -LiteralPath $smokeProfile.Journal | Should -BeTrue
        # The exe starts with an empty profile and writes its own files.
        New-StandInFile (Join-Path $smokeProfile.Folders[0] 'settings.json') 'exe'
        New-StandInFile (Join-Path $smokeProfile.Folders[1] 'LayerPeek.log') 'exe log'

        Restore-SmokeProfile -SmokeProfile $smokeProfile | Should -BeTrue
        Get-TreeState $root | Should -BeExactly $before
        Restore-SmokeProfile -SmokeProfile $smokeProfile | Should -BeFalse
    }
    It 'deletes folders that did not exist before the run' {
        $root = Join-Path $script:TempRoot "smoke-empty-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
        $null = New-Item -ItemType Directory -Path $root
        $smokeProfile = Get-SmokeProfile -ProfileRoot $root -BundleIdentifier $script:StandInBundleId
        Backup-SmokeProfile -SmokeProfile $smokeProfile
        @(Get-ChildItem -LiteralPath $root -Recurse -Force -Directory | Where-Object Name -Like '*.aot-smoke-backup') | Should -BeNullOrEmpty
        New-StandInFile (Join-Path $smokeProfile.Folders[0] 'settings.json') 'exe'
        New-StandInFile (Join-Path $smokeProfile.Folders[1] 'LayerPeek.log') 'exe log'

        Restore-SmokeProfile -SmokeProfile $smokeProfile | Should -BeTrue
        foreach ($folder in $smokeProfile.Folders) { Test-Path -LiteralPath $folder | Should -BeFalse }
        Test-Path -LiteralPath $smokeProfile.Journal | Should -BeFalse
    }
    It 'moves an existing cache of the app aside and back unchanged, never the FFmpeg build cache next to it (T-196)' {
        $root = New-SmokeStandInProfile
        $cache = Join-Path $root 'caches' 'LayerPeek'
        New-StandInFile (Join-Path $cache 'last-frames' 'printer-1.jpg') 'user frame'
        $build = Join-Path $root 'caches' 'LayerPeek.Build'
        $before = Get-TreeState $root
        $buildBefore = Get-TreeState $build
        $smokeProfile = Get-SmokeProfile -ProfileRoot $root -BundleIdentifier $script:StandInBundleId
        $smokeProfile.Folders | Should -Contain $cache
        $smokeProfile.Folders | Should -Not -Contain $build
        Backup-SmokeProfile -SmokeProfile $smokeProfile
        Test-Path -LiteralPath $cache | Should -BeFalse
        Test-Path -LiteralPath (Get-SmokeBackupPath $cache) | Should -BeTrue
        Get-TreeState $build | Should -BeExactly $buildBefore
        # The exe writes its own cache.
        New-StandInFile (Join-Path $cache 'last-frames' 'printer-1.jpg') 'exe frame'
        New-StandInFile (Join-Path $cache 'notification-images' 'a.png') 'exe image'

        Restore-SmokeProfile -SmokeProfile $smokeProfile | Should -BeTrue
        Get-TreeState $root | Should -BeExactly $before
    }
    It 'deletes a cache of the app the exe created although there was none, and keeps the FFmpeg build cache (T-196)' {
        $root = New-SmokeStandInProfile
        $cache = Join-Path $root 'caches' 'LayerPeek'
        $before = Get-TreeState $root
        $smokeProfile = Get-SmokeProfile -ProfileRoot $root -BundleIdentifier $script:StandInBundleId
        Backup-SmokeProfile -SmokeProfile $smokeProfile
        Test-Path -LiteralPath (Get-SmokeBackupPath $cache) | Should -BeFalse
        New-StandInFile (Join-Path $cache 'notification-images' 'a.png') 'exe image'

        Restore-SmokeProfile -SmokeProfile $smokeProfile | Should -BeTrue
        Test-Path -LiteralPath $cache | Should -BeFalse
        Get-TreeState $root | Should -BeExactly $before
    }
    It 'finishes a restore that was interrupted half way without losing the data' {
        $root = New-SmokeStandInProfile
        $before = Get-TreeState $root
        $smokeProfile = Get-SmokeProfile -ProfileRoot $root -BundleIdentifier $script:StandInBundleId
        Backup-SmokeProfile -SmokeProfile $smokeProfile
        New-StandInFile (Join-Path $smokeProfile.Folders[1] 'LayerPeek.log') 'exe log'
        # The data folder is already back, the logs and the journal are not.
        [System.IO.Directory]::Move((Get-SmokeBackupPath $smokeProfile.Folders[0]), $smokeProfile.Folders[0])

        Restore-SmokeProfile -SmokeProfile $smokeProfile | Should -BeTrue
        Get-TreeState $root | Should -BeExactly $before
    }
    It 'finishes after a crash in the middle of the backup' {
        $root = New-SmokeStandInProfile
        $before = Get-TreeState $root
        $smokeProfile = Get-SmokeProfile -ProfileRoot $root -BundleIdentifier $script:StandInBundleId
        Backup-SmokeProfile -SmokeProfile $smokeProfile
        # As if the script died after the journal and the first move: the log folder was never moved.
        [System.IO.Directory]::Move((Get-SmokeBackupPath $smokeProfile.Folders[1]), $smokeProfile.Folders[1])

        Restore-SmokeProfile -SmokeProfile $smokeProfile | Should -BeTrue
        Get-TreeState $root | Should -BeExactly $before
    }
    It 'refuses to start over the leftovers of an interrupted run and moves nothing' {
        $root = New-SmokeStandInProfile
        $smokeProfile = Get-SmokeProfile -ProfileRoot $root -BundleIdentifier $script:StandInBundleId
        $null = New-Item -ItemType Directory -Path (Get-SmokeBackupPath $smokeProfile.Folders[1])
        $before = Get-TreeState $root
        Assert-ThrowsMatching { Backup-SmokeProfile -SmokeProfile $smokeProfile } 'backup folder exists without a journal'
        Get-TreeState $root | Should -BeExactly $before
        Remove-Item -LiteralPath (Get-SmokeBackupPath $smokeProfile.Folders[1])

        Backup-SmokeProfile -SmokeProfile $smokeProfile
        Assert-ThrowsMatching { Backup-SmokeProfile -SmokeProfile $smokeProfile } 'journal already exists'
        Restore-SmokeProfile -SmokeProfile $smokeProfile | Should -BeTrue
    }
    It 'exports and deletes an existing defaults domain, and afterwards deletes what the exe wrote and imports it back' {
        $root = New-SmokeStandInProfile
        $before = Get-TreeState $root
        $smokeProfile = Get-SmokeProfile -ProfileRoot $root -BundleIdentifier $script:StandInBundleId
        $prefs = @($smokeProfile.Preferences | ForEach-Object Path)
        Backup-SmokeProfile -SmokeProfile $smokeProfile
        # The existing domain is emptied (cfprefsd keeps an empty file), the missing one stays missing.
        Get-Content -LiteralPath $prefs[0] -Raw | Should -BeExactly 'empty plist'
        Test-Path -LiteralPath $prefs[1] | Should -BeFalse
        Test-Path -LiteralPath (Get-SmokeBackupPath $prefs[0]) | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $root 'prefs' 'com.example.other.plist') | Should -BeTrue
        # The exe writes both domains (in a bundle and outside one) and a saved state and caches.
        New-StandInFile $prefs[0] 'exe prefs'
        New-StandInFile $prefs[1] 'exe prefs outside a bundle'
        New-StandInFile (Join-Path $smokeProfile.Folders[2] 'data.data') 'exe state'
        New-StandInFile (Join-Path $smokeProfile.Folders[3] 'Cache.db') 'exe cache'

        Restore-SmokeProfile -SmokeProfile $smokeProfile | Should -BeTrue
        Get-TreeState $root | Should -BeExactly $before
    }
    It 'deletes a defaults domain the exe wrote although the user had none, through defaults (cfprefsd), not as a file' {
        $root = Join-Path $script:TempRoot "smoke-prefs-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
        $null = New-Item -ItemType Directory -Path $root
        $calls = [System.Collections.Generic.List[string]]::new()
        $smokeProfile = Get-SmokeProfile -ProfileRoot $root -BundleIdentifier $script:StandInBundleId
        $folder = Join-Path $root 'prefs'
        $smokeProfile.Defaults = { param($Verb, $Domain, $File) $calls.Add("$Verb $Domain"); Invoke-StandInDefaults -Folder $folder -Verb $Verb -Domain $Domain -File $File }.GetNewClosure()
        Backup-SmokeProfile -SmokeProfile $smokeProfile
        $calls | Should -BeNullOrEmpty
        New-StandInFile (Join-Path $folder "$script:StandInBundleId.plist") 'exe prefs'

        Restore-SmokeProfile -SmokeProfile $smokeProfile | Should -BeTrue
        @($calls) | Should -BeExactly @("delete $script:StandInBundleId", 'delete LayerPeek')
        @(Get-ChildItem -LiteralPath $folder -Force) | Should -BeNullOrEmpty
    }
    It 'does not start when a defaults domain cannot be exported, and the restore gives everything back' {
        $root = New-SmokeStandInProfile
        $before = Get-TreeState $root
        $smokeProfile = Get-SmokeProfile -ProfileRoot $root -BundleIdentifier $script:StandInBundleId
        $smokeProfile.Defaults = { param($Verb, $Domain, $File) if ($Verb -eq 'export') { 1 } else { 0 } }
        Assert-ThrowsMatching { Backup-SmokeProfile -SmokeProfile $smokeProfile } 'defaults export .* failed'
        # The domain was never deleted; the folders that were already moved come back.
        $smokeProfile.Defaults = (Get-SmokeProfile -ProfileRoot $root -BundleIdentifier $script:StandInBundleId).Defaults
        Restore-SmokeProfile -SmokeProfile $smokeProfile | Should -BeTrue
        Get-TreeState $root | Should -BeExactly $before
    }
    It 'finishes a restore that was interrupted after the import of a domain' {
        $root = New-SmokeStandInProfile
        $before = Get-TreeState $root
        $smokeProfile = Get-SmokeProfile -ProfileRoot $root -BundleIdentifier $script:StandInBundleId
        Backup-SmokeProfile -SmokeProfile $smokeProfile
        $plist = $smokeProfile.Preferences[0].Path
        # Imported, but the backup and the journal are still there.
        Copy-Item -LiteralPath (Get-SmokeBackupPath $plist) -Destination $plist

        Restore-SmokeProfile -SmokeProfile $smokeProfile | Should -BeTrue
        Get-TreeState $root | Should -BeExactly $before
    }
    It 'keeps only the key names of what the exe wrote into its preferences' {
        $read = @('{', '    NSInitialToolTipDelay = 500;', '    "Window Frame Main" = "0 0 100 100";', '    nested =     {', '        inner = 1;', '    };', '}')
        Get-SmokePreferenceKeys $read | Should -BeExactly @('NSInitialToolTipDelay', 'Window Frame Main', 'nested')
        @(Get-SmokePreferenceKeys @('{', '}')) | Should -BeNullOrEmpty
    }
    It 'reads a journal of format 1 (folders only)' {
        $root = New-SmokeStandInProfile
        $smokeProfile = Get-SmokeProfile -ProfileRoot $root -BundleIdentifier $script:StandInBundleId
        $folder = $smokeProfile.Folders[0]
        $journal = [ordered]@{ Version = 1; Entries = @([ordered]@{ Path = $folder; Backup = (Get-SmokeBackupPath $folder); Existed = $true }) }
        New-StandInFile $smokeProfile.Journal ($journal | ConvertTo-Json -Depth 4)
        $entries = Read-SmokeJournal -SmokeProfile $smokeProfile
        $entries.Count | Should -Be 1
        $entries[0].Kind | Should -BeExactly 'Folder'
        Restore-SmokeProfile -SmokeProfile $smokeProfile | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $folder 'settings.json') | Should -BeTrue
    }
    It 'never imports into a domain that is not one of the app' {
        $root = New-SmokeStandInProfile
        $smokeProfile = Get-SmokeProfile -ProfileRoot $root -BundleIdentifier $script:StandInBundleId
        $other = Join-Path $root 'prefs' 'com.example.other.plist'
        $journal = [ordered]@{ Version = 2; Entries = @([ordered]@{ Kind = 'Preferences'; Domain = 'com.example.other'; Path = $other; Backup = (Get-SmokeBackupPath $other); Existed = $false }) }
        New-StandInFile $smokeProfile.Journal ($journal | ConvertTo-Json -Depth 4)
        $before = Get-TreeState $root
        Assert-ThrowsMatching { Restore-SmokeProfile -SmokeProfile $smokeProfile } 'not a folder of the app'
        Get-TreeState $root | Should -BeExactly $before
    }
    It 'never deletes a folder that a journal lists but is not a folder of the app' {
        $root = New-SmokeStandInProfile
        $smokeProfile = Get-SmokeProfile -ProfileRoot $root -BundleIdentifier $script:StandInBundleId
        $other = Join-Path $root 'other'
        New-StandInFile (Join-Path $other 'keep.txt') 'keep'
        $journal = [ordered]@{ Version = 1; Entries = @([ordered]@{ Path = $other; Backup = "$other.aot-smoke-backup"; Existed = $false }) }
        New-StandInFile $smokeProfile.Journal ($journal | ConvertTo-Json -Depth 4)
        $before = Get-TreeState $root
        Assert-ThrowsMatching { Restore-SmokeProfile -SmokeProfile $smokeProfile } 'not a folder of the app'
        Get-TreeState $root | Should -BeExactly $before
    }
}

Describe 'AOT smoke restore of the toast activator registration (T-133)' {
    BeforeAll {
        # A key of the tests' own below HKCU (never the activator of the app); removed again after every test.
        $script:TestRegistryRoot = 'Software\LayerPeek.Scripts.Tests'
        function New-TestRegistryKey {
            $subKey = "$script:TestRegistryRoot\$([guid]::NewGuid().ToString('N').Substring(0, 12))"
            $key = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey($subKey, $true)
            $key.SetValue($null, 'LayerPeek', [Microsoft.Win32.RegistryValueKind]::String)
            $key.SetValue('Number', 7, [Microsoft.Win32.RegistryValueKind]::DWord)
            $server = $key.CreateSubKey('LocalServer32', $true)
            $server.SetValue($null, '"%LOCALAPPDATA%\LayerPeek\current\LayerPeek.exe" -ToastActivated', [Microsoft.Win32.RegistryValueKind]::ExpandString)
            $server.Dispose()
            $key.Dispose()
            $subKey
        }
        function Remove-TestRegistryKey([string] $SubKey) {
            [Microsoft.Win32.Registry]::CurrentUser.DeleteSubKeyTree($SubKey, $false)
            $root = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($script:TestRegistryRoot)
            if ($root) {
                $empty = $root.SubKeyCount -eq 0 -and $root.ValueCount -eq 0
                $root.Dispose()
                if ($empty) { [Microsoft.Win32.Registry]::CurrentUser.DeleteSubKeyTree($script:TestRegistryRoot, $false) }
            }
        }
    }
    It 'reads the CLSID of the production activator from the app' {
        $subKey = Get-ProductionToastActivatorSubKey -AppEnvironmentPath (Join-Path $script:RepoRoot 'src' 'LayerPeek.App' 'Composition' 'AppEnvironment.cs')
        $subKey | Should -Match '^Software\\Classes\\CLSID\\\{[0-9A-F]{8}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{12}\}$'
        # The E2E tests compare the same registration (AppSwitches.ProductionToastActivatorClsid).
        $switches = Get-Content -LiteralPath (Join-Path $script:RepoRoot 'tests' 'LayerPeek.App.E2E.Tests' 'Infrastructure' 'AppSwitches.cs') -Raw
        $switches -match 'ProductionToastActivatorClsid = "(?<clsid>[^"]+)"' | Should -BeTrue
        $subKey | Should -BeExactly "Software\Classes\CLSID\{$($Matches['clsid'].ToUpperInvariant())}"
    }
    It 'puts back a registration the exe overwrote, exactly' -Skip:(-not $IsWindows) {
        $subKey = New-TestRegistryKey
        try {
            $before = Get-RegistryTreeState -SubKey $subKey
            $expected = Format-RegistryTreeState $before
            $expected | Should -Match 'LocalServer32'
            $expected | Should -Match ([regex]::Escape('%LOCALAPPDATA%'))
            # What the smoke exe does: its own path in LocalServer32; plus a value and a subkey that were not there.
            $server = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey("$subKey\LocalServer32", $true)
            $server.SetValue($null, '"C:\temp\layerpeek-aot-smoke-x\LayerPeek.exe" -ToastActivated', [Microsoft.Win32.RegistryValueKind]::String)
            $server.SetValue('Extra', 'x')
            $server.Dispose()
            $null = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey("$subKey\New", $true)
            Format-RegistryTreeState (Get-RegistryTreeState -SubKey $subKey) | Should -Not -BeExactly $expected

            Restore-RegistryTreeState -SubKey $subKey -State $before

            Format-RegistryTreeState (Get-RegistryTreeState -SubKey $subKey) | Should -BeExactly $expected
            $server = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey("$subKey\LocalServer32")
            try { $server.GetValueKind('') | Should -Be ([Microsoft.Win32.RegistryValueKind]::ExpandString) } finally { $server.Dispose() }
        }
        finally {
            Remove-TestRegistryKey $subKey
        }
    }
    It 'removes a registration the exe created when there was none' -Skip:(-not $IsWindows) {
        $subKey = "$script:TestRegistryRoot\$([guid]::NewGuid().ToString('N').Substring(0, 12))"
        try {
            $before = Get-RegistryTreeState -SubKey $subKey
            $before | Should -BeNullOrEmpty
            Format-RegistryTreeState $before | Should -BeExactly '(missing)'
            $null = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey("$subKey\LocalServer32", $true)

            Restore-RegistryTreeState -SubKey $subKey -State $before

            Get-RegistryTreeState -SubKey $subKey | Should -BeNullOrEmpty
        }
        finally {
            Remove-TestRegistryKey $subKey
        }
    }
    It 'backs the registration up before the exe starts and restores it afterwards' {
        $smoke = Get-Content -LiteralPath (Join-Path $script:RepoRoot 'scripts' 'aot-smoke.ps1') -Raw
        $backup = $smoke.IndexOf('$activatorBackup = if ($activatorSubKey) { Get-RegistryTreeState -SubKey $activatorSubKey }')
        $start = $smoke.IndexOf('Start-Process -FilePath $exe')
        $restore = $smoke.IndexOf('Restore-RegistryTreeState -SubKey $activatorSubKey -State $activatorBackup')
        $finally = $smoke.IndexOf("`nfinally {")
        $backup | Should -BeGreaterThan 0
        $backup | Should -BeLessThan $start
        $restore | Should -BeGreaterThan $finally
        # Never with -SkipShellIntegration (the tests of the script do not touch the real registration).
        $smoke | Should -Match ([regex]::Escape('$activatorSubKey = if ($IsWindows -and -not $SkipShellIntegration)'))
    }
}

Describe 'FFmpeg source of a release (T-199)' {
    BeforeAll {
        $script:Targets = [System.IO.File]::ReadAllText((Join-Path $script:RepoRoot 'build' 'FFmpeg.targets'))
        $script:FFmpegRoot = Join-Path $script:TempRoot 'ffsrc'
        $null = New-Item -ItemType Directory -Path $script:FFmpegRoot

        function Set-Pin([string] $Text, [string] $Name, [string] $Value) {
            # The targets text with one property replaced (it must be there exactly once).
            $pattern = "<$Name>[^<]*</$Name>"
            [regex]::Matches($Text, $pattern).Count | Should -Be 1
            [regex]::Replace($Text, $pattern, "<$Name>$Value</$Name>")
        }
        function New-LibraryBytes([string] $Version, [string] $Configuration) {
            # What an avcodec library holds: NUL-terminated strings between binary noise.
            $parts = @("`u{1}`u{2}binary`0") + @(if ($Version) { "FFmpeg version $Version`0" }) + @("Lavc63.1.100`0") + @(if ($Configuration) { "$Configuration`0" }) + @("`u{3}end")
            [System.Text.Encoding]::Latin1.GetBytes(-join $parts)
        }
        function New-FileWith([string] $Path, [string] $Content) {
            $null = New-Item -ItemType Directory -Force -Path (Split-Path -Parent $Path)
            [System.IO.File]::WriteAllText($Path, $Content, [System.Text.UTF8Encoding]::new($false))
            $Path
        }
    }

    It 'names the archive ffmpeg-source-(version)-(os).tar.xz' {
        Get-FFmpegSourceFileName -Version '1.0.0' -Os 'windows' | Should -BeExactly 'ffmpeg-source-1.0.0-windows.tar.xz'
        Get-FFmpegSourceFileName -Version '1.2.3' -Os 'macos' | Should -BeExactly 'ffmpeg-source-1.2.3-macos.tar.xz'
        Get-FFmpegSourceFileName -Version '1.2.3' -Os 'linux' | Should -BeExactly 'ffmpeg-source-1.2.3-linux.tar.xz'
    }
    It 'links the Linux source archive only once Linux is an OS of every release (T-266)' {
        # Not yet: linux-x64 is not uploadable before the first Linux release.
        Get-FFmpegSourceNotice -Repository 'o/r' -Version '1.0.0' | Should -Not -Match 'linux'
        Get-FFmpegSourceNotice -Repository 'o/r' -Version '1.0.0' -Os windows, macos, linux | Should -Match ([regex]::Escape('macOS [`ffmpeg-source-1.0.0-macos.tar.xz`](https://github.com/o/r/releases/download/v1.0.0/ffmpeg-source-1.0.0-macos.tar.xz), Linux [`ffmpeg-source-1.0.0-linux.tar.xz`](https://github.com/o/r/releases/download/v1.0.0/ffmpeg-source-1.0.0-linux.tar.xz).'))
    }
    It 'links both source archives of the release in the FFmpeg sentence of the release notes (legal checklist point 9)' {
        $notice = Get-FFmpegSourceNotice -Repository 'o/r' -Version '1.0.0'
        $notice | Should -BeExactly ('This software uses code of [FFmpeg](https://ffmpeg.org/) licensed under the LGPLv3 or later and its source can be downloaded here: ' +
            'Windows [`ffmpeg-source-1.0.0-windows.tar.xz`](https://github.com/o/r/releases/download/v1.0.0/ffmpeg-source-1.0.0-windows.tar.xz), ' +
            'macOS [`ffmpeg-source-1.0.0-macos.tar.xz`](https://github.com/o/r/releases/download/v1.0.0/ffmpeg-source-1.0.0-macos.tar.xz).')
        # Our builds are --enable-version3: the LGPLv2.1 of the ffmpeg.org template would not be true.
        $notice | Should -Not -Match 'LGPLv2'
    }
    It 'appends the FFmpeg sentence to the CHANGELOG section in the release notes' {
        $notes = Get-ReleaseNotes -ChangelogSection "### Added`n`n- First." -Repository 'o/r' -Version '1.2.3'
        $notes | Should -BeExactly ("### Added`n`n- First.`n`n---`n`n" + (Get-FFmpegSourceNotice -Repository 'o/r' -Version '1.2.3'))
    }
    It 'creates the GitHub release with these notes (release-upload.ps1) but packs the plain section into Velopack (release-build.ps1)' {
        $upload = [System.IO.File]::ReadAllText((Join-Path $script:RepoRoot 'scripts' 'release-upload.ps1'))
        $upload | Should -Match '\$notes = Get-ReleaseNotes -ChangelogSection \$notes -Repository \$preflight\.Repository -Version \$version'
        [System.IO.File]::ReadAllText((Join-Path $script:RepoRoot 'scripts' 'release-build.ps1')) | Should -Not -Match 'Get-ReleaseNotes|Get-FFmpegSourceNotice'
    }

    It 'keeps the inputs next to the FFmpeg build cache' {
        $linuxCache = if ($env:XDG_CACHE_HOME -and [System.IO.Path]::IsPathFullyQualified($env:XDG_CACHE_HOME)) { $env:XDG_CACHE_HOME } else { Join-Path $HOME '.cache' }
        $expected = if ($IsWindows) { Join-Path $env:LOCALAPPDATA 'LayerPeek.Build' 'ffmpeg-source' }
        elseif ($IsMacOS) { Join-Path $HOME 'Library' 'Caches' 'LayerPeek.Build' 'ffmpeg-source' }
        else { Join-Path $linuxCache 'LayerPeek.Build' 'ffmpeg-source' }
        Get-FFmpegSourceCacheDirectory | Should -BeExactly $expected
    }

    It 'reads the pinned <Os> source of build/FFmpeg.targets: the official tarball and the build script of the OS' -ForEach @(
        @{ Os = 'macos'; Rids = @('osx-arm64'); Script = 'build/macos/build-ffmpeg.sh' },
        @{ Os = 'windows'; Rids = @('win-x64', 'win-arm64'); Script = 'build/windows/build-ffmpeg.sh' },
        @{ Os = 'linux'; Rids = @('linux-x64'); Script = 'build/linux/build-ffmpeg.sh' }
    ) {
        # T-202: both OS build the same tarball; only the build script differs. T-225: one Windows script for both RIDs.
        $pins = Get-FFmpegSourcePins -TargetsText $script:Targets -Os $Os
        $folder = [regex]::Match($script:Targets, '<LayerPeekFFmpegSourceFolder>([^<]+)<').Groups[1].Value
        $pins.Os | Should -BeExactly $Os
        $pins.Rids | Should -BeExactly $Rids
        $pins.Version | Should -BeExactly ($folder -replace '^ffmpeg-')
        $pins.Inputs.Count | Should -Be 1
        $pins.Inputs[0].Kind | Should -BeExactly 'download'
        $pins.Inputs[0].Name | Should -BeExactly "$folder.tar.xz"
        $pins.Inputs[0].Url | Should -BeExactly ([regex]::Match($script:Targets, '<LayerPeekFFmpegSourceUrl>([^<]+)<').Groups[1].Value)
        $pins.Inputs[0].Sha256 | Should -BeExactly ([regex]::Match($script:Targets, '<LayerPeekFFmpegSourceSha256>([^<]+)<').Groups[1].Value)
        $pins.BuildScript | Should -BeExactly $Script
        Test-Path -LiteralPath (Join-Path $script:RepoRoot $pins.BuildScript) -PathType Leaf | Should -BeTrue
    }

    It 'reads the llvm-mingw of the win-arm64 build for the Windows source only (T-225)' {
        $windows = Get-FFmpegSourcePins -TargetsText $script:Targets -Os 'windows'
        $windows.LlvmMingw.Url | Should -BeExactly ([regex]::Match($script:Targets, '<LayerPeekLlvmMingwUrl>([^<]+)<').Groups[1].Value)
        $windows.LlvmMingw.Sha256 | Should -BeExactly ([regex]::Match($script:Targets, '<LayerPeekLlvmMingwSha256>([^<]+)<').Groups[1].Value)
        $windows.LlvmMingw.Folder | Should -BeExactly ([regex]::Match($script:Targets, '<LayerPeekLlvmMingwFolder>([^<]+)<').Groups[1].Value)
        (Get-FFmpegSourcePins -TargetsText $script:Targets -Os 'macos').LlvmMingw | Should -BeNullOrEmpty
        $missing = $script:Targets -replace '<LayerPeekLlvmMingwSha256>[^<]*</LayerPeekLlvmMingwSha256>', ''
        { Get-FFmpegSourcePins -TargetsText $missing -Os 'windows' } | Should -Throw -ExpectedMessage '*must contain <LayerPeekLlvmMingwSha256> exactly once (found 0)*'
        (Get-FFmpegSourcePins -TargetsText $missing -Os 'macos').Os | Should -BeExactly 'macos'
        $other = Set-Pin $script:Targets 'LayerPeekLlvmMingwFolder' 'llvm-mingw-20990101-ucrt-x86_64'
        { Get-FFmpegSourcePins -TargetsText $other -Os 'windows' } | Should -Throw -ExpectedMessage '*LayerPeekLlvmMingwUrl * is not the zip of LayerPeekLlvmMingwFolder*'
    }

    It 'refuses a missing pin, a malformed hash and a URL that is not the tarball of the pinned folder' {
        $missing = $script:Targets -replace '<LayerPeekFFmpegSourceSha256>[^<]*</LayerPeekFFmpegSourceSha256>', ''
        { Get-FFmpegSourcePins -TargetsText $missing -Os 'windows' } | Should -Throw -ExpectedMessage '*must contain <LayerPeekFFmpegSourceSha256> exactly once (found 0)*'
        $short = Set-Pin $script:Targets 'LayerPeekFFmpegSourceSha256' 'abc'
        { Get-FFmpegSourcePins -TargetsText $short -Os 'macos' } | Should -Throw -ExpectedMessage "*<LayerPeekFFmpegSourceSha256> in build/FFmpeg.targets is 'abc'*"
        $other = Set-Pin $script:Targets 'LayerPeekFFmpegSourceUrl' 'https://ffmpeg.org/releases/ffmpeg-9.0.1.tar.xz'
        { Get-FFmpegSourcePins -TargetsText $other -Os 'macos' } | Should -Throw -ExpectedMessage '*is not the tarball of LayerPeekFFmpegSourceFolder*'
    }

    It 'has no BtbN or git source pins any more (T-202)' {
        $script:Targets | Should -Not -Match '<LayerPeekFFmpeg(Url|Sha256|ArchiveFolder|WindowsSource\w*|WindowsScripts\w*|MacSource\w*)>'
        Get-Command New-GitSourceArchive -Module ReleaseTools -ErrorAction SilentlyContinue | Should -BeNullOrEmpty
        { Save-FFmpegSourceInput -SourceInput ([pscustomobject]@{ Kind = 'git'; Name = 'x.tar'; Sha256 = ('0' * 64) }) -CacheDirectory $script:FFmpegRoot } |
            Should -Throw -ExpectedMessage "*Unsupported FFmpeg source input kind 'git'*"
    }

    It 'reads version and configure line of a library, without the prefix of the build machine' {
        $facts = Get-FFmpegLibraryFacts -Bytes (New-LibraryBytes '9.0.2' "--prefix=/Users/someone/Library/Caches/x/prefix --enable-shared --enable-protocol='tcp,file'")
        $facts.Version | Should -BeExactly '9.0.2'
        $facts.Configuration | Should -BeExactly "--prefix=<prefix> --enable-shared --enable-protocol='tcp,file'"
        $quoted = Get-FFmpegLibraryFacts -Bytes (New-LibraryBytes 'n9.0.2-39-g7adfbe40dc-20261031' "--prefix='/a b/prefix' --arch=x86_64")
        $quoted.Version | Should -BeExactly 'n9.0.2-39-g7adfbe40dc-20261031'
        $quoted.Configuration | Should -BeExactly '--prefix=<prefix> --arch=x86_64'
        $none = Get-FFmpegLibraryFacts -Bytes (New-LibraryBytes $null $null)
        $none.Version | Should -BeNullOrEmpty
        $none.Configuration | Should -BeNullOrEmpty
    }

    It 'accepts only libraries built from the pinned source' {
        $mac = Get-FFmpegSourcePins -TargetsText $script:Targets -Os 'macos'
        $windows = Get-FFmpegSourcePins -TargetsText $script:Targets -Os 'windows'
        @(Get-FFmpegLibraryVersionProblems -Pins $mac -LibraryVersion $mac.Version -LibraryName 'libavcodec.63.dylib').Count | Should -Be 0
        @(Get-FFmpegLibraryVersionProblems -Pins $windows -LibraryVersion $windows.Version -LibraryName 'avcodec-63.dll').Count | Should -Be 0
        Get-FFmpegLibraryVersionProblems -Pins $mac -LibraryVersion "$($mac.Version)-1" -LibraryName 'libavcodec.63.dylib' | Should -Match 'the published libraries and the attached source would differ'
        # T-202: a library of the former BtbN build (git describe and build date) is not one of ours.
        Get-FFmpegLibraryVersionProblems -Pins $windows -LibraryVersion 'n9.0.2-39-g7adfbe40dc-20261031' -LibraryName 'avcodec-63.dll' | Should -Match 'avcodec-63\.dll is FFmpeg n9\.0\.2-39-g7adfbe40dc-20261031, but the pinned source'
        Get-FFmpegLibraryVersionProblems -Pins $mac -LibraryVersion $null -LibraryName 'libavcodec.63.dylib' | Should -Match 'names no FFmpeg version'
    }

    Context 'download inputs (cache, no network)' {
        BeforeAll {
            $script:TarballContent = 'official FFmpeg tarball'
            $tarball = New-FileWith (Join-Path $script:FFmpegRoot 'fixture' 'ffmpeg-9.9.9.tar.xz') $script:TarballContent
            $script:TarballSha256 = Get-FileSha256 $tarball
            $script:TamperedSha256 = Get-FileSha256 (New-FileWith (Join-Path $script:FFmpegRoot 'fixture' 'tampered.txt') 'tampered tarball')
        }
        BeforeEach {
            $script:Tarball = [pscustomobject]@{ Kind = 'download'; Name = 'ffmpeg-9.9.9.tar.xz'; Url = 'https://ffmpeg.org/releases/ffmpeg-9.9.9.tar.xz'; Sha256 = $script:TarballSha256 }
            $script:Cache = Join-Path $script:FFmpegRoot "cache-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
            $null = New-Item -ItemType Directory -Path $script:Cache
            $script:DownloadContent = $script:TarballContent
            # The only network access of the step: replaced, so nothing is downloaded.
            Mock Invoke-FFmpegSourceDownload -ModuleName ReleaseTools { [System.IO.File]::WriteAllText($OutFile, $script:DownloadContent) }
        }

        It 'downloads once and then uses the verified file of the cache' {
            $path = Save-FFmpegSourceInput -SourceInput $script:Tarball -CacheDirectory $script:Cache
            $path | Should -BeExactly (Join-Path $script:Cache 'ffmpeg-9.9.9.tar.xz')
            Get-FileSha256 $path | Should -BeExactly $script:TarballSha256
            Should -Invoke Invoke-FFmpegSourceDownload -ModuleName ReleaseTools -Times 1 -Exactly -ParameterFilter { $Uri -ceq 'https://ffmpeg.org/releases/ffmpeg-9.9.9.tar.xz' }

            Save-FFmpegSourceInput -SourceInput $script:Tarball -CacheDirectory $script:Cache | Should -BeExactly $path
            Should -Invoke Invoke-FFmpegSourceDownload -ModuleName ReleaseTools -Times 1 -Exactly
            @(Get-ChildItem -LiteralPath $script:Cache -Force | ForEach-Object Name) | Should -Be @('ffmpeg-9.9.9.tar.xz')
        }

        It 'replaces a cached file with another SHA-256' {
            $null = New-FileWith (Join-Path $script:Cache 'ffmpeg-9.9.9.tar.xz') 'truncated'
            $path = Save-FFmpegSourceInput -SourceInput $script:Tarball -CacheDirectory $script:Cache
            Get-FileSha256 $path | Should -BeExactly $script:TarballSha256
            Should -Invoke Invoke-FFmpegSourceDownload -ModuleName ReleaseTools -Times 1 -Exactly
        }

        It 'discards a download with another SHA-256 and caches nothing' {
            $script:DownloadContent = 'tampered tarball'
            { Save-FFmpegSourceInput -SourceInput $script:Tarball -CacheDirectory $script:Cache } |
                Should -Throw -ExpectedMessage "ffmpeg-9.9.9.tar.xz (https://ffmpeg.org/releases/ffmpeg-9.9.9.tar.xz) has SHA-256 $($script:TamperedSha256), build/FFmpeg.targets pins $($script:TarballSha256). It was discarded."
            @(Get-ChildItem -LiteralPath $script:Cache -Force).Count | Should -Be 0
        }

        It 'fails cleanly when the download fails' {
            Mock Invoke-FFmpegSourceDownload -ModuleName ReleaseTools { throw 'Response status code does not indicate success: 404 (Not Found).' }
            { Save-FFmpegSourceInput -SourceInput $script:Tarball -CacheDirectory $script:Cache } | Should -Throw -ExpectedMessage '*404*'
            @(Get-ChildItem -LiteralPath $script:Cache -Force).Count | Should -Be 0
        }

        It 'reads the pins and fills the cache of every input (Get-FFmpegSourceInputs)' {
            $repo = Join-Path $script:FFmpegRoot "repo-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
            $targets = Set-Pin (Set-Pin (Set-Pin $script:Targets 'LayerPeekFFmpegSourceFolder' 'ffmpeg-9.9.9') 'LayerPeekFFmpegSourceUrl' 'https://ffmpeg.org/releases/ffmpeg-9.9.9.tar.xz') 'LayerPeekFFmpegSourceSha256' $script:TarballSha256
            $null = New-FileWith (Join-Path $repo 'build' 'FFmpeg.targets') $targets
            $source = Get-FFmpegSourceInputs -RepoRoot $repo -Os 'macos' -CacheDirectory (Join-Path $script:Cache 'new')
            $source.Pins.Version | Should -BeExactly '9.9.9'
            $source.Files | Should -Be @(Join-Path $script:Cache 'new' 'ffmpeg-9.9.9.tar.xz')
            Should -Invoke Invoke-FFmpegSourceDownload -ModuleName ReleaseTools -Times 1 -Exactly
            # The same tarball for Windows: taken from the cache, not downloaded again.
            $windows = Get-FFmpegSourceInputs -RepoRoot $repo -Os 'windows' -CacheDirectory (Join-Path $script:Cache 'new')
            $windows.Files | Should -Be @(Join-Path $script:Cache 'new' 'ffmpeg-9.9.9.tar.xz')
            Should -Invoke Invoke-FFmpegSourceDownload -ModuleName ReleaseTools -Times 1 -Exactly
        }
    }

    Context 'the archive' {
        BeforeAll {
            $script:MacPins = Get-FFmpegSourcePins -TargetsText $script:Targets -Os 'macos'
            $script:WindowsPins = Get-FFmpegSourcePins -TargetsText $script:Targets -Os 'windows'
            $tarball = New-FileWith (Join-Path $script:FFmpegRoot 'inputs' $script:MacPins.Inputs[0].Name) 'tarball'
            $script:MacSource = [pscustomobject]@{ Pins = $script:MacPins; Files = @($tarball) }
            $script:WindowsSource = [pscustomobject]@{ Pins = $script:WindowsPins; Files = @($tarball) }
            function New-Publish([string] $Name, [string] $Library, [string] $Version, [string] $Configure = '--enable-version3 --enable-shared') {
                $folder = Join-Path $script:FFmpegRoot $Name
                $null = New-Item -ItemType Directory -Path $folder
                [System.IO.File]::WriteAllBytes((Join-Path $folder $Library), (New-LibraryBytes $Version "--prefix=/build/prefix $Configure"))
                $null = New-FileWith (Join-Path $folder 'LayerPeek') 'app'
                $folder
            }
            function Get-Entries([string] $Archive) { @(& (Get-TarCommand) -tf $Archive | ForEach-Object { "$_".TrimEnd('/') } | Sort-Object -CaseSensitive) }
            function Get-Member([string] $Archive, [string] $Name) { (& (Get-TarCommand) -xOf $Archive $Name) -join "`n" }
        }

        It 'packs the macOS source: the official tarball, build-ffmpeg.sh and README.txt in one top folder' {
            $publish = New-Publish 'publish-mac' 'libavcodec.63.dylib' $script:MacPins.Version
            $archive = Join-Path $script:FFmpegRoot 'dist-mac' 'ffmpeg-source-1.0.0-macos.tar.xz'
            $null = New-Item -ItemType Directory -Path (Split-Path -Parent $archive)
            $work = Join-Path $script:FFmpegRoot 'work-mac'
            New-FFmpegSourceArchive -Source $script:MacSource -PublishDirectories ([ordered]@{ 'osx-arm64' = $publish }) -AppVersion '1.0.0' -Destination $archive -WorkDirectory $work -RepoRoot $script:RepoRoot | Should -BeExactly $archive
            Get-Entries $archive | Should -Be (@('ffmpeg-source-1.0.0-macos', 'ffmpeg-source-1.0.0-macos/README.txt', 'ffmpeg-source-1.0.0-macos/build-ffmpeg.sh', "ffmpeg-source-1.0.0-macos/$($script:MacPins.Inputs[0].Name)") | Sort-Object -CaseSensitive)
            Test-Path -LiteralPath $work | Should -BeFalse
            $buildScript = Get-Member $archive 'ffmpeg-source-1.0.0-macos/build-ffmpeg.sh'
            $buildScript.TrimEnd() | Should -BeExactly ([System.IO.File]::ReadAllText((Join-Path $script:RepoRoot 'build' 'macos' 'build-ffmpeg.sh')).Replace("`r`n", "`n").TrimEnd())
            $readme = Get-Member $archive 'ffmpeg-source-1.0.0-macos/README.txt'
            $readme | Should -Match 'FFmpeg source code of LayerPeek 1\.0\.0 for macOS \(osx-arm64\)'
            $readme | Should -Match 'GNU Lesser General Public\s+License version 3 or later'
            $readme | Should -Match ([regex]::Escape("The official FFmpeg source release, unchanged: $($script:MacPins.Inputs[0].Url)"))
            $readme | Should -Match ([regex]::Escape("SHA-256: $($script:MacPins.Inputs[0].Sha256)"))
            $readme | Should -Match 'build/macos/build-ffmpeg\.sh of LayerPeek, tag v1\.0\.0'
            $readme | Should -Match ([regex]::Escape("FFmpeg version of the shipped libraries: $($script:MacPins.Version)"))
            $readme | Should -Match ([regex]::Escape('Configure line of the shipped osx-arm64 libraries (read from libavcodec.63.dylib; the installation prefix replaced by <prefix>):'))
            $readme | Should -Not -Match 'llvm-mingw|win-'
            $readme | Should -Match ([regex]::Escape('--prefix=<prefix> --enable-version3 --enable-shared'))
            $readme | Should -Not -Match '/build/prefix'
        }

        It 'packs the Windows source: the same official tarball, the Windows build-ffmpeg.sh and README.txt (T-202)' {
            $publish = New-Publish 'publish-win' 'avcodec-63.dll' $script:WindowsPins.Version
            $archive = Join-Path $script:FFmpegRoot 'dist-win' 'ffmpeg-source-1.0.0-windows.tar.xz'
            $null = New-Item -ItemType Directory -Path (Split-Path -Parent $archive)
            New-FFmpegSourceArchive -Source $script:WindowsSource -PublishDirectories ([ordered]@{ 'win-x64' = $publish }) -AppVersion '1.0.0' -Destination $archive -WorkDirectory (Join-Path $script:FFmpegRoot 'work-win') -RepoRoot $script:RepoRoot | Should -BeExactly $archive
            Get-Entries $archive | Should -Be (@('ffmpeg-source-1.0.0-windows', 'ffmpeg-source-1.0.0-windows/README.txt', 'ffmpeg-source-1.0.0-windows/build-ffmpeg.sh', "ffmpeg-source-1.0.0-windows/$($script:WindowsPins.Inputs[0].Name)") | Sort-Object -CaseSensitive)
            $buildScript = Get-Member $archive 'ffmpeg-source-1.0.0-windows/build-ffmpeg.sh'
            $buildScript.TrimEnd() | Should -BeExactly ([System.IO.File]::ReadAllText((Join-Path $script:RepoRoot 'build' 'windows' 'build-ffmpeg.sh')).Replace("`r`n", "`n").TrimEnd())
            $readme = Get-Member $archive 'ffmpeg-source-1.0.0-windows/README.txt'
            $readme | Should -Match 'for Windows \(win-x64\)'
            $readme | Should -Match ([regex]::Escape("The official FFmpeg source release, unchanged: $($script:WindowsPins.Inputs[0].Url)"))
            $readme | Should -Match ([regex]::Escape("SHA-256: $($script:WindowsPins.Inputs[0].Sha256)"))
            $readme | Should -Match 'build/windows/build-ffmpeg\.sh of LayerPeek, tag v1\.0\.0'
            $readme | Should -Match 'MSYS2 and MinGW-w64'
            $readme | Should -Match ([regex]::Escape("bash build-ffmpeg.sh win-x64 $($script:WindowsPins.Inputs[0].Name) ffmpeg-$($script:WindowsPins.Version)"))
            $readme | Should -Match ([regex]::Escape('Configure line of the shipped win-x64 libraries (read from avcodec-63.dll; the installation prefix replaced by <prefix>):'))
            $readme | Should -Not -Match 'BtbN|git archive|swresample'
            # Only the build that is shipped (no win-arm64 in this release).
            $readme | Should -Not -Match 'win-arm64|llvm-mingw'
        }

        It 'packs one Windows source for both architectures: README.txt with both configure lines and the ARM64 toolchain (T-225)' {
            $x64 = New-Publish 'publish-win-both-x64' 'avcodec-63.dll' $script:WindowsPins.Version '--enable-d3d11va --arch=x86_64'
            $arm = New-Publish 'publish-win-both-arm64' 'avcodec-63.dll' $script:WindowsPins.Version '--enable-d3d11va --arch=aarch64 --enable-cross-compile'
            $archive = Join-Path $script:FFmpegRoot 'dist-win-both' 'ffmpeg-source-1.0.0-windows.tar.xz'
            $null = New-Item -ItemType Directory -Path (Split-Path -Parent $archive)
            New-FFmpegSourceArchive -Source $script:WindowsSource -PublishDirectories ([ordered]@{ 'win-x64' = $x64; 'win-arm64' = $arm }) -AppVersion '1.0.0' -Destination $archive -WorkDirectory (Join-Path $script:FFmpegRoot 'work-win-both') -RepoRoot $script:RepoRoot | Should -BeExactly $archive
            # The same four files: one tarball and one script for both builds.
            Get-Entries $archive | Should -Be (@('ffmpeg-source-1.0.0-windows', 'ffmpeg-source-1.0.0-windows/README.txt', 'ffmpeg-source-1.0.0-windows/build-ffmpeg.sh', "ffmpeg-source-1.0.0-windows/$($script:WindowsPins.Inputs[0].Name)") | Sort-Object -CaseSensitive)
            $readme = Get-Member $archive 'ffmpeg-source-1.0.0-windows/README.txt'
            $readme | Should -Match 'for Windows \(win-x64, win-arm64\)'
            $readme | Should -Match ([regex]::Escape("bash build-ffmpeg.sh win-x64 $($script:WindowsPins.Inputs[0].Name) ffmpeg-$($script:WindowsPins.Version) <work folder> <output folder>"))
            $readme | Should -Match ([regex]::Escape("bash build-ffmpeg.sh win-arm64 $($script:WindowsPins.Inputs[0].Name) ffmpeg-$($script:WindowsPins.Version) <work folder> <output folder> <llvm-mingw folder>"))
            $readme | Should -Match ([regex]::Escape("llvm-mingw: $($script:WindowsPins.LlvmMingw.Url)"))
            $readme | Should -Match ([regex]::Escape("SHA-256: $($script:WindowsPins.LlvmMingw.Sha256)"))
            $readme | Should -Match 'cross-compiled on Windows x64'
            $readme | Should -Match "(?s)Configure line of the shipped win-x64 libraries \(read from avcodec-63\.dll; [^\n]*\n    --prefix=<prefix> --enable-d3d11va --arch=x86_64\n"
            $readme | Should -Match "(?s)Configure line of the shipped win-arm64 libraries \(read from avcodec-63\.dll; [^\n]*\n    --prefix=<prefix> --enable-d3d11va --arch=aarch64 --enable-cross-compile\n"
        }

        It 'refuses a runtime identifier of another OS or none, and an ARM64 library of another version, and writes no archive' {
            $archive = Join-Path $script:FFmpegRoot 'dist-bad-rid' 'ffmpeg-source-1.0.0-windows.tar.xz'
            $null = New-Item -ItemType Directory -Force -Path (Split-Path -Parent $archive)
            $good = New-Publish "publish-rid-$([guid]::NewGuid().ToString('N').Substring(0, 8))" 'avcodec-63.dll' $script:WindowsPins.Version
            { New-FFmpegSourceArchive -Source $script:WindowsSource -PublishDirectories ([ordered]@{ 'osx-arm64' = $good }) -AppVersion '1.0.0' -Destination $archive -WorkDirectory (Join-Path $script:FFmpegRoot 'work-bad-rid') -RepoRoot $script:RepoRoot } |
                Should -Throw -ExpectedMessage '*The FFmpeg source of windows covers win-x64, win-arm64, not osx-arm64.*'
            { New-FFmpegSourceArchive -Source $script:WindowsSource -PublishDirectories ([ordered]@{}) -AppVersion '1.0.0' -Destination $archive -WorkDirectory (Join-Path $script:FFmpegRoot 'work-bad-rid') -RepoRoot $script:RepoRoot } |
                Should -Throw -ExpectedMessage '*No publish folder*'
            $old = New-Publish "publish-rid-$([guid]::NewGuid().ToString('N').Substring(0, 8))" 'avcodec-63.dll' '9.0.1'
            { New-FFmpegSourceArchive -Source $script:WindowsSource -PublishDirectories ([ordered]@{ 'win-x64' = $good; 'win-arm64' = $old }) -AppVersion '1.0.0' -Destination $archive -WorkDirectory (Join-Path $script:FFmpegRoot 'work-bad-rid') -RepoRoot $script:RepoRoot } |
                Should -Throw -ExpectedMessage '*win-arm64: avcodec-63.dll is FFmpeg 9.0.1, but the pinned source*'
            Test-Path -LiteralPath $archive | Should -BeFalse
        }

        It 'refuses <Name> and writes no archive' -ForEach @(
            @{ Name = 'a library of another FFmpeg version'; Library = 'avcodec-63.dll'; Version = 'n9.0.2-39-g7adfbe40dc-20261031'; Pattern = 'the published libraries and the attached source would differ' },
            @{ Name = 'a publish folder without avcodec'; Library = 'avutil-61.dll'; Version = '9.0.2'; Pattern = 'Expected exactly one FFmpeg avcodec library' }
        ) {
            $publish = New-Publish "publish-bad-$([guid]::NewGuid().ToString('N').Substring(0, 8))" $Library $Version
            $archive = Join-Path $script:FFmpegRoot 'dist-bad' 'ffmpeg-source-1.0.0-windows.tar.xz'
            $null = New-Item -ItemType Directory -Force -Path (Split-Path -Parent $archive)
            { New-FFmpegSourceArchive -Source $script:WindowsSource -PublishDirectories ([ordered]@{ 'win-x64' = $publish }) -AppVersion '1.0.0' -Destination $archive -WorkDirectory (Join-Path $script:FFmpegRoot 'work-bad') -RepoRoot $script:RepoRoot } | Should -Throw -ExpectedMessage "*$Pattern*"
            Test-Path -LiteralPath $archive | Should -BeFalse
        }
    }

    It 'release-build.ps1 fetches the source before the build and packs it on every OS (step ffmpeg-source)' {
        $script = [System.IO.File]::ReadAllText((Join-Path $script:RepoRoot 'scripts' 'release-build.ps1'))
        $script | Should -Match "Name\s+=\s+'ffmpeg-source'\s+Os\s+=\s+@\('windows', 'macos', 'linux'\)"
        $fetch = $script.IndexOf('Get-FFmpegSourceInputs -RepoRoot $repoRoot -Os $hostOs')
        $fetch | Should -BeGreaterThan 0
        $fetch | Should -BeLessThan $script.IndexOf("Invoke-Native 'dotnet build (Release)'")
        # T-225: one archive per OS for all its RIDs (win-x64 and win-arm64), packed with the last RID of the OS.
        $script | Should -Match ([regex]::Escape('if ($Context.Runtime -cne $Context.Runtimes[-1]) { return }'))
        $script | Should -Match ([regex]::Escape('foreach ($rid in $Context.Runtimes) { $publish[$rid] = Join-Path $Context.PublishRoot $rid }'))
        $script | Should -Match ([regex]::Escape('New-FFmpegSourceArchive -Source $ffmpegSource -PublishDirectories $publish'))
        $script | Should -Match 'Runtimes\s+=\s+\$runtimes'
        $script | Should -Match 'PublishRoot\s+=\s+\$publishRoot'
    }
}

Describe 'Downloaded macOS release bundle (T-217, pure)' {
    BeforeAll {
        $script:LoadRules = Get-MacLoadPathRules -RepoRoot '/r/LayerPeek' -HomePath '/Users/u'
    }
    It 'forbids the places of a build machine and allows only the bundle and the system' {
        @($script:LoadRules.Forbidden.Keys) | Should -BeExactly @('/opt/homebrew/', '/usr/local/', '/opt/', '/r/LayerPeek/artifacts/', '/Users/u/Library/Caches/LayerPeek.Build/')
        @($script:LoadRules.Allowed) | Should -BeExactly @('@rpath/', '@loader_path/', '@executable_path/', '/usr/lib/', '/System/Library/')
        @($script:LoadRules.RpathPrefixes) | Should -BeExactly @('@executable_path', '@loader_path')
        # A trailing slash of the given folders makes no difference.
        @((Get-MacLoadPathRules -RepoRoot '/r/LayerPeek/' -HomePath '/Users/u/').Forbidden.Keys) | Should -BeExactly @($script:LoadRules.Forbidden.Keys)
    }
    It 'names where a forbidden reference points and accepts the bundle and the system' {
        foreach ($reference in '@rpath/libSkiaSharp.dylib', '@loader_path/libavcodec.63.dylib', '@executable_path/../Frameworks/x.dylib', '/usr/lib/libSystem.B.dylib', '/System/Library/Frameworks/VideoToolbox.framework/Versions/A/VideoToolbox') {
            Get-MacLoadPathProblem -Reference $reference -Rules $script:LoadRules | Should -BeNullOrEmpty -Because $reference
        }
        Get-MacLoadPathProblem -Reference '/opt/homebrew/opt/x264/lib/libx264.164.dylib' -Rules $script:LoadRules | Should -Match '\(Homebrew\)$'
        Get-MacLoadPathProblem -Reference '/usr/local/lib/libavcodec.62.dylib' -Rules $script:LoadRules | Should -Match '/usr/local'
        Get-MacLoadPathProblem -Reference '/opt/x/lib.dylib' -Rules $script:LoadRules | Should -Match '\(/opt\)$'
        Get-MacLoadPathProblem -Reference '/r/LayerPeek/artifacts/release/0.5.0/publish/osx-arm64/libavutil.61.dylib' -Rules $script:LoadRules | Should -Match 'build output artifacts/'
        Get-MacLoadPathProblem -Reference '/Users/u/Library/Caches/LayerPeek.Build/ffmpeg/k/lib/libavutil.61.dylib' -Rules $script:LoadRules | Should -Match 'LayerPeek\.Build'
        Get-MacLoadPathProblem -Reference '/Users/u/lib/libz.dylib' -Rules $script:LoadRules | Should -Match 'outside the bundle and the system'
        # A prefix match on whole folders only: /usr/libexec is not /usr/lib/.
        Get-MacLoadPathProblem -Reference '/usr/libexec/x.dylib' -Rules $script:LoadRules | Should -Match 'outside the bundle and the system'
        Get-MacLoadPathProblem -Reference '/r/LayerPeek/artifacts-old/x.dylib' -Rules $script:LoadRules | Should -Match 'outside the bundle and the system'
    }
    It 'checks the otool -L references except the install name, and the LC_RPATH entries of otool -l' {
        $list = @('/x/libAvaloniaNative.dylib:',
            "`t/usr/local/lib/libAvalonia.Native.OSX.dylib (compatibility version 0.0.0, current version 0.0.0)",
            "`t/usr/lib/libc++.1.dylib (compatibility version 1.0.0, current version 1700.255.5)",
            "`t/opt/homebrew/lib/libpng16.16.dylib (compatibility version 1.0.0, current version 1.0.0)")
        $commands = @('Load command 12', '          cmd LC_RPATH', '      cmdsize 32', '         path @executable_path/../Frameworks (offset 12)',
            'Load command 13', '          cmd LC_RPATH', '      cmdsize 48', '         path /Users/u/Library/Caches/LayerPeek.Build/lib (offset 12)',
            'Load command 14', '          cmd LC_LOAD_DYLIB', '      cmdsize 56', '         name /usr/lib/libSystem.B.dylib (offset 24)',
            'Load command 15', '          cmd LC_RPATH', '      cmdsize 32', '         path @loader_path (offset 12)')
        @(Get-MacLoadCommandRpaths $commands) | Should -BeExactly @('@executable_path/../Frameworks', '/Users/u/Library/Caches/LayerPeek.Build/lib', '@loader_path')
        @(Get-MacMachOLoadPathProblems -File 'Contents/MacOS/libAvaloniaNative.dylib' -OtoolList $list -OtoolLoadCommands $commands -InstallName '/usr/local/lib/libAvalonia.Native.OSX.dylib' -Rules $script:LoadRules) | Should -BeExactly @(
            'Contents/MacOS/libAvaloniaNative.dylib loads /opt/homebrew/lib/libpng16.16.dylib (Homebrew).',
            'Contents/MacOS/libAvaloniaNative.dylib has the LC_RPATH /Users/u/Library/Caches/LayerPeek.Build/lib (only @executable_path and @loader_path are allowed).')
        # A universal file: one header line per architecture, never taken for a reference.
        $fat = @('/x/libSkiaSharp.dylib (architecture x86_64):',
            "`t@rpath/libSkiaSharp.dylib (compatibility version 0.0.0, current version 0.0.0)",
            "`t/usr/lib/libc++.1.dylib (compatibility version 1.0.0, current version 1700.255.5)",
            '/x/libSkiaSharp.dylib (architecture arm64):',
            "`t@rpath/libSkiaSharp.dylib (compatibility version 0.0.0, current version 0.0.0)",
            "`t/usr/local/lib/libz.1.dylib (compatibility version 1.0.0, current version 1.3.1)")
        @(Get-MacMachOLoadPathProblems -File 'f' -OtoolList $fat -InstallName '@rpath/libSkiaSharp.dylib' -Rules $script:LoadRules) | Should -BeExactly @(
            'f loads /usr/local/lib/libz.1.dylib (/usr/local (Homebrew on Intel, hand-built libraries)).')
        # Without the install name exemption the identifier itself would count.
        @(Get-MacMachOLoadPathProblems -File 'f' -OtoolList $list[0..1] -Rules $script:LoadRules) | Should -Match '/usr/local'
        # @executable_path_x is no bundle path.
        @(Get-MacMachOLoadPathProblems -File 'f' -OtoolLoadCommands @('cmd LC_RPATH', 'path @executable_pathx (offset 12)') -Rules $script:LoadRules) | Should -Match 'LC_RPATH @executable_pathx'
        @(Get-MacMachOLoadPathProblems -File 'f' -Rules $script:LoadRules) | Should -BeNullOrEmpty
    }
    It 'checks the version, the identifier and LSUIElement of the Info.plist' {
        $template = Get-Content -LiteralPath (Join-Path $script:RepoRoot 'build' 'macos' 'Info.plist') -Raw
        $identifier = Get-MacBundleIdentifier (Join-Path $script:RepoRoot 'build' 'macos' 'Info.plist')
        $plist = ConvertTo-MacInfoPlist -TemplateText $template -Version '1.2.3'
        @(Get-MacReleasePlistProblems -PlistText $plist -Version '1.2.3' -BundleIdentifier $identifier) | Should -BeNullOrEmpty
        Assert-Problems @(Get-MacReleasePlistProblems -PlistText $plist -Version '1.2.4' -BundleIdentifier $identifier) @('CFBundleShortVersionString is .1\.2\.3., expected the build version 1\.2\.4', 'CFBundleVersion is .1\.2\.3.')
        Assert-Problems @(Get-MacReleasePlistProblems -PlistText $plist -Version '1.2.3' -BundleIdentifier 'io.example.Other') @('CFBundleIdentifier is')
        $agent = $plist -replace '<key>LSUIElement</key>\s*<true/>', '<key>LSUIElement</key><false/>'
        Assert-Problems @(Get-MacReleasePlistProblems -PlistText $agent -Version '1.2.3' -BundleIdentifier $identifier) @('LSUIElement')
        $none = $plist -replace '<key>LSUIElement</key>\s*<true/>', ''
        Assert-Problems @(Get-MacReleasePlistProblems -PlistText $none -Version '1.2.3' -BundleIdentifier $identifier) @('LSUIElement')
        Assert-Problems @(Get-MacReleasePlistProblems -PlistText 'not xml' -Version '1.2.3' -BundleIdentifier $identifier) @('no property list')
    }
    It 'starts the app through env -i with only HOME, the system PATH and TMPDIR' {
        Get-SmokeCleanEnvironmentArguments -Executable '/t/c/LayerPeek.app/Contents/MacOS/LayerPeek' -Arguments @('--a', '--b') -HomePath '/Users/u' -TempPath '/var/folders/x/T/' | Should -BeExactly @(
            '-i', 'HOME=/Users/u', 'PATH=/usr/bin:/bin:/usr/sbin:/sbin', 'TMPDIR=/var/folders/x/T/', '/t/c/LayerPeek.app/Contents/MacOS/LayerPeek', '--a', '--b')
        Get-SmokeCleanEnvironmentArguments -Executable '/x/LayerPeek' -HomePath '/Users/u' -TempPath '/tmp' | Should -BeExactly @('-i', 'HOME=/Users/u', 'PATH=/usr/bin:/bin:/usr/sbin:/sbin', 'TMPDIR=/tmp', '/x/LayerPeek')
        # Never Homebrew, the .NET SDK or a dyld variable.
        (Get-SmokeCleanEnvironmentArguments -Executable '/x/LayerPeek' -HomePath '/Users/u' -TempPath '/tmp') -join ' ' | Should -Not -Match 'homebrew|/usr/local|DOTNET|DYLD'
        Assert-ThrowsMatching { Get-SmokeCleanEnvironmentArguments -Executable '/x/LayerPeek' -HomePath 'relative' -TempPath '/tmp' } 'no absolute path'
        Assert-ThrowsMatching { Get-SmokeCleanEnvironmentArguments -Executable '/x/LayerPeek' -HomePath '/Users/u' -TempPath '/tmp/a=b' } 'no absolute path'
    }
    It 'finds the native library load errors in the output and the log' {
        $lines = @(
            '2026-11-14 10:00:00 [INF] LayerPeek 0.5.0 started',
            'dyld[4242]: Library not loaded: /opt/homebrew/opt/x264/lib/libx264.164.dylib',
            'System.DllNotFoundException: Unable to load shared library ''libAvaloniaNative'' or one of its dependencies.',
            'LayerPeek.Core.Cameras.CameraFeedException: The video decoder (FFmpeg) is not available.',
            'System.TypeInitializationException: The type initializer for ''SkiaSharp.SKImageInfo'' threw an exception.',
            'System.EntryPointNotFoundException: Unable to find an entry point named ''avformat_version''',
            'System.BadImageFormatException: bad image',
            '2026-11-14 10:00:01 [INF] No printers configured')
        @(Get-SmokeNativeLoadErrors $lines) | Should -BeExactly @($lines[1..6])
        @(Get-SmokeNativeLoadErrors @('[INF] started', '', '[WRN] printer offline')) | Should -BeNullOrEmpty
        @(Get-SmokeNativeLoadErrors @()) | Should -BeNullOrEmpty
    }
    It 'documents -CleanEnvironment and starts through /usr/bin/env only with it' {
        $smoke = Get-Content -LiteralPath (Join-Path $script:RepoRoot 'scripts' 'aot-smoke.ps1') -Raw
        "$((Get-Help (Join-Path $script:RepoRoot 'scripts' 'aot-smoke.ps1') -Parameter CleanEnvironment).description.Text)" | Should -Match 'env -i'
        $smoke | Should -Match ([regex]::Escape("Start-Process -FilePath '/usr/bin/env' -ArgumentList `$quoted "))
        $smoke | Should -Match 'Get-SmokeNativeLoadErrors'
        # LaunchServices records the physical path: a bundle in the temp folder (/var -> /private/var) must still be
        # recognised, so that the registration of the start is removed.
        $smoke | Should -Match ([regex]::Escape("`$bundle = Resolve-PhysicalPath (Split-Path -Parent `$contents)"))
    }
}

Describe 'Script help' {
    # Comment-based help must come before #Requires, otherwise Get-Help silently ignores it.
    It 'Get-Help reads the synopsis of <_>' -ForEach 'aot-smoke.ps1', 'release-build.ps1', 'release-upload.ps1', 'release-publish.ps1', 'release.ps1' {
        $help = Get-Help (Join-Path $script:RepoRoot 'scripts' $_)
        "$($help.Synopsis)" | Should -Not -Match '^\s*\S+\.ps1 \['
        "$($help.Synopsis)".Trim() | Should -Not -BeNullOrEmpty
    }
}
