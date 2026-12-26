Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Get-DevKitSyncRemoteActionName {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][ValidateSet('fetch', 'pull', 'push')][string]$Action)

    switch ($Action) {
        'fetch' { return 'Fetch' }
        'pull' { return 'Pull' }
        'push' { return 'Push' }
    }
    return 'Sync'
}

function Test-DevKitSyncRemoteControlCharacter {
    [CmdletBinding()]
    param([AllowEmptyString()][string]$Text = '')

    foreach ($Character in $Text.ToCharArray()) {
        $Code = [int]$Character
        if ($Code -lt 32 -or $Code -eq 127) { return $true }
    }
    return $false
}

function Get-DevKitSyncRemoteSafeText {
    [CmdletBinding()]
    param([AllowEmptyString()][string]$Text = '')

    if ([string]::IsNullOrEmpty($Text)) { return '' }
    $Safe = Get-DevKitGitSafeDisplayArgument -Argument $Text
    return ([regex]::Replace($Safe, '[\x00-\x1F\x7F]+', ' ')).Trim()
}

function Assert-DevKitSyncRemoteName {
    [CmdletBinding()]
    param(
        [AllowEmptyString()][string]$Name = '',
        [string]$Label = 'Remote'
    )

    if ([string]::IsNullOrWhiteSpace($Name)) {
        throw (New-DevKitExitException -ExitCode 4 -Message "$Label name must not be empty.")
    }
    if (Test-DevKitSyncRemoteControlCharacter -Text $Name) {
        throw (New-DevKitExitException -ExitCode 4 -Message "$Label name contains control characters.")
    }
    if ($Name -notmatch '^[A-Za-z0-9][A-Za-z0-9._-]*$') {
        throw (New-DevKitExitException -ExitCode 4 -Message "$Label name is not valid: '$Name'.")
    }
}

function Assert-DevKitSyncRemoteBranchName {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Name,
        [Parameter(Mandatory = $true)][string]$RepositoryPath
    )

    if ([string]::IsNullOrWhiteSpace($Name)) {
        throw (New-DevKitExitException -ExitCode 4 -Message 'Remote branch name must not be empty.')
    }
    if (Test-DevKitSyncRemoteControlCharacter -Text $Name) {
        throw (New-DevKitExitException -ExitCode 4 -Message 'Remote branch name contains control characters.')
    }
    if ($Name.StartsWith('-', [System.StringComparison]::Ordinal)) {
        throw (New-DevKitExitException -ExitCode 4 -Message "Remote branch name must not start with '-': '$Name'.")
    }
    $Check = Invoke-DevKitScopedGit -RepositoryPath $RepositoryPath -Arguments @('check-ref-format', ('refs/heads/' + $Name))
    if ($Check.ExitCode -ne 0) {
        throw (New-DevKitExitException -ExitCode 4 -Message "Remote branch name is not valid: '$Name'.")
    }
}

function ConvertTo-DevKitSyncChildRemotes {
    [CmdletBinding()]
    param(
        [AllowEmptyCollection()][string[]]$ChildRemote = @(),
        [Parameter(Mandatory = $true)][string]$ActionLabel
    )

    $Entries = @()
    $Seen = @{}
    foreach ($Raw in @($ChildRemote)) {
        if ($null -eq $Raw) { continue }
        foreach ($Part in @(([string]$Raw) -split ',')) {
            $Text = ([string]$Part).Trim()
            if ([string]::IsNullOrWhiteSpace($Text)) { continue }
            $Split = $Text.IndexOf('=')
            if ($Split -le 0 -or $Split -ne $Text.LastIndexOf('=')) {
                throw "$ActionLabel child remotes must use <id>=<remote>: '$Text'."
            }
            $Id = $Text.Substring(0, $Split).Trim()
            $RemoteName = $Text.Substring($Split + 1).Trim()
            if ([string]::IsNullOrWhiteSpace($Id) -or [string]::IsNullOrWhiteSpace($RemoteName)) {
                throw "$ActionLabel child remotes must use <id>=<remote>: '$Text'."
            }
            if ($Seen.ContainsKey($Id)) {
                throw (New-DevKitExitException -ExitCode 4 -Message "$ActionLabel child remotes contain duplicate repository id '$Id'.")
            }
            $Seen[$Id] = $true
            $Entries += [pscustomobject]@{ id = $Id; remote = $RemoteName }
        }
    }
    return @($Entries)
}

function Get-DevKitSyncRemoteUrl {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$RepositoryPath,
        [Parameter(Mandatory = $true)][string]$RepositoryId,
        [Parameter(Mandatory = $true)][string]$Remote,
        [switch]$Push,
        [Parameter(Mandatory = $true)][string]$ActionLabel
    )

    $List = Invoke-DevKitScopedGit -RepositoryPath $RepositoryPath -Arguments @('remote')
    if ($List.ExitCode -ne 0) {
        throw (New-DevKitExitException -ExitCode 4 -Message "$ActionLabel could not list configured remotes in repository '$RepositoryId'. $(Get-DevKitSyncRemoteSafeText -Text (($List.Output | ForEach-Object { [string]$_ }) -join ' '))")
    }
    $Names = @($List.Output | ForEach-Object { ([string]$_).Trim() } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    if ($Names -notcontains $Remote) {
        throw (New-DevKitExitException -ExitCode 4 -Message "Remote '$Remote' is not configured in repository '$RepositoryId'.")
    }
    $Arguments = @('remote', 'get-url')
    if ($Push) { $Arguments += '--push' }
    $Arguments += @('--', $Remote)
    $Result = Invoke-DevKitScopedGit -RepositoryPath $RepositoryPath -Arguments $Arguments
    if ($Result.ExitCode -ne 0) {
        throw (New-DevKitExitException -ExitCode 4 -Message "$ActionLabel could not resolve the URL for remote '$Remote' in repository '$RepositoryId'.")
    }
    $Url = ((@($Result.Output | ForEach-Object { [string]$_ })) -join "`n").Trim()
    if ([string]::IsNullOrWhiteSpace($Url)) {
        throw (New-DevKitExitException -ExitCode 4 -Message "Remote '$Remote' has no URL in repository '$RepositoryId'.")
    }
    if (Test-DevKitSyncRemoteControlCharacter -Text $Url) {
        throw (New-DevKitExitException -ExitCode 4 -Message "Remote '$Remote' URL for repository '$RepositoryId' contains control characters.")
    }
    if (Test-DevKitGitCredentialUrl -Argument $Url) {
        throw (New-DevKitExitException -ExitCode 4 -Message "Remote '$Remote' URL for repository '$RepositoryId' contains user information or credentials; configure credentials outside DevKit.")
    }
    if (Test-DevKitGitDangerousTransport -Argument $Url) {
        throw (New-DevKitExitException -ExitCode 4 -Message "Remote '$Remote' URL for repository '$RepositoryId' uses a disallowed transport.")
    }
    $Display = Get-DevKitGitSafeDisplayArgument -Argument $Url
    return [pscustomobject]@{ name = $Remote; url = $Url; display = $Display }
}

function Get-DevKitSyncRemoteListHeads {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$RepositoryPath,
        [Parameter(Mandatory = $true)][string]$RepositoryId,
        [Parameter(Mandatory = $true)][string]$Remote,
        [Parameter(Mandatory = $true)][string]$ActionLabel,
        [AllowEmptyString()][string]$Branch = ''
    )

    $Arguments = @('ls-remote', '--heads', $Remote)
    if (-not [string]::IsNullOrWhiteSpace($Branch)) { $Arguments += ('refs/heads/' + $Branch) }
    $Result = Invoke-DevKitScopedGit -RepositoryPath $RepositoryPath -Arguments $Arguments
    if ($Result.ExitCode -ne 0) {
        throw (New-DevKitExitException -ExitCode 4 -Message "$ActionLabel could not read remote '$Remote' for repository '$RepositoryId'. $(Get-DevKitSyncRemoteSafeText -Text (($Result.Output | ForEach-Object { [string]$_ }) -join ' '))")
    }
    $Entries = @()
    $Seen = @{}
    foreach ($Line in @($Result.Output)) {
        $Text = ([string]$Line).Trim()
        if ([string]::IsNullOrWhiteSpace($Text)) { continue }
        $Match = [regex]::Match($Text, '^([0-9a-fA-F]{40})\s+refs/heads/(.+)$')
        if (-not $Match.Success) { continue }
        $Name = $Match.Groups[2].Value
        if (-not [string]::IsNullOrWhiteSpace($Branch) -and $Name -ne $Branch) { continue }
        if ($Seen.ContainsKey($Name)) { continue }
        $Seen[$Name] = $true
        $Entries += [pscustomobject]@{ branch = $Name; commit = $Match.Groups[1].Value.ToLowerInvariant() }
    }
    return @($Entries | Sort-Object -Property branch)
}

function Get-DevKitSyncRemoteRef {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$RepositoryPath,
        [Parameter(Mandatory = $true)][string]$RepositoryId,
        [Parameter(Mandatory = $true)][string]$Remote,
        [Parameter(Mandatory = $true)][string]$Reference,
        [Parameter(Mandatory = $true)][string]$ActionLabel
    )

    $Result = Invoke-DevKitScopedGit -RepositoryPath $RepositoryPath -Arguments @('ls-remote', $Remote, $Reference)
    if ($Result.ExitCode -ne 0) {
        throw (New-DevKitExitException -ExitCode 4 -Message "$ActionLabel could not read remote '$Remote' for repository '$RepositoryId'. $(Get-DevKitSyncRemoteSafeText -Text (($Result.Output | ForEach-Object { [string]$_ }) -join ' '))")
    }
    foreach ($Line in @($Result.Output)) {
        $Text = ([string]$Line).Trim()
        if ([string]::IsNullOrWhiteSpace($Text)) { continue }
        $Match = [regex]::Match($Text, '^([0-9a-fA-F]{40})\s+(\S+)$')
        if (-not $Match.Success) { continue }
        if ($Match.Groups[2].Value -eq $Reference) { return $Match.Groups[1].Value.ToLowerInvariant() }
    }
    return ''
}

function Get-DevKitSyncRemoteLocalBranches {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$RepositoryPath)

    $Result = Invoke-DevKitScopedGit -RepositoryPath $RepositoryPath -Arguments @('for-each-ref', '--format=%(refname:short) %(objectname)', 'refs/heads')
    if ($Result.ExitCode -ne 0) {
        throw "Could not inspect local branches in repository '$RepositoryPath'. $($Result.Output -join ' ')"
    }
    $Map = @{}
    foreach ($Line in @($Result.Output)) {
        $Text = ([string]$Line).Trim()
        if ([string]::IsNullOrWhiteSpace($Text)) { continue }
        $Parts = $Text -split '\s+'
        if ($Parts.Count -ne 2) { continue }
        $Map[[string]$Parts[0]] = ([string]$Parts[1]).ToLowerInvariant()
    }
    return $Map
}

function Get-DevKitSyncRemoteTrackingMap {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$RepositoryPath,
        [Parameter(Mandatory = $true)][string]$Remote
    )

    $Prefix = 'refs/remotes/' + $Remote + '/'
    $Result = Invoke-DevKitScopedGit -RepositoryPath $RepositoryPath -Arguments @('for-each-ref', '--format=%(refname) %(objectname)', ('refs/remotes/' + $Remote))
    if ($Result.ExitCode -ne 0) {
        throw "Could not inspect remote-tracking refs for remote '$Remote' in repository '$RepositoryPath'. $($Result.Output -join ' ')"
    }
    $Map = @{}
    foreach ($Line in @($Result.Output)) {
        $Text = ([string]$Line).Trim()
        if ([string]::IsNullOrWhiteSpace($Text)) { continue }
        $Parts = $Text -split '\s+'
        if ($Parts.Count -ne 2) { continue }
        $RefName = [string]$Parts[0]
        if (-not $RefName.StartsWith($Prefix, [System.StringComparison]::Ordinal)) { continue }
        $Map[$RefName.Substring($Prefix.Length)] = ([string]$Parts[1]).ToLowerInvariant()
    }
    return $Map
}

function Get-DevKitSyncRemoteDriftState {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$RepositoryPath,
        [AllowEmptyString()][string]$LocalCommit = '',
        [AllowEmptyString()][string]$RemoteCommit = '',
        [AllowEmptyString()][string]$TrackingCommit = ''
    )

    if ([string]::IsNullOrWhiteSpace($LocalCommit) -and [string]::IsNullOrWhiteSpace($RemoteCommit)) { return 'same' }
    if ([string]::IsNullOrWhiteSpace($LocalCommit)) { return 'local-missing' }
    if ([string]::IsNullOrWhiteSpace($RemoteCommit)) { return 'remote-missing' }
    if ($LocalCommit -eq $RemoteCommit) { return 'same' }
    $Present = Invoke-DevKitScopedGit -RepositoryPath $RepositoryPath -Arguments @('cat-file', '-e', ($RemoteCommit + '^{commit}'))
    if ($Present.ExitCode -eq 0) {
        $Ahead = Invoke-DevKitScopedGit -RepositoryPath $RepositoryPath -Arguments @('merge-base', '--is-ancestor', $RemoteCommit, $LocalCommit)
        if ($Ahead.ExitCode -eq 0) { return 'ahead' }
        $Behind = Invoke-DevKitScopedGit -RepositoryPath $RepositoryPath -Arguments @('merge-base', '--is-ancestor', $LocalCommit, $RemoteCommit)
        if ($Behind.ExitCode -eq 0) { return 'behind' }
        return 'diverged'
    }
    if (-not [string]::IsNullOrWhiteSpace($TrackingCommit)) {
        if ($LocalCommit -eq $TrackingCommit) { return 'behind' }
        $AheadOfTracking = Invoke-DevKitScopedGit -RepositoryPath $RepositoryPath -Arguments @('merge-base', '--is-ancestor', $TrackingCommit, $LocalCommit)
        if ($AheadOfTracking.ExitCode -eq 0) { return 'diverged' }
        $BehindTracking = Invoke-DevKitScopedGit -RepositoryPath $RepositoryPath -Arguments @('merge-base', '--is-ancestor', $LocalCommit, $TrackingCommit)
        if ($BehindTracking.ExitCode -eq 0) { return 'behind' }
    }
    return 'diverged'
}

function Get-DevKitSyncRemotePlan {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [Parameter(Mandatory = $true)][ValidateSet('fetch', 'pull', 'push')][string]$SyncAction,
        [Parameter(Mandatory = $true)][ValidateSet('product', 'devkit', 'workspace')][string]$Scope,
        [AllowEmptyString()][string]$Remote = '',
        [AllowEmptyString()][string]$Branch = '',
        [AllowEmptyString()][string]$ProductRemote = '',
        [AllowEmptyString()][string]$DevkitRemote = '',
        [AllowEmptyCollection()][string[]]$ChildRemote = @()
    )

    $ActionLabel = Get-DevKitSyncRemoteActionName -Action $SyncAction
    $ChildRemoteValues = @($ChildRemote | Where-Object { $null -ne $_ } | ForEach-Object { [string]$_ } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    $ChildRemoteEntries = @()
    $RemoteById = @{}

    if ($Scope -eq 'workspace') {
        if (-not [string]::IsNullOrWhiteSpace($Remote)) {
            throw "$ActionLabel scope workspace does not accept -Remote; name one remote per repository with -ProductRemote, -DevkitRemote and -ChildRemote."
        }
        if ([string]::IsNullOrWhiteSpace($ProductRemote)) { throw "$ActionLabel scope workspace requires -ProductRemote." }
        if ([string]::IsNullOrWhiteSpace($DevkitRemote)) { throw "$ActionLabel scope workspace requires -DevkitRemote." }
        Assert-DevKitSyncRemoteName -Name $ProductRemote -Label 'Product remote'
        Assert-DevKitSyncRemoteName -Name $DevkitRemote -Label 'Devkit remote'
        $ChildRemoteEntries = @(ConvertTo-DevKitSyncChildRemotes -ChildRemote $ChildRemoteValues -ActionLabel $ActionLabel)
        foreach ($Entry in $ChildRemoteEntries) {
            Assert-DevKitSyncRemoteName -Name ([string]$Entry.remote) -Label 'Child remote'
        }
        $RemoteById['product'] = $ProductRemote
        $RemoteById['devkit'] = $DevkitRemote
        foreach ($Entry in $ChildRemoteEntries) { $RemoteById[[string]$Entry.id] = [string]$Entry.remote }
    }
    else {
        if ([string]::IsNullOrWhiteSpace($Remote)) { throw "$ActionLabel scope $Scope requires -Remote." }
        if (-not [string]::IsNullOrWhiteSpace($ProductRemote) -or -not [string]::IsNullOrWhiteSpace($DevkitRemote) -or $ChildRemoteValues.Count -gt 0) {
            throw "$ActionLabel scope $Scope does not accept -ProductRemote, -DevkitRemote or -ChildRemote; use -Remote."
        }
        Assert-DevKitSyncRemoteName -Name $Remote -Label 'Remote'
        $RemoteById[$Scope] = $Remote
    }

    if ($SyncAction -eq 'fetch') {
        if (-not [string]::IsNullOrWhiteSpace($Branch)) {
            throw 'Fetch does not accept -Branch; it updates all remote-tracking refs without merging.'
        }
    }
    else {
        if ([string]::IsNullOrWhiteSpace($Branch)) { throw "Pass -Branch <branch> for $SyncAction." }
    }

    $Workspace = $null
    try {
        $Workspace = Get-DevKitSyncWorkspace -ProjectRoot $ProjectRoot
    }
    catch {
        $WorkspaceError = [string]$_.Exception.Message
        if ($WorkspaceError -match 'duplicate repository (id|path)' -or $WorkspaceError -match 'Could not resolve HEAD for repository') {
            throw (New-DevKitExitException -ExitCode 4 -Message "$ActionLabel preflight refused the workspace mapping: $WorkspaceError")
        }
        throw
    }
    $Statuses = @($Workspace.Product) + @($Workspace.Repositories) + @($Workspace.DevKit)
    if (@($Statuses | Where-Object { $_.inProgress }).Count -gt 0) {
        throw (New-DevKitExitException -ExitCode 4 -Message "$ActionLabel requires no merge, rebase, cherry-pick or revert in progress.")
    }
    $Ids = @($Statuses | ForEach-Object { [string]$_.id })
    if (@($Ids | Sort-Object -Unique).Count -ne $Ids.Count) {
        throw (New-DevKitExitException -ExitCode 4 -Message "$ActionLabel found ambiguous repository identities.")
    }
    foreach ($Status in $Statuses) {
        if (([string]$Status.kind) -in @('git', 'submodule') -and
            ([string]::IsNullOrWhiteSpace([string]$Status.branch) -or [string]::IsNullOrWhiteSpace([string]$Status.head))) {
            throw (New-DevKitExitException -ExitCode 4 -Message "$ActionLabel requires attached Git branches and resolved HEADs in every workspace repository; '$($Status.id)' is detached or unresolved.")
        }
    }
    if (@($Statuses | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_.pin) -and [string]$_.head -ne [string]$_.pin }).Count -gt 0) {
        throw (New-DevKitExitException -ExitCode 4 -Message "$ActionLabel found existing submodule pin drift. Reconcile it through an owner decision first.")
    }
    if (@($Statuses | Where-Object { $_.dirty }).Count -gt 0) {
        throw (New-DevKitExitException -ExitCode 4 -Message "$ActionLabel requires clean tracked worktrees in every workspace repository.")
    }

    $StatusById = @{}
    foreach ($Status in $Statuses) { $StatusById[[string]$Status.id] = $Status }
    $Checkpoint = $null
    $OrderedIds = @()

    if ($SyncAction -eq 'fetch') {
        if ($Scope -eq 'product' -or $Scope -eq 'devkit') {
            $OrderedIds = @($Scope)
        }
        else {
            if ($Scope -eq 'workspace') {
                $ConfiguredChildIds = @($Workspace.Repositories | Where-Object { ([string]$_.kind) -in @('git', 'submodule') } | ForEach-Object { [string]$_.id })
                foreach ($Entry in $ChildRemoteEntries) {
                    if ([string]$Entry.id -eq 'product' -or [string]$Entry.id -eq 'devkit' -or $ConfiguredChildIds -notcontains [string]$Entry.id) {
                        throw (New-DevKitExitException -ExitCode 4 -Message "$ActionLabel -ChildRemote must name a configured child repository; '$($Entry.id)' is not one.")
                    }
                }
                foreach ($ChildId in $ConfiguredChildIds) {
                    $Found = @($ChildRemoteEntries | Where-Object { [string]$_.id -eq [string]$ChildId }).Count -eq 1
                    if (-not $Found) {
                        throw (New-DevKitExitException -ExitCode 4 -Message "$ActionLabel scope workspace requires -ChildRemote for configured child '$ChildId'.")
                    }
                }
            }
            $OrderedIds += @($Workspace.Repositories | Where-Object { ([string]$_.kind) -in @('git', 'submodule') } | ForEach-Object { [string]$_.id })
            $OrderedIds += 'product'
            $OrderedIds += 'devkit'
        }
    }
    else {
        $Checkpoint = Get-DevKitSyncCheckpoint -ProjectRoot $ProjectRoot
        if ($null -eq $Checkpoint) {
            throw (New-DevKitExitException -ExitCode 4 -Message "$ActionLabel requires an existing sync metadata checkpoint. Adopt the current state first.")
        }
        if ($SyncAction -eq 'push') {
            $WorkspaceState = Get-DevKitSyncState -Workspace $Workspace -Checkpoint $Checkpoint
            if ($WorkspaceState -ne 'paired') {
                throw (New-DevKitExitException -ExitCode 4 -Message "$ActionLabel requires workspace state paired; current state is '$WorkspaceState'.")
            }
        }
        if ($SyncAction -eq 'push' -and ($Scope -eq 'product' -or $Scope -eq 'devkit')) {
            $OrderedIds = @($Scope)
        }
        else {
            $AffectedIds = @(Get-DevKitSyncMergeCheckpointAffectedIds -Checkpoint $Checkpoint -Workspace $Workspace -ActionLabel $ActionLabel -Scope $Scope)
            $RecordedText = ($AffectedIds -join ', ')
            if ($Scope -eq 'product') {
                if ($AffectedIds.Count -ne 1 -or $AffectedIds[0] -ne 'product') {
                    throw (New-DevKitExitException -ExitCode 4 -Message "$ActionLabel scope product must match the affected repositories recorded by the latest checkpoint: $RecordedText.")
                }
                $OrderedIds = @('product')
            }
            elseif ($Scope -eq 'devkit') {
                if ($AffectedIds.Count -ne 1 -or $AffectedIds[0] -ne 'devkit') {
                    throw (New-DevKitExitException -ExitCode 4 -Message "$ActionLabel scope devkit must match the affected repositories recorded by the latest checkpoint: $RecordedText.")
                }
                $OrderedIds = @('devkit')
            }
            else {
                if ($AffectedIds -notcontains 'product' -or $AffectedIds -notcontains 'devkit') {
                    throw (New-DevKitExitException -ExitCode 4 -Message "$ActionLabel scope workspace requires the latest checkpoint affected repositories to include product and devkit: $RecordedText.")
                }
                foreach ($Entry in $ChildRemoteEntries) {
                    $ChildStatus = @($Workspace.Repositories | Where-Object { [string]$_.id -eq [string]$Entry.id -and ([string]$_.kind) -in @('git', 'submodule') })
                    if ([string]$Entry.id -eq 'product' -or [string]$Entry.id -eq 'devkit' -or $ChildStatus.Count -ne 1) {
                        throw (New-DevKitExitException -ExitCode 4 -Message "$ActionLabel -ChildRemote must name a configured child repository; '$($Entry.id)' is not one.")
                    }
                    if ($AffectedIds -notcontains [string]$Entry.id) {
                        throw (New-DevKitExitException -ExitCode 4 -Message "$ActionLabel -ChildRemote '$($Entry.id)' is not an affected repository recorded by the latest checkpoint.")
                    }
                }
                foreach ($Id in @($AffectedIds | Where-Object { $_ -ne 'product' -and $_ -ne 'devkit' })) {
                    $Found = @($ChildRemoteEntries | Where-Object { [string]$_.id -eq [string]$Id }).Count -eq 1
                    if (-not $Found) {
                        throw (New-DevKitExitException -ExitCode 4 -Message "$ActionLabel scope workspace requires -ChildRemote for checkpoint-affected child '$Id'.")
                    }
                }
                foreach ($Repository in @($Workspace.Repositories)) {
                    $Id = [string]$Repository.id
                    if ($AffectedIds -contains $Id) { $OrderedIds += $Id }
                }
                $OrderedIds += 'product'
                $OrderedIds += 'devkit'
            }
        }
    }

    if ($SyncAction -in @('pull', 'push')) {
        Assert-DevKitSyncRemoteBranchName -Name $Branch -RepositoryPath ([string]$StatusById[$OrderedIds[0]].path)
        foreach ($Id in $OrderedIds) {
            $Status = $StatusById[$Id]
            if (([string]$Status.kind) -notin @('git', 'submodule')) {
                throw (New-DevKitExitException -ExitCode 4 -Message "$ActionLabel requires a Git repository for '$Id'.")
            }
            if ([string]$Status.branch -ne $Branch) {
                $Shown = if ([string]::IsNullOrWhiteSpace([string]$Status.branch)) { '<detached>' } else { [string]$Status.branch }
                throw (New-DevKitExitException -ExitCode 4 -Message "$ActionLabel requires branch '$Branch' to be checked out in repository '$Id'; repository '$Id' is on '$Shown'.")
            }
        }
    }

    $RemoteEntries = @()
    foreach ($Id in $OrderedIds) {
        $Status = $StatusById[$Id]
        if (([string]$Status.kind) -notin @('git', 'submodule')) {
            throw (New-DevKitExitException -ExitCode 4 -Message "$ActionLabel requires a Git repository for '$Id'.")
        }
        $RemoteName = [string]$RemoteById[$Id]
        if ([string]::IsNullOrWhiteSpace($RemoteName)) {
            throw (New-DevKitExitException -ExitCode 4 -Message "$ActionLabel requires a remote for repository '$Id'.")
        }
        $Resolved = Get-DevKitSyncRemoteUrl -RepositoryPath ([string]$Status.path) -RepositoryId ([string]$Id) -Remote $RemoteName -Push:($SyncAction -eq 'push') -ActionLabel $ActionLabel
        $RemoteEntries += [pscustomobject]@{
            id         = [string]$Id
            path       = [string]$Status.path
            role       = [string]$Status.role
            kind       = [string]$Status.kind
            branch     = [string]$Status.branch
            head       = [string]$Status.head
            pin        = [string]$Status.pin
            remote     = $RemoteName
            url        = [string]$Resolved.url
            urlDisplay = [string]$Resolved.display
        }
    }

    $ProductCommit = ''
    $DevkitCommit = ''
    $ChildCommits = @()
    $Target = ''
    $RemoteBranches = @()
    $Repositories = @()
    $Updates = @()

    if ($SyncAction -eq 'fetch') {
        foreach ($Entry in $RemoteEntries) {
            $RemoteHeads = @(Get-DevKitSyncRemoteListHeads -RepositoryPath $Entry.path -RepositoryId $Entry.id -Remote $Entry.remote -ActionLabel $ActionLabel)
            $LocalBranches = Get-DevKitSyncRemoteLocalBranches -RepositoryPath $Entry.path
            $TrackingMap = Get-DevKitSyncRemoteTrackingMap -RepositoryPath $Entry.path -Remote $Entry.remote
            $RemoteMap = @{}
            foreach ($Head in $RemoteHeads) { $RemoteMap[[string]$Head.branch] = [string]$Head.commit }
            $Names = @(@($LocalBranches.Keys) + @($RemoteMap.Keys) | Sort-Object -Unique)
            if ($Names.Count -eq 0) {
                $RemoteBranches += [pscustomobject]@{ id = $Entry.id; remote = $Entry.remote; branch = ''; local = ''; remoteCommit = ''; drift = 'none' }
            }
            else {
                foreach ($Name in $Names) {
                    $Local = if ($LocalBranches.ContainsKey($Name)) { [string]$LocalBranches[$Name] } else { '' }
                    $RemoteSha = if ($RemoteMap.ContainsKey($Name)) { [string]$RemoteMap[$Name] } else { '' }
                    $Tracking = if ($TrackingMap.ContainsKey($Name)) { [string]$TrackingMap[$Name] } else { '' }
                    $Drift = Get-DevKitSyncRemoteDriftState -RepositoryPath $Entry.path -LocalCommit $Local -RemoteCommit $RemoteSha -TrackingCommit $Tracking
                    $RemoteBranches += [pscustomobject]@{ id = $Entry.id; remote = $Entry.remote; branch = [string]$Name; local = $Local; remoteCommit = $RemoteSha; drift = $Drift }
                }
            }
        }
    }
    elseif ($SyncAction -eq 'pull') {
        foreach ($Entry in $RemoteEntries) {
            $Heads = @(Get-DevKitSyncRemoteListHeads -RepositoryPath $Entry.path -RepositoryId $Entry.id -Remote $Entry.remote -ActionLabel $ActionLabel -Branch $Branch)
            $Match = @($Heads | Where-Object { [string]$_.branch -eq $Branch })
            if ($Match.Count -ne 1) {
                throw (New-DevKitExitException -ExitCode 4 -Message "$ActionLabel requires remote branch '$Branch' on remote '$($Entry.remote)' for repository '$($Entry.id)'.")
            }
            $RemoteCommit = [string]$Match[0].commit
            $SourceRef = 'refs/remotes/' + $Entry.remote + '/' + $Branch
            $Repositories += [pscustomobject]@{
                id           = $Entry.id
                path         = $Entry.path
                role         = $Entry.role
                kind         = $Entry.kind
                branch       = $Entry.branch
                head         = $Entry.head
                pin          = $Entry.pin
                remote       = $Entry.remote
                remoteBranch = $Branch
                remoteCommit = $RemoteCommit
                sourceRef    = $SourceRef
                url          = $Entry.url
                urlDisplay   = $Entry.urlDisplay
            }
            if ($Entry.id -eq 'product') { $ProductCommit = $RemoteCommit }
            elseif ($Entry.id -eq 'devkit') { $DevkitCommit = $RemoteCommit }
            else { $ChildCommits += [pscustomobject]@{ id = [string]$Entry.id; commit = $RemoteCommit } }
        }
        if ($Scope -eq 'workspace') {
            $Target = (@($Repositories | ForEach-Object { [string]$_.id + '=' + [string]$_.remoteCommit }) -join ',')
        }
        else {
            $Target = [string]$Repositories[0].remoteCommit
        }
    }
    else {
        foreach ($Entry in $RemoteEntries) {
            $BranchRef = 'refs/heads/' + $Branch
            $RemoteCommit = Get-DevKitSyncRemoteRef -RepositoryPath $Entry.path -RepositoryId $Entry.id -Remote $Entry.remote -Reference $BranchRef -ActionLabel $ActionLabel
            $Updates += [pscustomobject]@{
                id             = $Entry.id
                kind           = 'branch'
                repositoryPath = $Entry.path
                remote         = $Entry.remote
                url            = $Entry.url
                urlDisplay     = $Entry.urlDisplay
                localRef       = $BranchRef
                remoteRef      = $BranchRef
                localCommit    = [string]$Entry.head
                remoteCommit   = $RemoteCommit
            }
        }
        if ($Scope -in @('devkit', 'workspace')) {
            $DevkitEntry = @($RemoteEntries | Where-Object { [string]$_.id -eq 'devkit' })[0]
            $MetadataRef = 'refs/devkit-sync/state'
            $MetadataCommit = [string]$Checkpoint.commit
            $RemoteMetadata = Get-DevKitSyncRemoteRef -RepositoryPath $DevkitEntry.path -RepositoryId 'devkit' -Remote $DevkitEntry.remote -Reference $MetadataRef -ActionLabel $ActionLabel
            $Updates += [pscustomobject]@{
                id             = 'devkit'
                kind           = 'metadata'
                repositoryPath = $DevkitEntry.path
                remote         = $DevkitEntry.remote
                url            = $DevkitEntry.url
                urlDisplay     = $DevkitEntry.urlDisplay
                localRef       = $MetadataRef
                remoteRef      = $MetadataRef
                localCommit    = $MetadataCommit
                remoteCommit   = $RemoteMetadata
            }
        }
        foreach ($Update in $Updates) {
            $Dry = Invoke-DevKitScopedGit -RepositoryPath $Update.repositoryPath -Arguments @('push', '--dry-run', '--no-verify', '--no-follow-tags', '--recurse-submodules=no', '--porcelain', $Update.remote, ($Update.localRef + ':' + $Update.remoteRef))
            $DryText = Get-DevKitSyncRemoteSafeText -Text ((@($Dry.Output) | ForEach-Object { [string]$_ }) -join ' ')
            if ($DryText -match 'non-fast-forward|fetch first') {
                throw (New-DevKitExitException -ExitCode 4 -Message "$ActionLabel would require force for repository '$($Update.id)' remote '$($Update.remote)' ref '$($Update.remoteRef)'. DevKit never force-pushes. No remote updates were published.")
            }
            if ($Dry.ExitCode -ne 0 -or $DryText -match '\[rejected\]') {
                throw (New-DevKitExitException -ExitCode 4 -Message "$ActionLabel push preflight failed for repository '$($Update.id)' remote '$($Update.remote)' ref '$($Update.remoteRef)'. $DryText")
            }
        }
    }

    return [pscustomobject]@{
        ProjectRoot         = (Get-DevKitNormalizedPath -Path $ProjectRoot)
        Action              = $SyncAction
        Scope               = $Scope
        Branch              = $Branch
        RemoteOption        = $Remote
        ProductRemoteOption = $ProductRemote
        DevkitRemoteOption  = $DevkitRemote
        ChildRemoteOption   = @($ChildRemoteValues)
        Checkpoint          = $Checkpoint
        ProductCommit       = $ProductCommit
        DevkitCommit        = $DevkitCommit
        ChildCommits        = @($ChildCommits)
        Target              = $Target
        RemoteEntries       = @($RemoteEntries)
        RemoteBranches      = @($RemoteBranches)
        Repositories        = @($Repositories)
        Updates             = @($Updates)
        Workspace           = $Workspace
    }
}

function Show-DevKitSyncRemotePlan {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)]$Plan)

    Write-Host "Plan: $($Plan.Action)"
    Write-Host "Action: $($Plan.Action)"
    Write-Host "Scope: $($Plan.Scope)"
    if (-not [string]::IsNullOrWhiteSpace([string]$Plan.Branch)) { Write-Host "Branch: $($Plan.Branch)" }
    if ($null -ne $Plan.Checkpoint) { Write-Host "Checkpoint: $($Plan.Checkpoint.commit)" }
    else { Write-Host 'Checkpoint: none' }
    Write-Host 'Remotes:'
    foreach ($Entry in @($Plan.RemoteEntries)) {
        Write-Host ("  {0}  remote={1}  url={2}" -f $Entry.id, $Entry.remote, $Entry.urlDisplay)
    }
    if ($Plan.Action -eq 'fetch') {
        Write-Host 'Remote branches:'
        foreach ($Entry in @($Plan.RemoteBranches)) {
            if ([string]::IsNullOrWhiteSpace([string]$Entry.branch)) {
                Write-Host ("  {0}  remote={1}  branches=none" -f $Entry.id, $Entry.remote)
                continue
            }
            $LocalText = if ([string]::IsNullOrWhiteSpace([string]$Entry.local)) { 'missing' } else { [string]$Entry.local }
            $RemoteText = if ([string]::IsNullOrWhiteSpace([string]$Entry.remoteCommit)) { 'missing' } else { [string]$Entry.remoteCommit }
            Write-Host ("  {0}  remote={1}  branch={2}  remote={3}  local={4}  drift={5}" -f $Entry.id, $Entry.remote, $Entry.branch, $RemoteText, $LocalText, $Entry.drift)
        }
        Write-Host 'Metadata: none; fetch updates remote-tracking refs only and never merges.'
    }
    elseif ($Plan.Action -eq 'pull') {
        if (-not [string]::IsNullOrWhiteSpace([string]$Plan.ProductCommit)) { Write-Host "ProductCommit: $($Plan.ProductCommit)" }
        if (-not [string]::IsNullOrWhiteSpace([string]$Plan.DevkitCommit)) { Write-Host "DevkitCommit: $($Plan.DevkitCommit)" }
        foreach ($Child in @($Plan.ChildCommits)) {
            Write-Host ("ChildCommit: {0}={1}" -f $Child.id, $Child.commit)
        }
        Write-Host 'Repositories:'
        foreach ($Repository in @($Plan.Repositories)) {
            Write-Host ("  {0}  role={1} kind={2} branch={3} head={4} remote={5} remoteBranch={6} remoteCommit={7}" -f $Repository.id, $Repository.role, $Repository.kind, $Repository.branch, $Repository.head, $Repository.remote, $Repository.remoteBranch, $Repository.remoteCommit)
        }
        Write-Host "Target: $($Plan.Target)"
        Write-Host ("Metadata: operation=merge scope={0} target={1}" -f $Plan.Scope, $Plan.Target)
    }
    else {
        Write-Host 'Updates:'
        $Index = 0
        foreach ($Update in @($Plan.Updates)) {
            $Index++
            $RemoteText = if ([string]::IsNullOrWhiteSpace([string]$Update.remoteCommit)) { 'new' } else { [string]$Update.remoteCommit }
            Write-Host ("  {0}. {1}  remote={2}  ref={3}  local={4}  remote={5}" -f $Index, $Update.id, $Update.remote, $Update.remoteRef, $Update.localCommit, $RemoteText)
        }
        if ($Plan.Scope -eq 'product') {
            Write-Host 'Metadata: not published for scope product.'
        }
        else {
            Write-Host ("Metadata: refs/devkit-sync/state commit={0} (published last)" -f $Plan.Checkpoint.commit)
        }
    }
    Write-Host 'No changes have been made. Rerun with -Approve to apply this plan.'
}

function Assert-DevKitSyncRemotePlanUnchanged {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$InitialPlan,
        [Parameter(Mandatory = $true)]$CurrentPlan,
        [string]$Suffix = 'No files were changed.'
    )

    $ActionLabel = Get-DevKitSyncRemoteActionName -Action ([string]$InitialPlan.Action)
    foreach ($Field in @('Action', 'Scope', 'Branch', 'ProductCommit', 'DevkitCommit', 'Target')) {
        $InitialValue = [string](Get-DevKitProperty -Object $InitialPlan -Name $Field -Default '')
        $CurrentValue = [string](Get-DevKitProperty -Object $CurrentPlan -Name $Field -Default '')
        if ($CurrentValue -ne $InitialValue) {
            throw (New-DevKitExitException -ExitCode 4 -Message "$ActionLabel plan $Field changed from '$InitialValue' to '$CurrentValue' while acquiring the operation lock. $Suffix")
        }
    }
    $InitialChildren = (@($InitialPlan.ChildCommits | ForEach-Object { [string]$_.id + '=' + [string]$_.commit }) -join ',')
    $CurrentChildren = (@($CurrentPlan.ChildCommits | ForEach-Object { [string]$_.id + '=' + [string]$_.commit }) -join ',')
    if ($CurrentChildren -ne $InitialChildren) {
        throw (New-DevKitExitException -ExitCode 4 -Message "$ActionLabel plan child commits changed while acquiring the operation lock. $Suffix")
    }
    $InitialCommit = if ($null -eq $InitialPlan.Checkpoint) { '' } else { [string]$InitialPlan.Checkpoint.commit }
    $CurrentCommit = if ($null -eq $CurrentPlan.Checkpoint) { '' } else { [string]$CurrentPlan.Checkpoint.commit }
    if ($CurrentCommit -ne $InitialCommit) {
        throw (New-DevKitExitException -ExitCode 4 -Message "Sync metadata changed while acquiring the operation lock. $Suffix")
    }
    $InitialRemotes = (@($InitialPlan.RemoteEntries | ForEach-Object { [string]$_.id + '=' + [string]$_.remote + '=' + [string]$_.url }) -join ';')
    $CurrentRemotes = (@($CurrentPlan.RemoteEntries | ForEach-Object { [string]$_.id + '=' + [string]$_.remote + '=' + [string]$_.url }) -join ';')
    if ($CurrentRemotes -ne $InitialRemotes) {
        throw (New-DevKitExitException -ExitCode 4 -Message "$ActionLabel remote destinations changed while acquiring the operation lock. $Suffix")
    }
    if ([string]$InitialPlan.Action -eq 'fetch') {
        $InitialRemote = (@($InitialPlan.RemoteBranches | ForEach-Object { [string]$_.id + '=' + [string]$_.branch + '=' + [string]$_.remoteCommit }) -join ';')
        $CurrentRemote = (@($CurrentPlan.RemoteBranches | ForEach-Object { [string]$_.id + '=' + [string]$_.branch + '=' + [string]$_.remoteCommit }) -join ';')
        if ($CurrentRemote -ne $InitialRemote) {
            throw (New-DevKitExitException -ExitCode 4 -Message "$ActionLabel remote branches changed while acquiring the operation lock. $Suffix")
        }
    }
    elseif ([string]$InitialPlan.Action -eq 'pull') {
        $InitialRemote = (@($InitialPlan.Repositories | ForEach-Object { [string]$_.id + '=' + [string]$_.remoteBranch + '=' + [string]$_.remoteCommit }) -join ';')
        $CurrentRemote = (@($CurrentPlan.Repositories | ForEach-Object { [string]$_.id + '=' + [string]$_.remoteBranch + '=' + [string]$_.remoteCommit }) -join ';')
        if ($CurrentRemote -ne $InitialRemote) {
            throw (New-DevKitExitException -ExitCode 4 -Message "$ActionLabel remote branches changed while acquiring the operation lock. $Suffix")
        }
    }
    else {
        $InitialRemote = (@($InitialPlan.Updates | ForEach-Object { [string]$_.id + '=' + [string]$_.remoteRef + '=' + [string]$_.localCommit + '=' + [string]$_.remoteCommit }) -join ';')
        $CurrentRemote = (@($CurrentPlan.Updates | ForEach-Object { [string]$_.id + '=' + [string]$_.remoteRef + '=' + [string]$_.localCommit + '=' + [string]$_.remoteCommit }) -join ';')
        if ($CurrentRemote -ne $InitialRemote) {
            throw (New-DevKitExitException -ExitCode 4 -Message "$ActionLabel remote updates changed while acquiring the operation lock. $Suffix")
        }
    }
    $InitialStatuses = @($InitialPlan.Workspace.Product) + @($InitialPlan.Workspace.Repositories) + @($InitialPlan.Workspace.DevKit)
    $CurrentStatuses = @($CurrentPlan.Workspace.Product) + @($CurrentPlan.Workspace.Repositories) + @($CurrentPlan.Workspace.DevKit)
    if ($CurrentStatuses.Count -ne $InitialStatuses.Count) {
        throw (New-DevKitExitException -ExitCode 4 -Message "Workspace repository mappings changed while acquiring the operation lock. $Suffix")
    }
    $CurrentById = @{}
    foreach ($Status in $CurrentStatuses) { $CurrentById[[string]$Status.id] = $Status }
    foreach ($Initial in $InitialStatuses) {
        $Id = [string]$Initial.id
        if (-not $CurrentById.ContainsKey($Id)) {
            throw (New-DevKitExitException -ExitCode 4 -Message "Workspace repository '$Id' changed while acquiring the operation lock. $Suffix")
        }
        $Current = $CurrentById[$Id]
        foreach ($Field in @('path', 'role', 'kind', 'branch', 'head', 'pin')) {
            $InitialValue = [string](Get-DevKitProperty -Object $Initial -Name $Field -Default '')
            $CurrentValue = [string](Get-DevKitProperty -Object $Current -Name $Field -Default '')
            if ($CurrentValue -ne $InitialValue) {
                throw (New-DevKitExitException -ExitCode 4 -Message "Workspace repository '$Id' $Field changed from '$InitialValue' to '$CurrentValue' while acquiring the operation lock. $Suffix")
            }
        }
    }
    $InitialIds = @($InitialPlan.RemoteEntries | ForEach-Object { [string]$_.id })
    $CurrentIds = @($CurrentPlan.RemoteEntries | ForEach-Object { [string]$_.id })
    if (($InitialIds -join ',') -ne ($CurrentIds -join ',')) {
        throw (New-DevKitExitException -ExitCode 4 -Message "$ActionLabel target repositories changed while acquiring the operation lock. $Suffix")
    }
}

function Invoke-DevKitSyncRemoteFetch {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)]$Plan)

    $UpdatedLines = @()
    foreach ($RemoteEntry in @($Plan.RemoteEntries)) {
        $Before = Get-DevKitSyncRemoteTrackingMap -RepositoryPath $RemoteEntry.path -Remote $RemoteEntry.remote
        $Refspec = '+refs/heads/*:refs/remotes/' + $RemoteEntry.remote + '/*'
        $Fetch = Invoke-DevKitScopedGit -RepositoryPath $RemoteEntry.path -Arguments @('fetch', '--no-tags', '--no-write-fetch-head', '--no-recurse-submodules', $RemoteEntry.remote, $Refspec)
        if ($Fetch.ExitCode -ne 0) {
            $Safe = Get-DevKitSyncRemoteSafeText -Text ((@($Fetch.Output) | ForEach-Object { [string]$_ }) -join ' ')
            throw (New-DevKitExitException -ExitCode 4 -Message "Fetch failed for repository '$($RemoteEntry.id)' remote '$($RemoteEntry.remote)'. $Safe Remote-tracking refs updated before the failure cannot be rolled back; local branches and metadata were not changed.")
        }
        $After = Get-DevKitSyncRemoteTrackingMap -RepositoryPath $RemoteEntry.path -Remote $RemoteEntry.remote
        foreach ($PlannedBranch in @($Plan.RemoteBranches | Where-Object { [string]$_.id -eq [string]$RemoteEntry.id -and -not [string]::IsNullOrWhiteSpace([string]$_.remoteCommit) })) {
            $Actual = if ($After.ContainsKey([string]$PlannedBranch.branch)) { [string]$After[[string]$PlannedBranch.branch] } else { '' }
            if ($Actual -ne [string]$PlannedBranch.remoteCommit) {
                throw (New-DevKitExitException -ExitCode 4 -Message "Fetch refused: remote branch '$($PlannedBranch.branch)' on remote '$($RemoteEntry.remote)' for repository '$($RemoteEntry.id)' changed during fetch. Remote-tracking refs were updated; local branches and metadata were not changed.")
            }
        }
        $Names = @(@($Before.Keys) + @($After.Keys) | Sort-Object -Unique)
        foreach ($Name in $Names) {
            $Old = if ($Before.ContainsKey($Name)) { [string]$Before[$Name] } else { '' }
            $New = if ($After.ContainsKey($Name)) { [string]$After[$Name] } else { '' }
            if ($Old -ne $New) {
                $OldText = if ([string]::IsNullOrWhiteSpace($Old)) { 'new' } else { $Old }
                $NewText = if ([string]::IsNullOrWhiteSpace($New)) { 'deleted' } else { $New }
                $UpdatedLines += ("  {0}  refs/remotes/{1}/{2}  {3} -> {4}" -f $RemoteEntry.id, $RemoteEntry.remote, $Name, $OldText, $NewText)
            }
        }
    }

    Write-Host 'Fetch completed.'
    foreach ($RemoteEntry in @($Plan.RemoteEntries)) {
        Write-Host ("  {0}  remote={1}  url={2}" -f $RemoteEntry.id, $RemoteEntry.remote, $RemoteEntry.urlDisplay)
    }
    foreach ($Line in @($UpdatedLines)) { Write-Host $Line }
    if (@($UpdatedLines).Count -eq 0) { Write-Host 'No remote-tracking refs changed.' }
    foreach ($Entry in @($Plan.RemoteBranches)) {
        if ([string]::IsNullOrWhiteSpace([string]$Entry.branch)) {
            Write-Host ("  {0}  remote={1}  branches=none" -f $Entry.id, $Entry.remote)
            continue
        }
        $LocalText = if ([string]::IsNullOrWhiteSpace([string]$Entry.local)) { 'missing' } else { [string]$Entry.local }
        $RemoteText = if ([string]::IsNullOrWhiteSpace([string]$Entry.remoteCommit)) { 'missing' } else { [string]$Entry.remoteCommit }
        $EntryPath = [string](@($Plan.RemoteEntries | Where-Object { [string]$_.id -eq [string]$Entry.id })[0].path)
        $TrackingMap = Get-DevKitSyncRemoteTrackingMap -RepositoryPath $EntryPath -Remote ([string]$Entry.remote)
        $Tracking = if ($TrackingMap.ContainsKey([string]$Entry.branch)) { [string]$TrackingMap[[string]$Entry.branch] } else { '' }
        $Drift = Get-DevKitSyncRemoteDriftState -RepositoryPath $EntryPath -LocalCommit ([string]$Entry.local) -RemoteCommit ([string]$Entry.remoteCommit) -TrackingCommit $Tracking
        Write-Host ("  {0}  remote={1}  branch={2}  drift={3}  local={4}  remote={5}" -f $Entry.id, $Entry.remote, $Entry.branch, $Drift, $LocalText, $RemoteText)
    }
    Write-Host 'Metadata: unchanged'
}

function Invoke-DevKitSyncRemotePull {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)]$Plan)

    $FetchedLines = @()
    foreach ($Repository in @($Plan.Repositories)) {
        $Refspec = '+refs/heads/*:refs/remotes/' + $Repository.remote + '/*'
        $Fetch = Invoke-DevKitScopedGit -RepositoryPath $Repository.path -Arguments @('fetch', '--no-tags', '--no-write-fetch-head', '--no-recurse-submodules', $Repository.remote, $Refspec)
        if ($Fetch.ExitCode -ne 0) {
            $Safe = Get-DevKitSyncRemoteSafeText -Text ((@($Fetch.Output) | ForEach-Object { [string]$_ }) -join ' ')
            throw (New-DevKitExitException -ExitCode 4 -Message "Pull failed for repository '$($Repository.id)' remote '$($Repository.remote)'. $Safe Remote-tracking refs updated before the failure cannot be rolled back; no working branches or metadata were changed.")
        }
        $VerifyRef = $Repository.sourceRef
        $Resolve = Invoke-DevKitScopedGit -RepositoryPath $Repository.path -Arguments @('rev-parse', '--verify', ($VerifyRef + '^{commit}'))
        $Actual = if ($Resolve.ExitCode -eq 0) { ([string]$Resolve.Output | Select-Object -Last 1).Trim().ToLowerInvariant() } else { '' }
        if ($Actual -ne [string]$Repository.remoteCommit) {
            throw (New-DevKitExitException -ExitCode 4 -Message "Pull refused: remote branch '$($Repository.remoteBranch)' on remote '$($Repository.remote)' for repository '$($Repository.id)' changed after approval. Remote-tracking refs were updated; no working branches or metadata were changed.")
        }
        $FetchedLines += ("  {0}  remote={1}  branch={2}  {3}" -f $Repository.id, $Repository.remote, $Repository.remoteBranch, $Actual)
    }

    Write-Host 'Fetched:'
    foreach ($Line in @($FetchedLines)) { Write-Host $Line }

    $AllowedSourceRefs = @{}
    foreach ($Repository in @($Plan.Repositories)) { $AllowedSourceRefs[[string]$Repository.id] = [string]$Repository.sourceRef }
    $ChildCommitArgs = @($Plan.ChildCommits | ForEach-Object { [string]$_.id + '=' + [string]$_.commit })
    $MergePlan = Get-DevKitSyncMergePlan -ProjectRoot ([string]$Plan.ProjectRoot) -SyncAction 'merge' -Scope ([string]$Plan.Scope) -ProductCommit ([string]$Plan.ProductCommit) -DevkitCommit ([string]$Plan.DevkitCommit) -ChildCommit $ChildCommitArgs -AllowedSourceRefs $AllowedSourceRefs
    Invoke-DevKitSyncMerge -Plan $MergePlan -LockHeld -DisplayAction 'Pull'
}

function Get-DevKitSyncRemoteUpdateText {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)]$Update)

    return ("{0}:{1}:{2}@{3}" -f $Update.id, $Update.remote, $Update.remoteRef, $Update.localCommit)
}

function Invoke-DevKitSyncRemotePush {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)]$Plan)

    $Records = @()
    foreach ($Update in @($Plan.Updates)) {
        $Records += [pscustomobject]@{
            Update = $Update
            State  = 'not-attempted'
            Reason = ''
        }
    }
    $FailureReason = ''
    for ($Index = 0; $Index -lt $Records.Count; $Index++) {
        $Record = $Records[$Index]
        $Update = $Record.Update
        $Push = Invoke-DevKitScopedGit -RepositoryPath $Update.repositoryPath -Arguments @('push', '--no-verify', '--no-follow-tags', '--recurse-submodules=no', '--porcelain', $Update.remote, ($Update.localRef + ':' + $Update.remoteRef))
        if ($Push.ExitCode -ne 0) {
            $Record.State = 'failed'
            $Record.Reason = Get-DevKitSyncRemoteSafeText -Text ((@($Push.Output) | ForEach-Object { [string]$_ }) -join ' ')
            if ([string]::IsNullOrWhiteSpace($Record.Reason)) { $Record.Reason = "git push exited $($Push.ExitCode)" }
            break
        }
        $Verify = Invoke-DevKitScopedGit -RepositoryPath $Update.repositoryPath -Arguments @('ls-remote', $Update.remote, $Update.remoteRef)
        if ($Verify.ExitCode -ne 0) {
            $Record.State = 'failed'
            $Record.Reason = 'verification failed: ' + (Get-DevKitSyncRemoteSafeText -Text ((@($Verify.Output) | ForEach-Object { [string]$_ }) -join ' '))
            break
        }
        $Actual = ''
        foreach ($Line in @($Verify.Output)) {
            $Text = ([string]$Line).Trim()
            if ([string]::IsNullOrWhiteSpace($Text)) { continue }
            $Match = [regex]::Match($Text, '^([0-9a-fA-F]{40})\s+(\S+)$')
            if ($Match.Success -and $Match.Groups[2].Value -eq [string]$Update.remoteRef) {
                $Actual = $Match.Groups[1].Value.ToLowerInvariant()
                break
            }
        }
        if ($Actual -ne [string]$Update.localCommit) {
            $Record.State = 'failed'
            $Record.Reason = "verification failed: expected $($Update.localCommit), remote has $(if ([string]::IsNullOrWhiteSpace($Actual)) { 'missing' } else { $Actual })"
            break
        }
        $Record.State = 'succeeded'
    }

    $Succeeded = @($Records | Where-Object { $_.State -eq 'succeeded' } | ForEach-Object { Get-DevKitSyncRemoteUpdateText -Update $_.Update })
    $Failed = @($Records | Where-Object { $_.State -eq 'failed' })
    $NotAttempted = @($Records | Where-Object { $_.State -eq 'not-attempted' } | ForEach-Object { Get-DevKitSyncRemoteUpdateText -Update $_.Update })
    if ($Failed.Count -gt 0) {
        $FailedText = (@($Failed | ForEach-Object { (Get-DevKitSyncRemoteUpdateText -Update $_.Update) + ' (' + $_.Reason + ')' }) -join ', ')
        $SucceededText = if ($Succeeded.Count -eq 0) { 'none' } else { $Succeeded -join ', ' }
        $NotAttemptedText = if ($NotAttempted.Count -eq 0) { 'none' } else { $NotAttempted -join ', ' }
        $Prefix = if ($Succeeded.Count -gt 0) { 'Push partial publication.' } else { 'Push failed.' }
        $Message = "$Prefix Succeeded: $SucceededText. Failed: $FailedText. Not attempted: $NotAttemptedText. Remote updates cannot be rolled back by DevKit. Recovery: inspect the listed remote refs; resolve the failure and publish remaining refs with a new approved push; restore any unwanted successful remote update only with a separate owner-approved operation; never force."
        throw (New-DevKitExitException -ExitCode 4 -Message $Message)
    }

    Write-Host 'Push completed.'
    foreach ($Record in @($Records)) {
        $Update = $Record.Update
        Write-Host ("  {0}  remote={1}  ref={2}  {3}" -f $Update.id, $Update.remote, $Update.remoteRef, $Update.localCommit)
    }
    if ($Plan.Scope -eq 'product') { Write-Host 'Metadata: unchanged' }
    else { Write-Host ("Metadata: {0}" -f $Plan.Checkpoint.commit) }
    Write-Host 'State: paired'
}

function Invoke-DevKitSyncRemote {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)]$Plan)

    $ProjectRoot = [string]$Plan.ProjectRoot
    $Lock = $null
    try {
        $Lock = Enter-DevKitSyncOperationLock -ProjectRoot $ProjectRoot
        $LockedPlan = Get-DevKitSyncRemotePlan `
            -ProjectRoot $ProjectRoot `
            -SyncAction ([string]$Plan.Action) `
            -Scope ([string]$Plan.Scope) `
            -Remote ([string]$Plan.RemoteOption) `
            -Branch ([string]$Plan.Branch) `
            -ProductRemote ([string]$Plan.ProductRemoteOption) `
            -DevkitRemote ([string]$Plan.DevkitRemoteOption) `
            -ChildRemote @($Plan.ChildRemoteOption)
        Assert-DevKitSyncRemotePlanUnchanged -InitialPlan $Plan -CurrentPlan $LockedPlan -Suffix 'No files were changed.'
        $Plan = $LockedPlan
        switch ([string]$Plan.Action) {
            'fetch' { Invoke-DevKitSyncRemoteFetch -Plan $Plan }
            'pull' { Invoke-DevKitSyncRemotePull -Plan $Plan }
            'push' { Invoke-DevKitSyncRemotePush -Plan $Plan }
        }
        $global:LASTEXITCODE = 0
    }
    finally {
        if ($null -ne $Lock) {
            $Lock.Stream.Dispose()
            if (Test-Path -LiteralPath $Lock.Path) {
                [System.IO.File]::Delete($Lock.Path)
            }
        }
    }
}
