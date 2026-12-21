Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Get-DevKitProjectGitRoot {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot
    )

    return (Join-Path (Get-DevKitNormalizedPath -Path $ProjectRoot) '.devkit')
}

function Find-DevKitProjectRoot {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Path
    )

    if (-not (Test-Path -LiteralPath $Path)) {
        throw "Path not found: '$Path'"
    }

    if (Test-Path -LiteralPath $Path -PathType Container) {
        $Current = Get-DevKitNormalizedPath -Path $Path
    }
    else {
        $Current = Get-DevKitNormalizedPath -Path (Split-Path -Parent $Path)
    }

    while (-not [string]::IsNullOrWhiteSpace($Current)) {
        if (Test-Path -LiteralPath (Join-Path $Current '.devkit/config.json') -PathType Leaf) {
            return $Current
        }
        $Parent = Split-Path -Parent $Current
        if ($Parent -eq $Current) {
            break
        }
        $Current = $Parent
    }

    throw 'Not a DevKit project. Run devkit init in the project root.'
}

function Get-DevKitProjectGitSettings {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Config,
        [string]$ConfigPath = '<config>'
    )

    $Git = Get-DevKitProperty -Object $Config -Name 'git'
    $Mode = [string](Get-DevKitProperty -Object $Git -Name 'mode' -Default 'ask')
    $OnLimit = [string](Get-DevKitProperty -Object $Git -Name 'onLimit' -Default 'ask-user')
    $InitialCommitValue = Get-DevKitProperty -Object $Git -Name 'initialCommit' -Default $true

    if ($Mode -notin @('manual', 'ask', 'auto')) {
        throw "Config '$ConfigPath' has invalid git.mode '$Mode'. Use 'manual', 'ask' or 'auto'."
    }
    if ($OnLimit -notin @('ask-user', 'report')) {
        throw "Config '$ConfigPath' has invalid git.onLimit '$OnLimit'. Use 'ask-user' or 'report'."
    }
    if ($InitialCommitValue -isnot [bool]) {
        throw "Config '$ConfigPath' has a non-boolean git.initialCommit value."
    }

    return [pscustomobject]@{
        Mode          = $Mode.ToLowerInvariant()
        OnLimit       = $OnLimit.ToLowerInvariant()
        InitialCommit = [bool]$InitialCommitValue
    }
}

function Get-DevKitProjectGitRequiredIgnores {
    [CmdletBinding()]
    param()

    return @(
        '/engine/',
        '/generated/',
        '/mounts/',
        '/state.json',
        '/sync/',
        '/config.local.json',
        '/backups/',
        '/reports/git.log',
        '/reports/*.tmp',
        '/private/.staging/',
        '/private/*.tmp',
        '/skills/*/',
        '/profile/tools/'
    )
}

function Set-DevKitProjectGitIgnore {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$RepositoryPath
    )

    $Path = Join-Path $RepositoryPath '.gitignore'
    $Required = @(Get-DevKitProjectGitRequiredIgnores)
    $Lines = @()
    if (Test-Path -LiteralPath $Path -PathType Leaf) {
        $Lines = @([System.IO.File]::ReadAllLines($Path))
    }

    $Existing = @{}
    foreach ($Line in $Lines) {
        $Existing[$Line.Trim()] = $true
    }

    $Changed = -not (Test-Path -LiteralPath $Path -PathType Leaf)
    foreach ($Entry in $Required) {
        if (-not $Existing.ContainsKey($Entry)) {
            $Lines += $Entry
            $Changed = $true
        }
    }

    if ($Changed) {
        $Content = (($Lines -join [Environment]::NewLine).TrimEnd() + [Environment]::NewLine)
        Write-DevKitTextFile -Path $Path -Content $Content
    }

    return $Path
}

function Add-DevKitProjectGitIgnoreEntries {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$RepositoryPath,
        [Parameter(Mandatory = $true)][string[]]$Entries
    )

    $Path = Join-Path $RepositoryPath '.gitignore'
    $Lines = @()
    if (Test-Path -LiteralPath $Path -PathType Leaf) {
        $Lines = @([System.IO.File]::ReadAllLines($Path))
    }
    $Existing = @{}
    foreach ($Line in $Lines) {
        $Existing[$Line.Trim()] = $true
    }
    $Changed = $false
    foreach ($Entry in $Entries) {
        $Normalized = ([string]$Entry).Trim() -replace '\\', '/'
        if (-not $Normalized.StartsWith('/') -or $Normalized -match '[\x00-\x1f]' -or $Normalized -match '(^|/)\.\.(/|$)') {
            throw "Unsafe DevKit ignore entry: '$Entry'"
        }
        if (-not $Existing.ContainsKey($Normalized)) {
            $Lines += $Normalized
            $Existing[$Normalized] = $true
            $Changed = $true
        }
    }
    if ($Changed) {
        Write-DevKitTextFile -Path $Path -Content ((($Lines -join [Environment]::NewLine).TrimEnd() + [Environment]::NewLine))
    }
    return $Path
}

function Get-DevKitProjectGitIgnoreMissing {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$RepositoryPath
    )

    $Path = Join-Path $RepositoryPath '.gitignore'
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        return @(Get-DevKitProjectGitRequiredIgnores)
    }

    $Lines = @([System.IO.File]::ReadAllLines($Path) | ForEach-Object { ([string]$_).Trim() })
    $Missing = @()
    foreach ($Entry in @(Get-DevKitProjectGitRequiredIgnores)) {
        if ($Lines -notcontains $Entry) {
            $Missing += $Entry
        }
    }
    return $Missing
}

function Invoke-DevKitScopedGit {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$RepositoryPath,
        [Parameter(Mandatory = $true)][string[]]$Arguments,
        [AllowEmptyString()][string]$IndexFile = '',
        [AllowEmptyString()][string]$ObjectDirectory = '',
        [AllowEmptyCollection()][string[]]$AlternateObjectDirectories = @(),
        [switch]$UseConfiguredAutoCrLf
    )

    $Git = Get-Command git -ErrorAction SilentlyContinue
    if ($null -eq $Git) {
        throw 'Git was not found in PATH.'
    }

    $EnvironmentNames = @(
        'GIT_DIR',
        'GIT_WORK_TREE',
        'GIT_INDEX_FILE',
        'GIT_OBJECT_DIRECTORY',
        'GIT_ALTERNATE_OBJECT_DIRECTORIES',
        'GIT_COMMON_DIR',
        'GIT_NAMESPACE',
        'GIT_CEILING_DIRECTORIES',
        'GIT_CONFIG',
        'GIT_CONFIG_COUNT',
        'GIT_CONFIG_PARAMETERS',
        'GIT_CONFIG_SYSTEM',
        'GIT_CONFIG_GLOBAL',
        'GIT_CONFIG_NOSYSTEM',
        'GIT_PREFIX',
        'GIT_EXTERNAL_DIFF',
        'GIT_ATTR_SOURCE',
        'GIT_ASKPASS',
        'SSH_ASKPASS',
        'GIT_SSH',
        'GIT_SSH_COMMAND',
        'GIT_PROXY_COMMAND',
        'GIT_SSL_NO_VERIFY',
        'GIT_SSL_CAINFO',
        'GIT_SSL_CAPATH',
        'GIT_HTTP_PROXY_AUTHMETHOD',
        'GIT_CURL_VERBOSE',
        'GIT_TRACE',
        'GIT_TRACE2',
        'GIT_TRACE2_EVENT',
        'GIT_TRACE2_PERF',
        'GIT_TRACE_PACKET',
        'GIT_TRACE_PERFORMANCE',
        'GIT_TRACE_SETUP',
        'GIT_TRACE_SHALLOW',
        'GIT_TRACE_CURL',
        'GIT_TRACE_CURL_NO_DATA',
        'GIT_REDIRECT_STDERR',
        'GIT_FLUSH',
        'GIT_REFLOG_ACTION',
        'GIT_AUTHOR_NAME',
        'GIT_AUTHOR_EMAIL',
        'GIT_AUTHOR_DATE',
        'GIT_COMMITTER_NAME',
        'GIT_COMMITTER_EMAIL',
        'GIT_COMMITTER_DATE',
        'GIT_TERMINAL_PROMPT',
        'GIT_EDITOR',
        'GIT_SEQUENCE_EDITOR',
        'GIT_PAGER'
    )
    $Saved = @{}
    foreach ($Name in $EnvironmentNames) {
        $Saved[$Name] = [System.Environment]::GetEnvironmentVariable($Name)
    }

    $HooksPath = Join-Path $RepositoryPath '.git/devkit-no-hooks'
    $SafetyConfig = @(
        '-c', "core.hooksPath=$HooksPath",
        '-c', 'core.fsmonitor=false',
        '-c', 'core.pager=',
        '-c', 'color.ui=false',
        '-c', 'commit.gpgsign=false',
        '-c', 'tag.gpgsign=false',
        '-c', 'core.safecrlf=false',
        '-c', 'advice.detachedHead=false'
    )
    if (-not $UseConfiguredAutoCrLf) {
        $SafetyConfig += @('-c', 'core.autocrlf=false')
    }

    try {
        foreach ($Name in $EnvironmentNames) {
            Remove-Item -LiteralPath ('Env:' + $Name) -ErrorAction SilentlyContinue
        }
        [System.Environment]::SetEnvironmentVariable('GIT_TERMINAL_PROMPT', '0')
        [System.Environment]::SetEnvironmentVariable('GIT_EDITOR', 'echo')
        [System.Environment]::SetEnvironmentVariable('GIT_SEQUENCE_EDITOR', 'echo')
        [System.Environment]::SetEnvironmentVariable('GIT_PAGER', '')
        if (-not [string]::IsNullOrWhiteSpace($IndexFile)) {
            [System.Environment]::SetEnvironmentVariable('GIT_INDEX_FILE', $IndexFile)
        }
        if (-not [string]::IsNullOrWhiteSpace($ObjectDirectory)) {
            [System.Environment]::SetEnvironmentVariable('GIT_OBJECT_DIRECTORY', $ObjectDirectory)
        }
        if ($null -ne $AlternateObjectDirectories -and $AlternateObjectDirectories.Count -gt 0) {
            [System.Environment]::SetEnvironmentVariable('GIT_ALTERNATE_OBJECT_DIRECTORIES', ($AlternateObjectDirectories -join [System.IO.Path]::PathSeparator))
        }

        $Previous = $ErrorActionPreference
        try {
            $ErrorActionPreference = 'Continue'
            $Raw = @(& git -C $RepositoryPath @SafetyConfig @Arguments 2>&1)
            $ExitCode = $LASTEXITCODE
        }
        finally {
            $ErrorActionPreference = $Previous
        }
    }
    finally {
        foreach ($Name in $EnvironmentNames) {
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
        ExitCode = $ExitCode
        Output   = $Lines
    }
}

function Test-DevKitProjectGitRepository {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot
    )

    $RepositoryPath = Get-DevKitProjectGitRoot -ProjectRoot $ProjectRoot
    if (-not (Test-Path -LiteralPath $RepositoryPath)) {
        return $false
    }

    $RepositoryItem = Get-Item -LiteralPath $RepositoryPath -Force -ErrorAction SilentlyContinue
    if ($null -eq $RepositoryItem -or -not $RepositoryItem.PSIsContainer -or (Test-DevKitIsLink -Item $RepositoryItem)) {
        return $false
    }

    $GitPath = Join-Path $RepositoryPath '.git'
    if (-not (Test-Path -LiteralPath $GitPath)) {
        return $false
    }
    $GitItem = Get-Item -LiteralPath $GitPath -Force -ErrorAction SilentlyContinue
    if ($null -eq $GitItem -or -not $GitItem.PSIsContainer -or (Test-DevKitIsLink -Item $GitItem)) {
        return $false
    }

    if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
        return $false
    }

    $TopLevel = Invoke-DevKitScopedGit -RepositoryPath $RepositoryPath -Arguments @('rev-parse', '--show-toplevel')
    if ($TopLevel.ExitCode -ne 0 -or $TopLevel.Output.Count -eq 0) {
        return $false
    }
    $ResolvedTopLevel = [string]($TopLevel.Output | Select-Object -Last 1)
    if ([string]::IsNullOrWhiteSpace($ResolvedTopLevel)) {
        return $false
    }

    return (Test-DevKitSamePath -FirstPath $ResolvedTopLevel.Trim() -SecondPath $RepositoryPath)
}

function Initialize-DevKitProjectGitRepository {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [bool]$InitialCommit = $true
    )

    $RepositoryPath = Get-DevKitProjectGitRoot -ProjectRoot $ProjectRoot
    if (Test-Path -LiteralPath $RepositoryPath) {
        $RepositoryItem = Get-Item -LiteralPath $RepositoryPath -Force
        if (-not $RepositoryItem.PSIsContainer) {
            throw "Project DevKit path is not a directory: '$RepositoryPath'."
        }
        if (Test-DevKitIsLink -Item $RepositoryItem) {
            throw "Project DevKit path is a link: '$RepositoryPath'. DevKit requires a real directory so Git stays inside the project."
        }
    }
    else {
        New-Item -ItemType Directory -Path $RepositoryPath -Force | Out-Null
    }

    if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
        throw 'Git is required for the project DevKit repository. Install Git and run devkit setup again.'
    }

    $GitPath = Join-Path $RepositoryPath '.git'
    $Initialized = $false
    if (-not (Test-Path -LiteralPath $GitPath)) {
        $Init = Invoke-DevKitScopedGit -RepositoryPath $RepositoryPath -Arguments @('init')
        if ($Init.ExitCode -ne 0) {
            throw "Could not initialize the project DevKit repository at '$RepositoryPath'. $($Init.Output -join ' ')"
        }
        $null = Invoke-DevKitScopedGit -RepositoryPath $RepositoryPath -Arguments @('symbolic-ref', 'HEAD', 'refs/heads/main')
        $Initialized = $true
    }
    elseif (-not (Test-DevKitProjectGitRepository -ProjectRoot $ProjectRoot)) {
        throw "The path '$RepositoryPath' contains a .git entry but is not a valid project DevKit repository."
    }

    $IgnorePath = Set-DevKitProjectGitIgnore -RepositoryPath $RepositoryPath

    $Name = Invoke-DevKitScopedGit -RepositoryPath $RepositoryPath -Arguments @('config', '--local', '--get', 'user.name')
    if ($Name.ExitCode -ne 0 -or [string]::IsNullOrWhiteSpace(($Name.Output -join ''))) {
        $null = Invoke-DevKitScopedGit -RepositoryPath $RepositoryPath -Arguments @('config', '--local', 'user.name', 'DevKit Agent')
    }
    $Email = Invoke-DevKitScopedGit -RepositoryPath $RepositoryPath -Arguments @('config', '--local', '--get', 'user.email')
    if ($Email.ExitCode -ne 0 -or [string]::IsNullOrWhiteSpace(($Email.Output -join ''))) {
        $null = Invoke-DevKitScopedGit -RepositoryPath $RepositoryPath -Arguments @('config', '--local', 'user.email', 'devkit@localhost')
    }

    $Committed = $false
    $CommitId = ''
    if ($InitialCommit) {
        $Head = Invoke-DevKitScopedGit -RepositoryPath $RepositoryPath -Arguments @('rev-parse', '--verify', 'HEAD')
        if ($Head.ExitCode -ne 0) {
            $Add = Invoke-DevKitScopedGit -RepositoryPath $RepositoryPath -Arguments @('add', '-A')
            if ($Add.ExitCode -ne 0) {
                throw "Could not stage the initial project DevKit repository content. $($Add.Output -join ' ')"
            }
            $Staged = Invoke-DevKitScopedGit -RepositoryPath $RepositoryPath -Arguments @('diff', '--cached', '--quiet')
            if ($Staged.ExitCode -ne 0) {
                $CommitResult = Invoke-DevKitScopedGit -RepositoryPath $RepositoryPath -Arguments @('commit', '-m', 'Initialize project DevKit repository')
                if ($CommitResult.ExitCode -ne 0) {
                    throw "Could not create the initial project DevKit commit. $($CommitResult.Output -join ' ')"
                }
                $Committed = $true
            }
        }

        $HeadAfter = Invoke-DevKitScopedGit -RepositoryPath $RepositoryPath -Arguments @('rev-parse', '--verify', 'HEAD')
        if ($HeadAfter.ExitCode -eq 0 -and $HeadAfter.Output.Count -gt 0) {
            $CommitId = ([string]($HeadAfter.Output | Select-Object -Last 1)).Trim()
        }
    }

    return [pscustomobject]@{
        RepositoryPath = $RepositoryPath
        IgnorePath     = $IgnorePath
        Initialized    = $Initialized
        Committed      = $Committed
        CommitId       = $CommitId
    }
}

function Get-DevKitProjectGitStatusText {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot
    )

    if (-not (Test-DevKitProjectGitRepository -ProjectRoot $ProjectRoot)) {
        return ''
    }

    $RepositoryPath = Get-DevKitProjectGitRoot -ProjectRoot $ProjectRoot
    $Status = Invoke-DevKitScopedGit -RepositoryPath $RepositoryPath -Arguments @('status', '--porcelain')
    if ($Status.ExitCode -ne 0) {
        throw "Could not read the project DevKit repository status. $($Status.Output -join ' ')"
    }
    return ((@($Status.Output | ForEach-Object { [string]$_ }) -join [Environment]::NewLine).Trim())
}

function Assert-DevKitProjectGitRepository {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot
    )

    $RepositoryPath = Get-DevKitProjectGitRoot -ProjectRoot $ProjectRoot
    if (-not (Test-Path -LiteralPath $RepositoryPath)) {
        throw "Project DevKit repository is missing: '$RepositoryPath'. Run devkit setup."
    }

    $RepositoryItem = Get-Item -LiteralPath $RepositoryPath -Force
    if (Test-DevKitIsLink -Item $RepositoryItem) {
        throw "Project DevKit path is a link: '$RepositoryPath'. DevKit requires a real directory."
    }
    if (-not (Test-DevKitProjectGitRepository -ProjectRoot $ProjectRoot)) {
        throw "Project DevKit repository is not valid: '$RepositoryPath'. Run devkit setup or devkit doctor."
    }

    $Missing = @(Get-DevKitProjectGitIgnoreMissing -RepositoryPath $RepositoryPath)
    if ($Missing.Count -gt 0) {
        throw "Project DevKit .gitignore is missing: $($Missing -join ', '). Run devkit setup."
    }

    $Tracked = Invoke-DevKitScopedGit -RepositoryPath $RepositoryPath -Arguments @('ls-files')
    if ($Tracked.ExitCode -ne 0) {
        throw "Could not read tracked files from the project DevKit repository. $($Tracked.Output -join ' ')"
    }
    foreach ($Item in $Tracked.Output) {
        $Relative = ([string]$Item).Trim() -replace '\\', '/'
        if ($Relative -match '^(engine|generated|mounts|backups|sync)(/|$)' -or
            $Relative -match '^profile/tools(/|$)' -or
            $Relative -in @('state.json', 'config.local.json', 'reports/git.log') -or
            $Relative -match '^reports/.*\.tmp$') {
            throw "Project DevKit repository tracks an ignored path: '$Relative'. Remove it from Git and run devkit setup."
        }
    }

    $Status = Invoke-DevKitScopedGit -RepositoryPath $RepositoryPath -Arguments @('status', '--porcelain')
    if ($Status.ExitCode -ne 0) {
        throw "Could not read the project DevKit repository status. $($Status.Output -join ' ')"
    }
    $StatusText = ((@($Status.Output | ForEach-Object { [string]$_ }) -join [Environment]::NewLine).Trim())
    if (-not [string]::IsNullOrWhiteSpace($StatusText)) {
        Write-Host "WARN Project DevKit repository has uncommitted changes: '$RepositoryPath'" -ForegroundColor Yellow
    }

    Write-Host "OK  Project DevKit repository: $RepositoryPath" -ForegroundColor Green
    return [pscustomobject]@{
        RepositoryPath = $RepositoryPath
        Clean          = [string]::IsNullOrWhiteSpace($StatusText)
        Status         = $StatusText
        TrackedCount   = @($Tracked.Output | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) }).Count
    }
}

function Test-DevKitGitArgumentPresent {
    [CmdletBinding()]
    param(
        [string[]]$Arguments = @(),
        [Parameter(Mandatory = $true)][string[]]$Names
    )

    foreach ($Argument in $Arguments) {
        foreach ($Name in $Names) {
            if ([string]::Equals($Argument, $Name, [System.StringComparison]::Ordinal)) {
                return $true
            }
            if ($Argument.StartsWith($Name + '=', [System.StringComparison]::Ordinal)) {
                return $true
            }
            if ($Name -cmatch '^-[A-Za-z]$' -and
                $Argument.StartsWith($Name, [System.StringComparison]::Ordinal) -and
                $Argument.Length -gt $Name.Length) {
                return $true
            }
        }
    }
    return $false
}

function Test-DevKitGitShortOptionPresent {
    [CmdletBinding()]
    param(
        [string[]]$Arguments = @(),
        [Parameter(Mandatory = $true)][string]$Option
    )

    foreach ($Argument in $Arguments) {
        if ($Argument -cmatch '^-[A-Za-z]+' -and $Argument.Contains($Option)) {
            return $true
        }
    }
    return $false
}

function Test-DevKitGitArgumentHasControlCharacter {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Argument
    )

    return ($Argument.Contains([char]0) -or $Argument.Contains([char]13) -or $Argument.Contains([char]27))
}

function Get-DevKitGitOptionValue {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Argument
    )

    if ($Argument -match '^--[A-Za-z0-9-]+=(.*)$') {
        return [string]$Matches[1]
    }
    return $Argument
}

function Test-DevKitGitDangerousTransport {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Argument
    )

    $Value = (Get-DevKitGitOptionValue -Argument $Argument).Trim()
    return ($Value -match '^(ext|fd)::')
}

function Test-DevKitGitCredentialUrl {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Argument
    )

    $Value = (Get-DevKitGitOptionValue -Argument $Argument).Trim()
    if ([string]::IsNullOrWhiteSpace($Value)) {
        return $false
    }

    if ($Value -match '^[A-Za-z][A-Za-z0-9+.-]*://') {
        try {
            $Uri = New-Object System.Uri($Value)
        }
        catch {
            return $false
        }
        if (-not [string]::IsNullOrWhiteSpace($Uri.UserInfo)) {
            return $true
        }
        if ($Uri.Query -match '(?i)(access[_-]?token|auth|password|passwd|pwd|secret|api[_-]?key|token)=') {
            return $true
        }
        return $false
    }

    if ($Value -match '^[^@\s/]+@[^:\s/]+:.+$') {
        return $true
    }
    return $false
}

function Get-DevKitGitSafeDisplayArgument {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Argument
    )

    $Value = [regex]::Replace(
        $Argument,
        '(?i)\b([a-z][a-z0-9+.-]*://)([^/@\s]+)@',
        '$1***@'
    )
    $Value = [regex]::Replace(
        $Value,
        '(?i)([?&](?:access[_-]?token|auth|password|passwd|pwd|secret|api[_-]?key|token)=)[^&\s]+',
        '$1***'
    )
    $Value = [regex]::Replace(
        $Value,
        '(?i)([^@\s/]+):([^@\s/]+)@([^:\s/]+):',
        '$1:***@$3:'
    )
    return $Value
}

function New-DevKitGitPolicy {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][ValidateSet('Read', 'Write', 'Destructive', 'Remote', 'Denied')][string]$Kind,
        [string]$Subcommand = '',
        [string[]]$Arguments = @(),
        [Parameter(Mandatory = $true)][string]$ReasonCode,
        [Parameter(Mandatory = $true)][string]$Reason,
        [bool]$RequiresCleanTree = $false,
        [bool]$DiffSafety = $false
    )

    return [pscustomobject]@{
        Kind             = $Kind
        Subcommand       = $Subcommand
        Arguments        = @($Arguments)
        ReasonCode       = $ReasonCode
        Reason           = $Reason
        RequiresCleanTree = $RequiresCleanTree
        DiffSafety       = $DiffSafety
    }
}

function Get-DevKitGitCommandPolicy {
    [CmdletBinding()]
    param(
        [string[]]$Arguments = @()
    )

    $GitArgs = @($Arguments | Where-Object { $null -ne $_ } | ForEach-Object { [string]$_ })
    if ($GitArgs.Count -eq 0) {
        $GitArgs = @('status')
    }

    $First = $GitArgs[0]
    if ($First.StartsWith('-', [System.StringComparison]::Ordinal)) {
        if ($First -eq '--version') {
            return New-DevKitGitPolicy -Kind Read -Subcommand '--version' -Arguments $GitArgs -ReasonCode 'git-version' -Reason 'Git version is read-only.'
        }
        $OptionName = if ($First -match '^--?[A-Za-z][A-Za-z0-9-]*$') { $First } else { '<global-option>' }
        return New-DevKitGitPolicy -Kind Denied -Arguments $GitArgs -ReasonCode 'global-option-denied' -Reason "Global Git option '$OptionName' is not allowed. Put the subcommand first."
    }

    $Sub = $First.ToLowerInvariant()
    $Rest = @($GitArgs | Select-Object -Skip 1)

    $OptionArgs = @()
    $PathMode = $false
    foreach ($Argument in $Rest) {
        if ($Argument -eq '--') {
            $PathMode = $true
            continue
        }
        if (-not $PathMode) {
            $OptionArgs += $Argument
        }
    }

    foreach ($Argument in $GitArgs) {
        if (Test-DevKitGitArgumentHasControlCharacter -Argument $Argument) {
            return New-DevKitGitPolicy -Kind Denied -Subcommand $Sub -Arguments $GitArgs -ReasonCode 'control-character-denied' -Reason 'Git arguments must not contain NUL, carriage-return or escape characters.'
        }
    }

    $RemoteSubcommands = @('push', 'pull', 'fetch', 'ls-remote')
    $RemoteUrlArguments = @()
    if ($Sub -in $RemoteSubcommands) {
        foreach ($Argument in $OptionArgs) {
            if ($Argument -match '^--repo=') {
                $RemoteUrlArguments += $Argument
            }
            elseif (-not $Argument.StartsWith('-', [System.StringComparison]::Ordinal)) {
                $RemoteUrlArguments += $Argument
            }
        }
    }
    elseif ($Sub -eq 'remote' -and $OptionArgs.Count -gt 0 -and $OptionArgs[0] -in @('add', 'set-url')) {
        $RemoteUrlArguments = @($OptionArgs | Select-Object -Skip 1 | Where-Object { -not ([string]$_).StartsWith('-', [System.StringComparison]::Ordinal) })
    }

    foreach ($Argument in $RemoteUrlArguments) {
        if (Test-DevKitGitDangerousTransport -Argument $Argument) {
            return New-DevKitGitPolicy -Kind Denied -Subcommand $Sub -Arguments $GitArgs -ReasonCode 'transport-denied' -Reason 'Git transports that execute local commands are not allowed in the project DevKit gateway.'
        }
        if (Test-DevKitGitCredentialUrl -Argument $Argument) {
            return New-DevKitGitPolicy -Kind Denied -Subcommand $Sub -Arguments $GitArgs -ReasonCode 'credential-url-denied' -Reason 'Remote URLs containing credentials are not allowed in the project DevKit gateway. Use Git credential storage.'
        }
    }

    $ForbiddenOptions = @(
        '--output',
        '--no-index',
        '--pathspec-from-file',
        '--pathspec-file-nul',
        '--recurse-submodules',
        '--ext-diff',
        '--textconv',
        '--open-files-in-pager',
        '-O',
        '--contents',
        '--ignore-revs-file',
        '--stdin',
        '--batch',
        '--batch-check',
        '--batch-all-objects',
        '--filters',
        '--upload-pack',
        '--receive-pack',
        '--exec',
        '--help',
        '-h'
    )
    foreach ($Argument in $OptionArgs) {
        foreach ($Name in $ForbiddenOptions) {
            if ([string]::Equals($Argument, $Name, [System.StringComparison]::Ordinal) -or
                $Argument.StartsWith($Name + '=', [System.StringComparison]::Ordinal)) {
                return New-DevKitGitPolicy -Kind Denied -Subcommand $Sub -Arguments $GitArgs -ReasonCode 'option-denied' -Reason "Git option '$Name' is not allowed by the project DevKit gateway."
            }
        }
    }

    $ReadSubcommands = @(
        'status', 'log', 'diff', 'show', 'rev-parse', 'rev-list', 'merge-base',
        'ls-files', 'ls-tree', 'cat-file', 'show-ref', 'for-each-ref', 'describe',
        'shortlog', 'blame', 'fsck', 'count-objects', 'var', 'grep', 'range-diff',
        'check-ignore', 'check-attr', 'check-mailmap', 'diff-tree', 'show-branch',
        'whatchanged', 'version'
    )
    if ($Sub -in $ReadSubcommands) {
        $DiffSafety = $Sub -in @('log', 'diff', 'show', 'diff-tree', 'whatchanged', 'range-diff')
        if ($Sub -eq 'fsck' -and (Test-DevKitGitArgumentPresent -Arguments $OptionArgs -Names @('--lost-found'))) {
            return New-DevKitGitPolicy -Kind Write -Subcommand $Sub -Arguments $GitArgs -ReasonCode 'write-command' -Reason 'Writing lost objects requires approval.'
        }
        return New-DevKitGitPolicy -Kind Read -Subcommand $Sub -Arguments $GitArgs -ReasonCode 'read-command' -Reason 'Git read command.' -DiffSafety $DiffSafety
    }

    if ($Sub -eq 'branch') {
        $HasBranchDelete = Test-DevKitGitArgumentPresent -Arguments $OptionArgs -Names @('-d', '-D', '--delete', '-m', '-M', '--move', '-c', '-C', '--copy', '-f', '--force', '--edit-description')
        if (-not $HasBranchDelete) {
            $HasBranchDelete = (Test-DevKitGitShortOptionPresent -Arguments $OptionArgs -Option 'd') -or
                (Test-DevKitGitShortOptionPresent -Arguments $OptionArgs -Option 'D') -or
                (Test-DevKitGitShortOptionPresent -Arguments $OptionArgs -Option 'm') -or
                (Test-DevKitGitShortOptionPresent -Arguments $OptionArgs -Option 'M') -or
                (Test-DevKitGitShortOptionPresent -Arguments $OptionArgs -Option 'c') -or
                (Test-DevKitGitShortOptionPresent -Arguments $OptionArgs -Option 'C') -or
                (Test-DevKitGitShortOptionPresent -Arguments $OptionArgs -Option 'f')
        }
        if ($HasBranchDelete) {
            return New-DevKitGitPolicy -Kind Destructive -Subcommand $Sub -Arguments $GitArgs -ReasonCode 'destructive-command' -Reason 'Branch deletion, rename, copy or force update requires approval.'
        }
        if (Test-DevKitGitArgumentPresent -Arguments $OptionArgs -Names @('-u', '--set-upstream-to', '--unset-upstream', '--track', '--no-track', '--create-reflog')) {
            return New-DevKitGitPolicy -Kind Write -Subcommand $Sub -Arguments $GitArgs -ReasonCode 'write-command' -Reason 'Changing branch tracking or creating reflog entries requires approval.'
        }
        if (Test-DevKitGitArgumentPresent -Arguments $OptionArgs -Names @('--list', '-l', '-a', '--all', '-r', '--remotes', '-v', '-vv', '--verbose', '--show-current', '--contains', '--no-contains', '--merged', '--no-merged', '--points-at', '--format', '--sort', '--column', '--no-column', '--color', '--no-color', '--abbrev', '--no-abbrev', '--omit-empty')) {
            return New-DevKitGitPolicy -Kind Read -Subcommand $Sub -Arguments $GitArgs -ReasonCode 'read-command' -Reason 'Branch listing is read-only.'
        }
        $Names = @($OptionArgs | Where-Object { -not ([string]$_).StartsWith('-', [System.StringComparison]::Ordinal) })
        if ($Names.Count -gt 0) {
            return New-DevKitGitPolicy -Kind Write -Subcommand $Sub -Arguments $GitArgs -ReasonCode 'write-command' -Reason 'Creating a branch requires approval.'
        }
        return New-DevKitGitPolicy -Kind Read -Subcommand $Sub -Arguments $GitArgs -ReasonCode 'read-command' -Reason 'Branch listing is read-only.'
    }

    if ($Sub -eq 'tag') {
        $HasTagDelete = Test-DevKitGitArgumentPresent -Arguments $OptionArgs -Names @('-d', '--delete', '-f', '--force')
        if (-not $HasTagDelete) {
            $HasTagDelete = (Test-DevKitGitShortOptionPresent -Arguments $OptionArgs -Option 'd') -or
                (Test-DevKitGitShortOptionPresent -Arguments $OptionArgs -Option 'f')
        }
        if ($HasTagDelete) {
            return New-DevKitGitPolicy -Kind Destructive -Subcommand $Sub -Arguments $GitArgs -ReasonCode 'destructive-command' -Reason 'Tag deletion or force update requires approval.'
        }
        if (Test-DevKitGitArgumentPresent -Arguments $OptionArgs -Names @('-s', '--sign', '-u', '--local-user', '-S', '--gpg-sign', '-F', '--file', '-e', '--edit')) {
            return New-DevKitGitPolicy -Kind Denied -Subcommand $Sub -Arguments $GitArgs -ReasonCode 'option-denied' -Reason 'Signed, file-based or editor-based tags are not allowed. Use an annotated tag with -m.'
        }
        $HasAnnotate = (Test-DevKitGitArgumentPresent -Arguments $OptionArgs -Names @('-a', '--annotate')) -or
            (Test-DevKitGitShortOptionPresent -Arguments $OptionArgs -Option 'a')
        $HasTagMessage = (Test-DevKitGitArgumentPresent -Arguments $OptionArgs -Names @('-m', '--message')) -or
            (Test-DevKitGitShortOptionPresent -Arguments $OptionArgs -Option 'm')
        if ($HasAnnotate) {
            if (-not $HasTagMessage) {
                return New-DevKitGitPolicy -Kind Denied -Subcommand $Sub -Arguments $GitArgs -ReasonCode 'tag-message-required' -Reason 'Annotated tags require -m in the project DevKit gateway.'
            }
            return New-DevKitGitPolicy -Kind Write -Subcommand $Sub -Arguments $GitArgs -ReasonCode 'write-command' -Reason 'Creating an annotated tag requires approval.'
        }
        if ($HasTagMessage) {
            return New-DevKitGitPolicy -Kind Write -Subcommand $Sub -Arguments $GitArgs -ReasonCode 'write-command' -Reason 'Creating a tag requires approval.'
        }
        if (Test-DevKitGitArgumentPresent -Arguments $OptionArgs -Names @('-l', '--list', '-n', '--contains', '--no-contains', '--merged', '--no-merged', '--points-at', '--format', '--sort', '--column', '--no-column', '-v', '--verify', '-i', '--ignore-case', '--omit-empty')) {
            return New-DevKitGitPolicy -Kind Read -Subcommand $Sub -Arguments $GitArgs -ReasonCode 'read-command' -Reason 'Tag listing is read-only.'
        }
        $Names = @($OptionArgs | Where-Object { -not ([string]$_).StartsWith('-', [System.StringComparison]::Ordinal) })
        if ($Names.Count -gt 0) {
            return New-DevKitGitPolicy -Kind Write -Subcommand $Sub -Arguments $GitArgs -ReasonCode 'write-command' -Reason 'Creating a tag requires approval.'
        }
        return New-DevKitGitPolicy -Kind Read -Subcommand $Sub -Arguments $GitArgs -ReasonCode 'read-command' -Reason 'Tag listing is read-only.'
    }

    if ($Sub -eq 'remote') {
        if ($OptionArgs.Count -eq 0 -or (Test-DevKitGitArgumentPresent -Arguments $OptionArgs -Names @('-v', '--verbose'))) {
            return New-DevKitGitPolicy -Kind Read -Subcommand $Sub -Arguments $GitArgs -ReasonCode 'read-command' -Reason 'Remote listing is read-only.'
        }
        if ($OptionArgs[0] -eq 'get-url') {
            return New-DevKitGitPolicy -Kind Read -Subcommand $Sub -Arguments $GitArgs -ReasonCode 'read-command' -Reason 'Reading a remote URL is read-only.'
        }
        if ($OptionArgs[0] -eq 'show') {
            return New-DevKitGitPolicy -Kind Remote -Subcommand $Sub -Arguments $GitArgs -ReasonCode 'remote-command' -Reason 'Inspecting a remote may contact the network and requires approval.'
        }
        if ($OptionArgs[0] -in @('add', 'remove', 'rm', 'rename', 'set-url', 'set-head', 'set-branches', 'prune', 'update')) {
            return New-DevKitGitPolicy -Kind Remote -Subcommand $Sub -Arguments $GitArgs -ReasonCode 'remote-command' -Reason 'Changing a remote requires approval.'
        }
        $RemoteOperation = if ($OptionArgs.Count -gt 0 -and (([string]$OptionArgs[0]) -match '^[a-z][a-z0-9-]*$')) { [string]$OptionArgs[0] } else { '<unsupported>' }
        return New-DevKitGitPolicy -Kind Denied -Subcommand $Sub -Arguments $GitArgs -ReasonCode 'unsupported-command' -Reason "Unsupported remote operation '$RemoteOperation'."
    }

    if ($Sub -eq 'config') {
        if (Test-DevKitGitArgumentPresent -Arguments $OptionArgs -Names @('--global', '--system', '--file', '-f')) {
            return New-DevKitGitPolicy -Kind Denied -Subcommand $Sub -Arguments $GitArgs -ReasonCode 'config-scope-denied' -Reason 'Only the local project DevKit Git config may be read. Use --local.'
        }
        if (-not (Test-DevKitGitArgumentPresent -Arguments $OptionArgs -Names @('--local'))) {
            return New-DevKitGitPolicy -Kind Denied -Subcommand $Sub -Arguments $GitArgs -ReasonCode 'config-scope-required' -Reason 'Reading Git config requires --local in the project DevKit gateway.'
        }
        if (Test-DevKitGitArgumentPresent -Arguments $OptionArgs -Names @('--get', '--get-all', '--get-regexp', '--get-urlmatch', '--list', '-l', '--show-origin', '--show-scope', '--name-only')) {
            return New-DevKitGitPolicy -Kind Read -Subcommand $Sub -Arguments $GitArgs -ReasonCode 'read-command' -Reason 'Reading local Git config is allowed.'
        }
        return New-DevKitGitPolicy -Kind Denied -Subcommand $Sub -Arguments $GitArgs -ReasonCode 'config-write-denied' -Reason 'Direct Git config writes are not allowed. Use .devkit/config.json.'
    }

    if ($Sub -eq 'stash') {
        if ($OptionArgs.Count -gt 0 -and $OptionArgs[0] -eq 'list') {
            return New-DevKitGitPolicy -Kind Read -Subcommand $Sub -Arguments $GitArgs -ReasonCode 'read-command' -Reason 'Reading the stash is allowed.'
        }
        if ($OptionArgs.Count -gt 0 -and $OptionArgs[0] -eq 'show') {
            return New-DevKitGitPolicy -Kind Read -Subcommand $Sub -Arguments $GitArgs -ReasonCode 'read-command' -Reason 'Showing a stash is read-only.' -DiffSafety $true
        }
        if ($OptionArgs.Count -eq 0 -or $OptionArgs[0] -in @('push', 'save')) {
            if (Test-DevKitGitArgumentPresent -Arguments $OptionArgs -Names @('-p', '--patch', '--interactive', '-i', '-e', '--edit')) {
                return New-DevKitGitPolicy -Kind Denied -Subcommand $Sub -Arguments $GitArgs -ReasonCode 'interactive-denied' -Reason 'Interactive Git commands are not allowed in the project DevKit gateway.'
            }
            return New-DevKitGitPolicy -Kind Write -Subcommand $Sub -Arguments $GitArgs -ReasonCode 'write-command' -Reason 'Creating a stash requires approval.'
        }
        return New-DevKitGitPolicy -Kind Destructive -Subcommand $Sub -Arguments $GitArgs -ReasonCode 'destructive-command' -Reason 'Changing or removing stash entries requires approval.'
    }

    if ($Sub -eq 'add') {
        $HasAddForce = (Test-DevKitGitArgumentPresent -Arguments $OptionArgs -Names @('-f', '--force')) -or
            (Test-DevKitGitShortOptionPresent -Arguments $OptionArgs -Option 'f')
        if ($HasAddForce) {
            return New-DevKitGitPolicy -Kind Denied -Subcommand $Sub -Arguments $GitArgs -ReasonCode 'force-add-denied' -Reason 'Force-adding ignored files is not allowed.'
        }
        if (Test-DevKitGitArgumentPresent -Arguments $OptionArgs -Names @('-p', '--patch', '--interactive', '-i', '-e', '--edit')) {
            return New-DevKitGitPolicy -Kind Denied -Subcommand $Sub -Arguments $GitArgs -ReasonCode 'interactive-denied' -Reason 'Interactive Git commands are not allowed in the project DevKit gateway.'
        }
        if (Test-DevKitGitArgumentPresent -Arguments $OptionArgs -Names @('-n', '--dry-run')) {
            return New-DevKitGitPolicy -Kind Read -Subcommand $Sub -Arguments $GitArgs -ReasonCode 'dry-run' -Reason 'Staging dry-run is read-only.'
        }
        return New-DevKitGitPolicy -Kind Write -Subcommand $Sub -Arguments $GitArgs -ReasonCode 'write-command' -Reason 'Staging files requires approval.'
    }

    if ($Sub -eq 'commit') {
        $HasMessageFile = (Test-DevKitGitArgumentPresent -Arguments $OptionArgs -Names @('-F', '--file', '--template')) -or
            (Test-DevKitGitShortOptionPresent -Arguments $OptionArgs -Option 'F')
        if ($HasMessageFile) {
            return New-DevKitGitPolicy -Kind Denied -Subcommand $Sub -Arguments $GitArgs -ReasonCode 'message-file-denied' -Reason 'Commit messages must be supplied with -m, not read from a file.'
        }
        $HasForbiddenCommitOption = (Test-DevKitGitArgumentPresent -Arguments $OptionArgs -Names @('-e', '--edit', '--no-verify', '-S', '--gpg-sign', '-c', '--reedit-message')) -or
            (Test-DevKitGitShortOptionPresent -Arguments $OptionArgs -Option 'S')
        if ($HasForbiddenCommitOption) {
            return New-DevKitGitPolicy -Kind Denied -Subcommand $Sub -Arguments $GitArgs -ReasonCode 'option-denied' -Reason 'Editor, hook-bypass, message-editing and GPG options are not allowed in the project DevKit gateway.'
        }
        if (Test-DevKitGitArgumentPresent -Arguments $OptionArgs -Names @('-n', '--dry-run')) {
            return New-DevKitGitPolicy -Kind Read -Subcommand $Sub -Arguments $GitArgs -ReasonCode 'dry-run' -Reason 'Commit dry-run is read-only.'
        }
        $HasMessage = (Test-DevKitGitArgumentPresent -Arguments $OptionArgs -Names @('-m', '--message', '-C', '--reuse-message', '-c', '--reedit-message', '--fixup', '--squash')) -or
            (Test-DevKitGitShortOptionPresent -Arguments $OptionArgs -Option 'm') -or
            (Test-DevKitGitShortOptionPresent -Arguments $OptionArgs -Option 'C') -or
            (Test-DevKitGitShortOptionPresent -Arguments $OptionArgs -Option 'c')
        $HasAmendNoEdit = (Test-DevKitGitArgumentPresent -Arguments $OptionArgs -Names @('--amend')) -and
            (Test-DevKitGitArgumentPresent -Arguments $OptionArgs -Names @('--no-edit'))
        if (-not $HasMessage -and -not $HasAmendNoEdit) {
            return New-DevKitGitPolicy -Kind Denied -Subcommand $Sub -Arguments $GitArgs -ReasonCode 'commit-message-required' -Reason 'Commits require -m in the project DevKit gateway.'
        }
        if (Test-DevKitGitArgumentPresent -Arguments $OptionArgs -Names @('--amend')) {
            return New-DevKitGitPolicy -Kind Destructive -Subcommand $Sub -Arguments $GitArgs -ReasonCode 'destructive-command' -Reason 'Amending a commit requires approval.'
        }
        return New-DevKitGitPolicy -Kind Write -Subcommand $Sub -Arguments $GitArgs -ReasonCode 'write-command' -Reason 'Creating a commit requires approval.'
    }

    if ($Sub -eq 'mv') {
        if (Test-DevKitGitArgumentPresent -Arguments $OptionArgs -Names @('-n', '--dry-run')) {
            return New-DevKitGitPolicy -Kind Read -Subcommand $Sub -Arguments $GitArgs -ReasonCode 'dry-run' -Reason 'Move dry-run is read-only.'
        }
        return New-DevKitGitPolicy -Kind Write -Subcommand $Sub -Arguments $GitArgs -ReasonCode 'write-command' -Reason 'Moving tracked files requires approval.'
    }

    if ($Sub -eq 'switch') {
        $HasSwitchDestructive = (Test-DevKitGitArgumentPresent -Arguments $OptionArgs -Names @('-C', '--force-create', '-f', '--force', '--discard-changes', '--merge', '-m', '--orphan')) -or
            (Test-DevKitGitShortOptionPresent -Arguments $OptionArgs -Option 'C') -or
            (Test-DevKitGitShortOptionPresent -Arguments $OptionArgs -Option 'f') -or
            (Test-DevKitGitShortOptionPresent -Arguments $OptionArgs -Option 'm')
        if ($HasSwitchDestructive) {
            return New-DevKitGitPolicy -Kind Destructive -Subcommand $Sub -Arguments $GitArgs -ReasonCode 'destructive-command' -Reason 'Switching branches with discard, merge, orphan or force options requires approval.'
        }
        return New-DevKitGitPolicy -Kind Write -Subcommand $Sub -Arguments $GitArgs -ReasonCode 'write-command' -Reason 'Switching branches requires a clean working tree and approval.' -RequiresCleanTree $true
    }

    if ($Sub -in @('push', 'pull', 'fetch', 'ls-remote')) {
        return New-DevKitGitPolicy -Kind Remote -Subcommand $Sub -Arguments $GitArgs -ReasonCode 'remote-command' -Reason 'Remote Git operations require approval.'
    }

    if ($Sub -eq 'reflog') {
        if ($OptionArgs.Count -eq 0 -or $OptionArgs[0] -notin @('expire', 'delete')) {
            return New-DevKitGitPolicy -Kind Read -Subcommand $Sub -Arguments $GitArgs -ReasonCode 'read-command' -Reason 'Reading the reflog is allowed.'
        }
        return New-DevKitGitPolicy -Kind Destructive -Subcommand $Sub -Arguments $GitArgs -ReasonCode 'destructive-command' -Reason 'Expiring or deleting reflog entries requires approval.'
    }

    if ($Sub -eq 'apply') {
        if ($OptionArgs.Count -gt 0 -and (Test-DevKitGitArgumentPresent -Arguments $OptionArgs -Names @('--check', '--stat', '--numstat', '--summary'))) {
            return New-DevKitGitPolicy -Kind Read -Subcommand $Sub -Arguments $GitArgs -ReasonCode 'read-command' -Reason 'Checking or summarizing a patch is read-only.'
        }
        return New-DevKitGitPolicy -Kind Destructive -Subcommand $Sub -Arguments $GitArgs -ReasonCode 'destructive-command' -Reason 'Applying a patch changes repository state and requires approval.'
    }

    if ($Sub -eq 'notes') {
        if ($OptionArgs.Count -eq 0 -or $OptionArgs[0] -in @('list', 'show')) {
            return New-DevKitGitPolicy -Kind Read -Subcommand $Sub -Arguments $GitArgs -ReasonCode 'read-command' -Reason 'Reading notes is read-only.'
        }
        return New-DevKitGitPolicy -Kind Destructive -Subcommand $Sub -Arguments $GitArgs -ReasonCode 'destructive-command' -Reason 'Changing notes requires approval.'
    }

    if ($Sub -in @('reset', 'clean', 'restore', 'rm', 'checkout', 'merge', 'rebase', 'cherry-pick', 'revert', 'am', 'read-tree', 'checkout-index', 'merge-file', 'update-index', 'hash-object', 'mktree', 'commit-tree', 'bisect', 'gc', 'prune', 'repack', 'pack-refs', 'maintenance', 'sparse-checkout')) {
        if ((Test-DevKitGitArgumentPresent -Arguments $OptionArgs -Names @('-n', '--dry-run')) -and ($Sub -in @('rm', 'clean'))) {
            return New-DevKitGitPolicy -Kind Read -Subcommand $Sub -Arguments $GitArgs -ReasonCode 'dry-run' -Reason 'Destructive dry-run is read-only.'
        }
        return New-DevKitGitPolicy -Kind Destructive -Subcommand $Sub -Arguments $GitArgs -ReasonCode 'destructive-command' -Reason 'This Git operation changes repository state and requires approval.'
    }

    if ($Sub -in @('init', 'clone', 'submodule', 'worktree', 'filter-branch', 'filter-repo', 'replace', 'update-ref', 'symbolic-ref', 'daemon', 'credential', 'send-email', 'request-pull', 'archive', 'bundle', 'format-patch', 'difftool', 'mergetool', 'gui', 'citool', 'instaweb', 'svn', 'p4', 'lfs', 'help')) {
        return New-DevKitGitPolicy -Kind Denied -Subcommand $Sub -Arguments $GitArgs -ReasonCode 'unsupported-command' -Reason "Git command '$Sub' is not supported by the project DevKit repository gateway."
    }

    $SafeSubcommand = if ($Sub -match '^[a-z][a-z0-9-]*$') { $Sub } else { '<unsupported>' }
    return New-DevKitGitPolicy -Kind Denied -Subcommand $SafeSubcommand -Arguments $GitArgs -ReasonCode 'unsupported-command' -Reason 'This Git command is not supported by the project DevKit repository gateway.'
}

function Get-DevKitProjectGitReportsRoot {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot
    )

    return (Join-Path (Get-DevKitProjectGitRoot -ProjectRoot $ProjectRoot) 'reports')
}

function Get-DevKitProjectGitEngineVersion {
    [CmdletBinding()]
    param()

    $VersionPath = ''
    $VersionVariable = Get-Variable -Name DevKitVersionPath -Scope Script -ErrorAction SilentlyContinue
    if ($null -ne $VersionVariable) {
        $VersionPath = [string]$VersionVariable.Value
    }
    if (-not [string]::IsNullOrWhiteSpace($VersionPath) -and (Test-Path -LiteralPath $VersionPath -PathType Leaf)) {
        return ((Get-Content -LiteralPath $VersionPath -Raw).Trim())
    }
    return 'unknown'
}

function Write-DevKitProjectGitLog {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [Parameter(Mandatory = $true)][string]$Mode,
        [Parameter(Mandatory = $true)][string]$Decision,
        [Parameter(Mandatory = $true)][bool]$Approved,
        [Parameter(Mandatory = $true)][string]$Subcommand,
        [Parameter(Mandatory = $true)][int]$ExitCode
    )

    $ReportsRoot = Get-DevKitProjectGitReportsRoot -ProjectRoot $ProjectRoot
    if (-not (Test-Path -LiteralPath $ReportsRoot -PathType Container)) {
        New-Item -ItemType Directory -Path $ReportsRoot -Force | Out-Null
    }
    $Record = [pscustomobject]@{
        timestamp    = (Get-Date).ToUniversalTime().ToString('o')
        engine       = (Get-DevKitProjectGitEngineVersion)
        mode         = $Mode
        decision     = $Decision
        approved     = $Approved
        subcommand   = $Subcommand
        exitCode     = $ExitCode
    }
    $Line = ($Record | ConvertTo-Json -Compress) + [Environment]::NewLine
    $Path = Join-Path $ReportsRoot 'git.log'
    [System.IO.File]::AppendAllText($Path, $Line, (New-Object System.Text.UTF8Encoding($false)))
    return $Path
}

function Write-DevKitProjectGitLimitReport {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [Parameter(Mandatory = $true)][string]$Mode,
        [Parameter(Mandatory = $true)][string]$Decision,
        [Parameter(Mandatory = $true)]$Policy
    )

    $ReportsRoot = Get-DevKitProjectGitReportsRoot -ProjectRoot $ProjectRoot
    if (-not (Test-Path -LiteralPath $ReportsRoot -PathType Container)) {
        New-Item -ItemType Directory -Path $ReportsRoot -Force | Out-Null
    }

    $Requested = [string]$Policy.Subcommand
    if ([string]::IsNullOrWhiteSpace($Requested) -or $Requested -notmatch '^[a-z][a-z0-9-]*$') {
        $Requested = '<unsupported>'
    }

    $Created = (Get-Date).ToUniversalTime().ToString('o')
    $EngineVersion = Get-DevKitProjectGitEngineVersion
    $Stamp = (Get-Date).ToUniversalTime().ToString('yyyyMMdd-HHmmss')
    $Suffix = [guid]::NewGuid().ToString('N').Substring(0, 6)
    $Path = Join-Path $ReportsRoot ("git-limit-$Stamp-$Suffix.md")
    $Lines = @(
        '# Project DevKit Git capability report',
        '',
        '- Schema: 1',
        '- Kind: git-policy-limit',
        "- Created: $Created",
        "- Engine: $EngineVersion",
        '- Policy version: 1',
        "- Mode: $Mode",
        "- Decision: $Decision",
        "- Command: $Requested",
        "- Reason code: $([string]$Policy.ReasonCode)",
        "- Reason: $([string]$Policy.Reason)",
        '',
        'This report contains no project path, file path, remote URL, commit',
        'message or private data. Send it to the DevKit Core maintainer when the',
        'gateway blocks a Git operation that should be supported.'
    )
    Write-DevKitTextFile -Path $Path -Content (($Lines -join [Environment]::NewLine) + [Environment]::NewLine)
    return $Path
}

function Invoke-DevKitProjectGitCommand {
    [CmdletBinding()]
    param(
        [string]$Path = (Get-Location).Path,
        [string]$ConfigPath,
        [string[]]$Arguments = @(),
        [switch]$Approve
    )

    $ProjectRoot = Find-DevKitProjectRoot -Path $Path
    if ([string]::IsNullOrWhiteSpace($ConfigPath)) {
        $ConfigPath = Join-Path $ProjectRoot '.devkit/config.json'
    }
    $ConfigPath = Get-DevKitNormalizedPath -Path $ConfigPath
    $Config = Read-DevKitConfig -Path $ConfigPath
    $Settings = Get-DevKitProjectGitSettings -Config $Config -ConfigPath $ConfigPath
    $RepositoryPath = Get-DevKitProjectGitRoot -ProjectRoot $ProjectRoot

    if (-not (Test-DevKitProjectGitRepository -ProjectRoot $ProjectRoot)) {
        throw "Project DevKit repository is not initialized: '$RepositoryPath'. Run devkit setup."
    }

    $Policy = Get-DevKitGitCommandPolicy -Arguments $Arguments
    $GitArgs = @($Policy.Arguments)
    $Decision = 'Allow'
    if ($Policy.Kind -eq 'Denied') {
        $Decision = 'Denied'
    }
    elseif ($Policy.Kind -eq 'Read') {
        $Decision = 'Allow'
    }
    elseif ($Settings.Mode -eq 'manual') {
        $Decision = 'Approval'
    }
    elseif ($Settings.Mode -eq 'ask') {
        $Decision = 'Approval'
    }
    elseif ($Settings.Mode -eq 'auto' -and $Policy.Kind -eq 'Write') {
        $Decision = 'Allow'
    }
    else {
        $Decision = 'Approval'
    }

    $EffectiveApprove = [bool]$Approve -and $Settings.Mode -ne 'manual'
    if ($Decision -eq 'Approval' -and $EffectiveApprove) {
        $Decision = 'Allow'
    }

    if ($Decision -eq 'Allow' -and $Policy.RequiresCleanTree) {
        $StatusText = Get-DevKitProjectGitStatusText -ProjectRoot $ProjectRoot
        if (-not [string]::IsNullOrWhiteSpace($StatusText)) {
            if ($EffectiveApprove) {
                Write-Host 'WARN The project DevKit working tree is not clean; approved branch switch continues.' -ForegroundColor Yellow
            }
            else {
                $Decision = 'Approval'
                $Policy = New-DevKitGitPolicy `
                    -Kind $Policy.Kind `
                    -Subcommand $Policy.Subcommand `
                    -Arguments $Policy.Arguments `
                    -ReasonCode 'clean-tree-required' `
                    -Reason 'Switching branches requires a clean project DevKit working tree or explicit approval.' `
                    -RequiresCleanTree $true `
                    -DiffSafety $Policy.DiffSafety
            }
        }
    }

    $SafeGitArgs = @($GitArgs | ForEach-Object { Get-DevKitGitSafeDisplayArgument -Argument ([string]$_) })
    $DisplayCommand = 'git ' + ($SafeGitArgs -join ' ')
    $ExitCode = 0
    $Output = @()
    $ReportPath = ''

    if ($Decision -ne 'Allow') {
        $Label = if ($Decision -eq 'Denied') { 'DENIED' } else { 'APPROVAL REQUIRED' }
        Write-Host "$Label : $DisplayCommand" -ForegroundColor Yellow
        Write-Host "Reason: $($Policy.Reason)" -ForegroundColor Yellow
        if ($Decision -eq 'Approval') {
            if ($Settings.Mode -eq 'manual') {
                Write-Host 'Mode is manual. Run this Git command yourself in the project DevKit repository.' -ForegroundColor Yellow
            }
            else {
                Write-Host 'Confirm the action, then rerun with -Approve (devkit.ps1) or --devkit-approve (devkit-git.ps1).' -ForegroundColor Yellow
            }
        }
        if ($Settings.OnLimit -eq 'report' -and $Decision -eq 'Denied') {
            try {
                $ReportPath = Write-DevKitProjectGitLimitReport -ProjectRoot $ProjectRoot -Mode $Settings.Mode -Decision $Decision -Policy $Policy
                Write-Host "Capability report: $ReportPath" -ForegroundColor Yellow
            }
            catch {
                Write-Host "WARN Could not write capability report: $($_.Exception.Message)" -ForegroundColor Yellow
            }
        }
        $ExitCode = if ($Decision -eq 'Denied') { 4 } else { 3 }
        try {
            $null = Write-DevKitProjectGitLog `
                -ProjectRoot $ProjectRoot `
                -Mode $Settings.Mode `
                -Decision $Decision `
                -Approved $EffectiveApprove `
                -Subcommand ([string]$Policy.Subcommand) `
                -ExitCode $ExitCode
        }
        catch {
            Write-Host "WARN Could not write project DevKit Git log: $($_.Exception.Message)" -ForegroundColor Yellow
        }

        return [pscustomobject]@{
            ExitCode   = $ExitCode
            Decision   = $Decision
            Output     = @()
            Policy     = $Policy
            ReportPath = $ReportPath
        }
    }

    $AliasCheck = Invoke-DevKitScopedGit -RepositoryPath $RepositoryPath -Arguments @('config', '--local', '--get-regexp', '^alias\.')
    if ($AliasCheck.ExitCode -eq 0 -and @($AliasCheck.Output | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) }).Count -gt 0) {
        $RequestedSubcommand = [string]$Policy.Subcommand
        $Policy = New-DevKitGitPolicy -Kind Denied -Subcommand $RequestedSubcommand -Arguments $GitArgs -ReasonCode 'alias-denied' -Reason 'Git aliases are not allowed in the project DevKit repository.'
        Write-Host "DENIED : $DisplayCommand" -ForegroundColor Yellow
        Write-Host "Reason: $($Policy.Reason)" -ForegroundColor Yellow
        if ($Settings.OnLimit -eq 'report') {
            try {
                $ReportPath = Write-DevKitProjectGitLimitReport -ProjectRoot $ProjectRoot -Mode $Settings.Mode -Decision 'Denied' -Policy $Policy
                Write-Host "Capability report: $ReportPath" -ForegroundColor Yellow
            }
            catch {
                Write-Host "WARN Could not write capability report: $($_.Exception.Message)" -ForegroundColor Yellow
            }
        }
        try {
            $null = Write-DevKitProjectGitLog `
                -ProjectRoot $ProjectRoot `
                -Mode $Settings.Mode `
                -Decision 'Denied' `
                -Approved $EffectiveApprove `
                -Subcommand $RequestedSubcommand `
                -ExitCode 4
        }
        catch {
            Write-Host "WARN Could not write project DevKit Git log: $($_.Exception.Message)" -ForegroundColor Yellow
        }
        return [pscustomobject]@{
            ExitCode   = 4
            Decision   = 'Denied'
            Output     = @()
            Policy     = $Policy
            ReportPath = $ReportPath
        }
    }

    $ExecutionArgs = @($GitArgs)
    if ($Policy.DiffSafety -and $ExecutionArgs.Count -gt 0) {
        $DiffSafetyArgs = @('--no-ext-diff', '--no-textconv')
        if ([string]$Policy.Subcommand -eq 'stash' -and $ExecutionArgs.Count -gt 1) {
            $ExecutionArgs = @($ExecutionArgs[0], $ExecutionArgs[1]) + $DiffSafetyArgs + @($ExecutionArgs | Select-Object -Skip 2)
        }
        else {
            $ExecutionArgs = @($ExecutionArgs[0]) + $DiffSafetyArgs + @($ExecutionArgs | Select-Object -Skip 1)
        }
    }

    $Result = Invoke-DevKitScopedGit -RepositoryPath $RepositoryPath -Arguments $ExecutionArgs
    foreach ($Line in $Result.Output) {
        Write-Host $Line
    }
    try {
        $null = Write-DevKitProjectGitLog `
            -ProjectRoot $ProjectRoot `
            -Mode $Settings.Mode `
            -Decision $Decision `
            -Approved $EffectiveApprove `
            -Subcommand ([string]$Policy.Subcommand) `
            -ExitCode $Result.ExitCode
    }
    catch {
        Write-Host "WARN Could not write project DevKit Git log: $($_.Exception.Message)" -ForegroundColor Yellow
    }

    return [pscustomobject]@{
        ExitCode   = $Result.ExitCode
        Decision   = $Decision
        Output     = @($Result.Output)
        Policy     = $Policy
        ReportPath = $ReportPath
    }
}
