[CmdletBinding()]
param(
    [string]$SourceRoot,
    [string]$OutputRoot,
    [string]$BuilderPath,
    [string]$ReportRemote,
    [string]$ReportRepo,
    [switch]$SkipBuild,
    [switch]$SkipParity
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

if ([string]::IsNullOrWhiteSpace($SourceRoot)) {
    $SourceRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
}
$SourceRoot = [System.IO.Path]::GetFullPath($SourceRoot)
if (-not (Test-Path -LiteralPath $SourceRoot -PathType Container)) {
    throw "Source root not found: '$SourceRoot'"
}

$VersionPath = Join-Path $SourceRoot 'VERSION'
if (-not (Test-Path -LiteralPath $VersionPath -PathType Leaf)) {
    throw "VERSION file not found: '$VersionPath'"
}
if (-not (Test-Path -LiteralPath (Join-Path $SourceRoot 'devkit.cmd') -PathType Leaf)) {
    throw "devkit.cmd not found under '$SourceRoot'."
}

. (Join-Path $PSScriptRoot '..\Lib\Paths.ps1')
. (Join-Path $PSScriptRoot '..\Lib\Payload.ps1')

$Version = ((Get-Content -LiteralPath $VersionPath -Raw).Trim())
if ([string]::IsNullOrWhiteSpace($Version)) {
    throw "VERSION file is empty: '$VersionPath'"
}

if ([string]::IsNullOrWhiteSpace($OutputRoot)) {
    $OutputRoot = Join-Path $SourceRoot 'build'
}
$OutputRoot = [System.IO.Path]::GetFullPath($OutputRoot)
$StageRoot = Join-Path $OutputRoot 'stage'
$PackagePath = Join-Path $OutputRoot "devkit-$Version.rms"

function Write-DevKitJsonFile {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)]$Value
    )

    $Json = $Value | ConvertTo-Json -Depth 10
    [System.IO.File]::WriteAllText(
        $Path,
        $Json + [Environment]::NewLine,
        (New-Object System.Text.UTF8Encoding($false)))
}

function Get-DevKitPackageReportDefaults {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Root
    )

    $Result = [pscustomobject]@{
        ReportRemote = ''
        ReportRepo   = ''
    }

    $Remote = ''
    try {
        $Remote = (& git -C $Root remote get-url origin 2>$null | Select-Object -Last 1)
    }
    catch {
        return $Result
    }
    if ([string]::IsNullOrWhiteSpace($Remote)) {
        return $Result
    }

    $Remote = ([string]$Remote).Trim()
    $Repository = ''
    if ($Remote -match '^https?://(?:[^@/]+@)?github\.com/(?<repo>[^/]+/[^/]+?)(?:\.git)?/?$') {
        $Repository = $Matches['repo']
    }
    elseif ($Remote -match '^git@github\.com:(?<repo>[^/]+/[^/]+?)(?:\.git)?/?$') {
        $Repository = $Matches['repo']
    }
    elseif ($Remote -match '^ssh://git@github\.com/(?<repo>[^/]+/[^/]+?)(?:\.git)?/?$') {
        $Repository = $Matches['repo']
    }

    if ($Repository -match '^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$') {
        $Result.ReportRepo = $Repository
        $Result.ReportRemote = "https://github.com/$Repository/issues"
    }
    return $Result
}

function Resolve-DevKitRomsBuilder {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Root,
        [string]$Path
    )

    if (-not [string]::IsNullOrWhiteSpace($Path)) {
        if (Test-Path -LiteralPath $Path -PathType Leaf) {
            return (Get-DevKitNormalizedPath -Path $Path)
        }
        $Command = Get-Command $Path -ErrorAction SilentlyContinue
        if ($null -ne $Command) {
            return (Get-DevKitNormalizedPath -Path $Command.Source)
        }
        throw "ROMS package builder not found: '$Path'"
    }

    $Command = Get-Command builder.ps1 -ErrorAction SilentlyContinue
    if ($null -ne $Command) {
        return (Get-DevKitNormalizedPath -Path $Command.Source)
    }

    $Candidates = @(
        (Join-Path (Split-Path -Parent $Root) 'ROMs-util/package_builder/builder.ps1'),
        (Join-Path $Root 'builder.ps1')
    )
    foreach ($Candidate in $Candidates) {
        if (Test-Path -LiteralPath $Candidate -PathType Leaf) {
            return (Get-DevKitNormalizedPath -Path $Candidate)
        }
    }

    throw "ROMS package builder not found. Add builder.ps1 to PATH or pass -BuilderPath."
}

function Assert-DevKitPackageParity {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)]$RuntimeManifest,
        [Parameter(Mandatory = $true)]$PackageManifest
    )

    $Expected = @(@($RuntimeManifest.files) + 'runtime.json' + 'roms_package.json') | Sort-Object -Unique
    $ManifestFiles = @($PackageManifest.files) | Sort-Object -Unique
    if (($ManifestFiles -join "`n") -ne ($Expected -join "`n")) {
        throw 'roms_package.json files do not match the payload plus runtime.json and roms_package.json.'
    }

    Add-Type -AssemblyName System.IO.Compression
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $Archive = [System.IO.Compression.ZipFile]::OpenRead($Path)
    try {
        $Entries = @($Archive.Entries | ForEach-Object { $_.FullName -replace '\\', '/' })
    }
    finally {
        $Archive.Dispose()
    }

    $Unique = @($Entries | Sort-Object -Unique)
    if ($Unique.Count -ne $Entries.Count) {
        throw "Package '$Path' contains duplicate entries."
    }

    $Missing = @($Expected | Where-Object { $Unique -notcontains $_ })
    $Extra = @($Unique | Where-Object { $Expected -notcontains $_ })
    if ($Missing.Count -gt 0) {
        throw "Package '$Path' is missing entries: $($Missing -join ', ')."
    }
    if ($Extra.Count -gt 0) {
        throw "Package '$Path' contains unexpected entries: $($Extra -join ', ')."
    }
}

$Files = @(Get-DevKitPayloadFiles -SourceRoot $SourceRoot)

if (Test-Path -LiteralPath $StageRoot) {
    Remove-Item -LiteralPath $StageRoot -Recurse -Force
}
New-Item -ItemType Directory -Path $StageRoot -Force | Out-Null
New-Item -ItemType Directory -Path $OutputRoot -Force | Out-Null

foreach ($Relative in $Files) {
    $SourcePath = Join-Path $SourceRoot ($Relative -replace '/', [System.IO.Path]::DirectorySeparatorChar)
    $DestinationPath = Join-Path $StageRoot ($Relative -replace '/', [System.IO.Path]::DirectorySeparatorChar)
    $Parent = Split-Path -Parent $DestinationPath
    if (-not [string]::IsNullOrWhiteSpace($Parent) -and -not (Test-Path -LiteralPath $Parent -PathType Container)) {
        New-Item -ItemType Directory -Path $Parent -Force | Out-Null
    }
    Copy-Item -LiteralPath $SourcePath -Destination $DestinationPath -Force
}

$StageFiles = @(Get-DevKitPayloadFiles -SourceRoot $StageRoot)
if (($StageFiles -join "`n") -ne ($Files -join "`n")) {
    throw 'Staged payload does not match the enumerated payload.'
}

$Defaults = Get-DevKitPackageReportDefaults -Root $SourceRoot
if ($PSBoundParameters.ContainsKey('ReportRemote')) {
    $Defaults.ReportRemote = $ReportRemote.Trim()
}
if ($PSBoundParameters.ContainsKey('ReportRepo')) {
    $Defaults.ReportRepo = $ReportRepo.Trim()
}

$RuntimeManifest = [pscustomobject]@{
    schema       = 1
    name         = 'devkit'
    version      = $Version
    reportRemote = [string]$Defaults.ReportRemote
    reportRepo   = [string]$Defaults.ReportRepo
    files        = @($Files)
}
Write-DevKitJsonFile -Path (Join-Path $StageRoot 'runtime.json') -Value $RuntimeManifest

$PackageFiles = @(@($Files) + 'runtime.json' + 'roms_package.json') | Sort-Object -Unique
$PackageManifest = [pscustomobject]@{
    name         = 'devkit'
    version      = $Version
    author       = 'Win2Droid'
    architecture = 'all'
    commandName  = 'devkit'
    executable   = 'devkit.cmd'
    description  = 'Project-local development toolkit runtime.'
    priority     = 100
    dependencies = [pscustomobject]@{
        system = @('git', 'powershell>=5.1')
    }
    files        = @($PackageFiles)
}
Write-DevKitJsonFile -Path (Join-Path $StageRoot 'roms_package.json') -Value $PackageManifest

if (-not $SkipBuild) {
    $Builder = Resolve-DevKitRomsBuilder -Root $SourceRoot -Path $BuilderPath
    if (Test-Path -LiteralPath $PackagePath) {
        Remove-Item -LiteralPath $PackagePath -Force
    }

    $PowerShellExe = (Get-Process -Id $PID).Path
    & $PowerShellExe -NoProfile -ExecutionPolicy Bypass -File $Builder $StageRoot -out $OutputRoot -v
    $BuilderExit = $LASTEXITCODE
    if ($BuilderExit -ne 0) {
        throw "ROMS package builder failed with exit code $BuilderExit."
    }
    if (-not (Test-Path -LiteralPath $PackagePath -PathType Leaf)) {
        throw "Package was not produced at '$PackagePath'."
    }
}

if (-not $SkipParity) {
    if (-not (Test-Path -LiteralPath $PackagePath -PathType Leaf)) {
        throw "Package not found for parity check: '$PackagePath'"
    }
    Assert-DevKitPackageParity -Path $PackagePath -RuntimeManifest $RuntimeManifest -PackageManifest $PackageManifest
}

Write-Host "DevKit package built: $PackagePath" -ForegroundColor Green
Write-Host ("  Version: {0}" -f $Version)
Write-Host ("  Payload: {0} files" -f $Files.Count)
Write-Host ("  Reports: {0}" -f $(if ([string]::IsNullOrWhiteSpace([string]$Defaults.ReportRemote)) { 'none' } else { $Defaults.ReportRemote }))
