Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Get-DevKitPayloadRoots {
    [CmdletBinding()]
    param()

    return @(
        'devkit.ps1',
        'devkit.cmd',
        'devkit-git.ps1',
        'VERSION',
        'src/Lib',
        'src/Commands',
        'src/DevKit.psd1',
        'src/DevKit.psm1',
        'templates'
    )
}

function Test-DevKitPayloadRelativePath {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$RelativePath
    )

    $Normalized = $RelativePath -replace '\\', '/'
    if ($Normalized.StartsWith('/') -or $Normalized -match '^[A-Za-z]:' -or
        [System.IO.Path]::IsPathRooted($Normalized)) {
        throw "Refusing to package '$Normalized': the payload path must be relative."
    }
    foreach ($Segment in @($Normalized -split '/')) {
        if ([string]::IsNullOrWhiteSpace($Segment) -or $Segment -eq '.' -or $Segment -eq '..') {
            throw "Refusing to package '$Normalized': the payload path is not normalized."
        }
        if ($Segment.ToLowerInvariant().Contains('test')) {
            throw "Refusing to package '$Normalized': the payload must not contain 'test' paths."
        }
        if ($Segment -in @('builder.ps1', 'builder.bat')) {
            throw "Refusing to package '$Normalized': builder entry points are not runtime payload."
        }
    }
    $Lower = $Normalized.ToLowerInvariant()
    if ($Lower.Contains('.git')) {
        throw "Refusing to package '$Normalized': the payload must not contain '.git' paths."
    }
    return $true
}

function Get-DevKitPayloadFiles {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$SourceRoot
    )

    $Root = Get-DevKitNormalizedPath -Path $SourceRoot
    $Files = @()
    foreach ($ItemName in @(Get-DevKitPayloadRoots)) {
        $ItemPath = Join-Path $Root $ItemName
        if (-not (Test-Path -LiteralPath $ItemPath)) {
            throw "DevKit payload item is missing: '$ItemPath'"
        }

        if (Test-Path -LiteralPath $ItemPath -PathType Leaf) {
            $Relative = $ItemName -replace '\\', '/'
            $null = Test-DevKitPayloadRelativePath -RelativePath $Relative
            $Item = Get-Item -LiteralPath $ItemPath -Force
            if ($Item.Attributes -band ([System.IO.FileAttributes]::Hidden -bor [System.IO.FileAttributes]::System)) {
                throw "Refusing to package hidden or system file '$Relative'."
            }
            $Files += $Relative
            continue
        }

        foreach ($File in @(Get-ChildItem -LiteralPath $ItemPath -Recurse -Force -File | Sort-Object FullName)) {
            $Relative = Get-DevKitRelativePath -RootPath $Root -Path $File.FullName
            $Relative = $Relative -replace '\\', '/'
            $null = Test-DevKitPayloadRelativePath -RelativePath $Relative
            if ($File.Attributes -band ([System.IO.FileAttributes]::Hidden -bor [System.IO.FileAttributes]::System)) {
                throw "Refusing to package hidden or system file '$Relative'."
            }
            $Files += $Relative
        }
    }

    return @($Files | Sort-Object -Unique)
}

function Copy-DevKitPayload {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$SourceRoot,
        [Parameter(Mandatory = $true)][string]$DestinationRoot
    )

    $Source = Get-DevKitNormalizedPath -Path $SourceRoot
    $Destination = Get-DevKitNormalizedPath -Path $DestinationRoot
    if (Test-DevKitSamePath -FirstPath $Source -SecondPath $Destination) {
        return
    }

    foreach ($Relative in @(Get-DevKitPayloadFiles -SourceRoot $Source)) {
        $SourcePath = Join-Path $Source ($Relative -replace '/', [System.IO.Path]::DirectorySeparatorChar)
        $DestinationPath = Join-Path $Destination ($Relative -replace '/', [System.IO.Path]::DirectorySeparatorChar)
        $Parent = Split-Path -Parent $DestinationPath
        if (-not [string]::IsNullOrWhiteSpace($Parent) -and -not (Test-Path -LiteralPath $Parent -PathType Container)) {
            New-Item -ItemType Directory -Path $Parent -Force | Out-Null
        }
        Copy-Item -LiteralPath $SourcePath -Destination $DestinationPath -Force
    }
}

function Read-DevKitRuntimeManifest {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$RuntimeRoot
    )

    $Path = Join-Path $RuntimeRoot 'runtime.json'
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "Runtime manifest not found: '$Path'"
    }
    try {
        $Manifest = [System.IO.File]::ReadAllText($Path) | ConvertFrom-Json -ErrorAction Stop
    }
    catch {
        throw "Runtime manifest '$Path' is not valid JSON. $($_.Exception.Message)"
    }

    $Schema = [int](Get-DevKitProperty -Object $Manifest -Name 'schema' -Default 0)
    if ($Schema -ne 1) {
        throw "Runtime manifest '$Path' has unsupported schema '$Schema'. Expected 1."
    }
    if ([string](Get-DevKitProperty -Object $Manifest -Name 'name' -Default '') -ne 'devkit') {
        throw "Runtime manifest '$Path' does not describe a devkit runtime."
    }
    if ([string]::IsNullOrWhiteSpace([string](Get-DevKitProperty -Object $Manifest -Name 'version' -Default ''))) {
        throw "Runtime manifest '$Path' is missing version."
    }
    $Files = @(Get-DevKitProperty -Object $Manifest -Name 'files' -Default @())
    if ($Files.Count -eq 0) {
        throw "Runtime manifest '$Path' contains no payload files."
    }
    $SeenFiles = @{}
    foreach ($File in $Files) {
        if ($File -isnot [string] -or [string]::IsNullOrWhiteSpace($File)) {
            throw "Runtime manifest '$Path' contains an invalid file entry."
        }
        if ($File.Contains('\')) {
            throw "Runtime manifest '$Path' file entry '$File' must use forward slashes."
        }
        $null = Test-DevKitPayloadRelativePath -RelativePath $File
        if ($SeenFiles.ContainsKey($File)) {
            throw "Runtime manifest '$Path' contains duplicate file entry '$File'."
        }
        $SeenFiles[$File] = $true
    }

    foreach ($Required in @('devkit.cmd', 'devkit.ps1', 'devkit-git.ps1', 'VERSION', 'src/DevKit.psd1', 'src/DevKit.psm1')) {
        if (-not $SeenFiles.ContainsKey($Required)) {
            throw "Runtime manifest '$Path' is missing required payload file '$Required'."
        }
    }

    return $Manifest
}

function Test-DevKitRuntimePayload {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$RuntimeRoot
    )

    $Root = Get-DevKitNormalizedPath -Path $RuntimeRoot
    $Manifest = Read-DevKitRuntimeManifest -RuntimeRoot $Root
    $Missing = @()
    foreach ($File in @(Get-DevKitProperty -Object $Manifest -Name 'files' -Default @())) {
        $Path = Join-Path $Root ($File -replace '/', [System.IO.Path]::DirectorySeparatorChar)
        if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
            $Missing += [string]$File
        }
    }

    return [pscustomobject]@{
        Ok      = ($Missing.Count -eq 0)
        Missing = $Missing
        Version = [string]$Manifest.version
        Files   = @(Get-DevKitProperty -Object $Manifest -Name 'files' -Default @())
    }
}

function Assert-DevKitRuntimePayload {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$RuntimeRoot
    )

    $Result = Test-DevKitRuntimePayload -RuntimeRoot $RuntimeRoot
    if (-not $Result.Ok) {
        throw "Runtime payload is incomplete at '$RuntimeRoot'. Missing: $($Result.Missing -join ', '). Run devkit update or reinstall DevKit."
    }
    return $Result
}

function Copy-DevKitRuntime {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$SourceRoot,
        [Parameter(Mandatory = $true)][string]$DestinationRoot
    )

    $Source = Get-DevKitNormalizedPath -Path $SourceRoot
    $Destination = Get-DevKitNormalizedPath -Path $DestinationRoot
    $Manifest = Read-DevKitRuntimeManifest -RuntimeRoot $Source
    Copy-DevKitPayload -SourceRoot $Source -DestinationRoot $Destination
    Copy-Item -LiteralPath (Join-Path $Source 'runtime.json') -Destination (Join-Path $Destination 'runtime.json') -Force

    $Version = ((Get-Content -LiteralPath (Join-Path $Destination 'VERSION') -Raw).Trim())
    if ($Version -ne [string]$Manifest.version) {
        throw "Copied runtime version '$Version' does not match runtime.json '$($Manifest.version)'."
    }

    $Result = Assert-DevKitRuntimePayload -RuntimeRoot $Destination
    return $Result
}

function Get-DevKitRuntimeReportSettings {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$RuntimeRoot
    )

    $Manifest = Read-DevKitRuntimeManifest -RuntimeRoot $RuntimeRoot
    return [pscustomobject]@{
        ReportRemote = [string](Get-DevKitProperty -Object $Manifest -Name 'reportRemote' -Default '')
        ReportRepo   = [string](Get-DevKitProperty -Object $Manifest -Name 'reportRepo' -Default '')
    }
}
