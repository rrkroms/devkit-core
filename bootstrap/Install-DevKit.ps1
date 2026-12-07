[CmdletBinding()]
param(
    [string]$Destination,
    [switch]$Force,
    [switch]$AddToPath
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

if ([string]::IsNullOrWhiteSpace($Destination)) {
    $DevKitHome = [System.Environment]::GetEnvironmentVariable('DEVKIT_HOME')
    if ([string]::IsNullOrWhiteSpace($DevKitHome)) {
        $DevKitHome = Join-Path ([System.Environment]::GetFolderPath('UserProfile')) '.devkit'
    }
    $Destination = Join-Path $DevKitHome 'engine'
}
$Destination = [System.IO.Path]::GetFullPath($Destination)

$SourceRoot = Split-Path -Parent $PSScriptRoot
$VersionPath = Join-Path $SourceRoot 'VERSION'
if (-not (Test-Path -LiteralPath $VersionPath -PathType Leaf)) {
    throw "VERSION file not found: '$VersionPath'"
}
$Version = ((Get-Content -LiteralPath $VersionPath -Raw).Trim())

if (Test-Path -LiteralPath $Destination) {
    if (-not $Force) {
        throw "Engine destination already exists: '$Destination'. Rerun with -Force to replace it."
    }
    $LooksLikeEngine = (Test-Path -LiteralPath (Join-Path $Destination 'devkit.ps1') -PathType Leaf) -and
        (Test-Path -LiteralPath (Join-Path $Destination 'VERSION') -PathType Leaf)
    if (-not $LooksLikeEngine) {
        throw "Refusing to replace '$Destination' because it does not look like a DevKit engine. Remove it manually."
    }
    Remove-Item -LiteralPath $Destination -Recurse -Force
}
New-Item -ItemType Directory -Path $Destination -Force | Out-Null

foreach ($ItemName in @('devkit.ps1', 'devkit-git.ps1', 'VERSION', 'src', 'templates', 'docs')) {
    $SourcePath = Join-Path $SourceRoot $ItemName
    if (-not (Test-Path -LiteralPath $SourcePath)) {
        throw "Engine payload item is missing: '$SourcePath'"
    }
    Copy-Item -LiteralPath $SourcePath -Destination $Destination -Recurse -Force
}

if (Test-Path -LiteralPath (Join-Path $SourceRoot '.git')) {
    $MarkerPath = Join-Path $Destination '.devkit-core-source'
    $MarkerEncoding = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($MarkerPath, $SourceRoot + [Environment]::NewLine, $MarkerEncoding)
}

$BinRoot = Join-Path (Split-Path -Parent $Destination) 'bin'
New-Item -ItemType Directory -Path $BinRoot -Force | Out-Null
$ShimPath = Join-Path $BinRoot 'devkit.cmd'
$Shim = @"
@echo off
powershell -NoProfile -ExecutionPolicy Bypass -File "$Destination\devkit.ps1" %*
"@
$Encoding = New-Object System.Text.UTF8Encoding($false)
[System.IO.File]::WriteAllText($ShimPath, $Shim, $Encoding)

$GitShimPath = Join-Path $BinRoot 'devkit-git.cmd'
$GitShim = @"
@echo off
powershell -NoProfile -ExecutionPolicy Bypass -File "$Destination\devkit-git.ps1" %*
"@
[System.IO.File]::WriteAllText($GitShimPath, $GitShim, $Encoding)

Write-Host "Installed DevKit $Version to $Destination" -ForegroundColor Green
Write-Host "Command shim: $ShimPath"
Write-Host "Git gateway shim: $GitShimPath"

if ($AddToPath) {
    $UserPath = [System.Environment]::GetEnvironmentVariable('Path', 'User')
    if ([string]::IsNullOrWhiteSpace($UserPath)) {
        $UserPath = ''
    }
    $Entries = @($UserPath -split ';' | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    if ($Entries -notcontains $BinRoot) {
        $NewPath = (($Entries + $BinRoot) -join ';')
        [System.Environment]::SetEnvironmentVariable('Path', $NewPath, 'User')
        Write-Host "Added '$BinRoot' to the user PATH. Restart the terminal." -ForegroundColor Yellow
    }
    else {
        Write-Host "'$BinRoot' is already on the user PATH."
    }
}
else {
    Write-Host ''
    Write-Host 'To use the devkit command globally, add this directory to PATH:' -ForegroundColor Cyan
    Write-Host "  $BinRoot"
    Write-Host 'Or rerun this script with -AddToPath.'
}

Write-Host ''
Write-Host 'Global engine mode is opt-in. Set this in a project config:' -ForegroundColor Cyan
Write-Host '  "engine": { "mode": "global", "version": "' -NoNewline
Write-Host $Version -NoNewline
Write-Host '" }'
