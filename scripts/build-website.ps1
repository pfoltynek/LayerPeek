#!/usr/bin/env pwsh
# Builds the static product website (GitHub Pages) from website/ into artifacts/website.
# One page per website/strings/<lang>.json; English is the root page. Screenshots and icons come from docs/images and
# the app assets, so they are never duplicated in the repository.
[CmdletBinding()]
param(
    [string] $SiteUrl = 'https://pfoltynek.github.io/LayerPeek/',
    [switch] $Open
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$repoRoot = Split-Path $PSScriptRoot -Parent
$source = Join-Path $repoRoot 'website'
$output = Join-Path $repoRoot 'artifacts/website'
$appAssets = Join-Path $repoRoot 'src/LayerPeek.App/Assets'

if (Test-Path $output) { Remove-Item $output -Recurse -Force }
foreach ($folder in 'icons/printers', 'images') { New-Item -ItemType Directory -Force (Join-Path $output $folder) | Out-Null }
Copy-Item (Join-Path $source 'assets') $output -Recurse
Copy-Item (Join-Path $appAssets 'AppIcon/app-icon.svg') (Join-Path $output 'icons')
Copy-Item (Join-Path $appAssets 'AppIcon/tray/tray-*.svg') (Join-Path $output 'icons') -Exclude '*-16px.svg'
Copy-Item (Join-Path $appAssets 'Printers/*.svg') (Join-Path $output 'icons/printers') -Exclude '*px.svg'

$template = Get-Content (Join-Path $source 'template.html') -Raw

# Direct download links to the latest release; assets/site.js moves them to a newer one released after this build.
$headers = @{}
if ($env:GITHUB_TOKEN) { $headers['Authorization'] = "Bearer $env:GITHUB_TOKEN" }
$release = Invoke-RestMethod 'https://api.github.com/repos/pfoltynek/LayerPeek/releases/latest' -Headers $headers
$downloadBase = "https://github.com/pfoltynek/LayerPeek/releases/download/$($release.tag_name)/LayerPeek-$($release.tag_name.TrimStart('v'))-"
foreach ($match in [regex]::Matches($template, 'data-asset="([^"]+)"')) {
    $url = $downloadBase + $match.Groups[1].Value
    if ($url -notin $release.assets.browser_download_url) { throw "Release $($release.tag_name) has no file $url" }
}
$strings = @{}
Get-ChildItem (Join-Path $source 'strings') -Filter *.json | ForEach-Object {
    $strings[$_.BaseName] = Get-Content $_ -Raw | ConvertFrom-Json -AsHashtable
}
$languages = @($strings.Keys | Sort-Object { $_ -ne 'en' }, { $_ })
$pagePaths = @{}
foreach ($language in $languages) { $pagePaths[$language] = if ($language -eq 'en') { '' } else { "$language/" } }

$alternates = @(foreach ($language in $languages) {
    "<link rel=`"alternate`" hreflang=`"$language`" href=`"$SiteUrl$($pagePaths[$language])`">"
}) + "<link rel=`"alternate`" hreflang=`"x-default`" href=`"$SiteUrl`">"

foreach ($language in $languages) {
    $root = if ($language -eq 'en') { '' } else { '../' }
    $values = @{}
    foreach ($key in $strings[$language].Keys) {
        $text = [System.Net.WebUtility]::HtmlEncode($strings[$language][$key])
        # Czech typography: a one-letter preposition or conjunction never ends a line.
        if ($language -eq 'cs') { $text = [regex]::Replace($text, '(?<![\p{L}\p{N}])([ksvzuoiaKSVZUOIA]) ', "`$1`u{00A0}") }
        $values[$key] = $text
    }
    $values['lang'] = $language
    $values['root'] = $root
    $values['siteUrl'] = $SiteUrl
    $values['pageUrl'] = $SiteUrl + $pagePaths[$language]
    $values['repo'] = 'https://github.com/pfoltynek/LayerPeek'
    $values['downloadBase'] = $downloadBase
    $values['alternates'] = $alternates -join "`n"
    $values['languages'] = @(foreach ($other in $languages) {
        $current = if ($other -eq $language) { ' aria-current="page"' } else { '' }
        # index.html is explicit so that the links also work when the page is opened from the disk.
        "<a href=`"$root$($pagePaths[$other])index.html`" lang=`"$other`" title=`"$($strings[$other]['languageName'])`"$current>$($other.ToUpperInvariant())</a>"
    }) -join ''

    $missing = @([regex]::Matches($template, '\{\{(\w+)\}\}') | ForEach-Object { $_.Groups[1].Value } |
        Where-Object { -not $values.ContainsKey($_) } | Sort-Object -Unique)
    if ($missing) { throw "website/strings/$language.json: missing $($missing -join ', ')." }
    $html = [regex]::Replace($template, '\{\{(\w+)\}\}', { param($match) $values[$match.Groups[1].Value] })

    $folder = Join-Path $output $pagePaths[$language]
    New-Item -ItemType Directory -Force $folder | Out-Null
    Set-Content (Join-Path $folder 'index.html') $html -Encoding utf8NoBOM -NoNewline
    Copy-Item (Join-Path $repoRoot "docs/images/$language") (Join-Path $output 'images') -Recurse
    # Desktop scenes, rendered by scripts/render-website-scenes.ps1.
    Copy-Item (Join-Path $source "images/$language/*") (Join-Path $output "images/$language")
}

# Printables re-checks this tag daily and moves the app back to drafts without it.
$printablesTag = '<meta name="printables:app" content="https://www.printables.com/app/wNoa3R8">'

# The Printables tag must be in the head and every local file a page refers to must exist.
foreach ($page in Get-ChildItem $output -Recurse -Filter index.html) {
    $head = ((Get-Content $page -Raw) -split '</head>')[0] -replace '(?s)<!--.*?-->'
    if (-not $head.Contains($printablesTag)) { throw "$($page.FullName): the Printables verification tag is missing in <head>." }
    foreach ($match in [regex]::Matches((Get-Content $page -Raw), '(?:src|href)="(?!https?:|#)([^"#]+)"')) {
        $file = $match.Groups[1].Value
        if (-not (Test-Path (Join-Path $page.DirectoryName $file))) { throw "$($page.FullName): missing file $file" }
    }
}

$index = Join-Path $output 'index.html'
Write-Host "Website: $index ($($languages -join ', '))"
if ($Open) { Invoke-Item $index }
