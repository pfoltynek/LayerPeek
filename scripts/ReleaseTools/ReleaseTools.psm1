#Requires -Version 7.2
<#
.SYNOPSIS
    Shared helpers of the release scripts (T-055): version, tag, changelog, runtime selection, git state checks,
    build marker, archives, checksums, the update feed signature (T-181) and the GitHub upload plan.

.DESCRIPTION
    Pure functions (no git, gh or dotnet calls) take plain values and return values or problem lists, so that the
    Pester tests (scripts/ReleaseTools/ReleaseTools.Tests.ps1) can check them. Functions that query git or gh
    only collect facts; the decisions are made by the pure functions.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# Single configuration point of the released runtimes.
#   Os          host OS that can build it (Native AOT does not compile across operating systems)
#   Default     built when the build script gets no -Runtime
#   Uploadable  its files may be uploaded to GitHub (a RID built for local verification only sets it to $false with a
#               BlockedReason: release-upload.ps1 refuses a build containing it, release-publish.ps1 a release with its files)
# Windows ARM64 (win-arm64, T-224 to T-226, user decision 2026-11-12, reverses T-130): built by default on Windows next to
# win-x64 and uploaded with it from the first release after 1.0.0 (user decision 2026-11-16: shipped fully before the
# check on an ARM64 device, which T-227 does afterwards; 1.0.0 itself was released from its tag without win-arm64).
# While every default RID is uploadable, a build for the upload needs no -Runtime (Get-ReleaseBuildRuntimeArguments
# returns nothing).
# Linux (linux-x64, T-255, T-266): built on Linux in the build container (Ubuntu 24.04, glibc 2.39, build/linux/container.sh),
# smoke-tested on the host and packed as an AppImage with its signed update feed (T-266). Not uploadable yet: the first
# Linux release comes only after the whole Linux breakdown T-254 to T-270 and T-274 to T-284 (user decision 2026-11-28). Setting Uploadable
# makes Linux an OS of every release (Get-ExpectedReleaseOs: upload, publish, the FFmpeg sentence of the notes).
$script:ReleaseRuntimes = [ordered]@{
    'win-x64'   = [pscustomobject]@{ Os = 'windows'; Default = $true; Uploadable = $true; BlockedReason = $null }
    'win-arm64' = [pscustomobject]@{ Os = 'windows'; Default = $true; Uploadable = $true; BlockedReason = $null }
    'osx-arm64' = [pscustomobject]@{ Os = 'macos'; Default = $true; Uploadable = $true; BlockedReason = $null }
    'linux-x64' = [pscustomobject]@{ Os = 'linux'; Default = $true; Uploadable = $false; BlockedReason = 'Linux is not released yet: the first Linux release comes only after the whole Linux breakdown T-254 to T-270 and T-274 to T-284 (user decision 2026-11-28)' }
}

# The newest glibc a Linux publish may need (T-255, user decision 2026-11-28: Ubuntu 24.04 is the oldest supported Linux).
$script:LinuxGlibcMaximum = [version] '2.39'

# Name of the build marker written next to dist/ by the build script and checked by the upload script.
$script:BuildInfoFileName = 'build-info.json'

function Get-ReleaseRuntimeConfig {
    <# .SYNOPSIS Returns the runtime configuration (ordered dictionary RID -> settings). #>
    $script:ReleaseRuntimes
}

function Get-HostOs {
    <#
    .SYNOPSIS
        'windows', 'macos' or 'linux' (T-255: Linux builds linux-x64 but releases nothing yet, Assert-ReleaseHostOs);
        throws on other operating systems.
    .NOTES
        Test-only (T-200): LAYERPEEK_RELEASE_TEST_HOST_OS=windows|macos plays the other machine of a release on two
        machines, but only while this module lies inside LAYERPEEK_PESTER_TESTS_TEMP (the Pester tests copy the scripts
        into throw-away repositories there), so that it never applies to the scripts of a real repository.
    #>
    $override = $env:LAYERPEEK_RELEASE_TEST_HOST_OS
    if ($override -and $override -cin 'windows', 'macos' -and (Test-ReleaseTestPath $PSScriptRoot)) { return $override }
    if ($IsWindows) { return 'windows' }
    if ($IsMacOS) { return 'macos' }
    if ($IsLinux) { return 'linux' }
    throw 'Releases are built only on Windows, macOS or Linux.'
}

function Assert-ReleaseHostOs {
    <#
    .SYNOPSIS
        Throws on Linux: the release flow (release.ps1, release-upload.ps1) runs on Windows and macOS only until the first
        Linux release (after T-254 to T-270 and T-274 to T-284); release-build.ps1 builds and packs linux-x64 there (T-255, T-266).
    #>
    param([Parameter(Mandatory)] [string] $HostOs, [Parameter(Mandatory)] [string] $Script)
    if ($HostOs -eq 'linux') {
        throw "$Script runs on Windows and macOS only: Linux is not released yet (the first Linux release comes after the whole Linux breakdown T-254 to T-270 and T-274 to T-284; the release flow on three machines comes with it). On Linux, pwsh scripts/release-build.ps1 builds and packs linux-x64."
    }
}

function Get-HostArchitecture {
    <# .SYNOPSIS 'x64' or 'arm64' of the operating system (not of the PowerShell process). #>
    [System.Runtime.InteropServices.RuntimeInformation]::OSArchitecture.ToString().ToLowerInvariant()
}

function Resolve-PhysicalPath {
    <#
    .SYNOPSIS Full path with every symbolic link resolved (macOS); on Windows Resolve-Path (GetFullPath with -AllowMissing).
    .DESCRIPTION
        dotnet resolves a relative or symlinked project path differently from the paths of its ProjectReferences, and
        NuGet restore then drops all project references (CS0246 in the app). Paths handed to dotnet are therefore
        physical. Windows keeps its previous behaviour. Without -AllowMissing the path must exist; with it, the
        existing beginning of the path is resolved and the missing rest is appended unchanged.
    #>
    param([Parameter(Mandatory)] [string] $Path, [switch] $AllowMissing)
    $full = if ($AllowMissing) { [System.IO.Path]::GetFullPath($Path) } else { (Resolve-Path -LiteralPath $Path).ProviderPath }
    if ($IsWindows) { return $full }

    $separator = [System.IO.Path]::DirectorySeparatorChar
    $segments = $full.Split($separator, [System.StringSplitOptions]::RemoveEmptyEntries)
    $result = $separator.ToString()
    for ($i = 0; $i -lt $segments.Count; $i++) {
        $candidate = Join-Path $result $segments[$i]
        $item = Get-Item -LiteralPath $candidate -Force -ErrorAction Ignore
        if (-not $item) { return Join-Path $result ($segments[$i..($segments.Count - 1)] -join $separator) }
        $target = $item.ResolveLinkTarget($true)
        # The target may itself lie below symbolic links.
        $result = if ($target) { Resolve-PhysicalPath $target.FullName } else { $candidate }
    }
    $result
}

function Get-PwshCommand {
    <#
    .SYNOPSIS Executable and leading arguments that start the PowerShell running this script, however it is installed.
    .DESCRIPTION
        An installed pwsh (MSI, Homebrew, winget) is its own process. The dotnet global tool runs pwsh.dll inside the
        dotnet host, so the process path is dotnet and the child needs "dotnet <PSHOME>/pwsh.dll".
    #>
    param([string] $ProcessPath = [Environment]::ProcessPath, [string] $PowerShellHome = $PSHOME)
    if ([System.IO.Path]::GetFileNameWithoutExtension($ProcessPath) -eq 'pwsh') { return $ProcessPath }
    $dll = Join-Path $PowerShellHome 'pwsh.dll'
    if (Test-Path -LiteralPath $dll -PathType Leaf) { return $ProcessPath, $dll }
    throw "Cannot tell how to start PowerShell again: process '$ProcessPath', no pwsh.dll in '$PowerShellHome'."
}

function Invoke-Pwsh {
    <#
    .SYNOPSIS Runs a child pwsh (the same PowerShell as this script) with the given arguments; sets $LASTEXITCODE.
    .DESCRIPTION Pipeline input, if any, goes to the child's standard input; otherwise the child inherits it.
    #>
    $command = @(Get-PwshCommand)
    $prefix = @($command | Select-Object -Skip 1)
    if ($MyInvocation.ExpectingInput) { $input | & $command[0] @prefix @args }
    else { & $command[0] @prefix @args }
}

function Get-RuntimeOs {
    <# .SYNOPSIS Operating system of a configured RID ('windows' / 'macos' / 'linux'). #>
    param([Parameter(Mandatory)] [string] $Runtime, $Config = $script:ReleaseRuntimes)
    if (-not $Config.Contains($Runtime)) { throw "Unknown runtime '$Runtime'. Released runtimes: $($Config.Keys -join ', ')." }
    $Config[$Runtime].Os
}

function Resolve-ReleaseRuntimes {
    <#
    .SYNOPSIS
        Validates the requested RIDs for this host. Without a request returns the default RIDs of the host OS.
        Throws for unknown RIDs and RIDs of another OS.
    #>
    param(
        [string[]] $Requested,
        [Parameter(Mandatory)] [string] $HostOs,
        $Config = $script:ReleaseRuntimes
    )
    # 'pwsh -File' passes 'a,b' as one string: accept comma-separated lists too.
    $requestedRids = @($Requested | ForEach-Object { $_ -split ',' } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    if ($requestedRids.Count -eq 0) {
        $defaults = @($Config.Keys | Where-Object { $Config[$_].Os -eq $HostOs -and $Config[$_].Default })
        if ($defaults.Count -eq 0) { throw "No default runtime is configured for $HostOs." }
        return $defaults
    }
    $result = [System.Collections.Generic.List[string]]::new()
    foreach ($rid in $requestedRids) {
        $key = $rid.Trim().ToLowerInvariant()
        if (-not $Config.Contains($key)) {
            throw "Unknown runtime '$rid'. Released runtimes: $($Config.Keys -join ', ')."
        }
        $ridOs = $Config[$key].Os
        if ($ridOs -ne $HostOs) {
            throw "Runtime '$key' cannot be built on $($HostOs): Native AOT does not compile across operating systems. Build it on $ridOs."
        }
        if (-not $result.Contains($key)) { $result.Add($key) }
    }
    $result.ToArray()
}

function Get-UploadableReleaseRuntimes {
    <#
    .SYNOPSIS
        The default RIDs of an OS whose files may be uploaded (Default and Uploadable), in the order of the table: what a
        release build for the upload builds (T-226: Windows win-x64 and win-arm64, macOS osx-arm64).
    #>
    param([Parameter(Mandatory)] [string] $HostOs, $Config = $script:ReleaseRuntimes)
    @($Config.Keys | Where-Object { $Config[$_].Os -eq $HostOs -and $Config[$_].Default -and $Config[$_].Uploadable })
}

function Get-ReleaseBuildRuntimeArguments {
    <#
    .SYNOPSIS
        Pure: the arguments of release-build.ps1 for a build that release-upload.ps1 accepts on an OS. None when the default
        RIDs of the OS are all uploadable; otherwise -Runtime with the uploadable ones (comma-separated: pwsh -File passes a
        list as one string), e.g. -Runtime win-x64 for a RID table in which win-arm64 is built by default but not
        uploadable (as until 2026-11-16, T-226).
        Throws when no RID of the OS may be uploaded.
    #>
    param([Parameter(Mandatory)] [string] $Os, $Config = $script:ReleaseRuntimes)
    $uploadable = @(Get-UploadableReleaseRuntimes -HostOs $Os -Config $Config)
    if ($uploadable.Count -eq 0) { throw "No runtime of $Os may be uploaded (Uploadable in the runtime table of scripts/ReleaseTools/ReleaseTools.psm1)." }
    $defaults = @($Config.Keys | Where-Object { $Config[$_].Os -eq $Os -and $Config[$_].Default })
    if ($defaults.Count -eq $uploadable.Count) { return @() }
    @('-Runtime', ($uploadable -join ','))
}

function Get-HostRuntime {
    <#
    .SYNOPSIS
        The RID of this machine (or of the given OS and architecture): win-x64, win-arm64, osx-arm64, osx-x64, linux-x64
        or linux-arm64. The tools and tests that publish or install the app use it, so that they also run on a Windows
        ARM64 device (T-226, T-227).
    #>
    param([string] $HostOs = (Get-HostOs), [string] $HostArchitecture = (Get-HostArchitecture))
    $prefix = @{ windows = 'win'; macos = 'osx'; linux = 'linux' }[$HostOs]
    if (-not $prefix -or $HostArchitecture -notin 'x64', 'arm64') { throw "No runtime for $HostOs $HostArchitecture (only x64 and arm64 on Windows, macOS and Linux)." }
    "$prefix-$HostArchitecture"
}

function Test-RuntimeRunnable {
    <# .SYNOPSIS True when a RID matches this machine's OS and architecture, i.e. its AOT binary can be smoke-tested here. #>
    param([Parameter(Mandatory)] [string] $Runtime, [Parameter(Mandatory)] [string] $HostOs, [Parameter(Mandatory)] [string] $HostArchitecture)
    $prefix = @{ windows = 'win'; macos = 'osx'; linux = 'linux' }[$HostOs]
    $Runtime -eq "$prefix-$HostArchitecture"
}

function Test-ReleaseVersion {
    <# .SYNOPSIS True for a plain X.Y.Z version (no leading zeros, no suffix). #>
    param([AllowNull()] [AllowEmptyString()] [string] $Version)
    [bool]($Version -match '^(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)$')
}

function Get-SourceVersion {
    <# .SYNOPSIS Reads the single <Version> from the root Directory.Build.props. #>
    param([Parameter(Mandatory)] [string] $PropsPath)
    if (-not (Test-Path -LiteralPath $PropsPath -PathType Leaf)) { throw "Version source not found: $PropsPath" }
    [xml] $xml = Get-Content -LiteralPath $PropsPath -Raw
    $nodes = @($xml.SelectNodes('/Project/PropertyGroup/Version'))
    if ($nodes.Count -ne 1) { throw "Expected exactly one <Version> in $PropsPath, found $($nodes.Count)." }
    $version = $nodes[0].InnerText.Trim()
    if (-not (Test-ReleaseVersion $version)) { throw "<Version> '$version' in $PropsPath is not in the form X.Y.Z." }
    $version
}

function ConvertTo-ReleaseTag {
    <# .SYNOPSIS 'X.Y.Z' -> 'vX.Y.Z'. #>
    param([Parameter(Mandatory)] [string] $Version)
    "v$Version"
}

function Get-VersionFromTag {
    <# .SYNOPSIS 'vX.Y.Z' -> 'X.Y.Z'; $null for anything else. #>
    param([AllowNull()] [AllowEmptyString()] [string] $Tag)
    if ($Tag -match '^v(?<version>\d+\.\d+\.\d+)$' -and (Test-ReleaseVersion $Matches.version)) { return $Matches.version }
    $null
}

function Test-PrereleaseVersion {
    <# .SYNOPSIS Versions 0.x are marked as pre-releases on GitHub (decided 2026-10-21). #>
    param([Parameter(Mandatory)] [string] $Version)
    $Version.StartsWith('0.', [StringComparison]::Ordinal)
}

function Get-ChangelogSection {
    <#
    .SYNOPSIS
        Returns the release notes of one version from a Keep a Changelog file.
    .DESCRIPTION
        The section starts with '## [X.Y.Z] - YYYY-MM-DD' and ends before the next '## ' heading. Link reference
        definitions of versions at the end of the file ('[X.Y.Z]: https://...') are not part of the notes.
        Throws when the section is missing, duplicated, has no valid release date or no content.
        -AllowUndated accepts a section without a date (e.g. '- unreleased'): the build of any commit packs the notes
        into the Velopack package (T-017); only the upload insists on the date.
    #>
    param([Parameter(Mandatory)] [string] $Path, [Parameter(Mandatory)] [string] $Version, [switch] $AllowUndated)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { throw "Changelog not found: $Path. Release notes are taken from it." }
    $lines = @(Get-Content -LiteralPath $Path -Encoding utf8)
    $heading = '^##\s+\[' + [regex]::Escape($Version) + '\](?:\s+-\s+(?<date>.*?))?\s*$'
    $starts = @(for ($i = 0; $i -lt $lines.Count; $i++) { if ($lines[$i] -match $heading) { $i } })
    if ($starts.Count -eq 0) {
        throw "$Path has no section '## [$Version] - YYYY-MM-DD'. Write the release notes of $Version first."
    }
    if ($starts.Count -gt 1) { throw "$Path has $($starts.Count) sections for version $Version; keep exactly one." }

    $null = $lines[$starts[0]] -match $heading
    $date = if ($Matches.ContainsKey('date')) { $Matches.date } else { '' }
    $parsed = [datetime]::MinValue
    if (-not $AllowUndated -and -not ($date -match '^\d{4}-\d{2}-\d{2}$' -and [datetime]::TryParseExact($date, 'yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::None, [ref]$parsed))) {
        throw "Section [$Version] in $Path has no release date: expected '## [$Version] - YYYY-MM-DD', found '$($lines[$starts[0]])'. Replace a placeholder such as 'unreleased' with the release date."
    }

    $body = [System.Collections.Generic.List[string]]::new()
    for ($i = $starts[0] + 1; $i -lt $lines.Count; $i++) {
        if ($lines[$i] -match '^##\s') { break }
        $body.Add($lines[$i])
    }
    # Drop trailing link reference definitions of versions and blank lines around the content.
    while ($body.Count -gt 0 -and ([string]::IsNullOrWhiteSpace($body[$body.Count - 1]) -or $body[$body.Count - 1] -match '^\[(Unreleased|\d+\.\d+\.\d+)\]:\s')) {
        $body.RemoveAt($body.Count - 1)
    }
    while ($body.Count -gt 0 -and [string]::IsNullOrWhiteSpace($body[0])) { $body.RemoveAt(0) }

    # Sub-headings and HTML comments alone are not release notes.
    if (-not ($body | Where-Object { -not [string]::IsNullOrWhiteSpace($_) -and $_.TrimStart() -notmatch '^(#|<!--)' })) {
        throw "Section [$Version] in $Path is empty. Write the release notes of $Version first."
    }
    $body -join "`n"
}

function Invoke-Git {
    <# .SYNOPSIS Runs git in a repository and returns exit code, stdout lines and stderr text (never throws). #>
    param([Parameter(Mandatory)] [string] $RepoRoot, [Parameter(Mandatory)] [string[]] $Arguments)
    $all = & git -C $RepoRoot @Arguments 2>&1
    $exitCode = $LASTEXITCODE
    [pscustomobject]@{
        ExitCode = $exitCode
        Output   = @($all | Where-Object { $_ -isnot [System.Management.Automation.ErrorRecord] } | ForEach-Object { "$_" })
        Error    = (@($all | Where-Object { $_ -is [System.Management.Automation.ErrorRecord] } | ForEach-Object { "$_" }) -join ' ').Trim()
    }
}

function Get-GitHead {
    <# .SYNOPSIS Full hash of HEAD. #>
    param([Parameter(Mandatory)] [string] $RepoRoot)
    $result = Invoke-Git $RepoRoot @('rev-parse', 'HEAD')
    if ($result.ExitCode -ne 0) { throw "git rev-parse HEAD failed: $($result.Error)" }
    $result.Output[0].Trim()
}

function Get-GitStatusLines {
    <# .SYNOPSIS 'git status --porcelain' lines including untracked files (empty = clean tree). #>
    param([Parameter(Mandatory)] [string] $RepoRoot)
    $result = Invoke-Git $RepoRoot @('status', '--porcelain', '--untracked-files=all')
    if ($result.ExitCode -ne 0) { throw "git status failed: $($result.Error)" }
    @($result.Output | Where-Object { $_ })
}

function Get-ReleaseGitState {
    <#
    .SYNOPSIS
        Collects the git facts the release checks need. Reads origin with a single git ls-remote and changes nothing,
        neither on origin nor in the local repository (no fetch). Remote failures are returned in RemoteErrors.
        -LocalOnly collects only the local facts (HEAD, working tree, tags of HEAD) and does not query the remote at all
        (release-build.ps1 -SignOnly, T-197: the remote is checked by release-upload.ps1).
    #>
    param(
        [Parameter(Mandatory)] [string] $RepoRoot,
        [Parameter(Mandatory)] [string] $Tag,
        [string] $Remote = 'origin',
        [string] $MainBranch = 'main',
        [switch] $LocalOnly
    )
    $head = Get-GitHead $RepoRoot
    $status = @(Get-GitStatusLines $RepoRoot)
    $tags = Invoke-Git $RepoRoot @('tag', '--points-at', 'HEAD')
    if ($tags.ExitCode -ne 0) { throw "git tag --points-at HEAD failed: $($tags.Error)" }

    $remoteErrors = [System.Collections.Generic.List[string]]::new()
    $remoteTagCommit = $null
    $remoteMain = $null
    $onMain = $null
    # One read-only query of the remote; nothing is fetched, so no local ref changes. Without a remote (it could not be
    # resolved; the caller reports why) only the local facts are collected.
    $lsRemote = if ($Remote -and -not $LocalOnly) { Invoke-Git $RepoRoot @('ls-remote', $Remote, "refs/heads/$MainBranch", "refs/tags/$Tag", "refs/tags/$Tag^{}") } else { $null }
    if ($LocalOnly) {
        # Only the local facts: no remote error, and Get-ReleaseGitProblems judges nothing about the remote.
    }
    elseif (-not $Remote) {
        $remoteErrors.Add('The tag and the main branch were not checked: there is no remote to check them on.')
    }
    elseif ($lsRemote.ExitCode -ne 0) {
        $remoteErrors.Add("git ls-remote $Remote failed: $($lsRemote.Error)")
    }
    else {
        # An annotated tag is listed twice: the tag object and the peeled commit (^{}); the peeled one wins.
        $plain = $null
        foreach ($line in $lsRemote.Output) {
            $parts = $line -split '\s+'
            if ($parts.Count -lt 2) { continue }
            if ($parts[1] -eq "refs/tags/$Tag^{}") { $remoteTagCommit = $parts[0] }
            elseif ($parts[1] -eq "refs/tags/$Tag") { $plain = $parts[0] }
            elseif ($parts[1] -eq "refs/heads/$MainBranch") { $remoteMain = $parts[0] }
        }
        if (-not $remoteTagCommit) { $remoteTagCommit = $plain }

        if (-not $remoteMain) {
            $remoteErrors.Add("Branch $MainBranch does not exist on $Remote.")
        }
        elseif ((Invoke-Git $RepoRoot @('cat-file', '-e', "$remoteMain^{commit}")).ExitCode -ne 0) {
            $remoteErrors.Add("$Remote/$MainBranch ($remoteMain) is not in the local repository. Run: git fetch $Remote")
        }
        else {
            $ancestor = Invoke-Git $RepoRoot @('merge-base', '--is-ancestor', 'HEAD', $remoteMain)
            $onMain = switch ($ancestor.ExitCode) {
                0 { $true }
                1 { $false }
                default { $remoteErrors.Add("git merge-base failed: $($ancestor.Error)"); $null }
            }
        }
    }

    [pscustomobject]@{
        Head            = $head
        StatusLines     = $status
        HeadTags        = @($tags.Output | Where-Object { $_ })
        RemoteTagCommit = $remoteTagCommit
        OnMain          = $onMain
        Remote          = $Remote
        MainBranch      = $MainBranch
        RemoteErrors    = $remoteErrors.ToArray()
        RemoteQueried   = [bool]($lsRemote -and $lsRemote.ExitCode -eq 0)
    }
}

function Get-ReleaseGitProblems {
    <#
    .SYNOPSIS
        Pure check of the git facts from Get-ReleaseGitState against the source version. Returns problem messages
        (empty = releasable): dirty tree, HEAD without the tag, tag not matching the version, tag missing on origin
        or pointing elsewhere, HEAD not contained in origin/main.
    #>
    param([Parameter(Mandatory)] $State, [Parameter(Mandatory)] [string] $Version)
    $problems = [System.Collections.Generic.List[string]]::new()
    $tag = ConvertTo-ReleaseTag $Version

    $status = @($State.StatusLines)
    if ($status.Count -gt 0) {
        $shown = ($status | Select-Object -First 5) -join '; '
        $more = if ($status.Count -gt 5) { " (and $($status.Count - 5) more)" } else { '' }
        $problems.Add("Working tree is not clean ($($status.Count) changed or untracked files: $shown$more). Release only from a clean checkout of the tagged commit.")
    }

    $headTags = @($State.HeadTags)
    if ($headTags -notcontains $tag) {
        $versionTags = @($headTags | Where-Object { Get-VersionFromTag $_ })
        if ($versionTags.Count -gt 0) {
            $problems.Add("HEAD is tagged $($versionTags -join ', ') but the version in Directory.Build.props is $Version (expected tag $tag).")
        }
        else {
            $problems.Add("HEAD has no tag $tag. Tag the release commit on $($State.MainBranch) (git tag -a $tag) and push the tag.")
        }
    }

    foreach ($remoteError in @($State.RemoteErrors)) { $problems.Add($remoteError) }

    # The tag is judged whenever the remote answered (other remote problems, e.g. a missing main branch, do not hide it).
    if ($State.RemoteQueried) {
        if (-not $State.RemoteTagCommit) {
            $problems.Add("Tag $tag is not on $($State.Remote). Push it first: git push $($State.Remote) $tag")
        }
        elseif ($State.RemoteTagCommit -ne $State.Head) {
            $problems.Add("Tag $tag on $($State.Remote) points to $($State.RemoteTagCommit), but HEAD is $($State.Head).")
        }
    }

    if ($State.OnMain -eq $false) {
        $problems.Add("HEAD $($State.Head) is not contained in $($State.Remote)/$($State.MainBranch). Releases are made only from $($State.MainBranch).")
    }
    $problems.ToArray()
}

function Get-FileSha256 {
    <# .SYNOPSIS Lower-case SHA256 of a file. #>
    param([Parameter(Mandatory)] [string] $Path)
    (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}

function Get-ChecksumFileName {
    <# .SYNOPSIS One checksum file per OS so that the Windows and macOS runs never overwrite each other. #>
    param([Parameter(Mandatory)] [string] $Os)
    "SHA256SUMS-$Os.txt"
}

function Write-Sha256Sums {
    <# .SYNOPSIS Writes '<sha256>  <file name>' lines (sha256sum format, sorted, LF, UTF-8 without BOM). #>
    param([Parameter(Mandatory)] [string] $Directory, [Parameter(Mandatory)] [string] $FileName, [Parameter(Mandatory)] [string[]] $Files)
    $lines = foreach ($name in ($Files | Sort-Object -CaseSensitive)) {
        if ($name -match '[\\/]' -or $name -eq $FileName) { throw "Invalid checksum entry '$name'." }
        "$(Get-FileSha256 (Join-Path $Directory $name))  $name"
    }
    $path = Join-Path $Directory $FileName
    [System.IO.File]::WriteAllText($path, (($lines -join "`n") + "`n"), [System.Text.UTF8Encoding]::new($false))
    $path
}

function Read-Sha256Sums {
    <# .SYNOPSIS Parses a sha256sum file into an ordered dictionary file name -> hash; throws on malformed lines. #>
    param([Parameter(Mandatory)] [string] $Path)
    $result = [ordered]@{}
    foreach ($line in [System.IO.File]::ReadAllLines($Path)) {
        if ([string]::IsNullOrWhiteSpace($line)) { continue }
        if ($line -notmatch '^(?<hash>[0-9a-f]{64}) [ *](?<name>[^\\/]+)$') { throw "Malformed line in $($Path): '$line'" }
        if ($result.Contains($Matches.name)) { throw "Duplicate entry '$($Matches.name)' in $Path" }
        $result[$Matches.name] = $Matches.hash
    }
    $result
}

function Get-Sha256SumsProblems {
    <# .SYNOPSIS Verifies every entry of a checksum file against the files next to it; returns problem messages. #>
    param([Parameter(Mandatory)] [string] $Path)
    $problems = [System.Collections.Generic.List[string]]::new()
    $directory = Split-Path -Parent $Path
    $entries = Read-Sha256Sums $Path
    foreach ($name in $entries.Keys) {
        $file = Join-Path $directory $name
        if (-not (Test-Path -LiteralPath $file -PathType Leaf)) { $problems.Add("$name is listed in $(Split-Path -Leaf $Path) but missing."); continue }
        if ((Get-FileSha256 $file) -ne $entries[$name]) { $problems.Add("$name does not match its SHA256 in $(Split-Path -Leaf $Path).") }
    }
    $problems.ToArray()
}

function Get-ArchiveFileName {
    <# .SYNOPSIS LayerPeek-<version>-<rid>.zip (Windows) / .tar.gz (macOS). #>
    param([Parameter(Mandatory)] [string] $Version, [Parameter(Mandatory)] [string] $Runtime, $Config = $script:ReleaseRuntimes)
    $extension = if ((Get-RuntimeOs $Runtime $Config) -eq 'windows') { 'zip' } else { 'tar.gz' }
    "LayerPeek-$Version-$Runtime.$extension"
}

function Get-TarCommand {
    <#
    .SYNOPSIS
        bsdtar of the OS, never a GNU tar that may come first in PATH: on Windows System32\tar.exe (Git for Windows' GNU
        tar reads 'C:' in a path as a remote host), on macOS /usr/bin/tar (a Homebrew gnubin tar does not know
        --no-mac-metadata).
    #>
    $tar = if ($IsWindows) { Join-Path $env:SystemRoot 'System32' 'tar.exe' } elseif ($IsMacOS) { '/usr/bin/tar' } else { $null }
    if ($tar -and (Test-Path -LiteralPath $tar -PathType Leaf)) { return $tar }
    'tar'
}

function Test-ArchiveExcluded {
    <#
    .SYNOPSIS
        True for debug symbols, which are never released (decided 2026-10-21): *.pdb files and everything inside a
        *.dSYM bundle. RelativePath uses / or \ as separator.
    #>
    param([Parameter(Mandatory)] [string] $RelativePath)
    $segments = @($RelativePath -split '[\\/]' | Where-Object { $_ })
    [bool](($segments | Where-Object { $_ -like '*.dSYM' }) -or ($segments.Count -gt 0 -and $segments[-1] -like '*.pdb'))
}

function Get-ArchiveFiles {
    <# .SYNOPSIS Relative paths ('/'-separated, sorted) of the files of a publish folder that go into the archive. #>
    param([Parameter(Mandatory)] [string] $SourceDirectory)
    $root = (Resolve-Path -LiteralPath $SourceDirectory).ProviderPath
    @(Get-ChildItem -LiteralPath $root -Recurse -Force -File |
        ForEach-Object { [System.IO.Path]::GetRelativePath($root, $_.FullName) -replace '\\', '/' } |
        Where-Object { -not (Test-ArchiveExcluded $_) } |
        Sort-Object -CaseSensitive)
}

function New-ReleaseArchive {
    <#
    .SYNOPSIS
        Archives the content of a publish folder (without the folder itself) except debug symbols
        (Test-ArchiveExcluded): .zip or .tar.gz by file name.
    #>
    param([Parameter(Mandatory)] [string] $SourceDirectory, [Parameter(Mandatory)] [string] $Destination)
    if (Test-Path -LiteralPath $Destination) { throw "Archive already exists: $Destination" }
    $root = (Resolve-Path -LiteralPath $SourceDirectory).ProviderPath
    $files = @(Get-ArchiveFiles $root)
    if ($files.Count -eq 0) { throw "Nothing to archive in $SourceDirectory" }
    if ($Destination.EndsWith('.zip', [StringComparison]::OrdinalIgnoreCase)) {
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        $zip = [System.IO.Compression.ZipFile]::Open($Destination, [System.IO.Compression.ZipArchiveMode]::Create)
        try {
            foreach ($file in $files) {
                $null = [System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, (Join-Path $root $file), $file, [System.IO.Compression.CompressionLevel]::Optimal)
            }
        }
        finally { $zip.Dispose() }
    }
    elseif ($Destination.EndsWith('.tar.gz', [StringComparison]::OrdinalIgnoreCase)) {
        # tar keeps the Unix permissions (the executable bit of the macOS binary). The file list goes through a
        # temporary file (-T), so that exactly the files of Get-ArchiveFiles are archived.
        $list = Join-Path ([System.IO.Path]::GetTempPath()) "layerpeek-tar-list-$([guid]::NewGuid().ToString('N')).txt"
        try {
            [System.IO.File]::WriteAllText($list, (($files | ForEach-Object { "./$_" }) -join "`n") + "`n", [System.Text.UTF8Encoding]::new($false))
            # macOS bsdtar stores extended attributes by default (--mac-metadata, AppleDouble '._*' entries such as the
            # quarantine flag); the release archive must hold only the files themselves. Typed as an array: 'if' as an
            # expression unwraps a single element into a string, and splatting a string passes each of its characters.
            [string[]] $macArguments = if ($IsMacOS) { @('--no-mac-metadata') } else { @() }
            $savedCopyFile = $env:COPYFILE_DISABLE
            if ($IsMacOS) { $env:COPYFILE_DISABLE = '1' }
            try {
                & (Get-TarCommand) @macArguments -czf $Destination -C $root -T $list
                if ($LASTEXITCODE -ne 0) { throw "tar failed with exit code $LASTEXITCODE." }
            }
            finally { if ($IsMacOS) { $env:COPYFILE_DISABLE = $savedCopyFile } }
        }
        finally { Remove-Item -LiteralPath $list -Force -ErrorAction SilentlyContinue }
    }
    else {
        throw "Unsupported archive type: $Destination"
    }
    $Destination
}

function Get-BuildInfoPath {
    <# .SYNOPSIS Path of the build marker in a release output folder. #>
    param([Parameter(Mandatory)] [string] $ReleaseDirectory)
    Join-Path $ReleaseDirectory $script:BuildInfoFileName
}

function Get-BuildInfoProblems {
    <#
    .SYNOPSIS
        Pure check of a build marker before upload: same version and commit as HEAD, built from a clean tree, only
        uploadable runtimes, the update feeds signed (T-181: FeedSignature.Status 'signed' and a releases.<rid>.json.sig
        next to every releases.<rid>.json; a trial build of -SkipFeedSignature, a build whose signing did not finish
        (status 'pending', T-197) or a marker without the status is refused),
        and the files in dist exactly the files listed in the marker. Returns problem messages.
    #>
    param(
        $BuildInfo,
        [Parameter(Mandatory)] [string] $Version,
        [Parameter(Mandatory)] [string] $Head,
        [Parameter(Mandatory)] [AllowEmptyCollection()] [string[]] $DistFiles,
        $Config = $script:ReleaseRuntimes
    )
    $problems = [System.Collections.Generic.List[string]]::new()
    if ($null -eq $BuildInfo) {
        $problems.Add("No build output for version $Version. Run scripts/release-build.ps1 on the tagged commit first.")
        return $problems.ToArray()
    }
    if ($BuildInfo.Version -ne $Version) { $problems.Add("Build output is version $($BuildInfo.Version), the source is $Version. Rebuild.") }
    if ($BuildInfo.Commit -ne $Head) { $problems.Add("Build output comes from commit $($BuildInfo.Commit), HEAD is $Head. Rebuild on HEAD so that no older build is uploaded.") }
    if ($BuildInfo.Dirty) { $problems.Add('Build output was made from a working tree with uncommitted or untracked files. Rebuild from a clean checkout.') }
    foreach ($rid in @($BuildInfo.Runtimes)) {
        if (-not $Config.Contains($rid)) { $problems.Add("Build output contains unknown runtime '$rid'."); continue }
        if (-not $Config[$rid].Uploadable) {
            # T-226: name the build that leaves it out (e.g. -Runtime win-x64 for a win-arm64 that is not uploadable).
            $uploadable = @(Get-UploadableReleaseRuntimes -HostOs $Config[$rid].Os -Config $Config)
            $rebuild = if ($uploadable.Count -gt 0) { "Rebuild without it: pwsh scripts/release-build.ps1 -Runtime $($uploadable -join ',')" } else { 'Rebuild without it.' }
            $problems.Add("Build output contains $rid, which must not be uploaded: $($Config[$rid].BlockedReason). $rebuild")
        }
    }
    # T-181: installations that verify the update feed refuse a feed without a valid signature.
    $signature = if ($BuildInfo.PSObject.Properties['FeedSignature']) { $BuildInfo.FeedSignature } else { $null }
    $status = if ($signature -and $signature.PSObject.Properties['Status']) { $signature.Status } else { $null }
    if ($status -ceq 'pending') { $problems.Add('Build output is not signed yet: the signing at the end of release-build.ps1 did not finish (key medium disconnected, aborted or wrong password). Sign the finished build without building it again: pwsh scripts/release-build.ps1 -SignOnly (docs/release.md).') }
    elseif ($status -ceq 'skipped') { $problems.Add('Build output was made with -SkipFeedSignature (a trial build): its update feed is not signed, and installed apps that verify the feed would refuse the update. Rebuild with the signing key (docs/release.md).') }
    elseif ($status -cne 'signed') { $problems.Add('Build output has no update feed signature (made before T-181?). Rebuild with the signing key (docs/release.md).') }
    $names = @($BuildInfo.Files | ForEach-Object { $_.Name })
    foreach ($feed in @($names | Where-Object { $_ -cmatch '^releases\.[^/\\]+\.json$' })) {
        if ($names -cnotcontains "$feed.sig") { $problems.Add("Build output has $feed without its signature $feed.sig. Rebuild with the signing key.") }
    }
    $expected = @($BuildInfo.Files | ForEach-Object { $_.Name }) + @($BuildInfo.ChecksumFile)
    $missing = @($expected | Where-Object { $DistFiles -cnotcontains $_ })
    $extra = @($DistFiles | Where-Object { $expected -cnotcontains $_ })
    if ($missing.Count -gt 0) { $problems.Add("Files listed in the build marker are missing in dist: $($missing -join ', ').") }
    if ($extra.Count -gt 0) { $problems.Add("dist contains files not produced by the build: $($extra -join ', '). Rebuild instead of adding files by hand.") }
    $problems.ToArray()
}

function Get-SignOnlyProblems {
    <#
    .SYNOPSIS
        Pure check of release-build.ps1 -SignOnly (T-197) before anything is signed: BuildInfo is the build record that
        release-build.ps1 writes after packaging and before signing (build-info.json with FeedSignature.Status 'pending'
        and the public key checked before the build), and dist must be exactly the packaged files of that record. Returns
        problem messages (empty = this dist may be signed).
    .DESCRIPTION
        Refused: no record; a record that is already signed, of a trial build (-SkipFeedSignature) or without the pending
        status; another version, commit (Head) or OS; a build from a dirty tree; an unknown runtime or one of another OS;
        another checksum file name; no fingerprint of the checked key; a record listing a feed signature, the checksum file,
        a file twice or no feed of a runtime; and any file of dist that is missing, added or has another SHA-256. The git
        state (clean tree, tag of HEAD) is checked by Get-ReleaseGitProblems.
    .PARAMETER DistFiles
        Objects with Name and Sha256 of every file in dist.
    #>
    param(
        $BuildInfo,
        [Parameter(Mandatory)] [string] $Version,
        [Parameter(Mandatory)] [string] $Head,
        [Parameter(Mandatory)] [string] $Os,
        [Parameter(Mandatory)] [AllowEmptyCollection()] [object[]] $DistFiles,
        $Config = $script:ReleaseRuntimes
    )
    $rebuild = 'Nothing was signed; build again with the signing key (docs/release.md).'
    if ($null -eq $BuildInfo) {
        return @("There is no build record ($script:BuildInfoFileName) of version $Version to sign. -SignOnly signs only a dist/ that release-build.ps1 packaged in this checkout and could not sign. $rebuild")
    }
    function Value($Object, [string] $Name) { if ($null -ne $Object -and $Object.PSObject.Properties[$Name]) { $Object.$Name } else { $null } }
    $missing = @('Version', 'Commit', 'Dirty', 'Os', 'Runtimes', 'ChecksumFile', 'Files', 'FeedSignature' | Where-Object { -not $BuildInfo.PSObject.Properties[$_] })
    if ($missing.Count -gt 0) { return @("The build record $script:BuildInfoFileName is incomplete (no $($missing -join ', ')). $rebuild") }
    $status = Value $BuildInfo.FeedSignature 'Status'
    if ($status -ceq 'signed') { return @("The build of version $Version is already signed (FeedSignature.Status 'signed'); a signed dist/ is never signed again. Upload it: pwsh scripts/release-upload.ps1 -DryRun") }
    if ($status -ceq 'skipped') { return @("The build of version $Version is a trial build of -SkipFeedSignature; it cannot be signed afterwards. $rebuild") }
    if ($status -cne 'pending') { return @("The build record $script:BuildInfoFileName has no pending signature (FeedSignature.Status '$status'); only a build whose signing did not finish can be signed with -SignOnly. $rebuild") }

    $problems = [System.Collections.Generic.List[string]]::new()
    if ($BuildInfo.Version -cne $Version) { $problems.Add("The build record is of version $($BuildInfo.Version), the source is $Version.") }
    if ($BuildInfo.Commit -cne $Head) { $problems.Add("dist/ was built from commit $($BuildInfo.Commit), HEAD is $Head. Sign only in the checkout of the commit it was built from.") }
    if ($BuildInfo.Dirty -ne $false) { $problems.Add('dist/ was built from a working tree with uncommitted or untracked files; it can never be uploaded.') }
    if ($BuildInfo.Os -cne $Os) { $problems.Add("dist/ was built on $($BuildInfo.Os), this machine is $Os.") }
    $runtimes = @($BuildInfo.Runtimes | Where-Object { $_ })
    if ($runtimes.Count -eq 0) { $problems.Add('The build record names no runtime.') }
    foreach ($rid in $runtimes) {
        if (-not $Config.Contains($rid)) { $problems.Add("The build record contains unknown runtime '$rid'.") }
        elseif ($Config[$rid].Os -cne $Os) { $problems.Add("The build record contains $rid, a runtime of $($Config[$rid].Os).") }
    }
    if ($BuildInfo.ChecksumFile -cne (Get-ChecksumFileName $Os)) { $problems.Add("The build record names the checksum file '$($BuildInfo.ChecksumFile)', expected $(Get-ChecksumFileName $Os).") }
    if ("$(Value $BuildInfo.FeedSignature 'PublicKeySha256')" -cnotmatch '^[0-9a-f]{64}$') { $problems.Add('The build record does not name the public key (SHA-256) checked before the build.') }

    $files = @($BuildInfo.Files | Where-Object { $null -ne $_ })
    $names = @($files | ForEach-Object { "$(Value $_ 'Name')" })
    if (@($names | Where-Object { $_ -cnotmatch '^[^\\/]+$' }).Count -gt 0) { $problems.Add('The build record lists a file without a plain file name.') }
    if (@($names | Sort-Object -Unique -CaseSensitive).Count -ne $names.Count) { $problems.Add('The build record lists a file twice.') }
    $listedOutputs = @($names | Where-Object { $_ -cmatch '\.json\.sig$' -or $_ -ceq $BuildInfo.ChecksumFile })
    if ($listedOutputs.Count -gt 0) { $problems.Add("The build record lists $($listedOutputs -join ', '), which only the signing writes.") }
    foreach ($rid in $runtimes) {
        $feed = Get-UpdateFeedFileName $rid
        if ($names -cnotcontains $feed) { $problems.Add("The build record has no update feed $feed of $rid to sign.") }
    }

    # dist/ unchanged since the build: exactly the files of the record, each with its SHA-256.
    $distNames = @($DistFiles | ForEach-Object Name)
    $absent = @($names | Where-Object { $distNames -cnotcontains $_ })
    $extra = @($distNames | Where-Object { $names -cnotcontains $_ })
    $changed = @(foreach ($file in $files) {
            $name = "$(Value $file 'Name')"
            if (@($DistFiles | Where-Object { $_.Name -ceq $name -and $_.Sha256 -cne "$(Value $file 'Sha256')" }).Count -gt 0) { $name }
        })
    if ($absent.Count -gt 0) { $problems.Add("Files of the build are missing in dist/: $($absent -join ', ').") }
    if ($extra.Count -gt 0) { $problems.Add("dist/ contains files not produced by the build: $($extra -join ', ').") }
    if ($changed.Count -gt 0) { $problems.Add("Files in dist/ changed after the build (SHA-256 differs from the build record): $($changed -join ', ').") }
    if ($problems.Count -gt 0) { $problems.Add($rebuild) }
    $problems.ToArray()
}

function Get-UploadPlan {
    <#
    .SYNOPSIS
        Pure decision per local file against the assets already in the release:
        Upload (new), Skip (same name and SHA256 already uploaded), Replace (different content, -Force),
        Conflict (different content without -Force).
    .PARAMETER LocalFiles
        Objects with Name and Sha256.
    .PARAMETER RemoteAssets
        Objects with name and digest ('sha256:<hex>' as returned by gh release view --json assets; may be empty).
    #>
    param(
        [Parameter(Mandatory)] [AllowEmptyCollection()] [object[]] $LocalFiles,
        [AllowEmptyCollection()] [object[]] $RemoteAssets = @(),
        [switch] $Force
    )
    foreach ($file in $LocalFiles) {
        $asset = @($RemoteAssets | Where-Object { $_.name -ceq $file.Name }) | Select-Object -First 1
        $action = if ($null -eq $asset) { 'Upload' }
        elseif ($asset.PSObject.Properties['digest'] -and $asset.digest -eq "sha256:$($file.Sha256)") { 'Skip' }
        elseif ($Force) { 'Replace' }
        else { 'Conflict' }
        [pscustomobject]@{ Name = $file.Name; Sha256 = $file.Sha256; Action = $action }
    }
}

function Test-ReleaseMarkerFileName {
    <#
    .SYNOPSIS
        True for the files that make an OS visible in a release: its checksum file (GitHubReleaseChecker of the app, T-113)
        and the Velopack feed files (releases.<rid>.json, assets.<rid>.json, RELEASES-<rid>; Velopack, T-058). They are
        uploaded only after every other file, so that no
        app is offered a release whose packages are not there yet. The feed signature (releases.<rid>.json.sig, T-181) is
        no marker: it goes with the packages, before its feed (Get-UploadBatches). Since T-200 the order matters for the
        draft: an OS counts as uploaded (Get-ReleaseOsStatus) only once its checksum file is there.
    #>
    param([Parameter(Mandatory)] [string] $Name)
    [bool]($Name -cmatch '^(SHA256SUMS-[a-z]+\.txt|releases\.[^/\\]+\.json|assets\.[^/\\]+\.json|RELEASES-[^/\\]+)$')
}

function Get-RetiredSwitchProblem {
    <#
    .SYNOPSIS
        Pure (T-200): the refusal of a switch of the T-113 flow "one OS publishes, the other adds its files later".
        Releases are immutable since 1.0.0 (T-180): the files of a published release can never be changed or added, so
        the switches stay only to explain that (user decision 2026-11-12, question 1) and always refuse, also for a
        trial repository (question 2), without asking GitHub (question 3).
    #>
    param([Parameter(Mandatory)] [ValidateSet('AddToPublished', 'AllowIncomplete')] [string] $Switch, [string] $Version)
    $command = if ($Version) { "pwsh scripts/release.ps1 -Version $Version" } else { 'pwsh scripts/release.ps1 -Version X.Y.Z' }
    $what = if ($Switch -eq 'AddToPublished') { 'adds files to a published release' } else { 'publishes a release without the files of one OS' }
    "-$Switch is no longer supported (T-200): it $what, but releases are immutable since 1.0.0 (T-180), so the files of a published release can never be added or changed. Upload the files of both OS into the draft first, then publish: run $command on the Windows machine and on the Mac, in either order; the run that completes the draft offers to publish (docs/release.md, release on two machines)."
}

function Get-GitHubTagReleases {
    <#
    .SYNOPSIS
        Every GitHub release (drafts included) whose tag is Tag, from gh release list (reads only). Normally none or one;
        two drafts of one tag appear when two runs create the draft at the same moment (Get-DuplicateReleaseProblems).
        Throws on a gh failure.
    #>
    param([Parameter(Mandatory)] [string] $Repository, [Parameter(Mandatory)] [string] $Tag)
    $all = & gh release list --repo $Repository --limit 1000 --json 'tagName,name,isDraft,createdAt' 2>&1
    $exitCode = $LASTEXITCODE
    $stdout = @($all | Where-Object { $_ -isnot [System.Management.Automation.ErrorRecord] } | ForEach-Object { "$_" }) -join "`n"
    if ($exitCode -ne 0) {
        $stderr = (@($all | Where-Object { $_ -is [System.Management.Automation.ErrorRecord] } | ForEach-Object { "$_" }) -join ' ').Trim()
        throw "gh release list failed (exit code $exitCode): $stderr"
    }
    if (-not $stdout.Trim()) { return @() }
    @($stdout | ConvertFrom-Json | Where-Object { $_.tagName -ceq $Tag })
}

function Get-DuplicateReleaseProblems {
    <#
    .SYNOPSIS
        Pure (T-200): more than one GitHub release for one tag (two drafts made by runs on both machines at the same
        moment) is refused by release.ps1, release-upload.ps1 and release-publish.ps1: gh picks one of them by the tag,
        so files could land in one draft and the other one be published. Returns problem messages.
    .PARAMETER Releases
        The releases of the tag (Get-GitHubTagReleases).
    #>
    param([Parameter(Mandatory)] [string] $Tag, [AllowNull()] [AllowEmptyCollection()] [object[]] $Releases)
    $list = @($Releases | Where-Object { $_ })
    if ($list.Count -le 1) { return @() }
    $drafts = @($list | Where-Object isDraft).Count
    @("GitHub has $($list.Count) releases for $Tag ($drafts draft(s); probably both machines created a draft at the same moment). The scripts find a release by its tag, so this is not safe. On GitHub (Releases) open the drafts of $Tag, keep the one with the files and delete the other one (Edit, Delete; gh release delete cannot tell them apart), then re-run.")
}

function Get-ReleaseOsStatus {
    <#
    .SYNOPSIS
        Pure (T-200): which OS of a release are uploaded, by their checksum files in the release assets. Returns one
        object per expected OS (Os, Name, ChecksumFile, Uploaded). An OS counts as uploaded only with its checksum file,
        which is uploaded after the other files of the OS (Get-UploadBatches).
    #>
    param([AllowNull()] $Release, [string[]] $ExpectedOs = @(Get-ExpectedReleaseOs))
    $names = @{ windows = 'Windows'; macos = 'macOS'; linux = 'Linux' }
    $assets = if ($Release -and $Release.PSObject.Properties['assets']) { @($Release.assets) } else { @() }
    foreach ($os in $ExpectedOs) {
        $sums = Get-ChecksumFileName $os
        [pscustomobject]@{ Os = $os; Name = $names[$os]; ChecksumFile = $sums; Uploaded = [bool](@($assets | Where-Object { $_.name -ceq $sums }).Count -gt 0) }
    }
}

function Get-ExpectedReleaseOs {
    <# .SYNOPSIS The OS whose files every release must have: those of the uploadable RIDs (macos, windows). #>
    param($Config = $script:ReleaseRuntimes)
    @($Config.Values | Where-Object Uploadable | ForEach-Object Os | Sort-Object -Unique)
}

function New-ReleaseDraft {
    <#
    .SYNOPSIS
        Creates the empty draft release of the tag vX.Y.Z (gh release create --draft --verify-tag: the tag must be on
        GitHub) with the given notes and the title "LayerPeek X.Y.Z", a pre-release for 0.x. Then checks that GitHub has
        exactly one release for the tag (Get-DuplicateReleaseProblems) and throws otherwise. Used by release.ps1 right
        after the tag push (T-200, so that the other machine finds the draft) and by release-upload.ps1 without a draft.
    #>
    param(
        [Parameter(Mandatory)] [string] $Repository,
        [Parameter(Mandatory)] [string] $Version,
        [Parameter(Mandatory)] [string] $Notes
    )
    $tag = ConvertTo-ReleaseTag $Version
    $notesFile = Join-Path ([System.IO.Path]::GetTempPath()) "layerpeek-release-notes-$([guid]::NewGuid().ToString('N')).md"
    try {
        [System.IO.File]::WriteAllText($notesFile, $Notes + "`n", [System.Text.UTF8Encoding]::new($false))
        $arguments = @('release', 'create', $tag, '--repo', $Repository, '--draft', '--verify-tag', '--title', "LayerPeek $Version", '--notes-file', $notesFile)
        if (Test-PrereleaseVersion $Version) { $arguments += '--prerelease' }
        & gh @arguments
        if ($LASTEXITCODE -ne 0) { throw "gh release create failed with exit code $LASTEXITCODE. Re-run: an existing draft is found and used." }
    }
    finally {
        if (Test-Path -LiteralPath $notesFile) { Remove-Item -LiteralPath $notesFile -Force -ErrorAction SilentlyContinue }
    }
    $duplicates = @(Get-DuplicateReleaseProblems -Tag $tag -Releases @(Get-GitHubTagReleases -Repository $Repository -Tag $tag))
    if ($duplicates.Count -gt 0) { throw $duplicates[0] }
}

function Get-ReleaseNotesAtCommit {
    <#
    .SYNOPSIS
        The text of the GitHub release (Get-ReleaseNotes) from CHANGELOG.md of Commit (byte-exact from git, checked with
        Get-ChangelogSection on a copy inside TempDirectory). Throws when the section is missing, undated or empty.
    #>
    param(
        [Parameter(Mandatory)] [string] $RepoRoot,
        [Parameter(Mandatory)] [string] $Commit,
        [Parameter(Mandatory)] [string] $Version,
        [Parameter(Mandatory)] [string] $Repository,
        [Parameter(Mandatory)] [string] $TempDirectory
    )
    $source = Read-GitBlobText $RepoRoot "$($Commit):CHANGELOG.md"
    if (-not $source) { throw "CHANGELOG.md not found in $Commit." }
    $copy = Join-Path $TempDirectory "CHANGELOG-$([guid]::NewGuid().ToString('N')).md"
    Write-ReleaseTextFile $copy $source.Text $source.Bom
    try { $section = Get-ChangelogSection -Path $copy -Version $Version }
    finally { Remove-Item -LiteralPath $copy -Force -ErrorAction SilentlyContinue }
    Get-ReleaseNotes -ChangelogSection $section -Repository $Repository -Version $Version
}

function Get-ReleaseChecksums {
    <#
    .SYNOPSIS
        Downloads the checksum files (SHA256SUMS-<os>.txt) of a release into Directory (gh release download, reads only)
        and parses them: dictionary checksum file name -> (dictionary file name -> sha256), as Get-PublishProblems takes it.
    #>
    param($Release, [Parameter(Mandatory)] [string] $Repository, [Parameter(Mandatory)] [string] $Tag, [Parameter(Mandatory)] [string] $Directory)
    $checksums = [ordered]@{}
    if (-not $Release) { return $checksums }
    $sumsAssets = @($Release.assets | Where-Object { $_.name -cmatch '^SHA256SUMS-[a-z]+\.txt$' })
    if ($sumsAssets.Count -eq 0) { return $checksums }
    if (-not (Test-Path -LiteralPath $Directory)) { $null = New-Item -ItemType Directory -Path $Directory }
    & gh release download $Tag --repo $Repository --pattern 'SHA256SUMS-*.txt' --dir $Directory
    if ($LASTEXITCODE -ne 0) { throw "gh release download failed with exit code $LASTEXITCODE." }
    foreach ($asset in $sumsAssets) { $checksums[$asset.name] = Read-Sha256Sums (Join-Path $Directory $asset.name) }
    $checksums
}

function Get-GitHubRepository {
    <# .SYNOPSIS 'owner/repo' parsed from a GitHub remote URL (https or ssh); $null for other hosts. #>
    param([Parameter(Mandatory)] [string] $RemoteUrl)
    if ($RemoteUrl -match '^(?:https://(?:[^@/]+@)?github\.com/|git@github\.com:|ssh://git@github\.com/)(?<repo>[^/\s]+/[^/\s]+?)(?:\.git)?/?$') { return $Matches.repo }
    $null
}

function Get-GhProblems {
    <# .SYNOPSIS Checks that the GitHub CLI exists and is logged in; never prints gh's output (it describes the token). #>
    $problems = [System.Collections.Generic.List[string]]::new()
    if (-not (Get-Command gh -ErrorAction SilentlyContinue)) {
        $problems.Add('GitHub CLI (gh) is not installed. See docs/prerequisites.md (winget install --id GitHub.cli / brew install gh).')
        return $problems.ToArray()
    }
    $null = & gh auth status --hostname github.com 2>&1
    if ($LASTEXITCODE -ne 0) { $problems.Add('GitHub CLI is not logged in to github.com. Run: gh auth login') }
    $problems.ToArray()
}

function Get-GitHubRelease {
    <#
    .SYNOPSIS
        Release of a tag (drafts included) as returned by gh release view --json, or $null when it does not exist.
        Throws on any other gh failure (network, permissions).
    #>
    param([Parameter(Mandatory)] [string] $Repository, [Parameter(Mandatory)] [string] $Tag)
    $all = & gh release view $Tag --repo $Repository --json 'tagName,name,isDraft,isPrerelease,url,assets,publishedAt' 2>&1
    $exitCode = $LASTEXITCODE
    $stdout = @($all | Where-Object { $_ -isnot [System.Management.Automation.ErrorRecord] } | ForEach-Object { "$_" }) -join "`n"
    $stderr = (@($all | Where-Object { $_ -is [System.Management.Automation.ErrorRecord] } | ForEach-Object { "$_" }) -join ' ').Trim()
    if ($exitCode -ne 0) {
        if ($stderr -match 'release not found') { return $null }
        throw "gh release view $Tag failed (exit code $exitCode): $stderr"
    }
    $stdout | ConvertFrom-Json
}

function Get-PublishProblems {
    <#
    .SYNOPSIS
        Pure check before a draft release is published: it exists, is a draft, has the checksum file of every
        expected OS and the Velopack feed (releases.<rid>.json) of every released RID of that OS (T-058), every uploaded
        feed has its signature releases.<rid>.json.sig (T-181), every file listed in the checksum files is uploaded with
        the listed SHA256, no other file is uploaded and no file of a runtime that must not be uploaded (Uploadable =
        $false in the runtime table) is there.
    .PARAMETER Release
        Release as returned by Get-GitHubRelease ($null = no release).
    .PARAMETER Checksums
        Dictionary checksum file name -> (dictionary file name -> sha256) of the downloaded checksum files.
    #>
    param(
        $Release,
        [Parameter(Mandatory)] [string] $Tag,
        [Parameter(Mandatory)] [AllowEmptyCollection()] [string[]] $ExpectedOs,
        [Parameter(Mandatory)] [System.Collections.IDictionary] $Checksums,
        $Config = $script:ReleaseRuntimes
    )
    $problems = [System.Collections.Generic.List[string]]::new()
    if ($null -eq $Release) {
        $problems.Add("There is no release for $Tag. Upload the build first (scripts/release-upload.ps1).")
        return $problems.ToArray()
    }
    if (-not $Release.isDraft) { $problems.Add("Release $Tag is already published.") }
    $assets = @($Release.assets)
    if ($assets.Count -eq 0) { $problems.Add("Release $Tag has no files.") }
    foreach ($os in $ExpectedOs) {
        $sums = Get-ChecksumFileName $os
        if (-not (@($assets | Where-Object { $_.name -ceq $sums }))) { $problems.Add("Release $Tag has no $($sums): the $os build is not uploaded yet. Upload it on the $os machine first (pwsh scripts/release.ps1 -Version $($Tag.TrimStart('v'))); published releases are immutable (T-180), it could not be added afterwards."); continue }
        # T-017 / T-058: without its feed an installation of the RID never finds the release (Windows and macOS update through Velopack).
        foreach ($rid in @($Config.Keys | Where-Object { $Config[$_].Uploadable -and $Config[$_].Os -eq $os })) {
            $feed = "releases.$rid.json"
            if (-not (@($assets | Where-Object { $_.name -ceq $feed }))) { $problems.Add("Release $Tag has no $($feed): installations of $rid would not find the update.") }
        }
    }
    # T-181: every feed that is there must be signed.
    foreach ($feed in @($assets | ForEach-Object name | Where-Object { $_ -cmatch '^releases\.[^/\\]+\.json$' })) {
        if (-not (@($assets | Where-Object { $_.name -ceq "$feed.sig" }))) { $problems.Add("Release $Tag has $feed but no $($feed).sig: installed apps that verify the update feed would refuse the update. Rebuild with the signing key and upload.") }
    }
    $listed = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    foreach ($sumsName in $Checksums.Keys) {
        $null = $listed.Add($sumsName)
        $entries = $Checksums[$sumsName]
        foreach ($name in $entries.Keys) {
            $null = $listed.Add($name)
            $asset = @($assets | Where-Object { $_.name -ceq $name }) | Select-Object -First 1
            if ($null -eq $asset) { $problems.Add("$name is listed in $sumsName but not uploaded."); continue }
            $digest = if ($asset.PSObject.Properties['digest']) { $asset.digest } else { $null }
            if (-not $digest) { $problems.Add("GitHub reports no SHA256 digest for $name; it cannot be verified.") }
            elseif ($digest -ne "sha256:$($entries[$name])") { $problems.Add("Uploaded $name does not match its SHA256 in $sumsName.") }
        }
    }
    foreach ($asset in $assets) {
        if (-not $listed.Contains($asset.name)) { $problems.Add("$($asset.name) is uploaded but not listed in any checksum file.") }
        foreach ($rid in $Config.Keys) {
            if (-not $Config[$rid].Uploadable -and (Test-RuntimeFileName -Name $asset.name -Runtime $rid)) {
                $problems.Add("$($asset.name) belongs to $rid, which must not be released: $($Config[$rid].BlockedReason).")
            }
        }
    }
    $problems.ToArray()
}

function Test-RuntimeFileName {
    <#
    .SYNOPSIS
        True when a release file belongs to the RID: the RID as a name part separated by '-' or '.', as in the archive
        (LayerPeek-0.1.0-win-x64.zip) and in every Velopack file (releases.win-x64.json, RELEASES-win-x64,
        LayerPeek-0.1.0-win-x64-full.nupkg, LayerPeek-0.1.0-win-x64-Setup.exe).
    #>
    param([Parameter(Mandatory)] [string] $Name, [Parameter(Mandatory)] [string] $Runtime)
    [bool]($Name -match "(^|[-.])$([regex]::Escape($Runtime))([-.]|$)")
}

# Signed update feed (T-181, docs/release.md "Podpis feedu aktualizací", format in docs/velopack.md point 13 and in
# LayerPeek.Core.Updates.UpdateFeedVerifier): every releases.<rid>.json gets releases.<rid>.json.sig, an ECDSA P-256 /
# SHA-256 signature (IEEE P1363, 64 bytes, one line of base64) over "LayerPeek-feed-v1\n" + RID + "\n" + the feed bytes.
# The private key is an encrypted PKCS#8 PEM on offline media; it is read from its path, decrypted only in memory with a
# password given as a SecureString, and never copied, printed or written anywhere. release-build.ps1 reads and decrypts it
# twice (decision of question 17): once before the build to check it (Confirm-FeedSigningKey, then everything is dropped)
# and once after packaging to sign (Invoke-FeedSigning), so that neither the key text nor the password stays in memory
# during the build. The trusted public keys are read from
# the C# source of the app (UpdateFeedKeys.Production), the single source of truth, so that the script refuses a key that
# the released app would not trust.
$script:FeedSignature = [pscustomobject]@{
    Domain             = 'LayerPeek-feed-v1'
    KeysSource         = 'src/LayerPeek.App/Installer/UpdateFeedKeys.cs'
    KeysList           = 'Production'
    KeyVariable        = 'LAYERPEEK_FEED_SIGNING_KEY'
    SignatureLength    = 64
    MaxSignatureBytes  = 256
    # An encrypted PKCS#8 PEM of a P-256 key has about 400 bytes; anything much larger is not a key file.
    MaxKeyFileBytes    = 16384
    # New keys (New-UpdateFeedSigningKey): PBES2 with PBKDF2-SHA256 and AES-256-CBC, like the test key of the fixtures.
    KdfIterations      = 600000
    MinPasswordLength  = 16
    P256Oid            = '1.2.840.10045.3.1.7'
}

function Get-FeedSignatureSettings {
    <# .SYNOPSIS The fixed values of the update feed signature (T-181). #>
    $script:FeedSignature
}

function Get-UpdateFeedFileName {
    <# .SYNOPSIS The Velopack update feed of a RID (channel = RID): releases.<rid>.json. #>
    param([Parameter(Mandatory)] [string] $Runtime)
    "releases.$Runtime.json"
}

function Get-UpdateFeedSignatureFileName {
    <# .SYNOPSIS The signature of the update feed of a RID: releases.<rid>.json.sig (T-181). #>
    param([Parameter(Mandatory)] [string] $Runtime)
    "releases.$Runtime.json.sig"
}

function Get-UpdateFeedSignedData {
    <#
    .SYNOPSIS
        The bytes a feed signature covers: ASCII "LayerPeek-feed-v1" LF RID LF, then the exact bytes of the feed file, so that
        the signature of one RID's feed is worthless for another RID or any other purpose. Same as
        UpdateFeedVerifier.SignedDataOf of the app.
    #>
    param([Parameter(Mandatory)] [AllowEmptyCollection()] [byte[]] $Feed, [Parameter(Mandatory)] [string] $Runtime)
    if ($Runtime -cnotmatch '^[A-Za-z0-9._-]{1,64}$') { throw "The update channel must be a RID such as 'osx-arm64', not '$Runtime'." }
    $prefix = [System.Text.Encoding]::ASCII.GetBytes("$($script:FeedSignature.Domain)`n$Runtime`n")
    $data = [byte[]]::new($prefix.Length + $Feed.Length)
    [Array]::Copy($prefix, $data, $prefix.Length)
    [Array]::Copy($Feed, 0, $data, $prefix.Length, $Feed.Length)
    # The comma keeps the array one object (PowerShell would unroll it into single bytes).
    , $data
}

function Get-FeedKeyFingerprint {
    <# .SYNOPSIS Lower-case SHA-256 of a SubjectPublicKeyInfo: names a public key in messages and in build-info.json. #>
    param([Parameter(Mandatory)] [byte[]] $SubjectPublicKeyInfo)
    [Convert]::ToHexString([System.Security.Cryptography.SHA256]::HashData($SubjectPublicKeyInfo)).ToLowerInvariant()
}

function ConvertFrom-FeedPublicKeyPem {
    <#
    .SYNOPSIS
        One PEM 'PUBLIC KEY' (SubjectPublicKeyInfo) of an ECDSA P-256 key, leading whitespace of its lines ignored (the
        indentation of a C# raw string literal). Returns Pem, SubjectPublicKeyInfo and Sha256; throws for anything else,
        including a private key.
    #>
    param([Parameter(Mandatory)] [string] $Pem)
    $normalized = ((($Pem -replace "`r", '') -split "`n" | ForEach-Object { $_.Trim() } | Where-Object { $_ }) -join "`n")
    if ($normalized -cnotmatch '^-----BEGIN PUBLIC KEY-----\n(?<base64>[A-Za-z0-9+/=\n]+)\n-----END PUBLIC KEY-----$') {
        throw 'A trusted update feed key must be one PEM PUBLIC KEY (SubjectPublicKeyInfo).'
    }
    $spki = [Convert]::FromBase64String(($Matches.base64 -replace "`n", ''))
    $key = [System.Security.Cryptography.ECDsa]::Create()
    try {
        $read = 0
        try { $key.ImportSubjectPublicKeyInfo($spki, [ref] $read) }
        catch { throw 'A trusted update feed key must be an ECDSA P-256 public key.' }
        if ($read -ne $spki.Length -or $key.ExportParameters($false).Curve.Oid.Value -cne $script:FeedSignature.P256Oid) {
            throw 'A trusted update feed key must be an ECDSA P-256 public key.'
        }
    }
    finally { $key.Dispose() }
    [pscustomobject]@{ Pem = $normalized; SubjectPublicKeyInfo = $spki; Sha256 = Get-FeedKeyFingerprint $spki }
}

function Get-TrustedFeedKeys {
    <#
    .SYNOPSIS
        The trusted public keys of a list in UpdateFeedKeys.cs of the app (default: Production, the keys of the GitHub
        feed), parsed from the C# source text: the list is '<name> = [ ... ];' with one raw string literal PEM per key.
        Throws when the list is not found or contains anything but PEM literals, commas and // comments, so that a changed
        source never reads as "no keys" or "fewer keys" silently. Returns ConvertFrom-FeedPublicKeyPem objects.
    .DESCRIPTION
        Parsing the source keeps the app the single place of the keys (decision of T-181: constants in the binary, never
        read from a file); Get-AppLanguageCodes reads AppLanguages.cs the same way. The release list (Production) must be
        declared exactly once: of two declarations (#if DEBUG / #else) the script could not know which one the Release build
        compiles. Of the two declarations of the Test list (Debug: the test key, Release: none) the first is read.
    #>
    param([Parameter(Mandatory)] [string] $SourceText, [string] $ListName = $script:FeedSignature.KeysList)
    $declarations = [regex]::Matches($SourceText, "(?s)\bIReadOnlyList<string>\s+$([regex]::Escape($ListName))\s*=\s*\[(?<body>.*?)\];")
    if ($declarations.Count -eq 0) { throw "The list UpdateFeedKeys.$ListName ('IReadOnlyList<string> $ListName = [ ... ];') was not found in $($script:FeedSignature.KeysSource)." }
    if ($declarations.Count -gt 1 -and $ListName -ceq $script:FeedSignature.KeysList) { throw "UpdateFeedKeys.$ListName is declared $($declarations.Count) times in $($script:FeedSignature.KeysSource) (#if?); the release scripts cannot tell which one a Release build trusts." }
    $body = $declarations[0].Groups['body'].Value
    $literal = '(?s)"""(?<pem>.*?)"""'
    $keys = @(foreach ($match in [regex]::Matches($body, $literal)) { ConvertFrom-FeedPublicKeyPem $match.Groups['pem'].Value })
    $rest = [regex]::Replace([regex]::Replace($body, $literal, ''), '//[^\n]*', '')
    if ($rest -notmatch '^[\s,]*$') { throw "UpdateFeedKeys.$ListName in $($script:FeedSignature.KeysSource) has entries other than raw string PEM literals; the release scripts cannot read it." }
    $fingerprints = @($keys | ForEach-Object Sha256)
    if (@($fingerprints | Sort-Object -Unique).Count -ne $fingerprints.Count) { throw "UpdateFeedKeys.$ListName lists a key twice." }
    $keys
}

function Get-FeedSigningTrustProblems {
    <#
    .SYNOPSIS
        Pure check of a signing key against the keys the released app trusts: the list must not be empty (the app would
        accept no update at all, fail closed) and, given PublicKey (the SubjectPublicKeyInfo of the signing key) or
        PublicKeySha256 (its fingerprint, e.g. the key a build record names, T-197), must contain it. Returns problem
        messages.
    #>
    param(
        [Parameter(Mandatory)] [AllowEmptyCollection()] [object[]] $TrustedKeys,
        [byte[]] $PublicKey,
        [string] $PublicKeySha256,
        [string] $ListName = $script:FeedSignature.KeysList
    )
    $source = "$($script:FeedSignature.KeysSource) (UpdateFeedKeys.$ListName)"
    if ($TrustedKeys.Count -eq 0) {
        return @("$source trusts no key yet, so the app of this build would accept no signed update at all. Add the public key of the signing key there first (docs/release.md, 'Podpis feedu aktualizací'), or make a trial build that cannot be uploaded with -SkipFeedSignature.")
    }
    $fingerprint = if ($null -ne $PublicKey) { Get-FeedKeyFingerprint $PublicKey } else { $PublicKeySha256 }
    if (-not $fingerprint) { return @() }
    if (@($TrustedKeys | Where-Object Sha256 -CEQ $fingerprint).Count -eq 0) {
        return @("The signing key (public key SHA-256 $fingerprint) is not trusted by $source, which trusts $(@($TrustedKeys | ForEach-Object Sha256) -join ', '). The installed apps would refuse its signature: wrong key medium, or the public key was never added (docs/release.md).")
    }
    @()
}

function Read-FeedSigningKeyFile {
    <#
    .SYNOPSIS
        The text of the encrypted signing key at Path (offline media), checked to be one encrypted PKCS#8 PEM. An unencrypted
        private key is refused: it must never lie on a medium in clear. Never prints the content.
    #>
    param([Parameter(Mandatory)] [string] $Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { throw "The update feed signing key $Path does not exist. Is the key medium connected?" }
    $length = (Get-Item -LiteralPath $Path).Length
    if ($length -gt $script:FeedSignature.MaxKeyFileBytes) { throw "$Path ($length bytes) is no update feed signing key (an encrypted PKCS#8 PEM, docs/release.md)." }
    $text = [System.IO.File]::ReadAllText($Path)
    if ($text -cmatch '-----BEGIN (?:EC |RSA )?PRIVATE KEY-----') { throw "$Path is an unencrypted private key. The update feed signing key must be an encrypted PKCS#8 PEM ('ENCRYPTED PRIVATE KEY', docs/release.md); never keep it unencrypted." }
    if ([regex]::Matches($text, '-----BEGIN ENCRYPTED PRIVATE KEY-----').Count -ne 1) { throw "$Path is no update feed signing key: expected one encrypted PKCS#8 PEM ('ENCRYPTED PRIVATE KEY', docs/release.md)." }
    $text
}

function Read-FeedSigningKeyPassword {
    <#
    .SYNOPSIS
        Asks for the password of the signing key (SecureString, not echoed); throws in a non-interactive session. Purpose
        tells which of the two prompts of release-build.ps1 this is (check before the build, signing after it).
    #>
    param([Parameter(Mandatory)] [string] $Path, [string] $Purpose)
    $suffix = if ($Purpose) { " ($Purpose)" } else { '' }
    try { $password = Read-Host -AsSecureString -Prompt "Password of the update feed signing key $Path$suffix" }
    catch { throw "No password for the update feed signing key: this session is not interactive. Run the build in a terminal, or pass -FeedSigningKeyPassword (a SecureString)." }
    if ($null -eq $password -or $password.Length -eq 0) {
        if ($password) { $password.Dispose() }
        throw 'No password for the update feed signing key was entered.'
    }
    $password
}

function Invoke-WithSecureStringChars {
    <#
    .SYNOPSIS
        Runs Action with the characters of a SecureString in a char[] and zeroes both the char[] and the unmanaged copy
        afterwards, also on failure. The characters never become a .NET string.
    #>
    param([Parameter(Mandatory)] [System.Security.SecureString] $SecureString, [Parameter(Mandatory)] [scriptblock] $Action)
    $pointer = [IntPtr]::Zero
    $chars = [char[]]::new($SecureString.Length)
    try {
        $pointer = [System.Runtime.InteropServices.Marshal]::SecureStringToGlobalAllocUnicode($SecureString)
        [System.Runtime.InteropServices.Marshal]::Copy($pointer, $chars, 0, $chars.Length)
        & $Action $chars
    }
    finally {
        [Array]::Clear($chars)
        if ($pointer -ne [IntPtr]::Zero) { [System.Runtime.InteropServices.Marshal]::ZeroFreeGlobalAllocUnicode($pointer) }
    }
}

function Import-FeedSigningKey {
    <#
    .SYNOPSIS
        Decrypts the signing key (text of Read-FeedSigningKeyFile) with its password into an ECDsa object; the caller must
        dispose it as soon as it is not needed. Refuses a key that is not ECDSA P-256. Wrong password: a clear error that
        contains neither the password nor the key.
    #>
    param([Parameter(Mandatory)] [string] $EncryptedPem, [Parameter(Mandatory)] [System.Security.SecureString] $Password)
    $key = [System.Security.Cryptography.ECDsa]::Create()
    try {
        $imported = Invoke-WithSecureStringChars -SecureString $Password -Action {
            param([char[]] $Chars)
            try { $key.ImportFromEncryptedPem($EncryptedPem, $Chars); $true }
            catch { $false }
        }
        if (-not $imported) { throw 'The update feed signing key cannot be decrypted: wrong password, or the key file is damaged.' }
        if ($key.ExportParameters($false).Curve.Oid.Value -cne $script:FeedSignature.P256Oid) { throw 'The update feed signing key is not an ECDSA P-256 key.' }
        $result = $key
        $key = $null
        $result
    }
    finally {
        if ($key) { $key.Dispose() }
    }
}

function Unlock-FeedSigningKey {
    <#
    .SYNOPSIS
        Decrypts the signing key text (Read-FeedSigningKeyFile) with a copy of Password, or with a password asked for, and
        returns the ECDsa key; the caller disposes it. The password copy is disposed before the function returns, also on
        failure. A password asked for may be typed again after a wrong one (MaxAttempts in total); a given Password is
        tried once (a script cannot type it differently).
    #>
    param(
        [Parameter(Mandatory)] [string] $EncryptedPem,
        [Parameter(Mandatory)] [string] $KeyPath,
        [System.Security.SecureString] $Password,
        [string] $Purpose,
        [ValidateRange(1, 10)] [int] $MaxAttempts = 3
    )
    for ($attempt = 1; ; $attempt++) {
        $owned = if ($Password) { $Password.Copy() } else { Read-FeedSigningKeyPassword $KeyPath -Purpose $Purpose }
        try { return Import-FeedSigningKey -EncryptedPem $EncryptedPem -Password $owned }
        catch {
            if ($Password -or $attempt -ge $MaxAttempts) { throw }
            Write-Host "$_ Try again ($attempt of $MaxAttempts attempts failed)." -ForegroundColor Yellow
        }
        finally { $owned.Dispose() }
    }
}

function Confirm-FeedSigningKey {
    <#
    .SYNOPSIS
        The key check of release-build.ps1 before the long build (T-181, decision of question 17): the file at KeyPath is
        an encrypted PKCS#8 PEM, TrustedKeys (UpdateFeedKeys.Production) is not empty (checked before the password is asked
        for), the password decrypts the key and its public key is trusted. The key, its text and the password copy are
        dropped right here; returns only KeyPath and PublicKeySha256, which Invoke-FeedSigning needs after the build to
        read and check the key again.
    #>
    param(
        [Parameter(Mandatory)] [string] $KeyPath,
        [Parameter(Mandatory)] [AllowEmptyCollection()] [object[]] $TrustedKeys,
        [System.Security.SecureString] $Password
    )
    $encrypted = Read-FeedSigningKeyFile $KeyPath
    try {
        # An empty list is refused before the password is asked for: no key could be accepted.
        $problems = @(Get-FeedSigningTrustProblems -TrustedKeys $TrustedKeys)
        if ($problems.Count -gt 0) { throw ($problems -join ' ') }
        $key = Unlock-FeedSigningKey -EncryptedPem $encrypted -KeyPath $KeyPath -Password $Password -Purpose 'check before the build; asked again for signing at the end'
        try { $publicKey = $key.ExportSubjectPublicKeyInfo() }
        finally { $key.Dispose() }
    }
    finally { $encrypted = $null }
    $problems = @(Get-FeedSigningTrustProblems -TrustedKeys $TrustedKeys -PublicKey $publicKey)
    if ($problems.Count -gt 0) { throw ($problems -join ' ') }
    [pscustomobject]@{ KeyPath = $KeyPath; PublicKeySha256 = Get-FeedKeyFingerprint $publicKey }
}

function Wait-FeedSigningKeyFile {
    <#
    .SYNOPSIS
        Before signing (at the end of the build or with -SignOnly): returns once the key file at Path exists (key medium
        connected). While it is missing it asks to connect the medium and press Enter (or type 'abort'), so that a
        disconnected medium does not throw away the build; throws when the session is not interactive, the input ended, or
        the answer is 'abort'. The packages stay unsigned then and release-build.ps1 -SignOnly signs them later (T-197).
    #>
    param([Parameter(Mandatory)] [string] $Path)
    $unsigned = 'The packages are built, but the update feeds are not signed and this build cannot be uploaded yet. Connect the key medium and sign the finished build without building it again: pwsh scripts/release-build.ps1 -SignOnly (docs/release.md).'
    while (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        $answer = $null
        try { $answer = Read-Host -Prompt "The update feed signing key $Path is not there (key medium disconnected?). Connect the key medium and press Enter to try again, or type 'abort'" }
        catch { }
        if ($null -eq $answer) {
            throw "The update feed signing key $Path is not there for signing (key medium disconnected?) and this session is not interactive, so the script cannot wait for it. $unsigned"
        }
        if ($answer.Trim() -ieq 'abort') { throw "Signing aborted: the update feed signing key $Path is not there. $unsigned" }
    }
}

function Invoke-FeedSigning {
    <#
    .SYNOPSIS
        The signing step of release-build.ps1 after packaging (T-181, decision of question 17): waits for the key file at
        KeyPath (Wait-FeedSigningKeyFile), reads it again, asks for the password a second time (or copies Password),
        refuses a key whose public key is not ExpectedPublicKeySha256 (the key checked before the build), signs and
        verifies every feed (Add-UpdateFeedSignatures) and disposes the key. Returns the paths of the .sig files. Purpose
        is shown in the password prompt (release-build.ps1 -SignOnly asks only once, T-197).
    #>
    param(
        [Parameter(Mandatory)] [string] $KeyPath,
        [Parameter(Mandatory)] [string] $ExpectedPublicKeySha256,
        [Parameter(Mandatory)] [AllowEmptyCollection()] [object[]] $TrustedKeys,
        [Parameter(Mandatory)] [string] $DistDirectory,
        [Parameter(Mandatory)] [string[]] $Runtimes,
        [System.Security.SecureString] $Password,
        [string] $Purpose = 'second time: sign the update feeds'
    )
    Wait-FeedSigningKeyFile $KeyPath
    $encrypted = Read-FeedSigningKeyFile $KeyPath
    try { $key = Unlock-FeedSigningKey -EncryptedPem $encrypted -KeyPath $KeyPath -Password $Password -Purpose $Purpose }
    finally { $encrypted = $null }
    try {
        $fingerprint = Get-FeedKeyFingerprint $key.ExportSubjectPublicKeyInfo()
        if ($fingerprint -cne $ExpectedPublicKeySha256) {
            throw "The update feed signing key $KeyPath (public key SHA-256 $fingerprint) is not the key checked before the build (public key SHA-256 $ExpectedPublicKeySha256). Was the key medium or the key file swapped? Nothing was signed."
        }
        Add-UpdateFeedSignatures -Key $key -DistDirectory $DistDirectory -Runtimes $Runtimes -TrustedKeys $TrustedKeys
    }
    finally { $key.Dispose() }
}

function New-UpdateFeedSignature {
    <# .SYNOPSIS Signs a feed for a RID with the (decrypted) signing key; returns the base64 text of the .sig file (88 characters). #>
    param(
        [Parameter(Mandatory)] [System.Security.Cryptography.ECDsa] $Key,
        [Parameter(Mandatory)] [AllowEmptyCollection()] [byte[]] $Feed,
        [Parameter(Mandatory)] [string] $Runtime
    )
    $signature = $Key.SignData((Get-UpdateFeedSignedData -Feed $Feed -Runtime $Runtime), [System.Security.Cryptography.HashAlgorithmName]::SHA256,
        [System.Security.Cryptography.DSASignatureFormat]::IeeeP1363FixedFieldConcatenation)
    if ($signature.Length -ne $script:FeedSignature.SignatureLength) { throw "Unexpected signature length $($signature.Length); the signing key is not ECDSA P-256." }
    [Convert]::ToBase64String($signature)
}

function Test-UpdateFeedSignature {
    <#
    .SYNOPSIS
        True when SignatureFile (the bytes of releases.<rid>.json.sig) is a signature of one of TrustedKeys over Feed for
        the RID, by the rules of the app's UpdateFeedVerifier: at most 256 bytes, ASCII whitespace around one base64 line of
        exactly 64 signature bytes. Never throws for any content of Feed or SignatureFile.
    #>
    param(
        [Parameter(Mandatory)] [AllowEmptyCollection()] [byte[]] $Feed,
        [Parameter(Mandatory)] [string] $Runtime,
        [Parameter(Mandatory)] [AllowEmptyCollection()] [byte[]] $SignatureFile,
        [Parameter(Mandatory)] [AllowEmptyCollection()] [object[]] $TrustedKeys
    )
    if ($SignatureFile.Length -eq 0 -or $SignatureFile.Length -gt $script:FeedSignature.MaxSignatureBytes) { return $false }
    $text = [System.Text.Encoding]::ASCII.GetString($SignatureFile).Trim(' ', "`t", "`r", "`n")
    if ($text -cnotmatch '^[A-Za-z0-9+/]{86}==$') { return $false }
    $signature = [Convert]::FromBase64String($text)
    if ($signature.Length -ne $script:FeedSignature.SignatureLength) { return $false }
    $data = Get-UpdateFeedSignedData -Feed $Feed -Runtime $Runtime
    foreach ($trusted in $TrustedKeys) {
        $key = [System.Security.Cryptography.ECDsa]::Create()
        try {
            $read = 0
            $key.ImportSubjectPublicKeyInfo($trusted.SubjectPublicKeyInfo, [ref] $read)
            if ($key.VerifyData($data, $signature, [System.Security.Cryptography.HashAlgorithmName]::SHA256,
                    [System.Security.Cryptography.DSASignatureFormat]::IeeeP1363FixedFieldConcatenation)) { return $true }
        }
        catch { }
        finally { $key.Dispose() }
    }
    $false
}

function Add-UpdateFeedSignatures {
    <#
    .SYNOPSIS
        Signs releases.<rid>.json of every RID in DistDirectory into releases.<rid>.json.sig (base64 + LF), then reads the
        written file back and verifies it against TrustedKeys (the keys of the app) like the app will. Returns the paths of
        the .sig files. Throws when a feed is missing, a .sig already exists or the verification fails (the .sig is then
        deleted).
    #>
    param(
        [Parameter(Mandatory)] [System.Security.Cryptography.ECDsa] $Key,
        [Parameter(Mandatory)] [string] $DistDirectory,
        [Parameter(Mandatory)] [string[]] $Runtimes,
        [Parameter(Mandatory)] [AllowEmptyCollection()] [object[]] $TrustedKeys
    )
    foreach ($rid in $Runtimes) {
        $feedPath = Join-Path $DistDirectory (Get-UpdateFeedFileName $rid)
        $signaturePath = Join-Path $DistDirectory (Get-UpdateFeedSignatureFileName $rid)
        if (-not (Test-Path -LiteralPath $feedPath -PathType Leaf)) { throw "There is no update feed $(Split-Path -Leaf $feedPath) of $rid in $DistDirectory to sign." }
        if (Test-Path -LiteralPath $signaturePath) { throw "Release file already exists: $signaturePath" }
        $feed = [System.IO.File]::ReadAllBytes($feedPath)
        $signature = New-UpdateFeedSignature -Key $Key -Feed $feed -Runtime $rid
        [System.IO.File]::WriteAllText($signaturePath, "$signature`n", [System.Text.UTF8Encoding]::new($false))
        if (-not (Test-UpdateFeedSignature -Feed $feed -Runtime $rid -SignatureFile ([System.IO.File]::ReadAllBytes($signaturePath)) -TrustedKeys $TrustedKeys)) {
            Remove-Item -LiteralPath $signaturePath -Force
            throw "The signature of $(Split-Path -Leaf $feedPath) does not verify with the keys of $($script:FeedSignature.KeysSource); nothing was signed."
        }
        $signaturePath
    }
}

function New-UpdateFeedSigningKey {
    <#
    .SYNOPSIS
        Creates a new update feed key pair (docs/release.md, 'Podpis feedu aktualizací'): the private key as an encrypted
        PKCS#8 PEM (PBES2, PBKDF2-SHA256 with 600 000 iterations, AES-256-CBC) at Path, the public key (SubjectPublicKeyInfo
        PEM, not secret) at PublicKeyPath. Asks for the password twice unless Password is given; at least 16 characters.
        Never overwrites a file. Returns the paths, the public key PEM to put into UpdateFeedKeys.Production and its SHA-256.
    .EXAMPLE
        Import-Module ./scripts/ReleaseTools/ReleaseTools.psm1
        New-UpdateFeedSigningKey -Path /Volumes/LP-KEY/layerpeek-feed-key.pem -PublicKeyPath /Volumes/LP-KEY/layerpeek-feed-key.public.pem
    #>
    param(
        [Parameter(Mandatory)] [string] $Path,
        [Parameter(Mandatory)] [string] $PublicKeyPath,
        [System.Security.SecureString] $Password
    )
    foreach ($file in $Path, $PublicKeyPath) { if (Test-Path -LiteralPath $file) { throw "$file already exists; a key file is never overwritten." } }
    $owned = $null
    if (-not $Password) {
        $owned = Read-Host -AsSecureString -Prompt 'Password of the new update feed signing key'
        $again = Read-Host -AsSecureString -Prompt 'The same password again'
        try {
            $same = Invoke-WithSecureStringChars -SecureString $owned -Action {
                param([char[]] $First)
                Invoke-WithSecureStringChars -SecureString $again -Action {
                    param([char[]] $Second)
                    $equal = $First.Length -eq $Second.Length
                    for ($i = 0; $equal -and $i -lt $First.Length; $i++) { $equal = $First[$i] -ceq $Second[$i] }
                    $equal
                }
            }
        }
        finally { $again.Dispose() }
        if (-not $same) { $owned.Dispose(); throw 'The two passwords differ; no key was created.' }
        $Password = $owned
    }
    try {
        if ($Password.Length -lt $script:FeedSignature.MinPasswordLength) { throw "The password must have at least $($script:FeedSignature.MinPasswordLength) characters; no key was created." }
        $key = [System.Security.Cryptography.ECDsa]::Create([System.Security.Cryptography.ECCurve+NamedCurves]::nistP256)
        try {
            $pbe = [System.Security.Cryptography.PbeParameters]::new([System.Security.Cryptography.PbeEncryptionAlgorithm]::Aes256Cbc,
                [System.Security.Cryptography.HashAlgorithmName]::SHA256, $script:FeedSignature.KdfIterations)
            $encrypted = Invoke-WithSecureStringChars -SecureString $Password -Action { param([char[]] $Chars) $key.ExportEncryptedPkcs8PrivateKeyPem($Chars, $pbe) }
            $publicPem = $key.ExportSubjectPublicKeyInfoPem()
            $fingerprint = Get-FeedKeyFingerprint $key.ExportSubjectPublicKeyInfo()
        }
        finally { $key.Dispose() }
        $utf8 = [System.Text.UTF8Encoding]::new($false)
        [System.IO.File]::WriteAllText($Path, "$encrypted`n", $utf8)
        # Owner only where the file system supports it (not on FAT / exFAT media); the file is encrypted either way.
        if (-not $IsWindows) { try { [System.IO.File]::SetUnixFileMode($Path, [System.IO.UnixFileMode]'UserRead, UserWrite') } catch { } }
        [System.IO.File]::WriteAllText($PublicKeyPath, "$publicPem`n", $utf8)
        [pscustomobject]@{ Path = $Path; PublicKeyPath = $PublicKeyPath; PublicKeyPem = $publicPem; PublicKeySha256 = $fingerprint }
    }
    finally {
        if ($owned) { $owned.Dispose() }
    }
}

function Get-UploadBatches {
    <#
    .SYNOPSIS
        The order of an upload, one gh call per batch: first the packages and the feed signatures (releases.<rid>.json.sig,
        T-181), then the files that make an OS visible (Test-ReleaseMarkerFileName: checksum file and Velopack feed). So the
        signature is always uploaded before its feed, and no app sees a feed whose packages or signature are not there yet.
        Returns objects with Files (paths, in the given order); empty batches are left out.
    #>
    param([Parameter(Mandatory)] [AllowEmptyCollection()] [string[]] $Paths)
    $packages = @($Paths | Where-Object { -not (Test-ReleaseMarkerFileName (Split-Path -Leaf $_)) })
    $markers = @($Paths | Where-Object { Test-ReleaseMarkerFileName (Split-Path -Leaf $_) })
    foreach ($batch in @(, $packages) + @(, $markers)) {
        if ($batch.Count -gt 0) { [pscustomobject]@{ Files = [string[]] $batch } }
    }
}

# ---------------------------------------------------------------------------------------------------------------------
# FFmpeg source of a release (T-199, user decision 2026-11-11; docs/release.md "Zdrojový kód FFmpeg"): every release
# attaches ffmpeg-source-<version>-<os>.tar.xz, the exact source of the FFmpeg libraries of that OS with how they were
# built (https://ffmpeg.org/legal.html, checklist points 3-8). Both OSes build the same official release tarball
# (LayerPeekFFmpegSource* in build/FFmpeg.targets; Windows since T-202, before it the BtbN build); each build makes its
# own archive with the tarball, unchanged, and the build script of the OS that compiled it:
#   macos    build/macos/build-ffmpeg.sh (Xcode Command Line Tools, T-026)
#   windows  build/windows/build-ffmpeg.sh (win-x64: MSYS2 + MinGW-w64, T-202; win-arm64: llvm-mingw, T-225)
# One archive per OS covers all its RIDs (user decision 2026-11-12, T-225): Windows ships win-x64 and win-arm64 from the
# same tarball and script, the README names the configure line of each shipped build and the ARM64 toolchain.
# The tarball is verified against the pinned SHA-256 and kept in a cache next to the FFmpeg build cache
# (LayerPeek.Build/ffmpeg-source); the version embedded in the published libraries must match the pinned source.
# Nothing in the cache is ever deleted; a file with the wrong hash is replaced.
# ---------------------------------------------------------------------------------------------------------------------

function Get-FFmpegSourceFileName {
    <# .SYNOPSIS ffmpeg-source-<version>-<os>.tar.xz (the app links it from the About window, ThirdPartyLicenses.FFmpeg). #>
    param([Parameter(Mandatory)] [string] $Version, [Parameter(Mandatory)] [ValidateSet('windows', 'macos', 'linux')] [string] $Os)
    "ffmpeg-source-$Version-$Os.tar.xz"
}

function Get-FFmpegSourceNotice {
    <#
    .SYNOPSIS
        Pure: the FFmpeg sentence of the release notes (ffmpeg.org/legal.html checklist point 9, decided 2026-11-12),
        linking the FFmpeg source archives of every OS of the release (Os, default the OS every release has,
        Get-ExpectedReleaseOs: Windows and macOS, Linux from its first release) in the release of Repository (T-199).
    .DESCRIPTION
        LGPLv3 or later, not the LGPLv2.1 of the template: both FFmpeg builds use --enable-version3.
    #>
    param([Parameter(Mandatory)] [string] $Repository, [Parameter(Mandatory)] [string] $Version, [string[]] $Os = @(Get-ExpectedReleaseOs))
    $base = "https://github.com/$Repository/releases/download/v$Version"
    $links = foreach ($os in @(@('Windows', 'windows'), @('macOS', 'macos'), @('Linux', 'linux') | Where-Object { $Os -ccontains $_[1] })) {
        $name = Get-FFmpegSourceFileName -Version $Version -Os $os[1]
        "$($os[0]) [``$name``]($base/$name)"
    }
    "This software uses code of [FFmpeg](https://ffmpeg.org/) licensed under the LGPLv3 or later and its source can be downloaded here: $($links -join ', ')."
}

function Get-ReleaseNotes {
    <#
    .SYNOPSIS
        Pure: the text of a new GitHub release, the CHANGELOG.md section followed by the FFmpeg sentence
        (Get-FFmpegSourceNotice). Only the GitHub release gets the sentence; the Velopack package keeps the plain section.
    #>
    param([Parameter(Mandatory)] [string] $ChangelogSection, [Parameter(Mandatory)] [string] $Repository, [Parameter(Mandatory)] [string] $Version)
    "$ChangelogSection`n`n---`n`n$(Get-FFmpegSourceNotice -Repository $Repository -Version $Version)"
}

function Get-FFmpegSourceCacheDirectory {
    <# .SYNOPSIS The cache of the FFmpeg source inputs, next to the FFmpeg build cache of build/FFmpeg.targets. #>
    if ($IsWindows) { return Join-Path $env:LOCALAPPDATA 'LayerPeek.Build' 'ffmpeg-source' }
    if ($IsMacOS) { return Join-Path $HOME 'Library' 'Caches' 'LayerPeek.Build' 'ffmpeg-source' }
    if ($IsLinux) {
        # As build/FFmpeg.targets: $XDG_CACHE_HOME when absolute, else ~/.cache.
        $cache = $env:XDG_CACHE_HOME
        if (-not $cache -or -not [System.IO.Path]::IsPathFullyQualified($cache)) { $cache = Join-Path $HOME '.cache' }
        return Join-Path $cache 'LayerPeek.Build' 'ffmpeg-source'
    }
    throw 'The FFmpeg source is packed on Windows, macOS and Linux only.'
}

function Get-FFmpegSourcePins {
    <#
    .SYNOPSIS
        Pure: the pinned FFmpeg source of an OS from the text of build/FFmpeg.targets, checked for consistency; throws
        with every problem. Both OSes build the same official tarball (T-202); they differ in the build script.
    .OUTPUTS
        Os, Rids (the runtime identifiers the script builds: windows win-x64 and win-arm64, macos osx-arm64, linux
        linux-x64), Version (the
        FFmpeg version the libraries report, e.g. '9.0.2'), Inputs (one Kind 'download' input with Name, Url and Sha256),
        BuildScript (the build script of the OS, relative to the repository) and LlvmMingw (windows: the pinned toolchain
        of the win-arm64 cross build with Url, Sha256 and Folder, T-225; macos and linux: $null).
    #>
    param([Parameter(Mandatory)] [string] $TargetsText, [Parameter(Mandatory)] [ValidateSet('windows', 'macos', 'linux')] [string] $Os)
    $problems = [System.Collections.Generic.List[string]]::new()
    $value = {
        param([string] $Name, [string] $Pattern)
        $found = @([regex]::Matches($TargetsText, "<$Name>([^<]*)</$Name>"))
        if ($found.Count -ne 1) { $problems.Add("build/FFmpeg.targets must contain <$Name> exactly once (found $($found.Count))."); return $null }
        $text = $found[0].Groups[1].Value.Trim()
        if ($text -cnotmatch $Pattern) { $problems.Add("<$Name> in build/FFmpeg.targets is '$text', expected $Pattern."); return $null }
        $text
    }
    $folder = & $value 'LayerPeekFFmpegSourceFolder' '^ffmpeg-\d+\.\d+(\.\d+)*$'
    $url = & $value 'LayerPeekFFmpegSourceUrl' '^https://ffmpeg\.org/releases/ffmpeg-[0-9.]+\.tar\.xz$'
    $hash = & $value 'LayerPeekFFmpegSourceSha256' '^[0-9a-f]{64}$'
    if ($folder -and $url -and -not $url.EndsWith("/$folder.tar.xz", [StringComparison]::Ordinal)) {
        $problems.Add("LayerPeekFFmpegSourceUrl ($url) is not the tarball of LayerPeekFFmpegSourceFolder ($folder).")
    }
    $llvmMingw = $null
    if ($Os -eq 'windows') {
        $llvmFolder = & $value 'LayerPeekLlvmMingwFolder' '^llvm-mingw-\d{8}-ucrt-x86_64$'
        $llvmUrl = & $value 'LayerPeekLlvmMingwUrl' '^https://github\.com/mstorsjo/llvm-mingw/releases/download/\d{8}/llvm-mingw-\d{8}-ucrt-x86_64\.zip$'
        $llvmHash = & $value 'LayerPeekLlvmMingwSha256' '^[0-9a-f]{64}$'
        if ($llvmFolder -and $llvmUrl -and -not $llvmUrl.EndsWith("/$llvmFolder.zip", [StringComparison]::Ordinal)) {
            $problems.Add("LayerPeekLlvmMingwUrl ($llvmUrl) is not the zip of LayerPeekLlvmMingwFolder ($llvmFolder).")
        }
        $llvmMingw = [pscustomobject]@{ Url = $llvmUrl; Sha256 = $llvmHash; Folder = $llvmFolder }
    }
    if ($problems.Count -gt 0) { throw ($problems -join ' ') }
    [pscustomobject]@{
        Os          = $Os
        Rids        = @{ windows = @('win-x64', 'win-arm64'); macos = @('osx-arm64'); linux = @('linux-x64') }[$Os]
        Version     = $folder.Substring('ffmpeg-'.Length)
        Inputs      = @([pscustomobject]@{ Kind = 'download'; Name = "$folder.tar.xz"; Url = $url; Sha256 = $hash })
        BuildScript = "build/$Os/build-ffmpeg.sh"
        LlvmMingw   = $llvmMingw
    }
}

function Invoke-FFmpegSourceDownload {
    <# .SYNOPSIS Downloads a file (read-only HTTPS GET, with retries); the only network access of a 'download' input. #>
    param([Parameter(Mandatory)] [string] $Uri, [Parameter(Mandatory)] [string] $OutFile)
    Invoke-WebRequest -Uri $Uri -OutFile $OutFile -MaximumRetryCount 3 -RetryIntervalSec 2
}

function Save-FFmpegSourceInput {
    <#
    .SYNOPSIS
        The verified file of one input of Get-FFmpegSourcePins in CacheDirectory: a cached file with the pinned SHA-256 is
        used as it is (nothing is downloaded); otherwise the input is downloaded into a work folder of the cache, verified
        and moved into place (replacing a cached file with the wrong hash). Returns its path.
    #>
    param([Parameter(Mandatory)] $SourceInput, [Parameter(Mandatory)] [string] $CacheDirectory)
    if ($SourceInput.Kind -cne 'download') { throw "Unsupported FFmpeg source input kind '$($SourceInput.Kind)' (only 'download')." }
    $target = Join-Path $CacheDirectory $SourceInput.Name
    if (Test-Path -LiteralPath $target -PathType Leaf) {
        if ((Get-FileSha256 $target) -ceq $SourceInput.Sha256) {
            Write-Host "$($SourceInput.Name): verified in the cache $CacheDirectory"
            return $target
        }
        Write-Host "$($SourceInput.Name) in the cache $CacheDirectory has another SHA-256; fetching it again." -ForegroundColor Yellow
    }
    $work = Join-Path $CacheDirectory "tmp-$([guid]::NewGuid().ToString('N'))"
    $null = New-Item -ItemType Directory -Path $work -Force
    try {
        $file = Join-Path $work $SourceInput.Name
        Write-Host "==> Downloading $($SourceInput.Url)" -ForegroundColor Cyan
        Invoke-FFmpegSourceDownload -Uri $SourceInput.Url -OutFile $file
        if (-not (Test-Path -LiteralPath $file -PathType Leaf)) { throw "$($SourceInput.Name) was not created." }
        $actual = Get-FileSha256 $file
        if ($actual -cne $SourceInput.Sha256) {
            throw "$($SourceInput.Name) ($($SourceInput.Url)) has SHA-256 $actual, build/FFmpeg.targets pins $($SourceInput.Sha256). It was discarded."
        }
        Move-Item -LiteralPath $file -Destination $target -Force
        Write-Host "$($SourceInput.Name): verified (SHA-256 $actual) and cached in $CacheDirectory"
    }
    finally {
        Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
    }
    $target
}

function Get-FFmpegSourceInputs {
    <#
    .SYNOPSIS
        The pinned FFmpeg source of an OS (Get-FFmpegSourcePins of build/FFmpeg.targets) with the verified file of every
        input (Save-FFmpegSourceInput). Called before the long build, so that a missing source fails the release early.
    .OUTPUTS
        Pins and Files (the paths, in the order of Pins.Inputs).
    #>
    param(
        [Parameter(Mandatory)] [string] $RepoRoot,
        [Parameter(Mandatory)] [ValidateSet('windows', 'macos', 'linux')] [string] $Os,
        [string] $CacheDirectory = (Get-FFmpegSourceCacheDirectory)
    )
    $pins = Get-FFmpegSourcePins -TargetsText ([System.IO.File]::ReadAllText((Join-Path $RepoRoot 'build' 'FFmpeg.targets'))) -Os $Os
    $null = New-Item -ItemType Directory -Path $CacheDirectory -Force
    $files = @(foreach ($sourceInput in $pins.Inputs) { Save-FFmpegSourceInput -SourceInput $sourceInput -CacheDirectory $CacheDirectory })
    [pscustomobject]@{ Pins = $pins; Files = $files }
}

function Get-FFmpegLibraryFacts {
    <#
    .SYNOPSIS
        Pure: what an FFmpeg library (avcodec) says about itself in its bytes: Version ('FFmpeg version <v>' of the
        library) and Configuration (the configure line it was built with, the installation prefix replaced by <prefix>:
        it names a folder of the build machine). $null for what is not found.
    #>
    param([Parameter(Mandatory)] [byte[]] $Bytes)
    $text = [System.Text.Encoding]::Latin1.GetString($Bytes)
    $version = [regex]::Match($text, 'FFmpeg version ([\x21-\x7e]+)\x00')
    $configuration = [regex]::Match($text, "--prefix=[\x20-\x7e]*(?=\x00)")
    [pscustomobject]@{
        Version       = $version.Success ? $version.Groups[1].Value : $null
        Configuration = $configuration.Success ? ($configuration.Value -replace "^--prefix=('[^']*'|\S+)", '--prefix=<prefix>') : $null
    }
}

function Get-FFmpegLibraryVersionProblems {
    <#
    .SYNOPSIS
        Pure: the published library must be built from the pinned source: exactly the version of the tarball (both OS).
    #>
    param([Parameter(Mandatory)] $Pins, [AllowNull()] [AllowEmptyString()] [string] $LibraryVersion, [Parameter(Mandatory)] [string] $LibraryName)
    if (-not $LibraryVersion) { return @("$LibraryName names no FFmpeg version; it cannot be matched with the pinned source.") }
    if ($LibraryVersion -cne $Pins.Version) {
        return @("$LibraryName is FFmpeg $LibraryVersion, but the pinned source in build/FFmpeg.targets is $($Pins.Version): the published libraries and the attached source would differ.")
    }
    @()
}

function Get-FFmpegSourceReadme {
    <#
    .SYNOPSIS
        Pure: README.txt of the FFmpeg source archive (what it contains, where it comes from, how it was built).
    .PARAMETER Builds
        The shipped builds, in order: objects with Rid, LibraryName (the avcodec library the line was read from) and
        Configuration (its configure line). All of the same FFmpeg version, LibraryVersion.
    #>
    param(
        [Parameter(Mandatory)] $Pins,
        [Parameter(Mandatory)] [string] $AppVersion,
        [Parameter(Mandatory)] [object[]] $Builds,
        [Parameter(Mandatory)] [string] $LibraryVersion
    )
    $rids = @($Builds | ForEach-Object Rid)
    $platform = "$(@{ windows = 'Windows'; macos = 'macOS'; linux = 'Linux' }[$Pins.Os]) ($($rids -join ', '))"
    $lines = [System.Collections.Generic.List[string]]::new()
    $lines.Add("FFmpeg source code of LayerPeek $AppVersion for $platform")
    $lines.Add('')
    $lines.Add('LayerPeek uses libraries from the FFmpeg project (https://ffmpeg.org/) under the GNU Lesser General Public')
    $lines.Add('License version 3 or later (LGPL). This archive contains the source code these libraries were built from and')
    $lines.Add('how they were built. FFmpeg itself was not modified, so there is no changes.diff (it would be empty).')
    $lines.Add('')
    $lines.Add("FFmpeg version of the shipped libraries: $LibraryVersion")
    $lines.Add('')
    $lines.Add('Files')
    $lines.Add('-----')
    $tarball = $Pins.Inputs[0]
    $lines.Add("$($tarball.Name)")
    $lines.Add("    The official FFmpeg source release, unchanged: $($tarball.Url)")
    $lines.Add("    (signature: $($tarball.Url).asc)")
    $lines.Add("    SHA-256: $($tarball.Sha256)")
    $lines.Add('build-ffmpeg.sh')
    $lines.Add("    The script that built the libraries ($($Pins.BuildScript) of LayerPeek, tag v$AppVersion,")
    if ($Pins.Os -eq 'macos') {
        $lines.Add('    https://github.com/pfoltynek/LayerPeek). It extracts the tarball, runs configure with the line below,')
        $lines.Add('    make and make install with the Xcode Command Line Tools in a clean environment, and keeps libavformat,')
        $lines.Add('    libavcodec, libavutil and libswscale. To build them again:')
        $lines.Add("        bash build-ffmpeg.sh $($tarball.Name) ffmpeg-$($Pins.Version) <work folder> <output folder>")
    }
    elseif ($Pins.Os -eq 'linux') {
        $lines.Add('    https://github.com/pfoltynek/LayerPeek). It extracts the tarball, runs configure with the line below,')
        $lines.Add('    make and make install with clang and nasm in a clean environment (in the Ubuntu 24.04 build container of')
        $lines.Add('    LayerPeek, build/linux/Containerfile), and keeps libavformat.so.63, libavcodec.so.63, libavutil.so.61 and')
        $lines.Add('    libswscale.so.10 (each with the RPATH $ORIGIN). To build them again:')
        $lines.Add("        bash build-ffmpeg.sh $($tarball.Name) ffmpeg-$($Pins.Version) <work folder> <output folder>")
    }
    else {
        $lines.Add('    https://github.com/pfoltynek/LayerPeek). It extracts the tarball, runs configure with the line of its RID below,')
        $lines.Add('    make and make install in a clean environment, and keeps avformat-63.dll, avcodec-63.dll, avutil-61.dll')
        $lines.Add('    and swscale-10.dll. The compiler runtime and the MinGW-w64 runtime with winpthreads are linked statically')
        $lines.Add('    (their notices are in the licences window of LayerPeek).')
        if ($rids -contains 'win-x64') {
            $lines.Add('    win-x64: built with MSYS2 and MinGW-w64 (packages make, diffutils, mingw-w64-x86_64-gcc and')
            $lines.Add('    mingw-w64-x86_64-nasm). To build them again, in an MSYS2 shell:')
            $lines.Add("        bash build-ffmpeg.sh win-x64 $($tarball.Name) ffmpeg-$($Pins.Version) <work folder> <output folder>")
        }
        if ($rids -contains 'win-arm64') {
            $lines.Add('    win-arm64: cross-compiled on Windows x64 with llvm-mingw, run from an MSYS2 shell (packages make and')
            $lines.Add('    diffutils). The toolchain is the release zip')
            $lines.Add("        llvm-mingw: $($Pins.LlvmMingw.Url)")
            $lines.Add("        SHA-256: $($Pins.LlvmMingw.Sha256)")
            $lines.Add('    extracted into a folder. To build them again, in an MSYS2 shell:')
            $lines.Add("        bash build-ffmpeg.sh win-arm64 $($tarball.Name) ffmpeg-$($Pins.Version) <work folder> <output folder> <llvm-mingw folder>")
            $lines.Add("    (<llvm-mingw folder>: the extracted $($Pins.LlvmMingw.Folder) with its bin folder).")
        }
    }
    $lines.Add('README.txt')
    $lines.Add('    This file.')
    foreach ($build in $Builds) {
        $lines.Add('')
        $lines.Add("Configure line of the shipped $($build.Rid) libraries (read from $($build.LibraryName); the installation prefix replaced by <prefix>):")
        $lines.Add("    $($build.Configuration)")
    }
    $lines.Add('')
    $lines.Add('The license texts of FFmpeg are in its source (COPYING.LGPLv3, LICENSE.md). LayerPeek itself is licensed under')
    $lines.Add('the GPL-3.0-only: https://github.com/pfoltynek/LayerPeek')
    ($lines -join "`n") + "`n"
}

function Get-FFmpegPublishedLibrary {
    <# .SYNOPSIS The avcodec library of a publish folder (avcodec-<n>.dll / libavcodec.<n>.dylib / libavcodec.so.<n>); throws unless there is exactly one. #>
    param([Parameter(Mandatory)] [string] $PublishDirectory, [Parameter(Mandatory)] [ValidateSet('windows', 'macos', 'linux')] [string] $Os)
    $pattern = @{ windows = '^avcodec-\d+\.dll$'; macos = '^libavcodec\.\d+\.dylib$'; linux = '^libavcodec\.so\.\d+$' }[$Os]
    $found = @(Get-ChildItem -LiteralPath $PublishDirectory -File | Where-Object { $_.Name -cmatch $pattern })
    if ($found.Count -ne 1) { throw "Expected exactly one FFmpeg avcodec library in $PublishDirectory, found $($found.Count) (build/FFmpeg.targets)." }
    $found[0].FullName
}

function New-FFmpegSourceArchive {
    <#
    .SYNOPSIS
        Packs the FFmpeg source of a release: <Destination> (ffmpeg-source-<version>-<os>.tar.xz) with one top folder of
        the same name holding the verified tarball, the build script of the OS and README.txt. One archive covers every
        RID of the OS in the release (PublishDirectories, RID -> publish folder, in order; Windows: win-x64 and
        win-arm64, T-225): the library of each publish folder must report the version of the pinned source, and the
        README names the configure line of each. The archive is listed afterwards and must hold exactly these files.
        WorkDirectory (must not exist) holds the copies while packing and is deleted afterwards. Returns Destination.
    #>
    param(
        [Parameter(Mandatory)] $Source,
        [Parameter(Mandatory)] [System.Collections.IDictionary] $PublishDirectories,
        [Parameter(Mandatory)] [string] $AppVersion,
        [Parameter(Mandatory)] [string] $Destination,
        [Parameter(Mandatory)] [string] $WorkDirectory,
        [Parameter(Mandatory)] [string] $RepoRoot
    )
    if (Test-Path -LiteralPath $Destination) { throw "Archive already exists: $Destination" }
    if (Test-Path -LiteralPath $WorkDirectory) { throw "Work folder already exists: $WorkDirectory" }
    $pins = $Source.Pins
    if ($PublishDirectories.Count -eq 0) { throw "No publish folder for the FFmpeg source of $($pins.Os)." }
    $foreign = @($PublishDirectories.Keys | Where-Object { $pins.Rids -cnotcontains $_ })
    if ($foreign.Count -gt 0) { throw "The FFmpeg source of $($pins.Os) covers $($pins.Rids -join ', '), not $($foreign -join ', ')." }
    $problems = @()
    $builds = @(foreach ($rid in $PublishDirectories.Keys) {
            $library = Get-FFmpegPublishedLibrary -PublishDirectory $PublishDirectories[$rid] -Os $pins.Os
            $libraryName = Split-Path -Leaf $library
            $facts = Get-FFmpegLibraryFacts -Bytes ([System.IO.File]::ReadAllBytes($library))
            $problems += @(Get-FFmpegLibraryVersionProblems -Pins $pins -LibraryVersion $facts.Version -LibraryName $libraryName | ForEach-Object { "${rid}: $_" })
            if (-not $facts.Configuration) { $problems += "${rid}: $libraryName names no configure line (--prefix=...)." }
            [pscustomobject]@{ Rid = $rid; LibraryName = $libraryName; Configuration = $facts.Configuration }
        })
    if ($problems.Count -gt 0) { throw ($problems -join ' ') }

    $name = [System.IO.Path]::GetFileName($Destination)
    if (-not $name.EndsWith('.tar.xz', [StringComparison]::Ordinal)) { throw "Unsupported archive type: $Destination" }
    $top = $name.Substring(0, $name.Length - '.tar.xz'.Length)
    $work = $WorkDirectory
    $folder = Join-Path $work $top
    $null = New-Item -ItemType Directory -Path $folder
    try {
        $entries = [System.Collections.Generic.List[string]]::new()
        foreach ($file in $Source.Files) {
            Copy-Item -LiteralPath $file -Destination $folder
            $entries.Add("$top/$(Split-Path -Leaf $file)")
        }
        Copy-Item -LiteralPath (Join-Path $RepoRoot $pins.BuildScript) -Destination $folder
        $entries.Add("$top/$(Split-Path -Leaf $pins.BuildScript)")
        $readme = Get-FFmpegSourceReadme -Pins $pins -AppVersion $AppVersion -Builds $builds -LibraryVersion $pins.Version
        [System.IO.File]::WriteAllText((Join-Path $folder 'README.txt'), $readme, [System.Text.UTF8Encoding]::new($false))
        $entries.Add("$top/README.txt")

        # As New-ReleaseArchive: no AppleDouble entries or extended attributes of macOS in the archive.
        [string[]] $macArguments = if ($IsMacOS) { @('--no-mac-metadata') } else { @() }
        $savedCopyFile = $env:COPYFILE_DISABLE
        if ($IsMacOS) { $env:COPYFILE_DISABLE = '1' }
        try {
            Write-Host "==> Packing $name (xz)" -ForegroundColor Cyan
            & (Get-TarCommand) @macArguments -cJf $Destination -C $work $top
            if ($LASTEXITCODE -ne 0) { throw "tar failed with exit code $LASTEXITCODE (does this tar write xz? docs/prerequisites.md)." }
        }
        finally { if ($IsMacOS) { $env:COPYFILE_DISABLE = $savedCopyFile } }
        $listed = @(& (Get-TarCommand) -tJf $Destination | ForEach-Object { "$_".TrimEnd('/') } | Where-Object { $_ -cne $top })
        if ($LASTEXITCODE -ne 0) { throw "tar could not list $Destination (exit code $LASTEXITCODE)." }
        $expected = @($entries | Sort-Object -CaseSensitive)
        if ((@($listed | Sort-Object -CaseSensitive) -join "`n") -cne ($expected -join "`n")) {
            Remove-Item -LiteralPath $Destination -Force -ErrorAction SilentlyContinue
            throw "$name holds $($listed -join ', ') instead of $($expected -join ', ')."
        }
    }
    finally {
        Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
    }
    $Destination
}

# Velopack packaging (T-017, docs/velopack.md point 12). Fixed by the user: package id, title and AppUserModelID
# 'LayerPeek', Start menu shortcut only, one channel per RID, no deltas yet, no Portable.zip (the archive step makes the .zip).
# macOS (T-058, decision Q9 a): vpk packs the finished LayerPeek.app of the 'app' step and signs it ad hoc with the hardened
# runtime and build/macos/LayerPeek.entitlements; its Portable.zip is the source of the .dmg and the .tar.gz, the .pkg is
# never made (--noInst, decided 2026-10-29).
$script:Velopack = [pscustomobject]@{
    PackId    = 'LayerPeek'
    Title     = 'LayerPeek'
    Aumid     = 'LayerPeek'
    Authors   = 'Petr Foltýnek'
    MainExe   = 'LayerPeek.exe'
    Shortcuts = 'StartMenuRoot'
    Icon      = 'src/LayerPeek.App/Assets/AppIcon/app-icon.ico'
}

function Get-VelopackSettings {
    <# .SYNOPSIS The fixed values of the Velopack packaging step. #>
    $script:Velopack
}

function Get-VelopackSetupFileName {
    <# .SYNOPSIS The installer in dist: LayerPeek-<version>-<rid>-Setup.exe (named like the archive of the RID). #>
    param([Parameter(Mandatory)] [string] $Version, [Parameter(Mandatory)] [string] $Runtime)
    "LayerPeek-$Version-$Runtime-Setup.exe"
}

function Get-VelopackOutputMap {
    <#
    .SYNOPSIS
        The files vpk pack writes for one RID (channel = RID) that go into dist, and their names there: the feed files and the
        package keep Velopack's names (the update client looks them up by these names), only Setup.exe (Windows) is renamed.
        Ordered dictionary vpk name -> dist name. macOS (T-058) has no installer: the feed and the package only.
    #>
    param([Parameter(Mandatory)] [string] $Version, [Parameter(Mandatory)] [string] $Runtime)
    $id = $script:Velopack.PackId
    $map = [ordered]@{
        "$id-$Version-$Runtime-full.nupkg" = "$id-$Version-$Runtime-full.nupkg"
        "releases.$Runtime.json"           = "releases.$Runtime.json"
        "assets.$Runtime.json"             = "assets.$Runtime.json"
        "RELEASES-$Runtime"                = "RELEASES-$Runtime"
    }
    if ((Get-RuntimeOs $Runtime) -eq 'windows') { $map["$id-$Runtime-Setup.exe"] = Get-VelopackSetupFileName -Version $Version -Runtime $Runtime }
    # Linux (T-266): the AppImage, what users download, renamed per version like the archives of the other OS.
    if ((Get-RuntimeOs $Runtime) -eq 'linux') { $map["$id-$Runtime.AppImage"] = Get-LinuxAppImageFileName -Version $Version -Runtime $Runtime }
    $map
}

function Get-LinuxAppImageFileName {
    <# .SYNOPSIS The AppImage in dist: LayerPeek-<version>-<rid>.AppImage (T-266). #>
    param([Parameter(Mandatory)] [string] $Version, [Parameter(Mandatory)] [string] $Runtime)
    "LayerPeek-$Version-$Runtime.AppImage"
}

function Get-LinuxAppImagePackArguments {
    <#
    .SYNOPSIS
        Pure (T-266): the arguments of build/linux/container.sh that pack the AppImage of a RID in the build container
        (build/linux/pack-appimage.sh: LayerPeek.AppDir from the publish folder the container built, vpk pack with the
        channel = RID, no deltas) into artifacts/release/<version>/velopack-<rid>, exported back into the working copy.
        The release notes go in as base64 (the container sees only the files git knows).
    #>
    param([Parameter(Mandatory)] [string] $Version, [Parameter(Mandatory)] [string] $Runtime, [Parameter(Mandatory)] [AllowEmptyString()] [string] $ReleaseNotes)
    $v = $script:Velopack
    $folder = "artifacts/release/$Version/velopack-$Runtime"
    $notes = [Convert]::ToBase64String([System.Text.UTF8Encoding]::new($false).GetBytes($ReleaseNotes))
    @('--export', $folder, '--', 'bash', '-c', "rm -rf '$folder' && bash build/linux/pack-appimage.sh `"`$@`"", 'pack-appimage',
        $Version, $Runtime, "artifacts/release/$Version/publish/$Runtime", $folder, $notes, $v.Title, $v.Authors)
}

# The files of build/linux/appimage that build/linux/pack-appimage.sh puts into LayerPeek.AppDir (T-266) and the sizes of the
# PNG icons of build/linux/render-icons.sh; Get-LinuxAppDirProblems checks the AppImage against them.
$script:LinuxAppImage = [pscustomobject]@{
    Assets       = 'build/linux/appimage'
    DesktopFiles = @('LayerPeek.desktop', 'LayerPeek.MiniPreview.desktop')
    IconSizes    = @(16, 24, 32, 48, 64, 128, 256, 512)
}

function Get-LinuxAppDirProblems {
    <#
    .SYNOPSIS
        Problems of the AppDir inside an AppImage (T-266; empty = fine), given the folder it was extracted to
        (Expand-LinuxAppImage): the executable, the updater UpdateNix and the manifest sq.version in usr/bin (Velopack's
        Linux locator), the manifest naming the package, version and channel of this build, no debug symbols, AppRun, the
        .desktop files exactly as in build/linux/appimage (LayerPeek.desktop also at the root, the only one there) and every
        icon of the hicolor theme.
    #>
    param(
        [Parameter(Mandatory)] [string] $AppDir,
        [Parameter(Mandatory)] [string] $Version,
        [Parameter(Mandatory)] [string] $Runtime,
        [Parameter(Mandatory)] [string] $RepoRoot
    )
    $bin = Join-Path $AppDir 'usr' 'bin'
    foreach ($name in 'LayerPeek', 'UpdateNix', 'sq.version') {
        if (-not (Test-Path -LiteralPath (Join-Path $bin $name) -PathType Leaf)) { "The AppImage has no usr/bin/$name." }
    }
    foreach ($name in 'AppRun', 'LayerPeek.png', 'LayerPeek.desktop') {
        if (-not (Test-Path -LiteralPath (Join-Path $AppDir $name))) { "The AppImage has no $name at its root." }
    }
    $rootDesktop = @(Get-ChildItem -LiteralPath $AppDir -Filter '*.desktop' -File -Force -ErrorAction SilentlyContinue | ForEach-Object Name)
    if ($rootDesktop.Count -gt 1) { "The AppImage has $($rootDesktop.Count) .desktop files at its root ($($rootDesktop -join ', ')); AppRun needs exactly one." }
    $symbols = @(Get-ChildItem -LiteralPath $AppDir -Recurse -File -Force | Where-Object { $_.Name -like '*.pdb' -or $_.Name -like '*.dbg' } | ForEach-Object Name)
    if ($symbols.Count -gt 0) { "The AppImage holds debug symbols: $($symbols -join ', ')." }
    $assets = Join-Path $RepoRoot $script:LinuxAppImage.Assets
    foreach ($name in $script:LinuxAppImage.DesktopFiles) {
        $expected = [System.IO.File]::ReadAllText((Join-Path $assets $name))
        $places = @(Join-Path $AppDir 'usr' 'share' 'applications' $name)
        if ($name -ceq 'LayerPeek.desktop') { $places += Join-Path $AppDir $name }
        foreach ($place in $places) {
            if (-not (Test-Path -LiteralPath $place -PathType Leaf)) { "The AppImage has no $([System.IO.Path]::GetRelativePath($AppDir, $place))."; continue }
            if ([System.IO.File]::ReadAllText($place) -cne $expected) { "$([System.IO.Path]::GetRelativePath($AppDir, $place)) differs from $($script:LinuxAppImage.Assets)/$name." }
        }
    }
    $icons = Join-Path $AppDir 'usr' 'share' 'icons' 'hicolor'
    foreach ($size in $script:LinuxAppImage.IconSizes) {
        if (-not (Test-Path -LiteralPath (Join-Path $icons "${size}x$size" 'apps' 'LayerPeek.png') -PathType Leaf)) { "The AppImage has no icon of $size px (usr/share/icons/hicolor/${size}x$size/apps/LayerPeek.png)." }
    }
    if (-not (Test-Path -LiteralPath (Join-Path $icons 'scalable' 'apps' 'LayerPeek.svg') -PathType Leaf)) { 'The AppImage has no scalable icon (usr/share/icons/hicolor/scalable/apps/LayerPeek.svg).' }
    $manifest = Join-Path $bin 'sq.version'
    if (Test-Path -LiteralPath $manifest -PathType Leaf) {
        [xml] $nuspec = Get-Content -LiteralPath $manifest -Raw
        $metadata = $nuspec.package.metadata
        $expected = [ordered]@{ id = $script:Velopack.PackId; version = $Version; channel = $Runtime; mainExe = 'usr/bin/LayerPeek' }
        foreach ($key in $expected.Keys) {
            $actual = "$($metadata.$key)"
            if ($actual -cne $expected[$key]) { "usr/bin/sq.version has $key '$actual', expected '$($expected[$key])'." }
        }
    }
}

# T-266 (user decision 2026-11-29): the AppImage runtime that vpk puts in front of the AppImage statically links libfuse
# (LGPL-2.1), so every Linux release carries the source of the runtime and of libfuse
# (appimage-runtime-source-<version>-linux.tar.xz). Pinned to the runtime of the pinned vpk: VpkVersion must be the vpk of
# .config/dotnet-tools.json, the AppImage must report Commit (--appimage-version) and hold the libfuse version string. A new
# vpk with another runtime fails the build until these values are checked and updated (docs/velopack.md).
# The libfuse tarball and its SHA-256 are the ones scripts/common/install-dependencies.sh of the runtime pins; the runtime
# applies its patches/libfuse/mount.c.diff, which is in the runtime source.
$script:AppImageRuntime = [pscustomobject]@{
    VpkVersion     = '1.2.161'
    Commit         = '3d17002ee2a519a288e28aeb7bc41af5f5adaf4e'
    LibfuseVersion = '3.15.0'
    Inputs         = @(
        [pscustomobject]@{ Kind = 'download'; Name = 'type2-runtime-3d17002ee2a519a288e28aeb7bc41af5f5adaf4e.tar.gz'; Url = 'https://github.com/AppImage/type2-runtime/archive/3d17002ee2a519a288e28aeb7bc41af5f5adaf4e.tar.gz'; Sha256 = '5203c9ddb7742cac607060662c58d22102c1e5cc5c0e8e503d174d49a4cc9be6' },
        [pscustomobject]@{ Kind = 'download'; Name = 'fuse-3.15.0.tar.xz'; Url = 'https://github.com/libfuse/libfuse/releases/download/fuse-3.15.0/fuse-3.15.0.tar.xz'; Sha256 = '70589cfd5e1cff7ccd6ac91c86c01be340b227285c5e200baa284e401eea2ca0' }
    )
}

function Get-AppImageRuntimeSettings {
    <# .SYNOPSIS The pinned AppImage runtime and the inputs of its source archive (T-266). #>
    $script:AppImageRuntime
}

function Get-AppImageRuntimeSourceFileName {
    <# .SYNOPSIS appimage-runtime-source-<version>-linux.tar.xz (T-266). #>
    param([Parameter(Mandatory)] [string] $Version)
    "appimage-runtime-source-$Version-linux.tar.xz"
}

function Get-AppImageRuntimeProblems {
    <#
    .SYNOPSIS
        Pure (T-266): whether the runtime of an AppImage is the pinned one: the vpk of the tool manifest is the pinned vpk,
        the runtime reports the pinned commit (the text of --appimage-version) and its bytes hold the pinned libfuse version.
        Returns problem messages.
    #>
    param(
        [Parameter(Mandatory)] [AllowEmptyString()] [string] $VersionOutput,
        [Parameter(Mandatory)] [byte[]] $RuntimeBytes,
        [Parameter(Mandatory)] [AllowEmptyString()] [string] $VpkVersion,
        $Pins = $script:AppImageRuntime
    )
    $update = 'Check the AppImage runtime of the new vpk and update $script:AppImageRuntime in scripts/ReleaseTools/ReleaseTools.psm1, ThirdPartyLicenses.AppImageRuntimeVersion and the licence text (docs/velopack.md).'
    if ($VpkVersion -cne $Pins.VpkVersion) { "vpk is $VpkVersion, but the AppImage runtime is pinned for vpk $($Pins.VpkVersion). $update" }
    $short = $Pins.Commit.Substring(0, 7)
    if ($VersionOutput -notmatch "type2-runtime/commit/$short\b") { "The AppImage runtime reports '$($VersionOutput.Trim())', not the pinned commit $short. $update" }
    $text = [System.Text.Encoding]::Latin1.GetString($RuntimeBytes)
    if (-not $text.Contains("`0$($Pins.LibfuseVersion)`0", [StringComparison]::Ordinal)) { "The AppImage runtime holds no libfuse $($Pins.LibfuseVersion). $update" }
}

function Get-AppImageRuntimeSourceReadme {
    <# .SYNOPSIS Pure: README.txt of the runtime source archive (T-266). #>
    param([Parameter(Mandatory)] [string] $AppVersion, $Pins = $script:AppImageRuntime)
    $runtime = $Pins.Inputs[0]
    $fuse = $Pins.Inputs[1]
    @(
        "Source code of the AppImage runtime of LayerPeek $AppVersion for Linux (linux-x64)",
        '',
        'The LayerPeek AppImage starts with the AppImage type 2 runtime of the AppImage project, put in front of it by',
        "Velopack (vpk $($Pins.VpkVersion)). The runtime is licensed under the MIT licence and statically links libfuse",
        "$($Pins.LibfuseVersion), which is licensed under the GNU Lesser General Public License version 2.1 (LGPL), and",
        'squashfuse, zstd, zlib and musl libc under permissive licences. This archive contains the source code of the',
        'runtime (with its build scripts and the patch it applies to libfuse) and of libfuse, as the LGPL requires. The',
        'licence texts are in the licences window of LayerPeek and in the sources.',
        '',
        'Files',
        '-----',
        $runtime.Name,
        "    AppImage/type2-runtime at commit $($Pins.Commit): $($runtime.Url)",
        "    SHA-256: $($runtime.Sha256)",
        '    The runtime is built by its scripts/chroot/chroot_build.sh in an Alpine Linux 3.21 chroot (see its BUILD.md);',
        '    scripts/common/install-dependencies.sh downloads the libfuse tarball below, applies',
        '    patches/libfuse/mount.c.diff and builds squashfuse 0.5.2; zstd, zlib and musl come from Alpine packages.',
        $fuse.Name,
        "    The official libfuse release, unchanged: $($fuse.Url)",
        "    SHA-256: $($fuse.Sha256)",
        'README.txt',
        '    This file.',
        '',
        'LayerPeek itself is licensed under the GPL-3.0-only: https://github.com/pfoltynek/LayerPeek'
    ) -join "`n"
}

function New-AppImageRuntimeSourceArchive {
    <#
    .SYNOPSIS
        Packs appimage-runtime-source-<version>-linux.tar.xz (T-266): one top folder with the verified source files of the
        pinned runtime (Files, in the order of the pins) and README.txt; listed afterwards and must hold exactly these.
        WorkDirectory (must not exist) is deleted afterwards. Returns Destination.
    #>
    param(
        [Parameter(Mandatory)] [string[]] $Files,
        [Parameter(Mandatory)] [string] $AppVersion,
        [Parameter(Mandatory)] [string] $Destination,
        [Parameter(Mandatory)] [string] $WorkDirectory
    )
    if (Test-Path -LiteralPath $Destination) { throw "Archive already exists: $Destination" }
    if (Test-Path -LiteralPath $WorkDirectory) { throw "Work folder already exists: $WorkDirectory" }
    $name = [System.IO.Path]::GetFileName($Destination)
    $top = $name.Substring(0, $name.Length - '.tar.xz'.Length)
    $folder = Join-Path $WorkDirectory $top
    $null = New-Item -ItemType Directory -Path $folder
    try {
        $entries = [System.Collections.Generic.List[string]]::new()
        foreach ($file in $Files) {
            Copy-Item -LiteralPath $file -Destination $folder
            $entries.Add("$top/$(Split-Path -Leaf $file)")
        }
        [System.IO.File]::WriteAllText((Join-Path $folder 'README.txt'), (Get-AppImageRuntimeSourceReadme -AppVersion $AppVersion) + "`n", [System.Text.UTF8Encoding]::new($false))
        $entries.Add("$top/README.txt")
        Write-Host "==> Packing $name (xz)" -ForegroundColor Cyan
        & (Get-TarCommand) -cJf $Destination -C $WorkDirectory $top
        if ($LASTEXITCODE -ne 0) { throw "tar failed with exit code $LASTEXITCODE." }
        $listed = @(& (Get-TarCommand) -tJf $Destination | ForEach-Object { "$_".TrimEnd('/') } | Where-Object { $_ -cne $top } | Sort-Object -CaseSensitive)
        if ((@($listed) -join "`n") -cne (@($entries | Sort-Object -CaseSensitive) -join "`n")) {
            Remove-Item -LiteralPath $Destination -Force -ErrorAction SilentlyContinue
            throw "$name holds $($listed -join ', ') instead of $($entries -join ', ')."
        }
    }
    finally { Remove-Item -LiteralPath $WorkDirectory -Recurse -Force -ErrorAction SilentlyContinue }
    $Destination
}

function Get-AppImageRuntimeSourceInputs {
    <#
    .SYNOPSIS
        The verified source files of the pinned AppImage runtime (Save-FFmpegSourceInput: cached next to the FFmpeg source,
        downloaded and checked once). Called before the long build of Linux (T-266).
    #>
    param([string] $CacheDirectory = (Join-Path (Split-Path -Parent (Get-FFmpegSourceCacheDirectory)) 'appimage-runtime-source'))
    $null = New-Item -ItemType Directory -Path $CacheDirectory -Force
    @(foreach ($sourceInput in $script:AppImageRuntime.Inputs) { Save-FFmpegSourceInput -SourceInput $sourceInput -CacheDirectory $CacheDirectory })
}

function Expand-LinuxAppImage {
    <#
    .SYNOPSIS
        Extracts an AppImage into Destination (must not exist) with its own runtime (--appimage-extract, no FUSE needed) and
        returns the AppDir folder (squashfs-root).
    #>
    param([Parameter(Mandatory)] [string] $AppImagePath, [Parameter(Mandatory)] [string] $Destination)
    if (Test-Path -LiteralPath $Destination) { throw "Folder already exists: $Destination" }
    $null = New-Item -ItemType Directory -Path $Destination
    $full = (Resolve-Path -LiteralPath $AppImagePath).ProviderPath
    Push-Location -LiteralPath $Destination
    try { $output = & $full --appimage-extract 2>&1 }
    finally { Pop-Location }
    if ($LASTEXITCODE -ne 0) { throw "$AppImagePath --appimage-extract failed with exit code $($LASTEXITCODE): $($output | Select-Object -Last 5)" }
    Join-Path $Destination 'squashfs-root'
}

function Get-VelopackPortableFileName {
    <#
    .SYNOPSIS
        The Portable.zip vpk writes for a macOS RID (T-058): the signed LayerPeek.app, unpacked by the 'app' step as the source
        of the .dmg and the .tar.gz; never uploaded itself.
    #>
    param([Parameter(Mandatory)] [string] $Runtime)
    "$($script:Velopack.PackId)-$Runtime-Portable.zip"
}

function Get-VelopackWorkFileNames {
    <# .SYNOPSIS The files vpk must write for the RID that stay in its work folder (macOS: Portable.zip; Windows: none). #>
    param([Parameter(Mandatory)] [string] $Runtime)
    if ((Get-RuntimeOs $Runtime) -eq 'macos') { @(Get-VelopackPortableFileName $Runtime) } else { @() }
}

function Get-VelopackPackArguments {
    <#
    .SYNOPSIS
        The arguments of 'dotnet vpk' for one RID (pure): Start menu shortcut with the AUMID LayerPeek, channel and runtime
        = RID, release notes from a file, no deltas, no Portable.zip, no update check of vpk itself.
    #>
    param(
        [Parameter(Mandatory)] [string] $Version,
        [Parameter(Mandatory)] [string] $Runtime,
        [Parameter(Mandatory)] [string] $PublishDirectory,
        [Parameter(Mandatory)] [string] $OutputDirectory,
        [Parameter(Mandatory)] [string] $ReleaseNotesFile,
        [Parameter(Mandatory)] [string] $IconFile
    )
    $v = $script:Velopack
    @(
        'vpk', '--skip-updates', 'pack',
        '--packId', $v.PackId,
        '--packVersion', $Version,
        '--packDir', $PublishDirectory,
        '--mainExe', $v.MainExe,
        '--packTitle', $v.Title,
        '--packAuthors', $v.Authors,
        '--aumid', $v.Aumid,
        '--shortcuts', $v.Shortcuts,
        '--icon', $IconFile,
        '--channel', $Runtime,
        '-r', $Runtime,
        '--releaseNotes', $ReleaseNotesFile,
        '--delta', 'None',
        '--noPortable',
        '--outputDir', $OutputDirectory
    )
}

function Get-VelopackMacPackArguments {
    <#
    .SYNOPSIS
        The arguments of 'dotnet vpk' for a macOS RID (pure; T-058, decision Q9 a): the finished LayerPeek.app as --packDir
        (its Info.plist, icon, localizations and libraries stay as the 'app' step built them), signed ad hoc by vpk (deep, with
        the hardened runtime) with exactly the entitlements of T-108, channel and runtime = RID, release notes from a file,
        no deltas, no .pkg, no update check of vpk itself.
    #>
    param(
        [Parameter(Mandatory)] [string] $Version,
        [Parameter(Mandatory)] [string] $Runtime,
        [Parameter(Mandatory)] [string] $AppPath,
        [Parameter(Mandatory)] [string] $OutputDirectory,
        [Parameter(Mandatory)] [string] $ReleaseNotesFile,
        [Parameter(Mandatory)] [string] $Entitlements
    )
    $v = $script:Velopack
    @(
        'vpk', '--skip-updates', 'pack',
        '--packId', $v.PackId,
        '--packVersion', $Version,
        '--packDir', $AppPath,
        '--mainExe', $script:MacBundle.Executable,
        '--packTitle', $v.Title,
        '--packAuthors', $v.Authors,
        '--channel', $Runtime,
        '-r', $Runtime,
        '--releaseNotes', $ReleaseNotesFile,
        '--delta', 'None',
        '--noInst',
        '--signAppIdentity', '-',
        '--signEntitlements', $Entitlements,
        '--outputDir', $OutputDirectory
    )
}

function Expand-ZipWithDitto {
    <#
    .SYNOPSIS
        Unpacks a zip (Portable.zip, a .nupkg) into a new folder with ditto, which keeps the symbolic links and permissions of
        a bundle. Returns the folder.
    #>
    param([Parameter(Mandatory)] [string] $ZipPath, [Parameter(Mandatory)] [string] $Destination)
    if (Test-Path -LiteralPath $Destination) { throw "Folder already exists: $Destination" }
    $null = New-Item -ItemType Directory -Path $Destination
    $output = & /usr/bin/ditto -x -k $ZipPath $Destination 2>&1
    if ($LASTEXITCODE -ne 0) { throw "ditto failed for $($ZipPath): $($output -join ' ')" }
    $Destination
}

function Get-MacVelopackBundleProblems {
    <#
    .SYNOPSIS
        Problems of the .app of vpk (T-058; empty = fine): the updater UpdateMac and the manifest sq.version are in
        Contents/MacOS (what the app and Velopack's locator recognize as an installation), and the manifest names the
        package, the version and the channel of this build.
    #>
    param([Parameter(Mandatory)] [string] $AppPath, [Parameter(Mandatory)] [string] $Version, [Parameter(Mandatory)] [string] $Runtime)
    $macOS = Join-Path $AppPath 'Contents' 'MacOS'
    $updater = Join-Path $macOS 'UpdateMac'
    $manifest = Join-Path $macOS 'sq.version'
    if (-not (Test-Path -LiteralPath $updater -PathType Leaf)) { "$AppPath has no Contents/MacOS/UpdateMac (the updater of Velopack)." }
    if (-not (Test-Path -LiteralPath $manifest -PathType Leaf)) { "$AppPath has no Contents/MacOS/sq.version (the manifest of Velopack)."; return }
    [xml] $nuspec = Get-Content -LiteralPath $manifest -Raw
    $metadata = $nuspec.package.metadata
    $expected = [ordered]@{ id = $script:Velopack.PackId; version = $Version; channel = $Runtime }
    foreach ($key in $expected.Keys) {
        $actual = "$($metadata.$key)"
        if ($actual -cne $expected[$key]) { "$manifest has $key '$actual', expected '$($expected[$key])'." }
    }
}

function Get-VelopackVersionProblems {
    <#
    .SYNOPSIS
        The NuGet package Velopack (Directory.Packages.props) and the vpk tool (.config/dotnet-tools.json) must have the
        same version (vpk warns or fails otherwise, docs/velopack.md). Returns problem messages.
    #>
    param([Parameter(Mandatory)] [string] $PackagesPropsPath, [Parameter(Mandatory)] [string] $ToolManifestPath)
    $problems = [System.Collections.Generic.List[string]]::new()
    [xml] $props = Get-Content -LiteralPath $PackagesPropsPath -Raw
    $package = @($props.SelectNodes("//PackageVersion[@Include='Velopack']"))
    $packageVersion = if ($package.Count -eq 1) { $package[0].GetAttribute('Version') } else { $null }
    if (-not $packageVersion) { $problems.Add("$PackagesPropsPath has no single PackageVersion of Velopack.") }
    $manifest = Get-Content -LiteralPath $ToolManifestPath -Raw | ConvertFrom-Json -AsHashtable
    $toolVersion = if ($manifest.ContainsKey('tools') -and $manifest.tools.ContainsKey('vpk')) { $manifest.tools.vpk.version } else { $null }
    if (-not $toolVersion) { $problems.Add("$ToolManifestPath does not pin the vpk tool.") }
    if ($packageVersion -and $toolVersion -and $packageVersion -ne $toolVersion) {
        $problems.Add("Velopack $packageVersion (Directory.Packages.props) and vpk $toolVersion (.config/dotnet-tools.json) differ; use the same version.")
    }
    $problems.ToArray()
}

function Copy-VelopackOutput {
    <#
    .SYNOPSIS
        Checks that vpk wrote exactly the expected files (Windows: no Portable.zip; macOS: Portable.zip, which stays in the work
        folder, but no .pkg; never a delta) and copies the dist files into dist under their dist names. Returns the dist paths.
        Throws on missing or unexpected files, or when a dist file already exists.
    #>
    param(
        [Parameter(Mandatory)] [string] $VelopackDirectory,
        [Parameter(Mandatory)] [string] $OutputDirectory,
        [Parameter(Mandatory)] [string] $Version,
        [Parameter(Mandatory)] [string] $Runtime
    )
    $map = Get-VelopackOutputMap -Version $Version -Runtime $Runtime
    $work = @(Get-VelopackWorkFileNames $Runtime)
    $found = @(Get-ChildItem -LiteralPath $VelopackDirectory -File -Force | ForEach-Object Name)
    $missing = @(@($map.Keys) + $work | Where-Object { $found -cnotcontains $_ })
    $extra = @($found | Where-Object { -not $map.Contains($_) -and $work -cnotcontains $_ })
    if ($missing.Count -gt 0) { throw "vpk did not create $($missing -join ', ') in $VelopackDirectory." }
    if ($extra.Count -gt 0) { throw "vpk created unexpected files in $($VelopackDirectory): $($extra -join ', ')." }
    foreach ($name in $map.Keys) {
        $destination = Join-Path $OutputDirectory $map[$name]
        if (Test-Path -LiteralPath $destination) { throw "Release file already exists: $destination" }
        Copy-Item -LiteralPath (Join-Path $VelopackDirectory $name) -Destination $destination
        $destination
    }
}

# macOS packaging (T-019): LayerPeek.app built from the Native AOT publish folder by our own steps (no Velopack for macOS
# yet, docs/velopack.md point 10), ad-hoc signed inside out, then a .dmg (hdiutil, the app and a link to /Applications,
# user decision 2026-10-29) and a .tar.gz of the app. Fixed values; the bundle identifier is read from the Info.plist template.
$script:MacBundle = [pscustomobject]@{
    BundleName    = 'LayerPeek.app'
    Executable    = 'LayerPeek'
    PlistTemplate = 'build/macos/Info.plist'
    # T-098: the macOS variant of the app icon on Apple's grid (824 px body with continuous corners and a drop shadow on the
    # 1024 px canvas, app-icon-macos.svg); the Windows .ico keeps the full-size tile of app-icon.svg.
    IconMaster    = 'src/LayerPeek.App/Assets/AppIcon/app-icon-macos-1024.png'
    # T-019 (user decision 2026-10-29): 16 and 32 px from the simplified design (T-025 app-icon-small.svg), drawn for the
    # macOS grid on whole pixels by T-098 (app-icon-macos-16.svg, app-icon-macos-32.svg: 12 and 26 px body).
    IconExact     = @{ 16 = 'src/LayerPeek.App/Assets/AppIcon/app-icon-macos-16.png'; 32 = 'src/LayerPeek.App/Assets/AppIcon/app-icon-macos-32.png' }
    # T-098: the body of the icon on Apple's grid, per 1024 px of the canvas (left/top edge and size); the rest is margin
    # (transparent, or the drop shadow from 64 px on).
    IconBody      = [pscustomobject]@{ Offset = 100; Size = 824 }
    IconFile      = 'LayerPeek.icns'
    VolumeName    = 'LayerPeek'
    # T-026: the FFmpeg libraries built by build/macos/build-ffmpeg.sh, in Contents/MacOS next to the executable like the
    # other native libraries (they reference each other as @loader_path/<name>), and their licence in Contents/Resources.
    FFmpegLibraries = @('libavformat.63.dylib', 'libavcodec.63.dylib', 'libavutil.61.dylib', 'libswscale.10.dylib')
    FFmpegLicense   = 'FFmpeg-LICENSE.txt'
    # T-097: the localized Info.plist values (NSLocalNetworkUsageDescription), <lang>.lproj/InfoPlist.strings for every app
    # language (AppLanguages.Supported), copied to Contents/Resources; the English text is also the one of the Info.plist.
    Localizations     = 'build/macos/Localizations'
    LocalizedStrings  = 'InfoPlist.strings'
    AppLanguagesSource = 'src/LayerPeek.Core/Settings/AppLanguages.cs'
    LocalizedKeys     = @('NSLocalNetworkUsageDescription')
    # T-108: the entitlements of the main executable under the hardened runtime, and exactly the keys they must grant.
    # Only disable-library-validation: library validation accepts only libraries of the same Team ID (or Apple's), and an
    # ad-hoc signature has none, so with it dyld refuses every bundled library ("mapping process and mapped file
    # (non-platform) have different Team IDs"; tried on macOS 27.2, 2026-10-29). Native AOT needs neither allow-jit nor
    # allow-unsigned-executable-memory, and allow-dyld-environment-variables is left out on purpose: without it dyld
    # ignores DYLD_INSERT_LIBRARIES and the other DYLD_* variables (security review 2026-10-29, finding N3).
    Entitlements      = 'build/macos/LayerPeek.entitlements'
    EntitlementKeys   = @('com.apple.security.cs.disable-library-validation')
}

function Get-MacBundleSettings {
    <# .SYNOPSIS The fixed values of the macOS packaging step (T-019). #>
    $script:MacBundle
}

function Get-MacReleaseFileNames {
    <# .SYNOPSIS The macOS files in dist: LayerPeek-<version>-<rid>.tar.gz (the archive name of the RID) and .dmg. #>
    param([Parameter(Mandatory)] [string] $Version, [Parameter(Mandatory)] [string] $Runtime)
    [pscustomobject]@{
        Archive   = Get-ArchiveFileName -Version $Version -Runtime $Runtime
        DiskImage = "LayerPeek-$Version-$Runtime.dmg"
    }
}

function Get-PlistEntries {
    <# .SYNOPSIS The top-level key -> value element pairs of an XML property list text (pure). #>
    param([Parameter(Mandatory)] [string] $Text)
    $settings = [System.Xml.XmlReaderSettings]::new()
    # The plist DOCTYPE names Apple's DTD: never fetched.
    $settings.DtdProcessing = [System.Xml.DtdProcessing]::Ignore
    $settings.XmlResolver = $null
    $reader = [System.Xml.XmlReader]::Create([System.IO.StringReader]::new($Text), $settings)
    try {
        $document = [System.Xml.XmlDocument]::new()
        $document.Load($reader)
    }
    finally { $reader.Dispose() }
    $dict = $document.SelectSingleNode('/plist/dict')
    if (-not $dict) { throw 'Not a property list with a top-level dict.' }
    $items = @($dict.ChildNodes | Where-Object { $_.NodeType -eq [System.Xml.XmlNodeType]::Element })
    $entries = [ordered]@{}
    for ($i = 0; $i -lt $items.Count; $i += 2) {
        if ($items[$i].Name -ne 'key' -or $i + 1 -ge $items.Count) { throw 'Malformed property list: every key needs a value.' }
        $entries[$items[$i].InnerText] = $items[$i + 1]
    }
    $entries
}

function Get-MacBundleIdentifier {
    <# .SYNOPSIS CFBundleIdentifier of the Info.plist template (the single source of the macOS identity of the app). #>
    param([Parameter(Mandatory)] [string] $PlistPath)
    $entries = Get-PlistEntries -Text (Get-Content -LiteralPath $PlistPath -Raw)
    $id = if ($entries.Contains('CFBundleIdentifier')) { $entries['CFBundleIdentifier'].InnerText } else { $null }
    if ($id -notmatch '^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$') { throw "$PlistPath has no valid CFBundleIdentifier ('$id')." }
    $id
}

function ConvertTo-MacInfoPlist {
    <#
    .SYNOPSIS
        The Info.plist of the bundle from the template text (pure): @VERSION@ becomes the version; the result must be a
        property list without other placeholders, with LSUIElement true and the expected executable.
    #>
    param([Parameter(Mandatory)] [string] $TemplateText, [Parameter(Mandatory)] [string] $Version)
    if (-not (Test-ReleaseVersion $Version)) { throw "'$Version' is not a version in the form X.Y.Z." }
    $text = $TemplateText.Replace('@VERSION@', $Version)
    if ($text -match '@[A-Z_]+@') { throw "The Info.plist template has an unknown placeholder $($Matches[0])." }
    $entries = Get-PlistEntries -Text $text
    if (-not $entries.Contains('LSUIElement') -or $entries['LSUIElement'].Name -ne 'true') { throw 'The Info.plist template must set LSUIElement to true (no Dock icon).' }
    if (-not $entries.Contains('CFBundleExecutable') -or $entries['CFBundleExecutable'].InnerText -cne $script:MacBundle.Executable) { throw "The Info.plist template must name the executable $($script:MacBundle.Executable)." }
    foreach ($key in 'CFBundleShortVersionString', 'CFBundleVersion') {
        if (-not $entries.Contains($key) -or $entries[$key].InnerText -cne $Version) { throw "The Info.plist template must take $key from the version." }
    }
    $text
}

function Get-MacIconSizes {
    <# .SYNOPSIS The images of an .iconset (iconutil): file name -> pixels, 16 to 512 points at 1x and 2x (pure). #>
    $sizes = [ordered]@{}
    foreach ($points in 16, 32, 128, 256, 512) {
        $sizes["icon_${points}x${points}.png"] = $points
        $sizes["icon_${points}x${points}@2x.png"] = $points * 2
    }
    $sizes
}

function Get-MacIconPlan {
    <#
    .SYNOPSIS
        Where each image of the .iconset comes from (pure): the sizes with a PNG of their own in -ExactPngs (pixels -> path)
        are copied unchanged, every other size is scaled down from -MasterPng. T-019 (user decision 2026-10-29): 16 and 32 px
        are the simplified variant (T-025 app-icon-small.svg, for the macOS grid app-icon-macos-16/32.svg of T-098), from
        64 px on the detailed one, like the .ico from 48 px. Returns file name -> [pscustomobject] @{ Pixels; Source; Scale }.
    #>
    param([Parameter(Mandatory)] [string] $MasterPng, [hashtable] $ExactPngs = @{})
    $plan = [ordered]@{}
    $sizes = Get-MacIconSizes
    foreach ($name in $sizes.Keys) {
        $pixels = [int] $sizes[$name]
        $exact = $ExactPngs.Keys | Where-Object { [int] $_ -eq $pixels } | Select-Object -First 1
        $plan[$name] = if ($null -ne $exact) {
            [pscustomobject]@{ Pixels = $pixels; Source = [string] $ExactPngs[$exact]; Scale = $false }
        }
        else {
            [pscustomobject]@{ Pixels = $pixels; Source = $MasterPng; Scale = $true }
        }
    }
    $plan
}

function Get-PngPixelSize {
    <# .SYNOPSIS Width and height of a PNG from its IHDR chunk (pure, no image library); throws for anything else. #>
    param([Parameter(Mandatory)] [string] $Path)
    $bytes = [System.IO.File]::ReadAllBytes((Resolve-Path -LiteralPath $Path).ProviderPath)
    $signature = [byte[]] (0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A)
    if ($bytes.Length -lt 24 -or [System.Linq.Enumerable]::SequenceEqual([byte[]] $bytes[0..7], $signature) -eq $false -or
        [System.Text.Encoding]::ASCII.GetString($bytes, 12, 4) -cne 'IHDR') {
        throw "Not a PNG: $Path"
    }
    # Big-endian 32-bit integers (PowerShell has no spans).
    $width = ([int] $bytes[16] -shl 24) -bor ([int] $bytes[17] -shl 16) -bor ([int] $bytes[18] -shl 8) -bor [int] $bytes[19]
    $height = ([int] $bytes[20] -shl 24) -bor ([int] $bytes[21] -shl 16) -bor ([int] $bytes[22] -shl 8) -bor [int] $bytes[23]
    [pscustomobject]@{ Width = $width; Height = $height }
}

function ConvertFrom-BmpAlpha {
    <#
    .SYNOPSIS
        Width, height and the alpha channel (top-down rows, one byte per pixel) of a 32-bit BMP with an alpha mask, as
        written by sips (pure). Throws for any other BMP.
    #>
    param([Parameter(Mandatory)] [byte[]] $Bytes)
    if ($Bytes.Length -lt 54 -or $Bytes[0] -ne 0x42 -or $Bytes[1] -ne 0x4D) { throw 'Not a BMP.' }
    $offset = [System.BitConverter]::ToInt32($Bytes, 10)
    $header = [System.BitConverter]::ToInt32($Bytes, 14)
    $width = [System.BitConverter]::ToInt32($Bytes, 18)
    $height = [System.BitConverter]::ToInt32($Bytes, 22)
    $bits = [System.BitConverter]::ToInt16($Bytes, 28)
    $compression = [System.BitConverter]::ToInt32($Bytes, 30)
    # BI_BITFIELDS with a V4/V5 header: the alpha mask follows the red, green and blue masks.
    if ($bits -ne 32 -or $compression -ne 3 -or $header -lt 56) { throw "Not a 32-bit BMP with alpha ($bits bits, compression $compression)." }
    # The alpha mask selects one byte of the little-endian pixel: 0xFF000000 the fourth, 0x000000FF the first.
    $mask = [byte[]] $Bytes[66..69]
    $shift = [System.Array]::IndexOf($mask, [byte] 0xFF)
    if ($shift -lt 0 -or @($mask | Where-Object { $_ -ne 0 }).Count -ne 1) { throw "Unexpected alpha mask $(($mask | ForEach-Object { '{0:X2}' -f $_ }) -join ' ')." }
    $rows = [Math]::Abs($height)
    if ($offset + ($width * $rows * 4) -gt $Bytes.Length) { throw 'The BMP is shorter than its pixels.' }
    $alpha = [byte[]]::new($width * $rows)
    for ($y = 0; $y -lt $rows; $y++) {
        # A positive height means bottom-up rows.
        $source = if ($height -gt 0) { $rows - 1 - $y } else { $y }
        $start = $offset + ($source * $width * 4) + $shift
        for ($x = 0; $x -lt $width; $x++) { $alpha[($y * $width) + $x] = $Bytes[$start + ($x * 4)] }
    }
    [pscustomobject]@{ Width = $width; Height = $rows; Alpha = $alpha }
}

function Get-MacIconBodyProblems {
    <#
    .SYNOPSIS
        T-098: what is wrong with one image of the macOS app icon against Apple's grid (pure): the mostly opaque pixels
        (alpha >= 128) must form the body (IconBody of Get-MacBundleSettings: 100..924 of 1024, scaled to the size,
        +-1 px for the pixel grid of the small sizes), the centre of the body must be opaque and the margin may only hold
        the drop shadow (alpha at most -MaxMarginAlpha). Returns problem texts, empty when the image is right.
    #>
    param(
        [Parameter(Mandatory)] [int] $Width,
        [Parameter(Mandatory)] [int] $Height,
        [Parameter(Mandatory)] [byte[]] $Alpha,
        [int] $MaxMarginAlpha = 64,
        [string] $Name = 'image'
    )
    if ($Width -ne $Height) { return "$Name is $Width x $Height px, not square." }
    if ($Alpha.Length -ne $Width * $Height) { return "$Name has $($Alpha.Length) alpha values for $Width x $Height px." }
    $body = $script:MacBundle.IconBody
    $start = $Width * $body.Offset / 1024.0
    $end = $Width * ($body.Offset + $body.Size) / 1024.0
    $minX = $Width; $minY = $Height; $maxX = -1; $maxY = -1
    for ($y = 0; $y -lt $Height; $y++) {
        for ($x = 0; $x -lt $Width; $x++) {
            if ($Alpha[($y * $Width) + $x] -ge 128) {
                if ($x -lt $minX) { $minX = $x }; if ($x -gt $maxX) { $maxX = $x }
                if ($y -lt $minY) { $minY = $y }; if ($y -gt $maxY) { $maxY = $y }
            }
        }
    }
    if ($maxX -lt 0) { return "$Name has no opaque body." }
    $problems = [System.Collections.Generic.List[string]]::new()
    foreach ($edge in @(@{ Name = 'left'; Value = $minX; Expected = $start }, @{ Name = 'top'; Value = $minY; Expected = $start },
            @{ Name = 'right'; Value = $maxX + 1; Expected = $end }, @{ Name = 'bottom'; Value = $maxY + 1; Expected = $end })) {
        if ([Math]::Abs($edge.Value - $edge.Expected) -gt 1) {
            $problems.Add([string]::Format([cultureinfo]::InvariantCulture, '{0}: the {1} edge of the body is at {2} px, Apple''s grid puts it at {3:0.##} px.', $Name, $edge.Name, $edge.Value, $edge.Expected))
        }
    }
    $centre = [int] ($Width / 2)
    if ($Alpha[($centre * $Width) + $centre] -ne 255) { $problems.Add("${Name}: the centre of the body is not opaque.") }
    $margin = 0
    for ($y = 0; $y -lt $Height; $y++) {
        for ($x = 0; $x -lt $Width; $x++) {
            # The pixels around the body (one pixel off its edge for anti-aliasing) are the margin.
            if ($x -lt $minX - 1 -or $x -gt $maxX + 1 -or $y -lt $minY - 1 -or $y -gt $maxY + 1) {
                $margin = [Math]::Max($margin, [int] $Alpha[($y * $Width) + $x])
            }
        }
    }
    if ($margin -gt $MaxMarginAlpha) { $problems.Add("${Name}: the margin around the body has alpha $margin (at most $MaxMarginAlpha, the drop shadow).") }
    $problems
}

function Get-MacIconImageProblems {
    <# .SYNOPSIS T-098: Get-MacIconBodyProblems of a PNG file (its alpha read through sips, part of macOS). #>
    param([Parameter(Mandatory)] [string] $Path, [Parameter(Mandatory)] [string] $WorkDirectory)
    $bmp = Join-Path $WorkDirectory "$([guid]::NewGuid().ToString('N')).bmp"
    try {
        $null = & /usr/bin/sips -s format bmp $Path --out $bmp 2>&1
        if ($LASTEXITCODE -ne 0) { throw "sips failed for $Path (exit code $LASTEXITCODE)." }
        $image = ConvertFrom-BmpAlpha ([System.IO.File]::ReadAllBytes($bmp))
        Get-MacIconBodyProblems -Width $image.Width -Height $image.Height -Alpha $image.Alpha -Name (Split-Path -Leaf $Path)
    }
    finally { Remove-Item -LiteralPath $bmp -Force -ErrorAction SilentlyContinue }
}

function New-MacIcon {
    <#
    .SYNOPSIS
        The .icns of the bundle (T-019): the images of Get-MacIconPlan, the small sizes copied from -ExactPngs (their
        size is checked), the rest scaled down from the 1024 px master PNG by sips, then iconutil. Both are part of macOS.
        T-098: before iconutil every image is checked against Apple's grid (Get-MacIconImageProblems: the body 824 of 1024
        px centred, only the drop shadow in the margin). Works in a temporary .iconset next to the destination and deletes it.
    #>
    param([Parameter(Mandatory)] [string] $MasterPng, [hashtable] $ExactPngs = @{}, [Parameter(Mandatory)] [string] $Destination)
    if (Test-Path -LiteralPath $Destination) { throw "Icon already exists: $Destination" }
    foreach ($pixels in $ExactPngs.Keys) {
        $size = Get-PngPixelSize $ExactPngs[$pixels]
        if ($size.Width -ne [int] $pixels -or $size.Height -ne [int] $pixels) {
            throw "The $pixels px icon $($ExactPngs[$pixels]) is $($size.Width) x $($size.Height) px."
        }
    }
    $iconset = "$([System.IO.Path]::ChangeExtension($Destination, $null).TrimEnd('.')).iconset"
    if (Test-Path -LiteralPath $iconset) { Remove-Item -LiteralPath $iconset -Recurse -Force }
    $null = New-Item -ItemType Directory -Path $iconset
    try {
        $plan = Get-MacIconPlan -MasterPng $MasterPng -ExactPngs $ExactPngs
        foreach ($name in $plan.Keys) {
            $image = $plan[$name]
            $target = Join-Path $iconset $name
            if (-not $image.Scale) {
                Copy-Item -LiteralPath $image.Source -Destination $target
                continue
            }
            $pixels = [string] $image.Pixels
            $null = & /usr/bin/sips -z $pixels $pixels $image.Source --out $target 2>&1
            if ($LASTEXITCODE -ne 0) { throw "sips failed for $name (exit code $LASTEXITCODE)." }
        }
        # T-098: every image has its size and the body on Apple's grid with the margin around it.
        $problems = [System.Collections.Generic.List[string]]::new()
        foreach ($name in $plan.Keys) {
            $target = Join-Path $iconset $name
            $size = Get-PngPixelSize $target
            if ($size.Width -ne $plan[$name].Pixels -or $size.Height -ne $plan[$name].Pixels) {
                $problems.Add("$name is $($size.Width) x $($size.Height) px, not $($plan[$name].Pixels) px.")
                continue
            }
            foreach ($problem in @(Get-MacIconImageProblems -Path $target -WorkDirectory $iconset)) { $problems.Add($problem) }
        }
        if ($problems.Count -gt 0) { throw "The macOS app icon does not follow Apple's grid: $($problems -join ' ')" }
        & /usr/bin/iconutil -c icns $iconset -o $Destination
        if ($LASTEXITCODE -ne 0) { throw "iconutil failed with exit code $LASTEXITCODE." }
    }
    finally { Remove-Item -LiteralPath $iconset -Recurse -Force -ErrorAction SilentlyContinue }
    $Destination
}

function New-MacAppBundle {
    <#
    .SYNOPSIS
        LayerPeek.app in -Destination from a Native AOT publish folder: Contents/MacOS gets the code of the publish folder
        (the executable and the native libraries, i.e. the Mach-O files) without debug symbols (Get-ArchiveFiles: no .pdb,
        no .dSYM), Contents/Resources every other file (T-026: FFmpeg-LICENSE.txt; codesign refuses data in Contents/MacOS
        as unsigned code) and the icon, Contents/Info.plist the template with the version, Contents/PkgInfo the package
        type. Returns the path of the .app. Unsigned.
    #>
    param(
        [Parameter(Mandatory)] [string] $PublishDirectory,
        [Parameter(Mandatory)] [string] $Destination,
        [Parameter(Mandatory)] [string] $Version,
        [Parameter(Mandatory)] [string] $PlistTemplate,
        [Parameter(Mandatory)] [string] $IconFile,
        [string] $LocalizationDirectory
    )
    $s = $script:MacBundle
    $app = Join-Path $Destination $s.BundleName
    if (Test-Path -LiteralPath $app) { throw "App bundle already exists: $app" }
    $plist = ConvertTo-MacInfoPlist -TemplateText (Get-Content -LiteralPath $PlistTemplate -Raw) -Version $Version
    $files = @(Get-ArchiveFiles $PublishDirectory)
    if ($files -cnotcontains $s.Executable) { throw "The publish folder $PublishDirectory has no executable $($s.Executable)." }
    $localized = @(if ($LocalizationDirectory) { Get-MacLocalizationFiles $LocalizationDirectory })
    foreach ($file in $localized) {
        if ($files | Where-Object { $_ -ieq $file }) { throw "The publish folder $PublishDirectory has a file $file, the name of a localization." }
    }
    $root = (Resolve-Path -LiteralPath $PublishDirectory).ProviderPath
    $macOS = Join-Path $app 'Contents' 'MacOS'
    $resources = Join-Path $app 'Contents' 'Resources'
    $null = New-Item -ItemType Directory -Path $macOS, $resources
    foreach ($file in $files) {
        $source = Join-Path $root $file
        $target = Join-Path ((Test-MachOFile $source) ? $macOS : $resources) $file
        if ((Join-Path $resources $file) -ceq (Join-Path $resources $s.IconFile)) { throw "The publish folder $PublishDirectory has a file $file, the name of the icon." }
        $null = New-Item -ItemType Directory -Force -Path (Split-Path -Parent $target)
        # File.Copy keeps the Unix permissions (the executable bits) of the source.
        [System.IO.File]::Copy($source, $target)
    }
    $utf8 = [System.Text.UTF8Encoding]::new($false)
    [System.IO.File]::WriteAllText((Join-Path $app 'Contents' 'Info.plist'), $plist, $utf8)
    [System.IO.File]::WriteAllText((Join-Path $app 'Contents' 'PkgInfo'), 'APPL????', $utf8)
    Copy-Item -LiteralPath $IconFile -Destination (Join-Path $resources $s.IconFile)
    if ($localized.Count -gt 0) {
        $localizationRoot = (Resolve-Path -LiteralPath $LocalizationDirectory).ProviderPath
        foreach ($file in $localized) {
            $target = Join-Path $resources $file
            $null = New-Item -ItemType Directory -Force -Path (Split-Path -Parent $target)
            [System.IO.File]::Copy((Join-Path $localizationRoot $file), $target)
        }
    }
    $app
}

function Get-AppLanguageCodes {
    <# .SYNOPSIS The app languages of AppLanguages.Supported (C# source text, pure): the list the resx completeness test uses. #>
    param([Parameter(Mandatory)] [string] $SourceText)
    if ($SourceText -notmatch 'Supported\s*\{\s*get;\s*\}\s*=\s*Array\.AsReadOnly\(\[(?<list>[^\]]*)\]\)') { throw 'AppLanguages.Supported was not found.' }
    $codes = @([regex]::Matches($Matches.list, '"(?<code>[a-z]{2,3})"') | ForEach-Object { $_.Groups['code'].Value })
    if ($codes.Count -eq 0) { throw 'AppLanguages.Supported lists no language.' }
    $codes
}

function ConvertFrom-StringsText {
    <#
    .SYNOPSIS
        The key -> value pairs of an old-style .strings file text (pure): "key" = "value"; entries, /* */ and // comments,
        the escapes \" \\ \n \t. Throws for anything else, so that a broken file never reaches the bundle.
    #>
    param([Parameter(Mandatory)] [AllowEmptyString()] [string] $Text)
    $entries = [ordered]@{}
    $quoted = '"(?:[^"\\]|\\.)*"'
    $rest = $Text.TrimStart([char] 0xFEFF)
    while ($true) {
        $rest = $rest -replace '^(\s+|/\*[\s\S]*?\*/|//[^\n]*(\n|$))+', ''
        if ($rest.Length -eq 0) { break }
        if ($rest -notmatch "^(?<key>$quoted)\s*=\s*(?<value>$quoted)\s*;") { throw "Not a .strings entry: $(($rest -split "`n")[0])" }
        $key = ConvertFrom-StringsLiteral $Matches.key
        if ($entries.Contains($key)) { throw "The .strings text has the key $key twice." }
        $entries[$key] = ConvertFrom-StringsLiteral $Matches.value
        $rest = $rest.Substring($Matches[0].Length)
    }
    $entries
}

function ConvertFrom-StringsLiteral([string] $Literal) {
    [regex]::Replace($Literal.Substring(1, $Literal.Length - 2), '\\(.)', {
        param($m)
        switch -CaseSensitive ($m.Groups[1].Value) { 'n' { "`n" } 't' { "`t" } '"' { '"' } '\' { '\' } default { throw "Unknown escape \$_ in a .strings value." } }
    })
}

function Get-MacLocalizationFiles {
    <#
    .SYNOPSIS
        The files of the localization folder (T-097), relative and sorted: only <lang>.lproj/InfoPlist.strings; anything else
        there is refused (it would end up in Contents/Resources unchecked).
    #>
    param([Parameter(Mandatory)] [string] $Directory)
    $root = (Resolve-Path -LiteralPath $Directory).ProviderPath
    $files = @(Get-ChildItem -LiteralPath $root -Recurse -File -Force | ForEach-Object { [System.IO.Path]::GetRelativePath($root, $_.FullName).Replace('\', '/') } | Sort-Object -CaseSensitive)
    foreach ($file in $files) {
        if ($file -cnotmatch "^[a-z]{2,3}\.lproj/$([regex]::Escape($script:MacBundle.LocalizedStrings))$") { throw "The localization folder $Directory has an unexpected file $file." }
    }
    $files
}

function Get-MacLocalizationProblems {
    <#
    .SYNOPSIS
        Problems of the localized Info.plist values (T-097; empty = fine): exactly one <lang>.lproj/InfoPlist.strings per app
        language, each with a non-empty value of every localized key (-Keys) and nothing else, the English one equal to the
        Info.plist, every key in the Info.plist too, and CFBundleLocalizations of the Info.plist = the app languages.
    #>
    param(
        [Parameter(Mandatory)] [string] $Directory,
        [Parameter(Mandatory)] [string] $PlistText,
        [Parameter(Mandatory)] [string[]] $Languages,
        [string[]] $Keys = $script:MacBundle.LocalizedKeys
    )
    $entries = Get-PlistEntries -Text $PlistText
    foreach ($key in $Keys) {
        if (-not $entries.Contains($key) -or $entries[$key].Name -ne 'string' -or -not $entries[$key].InnerText.Trim()) { "The Info.plist has no text $key." }
    }
    $listed = if ($entries.Contains('CFBundleLocalizations')) { @($entries['CFBundleLocalizations'].SelectNodes('string') | ForEach-Object InnerText) } else { @() }
    if (($listed -join ',') -cne ($Languages -join ',')) { "CFBundleLocalizations of the Info.plist ($($listed -join ', ')) is not the app languages ($($Languages -join ', '))." }
    $files = @(Get-MacLocalizationFiles $Directory)
    $present = @($files | ForEach-Object { ($_ -split '\.lproj/')[0] })
    foreach ($language in $Languages) {
        if ($present -cnotcontains $language) { "$Directory has no $language.lproj/$($script:MacBundle.LocalizedStrings)."; continue }
        $path = Join-Path $Directory "$language.lproj" $script:MacBundle.LocalizedStrings
        try { $strings = ConvertFrom-StringsText ([System.IO.File]::ReadAllText($path, [System.Text.UTF8Encoding]::new($false, $true))) }
        catch { "$($path): $($_.Exception.Message)"; continue }
        foreach ($key in $Keys) {
            if (-not $strings.Contains($key) -or -not "$($strings[$key])".Trim()) { "$path has no text $key." }
            elseif ($language -ceq 'en' -and $entries.Contains($key) -and $strings[$key] -cne $entries[$key].InnerText) { "$path has another English $key than the Info.plist." }
        }
        foreach ($key in $strings.Keys) {
            if ($Keys -cnotcontains $key) { "$path has the key $key, which is not localized." }
        }
    }
    foreach ($language in $present) {
        if ($Languages -cnotcontains $language) { "$Directory has $language.lproj, which is not an app language." }
    }
}

function Get-MacPlistLintProblems {
    <# .SYNOPSIS plutil -lint of Contents/Info.plist and every .strings file of the bundle; problem messages (empty = valid). #>
    param([Parameter(Mandatory)] [string] $AppPath)
    $app = (Resolve-Path -LiteralPath $AppPath).ProviderPath
    $paths = @(Join-Path $app 'Contents' 'Info.plist') + @(Get-ChildItem -LiteralPath (Join-Path $app 'Contents' 'Resources') -Recurse -File -Filter '*.strings' -Force | ForEach-Object FullName | Sort-Object -CaseSensitive)
    foreach ($path in $paths) {
        $output = & /usr/bin/plutil -lint $path 2>&1
        if ($LASTEXITCODE -ne 0) { "plutil -lint failed for $($path): $(($output | ForEach-Object { "$_" }) -join ' ')" }
    }
}

function Test-MachOFile {
    <# .SYNOPSIS True for a Mach-O binary (thin 32/64-bit, either byte order, or universal): code that must be signed. #>
    param([Parameter(Mandatory)] [string] $Path)
    $stream = [System.IO.File]::OpenRead($Path)
    try {
        $bytes = [byte[]]::new(4)
        if ($stream.Read($bytes, 0, 4) -ne 4) { return $false }
    }
    finally { $stream.Dispose() }
    $magic = [System.BitConverter]::ToString($bytes)
    # feedface / feedfacf (thin, both byte orders as stored on disk) and cafebabe (universal).
    $magic -in 'CE-FA-ED-FE', 'CF-FA-ED-FE', 'FE-ED-FA-CE', 'FE-ED-FA-CF', 'CA-FE-BA-BE'
}

function Get-MacForeignLibraryReferences {
    <#
    .SYNOPSIS
        The libraries a Mach-O file loads from places a clean Mac does not have (pure): from its `otool -L` output, the
        references under /opt/homebrew or /usr/local (Homebrew, hand-built libraries), except its own install name
        (-InstallName, `otool -D`), which is only an identifier (libAvaloniaNative.dylib carries /usr/local/lib/... there).
    #>
    param([string[]] $OtoolList = @(), [string] $InstallName)
    foreach ($line in @($OtoolList | Select-Object -Skip 1)) {
        $reference = ("$line".Trim() -split ' \(compatibility version')[0].Trim()
        if (-not $reference -or $reference -ceq $InstallName) { continue }
        if ($reference -match '^(/opt/homebrew/|/usr/local/)') { $reference }
    }
}

function Get-MacBundleLibraryProblems {
    <#
    .SYNOPSIS
        Problems of the native libraries of the bundle (T-026; empty = fine): the FFmpeg libraries must be in
        Contents/MacOS and their licence in Contents/Resources, and no Mach-O file of the bundle may load a library from
        Homebrew or /usr/local (otool).
    #>
    param([Parameter(Mandatory)] [string] $AppPath)
    $app = (Resolve-Path -LiteralPath $AppPath).ProviderPath
    $expected = @($script:MacBundle.FFmpegLibraries | ForEach-Object { "Contents/MacOS/$_" }) + "Contents/Resources/$($script:MacBundle.FFmpegLicense)"
    foreach ($relative in $expected) {
        if (-not (Test-Path -LiteralPath (Join-Path $app $relative) -PathType Leaf)) { "$app has no $relative (FFmpeg of the camera, build/FFmpeg.targets)." }
    }
    foreach ($file in @(Get-ChildItem -LiteralPath (Join-Path $app 'Contents') -Recurse -File -Force | Where-Object { Test-MachOFile $_.FullName })) {
        $list = @(& /usr/bin/otool -L $file.FullName 2>&1)
        if ($LASTEXITCODE -ne 0) { "otool -L failed for $($file.FullName): $($list -join ' ')"; continue }
        $id = @(& /usr/bin/otool -D $file.FullName 2>$null | Select-Object -Skip 1) | Select-Object -First 1
        foreach ($reference in @(Get-MacForeignLibraryReferences -OtoolList $list -InstallName "$id".Trim())) {
            "$($file.FullName) loads $reference, which a clean Mac does not have."
        }
    }
}

function Get-MacSigningOrder {
    <#
    .SYNOPSIS
        What codesign signs, inside out: every nested Mach-O file of the bundle (native libraries; sorted) except the main
        executable, then the bundle itself (which signs the main executable and seals Info.plist and the resources).
    #>
    param([Parameter(Mandatory)] [string] $AppPath)
    $app = (Resolve-Path -LiteralPath $AppPath).ProviderPath
    $main = Join-Path $app 'Contents' 'MacOS' $script:MacBundle.Executable
    $nested = @(Get-ChildItem -LiteralPath (Join-Path $app 'Contents') -Recurse -File -Force |
        Where-Object { $_.FullName -cne $main -and (Test-MachOFile $_.FullName) } |
        ForEach-Object FullName | Sort-Object -CaseSensitive)
    @($nested) + $app
}

function Get-MacAdHocSignArguments {
    <#
    .SYNOPSIS
        The codesign arguments of an ad-hoc signature (decided 2026-10-21: no Developer ID, no notarization; T-060 later):
        identity '-', replacing the signatures the libraries came with (SkiaSharp, HarfBuzz by their publisher), no
        secure timestamp (an ad-hoc signature cannot have one). T-108: with the hardened runtime (--options runtime) on
        every Mach-O file, so that dyld ignores DYLD_INSERT_LIBRARIES and the other DYLD_* variables; for the process only
        the flag of the main executable counts, the libraries get it too as notarization (T-060) will require.
    .PARAMETER Entitlements
        The entitlements file; only for the bundle (= the main executable). Libraries have no entitlements.
    #>
    param([Parameter(Mandatory)] [string] $Path, [string] $Entitlements)
    $arguments = @('--force', '--sign', '-', '--timestamp=none', '--options', 'runtime')
    if ($Entitlements) { $arguments += @('--entitlements', $Entitlements) }
    $arguments + $Path
}

function Get-MacEntitlementsPath {
    <# .SYNOPSIS The entitlements file of the main executable (T-108), build/macos/LayerPeek.entitlements of the repository. #>
    (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..' '..' $script:MacBundle.Entitlements)).ProviderPath
}

function Invoke-MacAdHocSign {
    <#
    .SYNOPSIS
        Ad-hoc signs the bundle inside out (Get-MacSigningOrder) with the hardened runtime; the bundle, which signs the
        main executable, last and with the entitlements (T-108).
    #>
    param([Parameter(Mandatory)] [string] $AppPath, [string] $Entitlements = (Get-MacEntitlementsPath))
    $order = @(Get-MacSigningOrder $AppPath)
    foreach ($path in $order) {
        $arguments = if ($path -ceq $order[-1]) { Get-MacAdHocSignArguments $path -Entitlements $Entitlements } else { Get-MacAdHocSignArguments $path }
        $output = & /usr/bin/codesign @arguments 2>&1
        if ($LASTEXITCODE -ne 0) { throw "codesign failed for $($path): $($output -join ' ')" }
    }
}

function Get-CodesignFlags {
    <#
    .SYNOPSIS
        The code directory flags from the output of codesign -d --verbose=4 (pure; the line
        'CodeDirectory v=20500 size=… flags=0x10002(adhoc,runtime) …'), or $null when there is none.
    #>
    param([AllowEmptyCollection()] [string[]] $DisplayOutput = @())
    foreach ($line in $DisplayOutput) {
        if ("$line" -cmatch '^CodeDirectory .*\bflags=0x([0-9a-fA-F]+)\b') { return [Convert]::ToInt64($Matches[1], 16) }
    }
    $null
}

function Get-EntitlementKeys {
    <#
    .SYNOPSIS
        The keys an entitlements plist grants (pure): the keys whose value is <true/>, sorted; other values are returned as
        '<key>=<element>' so that a check against an expected list fails on them. Empty text = no entitlements.
    #>
    param([AllowEmptyString()] [string] $PlistText)
    if ([string]::IsNullOrWhiteSpace($PlistText)) { return @() }
    $settings = [System.Xml.XmlReaderSettings]::new()
    $settings.DtdProcessing = [System.Xml.DtdProcessing]::Ignore
    $settings.XmlResolver = $null
    $reader = [System.Xml.XmlReader]::Create([System.IO.StringReader]::new($PlistText), $settings)
    try {
        $document = [System.Xml.XmlDocument]::new()
        $document.Load($reader)
    }
    finally {
        $reader.Dispose()
    }
    $dict = $document.SelectSingleNode('/plist/dict')
    if (-not $dict) { throw 'The entitlements are not a plist with a dict.' }
    $children = @($dict.ChildNodes | Where-Object { $_.NodeType -eq [System.Xml.XmlNodeType]::Element })
    $keys = for ($i = 0; $i -lt $children.Count; $i += 2) {
        $key = $children[$i]
        if ($key.Name -cne 'key' -or $i + 1 -ge $children.Count) { throw 'The entitlements dict is malformed.' }
        $value = $children[$i + 1]
        if ($value.Name -ceq 'true') { $key.InnerText } else { "$($key.InnerText)=$($value.Name)" }
    }
    @($keys | Sort-Object -CaseSensitive)
}

function Get-MacHardenedRuntimeProblems {
    <#
    .SYNOPSIS
        Problems of the hardened runtime of the signed bundle (T-108; empty = fine): every Mach-O file (the main executable
        and every library) is signed ad hoc with the runtime flag (0x10000), and the main executable has exactly the
        entitlements of the settings (EntitlementKeys) - so never allow-dyld-environment-variables, allow-jit or
        get-task-allow.
    #>
    param([Parameter(Mandatory)] [string] $AppPath, [string[]] $ExpectedEntitlements = $script:MacBundle.EntitlementKeys)
    $app = (Resolve-Path -LiteralPath $AppPath).ProviderPath
    $main = Join-Path $app 'Contents' 'MacOS' $script:MacBundle.Executable
    $files = @(Get-MacSigningOrder $app | Select-Object -SkipLast 1) + $main
    foreach ($file in $files) {
        $output = @(& /usr/bin/codesign -d --verbose=4 $file 2>&1 | ForEach-Object { "$_" })
        if ($LASTEXITCODE -ne 0) { "codesign -d failed for $($file): $($output -join ' ')"; continue }
        $flags = Get-CodesignFlags $output
        if ($null -eq $flags) { "codesign -d shows no code directory flags for $file."; continue }
        if (($flags -band 0x2) -eq 0) { "$file is not signed ad hoc (flags 0x$($flags.ToString('x')))." }
        if (($flags -band 0x10000) -eq 0) { "$file is signed without the hardened runtime (flags 0x$($flags.ToString('x')), expected the runtime flag 0x10000)." }
    }
    $xml = @(& /usr/bin/codesign -d --entitlements - --xml $main 2>$null) -join ''
    if ($LASTEXITCODE -ne 0) { return "codesign -d --entitlements failed for $main." }
    $actual = @(Get-EntitlementKeys $xml)
    $expected = @($ExpectedEntitlements | Sort-Object -CaseSensitive)
    if (($actual -join "`n") -cne ($expected -join "`n")) {
        "$main has the entitlements '$($actual -join ', ')', expected exactly '$($expected -join ', ')'."
    }
}

function Get-MacSignatureProblems {
    <# .SYNOPSIS codesign --verify --deep --strict of the bundle; returns problem messages (empty = valid). #>
    param([Parameter(Mandatory)] [string] $AppPath)
    $output = & /usr/bin/codesign --verify --deep --strict --verbose=2 $AppPath 2>&1
    if ($LASTEXITCODE -eq 0) { return @() }
    @("codesign --verify --deep --strict failed for $($AppPath): $(($output | ForEach-Object { "$_" }) -join ' ')")
}

function Get-MacLoadPathRules {
    <#
    .SYNOPSIS
        Where the Mach-O files of a downloaded bundle may load libraries from (T-217, pure): only the bundle (@rpath,
        @loader_path, @executable_path) and the system (/usr/lib, /System/Library). Forbidden names the places a build
        machine has and a clean Mac does not (Homebrew, /usr/local, /opt, the build output artifacts/ and the FFmpeg build
        cache LayerPeek.Build), so that a problem says where a reference points.
    #>
    param([Parameter(Mandatory)] [string] $RepoRoot, [Parameter(Mandatory)] [string] $HomePath)
    # macOS paths joined with '/' (not Join-Path, which would use '\' when the tests run on Windows).
    $folder = { param($Path) $Path.TrimEnd('/') + '/' }
    [pscustomobject]@{
        Allowed   = @('@rpath/', '@loader_path/', '@executable_path/', '/usr/lib/', '/System/Library/')
        Forbidden = [ordered]@{
            '/opt/homebrew/'                                              = 'Homebrew'
            '/usr/local/'                                                 = '/usr/local (Homebrew on Intel, hand-built libraries)'
            '/opt/'                                                       = '/opt'
            (& $folder ((& $folder $RepoRoot) + 'artifacts'))             = 'the build output artifacts/'
            (& $folder ((& $folder $HomePath) + 'Library/Caches/LayerPeek.Build')) = 'the FFmpeg build cache LayerPeek.Build'
        }
        # LC_RPATH entries: relative to the bundle only.
        RpathPrefixes = @('@executable_path', '@loader_path')
    }
}

function Get-MacLoadPathProblem {
    <# .SYNOPSIS Why a library reference of `otool -L` is not allowed by Get-MacLoadPathRules, or $null (pure). #>
    param([Parameter(Mandatory)] [string] $Reference, [Parameter(Mandatory)] $Rules)
    foreach ($prefix in $Rules.Forbidden.Keys) {
        if ($Reference.StartsWith($prefix, [StringComparison]::Ordinal)) { return "$Reference ($($Rules.Forbidden[$prefix]))" }
    }
    foreach ($prefix in $Rules.Allowed) {
        if ($Reference.StartsWith($prefix, [StringComparison]::Ordinal)) { return $null }
    }
    "$Reference (outside the bundle and the system)"
}

function Get-MacLoadCommandRpaths {
    <# .SYNOPSIS The paths of the LC_RPATH load commands in `otool -l` output (pure). #>
    param([AllowEmptyCollection()] [string[]] $OtoolLoadCommands = @())
    $inRpath = $false
    foreach ($line in $OtoolLoadCommands) {
        $text = "$line".Trim()
        if ($text -match '^cmd\s+(?<cmd>\S+)$') { $inRpath = $Matches.cmd -ceq 'LC_RPATH'; continue }
        if ($inRpath -and $text -match '^path\s+(?<path>.+?)\s+\(offset \d+\)$') { $Matches.path; $inRpath = $false }
    }
}

function Get-MacMachOLoadPathProblems {
    <#
    .SYNOPSIS
        Load path problems of one Mach-O file (pure; T-217): every `otool -L` reference except its own install name
        (-InstallName, `otool -D`: only an identifier) must pass Get-MacLoadPathProblem, every LC_RPATH of `otool -l` must
        start with @executable_path or @loader_path.
    #>
    param(
        [Parameter(Mandatory)] [string] $File,
        [AllowEmptyCollection()] [string[]] $OtoolList = @(),
        [AllowEmptyCollection()] [string[]] $OtoolLoadCommands = @(),
        [string] $InstallName,
        [Parameter(Mandatory)] $Rules
    )
    # The references are the indented lines; a universal file has one header line "<path> (architecture <arch>):" per
    # architecture.
    foreach ($line in @($OtoolList | Where-Object { "$_" -match '^\s' })) {
        $reference = ("$line".Trim() -split ' \(compatibility version')[0].Trim()
        if (-not $reference -or $reference -ceq $InstallName) { continue }
        $problem = Get-MacLoadPathProblem -Reference $reference -Rules $Rules
        if ($problem) { "$File loads $problem." }
    }
    foreach ($rpath in @(Get-MacLoadCommandRpaths $OtoolLoadCommands)) {
        if (-not ($Rules.RpathPrefixes | Where-Object { $rpath -ceq $_ -or $rpath.StartsWith("$_/", [StringComparison]::Ordinal) })) {
            "$File has the LC_RPATH $rpath (only @executable_path and @loader_path are allowed)."
        }
    }
}

function Get-MacBundleLoadPathProblems {
    <# .SYNOPSIS Get-MacMachOLoadPathProblems of every Mach-O file of a bundle (otool -L, -D and -l); empty = fine. #>
    param([Parameter(Mandatory)] [string] $AppPath, [Parameter(Mandatory)] $Rules)
    $app = (Resolve-Path -LiteralPath $AppPath).ProviderPath
    foreach ($file in @(Get-ChildItem -LiteralPath (Join-Path $app 'Contents') -Recurse -File -Force | Where-Object { Test-MachOFile $_.FullName })) {
        $list = @(& /usr/bin/otool -L $file.FullName 2>&1 | ForEach-Object { "$_" })
        if ($LASTEXITCODE -ne 0) { "otool -L failed for $($file.FullName): $($list -join ' ')"; continue }
        $commands = @(& /usr/bin/otool -l $file.FullName 2>&1 | ForEach-Object { "$_" })
        if ($LASTEXITCODE -ne 0) { "otool -l failed for $($file.FullName)."; continue }
        $id = @(& /usr/bin/otool -D $file.FullName 2>$null | Select-Object -Skip 1) | Select-Object -First 1
        Get-MacMachOLoadPathProblems -File $file.FullName.Substring($app.Length + 1) -OtoolList $list -OtoolLoadCommands $commands -InstallName "$id".Trim() -Rules $Rules
    }
}

function Get-MacReleasePlistProblems {
    <#
    .SYNOPSIS
        Problems of the Info.plist of a released bundle (T-217, pure; XML text, e.g. from plutil -convert xml1): both
        versions equal the build version, the bundle identifier of build/macos/Info.plist, LSUIElement true.
    #>
    param([Parameter(Mandatory)] [string] $PlistText, [Parameter(Mandatory)] [string] $Version, [Parameter(Mandatory)] [string] $BundleIdentifier)
    try { $entries = Get-PlistEntries -Text $PlistText }
    catch { return "Info.plist is no property list: $($_.Exception.Message)" }
    $value = { param($Key) if ($entries.Contains($Key)) { $entries[$Key].InnerText } else { $null } }
    foreach ($key in 'CFBundleShortVersionString', 'CFBundleVersion') {
        if ((& $value $key) -cne $Version) { "Info.plist $key is '$(& $value $key)', expected the build version $Version." }
    }
    if ((& $value 'CFBundleIdentifier') -cne $BundleIdentifier) { "Info.plist CFBundleIdentifier is '$(& $value 'CFBundleIdentifier')', expected $BundleIdentifier." }
    if (-not $entries.Contains('LSUIElement') -or $entries['LSUIElement'].Name -cne 'true') { 'Info.plist does not set LSUIElement to true (the app would get a Dock icon).' }
}

function Get-MacDiskImageArguments {
    <#
    .SYNOPSIS
        hdiutil create of the .dmg (pure): a compressed read-only image (UDZO) of a staging folder with the app and the link
        to /Applications, HFS+ (readable by every supported macOS), the volume named LayerPeek.
    #>
    param([Parameter(Mandatory)] [string] $SourceFolder, [Parameter(Mandatory)] [string] $Destination, [string] $VolumeName = $script:MacBundle.VolumeName)
    @('create', '-volname', $VolumeName, '-srcfolder', $SourceFolder, '-fs', 'HFS+', '-format', 'UDZO', '-imagekey', 'zlib-level=9', '-nospotlight', '-quiet', $Destination)
}

function New-MacDiskImage {
    <#
    .SYNOPSIS
        The .dmg with the signed app and a link to /Applications (drag to install). The app is copied with ditto, which
        keeps the signature intact; the staging folder is deleted. hdiutil verify checks the image. Mounts nothing.
    #>
    param([Parameter(Mandatory)] [string] $AppPath, [Parameter(Mandatory)] [string] $Destination, [Parameter(Mandatory)] [string] $WorkDirectory)
    if (Test-Path -LiteralPath $Destination) { throw "Disk image already exists: $Destination" }
    $stage = Join-Path $WorkDirectory 'dmg'
    if (Test-Path -LiteralPath $stage) { Remove-Item -LiteralPath $stage -Recurse -Force }
    $null = New-Item -ItemType Directory -Path $stage
    try {
        & /usr/bin/ditto $AppPath (Join-Path $stage (Split-Path -Leaf $AppPath))
        if ($LASTEXITCODE -ne 0) { throw "ditto failed with exit code $LASTEXITCODE." }
        $null = New-Item -ItemType SymbolicLink -Path (Join-Path $stage 'Applications') -Target '/Applications'
        $arguments = Get-MacDiskImageArguments -SourceFolder $stage -Destination $Destination
        & /usr/bin/hdiutil @arguments
        if ($LASTEXITCODE -ne 0) { throw "hdiutil create failed with exit code $LASTEXITCODE." }
        $null = & /usr/bin/hdiutil verify -quiet $Destination 2>&1
        if ($LASTEXITCODE -ne 0) { throw "hdiutil verify failed for $Destination (exit code $LASTEXITCODE)." }
    }
    finally { Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction SilentlyContinue }
    $Destination
}

function Get-LaunchServicesAppType {
    <#
    .SYNOPSIS
        The LaunchServices type of a running process from the output of 'lsappinfo list' (pure): "Foreground" (an app with
        a Dock icon), "UIElement" (an agent app, LSUIElement: no Dock icon) or "BackgroundOnly"; $null when the process is
        not listed (it has not checked in with LaunchServices).
    #>
    param([Parameter(Mandatory)] [AllowEmptyCollection()] [AllowEmptyString()] [string[]] $ListOutput, [Parameter(Mandatory)] [int] $ProcessId)
    foreach ($line in $ListOutput) {
        if ($line -match "^\s*pid = $ProcessId\b.*\btype=`"(?<type>[^`"]+)`"") { return $Matches.type }
    }
    $null
}

function Get-LaunchServicesRegistration {
    <#
    .SYNOPSIS
        Whether LaunchServices has the bundle at exactly this path registered, from the output of 'lsregister -dump'
        (pure). Starting an app bundle registers it; the smoke check removes a registration that its own run created.
    #>
    param([Parameter(Mandatory)] [AllowEmptyCollection()] [AllowEmptyString()] [string[]] $DumpOutput, [Parameter(Mandatory)] [string] $BundlePath)
    $pattern = '^\s*path:\s+' + [regex]::Escape($BundlePath.TrimEnd('/')) + '/?(\s+\(0x[0-9a-f]+\))?\s*$'
    [bool] ($DumpOutput | Where-Object { $_ -match $pattern })
}

function Get-GitRemotes {
    <# .SYNOPSIS Ordered dictionary remote name -> fetch URL of a repository. #>
    param([Parameter(Mandatory)] [string] $RepoRoot)
    $names = Invoke-Git $RepoRoot @('remote')
    if ($names.ExitCode -ne 0) { throw "git remote failed: $($names.Error)" }
    $remotes = [ordered]@{}
    foreach ($name in @($names.Output | Where-Object { $_ })) {
        $url = Invoke-Git $RepoRoot @('remote', 'get-url', $name)
        if ($url.ExitCode -ne 0) { continue }
        $value = $url.Output | Select-Object -First 1
        if (-not (Get-GitHubRepository "$value")) {
            # get-url applies url.<base>.insteadOf; when that rewrites a GitHub URL to something else (e.g. a local
            # mirror in the Pester tests), the configured URL still names the GitHub repository.
            $configured = Invoke-Git $RepoRoot @('config', '--get', "remote.$name.url")
            if ($configured.ExitCode -eq 0 -and (Get-GitHubRepository "$($configured.Output | Select-Object -First 1)")) { $value = $configured.Output | Select-Object -First 1 }
        }
        $remotes[$name] = $value
    }
    $remotes
}

function Resolve-ReleaseRemote {
    <#
    .SYNOPSIS
        Pure choice of the git remote whose tag and main branch are checked, and of the GitHub repository the release
        goes to. Without -Repository: remote 'origin' and its repository. With -Repository owner/name (e.g. a trial
        repository): the single remote pointing to that GitHub repository, so that the git checks and the release always
        concern the same repository. Returns Remote, Repository and Problem ($null = OK).
    #>
    param([Parameter(Mandatory)] [System.Collections.IDictionary] $Remotes, [string] $Repository)
    function Result($remote, $repo, $problem) { [pscustomobject]@{ Remote = $remote; Repository = $repo; Problem = $problem } }
    if (-not $Repository) {
        if (-not $Remotes.Contains('origin')) { return Result $null $null 'Remote origin is not configured.' }
        $repo = Get-GitHubRepository $Remotes['origin']
        if (-not $repo) { return Result $null $null 'Remote origin is not a GitHub repository.' }
        return Result 'origin' $repo $null
    }
    if ($Repository -notmatch '^[A-Za-z0-9-]+/[A-Za-z0-9._-]+$') { return Result $null $null "-Repo '$Repository' is not in the form owner/name." }
    $matching = @($Remotes.Keys | Where-Object { (Get-GitHubRepository $Remotes[$_]) -eq $Repository })
    if ($matching.Count -eq 0) {
        return Result $null $Repository "No git remote points to github.com/$Repository. Add one, e.g.: git remote add trial https://github.com/$Repository.git"
    }
    if ($matching.Count -gt 1) {
        return Result $null $Repository "Several git remotes point to github.com/$($Repository): $($matching -join ', '). Keep one."
    }
    Result $matching[0] (Get-GitHubRepository $Remotes[$matching[0]]) $null
}

function Get-ReleasePreflight {
    <#
    .SYNOPSIS
        Checks shared by release-upload.ps1 and release-publish.ps1: version source, git state of HEAD (clean, tagged,
        tag on the remote, contained in its main branch), GitHub CLI and the GitHub repository. The remote is origin,
        or with -Repository the remote of that repository (Resolve-ReleaseRemote). Reads only.
        Returns Version, Tag, Repository, Remote, GitState and Problems (empty = OK).
    #>
    param([Parameter(Mandatory)] [string] $RepoRoot, [string] $Repository)
    $problems = [System.Collections.Generic.List[string]]::new()
    $version = Get-SourceVersion (Join-Path $RepoRoot 'Directory.Build.props')
    $tag = ConvertTo-ReleaseTag $version

    $target = Resolve-ReleaseRemote -Remotes (Get-GitRemotes $RepoRoot) -Repository $Repository
    if ($target.Problem) { $problems.Add($target.Problem) }
    $state = Get-ReleaseGitState -RepoRoot $RepoRoot -Tag $tag -Remote $target.Remote
    foreach ($problem in @(Get-ReleaseGitProblems -State $state -Version $version)) { $problems.Add($problem) }
    foreach ($problem in @(Get-GhProblems)) { $problems.Add($problem) }

    [pscustomobject]@{
        Version    = $version
        Tag        = $tag
        Repository = $target.Repository
        Remote     = $target.Remote
        GitState   = $state
        Problems   = $problems
    }
}

function Write-Problems {
    <# .SYNOPSIS Prints all problems and a refusal line; returns nothing. #>
    param([Parameter(Mandatory)] [AllowEmptyCollection()] [string[]] $Problems, [Parameter(Mandatory)] [string] $Action)
    Write-Host "$Action REFUSED ($($Problems.Count) problem(s)):" -ForegroundColor Red
    foreach ($problem in $Problems) { Write-Host "  - $problem" -ForegroundColor Red }
}

# MSVC component of the Visual Studio (Build Tools) installation that the Native AOT publish of a Windows RID needs: the
# ILCompiler targets look it up with vswhere -requires (Microsoft.NETCore.Native.Windows.targets). Cross-compiling from
# x64 to ARM64 needs "C++ ARM64/ARM64EC build tools" (Microsoft Learn, Native AOT "Cross-compilation", T-224).
$script:MsvcToolchainComponents = [ordered]@{
    'win-x64'   = 'Microsoft.VisualStudio.Component.VC.Tools.x86.x64'
    'win-arm64' = 'Microsoft.VisualStudio.Component.VC.Tools.ARM64'
}

function Get-MsvcToolchainComponent {
    <# .SYNOPSIS The MSVC component id the AOT publish of a Windows RID needs; $null for a RID without one. #>
    param([Parameter(Mandatory)] [string] $Runtime)
    if ($script:MsvcToolchainComponents.Contains($Runtime)) { $script:MsvcToolchainComponents[$Runtime] } else { $null }
}

function Get-NativeToolchainProblems {
    <#
    .SYNOPSIS
        Checks the Native AOT toolchain of the requested RIDs before a long build (docs/prerequisites.md): Xcode Command
        Line Tools on macOS, the MSVC component of every Windows RID (Get-MsvcToolchainComponent), on Linux Podman or
        Docker for the build container (T-255: clang and the rest are in the image). Returns problem messages. Reads only
        (xcrun, vswhere, PATH).
    .PARAMETER VswherePath
        vswhere to ask; default the one of the Visual Studio Installer. The tests pass a stand-in script.
    #>
    param([Parameter(Mandatory)] [string[]] $Runtimes, [Parameter(Mandatory)] [string] $HostOs, [string] $VswherePath)
    $problems = [System.Collections.Generic.List[string]]::new()
    if ($HostOs -eq 'macos') {
        $found = $false
        if (Get-Command xcrun -ErrorAction SilentlyContinue) {
            $null = & xcrun --find clang 2>&1
            $found = $LASTEXITCODE -eq 0
        }
        if (-not $found) { $problems.Add('Xcode Command Line Tools are missing (xcode-select --install). See docs/prerequisites.md.') }
        return $problems.ToArray()
    }
    if ($HostOs -eq 'linux') {
        if (-not (Get-LinuxContainerEngine)) {
            $problems.Add('Neither Podman nor Docker is installed: the Linux release is built in the build container (build/linux/container.sh). See docs/prerequisites.md, section Linux.')
        }
        return $problems.ToArray()
    }
    $vswhere = if ($VswherePath) { $VswherePath } else { Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio' 'Installer' 'vswhere.exe' }
    if (-not (Test-Path -LiteralPath $vswhere)) {
        $problems.Add("Visual Studio Build Tools are missing ($vswhere not found). See docs/prerequisites.md.")
        return $problems.ToArray()
    }
    foreach ($rid in $Runtimes) {
        $component = Get-MsvcToolchainComponent $rid
        if (-not $component) {
            $problems.Add("No MSVC component is known for '$rid' (known: $($script:MsvcToolchainComponents.Keys -join ', ')).")
            continue
        }
        $found = @(& $vswhere -products * -requires $component -property installationPath)
        if ($LASTEXITCODE -ne 0 -or -not ($found | Where-Object { $_ })) {
            $problems.Add("The MSVC component $component needed for the $rid AOT publish is not installed. See docs/prerequisites.md.")
        }
    }
    $problems.ToArray()
}

# Machine type (IMAGE_FILE_HEADER.Machine) of the exe and the native DLLs of a Windows publish folder (T-224). Every
# NuGet package and FFmpeg build must deliver its native files for the RID; a file of another architecture fails only
# when it is loaded (on the device), so the build checks the headers.
$script:WindowsRuntimeMachines = [ordered]@{
    'win-x64'   = 0x8664
    'win-arm64' = 0xAA64
}
$script:PeMachineNames = @{ 0x014C = 'x86'; 0x01C4 = 'ARM'; 0x8664 = 'x64'; 0xAA64 = 'ARM64' }

function Get-PeMachine {
    <#
    .SYNOPSIS The machine type of the COFF header of a PE image (exe, dll); $null when the file is not a PE image.
    .DESCRIPTION Reads only the DOS header ("MZ", e_lfanew at 0x3C), the "PE\0\0" signature and the following 16-bit field.
    #>
    param([Parameter(Mandatory)] [string] $Path)
    $stream = [System.IO.File]::OpenRead($Path)
    try {
        $reader = [System.IO.BinaryReader]::new($stream)
        if ($stream.Length -lt 0x40 -or $reader.ReadUInt16() -ne 0x5A4D) { return $null }
        $stream.Position = 0x3C
        $offset = $reader.ReadUInt32()
        if ($offset -gt $stream.Length - 6) { return $null }
        $stream.Position = $offset
        if ($reader.ReadUInt32() -ne 0x00004550) { return $null }
        [int] $reader.ReadUInt16()
    }
    finally { $stream.Dispose() }
}

function Format-PeMachine {
    <# .SYNOPSIS 'ARM64 (0xAA64)' for a known machine type, '0x1234' for another. #>
    param([Parameter(Mandatory)] [int] $Machine)
    $number = '0x{0:X4}' -f $Machine
    if ($script:PeMachineNames.ContainsKey($Machine)) { "$($script:PeMachineNames[$Machine]) ($number)" } else { $number }
}

function Get-PublishArchitectureCheck {
    <#
    .SYNOPSIS
        Checks that the exe and every DLL of a Windows publish folder (also in subfolders) are PE images of the RID's
        architecture (win-x64: x64 0x8664, win-arm64: ARM64 0xAA64). Reads only.
        Meant for Native AOT publish folders, which hold only native files: an IL-only (AnyCPU) managed DLL has the machine
        type x86 0x014C and would be reported.
    .OUTPUTS
        Expected (the expected machine type as text), Files (checked files, relative, sorted) and Problems (empty = all fit).
    #>
    param(
        [Parameter(Mandatory)] [string] $Directory,
        [Parameter(Mandatory)] [string] $Runtime,
        [string] $ExecutableName = 'LayerPeek.exe'
    )
    $problems = [System.Collections.Generic.List[string]]::new()
    if (-not $script:WindowsRuntimeMachines.Contains($Runtime)) {
        $problems.Add("No PE machine type is known for runtime '$Runtime' (known: $($script:WindowsRuntimeMachines.Keys -join ', ')).")
        return [pscustomobject]@{ Expected = $null; Files = @(); Problems = $problems.ToArray() }
    }
    $expected = $script:WindowsRuntimeMachines[$Runtime]
    $expectedText = Format-PeMachine $expected
    $root = (Resolve-Path -LiteralPath $Directory).ProviderPath.TrimEnd([System.IO.Path]::DirectorySeparatorChar, [System.IO.Path]::AltDirectorySeparatorChar)
    if (-not (Test-Path -LiteralPath (Join-Path $root $ExecutableName) -PathType Leaf)) { $problems.Add("$ExecutableName is missing in $root.") }
    $files = [System.Collections.Generic.List[string]]::new()
    foreach ($file in @(Get-ChildItem -LiteralPath $root -Recurse -File -Force | Where-Object { $_.Extension -in '.exe', '.dll' })) {
        $files.Add($file.FullName.Substring($root.Length + 1))
    }
    $files.Sort([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($name in $files) {
        $machine = Get-PeMachine (Join-Path $root $name)
        if ($null -eq $machine) { $problems.Add("$name is not a PE image.") }
        elseif ($machine -ne $expected) { $problems.Add("$name is $(Format-PeMachine $machine), expected $expectedText for $Runtime.") }
    }
    [pscustomobject]@{ Expected = $expectedText; Files = $files.ToArray(); Problems = $problems.ToArray() }
}

function Get-ReleaseBuildOutput {
    <#
    .SYNOPSIS
        The output of scripts/release-build.ps1 for a version (artifacts/release/<version>), checked for an upload of the
        commit Head: build marker (Get-BuildInfoProblems), checksum file and the SHA256 of every file.
    .OUTPUTS
        DistDirectory, BuildInfo, Files (Name and Sha256 of every file to upload including the checksum file; empty when
        the marker does not fit) and Problems (empty = this output can be uploaded).
    #>
    param([Parameter(Mandatory)] [string] $RepoRoot, [Parameter(Mandatory)] [string] $Version, [Parameter(Mandatory)] [string] $Head)
    $releaseDir = Join-Path $RepoRoot 'artifacts' 'release' $Version
    $distDir = Join-Path $releaseDir 'dist'
    $buildInfoPath = Get-BuildInfoPath $releaseDir
    $buildInfo = if (Test-Path -LiteralPath $buildInfoPath -PathType Leaf) { Get-Content -LiteralPath $buildInfoPath -Raw | ConvertFrom-Json } else { $null }
    $distFiles = if (Test-Path -LiteralPath $distDir) { @(Get-ChildItem -LiteralPath $distDir -File -Force | ForEach-Object Name) } else { @() }
    $problems = [System.Collections.Generic.List[string]]::new()
    $markerProblems = @(Get-BuildInfoProblems -BuildInfo $buildInfo -Version $Version -Head $Head -DistFiles @($distFiles))
    foreach ($problem in $markerProblems) { $problems.Add($problem) }
    $files = @()
    if ($buildInfo -and $markerProblems.Count -eq 0) {
        $sumsPath = Join-Path $distDir $buildInfo.ChecksumFile
        foreach ($problem in @(Get-Sha256SumsProblems $sumsPath)) { $problems.Add($problem) }
        foreach ($file in @($buildInfo.Files)) {
            if ((Get-FileSha256 (Join-Path $distDir $file.Name)) -ne $file.Sha256) { $problems.Add("$($file.Name) changed after the build. Rebuild.") }
        }
        $files = @($buildInfo.Files | ForEach-Object { [pscustomobject]@{ Name = $_.Name; Sha256 = $_.Sha256 } }) +
            [pscustomobject]@{ Name = $buildInfo.ChecksumFile; Sha256 = Get-FileSha256 $sumsPath }
    }
    [pscustomobject]@{ DistDirectory = $distDir; BuildInfo = $buildInfo; Files = $files; Problems = $problems.ToArray() }
}

# ---------------------------------------------------------------------------------------------------------------------
# Release orchestrator (scripts/release.ps1): Gitflow steps 1 and 2 of docs/release.md, then build and draft upload.
# The facts are collected by Get-ReleaseFlowFacts (read-only git, gh and file queries); Get-ReleaseFlowPlan decides
# purely from them which steps are already done (resume) and what blocks the remaining ones.
# ---------------------------------------------------------------------------------------------------------------------

function Get-ReleaseVersionProblems {
    <#
    .SYNOPSIS
        Pure check of the version to release: plain X.Y.Z, greater than every existing release tag (its own tag excluded,
        so that a resumed release passes) and not lower than <Version> on develop. Returns problem messages.
    #>
    param(
        [AllowNull()] [AllowEmptyString()] [string] $Version,
        [AllowNull()] [AllowEmptyCollection()] [string[]] $ExistingTags = @(),
        [AllowNull()] [AllowEmptyString()] [string] $SourceVersion
    )
    $problems = [System.Collections.Generic.List[string]]::new()
    if (-not (Test-ReleaseVersion $Version)) {
        $problems.Add("'$Version' is not a version in the form X.Y.Z (e.g. 0.1.0).")
        return $problems.ToArray()
    }
    $own = ConvertTo-ReleaseTag $Version
    $released = @($ExistingTags | Where-Object { $_ -and $_ -cne $own } | ForEach-Object { Get-VersionFromTag $_ } | Where-Object { $_ } |
        ForEach-Object { [version] $_ } | Sort-Object -Descending)
    if ($released.Count -gt 0 -and [version] $Version -le $released[0]) {
        $problems.Add("Version $Version is not greater than the latest release tag v$($released[0]).")
    }
    if ((Test-ReleaseVersion $SourceVersion) -and [version] $Version -lt [version] $SourceVersion) {
        $problems.Add("Version $Version is lower than <Version> $SourceVersion on develop.")
    }
    $problems.ToArray()
}

function Get-VersionFromPropsText {
    <# .SYNOPSIS The single <Version> value of a Directory.Build.props text; $null when there is not exactly one. #>
    param([AllowNull()] [AllowEmptyString()] [string] $Text)
    $found = [regex]::Matches("$Text", '<Version>\s*(?<v>[^<]*?)\s*</Version>')
    if ($found.Count -ne 1) { return $null }
    $found[0].Groups['v'].Value
}

function Set-SourceVersionText {
    <# .SYNOPSIS Pure: the Directory.Build.props text with its single <Version> set to Version (everything else unchanged). #>
    param([Parameter(Mandatory)] [AllowEmptyString()] [string] $Text, [Parameter(Mandatory)] [string] $Version)
    if (-not (Test-ReleaseVersion $Version)) { throw "'$Version' is not a version in the form X.Y.Z." }
    $pattern = '(?<open><Version>)\s*[^<]*?\s*(?<close></Version>)'
    $count = [regex]::Matches($Text, $pattern).Count
    if ($count -ne 1) { throw "Expected exactly one <Version> in Directory.Build.props, found $count." }
    [regex]::Replace($Text, $pattern, { param($m) "$($m.Groups['open'].Value)$Version$($m.Groups['close'].Value)" })
}

function ConvertTo-ReleaseChangelog {
    <#
    .SYNOPSIS
        Pure: the CHANGELOG.md text (Keep a Changelog) with the release date for Version.
    .DESCRIPTION
        - A section '## [X.Y.Z]' (with '- unreleased', another placeholder, a date, or an en/em dash instead of '-') gets
          the heading '## [X.Y.Z] - <Date>'. [Unreleased] must be empty then (entries in both are not merged automatically).
        - Without such a section the entries of '## [Unreleased]' move into a new section '## [X.Y.Z] - <Date>' right
          below it, and '## [Unreleased]' stays on top. Sub-headings without entries (an empty '### Fixed' template) and
          a preamble without entries (e.g. a comment) stay under [Unreleased]; only sub-sections with entries move.
        - Link references: '[Unreleased]: <base>/compare/vA.B.C...HEAD' (A.B.C other than X.Y.Z) becomes
          '<base>/compare/vX.Y.Z...HEAD', and '[X.Y.Z]: <base>/compare/vA.B.C...vX.Y.Z' is added below it when missing.
        Every line keeps its own line ending; new lines get the most frequent line ending of the file. Throws when there is
        nothing to release or the file is ambiguous.
    .OUTPUTS
        Text, Change ('Dated', 'Redated', 'Unchanged' or 'Moved'), OldHeading, NewHeading.
    #>
    param(
        [Parameter(Mandatory)] [AllowEmptyString()] [string] $Text,
        [Parameter(Mandatory)] [string] $Version,
        [Parameter(Mandatory)] [string] $Date
    )
    if (-not (Test-ReleaseVersion $Version)) { throw "'$Version' is not a version in the form X.Y.Z." }
    $parsed = [datetime]::MinValue
    if (-not ($Date -match '^\d{4}-\d{2}-\d{2}$' -and [datetime]::TryParseExact($Date, 'yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::None, [ref]$parsed))) {
        throw "Release date '$Date' is not in the form YYYY-MM-DD."
    }

    # One record per line: its text and its own line ending ('' for a last line without one).
    $rec = [System.Collections.Generic.List[object]]::new()
    $position = 0
    while ($position -lt $Text.Length) {
        $next = $Text.IndexOfAny([char[]]"`r`n", $position)
        if ($next -lt 0) { $rec.Add([pscustomobject]@{ T = $Text.Substring($position); E = '' }); break }
        $eol = if ($Text[$next] -eq "`r" -and $next + 1 -lt $Text.Length -and $Text[$next + 1] -eq "`n") { "`r`n" } else { [string]$Text[$next] }
        $rec.Add([pscustomobject]@{ T = $Text.Substring($position, $next - $position); E = $eol })
        $position = $next + $eol.Length
    }
    $endsWithNewline = $rec.Count -gt 0 -and $rec[$rec.Count - 1].E -ne ''
    $dominant = @($rec | Where-Object E | Group-Object E -NoElement | Sort-Object Count -Descending | Select-Object -First 1 | ForEach-Object Name)
    $newline = if ($dominant.Count -gt 0) { $dominant[0] } else { "`n" }
    function Line([string] $T) { [pscustomobject]@{ T = $T; E = $newline } }

    $escaped = [regex]::Escape($Version)
    $dash = '[-–—]'
    $versionHeading = '^##\s+\[' + $escaped + '\](?:\s+' + $dash + '\s+(?<date>.*?))?\s*$'
    $linkReference = '^\[(Unreleased|\d+\.\d+\.\d+)\]:\s'
    $newHeading = "## [$Version] - $Date"

    function Find([string] $Pattern) { @(for ($i = 0; $i -lt $rec.Count; $i++) { if ($rec[$i].T -match $Pattern) { $i } }) }
    function BodyEnd([int] $Start) {
        # The body of a section ends before the next '## ' heading or the link references at the end of the file.
        for ($i = $Start + 1; $i -lt $rec.Count; $i++) { if ($rec[$i].T -match '^##\s' -or $rec[$i].T -match $linkReference) { return $i } }
        $rec.Count
    }
    function IsEntry([string] $T) { -not ([string]::IsNullOrWhiteSpace($T) -or $T.TrimStart() -match '^(#|<!--)' -or $T -match $linkReference) }
    function HasEntries([int] $Start) {
        for ($i = $Start + 1; $i -lt (BodyEnd $Start); $i++) { if (IsEntry $rec[$i].T) { return $true } }
        $false
    }
    function Trimmed([object[]] $Block) {
        $list = [System.Collections.Generic.List[object]]::new()
        foreach ($r in $Block) { $list.Add($r) }
        while ($list.Count -gt 0 -and [string]::IsNullOrWhiteSpace($list[0].T)) { $list.RemoveAt(0) }
        while ($list.Count -gt 0 -and [string]::IsNullOrWhiteSpace($list[$list.Count - 1].T)) { $list.RemoveAt($list.Count - 1) }
        , $list.ToArray()
    }

    $unreleased = @(Find '^##\s+\[Unreleased\]\s*$')
    if ($unreleased.Count -eq 0) { throw "CHANGELOG.md has no '## [Unreleased]' section." }
    if ($unreleased.Count -gt 1) { throw "CHANGELOG.md has $($unreleased.Count) '## [Unreleased]' sections; keep exactly one." }
    $sections = @(Find $versionHeading)
    if ($sections.Count -gt 1) { throw "CHANGELOG.md has $($sections.Count) sections for version $Version; keep exactly one." }
    $unreleasedHasEntries = HasEntries $unreleased[0]

    if ($sections.Count -eq 1) {
        $index = $sections[0]
        if ($unreleasedHasEntries) {
            throw "CHANGELOG.md has entries both under [Unreleased] and under [$Version]. Move them into one section by hand."
        }
        if (-not (HasEntries $index)) { throw "Section [$Version] in CHANGELOG.md is empty. Write the release notes of $Version first." }
        $oldHeading = $rec[$index].T
        $null = $oldHeading -match $versionHeading
        $oldDate = if ($Matches.ContainsKey('date')) { $Matches.date } else { '' }
        $change = if ($oldDate -ceq $Date -and $oldHeading -ceq $newHeading) { 'Unchanged' } elseif ($oldDate -match '^\d{4}-\d{2}-\d{2}$') { 'Redated' } else { 'Dated' }
        $rec[$index].T = $newHeading
    }
    else {
        if (-not $unreleasedHasEntries) {
            throw "CHANGELOG.md has no entries for $($Version): neither a section '## [$Version]' nor entries under '## [Unreleased]'. Write the release notes first."
        }
        $start = $unreleased[0]
        $end = BodyEnd $start
        $oldHeading = $rec[$start].T
        $change = 'Moved'
        # Blocks: a preamble before the first '###' and one block per '###' sub-section.
        $blocks = [System.Collections.Generic.List[object]]::new()
        $current = [System.Collections.Generic.List[object]]::new()
        for ($i = $start + 1; $i -lt $end; $i++) {
            if ($rec[$i].T -match '^###\s' -and $current.Count -gt 0) { $blocks.Add($current.ToArray()); $current = [System.Collections.Generic.List[object]]::new() }
            $current.Add($rec[$i])
        }
        if ($current.Count -gt 0) { $blocks.Add($current.ToArray()) }
        $kept = @(); $moved = @()
        foreach ($block in $blocks) {
            $trimmed = Trimmed $block
            if ($trimmed.Count -eq 0) { continue }
            if (@($trimmed | Where-Object { IsEntry $_.T }).Count -gt 0) { $moved += , $trimmed } else { $kept += , $trimmed }
        }
        $body = [System.Collections.Generic.List[object]]::new()
        $body.Add((Line ''))
        foreach ($block in $kept) { foreach ($r in $block) { $body.Add($r) }; $body.Add((Line '')) }
        $body.Add((Line $newHeading))
        $body.Add((Line ''))
        foreach ($block in $moved) { foreach ($r in $block) { $body.Add($r) }; $body.Add((Line '')) }
        # A blank line separates the section from what follows; at the end of the file there is nothing to separate.
        if ($end -ge $rec.Count) { $body.RemoveAt($body.Count - 1) }
        $rec.RemoveRange($start + 1, $end - $start - 1)
        $rec.InsertRange($start + 1, $body)
    }

    $links = @(Find '^\[Unreleased\]:\s*\S+/compare/v\d+\.\d+\.\d+\.\.\.HEAD\s*$')
    if ($links.Count -eq 1) {
        $null = $rec[$links[0]].T -match '^\[Unreleased\]:\s*(?<base>\S+)/compare/v(?<previous>\d+\.\d+\.\d+)\.\.\.HEAD\s*$'
        $base = $Matches.base
        $previous = $Matches.previous
        if ($previous -cne $Version) {
            $rec[$links[0]].T = "[Unreleased]: $base/compare/v$Version...HEAD"
            if (@(Find ('^\[' + $escaped + '\]:\s')).Count -eq 0) { $rec.Insert($links[0] + 1, (Line "[$Version]: $base/compare/v$previous...v$Version")) }
        }
    }

    # Line endings: every line but the last has one; the last keeps the state of the original file.
    for ($i = 0; $i -lt $rec.Count - 1; $i++) { if ($rec[$i].E -eq '') { $rec[$i].E = $newline } }
    if ($rec.Count -gt 0) {
        $last = $rec[$rec.Count - 1]
        if (-not $endsWithNewline) { $last.E = '' } elseif ($last.E -eq '') { $last.E = $newline }
    }
    $builder = [System.Text.StringBuilder]::new()
    foreach ($r in $rec) { $null = $builder.Append($r.T).Append($r.E) }
    [pscustomobject]@{ Text = $builder.ToString(); Change = $change; OldHeading = $oldHeading; NewHeading = $newHeading }
}

function ConvertFrom-ReleaseTextBytes {
    <# .SYNOPSIS UTF-8 text of bytes and whether they start with a byte order mark (kept when written back). #>
    param([Parameter(Mandatory)] [AllowEmptyCollection()] [byte[]] $Bytes)
    $bom = $Bytes.Length -ge 3 -and $Bytes[0] -eq 0xEF -and $Bytes[1] -eq 0xBB -and $Bytes[2] -eq 0xBF
    $offset = if ($bom) { 3 } else { 0 }
    [pscustomobject]@{ Text = [System.Text.UTF8Encoding]::new($false, $true).GetString($Bytes, $offset, $Bytes.Length - $offset); Bom = $bom }
}

function Read-ReleaseTextFile {
    <# .SYNOPSIS UTF-8 text of a file and whether it starts with a byte order mark (kept when the file is written back). #>
    param([Parameter(Mandatory)] [string] $Path)
    ConvertFrom-ReleaseTextBytes ([System.IO.File]::ReadAllBytes($Path))
}

function Write-ReleaseTextFile {
    <# .SYNOPSIS Writes UTF-8 text, with a byte order mark only when Bom is set. #>
    param([Parameter(Mandatory)] [string] $Path, [Parameter(Mandatory)] [AllowEmptyString()] [string] $Text, [bool] $Bom = $false)
    [System.IO.File]::WriteAllText($Path, $Text, [System.Text.UTF8Encoding]::new($Bom))
}

function Read-GitBlobText {
    <#
    .SYNOPSIS
        Text of a file in a commit (Spec 'commit:path'), byte-exact from git cat-file blob (not through the decoding of the
        PowerShell pipeline), as ConvertFrom-ReleaseTextBytes. $null when the file does not exist there.
    #>
    param([Parameter(Mandatory)] [string] $RepoRoot, [Parameter(Mandatory)] [string] $Spec)
    $info = [System.Diagnostics.ProcessStartInfo]::new('git')
    foreach ($argument in @('-C', $RepoRoot, 'cat-file', 'blob', $Spec)) { $info.ArgumentList.Add($argument) }
    $info.RedirectStandardOutput = $true
    $info.RedirectStandardError = $true
    $info.UseShellExecute = $false
    $process = [System.Diagnostics.Process]::Start($info)
    try {
        $errorText = $process.StandardError.ReadToEndAsync()
        $buffer = [System.IO.MemoryStream]::new()
        $process.StandardOutput.BaseStream.CopyTo($buffer)
        $process.WaitForExit()
        $null = $errorText.Result
        if ($process.ExitCode -ne 0) { return $null }
        ConvertFrom-ReleaseTextBytes $buffer.ToArray()
    }
    finally { $process.Dispose() }
}

function Invoke-GitChecked {
    <# .SYNOPSIS Runs git and returns its stdout lines; throws with git's error output on a non-zero exit code. #>
    param([Parameter(Mandatory)] [string] $RepoRoot, [Parameter(Mandatory)] [string[]] $Arguments)
    $result = Invoke-Git $RepoRoot $Arguments
    if ($result.ExitCode -ne 0) { throw "git $($Arguments -join ' ') failed (exit code $($result.ExitCode)): $($result.Error) $($result.Output -join ' ')".Trim() }
    $result.Output
}

function Get-ReleaseCommitState {
    <#
    .SYNOPSIS
        Checks the files of a release commit (the tip of release/X.Y.Z, the tagged merge, or the merge before it is tagged)
        byte-exact from git: <Version> of Directory.Build.props and a dated, non-empty CHANGELOG.md section (the upload
        check, Get-ChangelogSection without -AllowUndated). When the section is dated with another day than Date, Redate
        describes the change of ConvertTo-ReleaseChangelog. Reads only; a temporary copy in TempDirectory is deleted.
    .OUTPUTS
        Version, VersionProblem, ChangelogProblem, Date, Redate (OldHeading, NewHeading or $null).
    #>
    param(
        [Parameter(Mandatory)] [string] $RepoRoot,
        [Parameter(Mandatory)] [string] $Commit,
        [Parameter(Mandatory)] [string] $Version,
        [Parameter(Mandatory)] [string] $Date,
        [Parameter(Mandatory)] [string] $TempDirectory
    )
    $props = Read-GitBlobText $RepoRoot "$($Commit):Directory.Build.props"
    $found = if ($props) { Get-VersionFromPropsText $props.Text } else { $null }
    $versionProblem = if ($found -cne $Version) { "its Directory.Build.props has version '$found' instead of $Version" } else { $null }
    $changelogProblem = $null
    $sectionDate = $null
    $redate = $null
    $changelog = Read-GitBlobText $RepoRoot "$($Commit):CHANGELOG.md"
    if (-not $changelog) { $changelogProblem = 'it has no CHANGELOG.md.' }
    else {
        $copy = Join-Path $TempDirectory "check-$([guid]::NewGuid().ToString('N').Substring(0, 8))-CHANGELOG.md"
        try {
            Write-ReleaseTextFile $copy $changelog.Text $changelog.Bom
            $null = Get-ChangelogSection -Path $copy -Version $Version
        }
        catch { $changelogProblem = $_.Exception.Message.Replace($copy, 'CHANGELOG.md') }
        finally { Remove-Item -LiteralPath $copy -Force -ErrorAction SilentlyContinue }
        if (-not $changelogProblem) {
            $heading = [regex]::Match($changelog.Text, '(?m)^##\s+\[' + [regex]::Escape($Version) + '\]\s+-\s+(?<date>\d{4}-\d{2}-\d{2})\s*\r?$')
            $sectionDate = if ($heading.Success) { $heading.Groups['date'].Value } else { $null }
            if ($sectionDate -cne $Date) {
                try {
                    $converted = ConvertTo-ReleaseChangelog -Text $changelog.Text -Version $Version -Date $Date
                    $redate = [pscustomobject]@{ OldHeading = $converted.OldHeading; NewHeading = $converted.NewHeading }
                }
                catch { $changelogProblem = $_.Exception.Message }
            }
        }
    }
    [pscustomobject]@{ Version = $found; VersionProblem = $versionProblem; ChangelogProblem = $changelogProblem; Date = $sectionDate; Redate = $redate }
}

function Test-ReleaseTestToolchainSkip {
    <#
    .SYNOPSIS
        Test-only: true when the Pester tests asked to skip the MSVC / Xcode / vpk check. Needs
        LAYERPEEK_RELEASE_TEST_SKIP_TOOLCHAIN=1 and LAYERPEEK_PESTER_TESTS_TEMP, and the repository must lie inside that
        temp folder, so that variables left behind by an aborted Pester run in an interactive pwsh never affect a real
        repository.
    #>
    param([Parameter(Mandatory)] [string] $RepoRoot)
    if ($env:LAYERPEEK_RELEASE_TEST_SKIP_TOOLCHAIN -ne '1') { return $false }
    Test-ReleaseTestPath $RepoRoot
}

function Test-ReleaseTestPath {
    <#
    .SYNOPSIS
        Test-only guard: true when Path lies inside LAYERPEEK_PESTER_TESTS_TEMP (the folder of a Pester run of
        scripts/ReleaseTools). The test switches (Test-ReleaseTestToolchainSkip, LAYERPEEK_RELEASE_TEST_HOST_OS) apply only
        there, never to a real repository.
    #>
    param([AllowNull()] [AllowEmptyString()] [string] $Path)
    $base = $env:LAYERPEEK_PESTER_TESTS_TEMP
    if (-not $base -or -not $Path) { return $false }
    $RepoRoot = $Path
    $separators = [char[]]@([System.IO.Path]::DirectorySeparatorChar, [System.IO.Path]::AltDirectorySeparatorChar)
    # Both physical: the scripts resolve their repository root (Resolve-PhysicalPath), the temp folder may lie below a link.
    $root = (Resolve-PhysicalPath $RepoRoot -AllowMissing).TrimEnd($separators)
    $folder = (Resolve-PhysicalPath $base -AllowMissing).TrimEnd($separators)
    $comparison = if ($IsWindows -or $IsMacOS) { [StringComparison]::OrdinalIgnoreCase } else { [StringComparison]::Ordinal }
    $root.StartsWith($folder + [System.IO.Path]::DirectorySeparatorChar, $comparison)
}

function Get-ReleaseFlowFacts {
    <#
    .SYNOPSIS
        Collects everything scripts/release.ps1 decides on. Read-only: one git ls-remote of the release remote, local git
        queries (files of commits byte-exact via git cat-file), gh auth status and gh release view, the build output and
        the toolchain check. CHANGELOG.md checks run on copies inside TempDirectory. Nothing is fetched, pushed or changed.
    .PARAMETER Repository
        owner/name as for release-upload.ps1 -Repo; empty = origin. The git steps use the remote of that repository.
    .NOTES
        Test-only: with LAYERPEEK_RELEASE_TEST_SKIP_TOOLCHAIN=1 the MSVC / Xcode / vpk check is skipped, but only while
        LAYERPEEK_PESTER_TESTS_TEMP is set too (the Pester tests of scripts/ReleaseTools set both); never in a release.
    #>
    param(
        [Parameter(Mandatory)] [string] $RepoRoot,
        [Parameter(Mandatory)] [string] $Version,
        [string] $Repository,
        [Parameter(Mandatory)] [string] $TempDirectory,
        [Parameter(Mandatory)] [string] $Date,
        [string] $HostOs = (Get-HostOs)
    )
    $tag = ConvertTo-ReleaseTag $Version
    $branch = "release/$Version"

    function Commit([string] $Ref) {
        $r = Invoke-Git $RepoRoot @('rev-parse', '--verify', '--quiet', "$Ref^{commit}")
        if ($r.ExitCode -eq 0 -and $r.Output.Count -gt 0) { $r.Output[0].Trim() } else { $null }
    }
    function Present([string] $Sha) { [bool]($Sha -and (Invoke-Git $RepoRoot @('cat-file', '-e', "$Sha^{commit}")).ExitCode -eq 0) }
    function Ancestor([string] $Older, [string] $Newer) {
        if (-not ($Older -and $Newer)) { return $null }
        switch ((Invoke-Git $RepoRoot @('merge-base', '--is-ancestor', $Older, $Newer)).ExitCode) { 0 { $true } 1 { $false } default { $null } }
    }
    function Parents([string] $Sha) {
        if (-not $Sha) { return @() }
        $r = Invoke-Git $RepoRoot @('rev-list', '--parents', '-n', '1', $Sha)
        if ($r.ExitCode -ne 0 -or $r.Output.Count -eq 0) { return @() }
        @(($r.Output[0].Trim() -split '\s+') | Select-Object -Skip 1)
    }
    function Relation([string] $Local, [string] $Remote) {
        # How a local branch relates to its remote counterpart (both present locally).
        if (-not $Local) { return 'missing' }
        if (-not $Remote) { return 'unknown' }
        if ($Local -eq $Remote) { return 'equal' }
        if ((Ancestor $Remote $Local) -eq $true) { return 'ahead' }
        if ((Ancestor $Local $Remote) -eq $true) { return 'behind' }
        'diverged'
    }
    function PropsVersionAt([string] $Commit) {
        if (-not $Commit) { return $null }
        $blob = Read-GitBlobText $RepoRoot "$($Commit):Directory.Build.props"
        if ($blob) { Get-VersionFromPropsText $blob.Text } else { $null }
    }
    function ConfiguredRepository([string] $Name, [string] $Key) {
        $r = Invoke-Git $RepoRoot @('config', '--get', "remote.$Name.$Key")
        if ($r.ExitCode -eq 0 -and $r.Output.Count -gt 0) { Get-GitHubRepository "$($r.Output[0])" } else { $null }
    }

    $remotes = Get-GitRemotes $RepoRoot
    $target = Resolve-ReleaseRemote -Remotes $remotes -Repository $Repository
    $remote = $target.Remote
    $remoteProblem = $target.Problem
    $hasOrigin = $remotes.Contains('origin')
    $originRepository = if ($hasOrigin) { Get-GitHubRepository "$($remotes['origin'])" } else { $null }
    # The repository a push goes to: the push URL after pushInsteadOf / insteadOf; when that is no GitHub URL (a local
    # mirror in the tests), the configured pushurl or url.
    $pushRepository = $null
    if ($remote) {
        $pushUrl = Invoke-Git $RepoRoot @('remote', 'get-url', '--push', $remote)
        if ($pushUrl.ExitCode -eq 0 -and $pushUrl.Output.Count -gt 0) { $pushRepository = Get-GitHubRepository "$($pushUrl.Output[0])" }
        if (-not $pushRepository) { $pushRepository = (ConfiguredRepository $remote 'pushurl') ?? (ConfiguredRepository $remote 'url') }
    }

    $remoteQueried = $false
    $remoteMain = $null; $remoteDevelop = $null; $remoteTag = $null
    $remoteTags = [System.Collections.Generic.List[string]]::new()
    if ($remote) {
        $ls = Invoke-Git $RepoRoot @('ls-remote', $remote)
        if ($ls.ExitCode -ne 0) { $remoteProblem = "git ls-remote $remote failed: $($ls.Error)" }
        else {
            $remoteQueried = $true
            $plainTag = $null
            foreach ($line in $ls.Output) {
                $parts = $line -split '\s+'
                if ($parts.Count -lt 2) { continue }
                switch -CaseSensitive ($parts[1]) {
                    'refs/heads/main' { $remoteMain = $parts[0] }
                    'refs/heads/develop' { $remoteDevelop = $parts[0] }
                    "refs/tags/$tag^{}" { $remoteTag = $parts[0] }
                    "refs/tags/$tag" { $plainTag = $parts[0] }
                }
                if ($parts[1] -match '^refs/tags/(?<name>[^\^]+)$') { $remoteTags.Add($Matches.name) }
            }
            if (-not $remoteTag -and $plainTag) {
                # A lightweight tag points to the commit itself; an annotated tag not yet fetched cannot be peeled here.
                $remoteTag = if (Present $plainTag) { Commit $plainTag } else { $plainTag }
            }
        }
    }

    $statusLines = @(Get-GitStatusLines $RepoRoot)
    $gitVersionText = (Invoke-Git $RepoRoot @('--version')).Output | Select-Object -First 1
    $gitVersion = if ("$gitVersionText" -match '(\d+)\.(\d+)') { [version]"$($Matches[1]).$($Matches[2])" } else { $null }
    $symbolic = Invoke-Git $RepoRoot @('symbolic-ref', '--quiet', '--short', 'HEAD')
    $currentBranch = if ($symbolic.ExitCode -eq 0 -and $symbolic.Output.Count -gt 0) { $symbolic.Output[0].Trim() } else { $null }

    # Branches checked out in other worktrees: their refs must not be moved under them.
    $top = (Invoke-GitChecked $RepoRoot @('rev-parse', '--show-toplevel') | Select-Object -First 1).Trim()
    $otherWorktreeBranches = [System.Collections.Generic.List[string]]::new()
    $worktree = $null
    foreach ($line in @(Invoke-GitChecked $RepoRoot @('worktree', 'list', '--porcelain'))) {
        if ($line -match '^worktree (?<path>.+)$') { $worktree = $Matches.path.Trim() }
        elseif ($line -match '^branch refs/heads/(?<name>.+)$' -and -not [string]::Equals($worktree, $top, [StringComparison]::OrdinalIgnoreCase)) {
            $otherWorktreeBranches.Add($Matches.name.Trim())
        }
    }

    $localMain = Commit 'refs/heads/main'
    $localDevelop = Commit 'refs/heads/develop'
    $localBranch = Commit "refs/heads/$branch"
    $localTag = Commit "refs/tags/$tag"
    $localTags = @(Invoke-GitChecked $RepoRoot @('tag', '--list') | Where-Object { $_ })
    $remoteMainPresent = Present $remoteMain
    $remoteDevelopPresent = Present $remoteDevelop

    $tagParents = @(Parents $localTag)
    $releaseCommit = if ($tagParents.Count -eq 2) { $tagParents[1] } elseif (-not $localTag -and $localBranch) { $localBranch } else { $null }
    $developParents = @(Parents $localDevelop)

    # The release commit is checked whenever it exists (an existing release branch, or the tag), not only on a fresh run.
    $checkCommit = if ($localTag) { $localTag } elseif ($localBranch) { $localBranch } else { $null }
    $releaseCheck = if ($checkCommit) { Get-ReleaseCommitState -RepoRoot $RepoRoot -Commit $checkCommit -Version $Version -Date $Date -TempDirectory $TempDirectory } else { $null }
    $developContainsRelease = Ancestor $releaseCommit $localDevelop
    # Commits of the release branch that develop does not have yet (stabilization fixes): listed, not refused.
    $branchOnlyCommits = if ($releaseCommit -and $localDevelop -and $developContainsRelease -ne $true) {
        @(Invoke-GitChecked $RepoRoot @('log', '--oneline', '--no-decorate', "$localDevelop..$releaseCommit") | Where-Object { $_ })
    }
    else { @() }

    $sourceVersion = PropsVersionAt $localDevelop
    $propsChange = $null
    $changelog = $null
    if (-not $localTag -and -not $remoteTag -and -not $localBranch -and $localDevelop) {
        # Fresh release: the transformation of the develop files (byte-exact from git, as the release commit will use).
        try {
            $props = Read-GitBlobText $RepoRoot "$($localDevelop):Directory.Build.props"
            if (-not $props) { throw 'not found on develop.' }
            $null = Set-SourceVersionText -Text $props.Text -Version $Version
            $propsChange = [pscustomobject]@{ From = (Get-VersionFromPropsText $props.Text); To = $Version; Problem = $null }
        }
        catch { $propsChange = [pscustomobject]@{ From = $null; To = $Version; Problem = "Directory.Build.props: $($_.Exception.Message)" } }
        try {
            $source = Read-GitBlobText $RepoRoot "$($localDevelop):CHANGELOG.md"
            if (-not $source) { throw 'CHANGELOG.md not found on develop.' }
            $converted = ConvertTo-ReleaseChangelog -Text $source.Text -Version $Version -Date $Date
            $copy = Join-Path $TempDirectory 'CHANGELOG.md'
            Write-ReleaseTextFile $copy $converted.Text $source.Bom
            # The same check as the upload: a dated, non-empty section.
            $null = Get-ChangelogSection -Path $copy -Version $Version
            $changelog = [pscustomobject]@{ Change = $converted.Change; OldHeading = $converted.OldHeading; NewHeading = $converted.NewHeading; Problem = $null }
        }
        catch { $changelog = [pscustomobject]@{ Change = $null; OldHeading = $null; NewHeading = $null; Problem = $_.Exception.Message } }
    }

    $ghProblems = @(Get-GhProblems)
    $release = $null
    $releaseError = $null
    $tagReleases = @()
    if ($ghProblems.Count -eq 0 -and $target.Repository -and -not $target.Problem) {
        try {
            $release = Get-GitHubRelease -Repository $target.Repository -Tag $tag
            # T-200: two drafts of one tag (both machines created one at the same moment) are refused.
            $tagReleases = @(Get-GitHubTagReleases -Repository $target.Repository -Tag $tag)
        }
        catch { $releaseError = $_.Exception.Message }
    }

    $build = if ($localTag) { Get-ReleaseBuildOutput -RepoRoot $RepoRoot -Version $Version -Head $localTag } else { $null }
    $buildCurrent = [bool]($build -and $build.Problems.Count -eq 0)
    $uploadPlan = if ($release -and $buildCurrent) { @(Get-UploadPlan -LocalFiles @($build.Files) -RemoteAssets @($release.assets)) } else { @() }
    $checksumFile = Get-ChecksumFileName $HostOs

    $toolchainProblems = [System.Collections.Generic.List[string]]::new()
    # The RIDs release.ps1 builds for the upload (T-226: on Windows win-x64 and win-arm64), so that the
    # toolchain of every uploaded RID (also the MSVC ARM64 component) is checked before the release starts, and a RID
    # that is not uploadable needs no toolchain.
    $runtimes = @(Get-UploadableReleaseRuntimes -HostOs $HostOs)
    $skipToolchain = Test-ReleaseTestToolchainSkip -RepoRoot $RepoRoot
    if (-not $skipToolchain) {
        foreach ($problem in @(Get-NativeToolchainProblems -Runtimes $runtimes -HostOs $HostOs)) { $toolchainProblems.Add($problem) }
        if ($HostOs -eq 'windows') {
            $packagesProps = Join-Path $RepoRoot 'Directory.Packages.props'
            $toolManifest = Join-Path $RepoRoot '.config' 'dotnet-tools.json'
            if ((Test-Path -LiteralPath $packagesProps -PathType Leaf) -and (Test-Path -LiteralPath $toolManifest -PathType Leaf)) {
                foreach ($problem in @(Get-VelopackVersionProblems -PackagesPropsPath $packagesProps -ToolManifestPath $toolManifest)) { $toolchainProblems.Add($problem) }
            }
            else { $toolchainProblems.Add("The Velopack installer step needs $packagesProps and $toolManifest.") }
        }
    }

    [pscustomobject]@{
        Version                      = $Version
        Tag                          = $tag
        Branch                       = $branch
        Date                         = $Date
        HostOs                       = $HostOs
        Runtimes                     = $runtimes
        Repository                   = $target.Repository
        RepositoryArgument           = $Repository
        Remote                       = $remote
        RemoteProblem                = $remoteProblem
        HasOrigin                    = $hasOrigin
        OriginRepository             = $originRepository
        PushRepository               = $pushRepository
        RemoteQueried                = $remoteQueried
        RemoteMain                   = $remoteMain
        RemoteDevelop                = $remoteDevelop
        RemoteTagCommit              = $remoteTag
        RemoteMainPresent            = $remoteMainPresent
        RemoteDevelopPresent         = $remoteDevelopPresent
        CurrentBranch                = $currentBranch
        StatusLines                  = $statusLines
        OtherWorktreeBranches        = $otherWorktreeBranches.ToArray()
        LocalMain                    = $localMain
        LocalDevelop                 = $localDevelop
        LocalBranchCommit            = $localBranch
        LocalTagCommit               = $localTag
        ExistingTags                 = @(@($localTags) + @($remoteTags) | Sort-Object -Unique)
        MainRelation                 = if ($remoteMainPresent) { Relation $localMain $remoteMain } else { 'unknown' }
        DevelopRelation              = if ($remoteDevelopPresent) { Relation $localDevelop $remoteDevelop } else { 'unknown' }
        DevelopFirstParent           = if ($developParents.Count -ge 1) { $developParents[0] } else { $null }
        DevelopSecondParent          = if ($developParents.Count -ge 2) { $developParents[1] } else { $null }
        DevelopFirstParentInRemote   = if ($developParents.Count -ge 1 -and $remoteDevelopPresent) { Ancestor $developParents[0] $remoteDevelop } else { $null }
        TagFirstParent               = if ($tagParents.Count -ge 1) { $tagParents[0] } else { $null }
        TagParentCount               = $tagParents.Count
        TagVersion                   = PropsVersionAt $localTag
        BranchVersion                = PropsVersionAt $localBranch
        ReleaseCommit                = $releaseCommit
        ReleaseCheck                 = $releaseCheck
        BranchOnlyCommits            = $branchOnlyCommits
        DevelopIsAncestorOfRelease   = Ancestor $localDevelop $releaseCommit
        LocalMainContainsTag         = Ancestor $localTag $localMain
        LocalMainIsAncestorOfTag     = if ($localMain) { Ancestor $localMain $localTag } else { $true }
        RemoteMainContainsTag        = if ($remoteMainPresent) { Ancestor $localTag $remoteMain } else { $null }
        LocalDevelopContainsRelease  = $developContainsRelease
        RemoteDevelopContainsRelease = if ($remoteDevelopPresent) { Ancestor $releaseCommit $remoteDevelop } else { $null }
        SourceVersion                = $sourceVersion
        PropsChange                  = $propsChange
        Changelog                    = $changelog
        GhProblems                   = $ghProblems
        Release                      = $release
        ReleaseError                 = $releaseError
        TagReleases                  = $tagReleases
        ExpectedOs                   = @(Get-ExpectedReleaseOs)
        BuildCurrent                 = $buildCurrent
        BuildProblems                = if ($build) { @($build.Problems) } else { @() }
        UploadPlan                   = $uploadPlan
        ChecksumFile                 = $checksumFile
        ToolchainProblems            = $toolchainProblems.ToArray()
        ToolchainSkipped             = [bool]$skipToolchain
        GitVersion                   = $gitVersion
    }
}

function Get-ReleaseFlowPlan {
    <#
    .SYNOPSIS
        Pure decision of scripts/release.ps1 from Get-ReleaseFlowFacts: the steps with Done (detected from the state, so
        that a re-run continues where the last run stopped), every problem that blocks the remaining steps (all at once)
        and notes (information that blocks nothing, e.g. stabilization commits of the release branch).
        Release on two machines (T-200): the machine that goes first does every step up to its files in the draft; the
        other machine runs the same command later (or in parallel, once the tag and the draft are on GitHub): the
        Gitflow steps done on the remote count as done there too, it builds the tag, uploads into the same draft and,
        with the files of both OS in the draft, publishes (confirmed by typing the version). A published release is
        immutable (T-180): published without the files of this OS is a problem, they can never be added.
    .OUTPUTS
        Steps (Id, Title, Detail, Outward, Done), Problems, Notes, Published (the GitHub release is already published),
        OsStatus (Get-ReleaseOsStatus of the release), Waiting (names of the other OS whose files the publish waits
        for; empty when it does not wait).
    #>
    param([Parameter(Mandatory)] $Facts)
    $f = $Facts
    $problems = [System.Collections.Generic.List[string]]::new()
    $notes = [System.Collections.Generic.List[string]]::new()
    function Add([string] $Problem) { if ($Problem -and -not $problems.Contains($Problem)) { $problems.Add($Problem) } }
    function Short([string] $Sha) { if ($Sha) { $Sha.Substring(0, [Math]::Min(7, $Sha.Length)) } else { '-' } }
    $r = $f.Remote ?? 'origin'
    $tag = $f.Tag
    $branch = $f.Branch
    $check = $f.ReleaseCheck

    foreach ($problem in @(Get-ReleaseVersionProblems -Version $f.Version -ExistingTags $f.ExistingTags -SourceVersion $(if ($f.Changelog) { $f.SourceVersion } else { $null }))) { Add $problem }
    if ($f.CurrentBranch -cne 'develop') {
        Add "Run the release from develop (HEAD is $($f.CurrentBranch ?? 'detached')): git switch develop"
    }
    $status = @($f.StatusLines)
    if ($status.Count -gt 0) {
        $shown = ($status | Select-Object -First 5) -join '; '
        $more = if ($status.Count -gt 5) { " (and $($status.Count - 5) more)" } else { '' }
        Add "Working tree is not clean ($($status.Count) changed or untracked files: $shown$more). Commit, stash or remove them first."
    }
    foreach ($name in @('main', $branch)) {
        if (@($f.OtherWorktreeBranches) -ccontains $name) { Add "Branch $name is checked out in another worktree (git worktree list); switch that worktree to another branch first." }
    }
    Add $f.RemoteProblem
    if ($f.RepositoryArgument -and $f.HasOrigin -and $f.OriginRepository -ne $f.Repository) {
        Add "This clone's origin is $($f.OriginRepository ?? 'not a GitHub repository'), not -Repo $($f.RepositoryArgument): main and develop of this clone would get the release merges of another repository. Run it in a separate temporary clone without origin (docs/release.md, trial release)."
    }
    if ($f.Remote -and $f.Repository -and $f.PushRepository -ne $f.Repository) {
        Add "Remote $r fetches from $($f.Repository) but pushes to $($f.PushRepository ?? 'a non-GitHub URL') (git remote get-url --push $r). Fix the push URL first."
    }
    foreach ($problem in @($f.GhProblems)) { Add $problem }
    Add $f.ReleaseError
    if ($f.RemoteQueried) {
        if (-not $f.RemoteMain) { Add "Branch main does not exist on $r." }
        elseif (-not $f.RemoteMainPresent) { Add "$r/main ($(Short $f.RemoteMain)) is not in the local repository. Run: git fetch $r" }
        if (-not $f.RemoteDevelop) { Add "Branch develop does not exist on $r." }
        elseif (-not $f.RemoteDevelopPresent) { Add "$r/develop ($(Short $f.RemoteDevelop)) is not in the local repository. Run: git fetch $r" }
    }
    if (-not $f.LocalDevelop) { Add 'There is no local branch develop.' }
    # The merges are made with git merge-tree --write-tree (git 2.38 or newer).
    $gitTooOld = -not $f.GitVersion -or $f.GitVersion -lt [version]'2.38'

    $tagLocal = $f.LocalTagCommit
    $tagRemote = $f.RemoteTagCommit
    $tagged = [bool]($tagLocal -or $tagRemote)
    if ($tagRemote -and -not $tagLocal) {
        # A real run fetches exactly this tag first (T-200, the second machine); only a dry run gets here.
        Add "Tag $tag is on $r but not in the local repository (the other machine has started this release). A run without -DryRun fetches it itself; for a dry run first: git fetch --no-tags $r refs/tags/$($tag):refs/tags/$tag"
    }
    if ($tagRemote -and $tagLocal -and $tagRemote -ne $tagLocal) {
        Add "Tag $tag on $r points to $(Short $tagRemote), the local tag to $(Short $tagLocal). Tags are never moved automatically. If both machines started this release at once, the other one won: while the local tag is not on $r, drop the local release (git tag -d $tag; git branch -f main $r/main; git branch -D $branch) and re-run, it continues as the second machine. Otherwise resolve it by hand (docs/release.md)."
    }
    if ($tagLocal -and $f.TagParentCount -ne 2) {
        Add "Tag $tag ($(Short $tagLocal)) is not a merge commit of $branch into main. Finish this release by hand (docs/release.md)."
    }
    if ($tagLocal -and $f.TagVersion -cne $f.Version) {
        Add "Tag $tag exists, but its Directory.Build.props has version '$($f.TagVersion)'. Finish this release by hand (docs/release.md)."
    }
    if ($tagLocal -and $check) {
        if ($check.ChangelogProblem) { Add "Tag $($tag): $($check.ChangelogProblem) The tag is never changed automatically: finish this release by hand (docs/release.md)." }
        elseif ($check.Redate) { $notes.Add("CHANGELOG.md of $tag is dated $($check.Date), not the release day $($f.Date); the tagged release notes stay as they are.") }
    }

    $release = $f.Release
    $published = [bool]($release -and -not $release.isDraft)
    $expectedOs = @(if ($f.PSObject.Properties['ExpectedOs'] -and $f.ExpectedOs) { $f.ExpectedOs } else { Get-ExpectedReleaseOs })
    $osStatus = @(Get-ReleaseOsStatus -Release $release -ExpectedOs $expectedOs)
    $hostStatus = @($osStatus | Where-Object Os -EQ $f.HostOs) | Select-Object -First 1
    # The publish waits for the files of every other OS; the files of this OS come with this run.
    $waiting = @($osStatus | Where-Object { $_.Os -ne $f.HostOs -and -not $_.Uploaded } | ForEach-Object Name)
    $assets = if ($release) { @($release.assets) } else { @() }
    $hostSumsUploaded = [bool](@($assets | Where-Object { $_.name -ceq $f.ChecksumFile }).Count -gt 0)
    $pending = @(@($f.UploadPlan) | Where-Object { $_.Action -ne 'Skip' })
    $branchExists = [bool]$f.LocalBranchCommit
    $redate = (-not $tagged -and $branchExists -and $check -and $check.Redate -and -not $check.ChangelogProblem -and -not $check.VersionProblem)

    # T-200: what the other machine (or an earlier run) has pushed counts as done here too, so that the second machine
    # neither needs nor moves its local main and develop.
    $pushedMain = [bool]$tagLocal -and $tagRemote -eq $tagLocal -and $f.RemoteMainContainsTag -eq $true
    $done = [ordered]@{
        Branch       = $tagged -or ($branchExists -and -not $redate)
        MergeMain    = $pushedMain -or ([bool]$tagLocal -and $f.LocalMainContainsTag -eq $true)
        PushMain     = $pushedMain
        Draft        = [bool]$release
        MergeDevelop = $f.LocalDevelopContainsRelease -eq $true -or $f.RemoteDevelopContainsRelease -eq $true
        PushDevelop  = $f.RemoteDevelopContainsRelease -eq $true
        DeleteBranch = $tagged -and -not $branchExists
        # The files of this OS already in the draft (uploaded by an earlier run, maybe on another machine with the same
        # OS) count as built and uploaded when this machine has no current build: a new build would differ, and
        # release-publish.ps1 checks every file against the checksum files anyway.
        Build        = $published -or $f.BuildCurrent -or ([bool]$release -and $hostSumsUploaded)
        Upload       = $published -or ([bool]$release -and $f.BuildCurrent -and $pending.Count -eq 0) -or ([bool]$release -and $hostSumsUploaded -and -not $f.BuildCurrent)
        Publish      = $published
    }

    if ($gitTooOld -and ((-not $done.MergeMain -and -not $tagLocal) -or -not $done.MergeDevelop)) {
        Add "git $($f.GitVersion ?? '?') is too old: the release merges need git 2.38 or newer (git merge-tree --write-tree)."
    }
    $mainProblem = switch ($f.MainRelation) {
        'ahead' { "Local main has commits that are not on $r/main. Push or remove them first (the release merge is based on $r/main)." }
        'diverged' { "Local main and $r/main have diverged. Resolve it by hand first." }
        default { $null }
    }
    $developProblem = switch ($f.DevelopRelation) {
        'ahead' { "Local develop has commits that are not on $r/develop. Push them first (git push $r develop) or remove them." }
        'behind' { "Local develop is behind $r/develop. Run: git pull --ff-only" }
        'diverged' { "Local develop and $r/develop have diverged. Resolve it by hand first." }
        default { $null }
    }

    $fixBranch = "Fix it on the branch, or delete the branch (git branch -D $branch) and re-run."
    if (-not $branchExists -and -not $tagged) {
        if ($f.PropsChange) { Add $f.PropsChange.Problem }
        if ($f.Changelog) { Add $f.Changelog.Problem }
        Add $developProblem
    }
    elseif (-not $tagged) {
        # An existing release branch (made by an earlier run or by hand) is checked like a new one.
        if ($check -and $check.VersionProblem) { Add "$branch exists, but $($check.VersionProblem). $fixBranch" }
        if ($check -and $check.ChangelogProblem) { Add "$($branch): $($check.ChangelogProblem) $fixBranch" }
        if ($f.DevelopIsAncestorOfRelease -eq $false) {
            Add "$branch ($(Short $f.LocalBranchCommit)) is not based on the current develop ($(Short $f.LocalDevelop)): develop has commits that are not in the release branch. Merge develop into $branch, or delete the branch (git branch -D $branch) and re-run."
        }
    }
    if (-not $tagged -and $release) {
        Add "A GitHub release for $tag already exists ($($release.url)) although the tag does not. Delete it or choose another version."
    }
    if (-not $done.MergeMain) {
        if ($tagLocal) {
            if ($f.LocalMainIsAncestorOfTag -ne $true) { Add "Local main ($(Short $f.LocalMain)) is not contained in tag $tag; it cannot be moved to the tag without losing commits. Resolve it by hand." }
        }
        else { Add $mainProblem }
    }
    elseif (-not $done.PushMain -and $f.MainRelation -notin 'ahead', 'equal') {
        Add "$r/main has moved since the release merge (local main is $($f.MainRelation)). Nothing is force-pushed: resolve it by hand (docs/release.md)."
    }
    elseif (-not $done.PushMain -and $f.LocalMain -ne $tagLocal) {
        Add "Local main ($(Short $f.LocalMain)) has commits after the release merge of tag $tag ($(Short $tagLocal)). Only the tagged merge would be pushed, so main must be exactly at the tag: move those commits elsewhere (e.g. a branch) and run git branch -f main $tag, then re-run."
    }
    # The other machine made the tag (no release branch here, local develop without the release commit). Until it has
    # pushed develop, this machine waits: merging develop here would make the push of the other machine fail and leave
    # its local develop diverged (T-200).
    $otherMachine = -not $branchExists -and $f.LocalDevelopContainsRelease -ne $true
    if (-not $done.MergeDevelop) {
        if ($pushedMain -and $otherMachine) {
            Add "The other machine has pushed main and $tag, but not develop yet (its run waits at 'Push develop' or stopped before it). This machine never merges develop for it: finish that run on the other machine (pwsh scripts/release.ps1 -Version $($f.Version) there), then re-run here."
        }
        elseif ($branchExists -or $tagged) { Add $developProblem }
    }
    elseif (-not $done.PushDevelop) {
        $onlyMerge = $f.DevelopRelation -eq 'ahead' -and $f.DevelopFirstParent -eq $f.RemoteDevelop -and $f.DevelopSecondParent -eq $f.ReleaseCommit
        if ($f.DevelopRelation -eq 'diverged' -and $f.DevelopSecondParent -eq $f.ReleaseCommit -and $f.DevelopFirstParentInRemote -eq $true) {
            # Only the merge back is local: dropping it loses nothing that is not on the remote.
            Add "$r/develop has moved since the merge back of $branch (someone pushed to develop). Nothing is force-pushed: drop the local merge (git reset --keep $r/develop; only the merge is lost, the next run makes it again) and re-run."
        }
        elseif ($f.DevelopRelation -eq 'diverged') {
            Add "Local develop and $r/develop have diverged after the merge back of $branch, and local develop has commits that are not on $r/develop. Nothing is force-pushed: resolve it by hand (docs/release.md)."
        }
        elseif (-not $onlyMerge) { Add "Local develop has other commits besides the merge of $branch that are not on $r/develop. Push or remove them by hand first." }
    }
    if ($branchExists -and $f.ReleaseCommit -and $tagLocal -and $f.LocalBranchCommit -ne $f.ReleaseCommit) {
        Add "$branch ($(Short $f.LocalBranchCommit)) has commits that are not part of tag $tag. Merge or delete it by hand."
    }
    if (-not $done.MergeDevelop -and @($f.BranchOnlyCommits).Count -gt 0) {
        $notes.Add("$($branch) has $(@($f.BranchOnlyCommits).Count) commit(s) that develop does not have yet; they go to main and back to develop:")
        foreach ($line in @($f.BranchOnlyCommits)) { $notes.Add("  $line") }
    }
    if (-not $done.Build) {
        foreach ($problem in @($f.ToolchainProblems)) { Add $problem }
    }
    if (-not $published -and $release -and $hostSumsUploaded -and -not $f.BuildCurrent) {
        $notes.Add("The draft $tag already has the files of this OS ($($f.ChecksumFile)), but this machine has no current build of the tag: they are not built or uploaded again (release-publish.ps1 checks them).")
    }
    if ($published -and $hostStatus -and -not $hostStatus.Uploaded) {
        Add "Release $tag is already published without the $($hostStatus.Name) files ($($hostStatus.ChecksumFile)). Published releases are immutable (T-180): they can never be added. This version stays without $($hostStatus.Name); fix the cause and release the next version from both machines (docs/release.md)."
    }
    $tagReleases = @(if ($f.PSObject.Properties['TagReleases']) { $f.TagReleases })
    foreach ($problem in @(Get-DuplicateReleaseProblems -Tag $tag -Releases $tagReleases)) { Add $problem }
    $conflicts = @($pending | Where-Object Action -EQ 'Conflict')
    if (-not $published -and $conflicts.Count -gt 0) {
        Add "The draft $tag already has different files with the names $($conflicts.Name -join ', '). Check them and replace them by hand (release-upload.ps1 -Force)."
    }

    $repoArgument = if ($f.RepositoryArgument) { " -Repo $($f.RepositoryArgument)" } else { '' }
    $base = $f.RemoteMain
    $propsDetail = if ($f.PropsChange -and $f.PropsChange.From -and $f.PropsChange.From -cne $f.Version) { "<Version> $($f.PropsChange.From) -> $($f.Version)" } else { "<Version> $($f.Version) (unchanged)" }
    $changelogDetail = if ($f.Changelog -and $f.Changelog.Change) { "CHANGELOG.md '$($f.Changelog.OldHeading)' -> '$($f.Changelog.NewHeading)' ($($f.Changelog.Change.ToLowerInvariant()))" } else { 'CHANGELOG.md dated' }
    $branchStep = if ($redate) {
        [pscustomobject]@{ Id = 'Branch'; Outward = $false; Title = "Re-date $branch to the release day"
            Detail = "commit 'Release $($f.Version): release date $($f.Date)' on $($branch): CHANGELOG.md '$($check.Redate.OldHeading)' -> '$($check.Redate.NewHeading)' (redated)" }
    }
    else {
        [pscustomobject]@{ Id = 'Branch'; Outward = $false; Title = "Create $branch"
            Detail = "from develop $(Short $f.LocalDevelop), commit 'Release $($f.Version)': $propsDetail, $changelogDetail" }
    }
    $steps = @(
        $branchStep
        [pscustomobject]@{ Id = 'MergeMain'; Outward = $false; Title = "Merge $branch into main and tag $tag"
            Detail = "merge --no-ff into main ($(Short $base)), annotated tag $tag 'Release $($f.Version)' (local only)" }
        [pscustomobject]@{ Id = 'PushMain'; Outward = $true; Title = "Push main and $tag (confirm by typing the version)"
            Detail = "git push --atomic $r <merge>:refs/heads/main refs/tags/$tag" }
        [pscustomobject]@{ Id = 'Draft'; Outward = $true; Title = "Create the draft release $tag on GitHub"
            Detail = "empty draft with the text of CHANGELOG.md of $tag, right after the tag push, so that the other machine finds it (only maintainers see a draft)" }
        [pscustomobject]@{ Id = 'MergeDevelop'; Outward = $false; Title = "Merge $branch back into develop"
            Detail = "merge --no-ff into develop (local only)" }
        [pscustomobject]@{ Id = 'PushDevelop'; Outward = $true; Title = 'Push develop (confirm y/N)'
            Detail = "git push --atomic $r <merge>:refs/heads/develop" }
        [pscustomobject]@{ Id = 'DeleteBranch'; Outward = $false; Title = "Delete the local branch $branch"
            Detail = "git branch -d $branch" }
        [pscustomobject]@{ Id = 'Build'; Outward = $false; Title = "Build $($f.Runtimes -join ', ') from the tag"
            Detail = "git switch --detach $tag; pwsh $((@('scripts/release-build.ps1') + @(Get-ReleaseBuildRuntimeArguments -Os $f.HostOs)) -join ' ') (signing key: `$env:LAYERPEEK_FEED_SIGNING_KEY, password asked)" }
        [pscustomobject]@{ Id = 'Upload'; Outward = $true; Title = "Upload the $($hostStatus ? $hostStatus.Name : $f.HostOs) files into the draft (confirm y/N)"
            Detail = "pwsh scripts/release-upload.ps1$repoArgument -DryRun, then pwsh scripts/release-upload.ps1$repoArgument" }
        [pscustomobject]@{ Id = 'Publish'; Outward = $true; Title = "Publish $tag (confirm by typing the version)"
            Detail = $(if ($waiting.Count -gt 0) { "waits for the $($waiting -join ' and ') files: the run of the same command on that machine publishes" }
                else { "pwsh scripts/release-publish.ps1$repoArgument -DryRun (complete draft?), then pwsh scripts/release-publish.ps1$repoArgument; immutable afterwards (T-180)" }) }
    )
    foreach ($step in $steps) { $step | Add-Member -NotePropertyName Done -NotePropertyValue ([bool]$done[$step.Id]) }

    [pscustomobject]@{ Steps = $steps; Problems = $problems.ToArray(); Notes = $notes.ToArray(); Published = $published; OsStatus = $osStatus; Waiting = $waiting }
}

function Format-ReleaseFlowPlan {
    <#
    .SYNOPSIS
        Pure: the lines that describe a plan of Get-ReleaseFlowPlan: every step ([done], [todo], or [wait] for a publish
        that waits for the files of another OS) and the files of each OS in the release on GitHub.
    #>
    param([Parameter(Mandatory)] $Plan, [Parameter(Mandatory)] $Facts)
    $waiting = @(if ($Plan.PSObject.Properties['Waiting']) { $Plan.Waiting })
    $number = 0
    foreach ($step in $Plan.Steps) {
        $number++
        $state = if ($step.Done) { 'done' } elseif ($step.Id -eq 'Publish' -and $waiting.Count -gt 0) { 'wait' } else { 'todo' }
        "  [$state] $number. $($step.Title)"
        if (-not $step.Done) { "           $($step.Detail)" }
    }
    if (-not $Plan.Published -and @($Plan.Steps | Where-Object { $_.Id -in 'Build', 'Upload', 'Publish' -and -not $_.Done }).Count -gt 0) {
        '           then back to develop: git switch develop'
    }
    $osStatus = @(if ($Plan.PSObject.Properties['OsStatus']) { $Plan.OsStatus })
    if (-not $Facts.Release) { "  GitHub: no release $($Facts.Tag) yet." }
    else {
        $kind = if ($Plan.Published) { 'published release' } else { 'draft' }
        $files = @($osStatus | ForEach-Object { "$($_.Name) files $(if ($_.Uploaded) { 'uploaded' } else { 'missing' })" }) -join ', '
        "  GitHub: $kind $($Facts.Tag): $files."
    }
    if ($Facts.PSObject.Properties['ToolchainSkipped'] -and $Facts.ToolchainSkipped) {
        '  TEST MODE: toolchain check skipped (LAYERPEEK_RELEASE_TEST_SKIP_TOOLCHAIN=1, repository inside LAYERPEEK_PESTER_TESTS_TEMP). Not for a real release.'
    }
    foreach ($note in @($Plan.Notes)) { "  Note: $note" }
}

function Get-ReleaseRunCommand {
    <#
    .SYNOPSIS
        Pure (T-200): the command line of scripts/release.ps1 on a machine of the given OS. On macOS under
        caffeinate -d -i -u (the Mac sleeps after 10 minutes and the build takes about 20, docs/release.md).
    #>
    param([Parameter(Mandatory)] [string] $Version, [string] $Repository, [Parameter(Mandatory)] [ValidateSet('windows', 'macos')] [string] $Os, [switch] $DryRun)
    $command = "pwsh scripts/release.ps1 -Version $Version$(if ($Repository) { " -Repo $Repository" })$(if ($DryRun) { ' -DryRun' })"
    if ($Os -eq 'macos' -and -not $DryRun) { "caffeinate -d -i -u $command" } else { $command }
}

function Get-ReleaseNextSteps {
    <#
    .SYNOPSIS
        Pure (T-200): the block "NEXT STEP" that release.ps1 prints at its end, for a person or an agent, with the exact
        commands and the machine to run them on. Situation:
          OtherOs   the draft waits for the files of the other OS: run the same command on that machine (it uploads them
                    and offers to publish). Publishing before would lose that OS for this version (immutable, T-180).
          Publish   the draft is complete but not published (the publish was not confirmed): re-run on either machine.
          Run       a dry run: the real run of this machine.
          Published the release is published and complete: nothing left.
    #>
    param(
        [Parameter(Mandatory)] [string] $Version,
        [string] $Repository,
        [Parameter(Mandatory)] [ValidateSet('windows', 'macos')] [string] $HostOs,
        [Parameter(Mandatory)] [ValidateSet('OtherOs', 'Publish', 'Run', 'Published')] [string] $Situation,
        [string[]] $WaitingFor = @()
    )
    $tag = ConvertTo-ReleaseTag $Version
    $names = @{ windows = 'Windows'; macos = 'macOS' }
    $otherOs = if ($HostOs -eq 'windows') { 'macos' } else { 'windows' }
    $keyExample = @{ windows = 'E:\layerpeek-feed-key.pem'; macos = '/Volumes/LP-KEY/layerpeek-feed-key.pem' }
    switch ($Situation) {
        'OtherOs' {
            $other = $names[$otherOs]
            $waiting = if ($WaitingFor.Count -gt 0) { $WaitingFor -join ' and ' } else { $other }
            @(
                "NEXT STEP: on the $other machine (the $waiting files are missing in the draft $tag), the same command:"
                '  git switch develop'
                '  git pull --ff-only'
                "  `$env:LAYERPEEK_FEED_SIGNING_KEY = '<key file, e.g. $($keyExample[$otherOs])>'   # keep the key medium connected until the build ends; password asked twice"
                "  $(Get-ReleaseRunCommand -Version $Version -Repository $Repository -Os $otherOs)"
                '  Remove-Item Env:LAYERPEEK_FEED_SIGNING_KEY'
                "It skips the Gitflow steps (done on GitHub), builds $tag, uploads the $other files into this draft and then offers to publish."
                "Do not publish before: published releases are immutable (T-180), the $other files could never be added (docs/release.md, release on two machines)."
            )
        }
        'Publish' {
            @(
                "NEXT STEP: the draft $tag has the files of every OS but is not published. To publish, on either machine:"
                '  git switch develop'
                "  $(Get-ReleaseRunCommand -Version $Version -Repository $Repository -Os $HostOs)"
                'It finds every other step done, checks the draft (release-publish.ps1 -DryRun) and asks to publish (type the version).'
            )
        }
        'Run' {
            @(
                'NEXT STEP: the real run on this machine does the steps marked [todo] and asks before every step that goes out:'
                "  $(Get-ReleaseRunCommand -Version $Version -Repository $Repository -Os $HostOs)"
            )
        }
        'Published' { @("Release $tag is published with the files of every OS. Nothing left to do for this version.") }
    }
}

function New-ReleaseTreeCommit {
    <#
    .SYNOPSIS
        A commit on top of Base whose tree is Base's tree with Files (path -> Text, Bom) replaced, made without touching
        the working tree or the real index (a separate index in TempDirectory). Moves no branch. Returns the commit.
    #>
    param(
        [Parameter(Mandatory)] [string] $RepoRoot,
        [Parameter(Mandatory)] [string] $Base,
        [Parameter(Mandatory)] [System.Collections.IDictionary] $Files,
        [Parameter(Mandatory)] [string] $Message,
        [Parameter(Mandatory)] [string] $TempDirectory
    )
    $savedIndex = $env:GIT_INDEX_FILE
    try {
        $env:GIT_INDEX_FILE = Join-Path $TempDirectory "release-index-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
        $null = Invoke-GitChecked $RepoRoot @('read-tree', $Base)
        foreach ($name in $Files.Keys) {
            $content = Join-Path $TempDirectory "release-$([guid]::NewGuid().ToString('N').Substring(0, 8))-$(Split-Path -Leaf $name)"
            Write-ReleaseTextFile $content $Files[$name].Text $Files[$name].Bom
            # --path applies the attributes (eol) of the real path, as git add would.
            $blob = (Invoke-GitChecked $RepoRoot @('hash-object', '-w', "--path=$name", $content) | Select-Object -First 1).Trim()
            $entry = (Invoke-GitChecked $RepoRoot @('ls-files', '--stage', '--', $name) | Select-Object -First 1)
            $mode = if ($entry) { ($entry -split '\s+')[0] } else { '100644' }
            $null = Invoke-GitChecked $RepoRoot @('update-index', '--cacheinfo', "$mode,$blob,$name")
        }
        $tree = (Invoke-GitChecked $RepoRoot @('write-tree') | Select-Object -First 1).Trim()
    }
    finally {
        $env:GIT_INDEX_FILE = $savedIndex
    }
    (Invoke-GitChecked $RepoRoot @('commit-tree', $tree, '-p', $Base, '-m', $Message) | Select-Object -First 1).Trim()
}

function New-ReleaseBranch {
    <#
    .SYNOPSIS
        Gitflow step 1 without touching the working tree: commits 'Release X.Y.Z' (Directory.Build.props <Version>,
        CHANGELOG.md release date, ConvertTo-ReleaseChangelog) on top of BaseCommit and creates release/X.Y.Z there.
        The files come byte-exact from BaseCommit (git cat-file), not from the working tree. The branch appears only when
        the commit exists, so a failure leaves nothing half done. Returns the commit.
    #>
    param(
        [Parameter(Mandatory)] [string] $RepoRoot,
        [Parameter(Mandatory)] [string] $Version,
        [Parameter(Mandatory)] [string] $Date,
        [Parameter(Mandatory)] [string] $BaseCommit,
        [Parameter(Mandatory)] [string] $TempDirectory
    )
    $props = Read-GitBlobText $RepoRoot "$($BaseCommit):Directory.Build.props"
    $changelog = Read-GitBlobText $RepoRoot "$($BaseCommit):CHANGELOG.md"
    if (-not $props -or -not $changelog) { throw "Directory.Build.props or CHANGELOG.md is missing in $BaseCommit." }
    $files = [ordered]@{
        'Directory.Build.props' = [pscustomobject]@{ Text = (Set-SourceVersionText -Text $props.Text -Version $Version); Bom = $props.Bom }
        'CHANGELOG.md'          = [pscustomobject]@{ Text = (ConvertTo-ReleaseChangelog -Text $changelog.Text -Version $Version -Date $Date).Text; Bom = $changelog.Bom }
    }
    $commit = New-ReleaseTreeCommit -RepoRoot $RepoRoot -Base $BaseCommit -Files $files -Message "Release $Version" -TempDirectory $TempDirectory
    $null = Invoke-GitChecked $RepoRoot @('branch', "release/$Version", $commit)
    $commit
}

function New-ReleaseDateCommit {
    <#
    .SYNOPSIS
        Re-dates an existing release/X.Y.Z (resumed on a later day, before the tag exists): a commit on its tip that only
        gives the CHANGELOG.md section the release day, then the branch moves there (compare-and-swap). Returns the commit.
    #>
    param(
        [Parameter(Mandatory)] [string] $RepoRoot,
        [Parameter(Mandatory)] [string] $Version,
        [Parameter(Mandatory)] [string] $Date,
        [Parameter(Mandatory)] [string] $ExpectedTip,
        [Parameter(Mandatory)] [string] $TempDirectory
    )
    $ref = "refs/heads/release/$Version"
    $current = (Invoke-GitChecked $RepoRoot @('rev-parse', '--verify', "$ref^{commit}") | Select-Object -First 1).Trim()
    if ($current -ne $ExpectedTip) { throw "release/$Version moved to $current after it was checked (expected $ExpectedTip). Nothing was changed; re-run." }
    $tip = $ExpectedTip
    $changelog = Read-GitBlobText $RepoRoot "$($tip):CHANGELOG.md"
    if (-not $changelog) { throw "CHANGELOG.md is missing in $tip." }
    $files = [ordered]@{ 'CHANGELOG.md' = [pscustomobject]@{ Text = (ConvertTo-ReleaseChangelog -Text $changelog.Text -Version $Version -Date $Date).Text; Bom = $changelog.Bom } }
    $commit = New-ReleaseTreeCommit -RepoRoot $RepoRoot -Base $tip -Files $files -Message "Release $($Version): release date $Date" -TempDirectory $TempDirectory
    $null = Invoke-GitChecked $RepoRoot @('update-ref', '-m', "release: date release/$Version", $ref, $commit, $tip)
    $commit
}

function New-ReleaseMergeCommit {
    <#
    .SYNOPSIS
        A --no-ff merge commit of From into Into (parents Into, From) made without a checkout (git merge-tree). Moves no
        branch. Throws on conflicts. Returns the commit.
    #>
    param([Parameter(Mandatory)] [string] $RepoRoot, [Parameter(Mandatory)] [string] $Into, [Parameter(Mandatory)] [string] $From, [Parameter(Mandatory)] [string] $Message)
    $merge = Invoke-Git $RepoRoot @('merge-tree', '--write-tree', '--no-messages', $Into, $From)
    if ($merge.ExitCode -eq 1) { throw "Merging $From into $Into has conflicts. Nothing was changed; merge by hand (docs/release.md)." }
    if ($merge.ExitCode -ne 0 -or $merge.Output.Count -eq 0) { throw "git merge-tree failed (exit code $($merge.ExitCode)): $($merge.Error)" }
    $tree = $merge.Output[0].Trim()
    (Invoke-GitChecked $RepoRoot @('commit-tree', $tree, '-p', $Into, '-p', $From, '-m', $Message) | Select-Object -First 1).Trim()
}

function Invoke-ReleaseMainMerge {
    <#
    .SYNOPSIS
        Gitflow step 2a, local only: merges the release commit into main (based on Base, normally the remote main), checks
        the merged files (Get-ReleaseCommitState: version and dated changelog, which also covers hotfix commits on main),
        creates the annotated tag vX.Y.Z on the merge and moves the local main branch there (compare-and-swap, so a
        concurrent change fails instead of being lost). With ExistingTagCommit (a re-run after the tag was made) only
        main is moved to the tag. Returns the merge commit.
    #>
    param(
        [Parameter(Mandatory)] [string] $RepoRoot,
        [Parameter(Mandatory)] [string] $Version,
        [Parameter(Mandatory)] [string] $Date,
        [Parameter(Mandatory)] [string] $ReleaseCommit,
        [Parameter(Mandatory)] [string] $Base,
        [AllowNull()] [AllowEmptyString()] [string] $LocalMain,
        [Parameter(Mandatory)] [string] $Remote,
        [AllowNull()] [AllowEmptyString()] [string] $ExistingTagCommit,
        [Parameter(Mandatory)] [string] $TempDirectory
    )
    $tag = ConvertTo-ReleaseTag $Version
    if ($ExistingTagCommit) { $merge = $ExistingTagCommit }
    else {
        $merge = New-ReleaseMergeCommit -RepoRoot $RepoRoot -Into $Base -From $ReleaseCommit -Message "Merge branch 'release/$Version'"
        $state = Get-ReleaseCommitState -RepoRoot $RepoRoot -Commit $merge -Version $Version -Date $Date -TempDirectory $TempDirectory
        $reasons = @($state.VersionProblem, $state.ChangelogProblem | Where-Object { $_ })
        if ($reasons.Count -gt 0) {
            throw "The merge of release/$Version into main would not be releasable: $($reasons -join ' '). Nothing was changed (no tag, main not moved)."
        }
        $null = Invoke-GitChecked $RepoRoot @('tag', '-a', $tag, '-m', "Release $Version", $merge)
    }
    if ($LocalMain) {
        $null = Invoke-GitChecked $RepoRoot @('update-ref', '-m', "release: merge release/$Version", 'refs/heads/main', $merge, $LocalMain)
    }
    else {
        $null = Invoke-GitChecked $RepoRoot @('branch', 'main', $merge)
        $null = Invoke-GitChecked $RepoRoot @('config', 'branch.main.remote', $Remote)
        $null = Invoke-GitChecked $RepoRoot @('config', 'branch.main.merge', 'refs/heads/main')
    }
    $merge
}

function Invoke-ReleaseDevelopMerge {
    <#
    .SYNOPSIS
        Gitflow step 2c, local only: merges the release commit into develop. Refuses unless develop is the checked-out
        branch, still at Develop and the working tree is clean; the merge commit is made with git merge-tree, then develop
        is fast-forwarded to it. Returns the merge commit.
    #>
    param([Parameter(Mandatory)] [string] $RepoRoot, [Parameter(Mandatory)] [string] $Version, [Parameter(Mandatory)] [string] $ReleaseCommit, [Parameter(Mandatory)] [string] $Develop)
    $head = Invoke-Git $RepoRoot @('symbolic-ref', '--quiet', 'HEAD')
    $headRef = if ($head.ExitCode -eq 0 -and $head.Output.Count -gt 0) { $head.Output[0].Trim() } else { 'a detached HEAD' }
    if ($headRef -cne 'refs/heads/develop') { throw "The merge back needs develop checked out, but HEAD is $headRef. Nothing was changed." }
    $current = (Invoke-GitChecked $RepoRoot @('rev-parse', 'refs/heads/develop') | Select-Object -First 1).Trim()
    if ($current -ne $Develop) { throw "develop moved to $current during the release (expected $Develop). Nothing was changed; re-run." }
    if (@(Get-GitStatusLines $RepoRoot).Count -gt 0) { throw 'The working tree is not clean; the merge back was not made.' }
    $merge = New-ReleaseMergeCommit -RepoRoot $RepoRoot -Into $Develop -From $ReleaseCommit -Message "Merge branch 'release/$Version' into develop"
    $null = Invoke-GitChecked $RepoRoot @('merge', '--ff-only', '--quiet', $merge)
    $merge
}

function Invoke-ReleasePush {
    <#
    .SYNOPSIS
        git push --atomic of confirmed commits (never forced). Branches: name -> commit SHA, pushed as '<sha>:refs/heads/<name>';
        Tags: name -> commit SHA the local tag must peel to, pushed as 'refs/tags/<name>:refs/tags/<name>'. Right before
        the push every local ref is compared with its confirmed SHA; a ref that moved meanwhile refuses the whole push.
        Prints git's output; throws on failure.
    #>
    param(
        [Parameter(Mandatory)] [string] $RepoRoot,
        [Parameter(Mandatory)] [string] $Remote,
        [System.Collections.IDictionary] $Branches = @{},
        [System.Collections.IDictionary] $Tags = @{}
    )
    $refspecs = [System.Collections.Generic.List[string]]::new()
    $checks = [System.Collections.Generic.List[object]]::new()
    foreach ($name in $Branches.Keys) { $checks.Add([pscustomobject]@{ Ref = "refs/heads/$name"; Sha = $Branches[$name]; Spec = "$($Branches[$name]):refs/heads/$name" }) }
    foreach ($name in $Tags.Keys) { $checks.Add([pscustomobject]@{ Ref = "refs/tags/$name"; Sha = $Tags[$name]; Spec = "refs/tags/$($name):refs/tags/$name" }) }
    if ($checks.Count -eq 0) { throw 'Nothing to push.' }
    foreach ($check in $checks) {
        $local = Invoke-Git $RepoRoot @('rev-parse', '--verify', '--quiet', "$($check.Ref)^{commit}")
        $actual = if ($local.ExitCode -eq 0 -and $local.Output.Count -gt 0) { $local.Output[0].Trim() } else { 'nothing' }
        if ($actual -ne $check.Sha) {
            throw "$($check.Ref) is $actual, but $($check.Sha) was confirmed. It moved after the confirmation: nothing was pushed. Check it and re-run."
        }
        $refspecs.Add($check.Spec)
    }
    $result = Invoke-Git $RepoRoot (@('push', '--atomic', $Remote) + $refspecs.ToArray())
    foreach ($line in @($result.Output) + @($result.Error)) { if ($line) { Write-Host "  $line" } }
    if ($result.ExitCode -ne 0) { throw "git push $Remote $($refspecs -join ' ') failed (exit code $($result.ExitCode)). Nothing is force-pushed; see docs/release.md." }
}

function Get-SmokeCleanEnvironmentArguments {
    <#
    .SYNOPSIS
        The arguments of /usr/bin/env for a start without the developer's environment (T-217, pure): env -i, then only
        HOME, the system PATH and TMPDIR, then the executable and its arguments. Nothing else reaches the app: no
        DOTNET_ROOT or other DOTNET_*, no DYLD_*, no Homebrew in PATH.
    #>
    param(
        [Parameter(Mandatory)] [string] $Executable,
        [AllowEmptyCollection()] [string[]] $Arguments = @(),
        [Parameter(Mandatory)] [string] $HomePath,
        [Parameter(Mandatory)] [string] $TempPath
    )
    foreach ($value in $HomePath, $TempPath) {
        if (-not [System.IO.Path]::IsPathRooted($value) -or $value.Contains('=')) { throw "'$value' is no absolute path for the clean environment." }
    }
    @('-i', "HOME=$HomePath", 'PATH=/usr/bin:/bin:/usr/sbin:/sbin', "TMPDIR=$TempPath", $Executable) + @($Arguments)
}

function Get-SmokeNativeLoadErrors {
    <#
    .SYNOPSIS
        The lines of the app's output or log that report a native library that failed to load (T-217, pure): dyld errors
        and the .NET exceptions of a missing or broken native library (FFmpeg, Avalonia, SkiaSharp, HarfBuzz).
    #>
    param([AllowEmptyCollection()] [AllowEmptyString()] [string[]] $Lines = @())
    $pattern = 'dyld\[\d+\]|Library not loaded|image not found|DllNotFoundException|Unable to load (shared library|DLL)|BadImageFormatException|EntryPointNotFoundException|TypeInitializationException|video decoder \(FFmpeg\) is not available'
    @($Lines | Where-Object { $_ -match $pattern })
}

function Get-LinuxContainerEngine {
    <#
    .SYNOPSIS
        The engine build/linux/container.sh uses (T-255): LAYERPEEK_CONTAINER_ENGINE when set, else podman, else docker;
        $null when none is installed.
    #>
    $engine = $env:LAYERPEEK_CONTAINER_ENGINE
    if ($engine) { return $engine }
    foreach ($name in 'podman', 'docker') { if (Get-Command $name -CommandType Application -ErrorAction SilentlyContinue) { return $name } }
    $null
}

function Get-LinuxContainerBuildCommands {
    <#
    .SYNOPSIS
        Pure (T-255, user decision 2026-11-28: Linux release builds run in the build container): the commands of
        release-build.ps1 on Linux, each the arguments of build/linux/container.sh (paths relative to the repository, which
        is /work in the container): build and test of the solution in Release, and the Native AOT publish of each RID into
        artifacts/release/<version>/publish/<rid>, exported back into the working copy (--export). The publish folder of
        the container is deleted first, so that no file of an earlier build stays in it.
    #>
    param([Parameter(Mandatory)] [string] $Version, [Parameter(Mandatory)] [string[]] $Runtimes)
    $commands = [System.Collections.Generic.List[object]]::new()
    $commands.Add([pscustomobject]@{ Description = 'dotnet build (Release, build container)'; Arguments = @('dotnet', 'build', 'LayerPeek.slnx', '-c', 'Release', '-warnaserror') })
    $commands.Add([pscustomobject]@{ Description = 'dotnet test (Release, build container)'; Arguments = @('dotnet', 'test', '--solution', 'LayerPeek.slnx', '-c', 'Release', '--no-build') })
    foreach ($rid in $Runtimes) {
        $folder = "artifacts/release/$Version/publish/$rid"
        $commands.Add([pscustomobject]@{
                Description = "dotnet publish $rid (Native AOT, build container)"
                Runtime     = $rid
                Arguments   = @('--export', $folder, '--', 'bash', '-c', "rm -rf '$folder' && dotnet publish src/LayerPeek.App/LayerPeek.App.csproj -c Release -r $rid -o '$folder' -warnaserror")
            })
    }
    $commands.ToArray()
}

function Get-GlibcSymbolVersions {
    <#
    .SYNOPSIS
        Pure: the glibc versions a file needs, from the output of objdump -T (its dynamic symbols, e.g.
        '0000000000000000      DF *UND*  0000000000000000 (GLIBC_2.34) pthread_create'), as sorted distinct [version]s.
        Only the references to glibc (*UND*) count; the versions a library defines itself (GLIBC_PRIVATE, GLIBC_2.2.5 of
        libc itself) are not needed from the system.
    #>
    param([AllowEmptyCollection()] [string[]] $ObjdumpLines)
    $versions = foreach ($line in $ObjdumpLines) {
        if ($line -match '\*UND\*.*\(GLIBC_(\d+(?:\.\d+)+)\)') { [version] $Matches[1] }
    }
    @($versions | Sort-Object -Unique)
}

function Get-GlibcRequirementProblems {
    <#
    .SYNOPSIS
        T-255: the files of a Linux publish folder (the executable and every .so) that need a glibc newer than Maximum
        (default 2.39, Ubuntu 24.04, the oldest supported Linux); one message per file, none when all of them run there.
        Also returns the newest version needed overall (Newest). Reads the files with objdump -T (binutils).
    .PARAMETER Objdump
        The objdump to run; the tests pass a stand-in script.
    #>
    param(
        [Parameter(Mandatory)] [string] $Directory,
        [version] $Maximum = $script:LinuxGlibcMaximum,
        [string] $Objdump = 'objdump'
    )
    $problems = [System.Collections.Generic.List[string]]::new()
    $newest = [version] '0.0'
    $files = @(Get-ChildItem -LiteralPath $Directory -File -Force | Where-Object { $_.Name -ceq 'LayerPeek' -or $_.Name -match '\.so(\.\d+)*$' } | Sort-Object Name)
    if ($files.Count -eq 0) { $problems.Add("No executable and no shared library in $Directory.") }
    foreach ($file in $files) {
        $lines = @(& $Objdump -T $file.FullName 2>&1)
        if ($LASTEXITCODE -ne 0) {
            $problems.Add("$Objdump -T $($file.Name) failed with exit code $($LASTEXITCODE): $($lines -join ' ')")
            continue
        }
        $versions = @(Get-GlibcSymbolVersions -ObjdumpLines ([string[]] $lines))
        if ($versions.Count -eq 0) { continue }
        $needed = $versions[-1]
        if ($needed -gt $newest) { $newest = $needed }
        if ($needed -gt $Maximum) {
            $problems.Add("$($file.Name) needs glibc $needed, newer than $Maximum (Ubuntu 24.04): build it in the build container (build/linux/container.sh).")
        }
    }
    [pscustomobject]@{ Problems = $problems.ToArray(); Newest = $newest; Files = $files.Count }
}

function Get-SmokeProfile {
    <#
    .SYNOPSIS
        The places of the user profile that the Release exe writes (it has no test mode, T-095) and the journal of their
        backup during the AOT smoke check, never anything else (on Windows only the logs and the cache below
        %LOCALAPPDATA%\LayerPeek, which may also hold the installed app).
    .DESCRIPTION
        Folders: data, logs and cache of the app (AppDataPaths.GetDefaultCacheDirectory, T-196; never the FFmpeg build
        cache LayerPeek.Build next to it); on macOS also what AppKit and the system keep under the bundle identifier
        (T-019): ~/Library/Saved Application State/<id>.savedState, ~/Library/Caches/<id> and ~/Library/HTTPStorages/<id>.
        Preferences (macOS): the defaults domains of the app, the bundle identifier (LayerPeek.app) and LayerPeek (the
        executable outside a bundle). They belong to cfprefsd, so they are never moved as files: the backup exports the
        domain and deletes it, the restore deletes what the exe wrote and imports the backup (Defaults, /usr/bin/defaults).
    .PARAMETER ProfileRoot
        A stand-in profile for the tests: <root>/data/LayerPeek, <root>/logs/LayerPeek, <root>/state/<id>.savedState,
        <root>/caches/<id>, <root>/http/<id>, <root>/caches/LayerPeek and the domains as files <root>/prefs/<domain>.plist, which a file-based
        stand-in of defaults changes (on every OS).
    .PARAMETER BundleIdentifier
        The bundle identifier; default: CFBundleIdentifier of build/macos/Info.plist.
    #>
    param([string] $ProfileRoot, [string] $BundleIdentifier)
    if (-not $BundleIdentifier) { $BundleIdentifier = Get-MacBundleIdentifier (Join-Path $PSScriptRoot '..' '..' $script:MacBundle.PlistTemplate) }
    $domains = @($BundleIdentifier, $script:MacBundle.Executable)
    if ($ProfileRoot) {
        $folders = @(
            (Join-Path $ProfileRoot 'data' 'LayerPeek'),
            (Join-Path $ProfileRoot 'logs' 'LayerPeek'),
            (Join-Path $ProfileRoot 'state' "$BundleIdentifier.savedState"),
            (Join-Path $ProfileRoot 'caches' $BundleIdentifier),
            (Join-Path $ProfileRoot 'http' $BundleIdentifier),
            (Join-Path $ProfileRoot 'caches' 'LayerPeek'))
        $preferences = Join-Path $ProfileRoot 'prefs'
        $defaults = { param($Verb, $Domain, $File) Invoke-StandInDefaults -Folder $preferences -Verb $Verb -Domain $Domain -File $File }.GetNewClosure()
    }
    elseif ($IsMacOS) {
        $library = Join-Path ([Environment]::GetFolderPath('UserProfile')) 'Library'
        $folders = @(
            (Join-Path $library 'Application Support' 'LayerPeek'),
            (Join-Path $library 'Logs' 'LayerPeek'),
            (Join-Path $library 'Saved Application State' "$BundleIdentifier.savedState"),
            (Join-Path $library 'Caches' $BundleIdentifier),
            (Join-Path $library 'HTTPStorages' $BundleIdentifier),
            (Join-Path $library 'Caches' 'LayerPeek'))
        $preferences = Join-Path $library 'Preferences'
        $defaults = { param($Verb, $Domain, $File) $arguments = @($Verb, $Domain) + @($File | Where-Object { $_ }); $null = & /usr/bin/defaults @arguments 2>&1; $LASTEXITCODE }
    }
    elseif ($IsWindows) {
        $folders = @(
            (Join-Path ([Environment]::GetFolderPath('ApplicationData')) 'LayerPeek'),
            (Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'LayerPeek' 'logs'),
            (Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'LayerPeek' 'cache'))
        $preferences = $null
        $defaults = $null
    }
    elseif ($IsLinux) {
        # T-255: the XDG base directories of the app (AppDataPaths, T-255): data, state (logs), settings and cache, each
        # from its variable when that is absolute, else the default under the home folder.
        $userHome = [Environment]::GetFolderPath('UserProfile')
        $base = {
            param($Variable, [string[]] $Default)
            $value = [Environment]::GetEnvironmentVariable($Variable)
            if ($value -and [System.IO.Path]::IsPathFullyQualified($value)) { $value } else { Join-Path $userHome @Default }
        }
        $folders = @(
            (Join-Path (& $base 'XDG_DATA_HOME' '.local', 'share') 'LayerPeek'),
            (Join-Path (& $base 'XDG_STATE_HOME' '.local', 'state') 'LayerPeek'),
            (Join-Path (& $base 'XDG_CONFIG_HOME' '.config') 'LayerPeek'),
            (Join-Path (& $base 'XDG_CACHE_HOME' '.cache') 'LayerPeek'))
        $preferences = $null
        $defaults = $null
    }
    else {
        throw 'The AOT smoke check runs on Windows, macOS and Linux only.'
    }
    $prefs = if ($preferences) { @($domains | ForEach-Object { [pscustomobject]@{ Domain = $_; Path = Join-Path $preferences "$_.plist" } }) } else { @() }
    [pscustomobject]@{ Folders = $folders; Preferences = $prefs; Defaults = $defaults; Journal = "$($folders[0]).aot-smoke-journal.json" }
}

# What the stand-in of defaults leaves after a delete (cfprefsd keeps an empty property list file).
$script:EmptyStandInPlist = 'empty plist'

function Invoke-StandInDefaults {
    <#
    .SYNOPSIS
        The stand-in of /usr/bin/defaults for the tests (pure files): a domain is the file <Folder>/<domain>.plist; export
        copies it out, import copies it in, delete leaves an empty property list behind, as cfprefsd does (seen on macOS
        27, T-019). Exit code 1 like defaults when the domain does not exist (no file or an empty one).
    #>
    param([Parameter(Mandatory)] [string] $Folder, [Parameter(Mandatory)] [string] $Verb, [Parameter(Mandatory)] [string] $Domain, [string] $File)
    $plist = Join-Path $Folder "$Domain.plist"
    switch ($Verb) {
        'export' { if (-not (Test-Path -LiteralPath $plist)) { return 1 }; Copy-Item -LiteralPath $plist -Destination $File; return 0 }
        'import' { $null = New-Item -ItemType Directory -Force -Path $Folder; Copy-Item -LiteralPath $File -Destination $plist -Force; return 0 }
        'delete' {
            if (-not (Test-Path -LiteralPath $plist) -or (Get-Content -LiteralPath $plist -Raw) -ceq $script:EmptyStandInPlist) { return 1 }
            [System.IO.File]::WriteAllText($plist, $script:EmptyStandInPlist)
            return 0
        }
        default { throw "Unknown defaults verb $Verb." }
    }
}

function Get-SmokePreferenceKeys {
    <#
    .SYNOPSIS
        The names of the top-level keys in the output of 'defaults read <domain>' (pure; values are never kept): what the
        Release exe wrote into its preferences, printed by the smoke check (T-019).
    #>
    param([Parameter(Mandatory)] [AllowEmptyCollection()] [AllowEmptyString()] [string[]] $DefaultsOutput)
    @($DefaultsOutput | Where-Object { $_ -match '^ {4}(?:"(?<q>[^"]+)"|(?<k>[^\s=]+)) = ' } | ForEach-Object { if ($Matches.ContainsKey('q')) { $Matches['q'] } else { $Matches['k'] } })
}

function Get-SmokeBackupPath {
    <# .SYNOPSIS Where the smoke check keeps a folder (or an exported domain) of the app meanwhile: next to it, so that moving it is a rename. #>
    param([Parameter(Mandatory)] [string] $Folder)
    "$Folder.aot-smoke-backup"
}

function Read-SmokeJournal {
    <#
    .SYNOPSIS
        The entries of the journal (Kind Folder / Preferences, Path, Backup, Existed, Domain), or $null without a journal.
        Refuses a journal whose entries are not exactly places of -SmokeProfile, so that a restore never deletes anything
        else. A journal of format 1 (folders only) is read too.
    #>
    param([Parameter(Mandatory)] $SmokeProfile)
    if (-not (Test-Path -LiteralPath $SmokeProfile.Journal -PathType Leaf)) { return $null }
    $journal = Get-Content -LiteralPath $SmokeProfile.Journal -Raw | ConvertFrom-Json
    $entries = foreach ($entry in @($journal.Entries)) {
        $kind = if ($entry.PSObject.Properties['Kind']) { $entry.Kind } else { 'Folder' }
        $known = switch ($kind) {
            'Folder' { $SmokeProfile.Folders -ccontains $entry.Path }
            'Preferences' { [bool] ($SmokeProfile.Preferences | Where-Object { $_.Path -ceq $entry.Path -and $_.Domain -ceq $entry.Domain }) }
            default { $false }
        }
        if (-not $known -or $entry.Backup -cne (Get-SmokeBackupPath $entry.Path) -or $entry.Existed -isnot [bool]) {
            throw "The smoke journal $($SmokeProfile.Journal) lists '$($entry.Path)', which is not a folder of the app. Nothing was changed; check it by hand."
        }
        [pscustomobject]@{ Kind = $kind; Path = $entry.Path; Backup = $entry.Backup; Existed = $entry.Existed; Domain = $(if ($kind -eq 'Preferences') { $entry.Domain } else { $null }) }
    }
    , @($entries)
}

function Backup-SmokeProfile {
    <#
    .SYNOPSIS
        Before the Release exe starts: writes the journal, then moves the existing folders of the app aside (renames next
        to them) and exports and deletes its existing defaults domains, so that the exe starts with an empty profile and
        writes nothing into the user's data.
    .DESCRIPTION
        The journal is written first and records which places existed, so that Restore-SmokeProfile can finish the job
        after a crash at any point (also in the middle of the moves). Refuses to start over a journal or a backup that is
        already there: those belong to an interrupted run and are restored first (aot-smoke.ps1 -RestoreOnly).
    #>
    param([Parameter(Mandatory)] $SmokeProfile)
    if (Test-Path -LiteralPath $SmokeProfile.Journal) { throw "A smoke journal already exists: $($SmokeProfile.Journal). Restore it first (scripts/aot-smoke.ps1 -RestoreOnly)." }
    $places = @($SmokeProfile.Folders | ForEach-Object { [pscustomobject]@{ Kind = 'Folder'; Path = $_; Domain = $null } }) +
        @($SmokeProfile.Preferences | ForEach-Object { [pscustomobject]@{ Kind = 'Preferences'; Path = $_.Path; Domain = $_.Domain } })
    $entries = foreach ($place in $places) {
        $backup = Get-SmokeBackupPath $place.Path
        if (Test-Path -LiteralPath $backup) { throw "A backup folder exists without a journal: $backup. Nothing was moved; check it by hand." }
        $entry = [ordered]@{ Kind = $place.Kind; Path = $place.Path; Backup = $backup; Existed = [bool] (Test-Path -LiteralPath $place.Path) }
        if ($place.Kind -eq 'Preferences') { $entry.Domain = $place.Domain }
        $entry
    }
    $null = New-Item -ItemType Directory -Force -Path (Split-Path -Parent $SmokeProfile.Journal)
    $temporary = "$($SmokeProfile.Journal).tmp"
    $document = [ordered]@{ Version = 2; Created = [DateTime]::UtcNow.ToString('o'); Entries = @($entries) }
    [System.IO.File]::WriteAllText($temporary, ($document | ConvertTo-Json -Depth 4) + "`n", [System.Text.UTF8Encoding]::new($false))
    [System.IO.File]::Move($temporary, $SmokeProfile.Journal)
    foreach ($entry in $entries) {
        if (-not $entry.Existed) { continue }
        if ($entry.Kind -eq 'Folder') {
            # A rename only (same parent folder): never a copy that could be left half done.
            [System.IO.Directory]::Move($entry.Path, $entry.Backup)
            continue
        }
        # cfprefsd owns the domain: exported through defaults (the backup is complete before anything is deleted).
        if ((& $SmokeProfile.Defaults 'export' $entry.Domain $entry.Backup) -ne 0 -or -not (Test-Path -LiteralPath $entry.Backup)) {
            throw "defaults export $($entry.Domain) failed; the smoke run was not started. Restore with scripts/aot-smoke.ps1 -RestoreOnly."
        }
        $null = & $SmokeProfile.Defaults 'delete' $entry.Domain $null
    }
}

function Restore-SmokeProfile {
    <#
    .SYNOPSIS
        After the smoke run (or after a crash): deletes what the exe created in the places of the app and moves the
        backups back (folders) or imports them (defaults domains). Returns $true when a journal was restored, $false when
        there was none.
    .DESCRIPTION
        Idempotent, so it can finish an interrupted restore: a place whose backup is gone is already back (or was never
        moved); a place that did not exist before the run is deleted (a defaults domain through defaults delete, also when
        cfprefsd has not written it to disk yet). The journal is deleted last. Data that existed before the run is never
        deleted: it is in the backup until it is moved back or imported.
    #>
    param([Parameter(Mandatory)] $SmokeProfile)
    $entries = Read-SmokeJournal -SmokeProfile $SmokeProfile
    if ($null -eq $entries) { return $false }
    foreach ($entry in $entries) {
        $backupExists = Test-Path -LiteralPath $entry.Backup
        if ($entry.Existed -and -not $backupExists) { continue }
        if ($entry.Kind -eq 'Preferences') {
            # Whatever the exe wrote (exit code 1: there was nothing).
            $null = & $SmokeProfile.Defaults 'delete' $entry.Domain $null
            # cfprefsd leaves the emptied domain as an empty property list file: it did not exist before the run.
            if (-not $entry.Existed -and (Test-Path -LiteralPath $entry.Path)) { Remove-Item -LiteralPath $entry.Path -Force }
            if ($entry.Existed) {
                if ((& $SmokeProfile.Defaults 'import' $entry.Domain $entry.Backup) -ne 0) { throw "defaults import $($entry.Domain) failed; the backup stays in $($entry.Backup)." }
                Remove-Item -LiteralPath $entry.Backup -Force
            }
            continue
        }
        # Created by the exe (the user's folder is in the backup, or there was none).
        if (Test-Path -LiteralPath $entry.Path) { Remove-Item -LiteralPath $entry.Path -Recurse -Force }
        if ($entry.Existed) { [System.IO.Directory]::Move($entry.Backup, $entry.Path) }
    }
    Remove-Item -LiteralPath $SmokeProfile.Journal -Force
    $true
}

function Get-ProductionToastActivatorSubKey {
    <#
    .SYNOPSIS
        The per-user registration of the production toast activator (T-068), relative to HKCU: the Release exe of the AOT
        smoke check writes its own path into its LocalServer32 when it starts (T-133).
    .PARAMETER AppEnvironmentPath
        src/LayerPeek.App/Composition/AppEnvironment.cs, which holds the CLSID (the only place it is defined).
    #>
    param([Parameter(Mandatory)] [string] $AppEnvironmentPath)
    $text = [System.IO.File]::ReadAllText($AppEnvironmentPath)
    if ($text -notmatch 'const string ProductionToastActivatorClsid = "(?<clsid>[0-9A-Fa-f-]{36})";') {
        throw "No ProductionToastActivatorClsid in $AppEnvironmentPath."
    }
    "Software\Classes\CLSID\{$($Matches['clsid'].ToUpperInvariant())}"
}

function Get-RegistryTreeState {
    <#
    .SYNOPSIS
        A registry key below HKCU with its values (name, kind, data; environment variables not expanded) and all its
        subkeys, or $null when it does not exist (T-133). Restore-RegistryTreeState writes it back exactly.
    #>
    param([Parameter(Mandatory)] [string] $SubKey)
    $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($SubKey)
    if ($null -eq $key) { return $null }
    try {
        $values = @(foreach ($name in $key.GetValueNames()) {
                [pscustomobject]@{
                    Name = $name
                    Kind = $key.GetValueKind($name)
                    Data = $key.GetValue($name, $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
                }
            })
        $subKeys = [ordered]@{}
        foreach ($name in $key.GetSubKeyNames()) { $subKeys[$name] = Get-RegistryTreeState -SubKey "$SubKey\$name" }
        [pscustomobject]@{ Values = $values; SubKeys = $subKeys }
    }
    finally {
        $key.Dispose()
    }
}

function Restore-RegistryTreeState {
    <#
    .SYNOPSIS
        Brings the key below HKCU back to a state of Get-RegistryTreeState: the key goes as a whole and, when it existed,
        is written again with exactly its values and subkeys (T-133).
    #>
    param([Parameter(Mandatory)] [string] $SubKey, [AllowNull()] $State)
    [Microsoft.Win32.Registry]::CurrentUser.DeleteSubKeyTree($SubKey, $false)
    if ($null -ne $State) { Write-RegistryTree -SubKey $SubKey -State $State }
}

function Write-RegistryTree([string] $SubKey, $State) {
    $key = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey($SubKey, $true)
    try {
        foreach ($value in $State.Values) { $key.SetValue($value.Name, $value.Data, $value.Kind) }
    }
    finally {
        $key.Dispose()
    }
    foreach ($name in $State.SubKeys.Keys) { Write-RegistryTree -SubKey "$SubKey\$name" -State $State.SubKeys[$name] }
}

function Format-RegistryTreeState {
    <#
    .SYNOPSIS
        A comparable text of a state of Get-RegistryTreeState ("(missing)" for $null): value names ignoring case, sorted.
    #>
    param([AllowNull()] $State, [string] $Indent = '')
    if ($null -eq $State) { return '(missing)' }
    $lines = [System.Collections.Generic.List[string]]::new()
    foreach ($value in @($State.Values | Sort-Object { $_.Name.ToUpperInvariant() })) {
        $data = if ($value.Data -is [byte[]]) { [Convert]::ToHexString($value.Data) } elseif ($value.Data -is [string[]]) { $value.Data -join '|' } else { [string]$value.Data }
        $lines.Add("$Indent$(if ($value.Name) { $value.Name } else { '(Default)' }) [$($value.Kind)] = $data")
    }
    foreach ($name in @($State.SubKeys.Keys | Sort-Object { $_.ToUpperInvariant() })) {
        $lines.Add("$Indent[$name]")
        $lines.Add((Format-RegistryTreeState -State $State.SubKeys[$name] -Indent "$Indent  "))
    }
    $lines -join "`n"
}

# winget (T-059). Decided by the user 2026-11-11: package identifier 3DPrint.LayerPeek, publisher "Petr Foltýnek" (the
# same as --packAuthors, which Velopack writes as Publisher of the Apps & features entry), stable versions from 1.0.0 on,
# the submission an optional step after publishing (release-publish.ps1, also when release.ps1 publishes) or
# scripts/release-winget.ps1 on its own. The first version is submitted from the reviewed manifest templates in
# build/winget (wingetcreate submit), every later one with wingetcreate update. The token comes from gh auth token at run
# time and reaches wingetcreate only through WINGET_CREATE_GITHUB_TOKEN of this process while it runs (never as an
# argument, never printed; wingetcreate's output is redacted). Windows only: wingetcreate and winget are Windows tools.
$script:Winget = [pscustomobject]@{
    PackageIdentifier  = '3DPrint.LayerPeek'
    Repository         = 'pfoltynek/LayerPeek'
    Runtime            = 'win-x64'
    # T-226 (user decision 2026-11-12, question 3): the arm64 installer goes into the manifest only when the release has
    # it (from the first release after 1.0.0 that uploads win-arm64, user decision 2026-11-16); the x64 installer is
    # always required.
    Arm64Runtime       = 'win-arm64'
    TemplateDirectory  = 'build/winget'
    PackagesRepository = 'microsoft/winget-pkgs'
    TokenVariable      = 'WINGET_CREATE_GITHUB_TOKEN'
}

function Get-WingetSettings {
    <# .SYNOPSIS The fixed values of the winget submission (T-059). #>
    $script:Winget
}

function Get-WingetInstallerFileName {
    <#
    .SYNOPSIS
        The Velopack installer of the winget package in the release: LayerPeek-<version>-win-x64-Setup.exe, or with
        -Runtime win-arm64 the one of the arm64 node (T-226).
    #>
    param([Parameter(Mandatory)] [string] $Version, [string] $Runtime = $script:Winget.Runtime)
    Get-VelopackSetupFileName -Version $Version -Runtime $Runtime
}

function Get-WingetUrls {
    <#
    .SYNOPSIS
        Pure: the version-specific URLs of the manifest (installer x64, installer arm64 for a release that has it, T-226,
        release notes) for a release of the package repository.
    #>
    param([Parameter(Mandatory)] [string] $Version)
    $base = "https://github.com/$($script:Winget.Repository)"
    $tag = ConvertTo-ReleaseTag $Version
    [pscustomobject]@{
        Installer      = "$base/releases/download/$tag/$(Get-WingetInstallerFileName -Version $Version)"
        InstallerArm64 = "$base/releases/download/$tag/$(Get-WingetInstallerFileName -Version $Version -Runtime $script:Winget.Arm64Runtime)"
        ReleaseNotes   = "$base/releases/tag/$tag"
    }
}

function Test-WingetArm64Installer {
    <#
    .SYNOPSIS
        Pure: true when the GitHub release has the win-arm64 installer (LayerPeek-<version>-win-arm64-Setup.exe), so that
        its manifest gets the arm64 node (T-226, question 3: from the first release that uploads win-arm64).
    #>
    param([AllowNull()] $Release, [Parameter(Mandatory)] [string] $Version)
    if ($null -eq $Release) { return $false }
    $setup = Get-WingetInstallerFileName -Version $Version -Runtime $script:Winget.Arm64Runtime
    [bool](@($Release.assets | Where-Object { $_ -and $_.name -ceq $setup }).Count -gt 0)
}

function Get-WingetManifestRelativePath {
    <#
    .SYNOPSIS
        Pure: the folder of the package in microsoft/winget-pkgs (manifests/3/3DPrint/LayerPeek) or, with -Version, of
        one version (manifests/3/3DPrint/LayerPeek/1.0.0): lower-case first letter, then each segment of the identifier.
    #>
    param([string] $Version)
    $id = $script:Winget.PackageIdentifier
    $parts = @('manifests', $id.Substring(0, 1).ToLowerInvariant()) + $id.Split('.')
    if ($Version) { $parts += $Version }
    $parts -join '/'
}

function ConvertTo-WingetManifests {
    <#
    .SYNOPSIS
        Pure: the manifest files of one version (file name -> text) from the templates in build/winget: @VERSION@,
        @RELEASE_DATE@ (YYYY-MM-DD) and @INSTALLER_SHA256@ (upper case, as wingetcreate writes it) are replaced.
        The installer template has the arm64 node between the lines '# @ARM64_BEGIN@' and '# @ARM64_END@' (T-226): with
        -Arm64InstallerSha256 (the release has the win-arm64 installer) the marker lines are dropped and
        @INSTALLER_SHA256_ARM64@ is replaced, without it the whole block is dropped (a manifest with x64 only).
        Throws when a template is missing, the installer template has not exactly one arm64 block, a placeholder is left
        over or a value is malformed.
    #>
    param(
        [Parameter(Mandatory)] [hashtable] $Templates,
        [Parameter(Mandatory)] [string] $Version,
        [Parameter(Mandatory)] [string] $ReleaseDate,
        [Parameter(Mandatory)] [string] $InstallerSha256,
        [string] $Arm64InstallerSha256
    )
    if (-not (Test-ReleaseVersion $Version)) { throw "'$Version' is not a version in the form X.Y.Z." }
    if ($ReleaseDate -notmatch '^\d{4}-\d{2}-\d{2}$') { throw "Release date '$ReleaseDate' is not in the form YYYY-MM-DD." }
    if ($InstallerSha256 -notmatch '^[0-9A-Fa-f]{64}$') { throw "'$InstallerSha256' is no SHA256 (64 hex digits)." }
    if ($PSBoundParameters.ContainsKey('Arm64InstallerSha256') -and $Arm64InstallerSha256 -notmatch '^[0-9A-Fa-f]{64}$') { throw "'$Arm64InstallerSha256' is no SHA256 of the arm64 installer (64 hex digits)." }
    $id = $script:Winget.PackageIdentifier
    $names = @("$id.yaml", "$id.installer.yaml", "$id.locale.en-US.yaml")
    $missing = @($names | Where-Object { -not $Templates.ContainsKey($_) })
    if ($missing.Count -gt 0) { throw "winget manifest template(s) missing: $($missing -join ', ')." }
    $arm64Block = [regex]::new('(?m)^# @ARM64_BEGIN@[^\n]*\n(?<node>(?:(?!# @ARM64_(?:BEGIN|END)@)[^\n]*\n)*?)# @ARM64_END@[^\n]*(?:\n|$)')
    $result = [ordered]@{}
    foreach ($name in $names) {
        $text = $Templates[$name] -replace '\r\n', "`n"
        if ($name -ceq "$id.installer.yaml") {
            $blocks = $arm64Block.Matches($text)
            $markers = [regex]::Matches($text, '(?m)^# @ARM64_(?:BEGIN|END)@').Count
            if ($blocks.Count -ne 1 -or $markers -ne 2) { throw "winget manifest template $name must have exactly one arm64 block ('# @ARM64_BEGIN@' ... '# @ARM64_END@')." }
            $node = if ($Arm64InstallerSha256) { $blocks[0].Groups['node'].Value.Replace('@INSTALLER_SHA256_ARM64@', $Arm64InstallerSha256.ToUpperInvariant()) } else { '' }
            $text = $text.Substring(0, $blocks[0].Index) + $node + $text.Substring($blocks[0].Index + $blocks[0].Length)
        }
        $text = $text.Replace('@VERSION@', $Version).Replace('@RELEASE_DATE@', $ReleaseDate).Replace('@INSTALLER_SHA256@', $InstallerSha256.ToUpperInvariant())
        if ($text -match '@[A-Z0-9_]+@') { throw "winget manifest template $name has an unknown placeholder $($Matches[0])." }
        $result[$name] = $text
    }
    $result
}

function Read-WingetTemplates {
    <# .SYNOPSIS The manifest templates of build/winget (file name -> text, UTF-8). #>
    param([Parameter(Mandatory)] [string] $Directory)
    if (-not (Test-Path -LiteralPath $Directory -PathType Container)) { throw "The winget manifest templates are missing: $Directory." }
    $templates = @{}
    foreach ($file in @(Get-ChildItem -LiteralPath $Directory -File -Filter '*.yaml')) {
        $templates[$file.Name] = [System.IO.File]::ReadAllText($file.FullName, [System.Text.UTF8Encoding]::new($false))
    }
    $templates
}

function Write-WingetManifests {
    <# .SYNOPSIS Writes the manifest files into an empty or new folder (UTF-8 without BOM, LF); returns the folder. #>
    param([Parameter(Mandatory)] $Manifests, [Parameter(Mandatory)] [string] $Directory)
    if ((Test-Path -LiteralPath $Directory) -and @(Get-ChildItem -LiteralPath $Directory -Force).Count -gt 0) {
        throw "The folder $Directory is not empty; the manifests go into an empty or new folder."
    }
    $null = New-Item -ItemType Directory -Path $Directory -Force
    foreach ($name in $Manifests.Keys) {
        [System.IO.File]::WriteAllText((Join-Path $Directory $name), ($Manifests[$name] -replace '\r\n', "`n"), [System.Text.UTF8Encoding]::new($false))
    }
    (Resolve-Path -LiteralPath $Directory).ProviderPath
}

function Get-WingetPreflightProblems {
    <#
    .SYNOPSIS
        Pure: what rules out a winget submission before anything is read from GitHub. Only stable versions (not 0.x; the
        user decided 2026-11-11 to start with 1.0.0), only releases of the package repository (never a trial repository),
        and only on Windows unless -AnyOs (writing the manifest files for review works everywhere).
    #>
    param(
        [Parameter(Mandatory)] [string] $Version,
        [string] $Repository,
        [Parameter(Mandatory)] [string] $HostOs,
        [switch] $AnyOs
    )
    $problems = [System.Collections.Generic.List[string]]::new()
    if (-not (Test-ReleaseVersion $Version)) { $problems.Add("'$Version' is not a version in the form X.Y.Z.") }
    elseif (Test-PrereleaseVersion $Version) { $problems.Add("Version $Version is a pre-release (0.x). winget gets stable versions only, from 1.0.0 on (T-059).") }
    if ($Repository -and $Repository -ne $script:Winget.Repository) {
        $problems.Add("winget installs the releases of $($script:Winget.Repository) only; $Repository is not submitted (a trial repository never goes to winget).")
    }
    if (-not $AnyOs -and $HostOs -ne 'windows') {
        $problems.Add('The winget submission runs on Windows only (wingetcreate and winget are Windows tools). Run it on a Windows machine: pwsh scripts/release-winget.ps1 -Version ' + $Version + ' (docs/release.md, "Publikace do winget").')
    }
    $problems.ToArray()
}

function Get-WingetReleaseProblems {
    <#
    .SYNOPSIS
        Pure: the published GitHub release must have the Windows installer, completely uploaded with its SHA256 (winget
        downloads it from the release URL and compares the hash). Returns the problems.
    #>
    param([AllowNull()] $Release, [Parameter(Mandatory)] [string] $Version)
    $tag = ConvertTo-ReleaseTag $Version
    $setup = Get-WingetInstallerFileName -Version $Version
    if ($null -eq $Release) { return @("There is no release $tag on GitHub. winget gets a version only after it is published (scripts/release-publish.ps1).") }
    if ($Release.isDraft) { return @("Release $tag is still a draft. Publish it first (scripts/release-publish.ps1); winget downloads the installer from the published release.") }
    $asset = @($Release.assets | Where-Object { $_.name -ceq $setup }) | Select-Object -First 1
    if ($null -eq $asset) { return @("Release $tag has no $setup. Published releases are immutable (T-180), so it can never be added: winget gets this version only if the release has the Windows installer.") }
    # T-226: the arm64 installer is optional, but when the release has it, it goes into the manifest and must be complete too.
    $setups = @($setup)
    if (Test-WingetArm64Installer -Release $Release -Version $Version) { $setups += Get-WingetInstallerFileName -Version $Version -Runtime $script:Winget.Arm64Runtime }
    foreach ($name in $setups) {
        $asset = @($Release.assets | Where-Object { $_.name -ceq $name }) | Select-Object -First 1
        if ($asset.PSObject.Properties['state'] -and $asset.state -and $asset.state -ne 'uploaded') { return @("$name in release $tag is not completely uploaded (state $($asset.state)).") }
        $digest = if ($asset.PSObject.Properties['digest']) { "$($asset.digest)" } else { '' }
        if ($digest -notmatch '^sha256:[0-9a-fA-F]{64}$') { return @("GitHub reports no SHA256 for $name in release $tag; it is needed for the manifest.") }
    }
    @()
}

function Get-WingetInstallerSha256 {
    <#
    .SYNOPSIS
        The SHA256 of the installer asset (upper case) from GitHub's digest, x64 or with -Runtime win-arm64 the arm64 one
        (T-226); checked by Get-WingetReleaseProblems.
    #>
    param([Parameter(Mandatory)] $Release, [Parameter(Mandatory)] [string] $Version, [string] $Runtime = $script:Winget.Runtime)
    $setup = Get-WingetInstallerFileName -Version $Version -Runtime $Runtime
    $asset = @($Release.assets | Where-Object { $_.name -ceq $setup }) | Select-Object -First 1
    "$($asset.digest)".Substring('sha256:'.Length).ToUpperInvariant()
}

function Get-WingetReleaseDate {
    <# .SYNOPSIS The release date (YYYY-MM-DD, UTC) from publishedAt of the GitHub release; $Fallback when GitHub has none. #>
    param([Parameter(Mandatory)] $Release, [Parameter(Mandatory)] [string] $Fallback)
    $published = if ($Release.PSObject.Properties['publishedAt']) { $Release.publishedAt } else { $null }
    if (-not $published) { return $Fallback }
    $value = if ($published -is [datetime]) { $published } else { [datetime]::Parse("$published", [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::AdjustToUniversal -bor [Globalization.DateTimeStyles]::AssumeUniversal) }
    $value.ToUniversalTime().ToString('yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture)
}

function Get-WingetPullRequestProblems {
    <#
    .SYNOPSIS
        Pure: open pull requests in microsoft/winget-pkgs whose title names the package (objects with title and url).
        One for the same version: never a second one. The first version not merged yet (Mode new): a later version would
        be a second "New package" pull request, so wait until it is merged.
    #>
    param([AllowEmptyCollection()] [object[]] $PullRequests = @(), [Parameter(Mandatory)] [string] $Version, [Parameter(Mandatory)] [ValidateSet('new', 'update')] [string] $Mode)
    $id = [regex]::Escape($script:Winget.PackageIdentifier)
    $mine = @($PullRequests | Where-Object { $_ -and "$($_.title)" -match "(?i)(^|[^\w.])$id([^\w.]|$)" })
    $problems = [System.Collections.Generic.List[string]]::new()
    $escaped = [regex]::Escape($Version)
    foreach ($pr in $mine) {
        if ("$($pr.title)" -match "(^|[^\d.])$escaped([^\d.]|$)") { $problems.Add("An open pull request for $($script:Winget.PackageIdentifier) $Version already exists: $($pr.url)") }
        elseif ($Mode -eq 'new') { $problems.Add("The package is not in winget yet and its pull request is still open: $($pr.url) ($($pr.title)). Wait until it is merged, then submit $Version (wingetcreate update).") }
    }
    $problems.ToArray()
}

function Get-WingetCreateArguments {
    <#
    .SYNOPSIS
        Pure: the wingetcreate arguments, never with a token (it reaches wingetcreate through the environment).
        new: wingetcreate submit of the folder with the reviewed manifests; update: wingetcreate update with the version,
        the installer URL (with -Arm64 also the one of the arm64 installer, T-226), release notes URL and release date,
        submitted at once. The architecture needs no override ('<url>|x64'): wingetcreate takes it from the URL first
        (…-win-x64-Setup.exe, …-win-arm64-Setup.exe, doc/update.md of winget-create). Pull request titles as the
        winget-pkgs template asks: "New package: <id> version X.Y.Z" / "Update: <id> to X.Y.Z".
    #>
    param(
        [Parameter(Mandatory)] [ValidateSet('new', 'update')] [string] $Mode,
        [Parameter(Mandatory)] [string] $Version,
        [string] $ManifestDirectory,
        [string] $ReleaseDate,
        [switch] $Arm64
    )
    $id = $script:Winget.PackageIdentifier
    if ($Mode -eq 'new') {
        if (-not $ManifestDirectory) { throw 'wingetcreate submit needs the folder of the manifests.' }
        return @('submit', '--prtitle', "New package: $id version $Version", $ManifestDirectory)
    }
    if ($ReleaseDate -notmatch '^\d{4}-\d{2}-\d{2}$') { throw "Release date '$ReleaseDate' is not in the form YYYY-MM-DD." }
    $urls = Get-WingetUrls -Version $Version
    $installers = @($urls.Installer) + @(if ($Arm64) { $urls.InstallerArm64 })
    @(
        'update', $id,
        '--version', $Version,
        '--urls') + $installers + @(
        '--release-notes-url', $urls.ReleaseNotes,
        '--release-date', $ReleaseDate,
        '--prtitle', "Update: $id to $Version",
        '--submit'
    )
}

function Get-WingetTokenProblems {
    <#
    .SYNOPSIS
        Pure: whether the token of gh can be used by wingetcreate. Never puts the token into a message. Fine-grained
        personal access tokens (github_pat_…) are not supported by wingetcreate (doc/token.md of winget-create) and cannot
        fork microsoft/winget-pkgs when they are limited to the LayerPeek repository (T-180).
    #>
    param([AllowNull()] [AllowEmptyString()] [string] $Token)
    if ([string]::IsNullOrWhiteSpace($Token)) { return @('gh auth token returned no token. Log in for the submission with gh auth login (steps below).') }
    if ($Token.StartsWith('github_pat_', [StringComparison]::Ordinal)) {
        return @('The token of gh is a fine-grained personal access token (for example from GH_TOKEN, T-180). wingetcreate supports gh OAuth logins and classic tokens only (it forks microsoft/winget-pkgs). Log in for the submission with gh auth login (steps below).')
    }
    if ($Token -match '\s') { return @('The token of gh contains white space; gh auth token returned something unexpected.') }
    @()
}

# The scopes wingetcreate needs (verified 2026-11-11): doc/token.md of winget-create asks for a classic token with
# public_repo ("to allow access to public repositories"; delete_repo only optional, to delete a fork after a failed PR),
# its own OAuth login (GitHubOAuth.cs) requests repo, which includes public_repo. Fine-grained tokens: not supported (#595).
$script:WingetTokenScopes = @('public_repo', 'repo')

function Get-WingetTokenScopeProblems {
    <#
    .SYNOPSIS
        Pure: whether the scopes of the gh token (the X-OAuth-Scopes header GitHub sends for gh OAuth logins and classic
        tokens) let wingetcreate fork microsoft/winget-pkgs and open the pull request. No header: a fine-grained or GitHub
        App token, which wingetcreate does not support. Never gets or names the token itself.
    #>
    param([Parameter(Mandatory)] $Scopes)
    if ($Scopes.Invalid) { return @('GitHub does not accept the token of gh (HTTP 401, expired or revoked). Log in for the submission with gh auth login (steps below).') }
    if (-not $Scopes.HasScopes) {
        return @('The token of gh has no OAuth scopes: it is a fine-grained personal access token or a GitHub App token (for example GH_TOKEN of T-180). wingetcreate supports gh OAuth logins and classic tokens only, with the public_repo scope (it forks microsoft/winget-pkgs). Log in for the submission with gh auth login (steps below).')
    }
    $granted = @($Scopes.Scopes | ForEach-Object { "$_".Trim() } | Where-Object { $_ })
    if (-not @($granted | Where-Object { $script:WingetTokenScopes -ccontains $_ })) {
        $list = if ($granted.Count -gt 0) { $granted -join ', ' } else { 'none' }
        return @("The token of gh lacks the public_repo scope that wingetcreate needs to fork microsoft/winget-pkgs (scopes: $list). Log in for the submission with gh auth login (steps below).")
    }
    @()
}

function Get-GhTokenScopes {
    <#
    .SYNOPSIS
        The OAuth scopes of the token gh uses, from the X-OAuth-Scopes header of GET /user (gh api --include). The token
        itself is never read, printed or passed: gh sends it. HasScopes is $false when GitHub sends no such header
        (fine-grained and GitHub App tokens); Invalid when GitHub answers 401. Throws on any other gh failure.
    #>
    $all = & gh api --include user 2>&1
    $exitCode = $LASTEXITCODE
    $lines = @($all | ForEach-Object { "$_" })
    if ($exitCode -ne 0) {
        $text = ($lines -join ' ').Trim()
        if ($text -match 'HTTP 401|Bad credentials') { return [pscustomobject]@{ Invalid = $true; HasScopes = $false; Scopes = @() } }
        throw "gh api user failed (exit code $exitCode): $text"
    }
    foreach ($line in $lines) {
        if ($line -match '^\s*$') { break }
        if ($line -match '^(?i:X-OAuth-Scopes):\s*(.*)$') {
            return [pscustomobject]@{ Invalid = $false; HasScopes = $true; Scopes = @($Matches[1].Split(',') | ForEach-Object { $_.Trim() } | Where-Object { $_ }) }
        }
    }
    [pscustomobject]@{ Invalid = $false; HasScopes = $false; Scopes = @() }
}

function Get-WingetLoginInstructions {
    <#
    .SYNOPSIS
        Pure: how to log in for the submission (user decision 2026-11-11): a temporary gh auth login (OAuth in the
        browser) only for it, then gh auth logout and the usual authentication again (T-180: GH_TOKEN). gh prefers
        GH_TOKEN / GITHUB_TOKEN over a login and gh auth login refuses to run while one is set, so a set variable is
        cleared first, in this terminal only. -TokenVariables: the names of those variables that are set (never values).
    #>
    param([Parameter(Mandatory)] [string] $Version, [AllowEmptyCollection()] [string[]] $TokenVariables = @())
    $lines = [System.Collections.Generic.List[string]]::new()
    $lines.Add('Log in to GitHub only for this submission (docs/release.md, "Publikace do winget", Token):')
    $step = 1
    foreach ($name in @($TokenVariables | Where-Object { $_ })) {
        $lines.Add("  $step. Remove-Item Env:$name   # this terminal only; gh uses $name instead of a login")
        $step++
    }
    $lines.Add("  $step. gh auth login --hostname github.com --web --git-protocol https")
    $lines.Add('     OAuth in the browser. gh asks for its default scopes (repo, read:org, gist); repo covers the public_repo that')
    $lines.Add('     wingetcreate needs. Answer No to "Authenticate Git with your GitHub credentials?".')
    $step++
    $lines.Add("  $step. pwsh scripts/release-winget.ps1 -Version $Version")
    $step++
    $lines.Add("  $step. gh auth logout --hostname github.com   # afterwards; then your usual login again (T-180: set GH_TOKEN as before)")
    $lines.ToArray()
}

function Write-WingetLoginInstructions {
    <# .SYNOPSIS Prints Get-WingetLoginInstructions for the token variables set in this process (names only). #>
    param([Parameter(Mandatory)] [string] $Version)
    $set = @('GH_TOKEN', 'GITHUB_TOKEN' | Where-Object { [Environment]::GetEnvironmentVariable($_) })
    foreach ($line in (Get-WingetLoginInstructions -Version $Version -TokenVariables $set)) { Write-Host $line -ForegroundColor Yellow }
}

# wingetcreate's settings.json (verified in winget-create 2026-11-11, UserSettings.cs and Common.cs): in the app state
# folder, which is the LocalState folder of the MSIX package when wingetcreate runs packaged and
# %LOCALAPPDATA%\Microsoft\WindowsPackageManagerManifestCreator otherwise (the portable wingetcreate.exe). The winget
# manifest of Microsoft.WingetCreate offers both (msix and portable), so both are handled. Telemetry is read at the start of every run (Program.cs) and is on by default; the first run
# without settings.json writes it with telemetry on. User decision 2026-11-11: switch it off before wingetcreate runs.
$script:WingetCreate = [pscustomobject]@{
    PackageFamilyName = 'Microsoft.WindowsPackageManagerManifestCreator_8wekyb3d8bbwe'
    ModuleName        = 'WindowsPackageManagerManifestCreator'
    SettingsFileName  = 'settings.json'
    SettingsSchema    = 'https://aka.ms/wingetcreate-settings.schema.0.1.json'
}

function Get-WingetCreateSettingsPaths {
    <#
    .SYNOPSIS
        Pure: the settings.json files of wingetcreate to switch telemetry off in. The packaged one when the MSIX package
        folder exists (-PackageFolderExists); the unpackaged one when wingetcreate is not the app execution alias of the
        package (…\Microsoft\WindowsApps\wingetcreate.exe), or when there is no package folder. Both can apply.
    #>
    param(
        [Parameter(Mandatory)] [string] $LocalAppData,
        [AllowNull()] [AllowEmptyString()] [string] $CommandPath,
        [switch] $PackageFolderExists
    )
    $paths = [System.Collections.Generic.List[string]]::new()
    $c = $script:WingetCreate
    if ($PackageFolderExists) { $paths.Add((Join-Path $LocalAppData 'Packages' $c.PackageFamilyName 'LocalState' $c.SettingsFileName)) }
    $alias = "$CommandPath" -match '(?i)[\\/]Microsoft[\\/]WindowsApps[\\/]'
    if (-not $PackageFolderExists -or -not $alias) { $paths.Add((Join-Path $LocalAppData 'Microsoft' $c.ModuleName $c.SettingsFileName)) }
    $paths.ToArray()
}

function ConvertTo-WingetCreateSettingsWithoutTelemetry {
    <#
    .SYNOPSIS
        Pure: the text of wingetcreate's settings.json with "Telemetry": { "disable": true }, every other setting kept.
        $null when it is already switched off (nothing to write). Throws when the existing text is not a JSON object:
        wingetcreate would ignore such a file (and run with telemetry on), and it is not ours to overwrite.
    #>
    param([AllowNull()] [AllowEmptyString()] [string] $Text)
    if ([string]::IsNullOrWhiteSpace($Text)) {
        $settings = [ordered]@{ '$schema' = $script:WingetCreate.SettingsSchema; Telemetry = [ordered]@{ disable = $true } }
        return ($settings | ConvertTo-Json -Depth 10)
    }
    try { $settings = $Text | ConvertFrom-Json -AsHashtable -Depth 64 }
    catch { throw "wingetcreate's settings.json is not valid JSON ($($_.Exception.Message)); fix or delete it (wingetcreate settings)." }
    if ($settings -isnot [System.Collections.IDictionary]) { throw "wingetcreate's settings.json is not a JSON object; fix or delete it (wingetcreate settings)." }
    # Newtonsoft (wingetcreate) matches property names case-insensitively; keep the spelling the file has.
    $key = @($settings.Keys | Where-Object { "$_" -ieq 'Telemetry' }) | Select-Object -First 1
    if (-not $key) { $key = 'Telemetry'; $settings[$key] = [ordered]@{} }
    $telemetry = $settings[$key]
    if ($telemetry -isnot [System.Collections.IDictionary]) { $telemetry = [ordered]@{}; $settings[$key] = $telemetry }
    $disableKey = @($telemetry.Keys | Where-Object { "$_" -ieq 'disable' }) | Select-Object -First 1
    if ($disableKey -and $telemetry[$disableKey] -is [bool] -and $telemetry[$disableKey]) { return $null }
    if (-not $disableKey) { $disableKey = 'disable' }
    $telemetry[$disableKey] = $true
    $settings | ConvertTo-Json -Depth 64
}

function Set-WingetCreateTelemetryDisabled {
    <#
    .SYNOPSIS
        Switches wingetcreate's telemetry off in one settings.json (created with its folder when missing), idempotently and
        without touching other settings. Returns 'created', 'updated' or 'unchanged'. Throws when the file is no JSON object.
    #>
    param([Parameter(Mandatory)] [string] $Path)
    $exists = Test-Path -LiteralPath $Path -PathType Leaf
    $text = if ($exists) { [System.IO.File]::ReadAllText($Path) } else { $null }
    $new = ConvertTo-WingetCreateSettingsWithoutTelemetry -Text $text
    if ($null -eq $new) { return 'unchanged' }
    $null = New-Item -ItemType Directory -Path (Split-Path -Parent $Path) -Force
    [System.IO.File]::WriteAllText($Path, $new, [System.Text.UTF8Encoding]::new($false))
    if ($exists -and -not [string]::IsNullOrWhiteSpace($text)) { 'updated' } else { 'created' }
}

function Disable-WingetCreateTelemetry {
    <#
    .SYNOPSIS
        Switches wingetcreate's telemetry off in each of its settings.json files (Get-WingetCreateSettingsPaths for this
        user) and prints what it did. Run before every wingetcreate call of the release scripts; can be run by hand right
        after installing wingetcreate. -Paths overrides the files (tests). Throws when a file cannot be fixed.
    #>
    param([string[]] $Paths)
    if (-not $Paths) {
        $localAppData = if ($env:LOCALAPPDATA) { $env:LOCALAPPDATA } else { [Environment]::GetFolderPath('LocalApplicationData') }
        $command = Get-Command wingetcreate -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        $packageFolder = Join-Path $localAppData 'Packages' $script:WingetCreate.PackageFamilyName
        $Paths = Get-WingetCreateSettingsPaths -LocalAppData $localAppData -CommandPath $(if ($command) { $command.Source } else { '' }) -PackageFolderExists:(Test-Path -LiteralPath $packageFolder -PathType Container)
    }
    foreach ($path in $Paths) {
        $result = Set-WingetCreateTelemetryDisabled -Path $path
        Write-Host "wingetcreate telemetry: off ($result, $path)"
    }
}

function Protect-WingetOutput {
    <# .SYNOPSIS Pure: a line of tool output with every occurrence of the secret replaced by ***. #>
    param([AllowNull()] [AllowEmptyString()] [string] $Line, [AllowNull()] [AllowEmptyString()] [string] $Secret)
    if ([string]::IsNullOrEmpty($Line) -or [string]::IsNullOrEmpty($Secret)) { return "$Line" }
    $Line.Replace($Secret, '***')
}

function Invoke-WingetTool {
    <#
    .SYNOPSIS
        Runs wingetcreate (or winget) with the arguments and returns its exit code. With -Token the token is in
        WINGET_CREATE_GITHUB_TOKEN of this process only while the tool runs (an earlier value is restored afterwards),
        never on the command line. Every output line (stdout and stderr) is printed with the token replaced by ***.
    #>
    param(
        [Parameter(Mandatory)] [string] $Tool,
        [Parameter(Mandatory)] [string[]] $Arguments,
        [AllowNull()] [AllowEmptyString()] [string] $Token
    )
    $variable = $script:Winget.TokenVariable
    $saved = [Environment]::GetEnvironmentVariable($variable)
    try {
        if ($Token) { [Environment]::SetEnvironmentVariable($variable, $Token) }
        & $Tool @Arguments 2>&1 | ForEach-Object { Write-Host (Protect-WingetOutput -Line "$_" -Secret $Token) }
        $LASTEXITCODE
    }
    finally {
        [Environment]::SetEnvironmentVariable($variable, $saved)
    }
}

function Get-WingetPackageState {
    <#
    .SYNOPSIS
        'update' when microsoft/winget-pkgs has the package folder (manifests/3/3DPrint/LayerPeek), 'new' when GitHub
        answers 404. Throws on any other gh failure (network, rate limit), so that a failure never leads to a second
        "New package" pull request.
    #>
    $path = "repos/$($script:Winget.PackagesRepository)/contents/$(Get-WingetManifestRelativePath)"
    $all = & gh api $path --silent 2>&1
    $exitCode = $LASTEXITCODE
    if ($exitCode -eq 0) { return 'update' }
    $stderr = (@($all | ForEach-Object { "$_" }) -join ' ').Trim()
    if ($stderr -match 'HTTP 404|Not Found') { return 'new' }
    throw "gh api $path failed (exit code $exitCode): $stderr"
}

function Get-WingetOpenPullRequests {
    <# .SYNOPSIS Open pull requests in microsoft/winget-pkgs that name the package in their title (title, url). #>
    $id = $script:Winget.PackageIdentifier
    $all = & gh pr list --repo $script:Winget.PackagesRepository --state open --search "$id in:title" --json 'number,title,url' 2>&1
    $exitCode = $LASTEXITCODE
    $stdout = @($all | Where-Object { $_ -isnot [System.Management.Automation.ErrorRecord] } | ForEach-Object { "$_" }) -join "`n"
    if ($exitCode -ne 0) {
        $stderr = (@($all | Where-Object { $_ -is [System.Management.Automation.ErrorRecord] } | ForEach-Object { "$_" }) -join ' ').Trim()
        throw "gh pr list --repo $($script:Winget.PackagesRepository) failed (exit code $exitCode): $stderr"
    }
    if ([string]::IsNullOrWhiteSpace($stdout)) { return @() }
    @($stdout | ConvertFrom-Json)
}

function Get-WingetOffer {
    <#
    .SYNOPSIS
        Pure: what release-publish.ps1 (also run by release.ps1) says about winget once a release is published
        (T-059). Ask = $true only when the submission can run now: a stable version of the package repository on Windows
        whose release has the Windows installer. Otherwise Lines say why not, or how to submit later on Windows.
    #>
    param(
        [Parameter(Mandatory)] [string] $Version,
        [string] $Repository,
        [Parameter(Mandatory)] [string] $HostOs,
        [AllowEmptyCollection()] [string[]] $AssetNames = @()
    )
    $command = "pwsh scripts/release-winget.ps1 -Version $Version"
    if (-not (Test-ReleaseVersion $Version) -or (Test-PrereleaseVersion $Version)) {
        return [pscustomobject]@{ Ask = $false; Lines = @("winget: $Version is a pre-release, it is not submitted (stable versions only, T-059).") }
    }
    if ($Repository -and $Repository -ne $script:Winget.Repository) {
        return [pscustomobject]@{ Ask = $false; Lines = @("winget: $Repository is not $($script:Winget.Repository), nothing is submitted.") }
    }
    $setup = Get-WingetInstallerFileName -Version $Version
    if ($AssetNames -cnotcontains $setup) {
        return [pscustomobject]@{ Ask = $false; Lines = @("winget: the release has no $setup, so this version is not submitted to winget (published releases are immutable, T-180).") }
    }
    if ($HostOs -ne 'windows') {
        return [pscustomobject]@{ Ask = $false; Lines = @("winget: submit $Version on a Windows machine (wingetcreate is a Windows tool): $command (docs/release.md, ""Publikace do winget"").") }
    }
    [pscustomobject]@{ Ask = $true; Lines = @("winget: $Version can be submitted to microsoft/winget-pkgs now ($command does the same later).") }
}

function Invoke-WingetReleaseOffer {
    <#
    .SYNOPSIS
        The optional winget step at the end of release-publish.ps1 (also when release.ps1 publishes): prints the
        offer and, when it can run and the user answers y, runs the submission (Invoke-WingetRelease, which prints the plan
        and asks once more before the pull request is opened). Never throws: a
        failed submission is reported with the command to re-run it, the release itself stays published.
    #>
    param(
        [Parameter(Mandatory)] [string] $RepoRoot,
        [Parameter(Mandatory)] [string] $Version,
        [string] $Repository,
        [AllowEmptyCollection()] [string[]] $AssetNames = @(),
        [string] $HostOs = (Get-HostOs),
        [scriptblock] $Confirm = { param($Question) Read-Host $Question }
    )
    try {
        $offer = Get-WingetOffer -Version $Version -Repository $Repository -HostOs $HostOs -AssetNames $AssetNames
        foreach ($line in $offer.Lines) { Write-Host $line }
        if (-not $offer.Ask) { return }
        $answer = try { & $Confirm "Submit LayerPeek $Version to winget (microsoft/winget-pkgs) now? [y/N]" } catch { '' }
        if ("$answer".Trim() -notmatch '^(?i:y|yes)$') {
            Write-Host "winget: not submitted. Later on Windows: pwsh scripts/release-winget.ps1 -Version $Version" -ForegroundColor Yellow
            return
        }
        # The plan is printed next and confirmed once more before the pull request is opened.
        $ok = Invoke-WingetRelease -RepoRoot $RepoRoot -Version $Version -Repository $Repository -HostOs $HostOs -Confirm $Confirm
        if (-not $ok) { Write-Host "winget: the submission did not finish. Fix the cause and re-run: pwsh scripts/release-winget.ps1 -Version $Version" -ForegroundColor Yellow }
    }
    catch {
        Write-Host "winget: the submission FAILED: $_" -ForegroundColor Red
        Write-Host "Re-run it on Windows: pwsh scripts/release-winget.ps1 -Version $Version (docs/release.md)" -ForegroundColor Yellow
    }
}

function Invoke-WingetRelease {
    <#
    .SYNOPSIS
        The winget submission of a published release (T-059, docs/release.md "Publikace do winget"). Returns $true when it
        is done (submitted, or the manifests written / the dry run printed), $false when refused or not confirmed.
    .DESCRIPTION
        Checks: stable version of the package repository, Windows (except -OutputDirectory), gh logged in, wingetcreate
        (and for the first version winget) installed, the published release has the installer with its SHA256, no open
        pull request in the way. The first version (the package folder is not in microsoft/winget-pkgs yet) is made from
        the templates in build/winget, checked with winget validate and sent with wingetcreate submit; every later version
        with wingetcreate update --submit. Before the plan the scopes of the gh token are checked (gh api, the token itself
        is not read): without public_repo (a fine-grained GH_TOKEN of T-180) it refuses and prints how to log in only for
        the submission (gh auth login, afterwards gh auth logout). The token is read with gh auth token only after the
        confirmation; wingetcreate's telemetry is switched off in its settings.json right before it runs.
        -OutputDirectory only writes the manifests of the version (for winget validate and winget install --manifest
        before the first submission, or for review on any OS); -DryRun only prints the plan.
    #>
    param(
        [Parameter(Mandatory)] [string] $RepoRoot,
        [Parameter(Mandatory)] [string] $Version,
        [string] $Repository,
        [string] $HostOs = (Get-HostOs),
        [string] $OutputDirectory,
        [switch] $DryRun,
        [scriptblock] $Confirm = { param($Question) Read-Host $Question },
        [string[]] $WingetCreateSettingsPaths
    )
    $settings = $script:Winget
    $problems = [System.Collections.Generic.List[string]]::new()
    foreach ($p in @(Get-WingetPreflightProblems -Version $Version -Repository $Repository -HostOs $HostOs -AnyOs:([bool]$OutputDirectory))) { $problems.Add($p) }
    if ($problems.Count -gt 0) { Write-Problems -Problems $problems -Action 'winget'; return $false }

    foreach ($p in @(Get-GhProblems)) { $problems.Add($p) }
    if (-not $OutputDirectory -and -not (Get-Command wingetcreate -ErrorAction SilentlyContinue)) {
        $problems.Add('wingetcreate is not installed. Install it: winget install --id Microsoft.WingetCreate (docs/prerequisites.md).')
    }
    if ($problems.Count -gt 0) {
        Write-Problems -Problems $problems -Action 'winget'
        if (@($problems | Where-Object { $_ -match 'not logged in' })) { Write-WingetLoginInstructions -Version $Version }
        return $false
    }

    $tag = ConvertTo-ReleaseTag $Version
    $release = Get-GitHubRelease -Repository $settings.Repository -Tag $tag
    foreach ($p in @(Get-WingetReleaseProblems -Release $release -Version $Version)) { $problems.Add($p) }
    if ($problems.Count -gt 0) { Write-Problems -Problems $problems -Action 'winget'; return $false }

    $sha256 = Get-WingetInstallerSha256 -Release $release -Version $Version
    # T-226: the arm64 node only for a release that has the win-arm64 installer (question 3).
    $arm64 = Test-WingetArm64Installer -Release $release -Version $Version
    $arm64Sha256 = if ($arm64) { Get-WingetInstallerSha256 -Release $release -Version $Version -Runtime $settings.Arm64Runtime } else { $null }
    $shaText = if ($arm64) { "$sha256 (x64), $arm64Sha256 (arm64)" } else { $sha256 }
    $today = (Get-Date).ToUniversalTime().ToString('yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture)
    $releaseDate = Get-WingetReleaseDate -Release $release -Fallback $today
    $urls = Get-WingetUrls -Version $Version
    $armArgument = if ($arm64) { @{ Arm64InstallerSha256 = $arm64Sha256 } } else { @{} }
    # The templates of this checkout (the tag, when run from release-publish.ps1); an update does not need them.
    $newManifests = { ConvertTo-WingetManifests -Templates (Read-WingetTemplates -Directory (Join-Path $RepoRoot $settings.TemplateDirectory)) -Version $Version -ReleaseDate $releaseDate -InstallerSha256 $sha256 @armArgument }

    if ($OutputDirectory) {
        $manifests = & $newManifests
        $folder = Write-WingetManifests -Manifests $manifests -Directory $OutputDirectory
        Write-Host "winget manifests of $($settings.PackageIdentifier) $Version (installer SHA256 $shaText, release date $releaseDate) in $($folder):"
        foreach ($name in $manifests.Keys) { Write-Host "  $name" }
        Write-Host 'Check them on Windows before the first submission (docs/release.md, "Publikace do winget"):'
        Write-Host "  winget validate --manifest `"$folder`""
        Write-Host "  winget install --manifest `"$folder`"   # needs: winget settings --enable LocalManifestFiles (as administrator)"
        return $true
    }

    $mode = Get-WingetPackageState
    foreach ($p in @(Get-WingetPullRequestProblems -PullRequests @(Get-WingetOpenPullRequests) -Version $Version -Mode $mode)) { $problems.Add($p) }
    if ($mode -eq 'new' -and -not (Get-Command winget -ErrorAction SilentlyContinue)) { $problems.Add('winget is not installed (App Installer); it validates the first manifest before the submission.') }
    if ($problems.Count -gt 0) { Write-Problems -Problems $problems -Action 'winget'; return $false }
    # Before the plan and the question: a token wingetcreate cannot use is refused at once (the token is not read here).
    $scopeProblems = @(Get-WingetTokenScopeProblems -Scopes (Get-GhTokenScopes))
    if ($scopeProblems.Count -gt 0) {
        Write-Problems -Problems $scopeProblems -Action 'winget'
        Write-WingetLoginInstructions -Version $Version
        return $false
    }
    $manifests = if ($mode -eq 'new') { & $newManifests } else { $null }

    $placeholder = if ($mode -eq 'new') { "<temporary folder>/$($settings.PackageIdentifier)/$Version" } else { $null }
    $shown = Get-WingetCreateArguments -Mode $mode -Version $Version -ManifestDirectory $placeholder -ReleaseDate $releaseDate -Arm64:$arm64
    $what = if ($mode -eq 'new') { "first version: the package is not in $($settings.PackagesRepository) yet, manifests from $($settings.TemplateDirectory)" } else { "update of the package in $($settings.PackagesRepository)" }
    Write-Host "winget $($settings.PackageIdentifier) $Version ($what)"
    Write-Host "  installer x64   $($urls.Installer)"
    if ($arm64) { Write-Host "  installer arm64 $($urls.InstallerArm64)" }
    Write-Host "  SHA256    $shaText, release date $releaseDate"
    Write-Host "  wingetcreate $($shown -join ' ')"
    Write-Host '  The GitHub token of gh reaches wingetcreate through WINGET_CREATE_GITHUB_TOKEN only while it runs; it is never shown.'
    Write-Host '  wingetcreate telemetry is switched off in its settings.json before it runs.'
    if ($DryRun) {
        Write-Host 'Dry run: nothing was submitted.' -ForegroundColor Green
        return $true
    }
    $answer = try { & $Confirm "Open the pull request in $($settings.PackagesRepository) for $($settings.PackageIdentifier) $($Version)? [y/N]" } catch { '' }
    if ("$answer".Trim() -notmatch '^(?i:y|yes)$') {
        Write-Host 'winget: not confirmed, nothing was submitted.' -ForegroundColor Yellow
        return $false
    }

    $token = $null
    $tokenUsed = $false
    $tempDir = $null
    try {
        $token = (@(& gh auth token 2>$null) -join '').Trim()
        $tokenExit = $LASTEXITCODE
        $tokenProblems = @(Get-WingetTokenProblems -Token $(if ($tokenExit -eq 0) { $token } else { '' }))
        if ($tokenProblems.Count -gt 0) {
            Write-Problems -Problems $tokenProblems -Action 'winget'
            Write-WingetLoginInstructions -Version $Version
            return $false
        }
        $tokenUsed = $true
        try { Disable-WingetCreateTelemetry -Paths $WingetCreateSettingsPaths }
        catch {
            Write-Problems -Problems @("wingetcreate telemetry could not be switched off: $($_.Exception.Message) Nothing was submitted.") -Action 'winget'
            return $false
        }

        $folder = $null
        if ($mode -eq 'new') {
            $tempDir = Join-Path ([System.IO.Path]::GetTempPath()) "layerpeek-winget-$([guid]::NewGuid().ToString('N'))"
            $folder = Write-WingetManifests -Manifests $manifests -Directory (Join-Path $tempDir $settings.PackageIdentifier $Version)
            Write-Host "==> winget validate --manifest $folder" -ForegroundColor Cyan
            $validate = Invoke-WingetTool -Tool 'winget' -Arguments @('validate', '--manifest', $folder)
            if ($validate -ne 0) {
                Write-Problems -Problems @("winget validate failed (exit code $validate); nothing was submitted. Fix build/winget, or write the manifests with -OutputDirectory and check them by hand.") -Action 'winget'
                return $false
            }
        }
        $arguments = Get-WingetCreateArguments -Mode $mode -Version $Version -ManifestDirectory $folder -ReleaseDate $releaseDate -Arm64:$arm64
        Write-Host "==> wingetcreate $($arguments -join ' ')" -ForegroundColor Cyan
        $exitCode = Invoke-WingetTool -Tool 'wingetcreate' -Arguments $arguments -Token $token
        if ($exitCode -ne 0) {
            # T-226: wingetcreate update needs one URL per installer of the previous manifest, so the first release with the
            # arm64 installer (the previous version has x64 only) cannot be an update; that manifest goes in by hand.
            # The reverse: a release without the arm64 installer after one with it gives one URL for two installers.
            $hint = if ($mode -ne 'update') { '' }
            elseif ($arm64) { " The release has the arm64 installer: if the previous version in $($settings.PackagesRepository) has no arm64 installer yet (the first release with win-arm64), wingetcreate update refuses two URLs for one installer. Write the manifests with -OutputDirectory, check them with winget validate and submit that folder by hand with wingetcreate submit (docs/release.md, ""Publikace do winget"")." }
            else { " The release has no $(Get-WingetInstallerFileName -Version $Version -Runtime $settings.Arm64Runtime): if the previous version in $($settings.PackagesRepository) has an arm64 installer, wingetcreate update refuses one URL for two installers. The release cannot get the win-arm64 files any more (immutable, T-180): write the x64-only manifests with -OutputDirectory, check them with winget validate and submit that folder by hand with wingetcreate submit (docs/release.md, ""Publikace do winget"")." }
            Write-Problems -Problems @("wingetcreate failed with exit code $exitCode. Check the pull requests of $($settings.PackagesRepository) before a re-run (one pull request per version).$hint") -Action 'winget'
            return $false
        }
        Write-Host "winget: the pull request for $($settings.PackageIdentifier) $Version is open in $($settings.PackagesRepository). Watch its validation (docs/release.md, ""Publikace do winget"")." -ForegroundColor Green
        $true
    }
    finally {
        if ($tokenUsed) {
            Write-Host 'If you logged in with gh auth login only for this submission, log out now: gh auth logout --hostname github.com' -ForegroundColor Yellow
            Write-Host '(then your usual login again, T-180: set GH_TOKEN as before).' -ForegroundColor Yellow
        }
        $token = $null
        if ($tempDir -and (Test-Path -LiteralPath $tempDir)) { Remove-Item -LiteralPath $tempDir -Recurse -Force -ErrorAction SilentlyContinue }
    }
}

Export-ModuleMember -Function *
