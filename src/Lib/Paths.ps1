Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Get-DevKitNormalizedPath {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Path
    )

    $FullPath = [System.IO.Path]::GetFullPath($Path)
    $PathRoot = [System.IO.Path]::GetPathRoot($FullPath)
    if ($FullPath.Length -gt $PathRoot.Length) {
        $FullPath = $FullPath.TrimEnd([char[]]@([System.IO.Path]::DirectorySeparatorChar, [System.IO.Path]::AltDirectorySeparatorChar))
    }
    return $FullPath
}

function Test-DevKitSamePath {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$FirstPath,
        [Parameter(Mandatory = $true)][string]$SecondPath
    )

    $FirstFull = Get-DevKitNormalizedPath -Path $FirstPath
    $SecondFull = Get-DevKitNormalizedPath -Path $SecondPath
    return [string]::Equals($FirstFull, $SecondFull, [System.StringComparison]::OrdinalIgnoreCase)
}

function Test-DevKitPathWithin {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ParentPath,
        [Parameter(Mandatory = $true)][string]$ChildPath
    )

    $ParentFull = (Get-DevKitNormalizedPath -Path $ParentPath).TrimEnd([char[]]@('\', '/')) + [System.IO.Path]::DirectorySeparatorChar
    $ChildFull = Get-DevKitNormalizedPath -Path $ChildPath
    return $ChildFull.StartsWith($ParentFull, [System.StringComparison]::OrdinalIgnoreCase)
}

function Get-DevKitRelativePath {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$RootPath,
        [Parameter(Mandatory = $true)][string]$Path
    )

    $RootFull = Get-DevKitNormalizedPath -Path $RootPath
    $PathFull = Get-DevKitNormalizedPath -Path $Path
    if (Test-DevKitSamePath -FirstPath $RootFull -SecondPath $PathFull) {
        return '.'
    }
    $RootPrefix = $RootFull.TrimEnd([char[]]@('\', '/')) + [System.IO.Path]::DirectorySeparatorChar
    if ($PathFull.StartsWith($RootPrefix, [System.StringComparison]::OrdinalIgnoreCase)) {
        return $PathFull.Substring($RootPrefix.Length)
    }
    return $PathFull
}

function Get-DevKitProperty {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $false)]$Object,
        [Parameter(Mandatory = $true)][string]$Name,
        [Parameter(Mandatory = $false)]$Default = $null
    )

    if ($null -eq $Object) {
        return $Default
    }
    $Property = $Object.PSObject.Properties[$Name]
    if ($null -eq $Property) {
        return $Default
    }
    return $Property.Value
}

function Resolve-DevKitPlaceholders {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Value,
        [Parameter(Mandatory = $true)][hashtable]$Variables
    )

    $Pattern = '\$\{([^}]+)\}'
    $Result = $Value
    $Guard = 0
    while ($true) {
        $Match = [regex]::Match($Result, $Pattern)
        if (-not $Match.Success) {
            break
        }
        $Guard++
        if ($Guard -gt 64) {
            throw "Placeholder expansion exceeded 64 replacements for '$Value'."
        }

        $Name = $Match.Groups[1].Value
        $Replacement = $null
        if ($Name.StartsWith('env:', [System.StringComparison]::OrdinalIgnoreCase)) {
            $EnvName = $Name.Substring(4)
            $EnvValue = [System.Environment]::GetEnvironmentVariable($EnvName)
            if ([string]::IsNullOrEmpty($EnvValue)) {
                throw ("Environment variable '" + $EnvName + "' is not set (required by placeholder '${' + $Name + '}').")
            }
            $Replacement = $EnvValue
        }
        elseif ($Variables.ContainsKey($Name)) {
            $Replacement = [string]$Variables[$Name]
        }
        else {
            throw ("Unknown placeholder '${' + $Name + '}'. Known placeholders: " + ((@($Variables.Keys) | Sort-Object) -join ', ') + '.')
        }

        $Result = $Result.Substring(0, $Match.Index) + $Replacement + $Result.Substring($Match.Index + $Match.Length)
    }
    return $Result
}

function Get-DevKitStringHash {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][AllowEmptyString()][string]$Value
    )

    $Bytes = [System.Text.Encoding]::UTF8.GetBytes($Value)
    $Sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $Hash = $Sha.ComputeHash($Bytes)
    }
    finally {
        $Sha.Dispose()
    }
    return (([System.BitConverter]::ToString($Hash)) -replace '-', '').ToLowerInvariant()
}

function Get-DevKitFileHash {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Path
    )

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "File not found for hashing: '$Path'"
    }
    $Sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $Stream = [System.IO.File]::OpenRead($Path)
        try {
            $Hash = $Sha.ComputeHash($Stream)
        }
        finally {
            $Stream.Dispose()
        }
    }
    finally {
        $Sha.Dispose()
    }
    return (([System.BitConverter]::ToString($Hash)) -replace '-', '').ToLowerInvariant()
}

function Get-DevKitDirectoryContentHash {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Path
    )

    $Root = Get-DevKitNormalizedPath -Path $Path
    if (-not (Test-Path -LiteralPath $Root -PathType Container)) {
        throw "Directory not found for content hashing: '$Root'"
    }

    $Visit = {
        param(
            [string]$Current,
            [int]$Depth
        )
        if ($Depth -gt 64) {
            throw "Directory content hashing exceeded 64 levels under '$Root'. Check for a link cycle."
        }
        $Entries = @()
        foreach ($Item in @(Get-ChildItem -LiteralPath $Current -Force | Sort-Object Name)) {
            $Relative = Get-DevKitRelativePath -RootPath $Root -Path $Item.FullName
            $Relative = $Relative -replace '\\', '/'
            if ($Item.PSIsContainer) {
                $Entries += 'D ' + $Relative
                $Entries += @(& $Visit -Current $Item.FullName -Depth ($Depth + 1))
            }
            else {
                $Entries += 'F ' + $Relative + ' ' + (Get-DevKitFileHash -Path $Item.FullName)
            }
        }
        return @($Entries)
    }

    $Manifest = @(& $Visit -Current $Root -Depth 0 | Sort-Object -CaseSensitive)
    return Get-DevKitStringHash -Value ($Manifest -join "`n")
}

function Write-DevKitTextFile {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][AllowEmptyString()][string]$Content
    )

    $Parent = Split-Path -Parent $Path
    if (-not [string]::IsNullOrWhiteSpace($Parent) -and -not (Test-Path -LiteralPath $Parent -PathType Container)) {
        New-Item -ItemType Directory -Path $Parent -Force | Out-Null
    }
    $Encoding = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($Path, $Content, $Encoding)
}

function Get-DevKitUserHome {
    [CmdletBinding()]
    param()

    $HomePath = [System.Environment]::GetFolderPath('UserProfile')
    if ([string]::IsNullOrWhiteSpace($HomePath)) {
        $HomePath = $env:USERPROFILE
    }
    if ([string]::IsNullOrWhiteSpace($HomePath)) {
        throw 'Could not resolve the user profile directory.'
    }
    return Get-DevKitNormalizedPath -Path $HomePath
}
