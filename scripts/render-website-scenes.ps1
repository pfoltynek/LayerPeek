#!/usr/bin/env pwsh
# Renders the sample desktops of the product website (website/scenes: desktop.html Windows, mac.html macOS) into
# website/images/<lang>/desk-*.jpg. Windows only (installed Edge, System.Drawing). Run it after a change of the scene or of
# docs/images/<lang>/camera-mini.jpg and commit the pictures; scripts/build-website.ps1 only copies them.
[CmdletBinding()]
param()
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing.Common

$website = Join-Path (Split-Path $PSScriptRoot -Parent) 'website'
$scenes = [ordered]@{ mini = 'desktop.html'; toast = 'desktop.html'; mac = 'mac.html' }
$edge = "${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe", "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe" |
    Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $edge) { throw 'Microsoft Edge was not found.' }

$temp = Join-Path ([IO.Path]::GetTempPath()) "layerpeek-scenes-$PID"
New-Item -ItemType Directory $temp | Out-Null
try {
    $codec = [System.Drawing.Imaging.ImageCodecInfo]::GetImageEncoders() | Where-Object MimeType -eq 'image/jpeg'
    $quality = [System.Drawing.Imaging.EncoderParameters]::new(1)
    $quality.Param[0] = [System.Drawing.Imaging.EncoderParameter]::new([System.Drawing.Imaging.Encoder]::Quality, 86L)
    foreach ($language in Get-ChildItem (Join-Path $website 'strings') -Filter *.json | ForEach-Object BaseName) {
        $folder = New-Item -ItemType Directory -Force (Join-Path $website "images/$language")
        foreach ($scene in $scenes.Keys) {
            $page = ([uri](Join-Path $website "scenes/$($scenes[$scene])")).AbsoluteUri
            $png = Join-Path $temp "$language-$scene.png"
            $arguments = '--headless=new', '--disable-gpu', '--hide-scrollbars', "--user-data-dir=`"$temp\profile`"", '--window-size=1024,576',
                '--force-device-scale-factor=2.5', '--virtual-time-budget=5000', "--screenshot=`"$png`"", "`"${page}?lang=$language&scene=$scene`""
            Start-Process $edge $arguments -Wait -WindowStyle Hidden
            if (-not (Test-Path $png)) { throw "Edge did not render $language/$scene." }
            $image = [System.Drawing.Image]::FromFile($png)
            try { $image.Save((Join-Path $folder "desk-$scene.jpg"), $codec, $quality) } finally { $image.Dispose() }
            Write-Host "website/images/$language/desk-$scene.jpg"
        }
    }
}
finally {
    Remove-Item $temp -Recurse -Force -ErrorAction SilentlyContinue
}
