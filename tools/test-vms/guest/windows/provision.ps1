<#
.SYNOPSIS
    Prototype of the shared guest layer for Windows 11 test VMs (T-272, docs/test-vms.md); T-280 finishes it.
.DESCRIPTION
    Runs once in the first logon of the unattended setup (autounattend.xml), as the local administrator, in Windows
    PowerShell 5.1 (PowerShell 7 is not there yet). Installs what docs/prerequisites.md lists for Windows, from the
    official installers (winget is not ready in the first logon of a fresh install):
    - virtio-win guest tools (network, display, balloon) from the virtio-win ISO, so the VM gets network;
    - OpenSSH Server with the host's public key (seed ISO), the transport of the host for build-and-test.ps1;
    - Git for Windows, PowerShell 7, Pester, MSYS2 with make, diffutils, gcc and nasm (FFmpeg build, T-202),
      Build Tools for Visual Studio 2026 with "Desktop development with C++" (Native AOT), the .NET SDK of global.json.
    Nothing secret is written to the log; the seed ISO with the password is removed by the host after the setup.
#>
param(
    [Parameter(Mandatory)] [string] $SeedRoot
)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
function Step([string] $Text) { Write-Output "[provision $(Get-Date -Format HH:mm:ss)] $Text" }
$settings = Get-Content -Raw (Join-Path $SeedRoot 'seed.json') | ConvertFrom-Json
$downloads = Join-Path $env:TEMP 'layerpeek-provision'
New-Item -ItemType Directory -Force $downloads | Out-Null

function Install-FromUrl([string] $Url, [string] $FileName, [string[]] $Arguments) {
    $file = Join-Path $downloads $FileName
    Invoke-WebRequest -Uri $Url -OutFile $file -UseBasicParsing
    $process = if ($file.EndsWith('.msi')) {
        Start-Process msiexec.exe -ArgumentList (@('/i', "`"$file`"") + $Arguments) -Wait -PassThru
    } else {
        Start-Process $file -ArgumentList $Arguments -Wait -PassThru
    }
    if ($process.ExitCode -notin 0, 3010) { throw "$FileName exited with $($process.ExitCode)" }
}

Step 'virtio-win guest tools'
$virtio = Get-PSDrive -PSProvider FileSystem | Where-Object { Test-Path (Join-Path $_.Root 'virtio-win-guest-tools.exe') } | Select-Object -First 1
if (-not $virtio) { throw 'The virtio-win ISO is not attached.' }
$process = Start-Process (Join-Path $virtio.Root 'virtio-win-guest-tools.exe') -ArgumentList '/install', '/quiet', '/norestart' -Wait -PassThru
if ($process.ExitCode -notin 0, 3010) { throw "virtio-win-guest-tools exited with $($process.ExitCode)" }
for ($i = 0; $i -lt 60 -and -not (Test-Connection -ComputerName 'dotnet.microsoft.com' -Count 1 -Quiet); $i++) { Start-Sleep -Seconds 5 }

Step 'power: no sleep, no screen lock (the VM window stays usable for manual checks)'
powercfg /change standby-timeout-ac 0
powercfg /change monitor-timeout-ac 0

Step 'OpenSSH Server'
Add-WindowsCapability -Online -Name 'OpenSSH.Server~~~~0.0.1.0' | Out-Null
Set-Service sshd -StartupType Automatic
Start-Service sshd
$keys = 'C:\ProgramData\ssh\administrators_authorized_keys'
Copy-Item (Join-Path $SeedRoot 'authorized_keys') $keys -Force
icacls.exe $keys /inheritance:r /grant 'Administrators:F' /grant 'SYSTEM:F' | Out-Null
New-ItemProperty -Path 'HKLM:\SOFTWARE\OpenSSH' -Name DefaultShell -Value 'C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe' -PropertyType String -Force | Out-Null
# The capability creates this rule for the Private profile only; the network of the VM is Public, so allow every profile.
if (Get-NetFirewallRule -Name 'OpenSSH-Server-In-TCP' -ErrorAction SilentlyContinue) {
    Set-NetFirewallRule -Name 'OpenSSH-Server-In-TCP' -Profile Any -Enabled True
} else {
    New-NetFirewallRule -Name 'OpenSSH-Server-In-TCP' -DisplayName 'OpenSSH Server' -Protocol TCP -LocalPort 22 -Action Allow -Direction Inbound -Profile Any | Out-Null
}

Step 'Git for Windows'
$git = (Invoke-RestMethod 'https://api.github.com/repos/git-for-windows/git/releases/latest').assets |
    Where-Object { $_.name -match '^Git-[\d.]+-64-bit\.exe$' } | Select-Object -First 1
Install-FromUrl $git.browser_download_url 'git.exe' @('/VERYSILENT', '/NORESTART', '/NOCANCEL', '/SP-')

Step "PowerShell $($settings.powershellVersion)"
Install-FromUrl "https://github.com/PowerShell/PowerShell/releases/download/v$($settings.powershellVersion)/PowerShell-$($settings.powershellVersion)-win-x64.msi" 'pwsh.msi' @('/quiet', '/norestart', 'ADD_PATH=1')
& 'C:\Program Files\PowerShell\7\pwsh.exe' -NoProfile -Command 'Install-Module Pester -Scope AllUsers -MinimumVersion 5.0.0 -Force -SkipPublisherCheck'

Step 'MSYS2 with MinGW-w64 (FFmpeg build, T-202)'
# The stable installer of msys2.org (the 'latest' release on GitHub is the nightly build).
$file = Join-Path $downloads 'msys2.exe'
Invoke-WebRequest -Uri 'https://repo.msys2.org/distrib/msys2-x86_64-latest.exe' -OutFile $file -UseBasicParsing
$process = Start-Process $file -ArgumentList 'install', '--root', 'C:\msys64', '--confirm-command' -Wait -PassThru
if ($process.ExitCode -ne 0) { throw "MSYS2 installer exited with $($process.ExitCode)" }
& 'C:\msys64\usr\bin\bash.exe' -lc 'pacman -Syu --noconfirm' | Out-Null
& 'C:\msys64\usr\bin\bash.exe' -lc 'pacman -S --needed --noconfirm make diffutils mingw-w64-x86_64-gcc mingw-w64-x86_64-nasm'
if ($LASTEXITCODE -ne 0) { throw "pacman exited with $LASTEXITCODE" }

Step 'Build Tools for Visual Studio 2026, Desktop development with C++ (Native AOT)'
Install-FromUrl 'https://aka.ms/vs/18/stable/vs_buildtools.exe' 'vs_BuildTools.exe' @(
    '--quiet', '--wait', '--norestart', '--nocache', '--add', 'Microsoft.VisualStudio.Workload.VCTools', '--includeRecommended')

Step ".NET SDK $($settings.sdk) (global.json)"
$installer = Join-Path $downloads 'dotnet-install.ps1'
Invoke-WebRequest -Uri 'https://dot.net/v1/dotnet-install.ps1' -OutFile $installer -UseBasicParsing
& $installer -Version $settings.sdk -InstallDir 'C:\Program Files\dotnet' | Out-Null
[Environment]::SetEnvironmentVariable('DOTNET_CLI_TELEMETRY_OPTOUT', '1', 'Machine')
$path = [Environment]::GetEnvironmentVariable('Path', 'Machine')
if ($path -notlike '*C:\Program Files\dotnet*') { [Environment]::SetEnvironmentVariable('Path', "C:\Program Files\dotnet;$path", 'Machine') }

Set-Content -Path 'C:\layerpeek-provision.done' -Value (Get-Date -Format o)
Step 'done'
