Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Test-DevKitSyncRebaseTargetToken {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$Token)

    if ([string]::IsNullOrWhiteSpace($Token)) { return $false }
    if ($Token.StartsWith('-')) { return $false }
    if ($Token -match '[\x00-\x1F\x7F]') { return $false }
    return $true
}

function Assert-DevKitSyncRebaseInteractive {
    # History rewriting is prohibited in unattended contexts. Stdin cannot be
    # used as the signal because agent and automation hosts always present a
    # redirected stdin, so an explicit environment marker is the contract:
    # automation runtimes and scheduled tasks set DEVKIT_UNATTENDED, owners do
    # not. The approval gates (-Approve and -ConfirmHistoryRewrite) remain
    # mandatory in every context.
    $Marked = [System.Environment]::GetEnvironmentVariable('DEVKIT_UNATTENDED')
    if (-not [string]::IsNullOrWhiteSpace($Marked)) {
        throw (New-DevKitExitException -ExitCode 4 -Message 'Rebase refuses to run in an unattended context (DEVKIT_UNATTENDED is set). History rewriting requires an interactive owner decision. No files were changed.')
    }
}

function Resolve-DevKitSyncRebaseTarget {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Status,
        [Parameter(Mandatory = $true)][string]$Token,
        [Parameter(Mandatory = $true)][string]$ActionLabel
    )

    $Resolve = Invoke-DevKitScopedGit -RepositoryPath $Status.path -Arguments @('rev-parse', '--verify', ($Token + '^{commit}'))
    if ($Resolve.ExitCode -ne 0) {
        throw (New-DevKitExitException -ExitCode 4 -Message "$ActionLabel -RebaseOnto does not resolve to a commit in repository '$($Status.id)': '$Token'.")
    }
    $Target = ([string]$Resolve.Output | Select-Object -Last 1).Trim()
    if ($Target -notmatch '^[0-9a-f]{40}$') {
        throw (New-DevKitExitException -ExitCode 4 -Message "Git did not return a valid -RebaseOnto commit for repository '$($Status.id)'.")
    }
    return $Target
}

function Get-DevKitSyncRebasePlan {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [Parameter(Mandatory = $true)][ValidateSet('product', 'devkit', 'workspace')][string]$Scope,
        [Parameter(Mandatory = $true)][string]$RebaseOnto
    )

    $ActionLabel = 'Rebase'
    if (-not (Test-DevKitSyncRebaseTargetToken -Token $RebaseOnto)) {
        throw 'Rebase -RebaseOnto must be a branch, tag or commit id without leading dashes or control characters.'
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
    $Checkpoint = Get-DevKitSyncCheckpoint -ProjectRoot $ProjectRoot
    if ($null -eq $Checkpoint) {
        throw (New-DevKitExitException -ExitCode 4 -Message "$ActionLabel requires an existing sync metadata checkpoint. Adopt the current state first.")
    }
    $AffectedIds = @(Get-DevKitSyncMergeCheckpointAffectedIds -Checkpoint $Checkpoint -Workspace $Workspace -ActionLabel $ActionLabel -Scope $Scope)
    $RecordedText = ($AffectedIds -join ', ')

    if ($Scope -eq 'product') {
        if ($AffectedIds.Count -ne 1 -or $AffectedIds[0] -ne 'product') {
            throw (New-DevKitExitException -ExitCode 4 -Message "$ActionLabel scope product must match the affected repositories recorded by the latest checkpoint: $RecordedText.")
        }
    }
    elseif ($Scope -eq 'devkit') {
        if ($AffectedIds.Count -ne 1 -or $AffectedIds[0] -ne 'devkit') {
            throw (New-DevKitExitException -ExitCode 4 -Message "$ActionLabel scope devkit must match the affected repositories recorded by the latest checkpoint: $RecordedText.")
        }
    }
    else {
        if ($AffectedIds -notcontains 'product' -or $AffectedIds -notcontains 'devkit') {
            throw (New-DevKitExitException -ExitCode 4 -Message "$ActionLabel scope workspace requires the latest checkpoint affected repositories to include product and devkit: $RecordedText.")
        }
    }

    $StatusById = @{}
    foreach ($Status in $Statuses) {
        $StatusById[[string]$Status.id] = $Status
    }
    $OrderedIds = @()
    if ($Scope -eq 'product') {
        $OrderedIds = @('product')
    }
    elseif ($Scope -eq 'devkit') {
        $OrderedIds = @('devkit')
    }
    else {
        foreach ($Repository in @($Workspace.Repositories)) {
            $Id = [string]$Repository.id
            if ($AffectedIds -contains $Id) { $OrderedIds += $Id }
        }
        $OrderedIds += 'product'
        $OrderedIds += 'devkit'
    }

    $Repositories = @()
    foreach ($Id in $OrderedIds) {
        $Status = $StatusById[$Id]
        if (([string]$Status.kind) -notin @('git', 'submodule')) {
            throw (New-DevKitExitException -ExitCode 4 -Message "$ActionLabel requires a Git repository for '$Id'.")
        }
        $Target = Resolve-DevKitSyncRebaseTarget -Status $Status -Token $RebaseOnto -ActionLabel $ActionLabel
        $MergeBase = Invoke-DevKitScopedGit -RepositoryPath $Status.path -Arguments @('merge-base', 'HEAD', $Target)
        if ($MergeBase.ExitCode -ne 0) {
            throw (New-DevKitExitException -ExitCode 4 -Message "$ActionLabel found unrelated histories in repository '$Id': HEAD and '$RebaseOnto' share no common ancestor.")
        }
        $OldBase = ([string]$MergeBase.Output | Select-Object -Last 1).Trim()
        if ($OldBase -notmatch '^[0-9a-f]{40}$') {
            throw (New-DevKitExitException -ExitCode 4 -Message "Git did not return a valid merge base for repository '$Id'.")
        }
        $CountResult = Invoke-DevKitScopedGit -RepositoryPath $Status.path -Arguments @('rev-list', '--count', ($OldBase + '..HEAD'))
        if ($CountResult.ExitCode -ne 0) {
            throw (New-DevKitExitException -ExitCode 4 -Message "Could not count the commits replayed in repository '$Id'. $($CountResult.Output -join ' ')")
        }
        $Count = 0
        if (-not [int]::TryParse((([string]$CountResult.Output | Select-Object -Last 1).Trim()), [ref]$Count)) {
            throw (New-DevKitExitException -ExitCode 4 -Message "Git did not return a replay count for repository '$Id'.")
        }
        $TreeResult = Invoke-DevKitScopedGit -RepositoryPath $Status.path -Arguments @('rev-parse', 'HEAD^{tree}')
        if ($TreeResult.ExitCode -ne 0) {
            throw (New-DevKitExitException -ExitCode 4 -Message "Could not resolve the HEAD tree for repository '$Id'. $($TreeResult.Output -join ' ')")
        }
        $Tree = ([string]$TreeResult.Output | Select-Object -Last 1).Trim()
        if ($Tree -notmatch '^[0-9a-f]{40}$') {
            throw (New-DevKitExitException -ExitCode 4 -Message "Git did not return a valid HEAD tree id for repository '$Id'.")
        }
        $Repositories += [pscustomobject]@{
            id      = [string]$Id
            path    = [string]$Status.path
            role    = [string]$Status.role
            kind    = [string]$Status.kind
            branch  = [string]$Status.branch
            head    = [string]$Status.head
            pin     = [string]$Status.pin
            tree    = $Tree
            target  = $Target
            oldBase = $OldBase
            count   = $Count
        }
    }
    if ($Repositories.Count -eq 0) {
        throw (New-DevKitExitException -ExitCode 4 -Message "$ActionLabel did not find any affected Git repositories.")
    }
    return [pscustomobject]@{
        ProjectRoot = (Get-DevKitNormalizedPath -Path $ProjectRoot)
        Action      = 'rebase'
        Scope       = $Scope
        RebaseOnto  = $RebaseOnto
        Workspace   = $Workspace
        Checkpoint  = $Checkpoint
        Repositories = @($Repositories)
    }
}

function Show-DevKitSyncRebasePlan {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)]$Plan)

    Write-Host 'Rebase plan (not applied):'
    Write-Host "  Scope: $($Plan.Scope)"
    Write-Host "  Onto: $($Plan.RebaseOnto)  (resolved separately in each affected repository)"
    Write-Host '  Backup refs: refs/devkit-sync/backup/rebase-<operation>/<repoId> at each original branch head'
    foreach ($Repository in @($Plan.Repositories)) {
        Write-Host ("  {0}  {1}  head {2}  replay {3}..{4}  onto {5}  commits {6}" -f `
            $Repository.id, $Repository.branch, $Repository.head, `
            $Repository.oldBase.Substring(0, 12), $Repository.head.Substring(0, 12), `
            $Repository.target.Substring(0, 12), $Repository.count)
    }
    Write-Host '  History rewrite: existing commit ids change. DevKit never publishes, force-pushes or contacts remotes.'
    Write-Host '  Metadata: refs/devkit-sync/state is rewritten only after every repository verifies.'
}

function Assert-DevKitSyncRebasePlanUnchanged {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$InitialPlan,
        [Parameter(Mandatory = $true)]$CurrentPlan,
        [Parameter(Mandatory = $true)][string]$Suffix
    )

    $ActionLabel = 'Rebase'
    if ([string]$InitialPlan.ProjectRoot -ne [string]$CurrentPlan.ProjectRoot -or
        [string]$InitialPlan.Action -ne [string]$CurrentPlan.Action -or
        [string]$InitialPlan.Scope -ne [string]$CurrentPlan.Scope -or
        [string]$InitialPlan.RebaseOnto -ne [string]$CurrentPlan.RebaseOnto) {
        throw (New-DevKitExitException -ExitCode 4 -Message "$ActionLabel plan inputs changed while acquiring the operation lock. $Suffix")
    }
    $InitialText = @()
    foreach ($Repository in @($InitialPlan.Repositories)) {
        $InitialText += ([string]$Repository.id + '=' + [string]$Repository.path + '=' + [string]$Repository.branch + '=' + [string]$Repository.head + '=' + [string]$Repository.target + '=' + [string]$Repository.oldBase + '=' + [string]$Repository.count)
    }
    $CurrentText = @()
    foreach ($Repository in @($CurrentPlan.Repositories)) {
        $CurrentText += ([string]$Repository.id + '=' + [string]$Repository.path + '=' + [string]$Repository.branch + '=' + [string]$Repository.head + '=' + [string]$Repository.target + '=' + [string]$Repository.oldBase + '=' + [string]$Repository.count)
    }
    if (($InitialText -join ';') -ne ($CurrentText -join ';')) {
        throw (New-DevKitExitException -ExitCode 4 -Message "$ActionLabel plan repositories changed while acquiring the operation lock. $Suffix")
    }
    $InitialCommit = if ($null -eq $InitialPlan.Checkpoint) { '' } else { [string]$InitialPlan.Checkpoint.commit }
    $CurrentCommit = if ($null -eq $CurrentPlan.Checkpoint) { '' } else { [string]$CurrentPlan.Checkpoint.commit }
    if ($CurrentCommit -ne $InitialCommit) {
        throw (New-DevKitExitException -ExitCode 4 -Message "$ActionLabel plan checkpoint changed while acquiring the operation lock. $Suffix")
    }
}

function Invoke-DevKitSyncRebaseRollback {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [Parameter(Mandatory = $true)][object[]]$Entries,
        [Parameter(Mandatory = $true)][string]$BackupRefPrefix,
        [AllowNull()]$MetadataCreated,
        $PreviousCheckpoint
    )

    $RollbackErrors = @()
    $RollbackReports = @()
    $MetadataText = 'unchanged'

    # The metadata writer reverts its own ref when it fails internally, so an
    # existing MetadataCreated object means the ref was updated and a later
    # verification step failed. Restore it with a compare-and-swap.
    if ($null -ne $MetadataCreated) {
        $MetadataCommit = [string](Get-DevKitProperty -Object $MetadataCreated -Name 'commit' -Default '')
        $PreviousRef = ''
        if ($null -ne $PreviousCheckpoint) {
            $PreviousRef = [string](Get-DevKitProperty -Object $PreviousCheckpoint -Name 'commit' -Default '')
        }
        if ([string]::IsNullOrWhiteSpace($MetadataCommit) -or [string]::IsNullOrWhiteSpace($PreviousRef)) {
            $MetadataText = 'unknown'
            $RollbackErrors += 'metadata: checkpoint ids were unavailable; verify refs/devkit-sync/state manually.'
        }
        else {
            $Revert = Invoke-DevKitScopedGit -RepositoryPath (Join-Path $ProjectRoot '.devkit') -Arguments @('update-ref', 'refs/devkit-sync/state', $PreviousRef, $MetadataCommit)
            if ($Revert.ExitCode -eq 0) {
                $MetadataText = 'restored'
                $RollbackReports += 'metadata=restored'
            }
            else {
                $MetadataText = 'revert-failed'
                $RollbackErrors += "metadata: the sync metadata ref could not be reverted: $($Revert.Output -join ' ')"
                $RollbackReports += 'metadata=revert-failed'
            }
        }
    }

    for ($Index = $Entries.Count - 1; $Index -ge 0; $Index--) {
        $Entry = $Entries[$Index]
        if (-not [bool]$Entry.Touched) {
            $Entry.RefRestored = $true
            $Entry.IndexRestored = $true
            $Entry.WorktreeRestored = $true
            $Entry.VerifyOk = $true
            continue
        }
        try {
            $MarkerInfo = Get-DevKitSyncMergeInProgressMarkers -RepositoryPath $Entry.Path
            if ($MarkerInfo.Resolved -and @($MarkerInfo.Markers).Count -gt 0) {
                $Markers = @($MarkerInfo.Markers)
                if ($Markers -contains 'rebase-merge' -or $Markers -contains 'rebase-apply') {
                    # Aborting our own interrupted rebase is rollback, not
                    # conflict continuation; --continue and --skip stay forbidden.
                    $Abort = Invoke-DevKitScopedGit -RepositoryPath $Entry.Path -UseConfiguredAutoCrLf -Arguments @('rebase', '--abort')
                    if ($Abort.ExitCode -ne 0) {
                        throw "rebase --abort failed: $($Abort.Output -join ' ')"
                    }
                    $RollbackReports += "$($Entry.Id).abort=done"
                }
                else {
                    throw "unexpected in-progress markers ($($Markers -join ',')); refusing to alter concurrent state"
                }
            }
            $Entry.AbortOk = $true
        }
        catch {
            $Entry.AbortOk = $false
            $RollbackErrors += "$($Entry.Id) abort: $($_.Exception.Message)"
            $RollbackReports += "$($Entry.Id).abort=failed"
        }
        try {
            $BranchResult = Invoke-DevKitScopedGit -RepositoryPath $Entry.Path -Arguments @('symbolic-ref', '--quiet', '--short', 'HEAD')
            $CurrentBranch = if ($BranchResult.ExitCode -eq 0) { ([string]$BranchResult.Output | Select-Object -Last 1).Trim() } else { '' }
            if ($CurrentBranch -ne $Entry.Branch) {
                throw "Repository is attached to '$CurrentBranch' instead of '$($Entry.Branch)'; refusing to move it."
            }
            $HeadResult = Invoke-DevKitScopedGit -RepositoryPath $Entry.Path -Arguments @('rev-parse', 'HEAD')
            $CurrentHead = if ($HeadResult.ExitCode -eq 0) { ([string]$HeadResult.Output | Select-Object -Last 1).Trim() } else { '' }
            if ($CurrentHead -ne $Entry.OriginalHead) {
                $Reverse = Invoke-DevKitScopedGit -RepositoryPath $Entry.Path -Arguments @('update-ref', ('refs/heads/' + $Entry.Branch), $Entry.OriginalHead, $CurrentHead)
                if ($Reverse.ExitCode -ne 0) {
                    throw "Branch could not be restored with an expected-head check. $($Reverse.Output -join ' ')"
                }
            }
            $Entry.RefRestored = $true
            $RollbackReports += "$($Entry.Id).ref=restored"
        }
        catch {
            $RollbackErrors += "$($Entry.Id) ref: $($_.Exception.Message)"
            $RollbackReports += "$($Entry.Id).ref=failed"
        }
        try {
            if (-not (Test-Path -LiteralPath $Entry.SavedIndex -PathType Leaf)) {
                throw 'the saved index backup is missing'
            }
            Copy-Item -LiteralPath $Entry.SavedIndex -Destination $Entry.IndexPath -Force
            $Entry.IndexRestored = $true
            $RollbackReports += "$($Entry.Id).index=restored"
        }
        catch {
            $RollbackErrors += "$($Entry.Id) index: $($_.Exception.Message)"
            $RollbackReports += "$($Entry.Id).index=failed"
        }
        try {
            # Rollback writes worktree files, so smudge with the repository's
            # configured core.autocrlf exactly like the user's own Git.
            $Restore = Invoke-DevKitScopedGit -RepositoryPath $Entry.Path -UseConfiguredAutoCrLf -Arguments @('read-tree', '--reset', '-u', $Entry.OriginalTree)
            if ($Restore.ExitCode -ne 0) {
                throw "Tracked worktree content could not be restored. $($Restore.Output -join ' ')"
            }
            $Entry.WorktreeRestored = $true
            $RollbackReports += "$($Entry.Id).worktree=restored"
        }
        catch {
            $RollbackErrors += "$($Entry.Id) worktree: $($_.Exception.Message)"
            $RollbackReports += "$($Entry.Id).worktree=failed"
        }
        try {
            $TrackedState = Get-DevKitSyncMergeTrackedState -RepositoryPath $Entry.Path -ErrorContext "Could not inspect tracked changes in repository '$($Entry.Id)'."
            if ($TrackedState.Dirty) {
                throw 'tracked changes remain after the rollback'
            }
            $AfterMarkers = Get-DevKitSyncMergeInProgressMarkers -RepositoryPath $Entry.Path
            if (-not $AfterMarkers.Resolved) {
                throw "could not verify operation state: $($AfterMarkers.Error)"
            }
            if (@($AfterMarkers.Markers).Count -gt 0) {
                throw "operation markers remain: $(@($AfterMarkers.Markers) -join ',')"
            }
            $Entry.VerifyOk = $true
            $RollbackReports += "$($Entry.Id).verify=ok"
        }
        catch {
            $RollbackErrors += "$($Entry.Id) verify: $($_.Exception.Message)"
            $RollbackReports += "$($Entry.Id).verify=failed"
        }
    }

    $Restored = @(@($Entries | Where-Object { [bool]$_.Touched -and [bool]$_.RefRestored -and [bool]$_.IndexRestored -and [bool]$_.WorktreeRestored -and [bool]$_.VerifyOk } | ForEach-Object { [string]$_.Id }))
    $TouchedEntries = @(@($Entries | Where-Object { [bool]$_.Touched }))
    $Incomplete = @(@($TouchedEntries | Where-Object { -not ([bool]$_.RefRestored -and [bool]$_.IndexRestored -and [bool]$_.WorktreeRestored -and [bool]$_.VerifyOk) } | ForEach-Object { [string]$_.Id }))
    $StateText = (@($Entries | ForEach-Object {
        "$($_.Id): touched=$([bool]$_.Touched) ref=$(if ([bool]$_.RefRestored) { 'restored' } else { 'failed' }) index=$(if ([bool]$_.IndexRestored) { 'restored' } else { 'failed' }) worktree=$(if ([bool]$_.WorktreeRestored) { 'restored' } else { 'failed' }) verify=$(if ([bool]$_.VerifyOk) { 'restored' } else { 'failed' }) inProgress=$(if ([bool]$_.AbortOk) { 'none' } else { 'unknown' })"
    }) -join '; ')
    $Rollout = if ($RollbackErrors.Count -eq 0) { 'Rollback completed.' } else { 'Rollback incomplete.' }
    $Text = $Rollout
    if ($Restored.Count -gt 0) {
        $Text += " Restored repositories: $($Restored -join ', ')."
    }
    elseif ($TouchedEntries.Count -eq 0) {
        $Text += ' No repositories were changed.'
    }
    if ($Incomplete.Count -gt 0) {
        $Text += " Incomplete repositories: $($Incomplete -join ', ')."
    }
    $Text += " Repositories: $StateText."
    $Text += " Metadata: $MetadataText."
    $Text += ' Backup refs were retained for inspection; restore any repository only with a separate owner-approved operation and never force.'
    if ($RollbackErrors.Count -gt 0) {
        $Text += " Errors: $($RollbackErrors -join '; ')."
    }
    return [pscustomobject]@{
        Text    = $Text
        Errors  = @($RollbackErrors)
        Reports = @($RollbackReports)
    }
}

function Invoke-DevKitSyncRebase {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Plan
    )

    Assert-DevKitSyncRebaseInteractive
    $ProjectRoot = [string]$Plan.ProjectRoot
    $Scope = [string]$Plan.Scope
    $RebaseOnto = [string]$Plan.RebaseOnto
    $PreviousCheckpoint = $Plan.Checkpoint
    $ActionLabel = 'Rebase'
    $OperationId = [guid]::NewGuid().ToString('N')
    $TransientRoot = Join-Path $ProjectRoot ('.devkit/sync/rebase-' + $OperationId)
    $BackupRefPrefix = 'refs/devkit-sync/backup/rebase-' + $OperationId
    $Lock = $null
    $Tracked = New-Object System.Collections.ArrayList
    $MetadataTracking = @{
        Commit       = ''
        RefUpdated   = $false
        Reverted     = $false
        RevertFailed = $false
        RevertError  = ''
    }
    $MetadataCreated = $null
    $BackupPromoted = $false
    $Phase = 'lock'

    try {
        $Lock = Enter-DevKitSyncOperationLock -ProjectRoot $ProjectRoot
        $Phase = 'revalidate'
        $LockedPlan = Get-DevKitSyncRebasePlan -ProjectRoot $ProjectRoot -Scope $Scope -RebaseOnto $RebaseOnto
        Assert-DevKitSyncRebasePlanUnchanged -InitialPlan $Plan -CurrentPlan $LockedPlan -Suffix 'No files were changed.'
        $Plan = $LockedPlan
        $PreviousCheckpoint = $LockedPlan.Checkpoint
        $Repositories = @($LockedPlan.Repositories)

        $Phase = 'prepare'
        $SyncRoot = Join-Path $ProjectRoot '.devkit/sync'
        $SyncItem = Get-Item -LiteralPath $SyncRoot -Force -ErrorAction SilentlyContinue
        if ($null -ne $SyncItem -and ((Test-DevKitIsLink -Item $SyncItem) -or -not $SyncItem.PSIsContainer)) {
            throw (New-DevKitExitException -ExitCode 4 -Message "Sync staging path must be a real directory, not a link or file: '$SyncRoot'.")
        }
        New-Item -ItemType Directory -Path $SyncRoot -Force | Out-Null
        if (Test-Path -LiteralPath $TransientRoot) {
            throw (New-DevKitExitException -ExitCode 4 -Message "Sync staging directory already exists: '$TransientRoot'.")
        }
        New-Item -ItemType Directory -Path $TransientRoot -Force | Out-Null
        $Entries = @()
        foreach ($Repository in $Repositories) {
            $RepoDir = Join-Path $TransientRoot ([string]$Repository.id)
            New-Item -ItemType Directory -Path $RepoDir -Force | Out-Null
            $IndexPath = Get-DevKitSyncCommitRepositoryIndexPath -Repository $Repository
            if (-not (Test-Path -LiteralPath $IndexPath -PathType Leaf)) {
                throw (New-DevKitExitException -ExitCode 4 -Message "Repository '$($Repository.id)' index is missing: '$IndexPath'.")
            }
            $SavedIndex = Join-Path $RepoDir 'index'
            Copy-Item -LiteralPath $IndexPath -Destination $SavedIndex -Force
            if ((Get-DevKitFileHash -Path $IndexPath) -ne (Get-DevKitFileHash -Path $SavedIndex)) {
                throw (New-DevKitExitException -ExitCode 4 -Message "Could not verify the saved index backup for repository '$($Repository.id)'.")
            }
            $Entry = [pscustomobject]@{
                Id               = [string]$Repository.id
                Path             = [string]$Repository.path
                Role             = [string]$Repository.role
                Kind             = [string]$Repository.kind
                Branch           = [string]$Repository.branch
                OriginalHead     = [string]$Repository.head
                OriginalTree     = [string]$Repository.tree
                Target           = [string]$Repository.target
                OldBase          = [string]$Repository.oldBase
                Count            = [int]$Repository.count
                IndexPath        = $IndexPath
                SavedIndex       = $SavedIndex
                NewHead          = ''
                Touched          = $false
                AbortOk          = $false
                RefRestored      = $false
                IndexRestored    = $false
                WorktreeRestored = $false
                VerifyOk         = $false
            }
            [void]$Tracked.Add($Entry)
            $Entries += $Entry
        }

        $Phase = 'apply'
        foreach ($Entry in $Entries) {
            $BranchResult = Invoke-DevKitScopedGit -RepositoryPath $Entry.Path -Arguments @('symbolic-ref', '--quiet', '--short', 'HEAD')
            $CurrentBranch = if ($BranchResult.ExitCode -eq 0) { ([string]$BranchResult.Output | Select-Object -Last 1).Trim() } else { '' }
            if ($CurrentBranch -ne $Entry.Branch) {
                throw (New-DevKitExitException -ExitCode 4 -Message "Repository '$($Entry.Id)' is attached to '$CurrentBranch' instead of '$($Entry.Branch)' before rebase.")
            }
            $HeadBefore = Invoke-DevKitScopedGit -RepositoryPath $Entry.Path -Arguments @('rev-parse', 'HEAD')
            $CurrentHeadBefore = if ($HeadBefore.ExitCode -eq 0) { ([string]$HeadBefore.Output | Select-Object -Last 1).Trim() } else { '' }
            if ($CurrentHeadBefore -ne $Entry.OriginalHead) {
                throw (New-DevKitExitException -ExitCode 4 -Message "Repository '$($Entry.Id)' HEAD changed to '$CurrentHeadBefore' before rebase.")
            }
            $BackupRef = $BackupRefPrefix + '/' + $Entry.Id
            $BackupWrite = Invoke-DevKitScopedGit -RepositoryPath $Entry.Path -Arguments @('update-ref', $BackupRef, $Entry.OriginalHead)
            if ($BackupWrite.ExitCode -ne 0) {
                throw (New-DevKitExitException -ExitCode 4 -Message "Could not write the rebase backup ref in repository '$($Entry.Id)'. $($BackupWrite.Output -join ' ')")
            }
            $BackupRead = Invoke-DevKitScopedGit -RepositoryPath $Entry.Path -Arguments @('rev-parse', '--verify', ($BackupRef + '^{commit}'))
            $BackupValue = if ($BackupRead.ExitCode -eq 0) { ([string]$BackupRead.Output | Select-Object -Last 1).Trim() } else { '' }
            if ($BackupValue -ne $Entry.OriginalHead) {
                throw (New-DevKitExitException -ExitCode 4 -Message "Could not verify the rebase backup ref in repository '$($Entry.Id)'.")
            }
            $Entry.Touched = $true
            # Rebase writes worktree files, so it runs with the repository's
            # configured core.autocrlf exactly like the user's own Git.
            $Result = Invoke-DevKitScopedGit -RepositoryPath $Entry.Path -UseConfiguredAutoCrLf -Arguments @('rebase', '--onto', $Entry.Target, $Entry.OldBase, $Entry.Branch)
            if ($Result.ExitCode -ne 0) {
                throw (New-DevKitExitException -ExitCode 4 -Message "Rebase failed in repository '$($Entry.Id)' onto '$($Entry.Target)'. $($Result.Output -join ' ')")
            }
            $HeadResult = Invoke-DevKitScopedGit -RepositoryPath $Entry.Path -Arguments @('rev-parse', 'HEAD')
            $NewHead = if ($HeadResult.ExitCode -eq 0) { ([string]$HeadResult.Output | Select-Object -Last 1).Trim() } else { '' }
            if ($NewHead -notmatch '^[0-9a-f]{40}$') {
                throw (New-DevKitExitException -ExitCode 4 -Message "Repository '$($Entry.Id)' did not resolve HEAD after rebase.")
            }
            $Entry.NewHead = $NewHead
            $BranchAfter = Invoke-DevKitScopedGit -RepositoryPath $Entry.Path -Arguments @('symbolic-ref', '--quiet', '--short', 'HEAD')
            $AfterBranch = if ($BranchAfter.ExitCode -eq 0) { ([string]$BranchAfter.Output | Select-Object -Last 1).Trim() } else { '' }
            if ($AfterBranch -ne $Entry.Branch) {
                throw (New-DevKitExitException -ExitCode 4 -Message "Repository '$($Entry.Id)' changed branch during rebase.")
            }
            $TrackedState = Get-DevKitSyncMergeTrackedState -RepositoryPath $Entry.Path -ErrorContext "Could not inspect tracked changes after rebase in repository '$($Entry.Id)'."
            if ($TrackedState.Dirty) {
                throw (New-DevKitExitException -ExitCode 4 -Message "Rebase left tracked changes in repository '$($Entry.Id)'.")
            }
            $MarkerInfo = Get-DevKitSyncMergeInProgressMarkers -RepositoryPath $Entry.Path
            if (-not $MarkerInfo.Resolved -or @($MarkerInfo.Markers).Count -gt 0) {
                $MarkerText = if ($MarkerInfo.Resolved) { @($MarkerInfo.Markers) -join ',' } else { $MarkerInfo.Error }
                throw (New-DevKitExitException -ExitCode 4 -Message "Rebase left an in-progress Git state in repository '$($Entry.Id)': $MarkerText.")
            }
        }

        $Phase = 'metadata'
        $PreMetadataCheckpoint = Get-DevKitSyncCheckpoint -ProjectRoot $ProjectRoot
        if ($null -eq $PreMetadataCheckpoint -or [string]$PreMetadataCheckpoint.commit -ne [string]$PreviousCheckpoint.commit) {
            throw (New-DevKitExitException -ExitCode 4 -Message 'Sync metadata changed before the rebase checkpoint was written.')
        }
        $After = Get-DevKitSyncWorkspace -ProjectRoot $ProjectRoot
        $AfterStatuses = @($After.Product) + @($After.Repositories) + @($After.DevKit)
        $AfterById = @{}
        foreach ($Status in $AfterStatuses) { $AfterById[[string]$Status.id] = $Status }
        $EntryById = @{}
        foreach ($Entry in $Entries) { $EntryById[[string]$Entry.Id] = $Entry }
        $InitialStatuses = @($Plan.Workspace.Product) + @($Plan.Workspace.Repositories) + @($Plan.Workspace.DevKit)
        if ([string]$After.InventoryHash -ne [string]$Plan.Workspace.InventoryHash) {
            throw (New-DevKitExitException -ExitCode 4 -Message 'Workspace private inventory changed during rebase.')
        }
        foreach ($Initial in $InitialStatuses) {
            $Id = [string]$Initial.id
            if (-not $AfterById.ContainsKey($Id)) {
                throw (New-DevKitExitException -ExitCode 4 -Message "Workspace repository '$Id' disappeared during rebase.")
            }
            $Current = $AfterById[$Id]
            if ([string]$Current.path -ne [string]$Initial.path -or
                [string]$Current.role -ne [string]$Initial.role -or
                [string]$Current.kind -ne [string]$Initial.kind) {
                throw (New-DevKitExitException -ExitCode 4 -Message "Repository '$Id' mapping changed during rebase.")
            }
            if ([bool]$Current.inProgress) {
                throw (New-DevKitExitException -ExitCode 4 -Message "Rebase left an in-progress Git operation in repository '$Id'.")
            }
            if (([string]$Current.kind) -in @('git', 'submodule')) {
                $TrackedState = Get-DevKitSyncMergeTrackedState -RepositoryPath ([string]$Current.path) -ErrorContext "Could not inspect tracked changes after rebase in repository '$Id'."
                if ($TrackedState.Dirty) {
                    throw (New-DevKitExitException -ExitCode 4 -Message "Rebase left tracked changes in repository '$Id'.")
                }
            }
            if ($EntryById.ContainsKey($Id)) {
                $Entry = $EntryById[$Id]
                if ([string]$Current.branch -ne $Entry.Branch -or [string]$Current.head -ne $Entry.NewHead) {
                    throw (New-DevKitExitException -ExitCode 4 -Message "Repository '$Id' is at '$($Current.branch)'/'$($Current.head)' instead of expected '$($Entry.Branch)'/'$($Entry.NewHead)' after rebase.")
                }
            }
            elseif (([string]$Current.kind) -in @('git', 'submodule') -and
                ([string]$Current.branch -ne [string]$Initial.branch -or [string]$Current.head -ne [string]$Initial.head)) {
                throw (New-DevKitExitException -ExitCode 4 -Message "Repository '$Id' changed during rebase.")
            }
        }
        $Records = @()
        foreach ($Entry in $Entries) {
            $Records += [pscustomobject][ordered]@{
                id       = [string]$Entry.Id
                previous = [string]$Entry.OriginalHead
                head     = [string]$Entry.NewHead
                source   = $RebaseOnto
            }
        }
        $MetadataCreated = New-DevKitSyncMetadataCommit -Workspace $After -Operation 'rebase' -Scope $Scope -Target $RebaseOnto -Affected $Records -Tracking $MetadataTracking
        $MetadataCommit = [string](Get-DevKitProperty -Object $MetadataCreated -Name 'commit' -Default '')
        if ([string]::IsNullOrWhiteSpace($MetadataCommit)) {
            throw 'Sync metadata commit did not return a checkpoint commit.'
        }
        $CurrentCheckpoint = Get-DevKitSyncCheckpoint -ProjectRoot $ProjectRoot
        if ($null -eq $CurrentCheckpoint -or [string]$CurrentCheckpoint.commit -ne $MetadataCommit) {
            throw 'Sync metadata changed concurrently after the rebase checkpoint write.'
        }
        if ([string]$MetadataCreated.operation -ne 'rebase' -or
            [string]$MetadataCreated.scope -ne $Scope -or
            [string]$MetadataCreated.target -ne $RebaseOnto) {
            throw 'Sync metadata checkpoint did not record the approved rebase, scope and target.'
        }
        foreach ($Entry in $Entries) {
            $BackupRef = $BackupRefPrefix + '/' + $Entry.Id
            $BackupDelete = Invoke-DevKitScopedGit -RepositoryPath $Entry.Path -Arguments @('update-ref', '-d', $BackupRef)
            if ($BackupDelete.ExitCode -ne 0) {
                throw (New-DevKitExitException -ExitCode 4 -Message "Could not remove the rebase backup ref in repository '$($Entry.Id)'. $($BackupDelete.Output -join ' ')")
            }
            $BackupGone = Invoke-DevKitScopedGit -RepositoryPath $Entry.Path -Arguments @('rev-parse', '--verify', '--quiet', ($BackupRef + '^{commit}'))
            if ($BackupGone.ExitCode -eq 0) {
                throw (New-DevKitExitException -ExitCode 4 -Message "The rebase backup ref still resolves in repository '$($Entry.Id)'.")
            }
            $global:LASTEXITCODE = 0
        }
        $FinalWorkspace = Get-DevKitSyncWorkspace -ProjectRoot $ProjectRoot
        $VerifiedState = Get-DevKitSyncState -Workspace $FinalWorkspace -Checkpoint $MetadataCreated
        if ($VerifiedState -notin @('paired', 'pin-drift')) {
            throw (New-DevKitExitException -ExitCode 4 -Message "Rebase verification failed: expected paired or pin-drift, got $VerifiedState.")
        }
        if (Test-Path -LiteralPath $TransientRoot) {
            Remove-DevKitTree -Path $TransientRoot
        }
        $BackupPromoted = $true

        Write-Host 'Rebase completed.'
        foreach ($Entry in $Entries) {
            Write-Host ("  {0}  {1}  {2} -> {3}" -f $Entry.Id, $Entry.Branch, $Entry.OriginalHead, $Entry.NewHead)
        }
        Write-Host "Metadata: $MetadataCommit"
        Write-Host "State: $VerifiedState"
        $global:LASTEXITCODE = 0
    }
    catch {
        $Original = $_.Exception.Message
        $Entries = @($Tracked)
        $AnyTouched = @($Entries | Where-Object { [bool]$_.Touched }).Count -gt 0
        $MetadataCommitValue = ''
        if ($null -ne $MetadataCreated) {
            $MetadataCommitValue = [string](Get-DevKitProperty -Object $MetadataCreated -Name 'commit' -Default '')
        }
        elseif ($MetadataTracking.ContainsKey('Commit') -and -not [string]::IsNullOrWhiteSpace([string]$MetadataTracking['Commit'])) {
            $MetadataCommitValue = [string]$MetadataTracking['Commit']
        }
        $MetadataTouched = (-not [string]::IsNullOrWhiteSpace($MetadataCommitValue)) -or
            [bool]$MetadataTracking['RefUpdated'] -or [bool]$MetadataTracking['Reverted'] -or [bool]$MetadataTracking['RevertFailed']
        if (-not $AnyTouched -and -not $MetadataTouched) {
            $Suffix = if ($Phase -in @('lock', 'revalidate')) { 'No files were changed.' } else { 'No repositories were changed.' }
            if ($Original -match '(No files were changed\.|No repositories were changed\.)$') {
                throw
            }
            throw (New-DevKitExitException -ExitCode 4 -Message "Rebase failed: $Original $Suffix")
        }
        $Rollback = Invoke-DevKitSyncRebaseRollback `
            -ProjectRoot $ProjectRoot `
            -Entries $Entries `
            -BackupRefPrefix $BackupRefPrefix `
            -MetadataCreated $MetadataCreated `
            -PreviousCheckpoint $PreviousCheckpoint
        $RollbackIncomplete = [bool]($Rollback.Errors.Count -gt 0)
        # Merge promotes its transient staging into a retained backup; rebase
        # keeps nothing once rollback succeeds and retains the staging only
        # when the rollback itself was incomplete.
        $BackupPromoted = $RollbackIncomplete
        $RetainedText = ''
        if ($RollbackIncomplete -and (Test-Path -LiteralPath $TransientRoot)) {
            $RetainedText = " Retained staging: $TransientRoot."
        }
        throw (New-DevKitExitException -ExitCode 4 -Message "Rebase failed: $Original $($Rollback.Text)$RetainedText")
    }
    finally {
        if (-not $BackupPromoted -and (Test-Path -LiteralPath $TransientRoot)) {
            Remove-DevKitTree -Path $TransientRoot
        }
        if ($null -ne $Lock) {
            $Lock.Stream.Dispose()
            if (Test-Path -LiteralPath $Lock.Path) {
                [System.IO.File]::Delete($Lock.Path)
            }
        }
    }
}
