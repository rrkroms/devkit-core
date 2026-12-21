Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Get-DevKitSyncCommitRepositoryIndexPath {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Repository
    )

    $Result = Invoke-DevKitScopedGit -RepositoryPath $Repository.path -Arguments @('rev-parse', '--git-path', 'index')
    if ($Result.ExitCode -ne 0) {
        throw (New-DevKitExitException -ExitCode 4 -Message "Could not resolve the Git index path for repository '$($Repository.id)'. $($Result.Output -join ' ')")
    }
    $IndexPath = ([string]$Result.Output | Select-Object -Last 1).Trim()
    if ([string]::IsNullOrWhiteSpace($IndexPath)) {
        throw (New-DevKitExitException -ExitCode 4 -Message "Git returned an empty index path for repository '$($Repository.id)'.")
    }
    if (-not [System.IO.Path]::IsPathRooted($IndexPath)) {
        $IndexPath = Join-Path $Repository.path $IndexPath
    }
    return (Get-DevKitNormalizedPath -Path $IndexPath)
}

function Get-DevKitSyncCommitRepositoryObjectsPath {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Repository
    )

    $Result = Invoke-DevKitScopedGit -RepositoryPath $Repository.path -Arguments @('rev-parse', '--git-path', 'objects')
    if ($Result.ExitCode -ne 0) {
        throw (New-DevKitExitException -ExitCode 4 -Message "Could not resolve the Git object directory for repository '$($Repository.id)'. $($Result.Output -join ' ')")
    }
    $ObjectsPath = ([string]$Result.Output | Select-Object -Last 1).Trim()
    if ([string]::IsNullOrWhiteSpace($ObjectsPath)) {
        throw (New-DevKitExitException -ExitCode 4 -Message "Git returned an empty object directory for repository '$($Repository.id)'.")
    }
    if (-not [System.IO.Path]::IsPathRooted($ObjectsPath)) {
        $ObjectsPath = Join-Path $Repository.path $ObjectsPath
    }
    return (Get-DevKitNormalizedPath -Path $ObjectsPath)
}

function Get-DevKitSyncCommitRepositoryInfo {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Repository
    )

    $StagedResult = Invoke-DevKitScopedGit -RepositoryPath $Repository.path -UseConfiguredAutoCrLf -Arguments @('diff-index', '--cached', '--name-only', '--ignore-submodules=none', 'HEAD')
    if ($StagedResult.ExitCode -ne 0) {
        throw (New-DevKitExitException -ExitCode 4 -Message "Could not inspect staged changes for repository '$($Repository.id)'. $($StagedResult.Output -join ' ')")
    }
    $StagedPaths = @($StagedResult.Output | ForEach-Object { [string]$_ } | Where-Object { $_ -ne '' })

    $UnstagedResult = Invoke-DevKitScopedGit -RepositoryPath $Repository.path -UseConfiguredAutoCrLf -Arguments @('diff', '--name-only', '--ignore-submodules=dirty')
    if ($UnstagedResult.ExitCode -ne 0) {
        throw (New-DevKitExitException -ExitCode 4 -Message "Could not inspect unstaged changes for repository '$($Repository.id)'. $($UnstagedResult.Output -join ' ')")
    }
    $UnstagedPaths = @($UnstagedResult.Output | ForEach-Object { [string]$_ } | Where-Object { $_ -ne '' })

    $ParentTreeResult = Invoke-DevKitScopedGit -RepositoryPath $Repository.path -Arguments @('rev-parse', 'HEAD^{tree}')
    if ($ParentTreeResult.ExitCode -ne 0) {
        throw (New-DevKitExitException -ExitCode 4 -Message "Could not resolve the HEAD tree for repository '$($Repository.id)'. $($ParentTreeResult.Output -join ' ')")
    }
    $ParentTree = ([string]$ParentTreeResult.Output | Select-Object -Last 1).Trim()

    $GitlinkPaths = @()
    $Tree = ''
    if ($StagedPaths.Count -gt 0) {
        $RawResult = Invoke-DevKitScopedGit -RepositoryPath $Repository.path -Arguments @('diff-index', '--cached', '--raw', '--ignore-submodules=none', '--no-renames', 'HEAD')
        if ($RawResult.ExitCode -ne 0) {
            throw (New-DevKitExitException -ExitCode 4 -Message "Could not inspect staged entries for repository '$($Repository.id)'. $($RawResult.Output -join ' ')")
        }
        foreach ($Line in @($RawResult.Output)) {
            $Text = [string]$Line
            if ($Text -match '^:(\d{6})\s+(\d{6})\s+[0-9a-f]+\s+[0-9a-f]+\s+[A-Z][0-9]*\t(.+)$') {
                if ($Matches[1] -eq '160000' -or $Matches[2] -eq '160000') {
                    $GitlinkPaths += [string]$Matches[3]
                }
            }
        }

        $IndexPath = Get-DevKitSyncCommitRepositoryIndexPath -Repository $Repository
        if (-not (Test-Path -LiteralPath $IndexPath -PathType Leaf)) {
            throw (New-DevKitExitException -ExitCode 4 -Message "Repository '$($Repository.id)' index is missing: '$IndexPath'.")
        }
        $ObjectsPath = Get-DevKitSyncCommitRepositoryObjectsPath -Repository $Repository
        $TempRoot = Join-Path ([System.IO.Path]::GetTempPath()) ('devkit-sync-tree-' + [guid]::NewGuid().ToString('N'))
        $TempIndex = Join-Path $TempRoot 'index'
        $TempObjects = Join-Path $TempRoot 'objects'
        New-Item -ItemType Directory -Path $TempObjects -Force | Out-Null
        try {
            Copy-Item -LiteralPath $IndexPath -Destination $TempIndex -Force
            $TreeResult = Invoke-DevKitScopedGit -RepositoryPath $Repository.path -IndexFile $TempIndex -ObjectDirectory $TempObjects -AlternateObjectDirectories @($ObjectsPath) -Arguments @('write-tree')
        }
        finally {
            if (Test-Path -LiteralPath $TempRoot) {
                Remove-DevKitTree -Path $TempRoot
            }
        }
        if ($TreeResult.ExitCode -ne 0) {
            throw (New-DevKitExitException -ExitCode 4 -Message "Could not write the staged tree for repository '$($Repository.id)'. $($TreeResult.Output -join ' ')")
        }
        $Tree = ([string]$TreeResult.Output | Select-Object -Last 1).Trim()
        if ($Tree -notmatch '^[0-9a-f]{40}$') {
            throw (New-DevKitExitException -ExitCode 4 -Message "Git did not return a valid staged tree id for repository '$($Repository.id)'.")
        }
    }

    return [pscustomobject]@{
        id            = [string]$Repository.id
        path          = [string]$Repository.path
        role          = [string]$Repository.role
        kind          = [string]$Repository.kind
        branch        = [string]$Repository.branch
        head          = [string]$Repository.head
        pin           = [string]$Repository.pin
        stagedPaths   = @($StagedPaths)
        unstagedPaths = @($UnstagedPaths)
        parentTree    = $ParentTree
        tree          = $Tree
        gitlinkPaths  = @($GitlinkPaths)
        hasStaged     = ($StagedPaths.Count -gt 0)
        hasUnstaged   = ($UnstagedPaths.Count -gt 0)
    }
}

function Assert-DevKitSyncCommitIdentity {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Repository
    )

    foreach ($Name in @('GIT_AUTHOR_IDENT', 'GIT_COMMITTER_IDENT')) {
        $Result = Invoke-DevKitScopedGit -RepositoryPath $Repository.path -Arguments @('var', $Name)
        if ($Result.ExitCode -ne 0 -or [string]::IsNullOrWhiteSpace(($Result.Output -join ''))) {
            throw (New-DevKitExitException -ExitCode 4 -Message "Commit requires a resolvable author and committer identity for repository '$($Repository.id)'. Configure user.name and user.email.")
        }
    }
}

function Get-DevKitSyncCommitOrderedRepositories {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][object[]]$Repositories
    )

    $Ordered = @()
    $Ordered += @($Repositories | Where-Object { $_.role -eq 'repository' })
    $Ordered += @($Repositories | Where-Object { $_.role -eq 'root' })
    $Ordered += @($Repositories | Where-Object { $_.role -eq 'devkit' })
    return @($Ordered)
}

function Assert-DevKitSyncCommitNoStagedGitlinks {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Workspace,
        $ProductInfo
    )

    if ($null -eq $ProductInfo -or @($ProductInfo.gitlinkPaths).Count -eq 0) {
        return
    }
    $Configured = @{}
    foreach ($Repository in @($Workspace.Repositories)) {
        if ($Repository.kind -eq 'submodule') {
            $Relative = (Get-DevKitRelativePath -RootPath $Workspace.WorkspaceRoot -Path $Repository.path) -replace '\\', '/'
            $Configured[$Relative.ToLowerInvariant()] = [string]$Repository.id
        }
    }
    if ($Configured.Count -eq 0) {
        return
    }
    $Matched = @()
    foreach ($Path in @($ProductInfo.gitlinkPaths)) {
        $Normalized = ([string]$Path) -replace '\\', '/'
        $Key = $Normalized.ToLowerInvariant()
        if ($Configured.ContainsKey($Key)) {
            $Matched += "$($Configured[$Key]) ($Normalized)"
        }
    }
    if ($Matched.Count -gt 0) {
        throw (New-DevKitExitException -ExitCode 4 -Message "Commit refuses staged gitlink changes for configured children: $($Matched -join ', '). Pin alignment requires a separate approved owner phase.")
    }
}

function Get-DevKitSyncCommitPlan {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [Parameter(Mandatory = $true)][string]$Message
    )

    if ([string]::IsNullOrWhiteSpace($Message)) {
        throw 'Commit requires a non-empty -Message.'
    }
    $Workspace = $null
    try {
        $Workspace = Get-DevKitSyncWorkspace -ProjectRoot $ProjectRoot
    }
    catch {
        $WorkspaceError = [string]$_.Exception.Message
        if ($WorkspaceError -match 'duplicate repository (id|path)' -or $WorkspaceError -match 'Could not resolve HEAD for repository') {
            throw (New-DevKitExitException -ExitCode 4 -Message "Commit preflight refused the workspace mapping: $WorkspaceError")
        }
        throw
    }
    $Statuses = @($Workspace.Product) + @($Workspace.Repositories) + @($Workspace.DevKit)

    if (@($Statuses | Where-Object { $_.inProgress }).Count -gt 0) {
        throw (New-DevKitExitException -ExitCode 4 -Message 'Commit requires no merge, rebase, cherry-pick or revert in progress.')
    }
    $Ids = @($Statuses | ForEach-Object { [string]$_.id })
    if (@($Ids | Sort-Object -Unique).Count -ne $Ids.Count) {
        throw (New-DevKitExitException -ExitCode 4 -Message 'Commit found ambiguous repository identities.')
    }
    foreach ($Status in $Statuses) {
        if ($Status.kind -in @('git', 'submodule') -and
            ([string]::IsNullOrWhiteSpace([string]$Status.branch) -or [string]::IsNullOrWhiteSpace([string]$Status.head))) {
            throw (New-DevKitExitException -ExitCode 4 -Message "Commit requires attached Git branches and resolved HEADs in every workspace repository; '$($Status.id)' is detached or unresolved.")
        }
    }

    $ProductInfo = $null
    if ($Workspace.Product.kind -in @('git', 'submodule')) {
        $ProductInfo = Get-DevKitSyncCommitRepositoryInfo -Repository $Workspace.Product
    }
    Assert-DevKitSyncCommitNoStagedGitlinks -Workspace $Workspace -ProductInfo $ProductInfo

    $Checkpoint = Get-DevKitSyncCheckpoint -ProjectRoot $ProjectRoot
    if ($null -eq $Checkpoint) {
        throw (New-DevKitExitException -ExitCode 4 -Message 'Commit requires an existing sync metadata checkpoint. Adopt the current state first.')
    }
    if (@($Statuses | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_.pin) -and [string]$_.head -ne [string]$_.pin }).Count -gt 0) {
        throw (New-DevKitExitException -ExitCode 4 -Message 'Commit found existing submodule pin drift. Reconcile it through an owner decision first.')
    }
    if ($Workspace.DevKit.kind -eq 'git') {
        Assert-DevKitSyncCommitIdentity -Repository $Workspace.DevKit
    }

    $Affected = @()
    foreach ($Status in $Statuses) {
        if ($Status.kind -notin @('git', 'submodule')) {
            continue
        }
        $Info = if ($Status.role -eq 'root' -and $null -ne $ProductInfo) {
            $ProductInfo
        }
        else {
            Get-DevKitSyncCommitRepositoryInfo -Repository $Status
        }
        if (-not $Info.hasStaged) {
            continue
        }
        if ($Info.tree -eq $Info.parentTree) {
            throw (New-DevKitExitException -ExitCode 4 -Message "Repository '$($Info.id)' has a staged tree equal to its parent tree; commit would create an empty commit.")
        }
        if ($Info.hasUnstaged) {
            throw (New-DevKitExitException -ExitCode 4 -Message "Commit requires no unstaged tracked changes in affected repository '$($Info.id)'.")
        }
        if ($Status.role -ne 'devkit') {
            Assert-DevKitSyncCommitIdentity -Repository $Status
        }
        $Affected += $Info
    }
    if ($Affected.Count -eq 0) {
        throw (New-DevKitExitException -ExitCode 4 -Message 'Commit requires at least one non-empty staged change.')
    }

    $AffectedIds = @($Affected | ForEach-Object { [string]$_.id })
    $HasChildCommit = @($Affected | Where-Object { $_.role -eq 'repository' -and $_.kind -eq 'submodule' }).Count -gt 0
    if ($HasChildCommit) {
        $ExpectedState = 'pin-drift'
    }
    else {
        $UnaffectedDirty = @($Statuses | Where-Object { $AffectedIds -notcontains [string]$_.id -and [bool]$_.dirty }).Count -gt 0
        $ExpectedState = if ($UnaffectedDirty) { 'dirty' } else { 'paired' }
    }
    $Ordered = @(Get-DevKitSyncCommitOrderedRepositories -Repositories $Affected)

    return [pscustomobject]@{
        ProjectRoot        = (Get-DevKitNormalizedPath -Path $ProjectRoot)
        Action             = 'commit'
        Message            = $Message
        Workspace          = $Workspace
        Checkpoint         = $Checkpoint
        Repositories       = @($Affected)
        OrderedRepositories = @($Ordered)
        ExpectedState      = $ExpectedState
        Metadata           = [pscustomobject]@{
            operation = 'commit'
            scope     = ''
            target    = ''
            commits   = @($Ordered | ForEach-Object { [string]$_.id })
        }
    }
}

function Show-DevKitSyncCommitPlan {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Plan
    )

    Write-Host 'Plan: commit'
    Write-Host 'Action: commit'
    Write-Host "Message: $($Plan.Message)"
    Write-Host "Checkpoint: $($Plan.Checkpoint.commit)"
    Write-Host ("Affected repositories: " + (@($Plan.Repositories | ForEach-Object { [string]$_.id }) -join ', '))
    Write-Host 'Repositories:'
    foreach ($Repository in @($Plan.Repositories)) {
        Write-Host ("  {0}  role={1} kind={2} branch={3} head={4} staged-tree={5}" -f $Repository.id, $Repository.role, $Repository.kind, $Repository.branch, $Repository.head, $Repository.tree)
    }
    $CommitIds = @($Plan.OrderedRepositories | ForEach-Object { [string]$_.id })
    Write-Host ("Metadata: operation=commit scope=<empty> target=<empty> commits={0}; message stored: no" -f ($CommitIds -join ','))
    Write-Host "Expected state: $($Plan.ExpectedState)"
    Write-Host 'No changes have been made. Rerun with -Approve to apply this plan.'
}

function Assert-DevKitSyncCommitPlanUnchanged {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$InitialPlan,
        [Parameter(Mandatory = $true)]$CurrentPlan,
        [string]$Suffix = 'No files were changed.'
    )

    $InitialCommit = [string](Get-DevKitProperty -Object $InitialPlan.Checkpoint -Name 'commit' -Default '')
    $CurrentCommit = [string](Get-DevKitProperty -Object $CurrentPlan.Checkpoint -Name 'commit' -Default '')
    if ($CurrentCommit -ne $InitialCommit) {
        throw (New-DevKitExitException -ExitCode 4 -Message "Sync metadata changed while acquiring the operation lock. $Suffix")
    }
    if ([string]$CurrentPlan.Message -ne [string]$InitialPlan.Message) {
        throw (New-DevKitExitException -ExitCode 4 -Message "Commit message changed while acquiring the operation lock. $Suffix")
    }
    $InitialStatuses = @($InitialPlan.Workspace.Product) + @($InitialPlan.Workspace.Repositories) + @($InitialPlan.Workspace.DevKit)
    $CurrentStatuses = @($CurrentPlan.Workspace.Product) + @($CurrentPlan.Workspace.Repositories) + @($CurrentPlan.Workspace.DevKit)
    if ($CurrentStatuses.Count -ne $InitialStatuses.Count) {
        throw (New-DevKitExitException -ExitCode 4 -Message "Workspace repository mappings changed while acquiring the operation lock. $Suffix")
    }
    $CurrentById = @{}
    foreach ($Status in $CurrentStatuses) {
        $CurrentById[[string]$Status.id] = $Status
    }
    foreach ($Initial in $InitialStatuses) {
        $Id = [string]$Initial.id
        if (-not $CurrentById.ContainsKey($Id)) {
            throw (New-DevKitExitException -ExitCode 4 -Message "Workspace repository mappings changed while acquiring the operation lock; repository '$Id' is missing. $Suffix")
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

    $InitialAffectedIds = @($InitialPlan.Repositories | ForEach-Object { [string]$_.id })
    $CurrentAffectedIds = @($CurrentPlan.Repositories | ForEach-Object { [string]$_.id })
    if (($InitialAffectedIds -join ',') -ne ($CurrentAffectedIds -join ',')) {
        throw (New-DevKitExitException -ExitCode 4 -Message "Staged changes or repository mappings changed while acquiring the operation lock. $Suffix")
    }
    $CurrentAffectedById = @{}
    foreach ($Repository in @($CurrentPlan.Repositories)) {
        $CurrentAffectedById[[string]$Repository.id] = $Repository
    }
    foreach ($Initial in @($InitialPlan.Repositories)) {
        $Id = [string]$Initial.id
        $Current = $CurrentAffectedById[$Id]
        foreach ($Field in @('path', 'role', 'kind', 'branch', 'head', 'pin', 'parentTree', 'tree')) {
            $InitialValue = [string](Get-DevKitProperty -Object $Initial -Name $Field -Default '')
            $CurrentValue = [string](Get-DevKitProperty -Object $Current -Name $Field -Default '')
            if ($CurrentValue -ne $InitialValue) {
                if ($Field -eq 'tree') {
                    throw (New-DevKitExitException -ExitCode 4 -Message "Repository '$Id' staged tree changed from '$InitialValue' to '$CurrentValue' while acquiring the operation lock. $Suffix")
                }
                throw (New-DevKitExitException -ExitCode 4 -Message "Workspace repository '$Id' $Field changed from '$InitialValue' to '$CurrentValue' while acquiring the operation lock. $Suffix")
            }
        }
    }
    if ([string]$CurrentPlan.ExpectedState -ne [string]$InitialPlan.ExpectedState) {
        throw (New-DevKitExitException -ExitCode 4 -Message "Expected commit state changed from '$(Get-DevKitProperty -Object $InitialPlan -Name 'ExpectedState' -Default '')' to '$(Get-DevKitProperty -Object $CurrentPlan -Name 'ExpectedState' -Default '')' while acquiring the operation lock. $Suffix")
    }
}

function Get-DevKitSyncTrackedStateSignature {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Repository
    )

    $List = Invoke-DevKitScopedGit -RepositoryPath $Repository.path -Arguments @('ls-files', '--stage')
    if ($List.ExitCode -ne 0) {
        throw (New-DevKitExitException -ExitCode 4 -Message "Could not inspect tracked files for repository '$($Repository.id)'. $($List.Output -join ' ')")
    }
    $Records = @()
    foreach ($Line in @($List.Output)) {
        $Text = [string]$Line
        if ($Text -notmatch '^(\d{6})\s+[0-9a-f]+\s+0\t(.+)$') {
            continue
        }
        $Mode = [string]$Matches[1]
        $RelativePath = [string]$Matches[2]
        if ($Mode -eq '160000') {
            $Records += "gitlink`t$RelativePath"
            continue
        }
        $FullPath = Join-Path $Repository.path $RelativePath
        $Item = Get-Item -LiteralPath $FullPath -Force -ErrorAction SilentlyContinue
        if ($null -eq $Item) {
            $Records += "missing`t$RelativePath"
            continue
        }
        if (Test-DevKitIsLink -Item $Item) {
            $Target = Get-DevKitLinkTarget -Path $FullPath
            $Records += "link`t$RelativePath`t$Target"
        }
        elseif ($Item.PSIsContainer) {
            $Records += "directory`t$RelativePath"
        }
        else {
            $Sha = [System.Security.Cryptography.SHA256]::Create()
            try {
                $Stream = [System.IO.File]::OpenRead($FullPath)
                try {
                    $Bytes = $Sha.ComputeHash($Stream)
                }
                finally {
                    $Stream.Dispose()
                }
            }
            finally {
                $Sha.Dispose()
            }
            $Hash = ([System.BitConverter]::ToString($Bytes) -replace '-', '')
            $Records += "file`t$RelativePath`t$Hash"
        }
    }
    $Staged = Invoke-DevKitScopedGit -RepositoryPath $Repository.path -Arguments @('diff-index', '--cached', '--raw', '--ignore-submodules=none', '--no-renames', 'HEAD')
    if ($Staged.ExitCode -ne 0) {
        throw (New-DevKitExitException -ExitCode 4 -Message "Could not inspect staged entries for repository '$($Repository.id)'. $($Staged.Output -join ' ')")
    }
    $StagedText = (@($Staged.Output | ForEach-Object { [string]$_ }) -join "`n")
    return (((@($Records | Sort-Object)) -join "`n") + "`n--`n" + $StagedText)
}

function Get-DevKitSyncCommitEntryOutcomeText {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Entry
    )

    if (-not [bool]$Entry.Touched) {
        return "$($Entry.Id): touched=False refRestored=not-needed indexRestored=not-needed contentRestored=not-needed"
    }
    return "$($Entry.Id): touched=True refRestored=$([bool]$Entry.RefRestored) indexRestored=$([bool]$Entry.IndexRestored) contentRestored=$([bool]$Entry.ContentRestored)"
}

function Invoke-DevKitSyncCommitRollback {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [Parameter(Mandatory = $true)][object[]]$Entries,
        [Parameter(Mandatory = $true)][string[]]$OrderedIds,
        [Parameter(Mandatory = $true)]$PreviousCheckpoint,
        [AllowNull()]$MetadataCreated,
        [Parameter(Mandatory = $true)][hashtable]$MetadataTracking,
        [Parameter(Mandatory = $true)][string]$Original,
        [Parameter(Mandatory = $true)][string]$TransientRoot,
        [Parameter(Mandatory = $true)][string]$BackupRoot
    )

    $RollbackErrors = @()
    $RollbackReports = @()
    $EntryById = @{}
    foreach ($Entry in $Entries) {
        $EntryById[[string]$Entry.Id] = $Entry
    }
    $RollbackOrder = @()
    if ($OrderedIds.Count -gt 0) {
        for ($Index = $OrderedIds.Count - 1; $Index -ge 0; $Index--) {
            if ($EntryById.ContainsKey($OrderedIds[$Index])) {
                $RollbackOrder += $EntryById[$OrderedIds[$Index]]
            }
        }
    }
    if ($RollbackOrder.Count -eq 0) {
        for ($Index = $Entries.Count - 1; $Index -ge 0; $Index--) {
            $RollbackOrder += $Entries[$Index]
        }
    }

    foreach ($Entry in $RollbackOrder) {
        if (-not [bool]$Entry.RefUpdated) {
            continue
        }
        try {
            $BranchResult = Invoke-DevKitScopedGit -RepositoryPath $Entry.Path -Arguments @('symbolic-ref', '--quiet', '--short', 'HEAD')
            $CurrentBranch = if ($BranchResult.ExitCode -eq 0) { ([string]$BranchResult.Output | Select-Object -Last 1).Trim() } else { '' }
            if ($CurrentBranch -ne $Entry.Branch) {
                throw "Repository is attached to '$CurrentBranch' instead of '$($Entry.Branch)'; refusing to move it."
            }
            $HeadResult = Invoke-DevKitScopedGit -RepositoryPath $Entry.Path -Arguments @('rev-parse', 'HEAD')
            $CurrentHead = if ($HeadResult.ExitCode -eq 0) { ([string]$HeadResult.Output | Select-Object -Last 1).Trim() } else { '' }
            if ($CurrentHead -eq $Entry.OriginalHead) {
                $Entry.RefRestored = $true
                $Entry.RefUpdated = $false
                $RollbackReports += "$($Entry.Id).ref=restored"
            }
            elseif ($CurrentHead -eq $Entry.NewHead) {
                $Reverse = Invoke-DevKitScopedGit -RepositoryPath $Entry.Path -Arguments @('update-ref', ('refs/heads/' + $Entry.Branch), $Entry.OriginalHead, $Entry.NewHead)
                if ($Reverse.ExitCode -ne 0) {
                    throw "Branch could not be reversed with an expected-new check. $($Reverse.Output -join ' ')"
                }
                $Entry.RefRestored = $true
                $Entry.RefUpdated = $false
                $RollbackReports += "$($Entry.Id).ref=restored"
            }
            else {
                throw "HEAD '$CurrentHead' is neither the original '$($Entry.OriginalHead)' nor the new '$($Entry.NewHead)'; refusing to overwrite a concurrent change."
            }
        }
        catch {
            $Entry.RefRestored = $false
            $RollbackErrors += "$($Entry.Id) ref: $($_.Exception.Message)"
            $RollbackReports += "$($Entry.Id).ref=failed: $($_.Exception.Message)"
        }
    }

    foreach ($Entry in $Entries) {
        if (-not [bool]$Entry.Touched) {
            continue
        }
        if (-not [bool]$Entry.RefRestored) {
            $Entry.IndexRestored = $false
            $Entry.ContentRestored = $false
            $RollbackReports += "$($Entry.Id).index=skipped;content=skipped (ref not restored)"
            continue
        }
        if (-not (Test-Path -LiteralPath $Entry.SavedIndex -PathType Leaf)) {
            $Entry.IndexRestored = $false
            $Entry.ContentRestored = $false
            $RollbackErrors += "$($Entry.Id) index: Saved index backup is missing."
            $RollbackReports += "$($Entry.Id).index=failed: Saved index backup is missing."
            continue
        }
        try {
            $RestoreContent = Invoke-DevKitScopedGit -RepositoryPath $Entry.Path -Arguments @('read-tree', '--reset', '-u', $Entry.Tree)
            if ($RestoreContent.ExitCode -ne 0) {
                $Entry.ContentRestored = $false
                $RollbackErrors += "$($Entry.Id) content: Tracked worktree content could not be restored. $($RestoreContent.Output -join ' ')"
                $RollbackReports += "$($Entry.Id).content=failed: $($RestoreContent.Output -join ' ')"
            }
            else {
                $Entry.ContentRestored = $true
                $RollbackReports += "$($Entry.Id).content=restored"
            }
        }
        catch {
            $Entry.ContentRestored = $false
            $RollbackErrors += "$($Entry.Id) content: $($_.Exception.Message)"
            $RollbackReports += "$($Entry.Id).content=failed: $($_.Exception.Message)"
        }
        try {
            Copy-Item -LiteralPath $Entry.SavedIndex -Destination $Entry.IndexPath -Force
            $Entry.IndexRestored = $true
            $RollbackReports += "$($Entry.Id).index=restored"
        }
        catch {
            $Entry.IndexRestored = $false
            $RollbackErrors += "$($Entry.Id) index: $($_.Exception.Message)"
            $RollbackReports += "$($Entry.Id).index=failed: $($_.Exception.Message)"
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
            if ($Revert.ExitCode -ne 0) {
                throw ($Revert.Output -join ' ')
            }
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

    $RestoredIds = @()
    $UntouchedIds = @()
    foreach ($Entry in $Entries) {
        if (-not [bool]$Entry.Touched) {
            $UntouchedIds += [string]$Entry.Id
            continue
        }
        if ([bool]$Entry.RefRestored -and [bool]$Entry.IndexRestored -and [bool]$Entry.ContentRestored) {
            $RestoredIds += [string]$Entry.Id
        }
        else {
            $RollbackErrors += "$($Entry.Id): rollback incomplete (refRestored=$([bool]$Entry.RefRestored) indexRestored=$([bool]$Entry.IndexRestored) contentRestored=$([bool]$Entry.ContentRestored))"
        }
    }

    $BackupPromoted = $false
    if ($RollbackErrors.Count -eq 0) {
        if (Test-Path -LiteralPath $TransientRoot) {
            Remove-DevKitTree -Path $TransientRoot
        }
        $BackupPromoted = $true
        $MetadataText = "Metadata: $MetadataState."
        $UntouchedText = if ($UntouchedIds.Count -gt 0) { " Untouched repositories: $($UntouchedIds -join ', ')." } else { '' }
        if ($RestoredIds.Count -gt 0) {
            $RollbackText = "Rollback completed. Restored repositories: $($RestoredIds -join ', ').$UntouchedText $MetadataText"
        }
        else {
            $RollbackText = "Rollback completed. No repository refs or content needed restoration.$UntouchedText $MetadataText"
        }
        return [pscustomobject]@{
            Text           = $RollbackText
            BackupPromoted = $BackupPromoted
        }
    }

    $BackupsParent = Split-Path -Parent $BackupRoot
    New-Item -ItemType Directory -Path $BackupsParent -Force | Out-Null
    if (Test-Path -LiteralPath $TransientRoot) {
        Move-Item -LiteralPath $TransientRoot -Destination $BackupRoot -Force
    }
    else {
        New-Item -ItemType Directory -Path $BackupRoot -Force | Out-Null
    }
    $BackupPromoted = $true
    $Details = @()
    foreach ($Entry in $Entries) {
        $Details += (Get-DevKitSyncCommitEntryOutcomeText -Entry $Entry)
    }
    $AffectedIds = @($Entries | ForEach-Object { [string]$_.Id })
    $ReportLines = @(
        "Original error: $Original"
        "Affected repositories: $($AffectedIds -join ', ')"
        "Repositories: $($Details -join '; ')"
        "Metadata: $MetadataState"
        "Records: $($RollbackReports -join '; ')"
        "Errors: $($RollbackErrors -join '; ')"
        "Retained index backups: $BackupRoot"
    )
    try {
        Write-DevKitTextFile -Path (Join-Path $BackupRoot 'rollback.txt') -Content ((($ReportLines -join [Environment]::NewLine)) + [Environment]::NewLine)
    }
    catch {
        $RollbackErrors += "rollback report: $($_.Exception.Message)"
    }
    $RollbackText = "Rollback incomplete. Affected repositories: $($AffectedIds -join ', '). Repositories: $($Details -join '; '). Metadata: $MetadataState. Errors: $($RollbackErrors -join '; '). Retained index backups: $BackupRoot."
    return [pscustomobject]@{
        Text           = $RollbackText
        BackupPromoted = $BackupPromoted
    }
}

function Invoke-DevKitSyncCommit {
    [CmdletBinding(DefaultParameterSetName = 'Plan')]
    param(
        [Parameter(Mandatory = $true, ParameterSetName = 'Plan')]$Plan,
        [Parameter(Mandatory = $true, ParameterSetName = 'Direct')][string]$ProjectRoot,
        [Parameter(Mandatory = $true, ParameterSetName = 'Direct')][string]$Message
    )

    if ($PSCmdlet.ParameterSetName -eq 'Direct') {
        $Plan = Get-DevKitSyncCommitPlan -ProjectRoot $ProjectRoot -Message $Message
    }
    $ProjectRoot = [string]$Plan.ProjectRoot
    $Message = [string]$Plan.Message
    $PreviousCheckpoint = $Plan.Checkpoint
    $OperationId = [guid]::NewGuid().ToString('N')
    $TransientRoot = Join-Path $ProjectRoot ('.devkit/sync/commit-' + $OperationId)
    $BackupRoot = Join-Path $ProjectRoot ('.devkit/backups/sync-commit-' + $OperationId)
    $MessageFile = Join-Path ([System.IO.Path]::GetTempPath()) ('devkit-sync-commit-' + $OperationId + '.msg')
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
    $EntryById = @{}
    $OrderedIds = @()
    $Phase = 'lock'

    try {
        $Lock = Enter-DevKitSyncOperationLock -ProjectRoot $ProjectRoot
        $Phase = 'revalidate'
        $LockedPlan = Get-DevKitSyncCommitPlan -ProjectRoot $ProjectRoot -Message $Message
        Assert-DevKitSyncCommitPlanUnchanged -InitialPlan $Plan -CurrentPlan $LockedPlan -Suffix 'No files were changed.'
        $Plan = $LockedPlan
        $PreviousCheckpoint = $LockedPlan.Checkpoint
        $Statuses = @($LockedPlan.Workspace.Product) + @($LockedPlan.Workspace.Repositories) + @($LockedPlan.Workspace.DevKit)

        $Phase = 'setup'
        $BeforeSignatures = @{}
        foreach ($Status in $Statuses) {
            if ($Status.kind -in @('git', 'submodule')) {
                $BeforeSignatures[[string]$Status.id] = Get-DevKitSyncTrackedStateSignature -Repository $Status
            }
        }

        Invoke-DevKitSetup -Path $ProjectRoot -NoToolMigration
        Invoke-DevKitInventory -ProjectRoot $ProjectRoot -InventoryAction verify
        Invoke-DevKitValidation -Path $ProjectRoot

        $ChangedIds = @()
        foreach ($Status in $Statuses) {
            if ($BeforeSignatures.ContainsKey([string]$Status.id)) {
                $AfterSignature = Get-DevKitSyncTrackedStateSignature -Repository $Status
                if ($AfterSignature -ne $BeforeSignatures[[string]$Status.id]) {
                    $ChangedIds += [string]$Status.id
                }
            }
        }
        if ($ChangedIds.Count -gt 0) {
            throw (New-DevKitExitException -ExitCode 4 -Message ("Setup, inventory verification or validation changed tracked files in repository: " + ($ChangedIds -join ', ') + ". Stage or revert them and rerun the commit. No commits were created."))
        }

        $Phase = 'precommit'
        $PostSetupPlan = Get-DevKitSyncCommitPlan -ProjectRoot $ProjectRoot -Message $Message
        Assert-DevKitSyncCommitPlanUnchanged -InitialPlan $Plan -CurrentPlan $PostSetupPlan -Suffix 'No commits were created.'
        $Plan = $PostSetupPlan
        $Affected = @($PostSetupPlan.Repositories)
        $OrderedIds = @($PostSetupPlan.OrderedRepositories | ForEach-Object { [string]$_.id })

        $SyncRoot = Join-Path $ProjectRoot '.devkit/sync'
        $SyncItem = Get-Item -LiteralPath $SyncRoot -Force -ErrorAction SilentlyContinue
        if ($null -ne $SyncItem -and ((Test-DevKitIsLink -Item $SyncItem) -or -not $SyncItem.PSIsContainer)) {
            throw (New-DevKitExitException -ExitCode 4 -Message "Sync staging path must be a real directory, not a link or file: '$SyncRoot'. No commits were created.")
        }
        New-Item -ItemType Directory -Path $TransientRoot -Force | Out-Null
        $MessageText = (($Message -replace "`r`n", "`n") -replace "`r", "`n")
        [System.IO.File]::WriteAllBytes($MessageFile, (New-Object System.Text.UTF8Encoding($false)).GetBytes($MessageText + "`n"))

        $Entries = @()
        foreach ($Repository in $Affected) {
            $RepoDir = Join-Path $TransientRoot ([string]$Repository.id)
            New-Item -ItemType Directory -Path $RepoDir -Force | Out-Null
            $IndexPath = Get-DevKitSyncCommitRepositoryIndexPath -Repository $Repository
            if (-not (Test-Path -LiteralPath $IndexPath -PathType Leaf)) {
                throw (New-DevKitExitException -ExitCode 4 -Message "Repository '$($Repository.id)' index is missing: '$IndexPath'. No commits were created.")
            }
            $SavedIndex = Join-Path $RepoDir 'index'
            $WorkIndex = Join-Path $RepoDir 'work-index'
            Copy-Item -LiteralPath $IndexPath -Destination $SavedIndex -Force
            Copy-Item -LiteralPath $SavedIndex -Destination $WorkIndex -Force
            $Entry = [pscustomobject]@{
                Id                 = [string]$Repository.id
                Path               = [string]$Repository.path
                Role               = [string]$Repository.role
                Kind               = [string]$Repository.kind
                Branch             = [string]$Repository.branch
                OriginalHead       = [string]$Repository.head
                Tree               = [string]$Repository.tree
                IndexPath          = $IndexPath
                SavedIndex         = $SavedIndex
                WorkIndex          = $WorkIndex
                NewHead            = ''
                RefUpdateAttempted = $false
                RefUpdated         = $false
                Touched            = $false
                RefRestored        = $false
                IndexRestored      = $false
                ContentRestored    = $false
            }
            [void]$Tracked.Add($Entry)
            $Entries += $Entry
            $EntryById[[string]$Entry.Id] = $Entry
        }

        foreach ($Id in $OrderedIds) {
            $Entry = $EntryById[$Id]
            $TreeResult = Invoke-DevKitScopedGit -RepositoryPath $Entry.Path -IndexFile $Entry.WorkIndex -Arguments @('write-tree')
            if ($TreeResult.ExitCode -ne 0) {
                throw (New-DevKitExitException -ExitCode 4 -Message "Could not write the staged tree for repository '$($Entry.Id)'. $($TreeResult.Output -join ' ') No commits were created.")
            }
            $ActualTree = ([string]$TreeResult.Output | Select-Object -Last 1).Trim()
            if ($ActualTree -ne $Entry.Tree) {
                throw (New-DevKitExitException -ExitCode 4 -Message "Repository '$($Entry.Id)' staged tree changed from '$($Entry.Tree)' to '$ActualTree' before commit creation. No commits were created.")
            }
        }

        foreach ($Id in $OrderedIds) {
            $Entry = $EntryById[$Id]
            $CommitResult = Invoke-DevKitScopedGit -RepositoryPath $Entry.Path -Arguments @('commit-tree', '--no-gpg-sign', $Entry.Tree, '-p', $Entry.OriginalHead, '-F', $MessageFile)
            if ($CommitResult.ExitCode -ne 0) {
                throw (New-DevKitExitException -ExitCode 4 -Message "Could not create the commit object for repository '$($Entry.Id)'. $($CommitResult.Output -join ' ') No commits were created.")
            }
            $NewHead = ([string]$CommitResult.Output | Select-Object -Last 1).Trim()
            if ($NewHead -notmatch '^[0-9a-f]{40}$') {
                throw (New-DevKitExitException -ExitCode 4 -Message "Git did not return a valid commit id for repository '$($Entry.Id)'. No commits were created.")
            }
            $VerifyTree = Invoke-DevKitScopedGit -RepositoryPath $Entry.Path -Arguments @('rev-parse', ($NewHead + '^{tree}'))
            $VerifyParent = Invoke-DevKitScopedGit -RepositoryPath $Entry.Path -Arguments @('rev-parse', ($NewHead + '^'))
            $ActualTree = if ($VerifyTree.ExitCode -eq 0) { ([string]$VerifyTree.Output | Select-Object -Last 1).Trim() } else { '' }
            $ActualParent = if ($VerifyParent.ExitCode -eq 0) { ([string]$VerifyParent.Output | Select-Object -Last 1).Trim() } else { '' }
            if ($ActualTree -ne $Entry.Tree -or $ActualParent -ne $Entry.OriginalHead) {
                throw (New-DevKitExitException -ExitCode 4 -Message "Created commit '$NewHead' for repository '$($Entry.Id)' did not match its staged tree and parent. No commits were created.")
            }
            $Entry.NewHead = $NewHead
        }

        $Phase = 'refs'
        foreach ($Id in $OrderedIds) {
            $Entry = $EntryById[$Id]
            $BranchResult = Invoke-DevKitScopedGit -RepositoryPath $Entry.Path -Arguments @('symbolic-ref', '--quiet', '--short', 'HEAD')
            $CurrentBranch = if ($BranchResult.ExitCode -eq 0) { ([string]$BranchResult.Output | Select-Object -Last 1).Trim() } else { '' }
            if ($CurrentBranch -ne $Entry.Branch) {
                throw (New-DevKitExitException -ExitCode 4 -Message "Repository '$($Entry.Id)' is attached to '$CurrentBranch' instead of '$($Entry.Branch)' before the ref update.")
            }
            $Entry.RefUpdateAttempted = $true
            $Update = Invoke-DevKitScopedGit -RepositoryPath $Entry.Path -Arguments @('update-ref', ('refs/heads/' + $Entry.Branch), $Entry.NewHead, $Entry.OriginalHead)
            if ($Update.ExitCode -ne 0) {
                throw (New-DevKitExitException -ExitCode 4 -Message "Could not update branch '$($Entry.Branch)' in repository '$($Entry.Id)' with an expected-old check. $($Update.Output -join ' ')")
            }
            $Entry.RefUpdated = $true
            $Entry.Touched = $true
        }

        $Phase = 'sync'
        foreach ($Id in $OrderedIds) {
            $Entry = $EntryById[$Id]
            $Sync = Invoke-DevKitScopedGit -RepositoryPath $Entry.Path -Arguments @('read-tree', '--reset', '-u', $Entry.NewHead)
            if ($Sync.ExitCode -ne 0) {
                throw (New-DevKitExitException -ExitCode 4 -Message "Could not synchronize the index and worktree in repository '$($Entry.Id)'. $($Sync.Output -join ' ')")
            }
            $HeadResult = Invoke-DevKitScopedGit -RepositoryPath $Entry.Path -Arguments @('rev-parse', 'HEAD')
            $ActualHead = if ($HeadResult.ExitCode -eq 0) { ([string]$HeadResult.Output | Select-Object -Last 1).Trim() } else { '' }
            if ($ActualHead -ne $Entry.NewHead) {
                throw (New-DevKitExitException -ExitCode 4 -Message "Repository '$($Entry.Id)' HEAD did not reach '$($Entry.NewHead)' after the ref update.")
            }
        }

        $Phase = 'metadata'
        $PreMetadataCheckpoint = Get-DevKitSyncCheckpoint -ProjectRoot $ProjectRoot
        if ($null -eq $PreMetadataCheckpoint -or [string]$PreMetadataCheckpoint.commit -ne [string]$Plan.Checkpoint.commit) {
            throw (New-DevKitExitException -ExitCode 4 -Message 'Sync metadata changed before the commit checkpoint was written.')
        }
        $After = Get-DevKitSyncWorkspace -ProjectRoot $ProjectRoot
        $Records = @()
        foreach ($Id in $OrderedIds) {
            $Entry = $EntryById[$Id]
            $Records += [pscustomobject][ordered]@{
                id       = [string]$Entry.Id
                previous = [string]$Entry.OriginalHead
                head     = [string]$Entry.NewHead
            }
        }
        $MetadataCreated = New-DevKitSyncMetadataCommit -Workspace $After -Operation 'commit' -Commits $Records -Tracking $MetadataTracking
        $MetadataCommit = [string](Get-DevKitProperty -Object $MetadataCreated -Name 'commit' -Default '')
        if ([string]::IsNullOrWhiteSpace($MetadataCommit)) {
            throw 'Sync metadata commit did not return a checkpoint commit.'
        }
        $CurrentCheckpoint = Get-DevKitSyncCheckpoint -ProjectRoot $ProjectRoot
        if ($null -eq $CurrentCheckpoint -or [string]$CurrentCheckpoint.commit -ne $MetadataCommit) {
            throw 'Sync metadata changed concurrently after the checkpoint write.'
        }

        $Phase = 'post'
        Invoke-DevKitInventory -ProjectRoot $ProjectRoot -InventoryAction verify -AllowPinDrift
        Invoke-DevKitValidation -Path $ProjectRoot -AllowPinDrift

        $FinalWorkspace = Get-DevKitSyncWorkspace -ProjectRoot $ProjectRoot
        $VerifiedState = Get-DevKitSyncState -Workspace $FinalWorkspace -Checkpoint $MetadataCreated
        if ($VerifiedState -ne [string]$Plan.ExpectedState) {
            throw "Commit verification failed: expected $($Plan.ExpectedState), got $VerifiedState."
        }

        if (Test-Path -LiteralPath $TransientRoot) {
            Remove-DevKitTree -Path $TransientRoot
        }
        $BackupPromoted = $true

        Write-Host 'Commit completed.'
        foreach ($Repository in @($Plan.Repositories)) {
            $Entry = $EntryById[[string]$Repository.id]
            Write-Host ("  {0}  {1}  {2} -> {3}" -f $Entry.Id, $Entry.Branch, $Entry.OriginalHead, $Entry.NewHead)
        }
        Write-Host "Metadata: $MetadataCommit"
        Write-Host "State: $VerifiedState"
        $global:LASTEXITCODE = 0
    }
    catch {
        $Original = $_.Exception.Message
        $Entries = @($Tracked)
        $AnyRefUpdated = @($Entries | Where-Object { [bool]$_.RefUpdated }).Count -gt 0
        $MetadataCommitValue = ''
        if ($null -ne $MetadataCreated) {
            $MetadataCommitValue = [string](Get-DevKitProperty -Object $MetadataCreated -Name 'commit' -Default '')
        }
        elseif (-not [string]::IsNullOrWhiteSpace([string]$MetadataTracking['Commit'])) {
            $MetadataCommitValue = [string]$MetadataTracking['Commit']
        }
        $MetadataTouched = ($AnyRefUpdated -and -not [string]::IsNullOrWhiteSpace($MetadataCommitValue)) -or
            [bool]$MetadataTracking['RefUpdated'] -or [bool]$MetadataTracking['Reverted'] -or [bool]$MetadataTracking['RevertFailed']
        if (-not $AnyRefUpdated -and -not $MetadataTouched) {
            $Suffix = if ($Phase -in @('lock', 'revalidate')) { 'No files were changed.' } else { 'No commits were created.' }
            if ($Original -match '(No files were changed\.|No commits were created\.)$') {
                throw
            }
            throw (New-DevKitExitException -ExitCode 4 -Message "Commit failed: $Original $Suffix")
        }

        $Rollback = Invoke-DevKitSyncCommitRollback `
            -ProjectRoot $ProjectRoot `
            -Entries $Entries `
            -OrderedIds $OrderedIds `
            -PreviousCheckpoint $PreviousCheckpoint `
            -MetadataCreated $MetadataCreated `
            -MetadataTracking $MetadataTracking `
            -Original $Original `
            -TransientRoot $TransientRoot `
            -BackupRoot $BackupRoot
        $BackupPromoted = [bool]$Rollback.BackupPromoted
        throw (New-DevKitExitException -ExitCode 4 -Message "Commit failed: $Original $($Rollback.Text)")
    }
    finally {
        if (Test-Path -LiteralPath $MessageFile) {
            [System.IO.File]::Delete($MessageFile)
        }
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
