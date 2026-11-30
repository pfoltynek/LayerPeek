<#
.SYNOPSIS
    Guest layer of the Windows 11 test VM (T-272 prototype, docs/test-vms.md); T-280 finishes it.
.DESCRIPTION
    Runs as the test user in the logged-on session (PowerShell 7; tools/test-vms/prototype/windows-build-and-test.sh starts it as a scheduled task, not in the SSH session, which has no credential store). Clones the repository from a git bundle the host copied in (no
    network credentials, unpushed commits work too), then builds and tests it like docs/prerequisites.md (Windows).
.EXAMPLE
    pwsh -File build-and-test.ps1 -Bundle C:\Users\tester\layerpeek.bundle -Ref feature/linux-support
#>
param(
    [Parameter(Mandatory)] [string] $Bundle,
    [Parameter(Mandatory)] [string] $Ref
)
$ErrorActionPreference = 'Stop'
$env:Path = "C:\Program Files\dotnet;C:\Program Files\Git\cmd;$env:Path"
$env:DOTNET_CLI_TELEMETRY_OPTOUT = '1'
$env:DOTNET_NOLOGO = '1'
$work = Join-Path $HOME 'LayerPeek'
if (Test-Path (Join-Path $work '.git')) {
    git -C $work fetch --quiet $Bundle "+${Ref}:refs/remotes/bundle/$Ref"
    git -C $work checkout --quiet --force --detach "refs/remotes/bundle/$Ref"
}
else {
    git clone --quiet --branch $Ref $Bundle $work
}
if ($LASTEXITCODE -ne 0) { throw "git exited with $LASTEXITCODE" }
Set-Location $work
git log -1 --oneline
$build = Measure-Command { dotnet build | Out-Host }
if ($LASTEXITCODE -ne 0) { throw "dotnet build exited with $LASTEXITCODE" }
Write-Output "build: $([int] $build.TotalSeconds) s"
# Like CI (.github/workflows/ci.yml): the allocation-sensitive tests (T-220) in their own processes after the others; in
# one run they failed in the VM (allocations of other threads), alone they passed (T-272 trial 2026-11-30).
$test = Measure-Command { dotnet test --no-build --no-progress --filter-not-trait 'Category=AllocationSensitive' | Out-Host }
$tests = $LASTEXITCODE
Write-Output "test: $([int] $test.TotalSeconds) s, exit $tests"
$allocation = Measure-Command { dotnet test --no-build --no-progress --filter-trait 'Category=AllocationSensitive' | Out-Host }
$allocationCode = $LASTEXITCODE
Write-Output "allocation tests: $([int] $allocation.TotalSeconds) s, exit $allocationCode"
exit ($tests -ne 0 ? $tests : $allocationCode)
