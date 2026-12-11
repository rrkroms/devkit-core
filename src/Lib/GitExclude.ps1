Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Invoke-DevKitGit {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$RepositoryPath,
        [Parameter(Mandatory = $true)][string[]]$Arguments
    )

    $Git = Get-Command git -ErrorAction SilentlyContinue
    if ($null -eq $Git) {
        throw 'Git was not found in PATH.'
    }

    $Previous = $ErrorActionPreference
    try {
        $ErrorActionPreference = 'Continue'
        $Raw = @(& git -C $RepositoryPath @Arguments 2>&1)
        $ExitCode = $LASTEXITCODE
    }
    finally {
        $ErrorActionPreference = $Previous
    }

    $Lines = @()
    foreach ($Item in $Raw) {
        if ($Item -is [System.Management.Automation.ErrorRecord]) {
            $Lines += [string]$Item.Exception.Message
        }
        else {
            $Lines += [string]$Item
        }
    }

    return [pscustomobject]@{
        ExitCode = $ExitCode
        Output   = $Lines
    }
}

function Get-DevKitGitTopLevel {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$RepositoryPath
    )

    if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
        return $null
    }
    $Output = Invoke-DevKitGit -RepositoryPath $RepositoryPath -Arguments @('rev-parse', '--show-toplevel')
    if ($Output.ExitCode -ne 0 -or $Output.Output.Count -eq 0) {
        return $null
    }
    return ([string]($Output.Output | Select-Object -Last 1)).Trim()
}

function Test-DevKitGitRepository {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Path
    )

    if (-not (Test-Path -LiteralPath $Path -PathType Container)) {
        return $false
    }
    $TopLevel = Get-DevKitGitTopLevel -RepositoryPath $Path
    if ([string]::IsNullOrWhiteSpace($TopLevel)) {
        return $false
    }
    return (Test-DevKitSamePath -FirstPath $TopLevel -SecondPath $Path)
}

function Get-DevKitGitRoot {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Path
    )

    $Current = Get-DevKitNormalizedPath -Path $Path
    if (-not (Test-Path -LiteralPath $Current -PathType Container)) {
        $Current = Split-Path -Parent $Current
    }

    while (-not [string]::IsNullOrWhiteSpace($Current)) {
        if (Test-DevKitGitRepository -Path $Current) {
            return $Current
        }
        $Parent = Split-Path -Parent $Current
        if ($Parent -eq $Current) {
            break
        }
        $Current = $Parent
    }

    return $null
}

function Get-DevKitGitExcludePath {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$RepositoryPath
    )

    if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
        throw 'Git was not found in PATH.'
    }
    $Raw = Invoke-DevKitGit -RepositoryPath $RepositoryPath -Arguments @('rev-parse', '--git-path', 'info/exclude')
    if ($Raw.ExitCode -ne 0 -or $Raw.Output.Count -eq 0) {
        throw "Could not resolve the local Git exclude path for '$RepositoryPath'."
    }
    $ExcludePath = ([string]($Raw.Output | Select-Object -Last 1)).Trim()
    if (-not [System.IO.Path]::IsPathRooted($ExcludePath)) {
        $ExcludePath = Join-Path $RepositoryPath $ExcludePath
    }
    return [System.IO.Path]::GetFullPath($ExcludePath)
}

function Add-DevKitGitExcludeEntries {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$RepositoryPath,
        [Parameter(Mandatory = $true)][string[]]$Entries
    )

    if (-not (Test-DevKitGitRepository -Path $RepositoryPath)) {
        return $null
    }

    $ExcludePath = Get-DevKitGitExcludePath -RepositoryPath $RepositoryPath
    $Parent = Split-Path -Parent $ExcludePath
    if (-not (Test-Path -LiteralPath $Parent -PathType Container)) {
        New-Item -ItemType Directory -Path $Parent -Force | Out-Null
    }

    $Current = @()
    if (Test-Path -LiteralPath $ExcludePath -PathType Leaf) {
        $Current = @(Get-Content -LiteralPath $ExcludePath)
    }

    $Comment = '# DevKit local builder paths (managed by devkit.ps1)'
    $LinesToAdd = @()
    if ($Current -notcontains $Comment) {
        $LinesToAdd += $Comment
    }
    foreach ($Entry in $Entries) {
        if (($Current -notcontains $Entry) -and ($LinesToAdd -notcontains $Entry)) {
            $LinesToAdd += $Entry
        }
    }

    if ($LinesToAdd.Count -gt 0) {
        if (Test-Path -LiteralPath $ExcludePath -PathType Leaf) {
            $Raw = [System.IO.File]::ReadAllText($ExcludePath)
            if ($Raw.Length -gt 0 -and -not $Raw.EndsWith("`n")) {
                [System.IO.File]::AppendAllText($ExcludePath, [Environment]::NewLine)
            }
        }
        $Encoding = New-Object System.Text.UTF8Encoding($false)
        [System.IO.File]::AppendAllText($ExcludePath, (($LinesToAdd -join [Environment]::NewLine) + [Environment]::NewLine), $Encoding)
    }

    return $ExcludePath
}

function Test-DevKitGitTracked {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$RepositoryPath,
        [Parameter(Mandatory = $true)][string]$RelativePath
    )

    $Tracked = Invoke-DevKitGit -RepositoryPath $RepositoryPath -Arguments @('ls-files', '--', $RelativePath)
    if ($Tracked.ExitCode -ne 0) {
        throw "Could not inspect tracked paths in '$RepositoryPath' for '$RelativePath'."
    }
    return -not [string]::IsNullOrWhiteSpace(($Tracked.Output -join ''))
}

function Assert-DevKitPathNotTracked {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Path
    )

    $Parent = Split-Path -Parent $Path
    while (-not [string]::IsNullOrWhiteSpace($Parent) -and -not (Test-Path -LiteralPath $Parent -PathType Container)) {
        $Next = Split-Path -Parent $Parent
        if ($Next -eq $Parent) {
            break
        }
        $Parent = $Next
    }
    if ([string]::IsNullOrWhiteSpace($Parent)) {
        return
    }

    $TopLevel = Get-DevKitGitTopLevel -RepositoryPath $Parent
    if ([string]::IsNullOrWhiteSpace($TopLevel)) {
        return
    }
    $TopLevel = Get-DevKitNormalizedPath -Path $TopLevel
    if (-not (Test-DevKitPathWithin -ParentPath $TopLevel -ChildPath $Path)) {
        return
    }
    $RelativePath = (Get-DevKitRelativePath -RootPath $TopLevel -Path $Path) -replace '\\', '/'
    if (Test-DevKitGitTracked -RepositoryPath $TopLevel -RelativePath $RelativePath) {
        throw (New-DevKitExitException -ExitCode 4 -Message "Refusing to replace tracked path '$Path'. Remove it from Git first, for example with 'git rm --cached -- $RelativePath'.")
    }
}

function Test-DevKitGitIgnored {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$RepositoryPath,
        [Parameter(Mandatory = $true)][string]$RelativePath
    )

    $Result = Invoke-DevKitGit -RepositoryPath $RepositoryPath -Arguments @('check-ignore', '-q', '--', $RelativePath)
    return ($Result.ExitCode -eq 0)
}

function Get-DevKitGitStatus {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$RepositoryPath,
        [Parameter(Mandatory = $true)][string]$RelativePath
    )

    $Status = Invoke-DevKitGit -RepositoryPath $RepositoryPath -Arguments @('status', '--porcelain', '--', $RelativePath)
    if ($Status.ExitCode -ne 0) {
        throw "Could not inspect Git status in '$RepositoryPath' for '$RelativePath'."
    }
    return (($Status.Output | ForEach-Object { [string]$_ }) -join [Environment]::NewLine).Trim()
}
