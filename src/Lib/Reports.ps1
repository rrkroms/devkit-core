Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Get-DevKitMaintainerSettings {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Config
    )

    $Maintainer = Get-DevKitProperty -Object $Config -Name 'maintainer'
    return [pscustomobject]@{
        CoreRepository = [string](Get-DevKitProperty -Object $Maintainer -Name 'coreRepository' -Default '')
        ReportTarget   = [string](Get-DevKitProperty -Object $Maintainer -Name 'reportTarget' -Default '')
    }
}

function Resolve-DevKitReportTarget {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [Parameter(Mandatory = $true)]$Config
    )

    $Settings = Get-DevKitMaintainerSettings -Config $Config
    $Value = $Settings.ReportTarget.Trim()
    if ([string]::IsNullOrWhiteSpace($Value)) {
        return [pscustomobject]@{
            Kind     = 'unset'
            Value    = ''
            Resolved = ''
            Exists   = $false
        }
    }

    if ($Value -match '^https?://') {
        return [pscustomobject]@{
            Kind     = 'url'
            Value    = $Value
            Resolved = $Value
            Exists   = $false
        }
    }

    $Resolved = Resolve-DevKitProjectPath -Value $Value -ProjectRoot $ProjectRoot -EngineRoot $script:DevKitSourceRoot
    return [pscustomobject]@{
        Kind     = 'path'
        Value    = $Value
        Resolved = $Resolved
        Exists   = (Test-Path -LiteralPath $Resolved)
    }
}

function Assert-DevKitReportToken {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Value,
        [Parameter(Mandatory = $true)][string]$Label
    )

    if ($Value -notmatch '^[a-z][a-z0-9-]*$') {
        throw "$Label must be a lowercase token such as 'validate' or 'validation-failure'. Free-form text is not allowed in sanitized reports."
    }
}

function Write-DevKitProjectReport {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [Parameter(Mandatory = $true)][string]$Kind,
        [string]$Command = '',
        [int]$ExitCode = 0,
        [string]$ReasonCode = '',
        [string[]]$Counts = @()
    )

    $KindToken = $Kind.Trim().ToLowerInvariant()
    Assert-DevKitReportToken -Value $KindToken -Label 'Report kind'

    $CommandToken = 'none'
    if (-not [string]::IsNullOrWhiteSpace($Command)) {
        $Candidate = $Command.Trim().ToLowerInvariant()
        if ($Candidate -match '^[a-z][a-z0-9-]*$') {
            $CommandToken = $Candidate
        }
        else {
            $CommandToken = 'unsupported'
        }
    }

    $ReasonToken = 'none'
    if (-not [string]::IsNullOrWhiteSpace($ReasonCode)) {
        $Candidate = $ReasonCode.Trim().ToLowerInvariant()
        if ($Candidate -match '^[a-z][a-z0-9-]*$') {
            $ReasonToken = $Candidate
        }
        else {
            $ReasonToken = 'unsupported'
        }
    }

    $CountLines = @()
    foreach ($Entry in @($Counts)) {
        if ($null -eq $Entry) {
            continue
        }
        foreach ($Part in ([string]$Entry -split ',')) {
            $Text = $Part.Trim()
            if ([string]::IsNullOrWhiteSpace($Text)) {
                continue
            }
            if ($Text -match '^([a-z][a-z0-9-]*)=([0-9]+)$') {
                $CountLines += ("- Count {0}: {1}" -f $Matches[1], $Matches[2])
            }
            else {
                throw "Report count '$Text' is invalid. Use key=number with a lowercase key, for example checks=143."
            }
        }
    }

    $ReportsRoot = Get-DevKitProjectGitReportsRoot -ProjectRoot $ProjectRoot
    if (-not (Test-Path -LiteralPath $ReportsRoot -PathType Container)) {
        New-Item -ItemType Directory -Path $ReportsRoot -Force | Out-Null
    }

    $Created = (Get-Date).ToUniversalTime().ToString('o')
    $EngineVersion = Get-DevKitProjectGitEngineVersion
    $Stamp = (Get-Date).ToUniversalTime().ToString('yyyyMMdd-HHmmss')
    $Suffix = [guid]::NewGuid().ToString('N').Substring(0, 6)
    $Path = Join-Path $ReportsRoot ("$KindToken-$Stamp-$Suffix.md")

    $Lines = @(
        '# Project DevKit report',
        '',
        '- Schema: 1',
        "- Kind: $KindToken",
        "- Created: $Created",
        "- Engine: $EngineVersion",
        "- Command: $CommandToken",
        "- Exit code: $ExitCode",
        "- Reason code: $ReasonToken"
    )
    $Lines += $CountLines
    $Lines += @(
        '',
        'This report contains only engine metadata, a command token, an exit code,',
        'reason codes and numeric counts. It contains no project path, repository',
        'name, file path, URL, credential, file content or private data.'
    )

    Write-DevKitTextFile -Path $Path -Content (($Lines -join [Environment]::NewLine) + [Environment]::NewLine)
    return $Path
}
