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
        ReportRemote   = [string](Get-DevKitProperty -Object $Maintainer -Name 'reportRemote' -Default '')
    }
}

function Resolve-DevKitReportTarget {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [Parameter(Mandatory = $true)]$Config,
        [ValidateSet('local', 'remote')][string]$Target = 'local'
    )

    $Settings = Get-DevKitMaintainerSettings -Config $Config

    if ($Target -eq 'remote') {
        $RemoteValue = $Settings.ReportRemote.Trim()
        if ([string]::IsNullOrWhiteSpace($RemoteValue) -and $Settings.ReportTarget -match '^https?://') {
            $RemoteValue = $Settings.ReportTarget.Trim()
        }
        if ([string]::IsNullOrWhiteSpace($RemoteValue)) {
            return [pscustomobject]@{
                Kind     = 'unset'
                Value    = ''
                Resolved = ''
                Exists   = $false
            }
        }
        return [pscustomobject]@{
            Kind     = 'url'
            Value    = $RemoteValue
            Resolved = $RemoteValue
            Exists   = $false
        }
    }

    $Value = $Settings.ReportTarget.Trim()
    if (-not [string]::IsNullOrWhiteSpace($Value) -and $Value -notmatch '^https?://') {
        $LocalValue = $Value
    }
    elseif (-not [string]::IsNullOrWhiteSpace($Settings.CoreRepository)) {
        $CorePath = Resolve-DevKitProjectPath `
            -Value $Settings.CoreRepository `
            -ProjectRoot $ProjectRoot `
            -EngineRoot $script:DevKitSourceRoot
        $LocalValue = Join-Path $CorePath 'reports/inbox'
    }
    else {
        return [pscustomobject]@{
            Kind     = 'unset'
            Value    = ''
            Resolved = ''
            Exists   = $false
        }
    }

    $Resolved = Resolve-DevKitProjectPath `
        -Value $LocalValue `
        -ProjectRoot $ProjectRoot `
        -EngineRoot $script:DevKitSourceRoot
    return [pscustomobject]@{
        Kind     = 'path'
        Value    = $LocalValue
        Resolved = $Resolved
        Exists   = (Test-Path -LiteralPath $Resolved -PathType Container)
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

function Get-DevKitReportFiles {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot
    )

    $ReportsRoot = Get-DevKitProjectGitReportsRoot -ProjectRoot $ProjectRoot
    if (-not (Test-Path -LiteralPath $ReportsRoot -PathType Container)) {
        return @()
    }
    return @(
        Get-ChildItem -LiteralPath $ReportsRoot -Filter '*.md' -File |
            Where-Object { $_.Name -notmatch '\.issue\.md$' } |
            Sort-Object LastWriteTimeUtc -Descending
    )
}

function Assert-DevKitReportFile {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [Parameter(Mandatory = $true)][string]$ReportPath
    )

    if ([string]::IsNullOrWhiteSpace($ReportPath)) {
        throw 'A report path is required.'
    }
    $ReportsRoot = Get-DevKitProjectGitReportsRoot -ProjectRoot $ProjectRoot
    $FullPath = Get-DevKitNormalizedPath -Path $ReportPath
    if (-not (Test-Path -LiteralPath $FullPath -PathType Leaf)) {
        throw "Report file not found: '$FullPath'"
    }
    if (-not (Test-DevKitPathWithin -ParentPath $ReportsRoot -ChildPath $FullPath)) {
        throw 'Only reports under .devkit/reports can be sent.'
    }

    $Leaf = Split-Path -Leaf $FullPath
    if ($Leaf -notmatch '^[a-z][a-z0-9-]*-\d{8}-\d{6}-[0-9a-f]{6}\.md$') {
        throw "Report file name '$Leaf' is not a DevKit report name."
    }

    $Content = [System.IO.File]::ReadAllText($FullPath)
    $Lines = @(($Content -replace "`r", '') -split "`n")
    if ($Lines.Count -lt 14) {
        throw 'The file is not a complete DevKit report.'
    }
    if ($Lines[0] -ne '# Project DevKit report' -or
        $Lines[1] -ne '' -or
        $Lines[2] -ne '- Schema: 1' -or
        $Lines[3] -notmatch '^- Kind: [a-z][a-z0-9-]*$' -or
        $Lines[4] -notmatch '^- Created: \d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{1,7}Z$' -or
        $Lines[5] -notmatch '^- Engine: (?:[0-9]+\.[0-9]+\.[0-9]+(?:-[0-9A-Za-z.-]+)?|unknown)$' -or
        $Lines[6] -notmatch '^- Command: [a-z][a-z0-9-]*$' -or
        $Lines[7] -notmatch '^- Exit code: -?[0-9]+$' -or
        $Lines[8] -notmatch '^- Reason code: [a-z][a-z0-9-]*$') {
        throw 'The report contains unexpected data and cannot be sent. Regenerate it with devkit report.'
    }

    $Index = 9
    while ($Index -lt $Lines.Count -and $Lines[$Index] -match '^- Count [a-z][a-z0-9-]*: [0-9]+$') {
        $Index++
    }
    if ($Index -ge $Lines.Count -or $Lines[$Index] -ne '') {
        throw 'The report contains unexpected data and cannot be sent. Regenerate it with devkit report.'
    }
    $Index++
    $Footer = @(
        'This report contains only engine metadata, a command token, an exit code,',
        'reason codes and numeric counts. It contains no project path, repository',
        'name, file path, URL, credential, file content or private data.'
    )
    foreach ($FooterLine in $Footer) {
        if ($Index -ge $Lines.Count -or $Lines[$Index] -ne $FooterLine) {
            throw 'The report contains unexpected data and cannot be sent. Regenerate it with devkit report.'
        }
        $Index++
    }
    if ($Index -eq $Lines.Count - 1 -and $Lines[$Index] -eq '') {
        $Index++
    }
    if ($Index -ne $Lines.Count) {
        throw 'The report contains unexpected data and cannot be sent. Regenerate it with devkit report.'
    }

    return [pscustomobject]@{
        Path    = $FullPath
        Leaf    = $Leaf
        Kind    = ($Lines[3] -replace '^- Kind: ', '')
        Content = $Content
        Sha256  = Get-DevKitFileHash -Path $FullPath
    }
}

function Invoke-DevKitGhCommand {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string[]]$Arguments
    )

    $Command = Get-Command gh -ErrorAction SilentlyContinue
    if ($null -eq $Command) {
        return [pscustomobject]@{
            Available = $false
            ExitCode  = -1
            Output    = @()
        }
    }

    $Saved = @{}
    foreach ($Name in @('GH_PROMPT_DISABLED', 'GH_NO_UPDATE_NOTIFIER')) {
        $Saved[$Name] = [System.Environment]::GetEnvironmentVariable($Name)
    }
    try {
        [System.Environment]::SetEnvironmentVariable('GH_PROMPT_DISABLED', '1')
        [System.Environment]::SetEnvironmentVariable('GH_NO_UPDATE_NOTIFIER', '1')
        $Previous = $ErrorActionPreference
        try {
            $ErrorActionPreference = 'Continue'
            $Raw = @(& gh @Arguments 2>&1)
            $ExitCode = $LASTEXITCODE
        }
        finally {
            $ErrorActionPreference = $Previous
        }
    }
    finally {
        foreach ($Name in $Saved.Keys) {
            if ([string]::IsNullOrEmpty($Saved[$Name])) {
                Remove-Item -LiteralPath ('Env:' + $Name) -ErrorAction SilentlyContinue
            }
            else {
                [System.Environment]::SetEnvironmentVariable($Name, $Saved[$Name])
            }
        }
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
        Available = $true
        ExitCode  = $ExitCode
        Output    = $Lines
    }
}

function Get-DevKitDefaultReportTarget {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [Parameter(Mandatory = $true)]$Config
    )

    try {
        $Settings = Get-DevKitMaintainerSettings -Config $Config
        if (-not [string]::IsNullOrWhiteSpace($Settings.ReportTarget)) {
            return $null
        }
        if ([string]::IsNullOrWhiteSpace($Settings.ReportRemote)) {
            return $null
        }
        $EngineRoot = Get-DevKitEngineRoot -ProjectRoot $ProjectRoot -Config $Config
        $RuntimeReports = Get-DevKitRuntimeReportSettings -RuntimeRoot $EngineRoot
        if ([string]::IsNullOrWhiteSpace($RuntimeReports.ReportRemote)) {
            return $null
        }
        if ($RuntimeReports.ReportRepo -notmatch '^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$') {
            return $null
        }
        $Configured = $Settings.ReportRemote.Trim().TrimEnd('/')
        $Default = $RuntimeReports.ReportRemote.Trim().TrimEnd('/')
        if ($Configured -ne $Default) {
            return $null
        }
        return [pscustomobject]@{
            Repo   = $RuntimeReports.ReportRepo
            Remote = $RuntimeReports.ReportRemote
        }
    }
    catch {
        return $null
    }
}

function Send-DevKitProjectReport {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [Parameter(Mandatory = $true)][string]$ReportPath,
        [ValidateSet('local', 'remote')][string]$Target = 'local',
        [switch]$Approve
    )

    $Report = Assert-DevKitReportFile -ProjectRoot $ProjectRoot -ReportPath $ReportPath
    $ConfigPath = Join-Path $ProjectRoot '.devkit/config.json'
    $Config = Read-DevKitConfig -Path $ConfigPath
    $Resolved = Resolve-DevKitReportTarget -ProjectRoot $ProjectRoot -Config $Config -Target $Target

    if ($Resolved.Kind -eq 'unset') {
        if ($Target -eq 'remote') {
            throw 'No remote report target is configured. Set maintainer.reportRemote to the devkit-core issue URL, or maintainer.reportTarget to an http(s) URL, then run devkit setup.'
        }
        throw 'No local report target is configured. Set maintainer.coreRepository or maintainer.reportTarget, then run devkit setup.'
    }

    if (-not $Approve) {
        throw (New-DevKitExitException -ExitCode 3 -Message "Sending a report is a separate decision. Rerun with -Approve to send this report to $($Resolved.Resolved).")
    }

    if ($Resolved.Kind -eq 'url') {
        $IssuePath = $Report.Path.Substring(0, $Report.Path.Length - 3) + '.issue.md'
        $IssueBody = @(
            '# DevKit report',
            '',
            $Report.Content.TrimEnd(),
            '',
            'Submitted from a project DevKit installation. This report contains only',
            'engine metadata, command tokens, exit codes, reason codes and numeric counts.'
        ) -join [Environment]::NewLine
        Write-DevKitTextFile -Path $IssuePath -Content ($IssueBody + [Environment]::NewLine)

        $DefaultTarget = Get-DevKitDefaultReportTarget -ProjectRoot $ProjectRoot -Config $Config
        $Submitted = $false
        $IssueUrl = ''
        $Message = ''
        if ($null -eq $DefaultTarget) {
            $Message = 'The remote target is not the packaged DevKit default, so the report was prepared for manual submission.'
        }
        else {
            $Gh = Invoke-DevKitGhCommand -Arguments @(
                'issue', 'create',
                '--repo', $DefaultTarget.Repo,
                '--title', $Report.Kind,
                '--body-file', $IssuePath
            )
            if (-not $Gh.Available) {
                $Message = "GitHub CLI 'gh' is not installed, so the report was prepared for manual submission."
            }
            elseif ($Gh.ExitCode -ne 0) {
                $Detail = @($Gh.Output | Select-Object -Last 3) -join ' '
                $Message = "GitHub CLI could not create the issue (exit code $($Gh.ExitCode)). $Detail The report was prepared for manual submission."
            }
            else {
                $Submitted = $true
                $IssueUrl = [string](@($Gh.Output) |
                        ForEach-Object { ([string]$_).Trim() } |
                        Where-Object { $_ -match '^https?://\S+$' } |
                        Select-Object -Last 1)
            }
        }

        return [pscustomobject]@{
            Target     = 'remote'
            Url        = $Resolved.Resolved
            Repo       = $(if ($null -eq $DefaultTarget) { '' } else { $DefaultTarget.Repo })
            ReportPath = $Report.Path
            IssueBody  = $IssuePath
            Sha256     = $Report.Sha256
            Submitted  = $Submitted
            IssueUrl   = $IssueUrl
            Message    = $Message
        }
    }

    $TargetDirectory = $Resolved.Resolved
    if (Test-Path -LiteralPath $TargetDirectory -PathType Leaf) {
        throw "The local report target is a file, not a directory: '$TargetDirectory'."
    }
    if (-not (Test-Path -LiteralPath $TargetDirectory -PathType Container)) {
        New-Item -ItemType Directory -Path $TargetDirectory -Force | Out-Null
    }

    $Destination = Join-Path $TargetDirectory $Report.Leaf
    if (Test-Path -LiteralPath $Destination -PathType Leaf) {
        $ExistingHash = Get-DevKitFileHash -Path $Destination
        if ($ExistingHash -eq $Report.Sha256) {
            return [pscustomobject]@{
                Target     = 'local'
                Destination = $Destination
                ReportPath = $Report.Path
                Sha256     = $Report.Sha256
                Submitted  = $true
            }
        }
        throw (New-DevKitExitException -ExitCode 4 -Message "A different report already exists at '$Destination'. Refusing to overwrite it.")
    }

    Copy-Item -LiteralPath $Report.Path -Destination $Destination
    $DestinationHash = Get-DevKitFileHash -Path $Destination
    if ($DestinationHash -ne $Report.Sha256) {
        Remove-Item -LiteralPath $Destination -Force -ErrorAction SilentlyContinue
        throw 'The copied report hash does not match the local report. The copy was removed.'
    }

    return [pscustomobject]@{
        Target      = 'local'
        Destination = $Destination
        ReportPath  = $Report.Path
        Sha256      = $Report.Sha256
        Submitted   = $true
    }
}
