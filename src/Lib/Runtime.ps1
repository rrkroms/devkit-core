Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Get-DevKitRole {
    [CmdletBinding()]
    param(
        [string]$Root = $script:DevKitSourceRoot
    )

    if ([string]::IsNullOrWhiteSpace($Root)) {
        return 'unknown'
    }
    if (Test-Path -LiteralPath (Join-Path $Root 'runtime.json') -PathType Leaf) {
        return 'runtime'
    }
    if (Test-Path -LiteralPath (Join-Path $Root 'src/Core') -PathType Container) {
        return 'core'
    }
    return 'unknown'
}

function Test-DevKitRuntimeRoot {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Path
    )

    if ([string]::IsNullOrWhiteSpace($Path)) {
        return $false
    }
    return ((Test-Path -LiteralPath (Join-Path $Path 'runtime.json') -PathType Leaf) -and
        (Test-Path -LiteralPath (Join-Path $Path 'devkit.ps1') -PathType Leaf) -and
        (Test-Path -LiteralPath (Join-Path $Path 'VERSION') -PathType Leaf))
}

function Get-DevKitRuntimeRoot {
    [CmdletBinding()]
    param()

    $ScriptRoot = Get-DevKitNormalizedPath -Path $script:DevKitSourceRoot
    if (Test-DevKitRuntimeRoot -Path $ScriptRoot) {
        return $ScriptRoot
    }

    $Override = [System.Environment]::GetEnvironmentVariable('DEVKIT_RUNTIME_ROOT')
    if (-not [string]::IsNullOrWhiteSpace($Override)) {
        $OverrideRoot = Get-DevKitNormalizedPath -Path $Override
        if (-not (Test-DevKitRuntimeRoot -Path $OverrideRoot)) {
            throw "DEVKIT_RUNTIME_ROOT does not point at a DevKit runtime: '$OverrideRoot'. It must contain runtime.json, devkit.ps1 and VERSION."
        }
        return $OverrideRoot
    }

    $DefaultRoot = Join-Path ([System.IO.Path]::GetPathRoot($ScriptRoot)) 'roms/devkit'
    if (Test-DevKitRuntimeRoot -Path $DefaultRoot) {
        return (Get-DevKitNormalizedPath -Path $DefaultRoot)
    }

    throw "DevKit runtime not found. Install it with 'roms install devkit' or set DEVKIT_RUNTIME_ROOT to a runtime directory."
}

function Assert-DevKitRuntimeCommand {
    [CmdletBinding()]
    param()

    $Role = Get-DevKitRole
    if ($Role -eq 'core') {
        throw 'This is the devkit-core authoring checkout. Runtime commands must run through the installed devkit command or a portable engine.'
    }
    if ($Role -ne 'runtime') {
        throw "This directory is not a DevKit runtime: '$script:DevKitSourceRoot'."
    }
}

function Assert-DevKitPortableOwner {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot
    )

    $RuntimeRoot = Get-DevKitNormalizedPath -Path $script:DevKitSourceRoot
    $EngineParent = Split-Path -Parent $RuntimeRoot
    if ((Split-Path -Leaf $RuntimeRoot) -ne 'engine' -or (Split-Path -Leaf $EngineParent) -ne '.devkit') {
        return
    }

    $OwnerRoot = Get-DevKitNormalizedPath -Path (Split-Path -Parent $EngineParent)
    $TargetRoot = Get-DevKitNormalizedPath -Path $ProjectRoot
    if (-not (Test-DevKitSamePath -FirstPath $OwnerRoot -SecondPath $TargetRoot) -and
        -not (Test-DevKitPathWithin -ParentPath $OwnerRoot -ChildPath $TargetRoot)) {
        throw "This portable DevKit engine belongs to '$OwnerRoot'. Run the system 'devkit' command or the engine inside the target project."
    }
}

function Get-DevKitRuntimeVersion {
    [CmdletBinding()]
    param(
        [string]$RuntimeRoot
    )

    if ([string]::IsNullOrWhiteSpace($RuntimeRoot)) {
        $RuntimeRoot = Get-DevKitRuntimeRoot
    }
    if (Test-Path -LiteralPath (Join-Path $RuntimeRoot 'runtime.json') -PathType Leaf) {
        $Manifest = Read-DevKitRuntimeManifest -RuntimeRoot $RuntimeRoot
        return [string]$Manifest.version
    }
    $VersionPath = Join-Path $RuntimeRoot 'VERSION'
    if (-not (Test-Path -LiteralPath $VersionPath -PathType Leaf)) {
        throw "Runtime VERSION file not found: '$VersionPath'"
    }
    return ((Get-Content -LiteralPath $VersionPath -Raw).Trim())
}

function Compare-DevKitVersion {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Left,
        [Parameter(Mandatory = $true)][string]$Right
    )

    function Compare-DevKitSemVerNumber {
        param(
            [Parameter(Mandatory = $true)][string]$LeftNumber,
            [Parameter(Mandatory = $true)][string]$RightNumber
        )

        if ($LeftNumber.Length -lt $RightNumber.Length) {
            return -1
        }
        if ($LeftNumber.Length -gt $RightNumber.Length) {
            return 1
        }
        return [string]::CompareOrdinal($LeftNumber, $RightNumber)
    }

    $LeftText = ($Left.Trim() -replace '^[vV]', '')
    $RightText = ($Right.Trim() -replace '^[vV]', '')
    $SemVerPattern = '^(?<major>0|[1-9][0-9]*)\.(?<minor>0|[1-9][0-9]*)\.(?<patch>0|[1-9][0-9]*)(?:-(?<pre>(?:0|[1-9][0-9]*|[0-9]*[A-Za-z-][0-9A-Za-z-]*)(?:\.(?:0|[1-9][0-9]*|[0-9]*[A-Za-z-][0-9A-Za-z-]*))*))?(?:\+(?<build>[0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*))?$'
    $LeftMatch = [regex]::Match($LeftText, $SemVerPattern)
    $RightMatch = [regex]::Match($RightText, $SemVerPattern)
    if ($LeftMatch.Success -and $RightMatch.Success) {
        foreach ($GroupName in @('major', 'minor', 'patch')) {
            $Comparison = Compare-DevKitSemVerNumber -LeftNumber $LeftMatch.Groups[$GroupName].Value -RightNumber $RightMatch.Groups[$GroupName].Value
            if ($Comparison -ne 0) {
                return [Math]::Sign($Comparison)
            }
        }

        $LeftPreText = $LeftMatch.Groups['pre'].Value
        $RightPreText = $RightMatch.Groups['pre'].Value
        $LeftPre = @()
        $RightPre = @()
        if (-not [string]::IsNullOrEmpty($LeftPreText)) {
            $LeftPre = @($LeftPreText -split '\.')
        }
        if (-not [string]::IsNullOrEmpty($RightPreText)) {
            $RightPre = @($RightPreText -split '\.')
        }
        if ($LeftPre.Count -eq 0 -and $RightPre.Count -eq 0) {
            return 0
        }
        if ($LeftPre.Count -eq 0) {
            return 1
        }
        if ($RightPre.Count -eq 0) {
            return -1
        }

        $SharedCount = [Math]::Min($LeftPre.Count, $RightPre.Count)
        for ($Index = 0; $Index -lt $SharedCount; $Index++) {
            $LeftIdentifier = [string]$LeftPre[$Index]
            $RightIdentifier = [string]$RightPre[$Index]
            $LeftIsNumeric = $LeftIdentifier -match '^[0-9]+$'
            $RightIsNumeric = $RightIdentifier -match '^[0-9]+$'
            if ($LeftIsNumeric -and $RightIsNumeric) {
                $Comparison = Compare-DevKitSemVerNumber -LeftNumber $LeftIdentifier -RightNumber $RightIdentifier
            }
            elseif ($LeftIsNumeric) {
                $Comparison = -1
            }
            elseif ($RightIsNumeric) {
                $Comparison = 1
            }
            else {
                $Comparison = [string]::CompareOrdinal($LeftIdentifier, $RightIdentifier)
            }
            if ($Comparison -ne 0) {
                return [Math]::Sign($Comparison)
            }
        }
        if ($LeftPre.Count -lt $RightPre.Count) {
            return -1
        }
        if ($LeftPre.Count -gt $RightPre.Count) {
            return 1
        }
        return 0
    }

    return [string]::Compare($LeftText, $RightText, [System.StringComparison]::OrdinalIgnoreCase)
}

function Get-DevKitConfigEngineMode {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Config
    )

    $Engine = Get-DevKitProperty -Object $Config -Name 'engine'
    return [string](Get-DevKitProperty -Object $Engine -Name 'mode' -Default 'system')
}

function Assert-DevKitSchemaCompatibility {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Config,
        [Parameter(Mandatory = $true)][string]$EngineRoot
    )

    $Hints = @()
    $ConfigSchema = [int](Get-DevKitProperty -Object $Config -Name 'schemaVersion' -Default 0)
    if ($ConfigSchema -gt 2) {
        throw "Config schema $ConfigSchema is newer than this runtime (schema 2). Install a newer DevKit with: roms install devkit:=<version>"
    }

    $RuntimeManifest = Read-DevKitRuntimeManifest -RuntimeRoot $EngineRoot
    $RuntimeSchema = [int](Get-DevKitProperty -Object $RuntimeManifest -Name 'schema' -Default 0)
    if ($RuntimeSchema -gt 1) {
        throw "Runtime schema $RuntimeSchema is newer than this DevKit engine (schema 1). Install a newer DevKit with: roms install devkit:=<version>"
    }

    $Mode = Get-DevKitConfigEngineMode -Config $Config
    $EngineVersion = [string]$RuntimeManifest.version
    if ($Mode -eq 'portable') {
        $SystemRoot = $null
        $Override = [System.Environment]::GetEnvironmentVariable('DEVKIT_RUNTIME_ROOT')
        if (-not [string]::IsNullOrWhiteSpace($Override) -and
            -not (Test-DevKitSamePath -FirstPath $Override -SecondPath $EngineRoot) -and
            (Test-DevKitRuntimeRoot -Path $Override)) {
            $SystemRoot = Get-DevKitNormalizedPath -Path $Override
        }
        else {
            $DefaultRoot = Join-Path ([System.IO.Path]::GetPathRoot($EngineRoot)) 'roms/devkit'
            if ((Test-DevKitRuntimeRoot -Path $DefaultRoot) -and
                -not (Test-DevKitSamePath -FirstPath $DefaultRoot -SecondPath $EngineRoot)) {
                $SystemRoot = Get-DevKitNormalizedPath -Path $DefaultRoot
            }
        }

        if ($SystemRoot) {
            $SystemVersion = Get-DevKitRuntimeVersion -RuntimeRoot $SystemRoot
            $Comparison = Compare-DevKitVersion -Left $SystemVersion -Right $EngineVersion
            if ($Comparison -gt 0) {
                $Hints += "The system runtime is newer ($SystemVersion) than this portable engine ($EngineVersion). Run devkit update to refresh the portable copy."
            }
            elseif ($Comparison -lt 0) {
                $Hints += "This portable engine ($EngineVersion) is newer than the system runtime ($SystemVersion). Installing would downgrade it; devkit update requires -Force."
            }
        }
    }

    $ConfiguredVersion = [string](Get-DevKitProperty -Object (Get-DevKitProperty -Object $Config -Name 'engine') -Name 'version' -Default '')
    if (-not [string]::IsNullOrWhiteSpace($ConfiguredVersion) -and
        (Compare-DevKitVersion -Left $ConfiguredVersion -Right $EngineVersion) -ne 0) {
        $Hints += "Config records engine $ConfiguredVersion, but this runtime is $EngineVersion. Version mismatch alone does not block a command."
    }

    return [pscustomobject]@{
        Hints = $Hints
    }
}

function Resolve-DevKitProjectRootPath {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Path
    )

    if (-not (Test-Path -LiteralPath $Path)) {
        throw "Path not found: '$Path'"
    }
    try {
        return Find-DevKitProjectRoot -Path $Path
    }
    catch {
        throw 'Not a DevKit project. Run devkit init in the project root.'
    }
}
