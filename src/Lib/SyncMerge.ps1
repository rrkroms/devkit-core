Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Get-DevKitSyncMergeActionName {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][ValidateSet('merge', 'cherry-pick')][string]$Action)

    if ($Action -eq 'cherry-pick') { return 'Cherry-pick' }
    return 'Merge'
}

function ConvertTo-DevKitSyncMergeChildCommits {
    [CmdletBinding()]
    param([AllowEmptyCollection()][string[]]$ChildCommit = @())

    $Entries = @()
    $Seen = @{}
    foreach ($Raw in @($ChildCommit)) {
        if ($null -eq $Raw) { continue }
        foreach ($Part in @(([string]$Raw) -split ',')) {
            $Text = ([string]$Part).Trim()
            if ([string]::IsNullOrWhiteSpace($Text)) { continue }
            $Split = $Text.IndexOf('=')
            if ($Split -le 0 -or $Split -ne $Text.LastIndexOf('=')) {
                throw "Child commits must use <id>=<40-character commit id>: '$Text'."
            }
            $Id = $Text.Substring(0, $Split)
            $Commit = $Text.Substring($Split + 1)
            if ([string]::IsNullOrWhiteSpace($Id) -or $Commit -notmatch '^[0-9a-fA-F]{40}$') {
                throw "Child commits must use <id>=<40-character commit id>: '$Text'."
            }
            if ($Seen.ContainsKey($Id)) {
                throw (New-DevKitExitException -ExitCode 4 -Message "Child commits contain duplicate repository id '$Id'.")
            }
            $Seen[$Id] = $true
            $Entries += [pscustomobject]@{
                id     = $Id
                commit = $Commit.ToLowerInvariant()
            }
        }
    }
    return @($Entries)
}

function Get-DevKitSyncMergeTrackedState {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$RepositoryPath,
        [Parameter(Mandatory = $true)][string]$ErrorContext
    )

    # Merge and cherry-pick results can move a configured child HEAD away from
    # the root gitlink. That pin drift is reported separately by workspace state;
    # this check only detects staged or unstaged non-submodule tracked content.
    $StatusResult = Invoke-DevKitScopedGit -RepositoryPath $RepositoryPath -UseConfiguredAutoCrLf -Arguments @('status', '--porcelain', '--untracked-files=no', '--ignore-submodules=all')
    if ($StatusResult.ExitCode -ne 0) {
        throw "$ErrorContext $($StatusResult.Output -join ' ')"
    }
    $Staged = $false
    $Unstaged = $false
    foreach ($StatusLine in @($StatusResult.Output)) {
        $Text = [string]$StatusLine
        if ($Text.Length -lt 2) { continue }
        if ($Text.Substring(0, 1) -notin @(' ', '?')) { $Staged = $true }
        if ($Text.Substring(1, 1) -notin @(' ', '?')) { $Unstaged = $true }
        if ($Staged -and $Unstaged) { break }
    }
    return [pscustomobject]@{
        Staged   = $Staged
        Unstaged = $Unstaged
        Dirty    = ($Staged -or $Unstaged)
    }
}

function Get-DevKitSyncMergeInProgressMarkers {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$RepositoryPath)

    $Result = Invoke-DevKitScopedGit -RepositoryPath $RepositoryPath -Arguments @('rev-parse', '--git-dir')
    if ($Result.ExitCode -ne 0) {
        return [pscustomobject]@{ Resolved = $false; Markers = @(); Error = ($Result.Output -join ' ') }
    }
    $GitDir = ([string]$Result.Output | Select-Object -Last 1).Trim()
    if (-not [System.IO.Path]::IsPathRooted($GitDir)) {
        $GitDir = Join-Path $RepositoryPath $GitDir
    }
    $Markers = @()
    foreach ($Name in @('MERGE_HEAD', 'CHERRY_PICK_HEAD', 'REVERT_HEAD', 'rebase-merge', 'rebase-apply')) {
        if (Test-Path -LiteralPath (Join-Path $GitDir $Name)) {
            $Markers += $Name
        }
    }
    return [pscustomobject]@{ Resolved = $true; Markers = @($Markers); Error = '' }
}

function Assert-DevKitSyncMergeSourceCommit {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Repository,
        [Parameter(Mandatory = $true)][string]$Source,
        [Parameter(Mandatory = $true)][string]$ActionLabel,
        [AllowEmptyCollection()][string[]]$AllowedSourceRefs = @()
    )

    $Normalized = $Source.ToLowerInvariant()
    $Resolve = Invoke-DevKitScopedGit -RepositoryPath $Repository.path -Arguments @('rev-parse', '--verify', ($Normalized + '^{commit}'))
    if ($Resolve.ExitCode -ne 0) {
        throw (New-DevKitExitException -ExitCode 4 -Message "$ActionLabel source commit is not available locally in repository '$($Repository.id)': '$Normalized'.")
    }
    $Resolved = ([string]$Resolve.Output | Select-Object -Last 1).Trim()
    if ($Resolved -ne $Normalized) {
        throw (New-DevKitExitException -ExitCode 4 -Message "$ActionLabel source commit does not resolve to the requested commit in repository '$($Repository.id)': '$Normalized'.")
    }
    $Ancestor = Invoke-DevKitScopedGit -RepositoryPath $Repository.path -Arguments @('merge-base', '--is-ancestor', $Normalized, [string]$Repository.head)
    if ($Ancestor.ExitCode -eq 0) {
        return $Normalized
    }
    if ($Ancestor.ExitCode -ne 1) {
        throw "$ActionLabel could not verify source ancestry for repository '$($Repository.id)'. $($Ancestor.Output -join ' ')"
    }
    $Refs = Invoke-DevKitScopedGit -RepositoryPath $Repository.path -Arguments @('for-each-ref', '--contains', $Normalized, '--count=1', '--format=%(refname)', 'refs/heads', 'refs/tags')
    if ($Refs.ExitCode -ne 0) {
        throw "$ActionLabel could not inspect local refs for repository '$($Repository.id)'. $($Refs.Output -join ' ')"
    }
    $RefName = ''
    foreach ($Line in @($Refs.Output)) {
        $Candidate = ([string]$Line).Trim()
        if (-not [string]::IsNullOrWhiteSpace($Candidate)) {
            $RefName = $Candidate
            break
        }
    }
    if (-not [string]::IsNullOrWhiteSpace($RefName)) {
        return $Normalized
    }
    foreach ($AllowedRef in @($AllowedSourceRefs)) {
        if ([string]::IsNullOrWhiteSpace([string]$AllowedRef)) { continue }
        $AllowedResolve = Invoke-DevKitScopedGit -RepositoryPath $Repository.path -Arguments @('rev-parse', '--verify', (([string]$AllowedRef) + '^{commit}'))
        if ($AllowedResolve.ExitCode -ne 0) { continue }
        $AllowedCommit = ([string]$AllowedResolve.Output | Select-Object -Last 1).Trim()
        $AllowedAncestor = Invoke-DevKitScopedGit -RepositoryPath $Repository.path -Arguments @('merge-base', '--is-ancestor', $Normalized, $AllowedCommit)
        if ($AllowedAncestor.ExitCode -eq 0) {
            return $Normalized
        }
        if ($AllowedAncestor.ExitCode -ne 1) {
            throw "$ActionLabel could not verify allowed source reachability for repository '$($Repository.id)'. $($AllowedAncestor.Output -join ' ')"
        }
    }
    throw (New-DevKitExitException -ExitCode 4 -Message "$ActionLabel source commit '$Normalized' is not an ancestor of repository '$($Repository.id)' HEAD and is not reachable from a local branch or tag.")
}

function Get-DevKitSyncMergeCheckpointAffectedIds {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Checkpoint,
        [Parameter(Mandatory = $true)]$Workspace,
        [Parameter(Mandatory = $true)][string]$ActionLabel,
        [Parameter(Mandatory = $true)][string]$Scope
    )

    $Operation = [string](Get-DevKitProperty -Object $Checkpoint -Name 'operation' -Default '')
    $AffectedProperty = $Checkpoint.PSObject.Properties['affected']
    $CommitProperty = $Checkpoint.PSObject.Properties['commits']
    $AffectedRecords = @()
    if ($null -ne $AffectedProperty -and $null -ne $AffectedProperty.Value) {
        $AffectedRecords = @($AffectedProperty.Value | Where-Object { $null -ne $_ })
    }
    $CommitRecords = @()
    if ($null -ne $CommitProperty -and $null -ne $CommitProperty.Value) {
        $CommitRecords = @($CommitProperty.Value | Where-Object { $null -ne $_ })
    }
    $HasAffected = $AffectedRecords.Count -gt 0
    $HasCommits = $CommitRecords.Count -gt 0
    if ($HasAffected -and $HasCommits) {
        throw (New-DevKitExitException -ExitCode 4 -Message "$ActionLabel refuses ambiguous repository linkage: latest checkpoint records both affected and commits lists.")
    }
    if ($HasAffected -and $Operation -notin @('merge', 'cherry-pick', 'rebase')) {
        throw (New-DevKitExitException -ExitCode 4 -Message "$ActionLabel refuses ambiguous repository linkage: latest checkpoint operation '$Operation' records an affected list.")
    }
    if ($HasCommits -and $Operation -ne 'commit') {
        throw (New-DevKitExitException -ExitCode 4 -Message "$ActionLabel refuses ambiguous repository linkage: latest checkpoint operation '$Operation' records a commits list.")
    }
    if (-not $HasAffected -and -not $HasCommits) {
        throw (New-DevKitExitException -ExitCode 4 -Message "$ActionLabel refuses scope ${Scope}: latest checkpoint operation '$Operation' records no affected repositories (missing linkage).")
    }

    $Known = @{}
    foreach ($Status in @($Workspace.Product) + @($Workspace.Repositories) + @($Workspace.DevKit)) {
        $Known[[string]$Status.id] = $true
    }
    $Records = if ($HasAffected) { $AffectedRecords } else { $CommitRecords }
    $Ids = @()
    foreach ($Record in $Records) {
        $Id = [string](Get-DevKitProperty -Object $Record -Name 'id' -Default '')
        if ([string]::IsNullOrWhiteSpace($Id)) {
            throw (New-DevKitExitException -ExitCode 4 -Message "$ActionLabel refuses ambiguous repository linkage in the latest checkpoint.")
        }
        if (-not $Known.ContainsKey($Id)) {
            throw (New-DevKitExitException -ExitCode 4 -Message "$ActionLabel refuses ambiguous repository linkage: latest checkpoint names unknown repository '$Id'.")
        }
        $Ids += $Id
    }
    if ($Ids.Count -eq 0 -or @($Ids | Sort-Object -Unique).Count -ne $Ids.Count) {
        throw (New-DevKitExitException -ExitCode 4 -Message "$ActionLabel refuses ambiguous repository linkage in the latest checkpoint.")
    }
    return @($Ids)
}

function Get-DevKitSyncMergePlan {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [Parameter(Mandatory = $true)][ValidateSet('merge', 'cherry-pick')][string]$SyncAction,
        [Parameter(Mandatory = $true)][ValidateSet('product', 'devkit', 'workspace')][string]$Scope,
        [AllowEmptyString()][string]$ProductCommit = '',
        [AllowEmptyString()][string]$DevkitCommit = '',
        [AllowEmptyCollection()][string[]]$ChildCommit = @(),
        [hashtable]$AllowedSourceRefs = @{}
    )

    $ActionLabel = Get-DevKitSyncMergeActionName -Action $SyncAction
    $ChildRaw = @($ChildCommit | Where-Object { $null -ne $_ } | ForEach-Object { [string]$_ } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    if ($Scope -eq 'product') {
        if ([string]::IsNullOrWhiteSpace($ProductCommit)) { throw "$ActionLabel scope product requires -ProductCommit." }
        if (-not [string]::IsNullOrWhiteSpace($DevkitCommit)) { throw "$ActionLabel scope product does not accept -DevkitCommit." }
        if ($ChildRaw.Count -gt 0) { throw "$ActionLabel scope product does not accept -ChildCommit." }
    }
    elseif ($Scope -eq 'devkit') {
        if ([string]::IsNullOrWhiteSpace($DevkitCommit)) { throw "$ActionLabel scope devkit requires -DevkitCommit." }
        if (-not [string]::IsNullOrWhiteSpace($ProductCommit)) { throw "$ActionLabel scope devkit does not accept -ProductCommit." }
        if ($ChildRaw.Count -gt 0) { throw "$ActionLabel scope devkit does not accept -ChildCommit." }
    }
    else {
        if ([string]::IsNullOrWhiteSpace($ProductCommit)) { throw "$ActionLabel scope workspace requires -ProductCommit." }
        if ([string]::IsNullOrWhiteSpace($DevkitCommit)) { throw "$ActionLabel scope workspace requires -DevkitCommit." }
    }
    if (-not [string]::IsNullOrWhiteSpace($ProductCommit) -and $ProductCommit -notmatch '^[0-9a-fA-F]{40}$') {
        throw "$ActionLabel -ProductCommit must be a full 40-character commit id."
    }
    if (-not [string]::IsNullOrWhiteSpace($DevkitCommit) -and $DevkitCommit -notmatch '^[0-9a-fA-F]{40}$') {
        throw "$ActionLabel -DevkitCommit must be a full 40-character commit id."
    }
    if (-not [string]::IsNullOrWhiteSpace($ProductCommit)) { $ProductCommit = $ProductCommit.ToLowerInvariant() } else { $ProductCommit = '' }
    if (-not [string]::IsNullOrWhiteSpace($DevkitCommit)) { $DevkitCommit = $DevkitCommit.ToLowerInvariant() } else { $DevkitCommit = '' }
    $ParsedChildren = @()
    if ($Scope -eq 'workspace') {
        $ParsedChildren = @(ConvertTo-DevKitSyncMergeChildCommits -ChildCommit $ChildRaw)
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

    $ChildCommitById = @{}
    $SourceById = @{}
    if ($Scope -eq 'product') {
        if ($AffectedIds.Count -ne 1 -or $AffectedIds[0] -ne 'product') {
            throw (New-DevKitExitException -ExitCode 4 -Message "$ActionLabel scope product must match the affected repositories recorded by the latest checkpoint: $RecordedText.")
        }
        $SourceById['product'] = $ProductCommit
    }
    elseif ($Scope -eq 'devkit') {
        if ($AffectedIds.Count -ne 1 -or $AffectedIds[0] -ne 'devkit') {
            throw (New-DevKitExitException -ExitCode 4 -Message "$ActionLabel scope devkit must match the affected repositories recorded by the latest checkpoint: $RecordedText.")
        }
        $SourceById['devkit'] = $DevkitCommit
    }
    else {
        if ($AffectedIds -notcontains 'product' -or $AffectedIds -notcontains 'devkit') {
            throw (New-DevKitExitException -ExitCode 4 -Message "$ActionLabel scope workspace requires the latest checkpoint affected repositories to include product and devkit: $RecordedText.")
        }
        foreach ($ChildEntry in $ParsedChildren) {
            if ($ChildEntry.id -eq 'product' -or $ChildEntry.id -eq 'devkit' -or @($Workspace.Repositories | Where-Object { [string]$_.id -eq $ChildEntry.id }).Count -ne 1) {
                throw (New-DevKitExitException -ExitCode 4 -Message "$ActionLabel -ChildCommit must name a configured child repository; '$($ChildEntry.id)' is not one.")
            }
            if ($AffectedIds -notcontains $ChildEntry.id) {
                throw (New-DevKitExitException -ExitCode 4 -Message "$ActionLabel -ChildCommit '$($ChildEntry.id)' is not an affected repository recorded by the latest checkpoint.")
            }
            $ChildCommitById[$ChildEntry.id] = [string]$ChildEntry.commit
        }
        foreach ($Id in @($AffectedIds | Where-Object { $_ -ne 'product' -and $_ -ne 'devkit' })) {
            if (-not $ChildCommitById.ContainsKey([string]$Id)) {
                throw (New-DevKitExitException -ExitCode 4 -Message "$ActionLabel scope workspace requires -ChildCommit for checkpoint-affected child '$Id'.")
            }
            $SourceById[[string]$Id] = [string]$ChildCommitById[[string]$Id]
        }
        $SourceById['product'] = $ProductCommit
        $SourceById['devkit'] = $DevkitCommit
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
        $AllowedForRepo = @()
        if ($AllowedSourceRefs.ContainsKey([string]$Id)) { $AllowedForRepo = @($AllowedSourceRefs[[string]$Id]) }
        $Source = Assert-DevKitSyncMergeSourceCommit -Repository $Status -Source ([string]$SourceById[$Id]) -ActionLabel $ActionLabel -AllowedSourceRefs $AllowedForRepo
        $TreeResult = Invoke-DevKitScopedGit -RepositoryPath $Status.path -Arguments @('rev-parse', 'HEAD^{tree}')
        if ($TreeResult.ExitCode -ne 0) {
            throw (New-DevKitExitException -ExitCode 4 -Message "Could not resolve the HEAD tree for repository '$Id'. $($TreeResult.Output -join ' ')")
        }
        $Tree = ([string]$TreeResult.Output | Select-Object -Last 1).Trim()
        if ($Tree -notmatch '^[0-9a-f]{40}$') {
            throw (New-DevKitExitException -ExitCode 4 -Message "Git did not return a valid HEAD tree id for repository '$Id'.")
        }
        $Repositories += [pscustomobject]@{
            id     = [string]$Id
            path   = [string]$Status.path
            role   = [string]$Status.role
            kind   = [string]$Status.kind
            branch = [string]$Status.branch
            head   = [string]$Status.head
            pin    = [string]$Status.pin
            tree   = $Tree
            source = $Source
        }
    }
    if ($Repositories.Count -eq 0) {
        throw (New-DevKitExitException -ExitCode 4 -Message "$ActionLabel did not find any affected Git repositories.")
    }
    if ($Scope -eq 'workspace') {
        $Target = (@($Repositories | ForEach-Object { [string]$_.id + '=' + [string]$_.source }) -join ',')
    }
    else {
        $Target = [string]$Repositories[0].source
    }
    return [pscustomobject]@{
        ProjectRoot  = (Get-DevKitNormalizedPath -Path $ProjectRoot)
        Action       = $SyncAction
        Scope        = $Scope
        ProductCommit = $ProductCommit
        DevkitCommit = $DevkitCommit
        ChildCommits = @($ParsedChildren)
        Target       = $Target
        AllowedSourceRefs = $AllowedSourceRefs
        Workspace    = $Workspace
        Checkpoint   = $Checkpoint
        Repositories = @($Repositories)
    }
}

function Show-DevKitSyncMergePlan {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)]$Plan)

    Write-Host "Plan: $($Plan.Action)"
    Write-Host "Action: $($Plan.Action)"
    Write-Host "Scope: $($Plan.Scope)"
    if (-not [string]::IsNullOrWhiteSpace([string]$Plan.ProductCommit)) { Write-Host "ProductCommit: $($Plan.ProductCommit)" }
    if (-not [string]::IsNullOrWhiteSpace([string]$Plan.DevkitCommit)) { Write-Host "DevkitCommit: $($Plan.DevkitCommit)" }
    foreach ($Child in @($Plan.ChildCommits)) {
        Write-Host ("ChildCommit: {0}={1}" -f $Child.id, $Child.commit)
    }
    Write-Host "Target: $($Plan.Target)"
    Write-Host "Checkpoint: $($Plan.Checkpoint.commit)"
    Write-Host 'Repositories:'
    foreach ($Repository in @($Plan.Repositories)) {
        Write-Host ("  {0}  role={1} kind={2} branch={3} head={4} source={5}" -f $Repository.id, $Repository.role, $Repository.kind, $Repository.branch, $Repository.head, $Repository.source)
    }
    Write-Host ("Metadata: operation={0} scope={1} target={2}" -f $Plan.Action, $Plan.Scope, $Plan.Target)
    Write-Host 'No changes have been made. Rerun with -Approve to apply this plan.'
}

function Assert-DevKitSyncMergePlanUnchanged {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$InitialPlan,
        [Parameter(Mandatory = $true)]$CurrentPlan,
        [string]$Suffix = 'No files were changed.'
    )

    $ActionLabel = Get-DevKitSyncMergeActionName -Action ([string]$InitialPlan.Action)
    foreach ($Field in @('Action', 'Scope', 'ProductCommit', 'DevkitCommit', 'Target')) {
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
    $InitialAllowed = @()
    if ($null -ne $InitialPlan.PSObject.Properties['AllowedSourceRefs'] -and $null -ne $InitialPlan.AllowedSourceRefs) {
        foreach ($Key in @($InitialPlan.AllowedSourceRefs.Keys | Sort-Object)) {
            $InitialAllowed += ([string]$Key + '=' + (@($InitialPlan.AllowedSourceRefs[$Key]) -join ','))
        }
    }
    $CurrentAllowed = @()
    if ($null -ne $CurrentPlan.PSObject.Properties['AllowedSourceRefs'] -and $null -ne $CurrentPlan.AllowedSourceRefs) {
        foreach ($Key in @($CurrentPlan.AllowedSourceRefs.Keys | Sort-Object)) {
            $CurrentAllowed += ([string]$Key + '=' + (@($CurrentPlan.AllowedSourceRefs[$Key]) -join ','))
        }
    }
    if (($InitialAllowed -join ';') -ne ($CurrentAllowed -join ';')) {
        throw (New-DevKitExitException -ExitCode 4 -Message "$ActionLabel plan allowed source refs changed while acquiring the operation lock. $Suffix")
    }
    $InitialCommit = if ($null -eq $InitialPlan.Checkpoint) { '' } else { [string]$InitialPlan.Checkpoint.commit }
    $CurrentCommit = if ($null -eq $CurrentPlan.Checkpoint) { '' } else { [string]$CurrentPlan.Checkpoint.commit }
    if ($CurrentCommit -ne $InitialCommit) {
        throw (New-DevKitExitException -ExitCode 4 -Message "Sync metadata changed while acquiring the operation lock. $Suffix")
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
    $InitialIds = @($InitialPlan.Repositories | ForEach-Object { [string]$_.id })
    $CurrentIds = @($CurrentPlan.Repositories | ForEach-Object { [string]$_.id })
    if (($InitialIds -join ',') -ne ($CurrentIds -join ',')) {
        throw (New-DevKitExitException -ExitCode 4 -Message "$ActionLabel target repositories changed while acquiring the operation lock. $Suffix")
    }
    $CurrentRepositories = @{}
    foreach ($Repository in @($CurrentPlan.Repositories)) { $CurrentRepositories[[string]$Repository.id] = $Repository }
    foreach ($Initial in @($InitialPlan.Repositories)) {
        $Id = [string]$Initial.id
        $Current = $CurrentRepositories[$Id]
        foreach ($Field in @('path', 'role', 'kind', 'branch', 'head', 'pin', 'tree', 'source')) {
            $InitialValue = [string](Get-DevKitProperty -Object $Initial -Name $Field -Default '')
            $CurrentValue = [string](Get-DevKitProperty -Object $Current -Name $Field -Default '')
            if ($CurrentValue -ne $InitialValue) {
                throw (New-DevKitExitException -ExitCode 4 -Message "Repository '$Id' $Field changed from '$InitialValue' to '$CurrentValue' while acquiring the operation lock. $Suffix")
            }
        }
    }
}

function Get-DevKitSyncMergeFlagText {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][bool]$Touched,
        [Parameter(Mandatory = $true)][bool]$Restored
    )

    if (-not $Touched) { return 'not-needed' }
    if ($Restored) { return 'restored' }
    return 'failed'
}

function Get-DevKitSyncMergeEntryStateText {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)]$Entry)

    $Touched = [bool]$Entry.Touched
    $MarkerText = 'none'
    if ($Touched) {
        $MarkerInfo = Get-DevKitSyncMergeInProgressMarkers -RepositoryPath $Entry.Path
        if ($MarkerInfo.Resolved) {
            if (@($MarkerInfo.Markers).Count -gt 0) { $MarkerText = (@($MarkerInfo.Markers) -join ',') }
        }
        else {
            $MarkerText = 'unknown'
        }
    }
    $RefText = Get-DevKitSyncMergeFlagText -Touched $Touched -Restored ([bool]$Entry.RefRestored)
    $IndexText = Get-DevKitSyncMergeFlagText -Touched $Touched -Restored ([bool]$Entry.IndexRestored)
    $WorktreeText = Get-DevKitSyncMergeFlagText -Touched $Touched -Restored ([bool]$Entry.WorktreeRestored)
    $VerifyText = Get-DevKitSyncMergeFlagText -Touched $Touched -Restored ([bool]$Entry.VerifyOk)
    return ("{0}: touched={1} ref={2} index={3} worktree={4} verify={5} inProgress={6}" -f $Entry.Id, $Touched, $RefText, $IndexText, $WorktreeText, $VerifyText, $MarkerText)
}

function Invoke-DevKitSyncMergeRollback {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [Parameter(Mandatory = $true)][string]$Action,
        [Parameter(Mandatory = $true)][object[]]$Entries,
        [Parameter(Mandatory = $true)]$PreviousCheckpoint,
        [AllowNull()]$MetadataCreated,
        [Parameter(Mandatory = $true)][hashtable]$MetadataTracking,
        [Parameter(Mandatory = $true)][string]$Original,
        [Parameter(Mandatory = $true)][string]$TransientRoot,
        [Parameter(Mandatory = $true)][string]$BackupRoot,
        [Parameter(Mandatory = $true)]$InitialWorkspace
    )

    $ActionLabel = Get-DevKitSyncMergeActionName -Action $Action
    $RollbackErrors = @()
    $RollbackReports = @()

    foreach ($Entry in $Entries) {
        $MarkerInfo = Get-DevKitSyncMergeInProgressMarkers -RepositoryPath $Entry.Path
        if (-not $MarkerInfo.Resolved) {
            if ([bool]$Entry.Touched) {
                $RollbackErrors += "$($Entry.Id) state: $($MarkerInfo.Error)"
                $RollbackReports += "$($Entry.Id).state=failed: $($MarkerInfo.Error)"
            }
            continue
        }
        $Markers = @($MarkerInfo.Markers)
        if ($Markers.Count -eq 0) {
            $Entry.AbortOk = $true
            continue
        }
        if (-not [bool]$Entry.Touched) {
            $RollbackErrors += "$($Entry.Id) abort: unexpected in-progress markers ($($Markers -join ',')) in an untouched repository; refusing to alter concurrent state."
            $RollbackReports += "$($Entry.Id).abort=failed: unexpected markers"
            $Entry.AbortOk = $false
            continue
        }
        try {
            if ($Markers -contains 'MERGE_HEAD') {
                $Abort = Invoke-DevKitScopedGit -RepositoryPath $Entry.Path -UseConfiguredAutoCrLf -Arguments @('merge', '--abort')
                if ($Abort.ExitCode -ne 0) { throw "merge --abort failed: $($Abort.Output -join ' ')" }
            }
            if ($Markers -contains 'CHERRY_PICK_HEAD') {
                $Abort = Invoke-DevKitScopedGit -RepositoryPath $Entry.Path -UseConfiguredAutoCrLf -Arguments @('cherry-pick', '--abort')
                if ($Abort.ExitCode -ne 0) { throw "cherry-pick --abort failed: $($Abort.Output -join ' ')" }
            }
            $AfterMarkers = Get-DevKitSyncMergeInProgressMarkers -RepositoryPath $Entry.Path
            if (-not $AfterMarkers.Resolved) { throw "could not verify operation state: $($AfterMarkers.Error)" }
            if (@($AfterMarkers.Markers).Count -gt 0) {
                throw "operation markers remain: $(@($AfterMarkers.Markers) -join ',')"
            }
            $Entry.AbortOk = $true
            $RollbackReports += "$($Entry.Id).abort=done"
        }
        catch {
            $Entry.AbortOk = $false
            $RollbackErrors += "$($Entry.Id) abort: $($_.Exception.Message)"
            $RollbackReports += "$($Entry.Id).abort=failed: $($_.Exception.Message)"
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
        $RefOk = $false
        try {
            $BranchResult = Invoke-DevKitScopedGit -RepositoryPath $Entry.Path -Arguments @('symbolic-ref', '--quiet', '--short', 'HEAD')
            $CurrentBranch = if ($BranchResult.ExitCode -eq 0) { ([string]$BranchResult.Output | Select-Object -Last 1).Trim() } else { '' }
            if ($CurrentBranch -ne $Entry.Branch) {
                throw "Repository is attached to '$CurrentBranch' instead of '$($Entry.Branch)'; refusing to move it."
            }
            $HeadResult = Invoke-DevKitScopedGit -RepositoryPath $Entry.Path -Arguments @('rev-parse', 'HEAD')
            $CurrentHead = if ($HeadResult.ExitCode -eq 0) { ([string]$HeadResult.Output | Select-Object -Last 1).Trim() } else { '' }
            if ($CurrentHead -eq $Entry.OriginalHead) {
                $RefOk = $true
                $RollbackReports += "$($Entry.Id).ref=restored"
            }
            elseif (-not [string]::IsNullOrWhiteSpace([string]$Entry.NewHead) -and $CurrentHead -eq $Entry.NewHead) {
                $Reverse = Invoke-DevKitScopedGit -RepositoryPath $Entry.Path -Arguments @('update-ref', ('refs/heads/' + $Entry.Branch), $Entry.OriginalHead, $Entry.NewHead)
                if ($Reverse.ExitCode -ne 0) {
                    throw "Branch could not be reversed with an expected-new check. $($Reverse.Output -join ' ')"
                }
                $VerifyHead = Invoke-DevKitScopedGit -RepositoryPath $Entry.Path -Arguments @('rev-parse', 'HEAD')
                $ActualHead = if ($VerifyHead.ExitCode -eq 0) { ([string]$VerifyHead.Output | Select-Object -Last 1).Trim() } else { '' }
                if ($ActualHead -ne $Entry.OriginalHead) {
                    throw "Repository HEAD is '$ActualHead' instead of '$($Entry.OriginalHead)' after ref restore."
                }
                $RefOk = $true
                $RollbackReports += "$($Entry.Id).ref=restored"
            }
            else {
                throw "HEAD '$CurrentHead' is neither the original '$($Entry.OriginalHead)' nor the completed '$($Entry.NewHead)'; refusing to overwrite a concurrent change."
            }
        }
        catch {
            $Entry.RefRestored = $false
            $RollbackErrors += "$($Entry.Id) ref: $($_.Exception.Message)"
            $RollbackReports += "$($Entry.Id).ref=failed: $($_.Exception.Message)"
        }
        if ($RefOk) { $Entry.RefRestored = $true }
        if (-not [bool]$Entry.RefRestored) {
            $Entry.IndexRestored = $false
            $Entry.WorktreeRestored = $false
            $Entry.VerifyOk = $false
            $RollbackReports += "$($Entry.Id).index=skipped;worktree=skipped;verify=skipped (ref not restored)"
            continue
        }

        $WorktreeOk = $false
        try {
            # Restore smudges with the repository's configured core.autocrlf so
            # the worktree keeps the line endings the user's own Git writes.
            $Restore = Invoke-DevKitScopedGit -RepositoryPath $Entry.Path -UseConfiguredAutoCrLf -Arguments @('read-tree', '--reset', '-u', $Entry.OriginalTree)
            if ($Restore.ExitCode -ne 0) {
                throw "Tracked worktree content could not be restored. $($Restore.Output -join ' ')"
            }
            $WorktreeOk = $true
            $RollbackReports += "$($Entry.Id).worktree=restored"
        }
        catch {
            $Entry.WorktreeRestored = $false
            $RollbackErrors += "$($Entry.Id) worktree: $($_.Exception.Message)"
            $RollbackReports += "$($Entry.Id).worktree=failed: $($_.Exception.Message)"
        }
        if ($WorktreeOk) { $Entry.WorktreeRestored = $true }

        $IndexOk = $false
        try {
            if (-not (Test-Path -LiteralPath $Entry.SavedIndex -PathType Leaf)) {
                throw 'Saved index backup is missing.'
            }
            Copy-Item -LiteralPath $Entry.SavedIndex -Destination $Entry.IndexPath -Force
            if ((Get-DevKitFileHash -Path $Entry.IndexPath) -ne (Get-DevKitFileHash -Path $Entry.SavedIndex)) {
                throw 'Restored index hash differs from saved index backup.'
            }
            $IndexOk = $true
            $RollbackReports += "$($Entry.Id).index=restored"
        }
        catch {
            $Entry.IndexRestored = $false
            $RollbackErrors += "$($Entry.Id) index: $($_.Exception.Message)"
            $RollbackReports += "$($Entry.Id).index=failed: $($_.Exception.Message)"
        }
        if ($IndexOk) { $Entry.IndexRestored = $true }

        if ([bool]$Entry.RefRestored -and [bool]$Entry.IndexRestored -and [bool]$Entry.WorktreeRestored) {
            try {
                $BranchResult = Invoke-DevKitScopedGit -RepositoryPath $Entry.Path -Arguments @('symbolic-ref', '--quiet', '--short', 'HEAD')
                $CurrentBranch = if ($BranchResult.ExitCode -eq 0) { ([string]$BranchResult.Output | Select-Object -Last 1).Trim() } else { '' }
                if ($CurrentBranch -ne $Entry.Branch) {
                    throw "Repository is attached to '$CurrentBranch' instead of '$($Entry.Branch)' after rollback."
                }
                $HeadResult = Invoke-DevKitScopedGit -RepositoryPath $Entry.Path -Arguments @('rev-parse', 'HEAD')
                $CurrentHead = if ($HeadResult.ExitCode -eq 0) { ([string]$HeadResult.Output | Select-Object -Last 1).Trim() } else { '' }
                if ($CurrentHead -ne $Entry.OriginalHead) {
                    throw "Repository HEAD is '$CurrentHead' instead of '$($Entry.OriginalHead)' after rollback."
                }
                $TrackedState = Get-DevKitSyncMergeTrackedState -RepositoryPath $Entry.Path -ErrorContext "Repository '$($Entry.Id)' tracked state could not be verified during rollback."
                if ($TrackedState.Dirty) {
                    throw 'Tracked worktree still has changes after rollback.'
                }
                $MarkerInfo = Get-DevKitSyncMergeInProgressMarkers -RepositoryPath $Entry.Path
                if (-not $MarkerInfo.Resolved -or @($MarkerInfo.Markers).Count -gt 0) {
                    $MarkerText = if ($MarkerInfo.Resolved) { @($MarkerInfo.Markers) -join ',' } else { 'unknown' }
                    throw "Git operation state remains after rollback: $MarkerText."
                }
                $Entry.VerifyOk = $true
                $RollbackReports += "$($Entry.Id).verify=restored"
            }
            catch {
                $Entry.VerifyOk = $false
                $RollbackErrors += "$($Entry.Id) verify: $($_.Exception.Message)"
                $RollbackReports += "$($Entry.Id).verify=failed: $($_.Exception.Message)"
            }
        }
    }

    $MetadataState = 'unchanged'
    $PreviousRef = [string](Get-DevKitProperty -Object $PreviousCheckpoint -Name 'commit' -Default '')
    $MetadataCommit = ''
    if ($null -ne $MetadataCreated) {
        $MetadataCommit = [string](Get-DevKitProperty -Object $MetadataCreated -Name 'commit' -Default '')
    }
    if ([string]::IsNullOrWhiteSpace($MetadataCommit) -and $MetadataTracking.ContainsKey('Commit')) {
        $MetadataCommit = [string]$MetadataTracking['Commit']
    }
    $MetadataRefUpdatedFlag = $MetadataTracking.ContainsKey('RefUpdated') -and [bool]$MetadataTracking['RefUpdated']
    $MetadataAlreadyReverted = $MetadataTracking.ContainsKey('Reverted') -and [bool]$MetadataTracking['Reverted']
    $MetadataRevertFailed = $MetadataTracking.ContainsKey('RevertFailed') -and [bool]$MetadataTracking['RevertFailed']
    $MetadataRevertError = if ($MetadataTracking.ContainsKey('RevertError')) { [string]$MetadataTracking['RevertError'] } else { '' }
    $MetadataRefUpdated = ($null -ne $MetadataCreated) -or $MetadataRefUpdatedFlag
    if ($MetadataRefUpdated -and $MetadataAlreadyReverted) {
        $MetadataState = 'restored'
        $RollbackReports += 'metadata=restored'
    }
    elseif ($MetadataRefUpdated -and -not [string]::IsNullOrWhiteSpace($MetadataCommit)) {
        try {
            $MetadataPath = Join-Path $ProjectRoot '.devkit'
            if (-not [string]::IsNullOrWhiteSpace($PreviousRef)) {
                $Revert = Invoke-DevKitScopedGit -RepositoryPath $MetadataPath -Arguments @('update-ref', 'refs/devkit-sync/state', $PreviousRef, $MetadataCommit)
            }
            else {
                $Revert = Invoke-DevKitScopedGit -RepositoryPath $MetadataPath -Arguments @('update-ref', '-d', 'refs/devkit-sync/state', $MetadataCommit)
            }
            if ($Revert.ExitCode -ne 0) { throw ($Revert.Output -join ' ') }
            $CheckResult = Invoke-DevKitScopedGit -RepositoryPath $MetadataPath -Arguments @('rev-parse', '--verify', 'refs/devkit-sync/state')
            if ([string]::IsNullOrWhiteSpace($PreviousRef)) {
                if ($CheckResult.ExitCode -eq 0) {
                    throw "Metadata ref still exists after rollback: $(([string]$CheckResult.Output | Select-Object -Last 1).Trim())."
                }
            }
            else {
                if ($CheckResult.ExitCode -ne 0) {
                    throw "Metadata ref could not be resolved after rollback. $($CheckResult.Output -join ' ')"
                }
                $CurrentMetadata = ([string]$CheckResult.Output | Select-Object -Last 1).Trim()
                if ($CurrentMetadata -ne $PreviousRef) {
                    throw "Metadata ref is '$CurrentMetadata' instead of '$PreviousRef' after rollback."
                }
            }
            $global:LASTEXITCODE = 0
            $MetadataState = 'restored'
            $RollbackReports += 'metadata=restored'
        }
        catch {
            $RevertError = [string]$_.Exception.Message
            $MetadataState = "failed: $RevertError"
            $RollbackErrors += "metadata: $RevertError"
            $RollbackReports += "metadata=failed: $RevertError"
        }
    }
    else {
        if ($MetadataRevertFailed) {
            $RevertError = if ([string]::IsNullOrWhiteSpace($MetadataRevertError)) { 'metadata ref revert failed' } else { $MetadataRevertError }
            $MetadataState = "failed: $RevertError"
            $RollbackErrors += "metadata: $RevertError"
            $RollbackReports += "metadata=failed: $RevertError"
        }
        else {
            $MetadataState = 'unchanged'
            $RollbackReports += 'metadata=unchanged'
        }
    }

    try {
        $RestoredWorkspace = Get-DevKitSyncWorkspace -ProjectRoot $ProjectRoot
        $InitialStatuses = @($InitialWorkspace.Product) + @($InitialWorkspace.Repositories) + @($InitialWorkspace.DevKit)
        $RestoredStatuses = @($RestoredWorkspace.Product) + @($RestoredWorkspace.Repositories) + @($RestoredWorkspace.DevKit)
        if ($RestoredStatuses.Count -ne $InitialStatuses.Count) {
            throw "workspace repository count is $($RestoredStatuses.Count) instead of $($InitialStatuses.Count)."
        }
        $RestoredById = @{}
        foreach ($Status in $RestoredStatuses) {
            $StatusId = [string]$Status.id
            if ($RestoredById.ContainsKey($StatusId)) { throw "workspace contains duplicate repository id '$StatusId'." }
            $RestoredById[$StatusId] = $Status
        }
        foreach ($Initial in $InitialStatuses) {
            $StatusId = [string]$Initial.id
            if (-not $RestoredById.ContainsKey($StatusId)) { throw "workspace repository '$StatusId' is missing." }
            $Current = $RestoredById[$StatusId]
            foreach ($Field in @('path', 'role', 'kind', 'branch', 'head', 'pin')) {
                $InitialValue = [string](Get-DevKitProperty -Object $Initial -Name $Field -Default '')
                $CurrentValue = [string](Get-DevKitProperty -Object $Current -Name $Field -Default '')
                if ($CurrentValue -ne $InitialValue) {
                    throw "repository '$StatusId' $Field is '$CurrentValue' instead of '$InitialValue'."
                }
            }
            if ([bool]$Current.inProgress) {
                throw "repository '$StatusId' still has an in-progress Git operation."
            }
            if ([bool]$Current.dirty -or [bool]$Current.staged -or [bool]$Current.unstaged) {
                throw "repository '$StatusId' still has tracked changes."
            }
        }
        if ([string]$RestoredWorkspace.InventoryHash -ne [string]$InitialWorkspace.InventoryHash) {
            throw 'workspace private inventory hash changed during rollback.'
        }
        $RollbackReports += 'workspace=restored'
    }
    catch {
        $WorkspaceError = [string]$_.Exception.Message
        $RollbackErrors += "workspace: $WorkspaceError"
        $RollbackReports += "workspace=failed: $WorkspaceError"
    }

    $RestoredIds = @()
    $UntouchedIds = @()
    foreach ($Entry in $Entries) {
        if (-not [bool]$Entry.Touched) {
            $UntouchedIds += [string]$Entry.Id
            continue
        }
        if ([bool]$Entry.RefRestored -and [bool]$Entry.IndexRestored -and [bool]$Entry.WorktreeRestored -and [bool]$Entry.VerifyOk) {
            $RestoredIds += [string]$Entry.Id
        }
        else {
            $RollbackErrors += "$($Entry.Id): rollback incomplete (refRestored=$([bool]$Entry.RefRestored) indexRestored=$([bool]$Entry.IndexRestored) worktreeRestored=$([bool]$Entry.WorktreeRestored) verified=$([bool]$Entry.VerifyOk))"
        }
    }
    $Details = @()
    foreach ($Entry in $Entries) {
        $Details += (Get-DevKitSyncMergeEntryStateText -Entry $Entry)
    }
    $DetailsText = ($Details -join '; ')
    $AffectedIds = @($Entries | ForEach-Object { [string]$_.Id })

    if ($RollbackErrors.Count -eq 0) {
        if (Test-Path -LiteralPath $TransientRoot) {
            Remove-DevKitTree -Path $TransientRoot
        }
        $UntouchedText = if ($UntouchedIds.Count -gt 0) { " Untouched repositories: $($UntouchedIds -join ', ')." } else { '' }
        if ($RestoredIds.Count -gt 0) {
            $RollbackText = "Rollback completed. Restored repositories: $($RestoredIds -join ', ').$UntouchedText Repositories: $DetailsText. Metadata: $MetadataState."
        }
        else {
            $RollbackText = "Rollback completed. No repository refs, indexes or worktrees needed restoration.$UntouchedText Repositories: $DetailsText. Metadata: $MetadataState."
        }
        return [pscustomobject]@{
            Text           = $RollbackText
            BackupPromoted = $false
        }
    }

    $BackupRootCreated = $false
    try {
        $BackupsParent = Split-Path -Parent $BackupRoot
        New-Item -ItemType Directory -Path $BackupsParent -Force | Out-Null
        if (Test-Path -LiteralPath $TransientRoot) {
            Move-Item -LiteralPath $TransientRoot -Destination $BackupRoot -Force
        }
        else {
            New-Item -ItemType Directory -Path $BackupRoot -Force | Out-Null
        }
        $BackupRootCreated = $true
    }
    catch {
        $RollbackErrors += "backup: $($_.Exception.Message)"
        $RollbackReports += "backup=failed: $($_.Exception.Message)"
    }
    $ReportLines = @(
        "Original error: $Original"
        "Action: $Action"
        "Affected repositories: $($AffectedIds -join ', ')"
        "Repositories: $DetailsText"
        "Metadata: $MetadataState"
        "Records: $($RollbackReports -join '; ')"
        "Errors: $($RollbackErrors -join '; ')"
        "Retained backup: $BackupRoot"
    )
    try {
        if ($BackupRootCreated) {
            Write-DevKitTextFile -Path (Join-Path $BackupRoot 'rollback.txt') -Content ((($ReportLines -join [Environment]::NewLine)) + [Environment]::NewLine)
        }
    }
    catch {
        $RollbackErrors += "rollback report: $($_.Exception.Message)"
    }
    $RollbackText = "Rollback incomplete. Affected repositories: $($AffectedIds -join ', '). Repositories: $DetailsText. Metadata: $MetadataState. Errors: $($RollbackErrors -join '; '). Retained backup: $BackupRoot."
    return [pscustomobject]@{
        Text           = $RollbackText
        BackupPromoted = $true
    }
}

function Invoke-DevKitSyncMerge {
    [CmdletBinding(DefaultParameterSetName = 'Plan')]
    param(
        [Parameter(Mandatory = $true, ParameterSetName = 'Plan')]$Plan,
        [Parameter(Mandatory = $true, ParameterSetName = 'Direct')][string]$ProjectRoot,
        [Parameter(Mandatory = $true, ParameterSetName = 'Direct')][ValidateSet('merge', 'cherry-pick')][string]$SyncAction,
        [Parameter(Mandatory = $true, ParameterSetName = 'Direct')][ValidateSet('product', 'devkit', 'workspace')][string]$Scope,
        [AllowEmptyString()][string]$ProductCommit = '',
        [AllowEmptyString()][string]$DevkitCommit = '',
        [AllowEmptyCollection()][string[]]$ChildCommit = @(),
        [hashtable]$AllowedSourceRefs = @{},
        [switch]$LockHeld,
        [AllowEmptyString()][string]$DisplayAction = ''
    )

    if ($PSCmdlet.ParameterSetName -eq 'Direct') {
        $Plan = Get-DevKitSyncMergePlan -ProjectRoot $ProjectRoot -SyncAction $SyncAction -Scope $Scope -ProductCommit $ProductCommit -DevkitCommit $DevkitCommit -ChildCommit $ChildCommit -AllowedSourceRefs $AllowedSourceRefs
    }
    $AllowedSourceRefs = @{}
    if ($null -ne $Plan.PSObject.Properties['AllowedSourceRefs'] -and $null -ne $Plan.AllowedSourceRefs) {
        foreach ($Key in @($Plan.AllowedSourceRefs.Keys)) {
            $AllowedSourceRefs[[string]$Key] = $Plan.AllowedSourceRefs[$Key]
        }
    }
    $ProjectRoot = [string]$Plan.ProjectRoot
    $Action = [string]$Plan.Action
    $Scope = [string]$Plan.Scope
    $ProductCommit = [string]$Plan.ProductCommit
    $DevkitCommit = [string]$Plan.DevkitCommit
    $ChildCommitArgs = @($Plan.ChildCommits | ForEach-Object { [string]$_.id + '=' + [string]$_.commit })
    $PreviousCheckpoint = $Plan.Checkpoint
    $ActionLabel = Get-DevKitSyncMergeActionName -Action $Action
    $DisplayLabel = if ([string]::IsNullOrWhiteSpace($DisplayAction)) { $ActionLabel } else { $DisplayAction }
    $OperationId = [guid]::NewGuid().ToString('N')
    $TransientRoot = Join-Path $ProjectRoot ('.devkit/sync/' + $Action + '-' + $OperationId)
    $BackupRoot = Join-Path $ProjectRoot ('.devkit/backups/sync-' + $Action + '-' + $OperationId)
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
        if (-not $LockHeld) {
            $Lock = Enter-DevKitSyncOperationLock -ProjectRoot $ProjectRoot
        }
        $Phase = 'revalidate'
        $LockedPlan = Get-DevKitSyncMergePlan -ProjectRoot $ProjectRoot -SyncAction $Action -Scope $Scope -ProductCommit $ProductCommit -DevkitCommit $DevkitCommit -ChildCommit $ChildCommitArgs -AllowedSourceRefs $AllowedSourceRefs
        Assert-DevKitSyncMergePlanUnchanged -InitialPlan $Plan -CurrentPlan $LockedPlan -Suffix 'No files were changed.'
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
                Source           = [string]$Repository.source
                IndexPath        = $IndexPath
                SavedIndex       = $SavedIndex
                NewHead          = ''
                OpAttempted      = $false
                OpCompleted      = $false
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
                throw (New-DevKitExitException -ExitCode 4 -Message "Repository '$($Entry.Id)' is attached to '$CurrentBranch' instead of '$($Entry.Branch)' before $Action.")
            }
            $HeadBefore = Invoke-DevKitScopedGit -RepositoryPath $Entry.Path -Arguments @('rev-parse', 'HEAD')
            $CurrentHeadBefore = if ($HeadBefore.ExitCode -eq 0) { ([string]$HeadBefore.Output | Select-Object -Last 1).Trim() } else { '' }
            if ($CurrentHeadBefore -ne $Entry.OriginalHead) {
                throw (New-DevKitExitException -ExitCode 4 -Message "Repository '$($Entry.Id)' HEAD changed to '$CurrentHeadBefore' before $Action.")
            }
            $Entry.OpAttempted = $true
            $Entry.Touched = $true
            if ($Action -eq 'merge') {
                $GitArgs = @('merge', '--no-edit', '--no-verify', '--no-gpg-sign', '--no-stat', $Entry.Source)
            }
            else {
                $GitArgs = @('cherry-pick', '--no-edit', '--no-gpg-sign', $Entry.Source)
            }
            # Merge and cherry-pick write worktree files; they must smudge with
            # the repository's configured core.autocrlf, exactly like the user's
            # own Git, or a configured-CRLF worktree reads as locally modified.
            $Result = Invoke-DevKitScopedGit -RepositoryPath $Entry.Path -UseConfiguredAutoCrLf -Arguments $GitArgs
            if ($Result.ExitCode -ne 0) {
                throw (New-DevKitExitException -ExitCode 4 -Message "$ActionLabel failed in repository '$($Entry.Id)' for source commit '$($Entry.Source)'. $($Result.Output -join ' ')")
            }
            $HeadResult = Invoke-DevKitScopedGit -RepositoryPath $Entry.Path -Arguments @('rev-parse', 'HEAD')
            $NewHead = if ($HeadResult.ExitCode -eq 0) { ([string]$HeadResult.Output | Select-Object -Last 1).Trim() } else { '' }
            if ($NewHead -notmatch '^[0-9a-f]{40}$') {
                throw (New-DevKitExitException -ExitCode 4 -Message "Repository '$($Entry.Id)' did not resolve HEAD after $Action.")
            }
            $Entry.NewHead = $NewHead
            $Entry.OpCompleted = $true
            $BranchAfter = Invoke-DevKitScopedGit -RepositoryPath $Entry.Path -Arguments @('symbolic-ref', '--quiet', '--short', 'HEAD')
            $AfterBranch = if ($BranchAfter.ExitCode -eq 0) { ([string]$BranchAfter.Output | Select-Object -Last 1).Trim() } else { '' }
            if ($AfterBranch -ne $Entry.Branch) {
                throw (New-DevKitExitException -ExitCode 4 -Message "Repository '$($Entry.Id)' changed branch during $Action.")
            }
            $TrackedState = Get-DevKitSyncMergeTrackedState -RepositoryPath $Entry.Path -ErrorContext "Could not inspect tracked changes after $Action in repository '$($Entry.Id)'."
            if ($TrackedState.Dirty) {
                throw (New-DevKitExitException -ExitCode 4 -Message "$ActionLabel left tracked changes in repository '$($Entry.Id)'.")
            }
            $MarkerInfo = Get-DevKitSyncMergeInProgressMarkers -RepositoryPath $Entry.Path
            if (-not $MarkerInfo.Resolved -or @($MarkerInfo.Markers).Count -gt 0) {
                $MarkerText = if ($MarkerInfo.Resolved) { @($MarkerInfo.Markers) -join ',' } else { $MarkerInfo.Error }
                throw (New-DevKitExitException -ExitCode 4 -Message "$ActionLabel left an in-progress Git state in repository '$($Entry.Id)': $MarkerText.")
            }
        }

        $Phase = 'metadata'
        $PreMetadataCheckpoint = Get-DevKitSyncCheckpoint -ProjectRoot $ProjectRoot
        if ($null -eq $PreMetadataCheckpoint -or [string]$PreMetadataCheckpoint.commit -ne [string]$PreviousCheckpoint.commit) {
            throw (New-DevKitExitException -ExitCode 4 -Message 'Sync metadata changed before the operation checkpoint was written.')
        }
        $After = Get-DevKitSyncWorkspace -ProjectRoot $ProjectRoot
        $AfterStatuses = @($After.Product) + @($After.Repositories) + @($After.DevKit)
        $AfterById = @{}
        foreach ($Status in $AfterStatuses) { $AfterById[[string]$Status.id] = $Status }
        $EntryById = @{}
        foreach ($Entry in $Entries) { $EntryById[[string]$Entry.Id] = $Entry }
        $InitialStatuses = @($Plan.Workspace.Product) + @($Plan.Workspace.Repositories) + @($Plan.Workspace.DevKit)
        if ([string]$After.InventoryHash -ne [string]$Plan.Workspace.InventoryHash) {
            throw (New-DevKitExitException -ExitCode 4 -Message "Workspace private inventory changed during $Action.")
        }
        foreach ($Initial in $InitialStatuses) {
            $Id = [string]$Initial.id
            if (-not $AfterById.ContainsKey($Id)) {
                throw (New-DevKitExitException -ExitCode 4 -Message "Workspace repository '$Id' disappeared during $Action.")
            }
            $Current = $AfterById[$Id]
            if ([string]$Current.path -ne [string]$Initial.path -or
                [string]$Current.role -ne [string]$Initial.role -or
                [string]$Current.kind -ne [string]$Initial.kind) {
                throw (New-DevKitExitException -ExitCode 4 -Message "Repository '$Id' mapping changed during $Action.")
            }
            if ([bool]$Current.inProgress) {
                throw (New-DevKitExitException -ExitCode 4 -Message "$ActionLabel left an in-progress Git operation in repository '$Id'.")
            }
            if (([string]$Current.kind) -in @('git', 'submodule')) {
                $TrackedState = Get-DevKitSyncMergeTrackedState -RepositoryPath ([string]$Current.path) -ErrorContext "Could not inspect tracked changes after $Action in repository '$Id'."
                if ($TrackedState.Dirty) {
                    throw (New-DevKitExitException -ExitCode 4 -Message "$ActionLabel left tracked changes in repository '$Id'.")
                }
            }
            if ($EntryById.ContainsKey($Id)) {
                $Entry = $EntryById[$Id]
                if ([string]$Current.branch -ne $Entry.Branch -or [string]$Current.head -ne $Entry.NewHead) {
                    throw (New-DevKitExitException -ExitCode 4 -Message "Repository '$Id' is at '$($Current.branch)'/'$($Current.head)' instead of expected '$($Entry.Branch)'/'$($Entry.NewHead)' after $Action.")
                }
            }
            elseif (([string]$Current.kind) -in @('git', 'submodule') -and
                ([string]$Current.branch -ne [string]$Initial.branch -or [string]$Current.head -ne [string]$Initial.head)) {
                throw (New-DevKitExitException -ExitCode 4 -Message "Repository '$Id' changed during $Action.")
            }
        }
        $Records = @()
        foreach ($Entry in $Entries) {
            $Records += [pscustomobject][ordered]@{
                id       = [string]$Entry.Id
                previous = [string]$Entry.OriginalHead
                head     = [string]$Entry.NewHead
                source   = [string]$Entry.Source
            }
        }
        $MetadataCreated = New-DevKitSyncMetadataCommit -Workspace $After -Operation $Action -Scope $Scope -Target ([string]$Plan.Target) -Affected $Records -Tracking $MetadataTracking
        $MetadataCommit = [string](Get-DevKitProperty -Object $MetadataCreated -Name 'commit' -Default '')
        if ([string]::IsNullOrWhiteSpace($MetadataCommit)) {
            throw 'Sync metadata commit did not return a checkpoint commit.'
        }
        $CurrentCheckpoint = Get-DevKitSyncCheckpoint -ProjectRoot $ProjectRoot
        if ($null -eq $CurrentCheckpoint -or [string]$CurrentCheckpoint.commit -ne $MetadataCommit) {
            throw 'Sync metadata changed concurrently after the operation checkpoint write.'
        }
        if ([string]$MetadataCreated.operation -ne $Action -or
            [string]$MetadataCreated.scope -ne $Scope -or
            [string]$MetadataCreated.target -ne [string]$Plan.Target) {
            throw 'Sync metadata checkpoint did not record the approved action, scope and target.'
        }
        $FinalWorkspace = Get-DevKitSyncWorkspace -ProjectRoot $ProjectRoot
        $VerifiedState = Get-DevKitSyncState -Workspace $FinalWorkspace -Checkpoint $MetadataCreated
        if ($VerifiedState -notin @('paired', 'pin-drift')) {
            throw (New-DevKitExitException -ExitCode 4 -Message "$ActionLabel verification failed: expected paired or pin-drift, got $VerifiedState.")
        }
        if (Test-Path -LiteralPath $TransientRoot) {
            Remove-DevKitTree -Path $TransientRoot
        }
        $BackupPromoted = $true

        Write-Host "$DisplayLabel completed."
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
            throw (New-DevKitExitException -ExitCode 4 -Message "$DisplayLabel failed: $Original $Suffix")
        }
        $Rollback = Invoke-DevKitSyncMergeRollback `
            -ProjectRoot $ProjectRoot `
            -Action $Action `
            -Entries $Entries `
            -PreviousCheckpoint $PreviousCheckpoint `
            -MetadataCreated $MetadataCreated `
            -MetadataTracking $MetadataTracking `
            -Original $Original `
            -TransientRoot $TransientRoot `
            -BackupRoot $BackupRoot `
            -InitialWorkspace $Plan.Workspace
        $BackupPromoted = [bool]$Rollback.BackupPromoted
        throw (New-DevKitExitException -ExitCode 4 -Message "$DisplayLabel failed: $Original $($Rollback.Text)")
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

