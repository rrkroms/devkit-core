Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Assert-DevKitSyncBranchName {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Name,
        [Parameter(Mandatory = $true)][string]$RepositoryPath
    )

    if ([string]::IsNullOrWhiteSpace($Name)) {
        throw 'Pass -Name with the local branch name for branch.'
    }
    if ($Name.StartsWith('-', [System.StringComparison]::Ordinal)) {
        throw (New-DevKitExitException -ExitCode 4 -Message "Branch name must not start with '-': '$Name'.")
    }
    $BranchCheck = Invoke-DevKitScopedGit -RepositoryPath $RepositoryPath -Arguments @('check-ref-format', '--branch', $Name)
    if ($BranchCheck.ExitCode -ne 0) {
        throw (New-DevKitExitException -ExitCode 4 -Message "Branch name is not a valid local branch name: '$Name'.")
    }
    $ReferenceCheck = Invoke-DevKitScopedGit -RepositoryPath $RepositoryPath -Arguments @('check-ref-format', ('refs/heads/' + $Name))
    if ($ReferenceCheck.ExitCode -ne 0) {
        throw (New-DevKitExitException -ExitCode 4 -Message "Branch name is not a valid local branch name: '$Name'.")
    }
}

function Get-DevKitSyncBranchAffectedRepositories {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Workspace,
        [Parameter(Mandatory = $true)][ValidateSet('product', 'devkit', 'workspace')][string]$Scope
    )

    if ($Scope -eq 'product') {
        if (([string]$Workspace.Product.kind) -notin @('git', 'submodule')) {
            throw (New-DevKitExitException -ExitCode 4 -Message 'Branch scope product requires the product workspace to be a Git repository.')
        }
        return @($Workspace.Product)
    }
    if ($Scope -eq 'devkit') {
        if (([string]$Workspace.DevKit.kind) -notin @('git', 'submodule')) {
            throw (New-DevKitExitException -ExitCode 4 -Message 'Branch scope devkit requires the private .devkit repository to be a Git repository.')
        }
        return @($Workspace.DevKit)
    }

    $Ordered = @()
    $Ordered += @($Workspace.Repositories | Where-Object { ([string]$_.kind) -in @('git', 'submodule') })
    if (([string]$Workspace.Product.kind) -in @('git', 'submodule')) {
        $Ordered += @($Workspace.Product)
    }
    if (([string]$Workspace.DevKit.kind) -in @('git', 'submodule')) {
        $Ordered += @($Workspace.DevKit)
    }
    if ($Ordered.Count -eq 0) {
        throw (New-DevKitExitException -ExitCode 4 -Message 'Branch scope workspace found no Git repositories.')
    }
    return @($Ordered)
}

function Get-DevKitSyncBranchPlan {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [Parameter(Mandatory = $true)][ValidateSet('create', 'switch')][string]$BranchAction,
        [AllowEmptyString()][string]$Name = '',
        [Parameter(Mandatory = $true)][ValidateSet('product', 'devkit', 'workspace')][string]$Scope,
        [AllowEmptyString()][string]$From = ''
    )

    if ([string]::IsNullOrWhiteSpace($Name)) {
        throw 'Pass -Name with the local branch name for branch.'
    }
    if ($BranchAction -eq 'switch' -and -not [string]::IsNullOrWhiteSpace($From)) {
        throw 'Branch switch does not accept -From.'
    }
    if ($BranchAction -eq 'create' -and -not [string]::IsNullOrWhiteSpace($From) -and $From -notmatch '^[0-9a-fA-F]{40}$') {
        throw 'Branch -From must be a full 40-character commit id.'
    }

    $Workspace = $null
    try {
        $Workspace = Get-DevKitSyncWorkspace -ProjectRoot $ProjectRoot
    }
    catch {
        $WorkspaceError = [string]$_.Exception.Message
        if ($WorkspaceError -match 'duplicate repository (id|path)' -or $WorkspaceError -match 'Could not resolve HEAD for repository') {
            throw (New-DevKitExitException -ExitCode 4 -Message "Branch preflight refused the workspace mapping: $WorkspaceError")
        }
        throw
    }
    $Statuses = @($Workspace.Product) + @($Workspace.Repositories) + @($Workspace.DevKit)

    if (@($Statuses | Where-Object { $_.inProgress }).Count -gt 0) {
        throw (New-DevKitExitException -ExitCode 4 -Message 'Branch requires no merge, rebase, cherry-pick or revert in progress.')
    }
    $Ids = @($Statuses | ForEach-Object { [string]$_.id })
    if (@($Ids | Sort-Object -Unique).Count -ne $Ids.Count) {
        throw (New-DevKitExitException -ExitCode 4 -Message 'Branch found ambiguous repository identities.')
    }
    foreach ($Status in $Statuses) {
        if (([string]$Status.kind) -in @('git', 'submodule') -and
            ([string]::IsNullOrWhiteSpace([string]$Status.branch) -or [string]::IsNullOrWhiteSpace([string]$Status.head))) {
            throw (New-DevKitExitException -ExitCode 4 -Message "Branch requires attached Git branches and resolved HEADs in every workspace repository; '$($Status.id)' is detached or unresolved.")
        }
    }
    if (@($Statuses | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_.pin) -and [string]$_.head -ne [string]$_.pin }).Count -gt 0) {
        throw (New-DevKitExitException -ExitCode 4 -Message 'Branch found existing submodule pin drift. Reconcile it through an owner decision first.')
    }
    if (@($Statuses | Where-Object { $_.dirty }).Count -gt 0) {
        throw (New-DevKitExitException -ExitCode 4 -Message 'Branch requires clean tracked worktrees in every workspace repository.')
    }

    $Affected = @(Get-DevKitSyncBranchAffectedRepositories -Workspace $Workspace -Scope $Scope)
    Assert-DevKitSyncBranchName -Name $Name -RepositoryPath ([string]$Affected[0].path)

    $Repositories = @()
    foreach ($Repository in $Affected) {
        $Reference = 'refs/heads/' + $Name
        $Exists = Invoke-DevKitScopedGit -RepositoryPath $Repository.path -Arguments @('show-ref', '--verify', '--quiet', $Reference)
        $BranchExists = ($Exists.ExitCode -eq 0)
        if ($BranchAction -eq 'create' -and $BranchExists) {
            throw (New-DevKitExitException -ExitCode 4 -Message "Branch '$Name' already exists locally in repository '$($Repository.id)'.")
        }
        if ($BranchAction -eq 'switch' -and -not $BranchExists) {
            throw (New-DevKitExitException -ExitCode 4 -Message "Branch '$Name' does not exist locally in repository '$($Repository.id)'.")
        }

        if ($BranchAction -eq 'create') {
            if ([string]::IsNullOrWhiteSpace($From)) {
                $Target = [string]$Repository.head
            }
            else {
                $Resolve = Invoke-DevKitScopedGit -RepositoryPath $Repository.path -Arguments @('rev-parse', '--verify', ($From + '^{commit}'))
                if ($Resolve.ExitCode -ne 0) {
                    throw (New-DevKitExitException -ExitCode 4 -Message "Branch source commit is not available locally in repository '$($Repository.id)': '$From'.")
                }
                $Resolved = ([string]$Resolve.Output | Select-Object -Last 1).Trim()
                if ($Resolved -ne $From.ToLowerInvariant()) {
                    throw (New-DevKitExitException -ExitCode 4 -Message "Branch source does not resolve to the requested commit in repository '$($Repository.id)': '$From'.")
                }
                $Target = $Resolved
            }
        }
        else {
            $Resolve = Invoke-DevKitScopedGit -RepositoryPath $Repository.path -Arguments @('rev-parse', '--verify', ($Reference + '^{commit}'))
            if ($Resolve.ExitCode -ne 0) {
                throw (New-DevKitExitException -ExitCode 4 -Message "Branch '$Name' does not resolve to a local commit in repository '$($Repository.id)'.")
            }
            $Target = ([string]$Resolve.Output | Select-Object -Last 1).Trim()
        }
        if ($Target -notmatch '^[0-9a-f]{40}$') {
            throw (New-DevKitExitException -ExitCode 4 -Message "Branch target for repository '$($Repository.id)' is not a full 40-character commit id.")
        }

        $Repositories += [pscustomobject]@{
            id     = [string]$Repository.id
            path   = [string]$Repository.path
            role   = [string]$Repository.role
            kind   = [string]$Repository.kind
            branch = [string]$Repository.branch
            head   = [string]$Repository.head
            pin    = [string]$Repository.pin
            target = [string]$Target
        }
    }

    $Checkpoint = Get-DevKitSyncCheckpoint -ProjectRoot $ProjectRoot
    return [pscustomobject]@{
        ProjectRoot  = (Get-DevKitNormalizedPath -Path $ProjectRoot)
        Action       = 'branch'
        BranchAction = $BranchAction
        Name         = $Name
        Scope        = $Scope
        From         = $From
        Workspace    = $Workspace
        Checkpoint   = $Checkpoint
        Repositories = @($Repositories)
    }
}

function Show-DevKitSyncBranchPlan {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Plan
    )

    Write-Host "Plan: branch $($Plan.BranchAction)"
    Write-Host "Action: $($Plan.BranchAction)"
    Write-Host "Scope: $($Plan.Scope)"
    Write-Host "Name: $($Plan.Name)"
    if ($Plan.BranchAction -eq 'create') {
        $FromText = if ([string]::IsNullOrWhiteSpace([string]$Plan.From)) { '<current HEAD per repository>' } else { [string]$Plan.From }
        Write-Host "From: $FromText"
    }
    $CheckpointText = if ($null -eq $Plan.Checkpoint) { 'none' } else { [string]$Plan.Checkpoint.commit }
    Write-Host "Checkpoint: $CheckpointText"
    Write-Host 'Repositories:'
    foreach ($Repository in @($Plan.Repositories)) {
        if ($Plan.BranchAction -eq 'create') {
            Write-Host ("  {0}  {1}  {2} -> {3} ({4})" -f $Repository.id, $Repository.branch, $Repository.head, $Plan.Name, $Repository.target)
        }
        else {
            Write-Host ("  {0}  {1} -> {2}  {3} -> {4}" -f $Repository.id, $Repository.branch, $Plan.Name, $Repository.head, $Repository.target)
        }
    }
    if ($Plan.BranchAction -eq 'create') {
        Write-Host 'Metadata: none; create does not change the current branch, index or worktree.'
    }
    else {
        Write-Host ("Metadata: operation=branch scope={0} target={1}" -f $Plan.Scope, $Plan.Name)
    }
    Write-Host 'No changes have been made. Rerun with -Approve to apply this plan.'
}

function Assert-DevKitSyncBranchPlanUnchanged {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$InitialPlan,
        [Parameter(Mandatory = $true)]$CurrentPlan,
        [string]$Suffix = 'No files were changed.'
    )

    foreach ($Field in @('Action', 'BranchAction', 'Name', 'Scope', 'From')) {
        $InitialValue = [string](Get-DevKitProperty -Object $InitialPlan -Name $Field -Default '')
        $CurrentValue = [string](Get-DevKitProperty -Object $CurrentPlan -Name $Field -Default '')
        if ($CurrentValue -ne $InitialValue) {
            throw (New-DevKitExitException -ExitCode 4 -Message "Branch plan $Field changed from '$InitialValue' to '$CurrentValue' while acquiring the operation lock. $Suffix")
        }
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
    foreach ($Status in $CurrentStatuses) {
        $CurrentById[[string]$Status.id] = $Status
    }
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
        throw (New-DevKitExitException -ExitCode 4 -Message "Branch target repositories changed while acquiring the operation lock. $Suffix")
    }
    $CurrentTargets = @{}
    foreach ($Repository in @($CurrentPlan.Repositories)) {
        $CurrentTargets[[string]$Repository.id] = $Repository
    }
    foreach ($Initial in @($InitialPlan.Repositories)) {
        $Id = [string]$Initial.id
        $Current = $CurrentTargets[$Id]
        foreach ($Field in @('path', 'branch', 'head', 'target')) {
            $InitialValue = [string](Get-DevKitProperty -Object $Initial -Name $Field -Default '')
            $CurrentValue = [string](Get-DevKitProperty -Object $Current -Name $Field -Default '')
            if ($CurrentValue -ne $InitialValue) {
                throw (New-DevKitExitException -ExitCode 4 -Message "Repository '$Id' $Field changed from '$InitialValue' to '$CurrentValue' while acquiring the operation lock. $Suffix")
            }
        }
    }
}

function Invoke-DevKitSyncBranch {
    [CmdletBinding(DefaultParameterSetName = 'Plan')]
    param(
        [Parameter(Mandatory = $true, ParameterSetName = 'Plan')]$Plan,
        [Parameter(Mandatory = $true, ParameterSetName = 'Direct')][string]$ProjectRoot,
        [Parameter(Mandatory = $true, ParameterSetName = 'Direct')][ValidateSet('create', 'switch')][string]$BranchAction,
        [AllowEmptyString()][string]$Name = '',
        [Parameter(Mandatory = $true, ParameterSetName = 'Direct')][ValidateSet('product', 'devkit', 'workspace')][string]$Scope,
        [AllowEmptyString()][string]$From = ''
    )

    if ($PSCmdlet.ParameterSetName -eq 'Direct') {
        $Plan = Get-DevKitSyncBranchPlan -ProjectRoot $ProjectRoot -BranchAction $BranchAction -Name $Name -Scope $Scope -From $From
    }
    $ProjectRoot = [string]$Plan.ProjectRoot
    $BranchAction = [string]$Plan.BranchAction
    $Name = [string]$Plan.Name
    $Scope = [string]$Plan.Scope
    $From = [string]$Plan.From
    $Lock = $null
    $Tracked = New-Object System.Collections.ArrayList
    $MetadataCreated = $null
    $MutationStarted = $false

    try {
        $Lock = Enter-DevKitSyncOperationLock -ProjectRoot $ProjectRoot
        $LockedPlan = Get-DevKitSyncBranchPlan -ProjectRoot $ProjectRoot -BranchAction $BranchAction -Name $Name -Scope $Scope -From $From
        Assert-DevKitSyncBranchPlanUnchanged -InitialPlan $Plan -CurrentPlan $LockedPlan -Suffix 'No files were changed.'
        $Plan = $LockedPlan

        if ($BranchAction -eq 'create') {
            $Zero = '0000000000000000000000000000000000000000'
            foreach ($Repository in @($Plan.Repositories)) {
                $Entry = [pscustomobject]@{
                    Id      = [string]$Repository.id
                    Path    = [string]$Repository.path
                    Branch  = [string]$Repository.branch
                    Head    = [string]$Repository.head
                    Target  = [string]$Repository.target
                    Created = $false
                    Removed = $false
                }
                [void]$Tracked.Add($Entry)
                $MutationStarted = $true
                $Update = Invoke-DevKitScopedGit -RepositoryPath $Entry.Path -Arguments @('update-ref', ('refs/heads/' + $Name), $Entry.Target, $Zero)
                if ($Update.ExitCode -ne 0) {
                    throw "Could not create branch '$Name' in repository '$($Entry.Id)'. $($Update.Output -join ' ')"
                }
                $Entry.Created = $true
                $Verify = Invoke-DevKitScopedGit -RepositoryPath $Entry.Path -Arguments @('rev-parse', '--verify', ('refs/heads/' + $Name))
                $Actual = if ($Verify.ExitCode -eq 0) { ([string]$Verify.Output | Select-Object -Last 1).Trim() } else { '' }
                if ($Actual -ne $Entry.Target) {
                    throw "Repository '$($Entry.Id)' branch '$Name' did not reach '$($Entry.Target)'."
                }
                $BranchResult = Invoke-DevKitScopedGit -RepositoryPath $Entry.Path -Arguments @('symbolic-ref', '--quiet', '--short', 'HEAD')
                $CurrentBranch = if ($BranchResult.ExitCode -eq 0) { ([string]$BranchResult.Output | Select-Object -Last 1).Trim() } else { '' }
                $HeadResult = Invoke-DevKitScopedGit -RepositoryPath $Entry.Path -Arguments @('rev-parse', 'HEAD')
                $CurrentHead = if ($HeadResult.ExitCode -eq 0) { ([string]$HeadResult.Output | Select-Object -Last 1).Trim() } else { '' }
                if ($CurrentBranch -ne $Entry.Branch -or $CurrentHead -ne $Entry.Head) {
                    throw "Repository '$($Entry.Id)' changed its current branch or HEAD while creating branch '$Name'."
                }
            }

            $After = Get-DevKitSyncWorkspace -ProjectRoot $ProjectRoot
            $State = Get-DevKitSyncState -Workspace $After -Checkpoint (Get-DevKitSyncCheckpoint -ProjectRoot $ProjectRoot)
            Write-Host 'Branch create completed.'
            foreach ($Entry in @($Tracked)) {
                Write-Host ("  {0}  {1}  {2}" -f $Entry.Id, $Name, $Entry.Target)
            }
            Write-Host 'Metadata: none'
            Write-Host "State: $State (unchanged)"
            $global:LASTEXITCODE = 0
            return
        }

        foreach ($Repository in @($Plan.Repositories)) {
            $Entry = [pscustomobject]@{
                Id             = [string]$Repository.id
                Path           = [string]$Repository.path
                PreviousBranch = [string]$Repository.branch
                PreviousHead   = [string]$Repository.head
                Target         = [string]$Repository.target
                HeadChanged    = $false
                TreeApplied    = $false
                RefRestored    = $false
                TreeRestored   = $false
            }
            [void]$Tracked.Add($Entry)
            $MutationStarted = $true
            $HeadUpdate = Invoke-DevKitScopedGit -RepositoryPath $Entry.Path -Arguments @('symbolic-ref', 'HEAD', ('refs/heads/' + $Name))
            if ($HeadUpdate.ExitCode -ne 0) {
                throw "Could not switch HEAD to branch '$Name' in repository '$($Entry.Id)'. $($HeadUpdate.Output -join ' ')"
            }
            $Entry.HeadChanged = $true
            $TreeUpdate = Invoke-DevKitScopedGit -RepositoryPath $Entry.Path -Arguments @('read-tree', '--reset', '-u', $Name)
            if ($TreeUpdate.ExitCode -ne 0) {
                throw "Could not update the index and worktree for branch '$Name' in repository '$($Entry.Id)'. $($TreeUpdate.Output -join ' ')"
            }
            $Entry.TreeApplied = $true
            $BranchResult = Invoke-DevKitScopedGit -RepositoryPath $Entry.Path -Arguments @('symbolic-ref', '--quiet', '--short', 'HEAD')
            $CurrentBranch = if ($BranchResult.ExitCode -eq 0) { ([string]$BranchResult.Output | Select-Object -Last 1).Trim() } else { '' }
            $HeadResult = Invoke-DevKitScopedGit -RepositoryPath $Entry.Path -Arguments @('rev-parse', 'HEAD')
            $CurrentHead = if ($HeadResult.ExitCode -eq 0) { ([string]$HeadResult.Output | Select-Object -Last 1).Trim() } else { '' }
            if ($CurrentBranch -ne $Name -or $CurrentHead -ne $Entry.Target) {
                throw "Repository '$($Entry.Id)' did not reach branch '$Name' at '$($Entry.Target)'."
            }
        }

        $PreMetadata = Get-DevKitSyncCheckpoint -ProjectRoot $ProjectRoot
        $ExpectedPrevious = if ($null -eq $Plan.Checkpoint) { '' } else { [string]$Plan.Checkpoint.commit }
        $ActualPrevious = if ($null -eq $PreMetadata) { '' } else { [string]$PreMetadata.commit }
        if ($ActualPrevious -ne $ExpectedPrevious) {
            throw 'Sync metadata changed before the branch checkpoint was written.'
        }

        $After = Get-DevKitSyncWorkspace -ProjectRoot $ProjectRoot
        $AfterStatuses = @($After.Product) + @($After.Repositories) + @($After.DevKit)
        $AfterById = @{}
        foreach ($Status in $AfterStatuses) {
            $AfterById[[string]$Status.id] = $Status
        }
        $AffectedById = @{}
        foreach ($Repository in @($Plan.Repositories)) {
            $AffectedById[[string]$Repository.id] = $Repository
        }
        $PlanStatuses = @($Plan.Workspace.Product) + @($Plan.Workspace.Repositories) + @($Plan.Workspace.DevKit)
        foreach ($Initial in $PlanStatuses) {
            $Id = [string]$Initial.id
            if (-not $AfterById.ContainsKey($Id)) {
                throw "Workspace repository '$Id' disappeared during branch switch."
            }
            $Current = $AfterById[$Id]
            if ([bool]$Current.dirty) {
                throw "Branch switch left tracked changes in repository '$Id'."
            }
            if ([bool]$Current.inProgress) {
                throw "Branch switch found an in-progress Git operation in repository '$Id'."
            }
            if ([string]$Current.path -ne [string]$Initial.path) {
                throw "Repository '$Id' path changed during branch switch."
            }
            if ([string]$Current.kind -in @('git', 'submodule')) {
                if ($AffectedById.ContainsKey($Id)) {
                    $Expected = $AffectedById[$Id]
                    if ([string]$Current.branch -ne $Name -or [string]$Current.head -ne [string]$Expected.target) {
                        throw "Repository '$Id' is on branch '$($Current.branch)' at '$($Current.head)' instead of '$Name' at '$($Expected.target)' after branch switch."
                    }
                }
                elseif ([string]$Current.branch -ne [string]$Initial.branch -or [string]$Current.head -ne [string]$Initial.head) {
                    throw "Repository '$Id' changed while switching branch '$Name'."
                }
            }
        }

        $MetadataCreated = New-DevKitSyncMetadataCommit -Workspace $After -Operation 'branch' -Scope $Scope -Target $Name
        $MetadataCommit = [string](Get-DevKitProperty -Object $MetadataCreated -Name 'commit' -Default '')
        if ([string]::IsNullOrWhiteSpace($MetadataCommit)) {
            throw 'Sync metadata commit did not return a checkpoint commit.'
        }
        $CurrentCheckpoint = Get-DevKitSyncCheckpoint -ProjectRoot $ProjectRoot
        if ($null -eq $CurrentCheckpoint -or [string]$CurrentCheckpoint.commit -ne $MetadataCommit) {
            throw 'Sync metadata changed concurrently after the branch checkpoint write.'
        }

        $FinalWorkspace = Get-DevKitSyncWorkspace -ProjectRoot $ProjectRoot
        $State = Get-DevKitSyncState -Workspace $FinalWorkspace -Checkpoint $MetadataCreated
        Write-Host 'Branch switch completed.'
        foreach ($Entry in @($Tracked)) {
            Write-Host ("  {0}  {1} -> {2}  {3} -> {4}" -f $Entry.Id, $Entry.PreviousBranch, $Name, $Entry.PreviousHead, $Entry.Target)
        }
        Write-Host "Metadata: $MetadataCommit"
        Write-Host "State: $State"
        $global:LASTEXITCODE = 0
    }
    catch {
        $Original = $_.Exception.Message
        $RollbackErrors = @()
        $RestoredIds = @()
        $Details = @()
        $MetadataState = 'unchanged'

        if ($null -ne $MetadataCreated) {
            $MetadataCommit = [string](Get-DevKitProperty -Object $MetadataCreated -Name 'commit' -Default '')
            $Previous = if ($null -eq $Plan.Checkpoint) { '' } else { [string]$Plan.Checkpoint.commit }
            try {
                if (-not [string]::IsNullOrWhiteSpace($Previous)) {
                    $Revert = Invoke-DevKitScopedGit -RepositoryPath (Join-Path $ProjectRoot '.devkit') -Arguments @('update-ref', 'refs/devkit-sync/state', $Previous, $MetadataCommit)
                }
                else {
                    $Revert = Invoke-DevKitScopedGit -RepositoryPath (Join-Path $ProjectRoot '.devkit') -Arguments @('update-ref', '-d', 'refs/devkit-sync/state', $MetadataCommit)
                }
                if ($Revert.ExitCode -ne 0) {
                    throw ($Revert.Output -join ' ')
                }
                $MetadataState = 'restored'
            }
            catch {
                $MetadataState = "failed: $($_.Exception.Message)"
                $RollbackErrors += "metadata: $($_.Exception.Message)"
            }
        }

        $MutatedCount = 0
        for ($Index = $Tracked.Count - 1; $Index -ge 0; $Index--) {
            $Entry = $Tracked[$Index]
            if ($BranchAction -eq 'create') {
                if (-not $Entry.Created) {
                    $Details = @("$($Entry.Id): touched=False") + $Details
                    continue
                }
                $MutatedCount++
                try {
                    $Delete = Invoke-DevKitScopedGit -RepositoryPath $Entry.Path -Arguments @('update-ref', '-d', ('refs/heads/' + $Name), $Entry.Target)
                    if ($Delete.ExitCode -ne 0) {
                        throw ($Delete.Output -join ' ')
                    }
                    $VerifyGone = Invoke-DevKitScopedGit -RepositoryPath $Entry.Path -Arguments @('rev-parse', '--verify', ('refs/heads/' + $Name))
                    if ($VerifyGone.ExitCode -eq 0) {
                        throw "Branch '$Name' still resolves after rollback."
                    }
                    $Entry.Removed = $true
                    $RestoredIds += [string]$Entry.Id
                    $Details = @("$($Entry.Id): touched=True removed=True") + $Details
                }
                catch {
                    $RollbackErrors += "$($Entry.Id): $($_.Exception.Message)"
                    $Details = @("$($Entry.Id): touched=True removed=False ($($_.Exception.Message))") + $Details
                }
                continue
            }

            if (-not $Entry.HeadChanged -and -not $Entry.TreeApplied) {
                $Details = @("$($Entry.Id): touched=False branchRestored=True treeRestored=True") + $Details
                continue
            }
            $MutatedCount++
            $EntryErrors = @()
            try {
                $RefRestore = Invoke-DevKitScopedGit -RepositoryPath $Entry.Path -Arguments @('symbolic-ref', 'HEAD', ('refs/heads/' + $Entry.PreviousBranch))
                if ($RefRestore.ExitCode -ne 0) {
                    throw ($RefRestore.Output -join ' ')
                }
                $CurrentBranchResult = Invoke-DevKitScopedGit -RepositoryPath $Entry.Path -Arguments @('symbolic-ref', '--quiet', '--short', 'HEAD')
                $CurrentBranch = if ($CurrentBranchResult.ExitCode -eq 0) { ([string]$CurrentBranchResult.Output | Select-Object -Last 1).Trim() } else { '' }
                if ($CurrentBranch -ne $Entry.PreviousBranch) {
                    throw "Repository is attached to '$CurrentBranch' instead of '$($Entry.PreviousBranch)'."
                }
                $Entry.RefRestored = $true
            }
            catch {
                $EntryErrors += "branch: $($_.Exception.Message)"
            }
            try {
                $TreeRestore = Invoke-DevKitScopedGit -RepositoryPath $Entry.Path -Arguments @('read-tree', '--reset', '-u', $Entry.PreviousHead)
                if ($TreeRestore.ExitCode -ne 0) {
                    throw ($TreeRestore.Output -join ' ')
                }
                $HeadResult = Invoke-DevKitScopedGit -RepositoryPath $Entry.Path -Arguments @('rev-parse', 'HEAD')
                $CurrentHead = if ($HeadResult.ExitCode -eq 0) { ([string]$HeadResult.Output | Select-Object -Last 1).Trim() } else { '' }
                if ($CurrentHead -ne $Entry.PreviousHead) {
                    throw "Repository HEAD is '$CurrentHead' instead of '$($Entry.PreviousHead)'."
                }
                $Entry.TreeRestored = $true
            }
            catch {
                $EntryErrors += "tree: $($_.Exception.Message)"
            }
            if ($EntryErrors.Count -eq 0) {
                $RestoredIds += [string]$Entry.Id
                $Details = @("$($Entry.Id): touched=True branchRestored=$([bool]$Entry.RefRestored) treeRestored=$([bool]$Entry.TreeRestored)") + $Details
            }
            else {
                $RollbackErrors += "$($Entry.Id): $($EntryErrors -join '; ')"
                $Details = @("$($Entry.Id): touched=True branchRestored=$([bool]$Entry.RefRestored) treeRestored=$([bool]$Entry.TreeRestored) ($($EntryErrors -join '; '))") + $Details
            }
        }

        if (-not $MutationStarted -or ($MutatedCount -eq 0 -and $null -eq $MetadataCreated)) {
            if ($Original -match 'No files were changed\.$') {
                throw
            }
            throw (New-DevKitExitException -ExitCode 4 -Message "Branch $BranchAction failed: $Original No files were changed. Metadata: unchanged.")
        }
        elseif ($RollbackErrors.Count -eq 0) {
            if ($BranchAction -eq 'create') {
                $RollbackText = "Rollback completed. Removed created branches in reverse order: $($RestoredIds -join ', ')."
            }
            else {
                $RollbackText = "Rollback completed. Restored repositories in reverse order: $($RestoredIds -join ', ')."
            }
        }
        else {
            $AffectedIds = @($Tracked | ForEach-Object { [string]$_.Id })
            $AffectedText = if ($AffectedIds.Count -gt 0) { $AffectedIds -join ', ' } else { 'none' }
            $RollbackText = "Rollback incomplete. Affected repositories: $AffectedText. Repositories: $($Details -join '; '). Errors: $($RollbackErrors -join '; ')."
        }
        throw (New-DevKitExitException -ExitCode 4 -Message "Branch $BranchAction failed: $Original $RollbackText Metadata: $MetadataState.")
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
