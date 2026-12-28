Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Get-DevKitSyncTrackedState {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$RepositoryPath,
        [Parameter(Mandatory = $true)][string]$ErrorContext
    )

    # git diff refreshes and rewrites the index even with GIT_OPTIONAL_LOCKS=0,
    # so read paths derive staged and unstaged state from git status instead.
    $StatusResult = Invoke-DevKitScopedGit -RepositoryPath $RepositoryPath -UseConfiguredAutoCrLf -Arguments @('status', '--porcelain', '--untracked-files=no', '--ignore-submodules=dirty')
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
        Lines    = @($StatusResult.Output | ForEach-Object { [string]$_ } | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) })
    }
}

function Get-DevKitSyncRepositoryStatus {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Id,
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][ValidateSet('root', 'repository', 'devkit')][string]$Role,
        [string]$Kind = 'git',
        [string]$WorkspaceRoot = ''
    )

    if (-not (Test-DevKitGitRepository -Path $Path)) {
        $global:LASTEXITCODE = 0
        return [pscustomobject]@{
            id         = $Id
            path       = $Path
            role       = $Role
            kind       = 'directory'
            branch     = ''
            head       = ''
            staged     = $false
            unstaged   = $false
            dirty      = $false
            inProgress = $false
            pin        = ''
        }
    }

    $BranchResult = Invoke-DevKitScopedGit -RepositoryPath $Path -Arguments @('symbolic-ref', '--quiet', '--short', 'HEAD')
    $Branch = if ($BranchResult.ExitCode -eq 0) { ([string]$BranchResult.Output | Select-Object -Last 1).Trim() } else { '' }
    $HeadResult = Invoke-DevKitScopedGit -RepositoryPath $Path -Arguments @('rev-parse', 'HEAD')
    if ($HeadResult.ExitCode -ne 0) {
        throw "Could not resolve HEAD for repository '$Id' at '$Path'. Create an initial commit or repair the repository before using sync."
    }
    $Head = ([string]$HeadResult.Output | Select-Object -Last 1).Trim()
    $TrackedState = Get-DevKitSyncTrackedState -RepositoryPath $Path -ErrorContext "Could not inspect tracked changes for '$Path'."
    $Unstaged = [bool]$TrackedState.Unstaged
    $Staged = [bool]$TrackedState.Staged
    $Dirty = $Unstaged -or $Staged

    $GitDirResult = Invoke-DevKitScopedGit -RepositoryPath $Path -Arguments @('rev-parse', '--git-dir')
    if ($GitDirResult.ExitCode -ne 0) {
        throw "Could not resolve the Git directory for '$Path'. $($GitDirResult.Output -join ' ')"
    }
    $GitDir = ([string]$GitDirResult.Output | Select-Object -Last 1).Trim()
    if (-not [System.IO.Path]::IsPathRooted($GitDir)) {
        $GitDir = Join-Path $Path $GitDir
    }
    $InProgress = $false
    foreach ($Name in @('MERGE_HEAD', 'CHERRY_PICK_HEAD', 'REVERT_HEAD', 'rebase-merge', 'rebase-apply')) {
        if (Test-Path -LiteralPath (Join-Path $GitDir $Name)) {
            $InProgress = $true
            break
        }
    }

    $Pin = ''
    if ($Role -eq 'repository' -and $Kind -eq 'submodule') {
        if ([string]::IsNullOrWhiteSpace($WorkspaceRoot)) {
            $WorkspaceRoot = Get-DevKitNormalizedPath -Path (Split-Path -Parent $Path)
        }
        $Relative = (Get-DevKitRelativePath -RootPath $WorkspaceRoot -Path $Path) -replace '\\', '/'
        $TreeResult = Invoke-DevKitScopedGit -RepositoryPath $WorkspaceRoot -Arguments @('ls-tree', 'HEAD', '--', $Relative)
        if ($TreeResult.ExitCode -eq 0 -and $TreeResult.Output.Count -gt 0) {
            $Line = ([string]$TreeResult.Output[0]).Trim()
            if ($Line -match '^160000\s+commit\s+([0-9a-f]{40})\t') {
                $Pin = $Matches[1]
            }
        }
    }

    $global:LASTEXITCODE = 0
    return [pscustomobject]@{
        id         = $Id
        path       = $Path
        role       = $Role
        kind       = $Kind
        branch     = $Branch
        head       = $Head
        staged     = $Staged
        unstaged   = $Unstaged
        dirty      = $Dirty
        inProgress = $InProgress
        pin        = $Pin
    }
}

function Get-DevKitSyncWorkspace {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot
    )

    $ConfigPath = Join-Path $ProjectRoot '.devkit/config.json'
    $Config = Read-DevKitConfig -Path $ConfigPath
    $EngineRoot = Get-DevKitEngineRoot -ProjectRoot $ProjectRoot -Config $Config
    $WorkspaceRoot = Get-DevKitWorkspaceRoot -ProjectRoot $ProjectRoot -EngineRoot $EngineRoot -Config $Config

    $Product = Get-DevKitSyncRepositoryStatus -Id 'product' -Path $WorkspaceRoot -Role 'root'
    $Repositories = @()
    foreach ($Repository in @(Get-DevKitProperty -Object $Config -Name 'repositories' -Default @())) {
        $Info = Test-DevKitRepository -Repository $Repository -WorkspaceRoot $WorkspaceRoot -ProjectRoot $ProjectRoot -EngineRoot $EngineRoot -AllowPinDrift
        $Kind = [string](Get-DevKitProperty -Object $Repository -Name 'kind' -Default 'directory')
        $Repositories += Get-DevKitSyncRepositoryStatus -Id $Info.Id -Path $Info.Path -Role 'repository' -Kind $Kind -WorkspaceRoot $WorkspaceRoot
    }
    $DevKit = Get-DevKitSyncRepositoryStatus -Id 'devkit' -Path (Join-Path $ProjectRoot '.devkit') -Role 'devkit'
    $ManifestPath = Get-DevKitPrivateManifestPath -ProjectRoot $ProjectRoot
    $InventoryHash = ''
    if (Test-Path -LiteralPath $ManifestPath -PathType Leaf) {
        $InventoryHash = Get-DevKitFileHash -Path $ManifestPath
    }
    $InventoryResults = @(Get-DevKitInventoryComparison -ProjectRoot $ProjectRoot -AllowPinDrift)

    return [pscustomobject]@{
        Product          = $Product
        Repositories     = $Repositories
        DevKit           = $DevKit
        InventoryHash    = $InventoryHash
        InventoryResults = $InventoryResults
        WorkspaceRoot    = $WorkspaceRoot
        ProjectRoot      = $ProjectRoot
    }
}

function Get-DevKitSyncCheckpoint {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [AllowEmptyString()][string]$Commit = ''
    )

    $RepositoryPath = Join-Path $ProjectRoot '.devkit'
    if ([string]::IsNullOrWhiteSpace($Commit)) {
        $RefResult = Invoke-DevKitScopedGit -RepositoryPath $RepositoryPath -Arguments @('rev-parse', '--verify', 'refs/devkit-sync/state')
        if ($RefResult.ExitCode -ne 0) {
            $global:LASTEXITCODE = 0
            return $null
        }
    }
    else {
        if ($Commit -notmatch '^[0-9a-fA-F]{40}$') {
            throw 'Workspace checkpoint targets must be full 40-character metadata commit ids.'
        }
        $RefResult = Invoke-DevKitScopedGit -RepositoryPath $RepositoryPath -Arguments @('rev-parse', '--verify', ($Commit + '^{commit}'))
        if ($RefResult.ExitCode -ne 0) {
            throw (New-DevKitExitException -ExitCode 4 -Message "Workspace checkpoint is not available locally: '$Commit'.")
        }
    }
    $Commit = ([string]$RefResult.Output | Select-Object -Last 1).Trim()
    if ($Commit -notmatch '^[0-9a-f]{40}$') {
        throw 'Sync metadata ref does not resolve to a valid commit id.'
    }
    $Result = Invoke-DevKitScopedGit -RepositoryPath $RepositoryPath -Arguments @('show', ($Commit + ':checkpoint.json'))
    if ($Result.ExitCode -ne 0) {
        throw "Sync checkpoint metadata could not be read from commit '$Commit'. $($Result.Output -join ' ')"
    }
    $Text = ($Result.Output -join [Environment]::NewLine)
    if ([string]::IsNullOrWhiteSpace($Text)) {
        throw "Sync checkpoint metadata is empty in commit '$Commit'."
    }
    try {
        $Checkpoint = $Text | ConvertFrom-Json -ErrorAction Stop
        $Checkpoint | Add-Member -NotePropertyName 'commit' -NotePropertyValue $Commit -Force
        $global:LASTEXITCODE = 0
        return $Checkpoint
    }
    catch {
        throw "Sync checkpoint metadata is not valid JSON: $($_.Exception.Message)"
    }
}

function Get-DevKitSyncState {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Workspace,
        $Checkpoint
    )

    $Statuses = @($Workspace.Product) + @($Workspace.Repositories) + @($Workspace.DevKit)
    if (@($Statuses | Where-Object { $_.inProgress }).Count -gt 0) {
        return 'operation-in-progress'
    }
    $Ids = @($Statuses | ForEach-Object { $_.id })
    if (@($Ids | Sort-Object -Unique).Count -ne $Ids.Count) {
        return 'ambiguous'
    }
    if (@($Statuses | Where-Object { -not [string]::IsNullOrWhiteSpace($_.pin) -and $_.head -ne $_.pin }).Count -gt 0) {
        return 'pin-drift'
    }
    if (@($Statuses | Where-Object { $_.dirty }).Count -gt 0) {
        return 'dirty'
    }
    if ($null -eq $Checkpoint) {
        return 'unpaired'
    }

    if ([string]$Checkpoint.product.branch -ne [string]$Workspace.Product.branch -or
        [string]$Checkpoint.product.head -ne [string]$Workspace.Product.head -or
        [string]$Checkpoint.devkit.branch -ne [string]$Workspace.DevKit.branch -or
        [string]$Checkpoint.devkit.head -ne [string]$Workspace.DevKit.head -or
        [string]$Checkpoint.inventory.sha256 -ne [string]$Workspace.InventoryHash) {
        return 'external-change'
    }
    foreach ($Repository in @($Checkpoint.repositories)) {
        $Current = @($Workspace.Repositories | Where-Object { $_.id -eq $Repository.id }) | Select-Object -First 1
        if ($null -eq $Current -or [string]$Repository.branch -ne [string]$Current.branch -or [string]$Repository.head -ne [string]$Current.head) {
            return 'external-change'
        }
    }
    if (@($Checkpoint.repositories).Count -ne @($Workspace.Repositories).Count) {
        return 'external-change'
    }
    return 'paired'
}

function New-DevKitSyncMetadataCommit {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Workspace,
        [ValidateSet('adopt', 'reset', 'uncommit', 'commit', 'branch', 'merge', 'cherry-pick', 'rebase')][string]$Operation = 'adopt',
        [AllowEmptyString()][string]$Scope = '',
        [AllowEmptyString()][string]$Target = '',
        [object[]]$Commits = @(),
        [object[]]$Affected = @(),
        [hashtable]$Tracking = $null
    )

    if ($null -ne $Tracking) {
        $Tracking.Commit = ''
        $Tracking.RefUpdated = $false
        $Tracking.Reverted = $false
        $Tracking.RevertFailed = $false
        $Tracking.RevertError = ''
    }
    $ProjectRoot = $Workspace.ProjectRoot
    $RepositoryPath = Join-Path $ProjectRoot '.devkit'
    $PreviousRef = ''
    $RefResult = Invoke-DevKitScopedGit -RepositoryPath $RepositoryPath -Arguments @('rev-parse', '--verify', 'refs/devkit-sync/state')
    if ($RefResult.ExitCode -eq 0) {
        $PreviousRef = ([string]$RefResult.Output | Select-Object -Last 1).Trim()
    }
    $Fields = [ordered]@{
        schema       = 1
        operation    = $Operation
        scope        = $Scope
        target       = $Target
    }
    if ($Operation -eq 'commit') {
        $Fields.commits = @($Commits | ForEach-Object {
            [pscustomobject][ordered]@{
                id       = [string]$_.id
                previous = [string]$_.previous
                head     = [string]$_.head
            }
        })
    }
    if ($Operation -in @('merge', 'cherry-pick', 'rebase')) {
        $Fields.affected = @($Affected | ForEach-Object {
            [pscustomobject][ordered]@{
                id       = [string]$_.id
                previous = [string]$_.previous
                head     = [string]$_.head
                source   = [string]$_.source
            }
        })
    }
    $Fields.adoptedAt = (Get-Date).ToUniversalTime().ToString('o')
    $Fields.parent = $PreviousRef
    $Fields.product = [pscustomobject]@{
        branch = [string]$Workspace.Product.branch
        head   = [string]$Workspace.Product.head
    }
    $Fields.repositories = @($Workspace.Repositories | ForEach-Object {
        [pscustomobject]@{
            id     = [string]$_.id
            branch = [string]$_.branch
            head   = [string]$_.head
            pin    = [string]$_.pin
        }
    })
    $Fields.devkit = [pscustomobject]@{
        branch = [string]$Workspace.DevKit.branch
        head   = [string]$Workspace.DevKit.head
    }
    $Fields.inventory = [pscustomobject]@{
        path   = '.devkit/private/manifest.json'
        sha256 = [string]$Workspace.InventoryHash
    }
    $Checkpoint = [pscustomobject]$Fields

    $StageRoot = Join-Path $RepositoryPath 'sync'
    $StageToken = [guid]::NewGuid().ToString('N')
    $StageName = "checkpoint-$StageToken.json"
    $StageRelative = "sync/$StageName"
    $CheckpointPath = Join-Path $StageRoot $StageName
    $IndexFile = Join-Path $StageRoot "index-$StageToken"
    $Commit = ''
    $RefUpdated = $false

    try {
        $StageItem = Get-Item -LiteralPath $StageRoot -Force -ErrorAction SilentlyContinue
        if ($null -ne $StageItem -and ((Test-DevKitIsLink -Item $StageItem) -or -not $StageItem.PSIsContainer)) {
            throw "Sync staging path must be a real directory, not a link or file: '$StageRoot'"
        }
        New-Item -ItemType Directory -Path $StageRoot -Force | Out-Null
        $Json = $Checkpoint | ConvertTo-Json -Depth 20
        Write-DevKitTextFile -Path $CheckpointPath -Content ($Json + [Environment]::NewLine)
        if (-not (Test-Path -LiteralPath $CheckpointPath -PathType Leaf)) {
            throw "Sync checkpoint file was not created: '$CheckpointPath'"
        }
        $HashResult = Invoke-DevKitScopedGit -RepositoryPath $RepositoryPath -Arguments @('hash-object', '-w', '--', $StageRelative)
        if ($HashResult.ExitCode -ne 0) {
            throw "Could not write sync metadata blob. $($HashResult.Output -join ' ')"
        }
        $Blob = ([string]$HashResult.Output | Select-Object -Last 1).Trim()
        if ($Blob -notmatch '^[0-9a-f]{40}$') {
            throw 'Git did not return a valid sync metadata blob id.'
        }
        $ReadResult = Invoke-DevKitScopedGit -RepositoryPath $RepositoryPath -IndexFile $IndexFile -Arguments @('read-tree', '--empty')
        if ($ReadResult.ExitCode -ne 0) {
            throw "Could not initialize sync metadata index. $($ReadResult.Output -join ' ')"
        }
        $CacheInfo = "100644,$Blob,checkpoint.json"
        $AddResult = Invoke-DevKitScopedGit -RepositoryPath $RepositoryPath -IndexFile $IndexFile -Arguments @('update-index', '--add', '--cacheinfo', $CacheInfo)
        if ($AddResult.ExitCode -ne 0) {
            throw "Could not stage sync metadata checkpoint. $($AddResult.Output -join ' ')"
        }
        $TreeResult = Invoke-DevKitScopedGit -RepositoryPath $RepositoryPath -IndexFile $IndexFile -Arguments @('write-tree')
        if ($TreeResult.ExitCode -ne 0) {
            throw "Could not write sync metadata tree. $($TreeResult.Output -join ' ')"
        }
        $Tree = ([string]$TreeResult.Output | Select-Object -Last 1).Trim()
        $Message = "DevKit sync $Operation " + $(if ([string]::IsNullOrWhiteSpace($Workspace.Product.head)) { 'unborn' } else { $Workspace.Product.head.Substring(0, [Math]::Min(12, $Workspace.Product.head.Length)) })
        $CommitArgs = @('commit-tree', $Tree)
        if (-not [string]::IsNullOrWhiteSpace($PreviousRef)) {
            $CommitArgs += @('-p', $PreviousRef)
        }
        $CommitArgs += @('-m', $Message)
        $CommitResult = Invoke-DevKitScopedGit -RepositoryPath $RepositoryPath -Arguments $CommitArgs
        if ($CommitResult.ExitCode -ne 0) {
            throw "Could not create sync metadata commit. $($CommitResult.Output -join ' ')"
        }
        $Commit = ([string]$CommitResult.Output | Select-Object -Last 1).Trim()
        if ($null -ne $Tracking) {
            $Tracking.Commit = $Commit
        }
        $ExpectedRef = if ([string]::IsNullOrWhiteSpace($PreviousRef)) { '0000000000000000000000000000000000000000' } else { $PreviousRef }
        $UpdateResult = Invoke-DevKitScopedGit -RepositoryPath $RepositoryPath -Arguments @('update-ref', 'refs/devkit-sync/state', $Commit, $ExpectedRef)
        if ($UpdateResult.ExitCode -ne 0) {
            throw "Could not update sync metadata ref without replacing a concurrent checkpoint. $($UpdateResult.Output -join ' ')"
        }
        $RefUpdated = $true
        if ($null -ne $Tracking) {
            $Tracking.RefUpdated = $true
        }
        $Actual = Get-DevKitSyncCheckpoint -ProjectRoot $ProjectRoot -Commit $Commit
        if ($null -eq $Actual) {
            throw 'Sync metadata checkpoint could not be read after update.'
        }
        $global:LASTEXITCODE = 0
        return $Actual
    }
    catch {
        $OriginalError = $_
        $RevertFailure = ''
        if ($RefUpdated -and -not [string]::IsNullOrWhiteSpace($Commit)) {
            $Revert = if (-not [string]::IsNullOrWhiteSpace($PreviousRef)) {
                Invoke-DevKitScopedGit -RepositoryPath $RepositoryPath -Arguments @('update-ref', 'refs/devkit-sync/state', $PreviousRef, $Commit)
            }
            else {
                Invoke-DevKitScopedGit -RepositoryPath $RepositoryPath -Arguments @('update-ref', '-d', 'refs/devkit-sync/state', $Commit)
            }
            if ($Revert.ExitCode -ne 0) {
                $RevertFailure = ($Revert.Output -join ' ')
                if ($null -ne $Tracking) {
                    $Tracking.RevertFailed = $true
                    $Tracking.RevertError = $RevertFailure
                }
            }
            elseif ($null -ne $Tracking) {
                $Tracking.Reverted = $true
            }
        }
        if (-not [string]::IsNullOrWhiteSpace($RevertFailure)) {
            $ExitCode = Get-DevKitErrorExitCode -ErrorRecord $OriginalError
            throw (New-DevKitExitException -ExitCode $ExitCode -Message "$($OriginalError.Exception.Message) The sync metadata ref could not be reverted: $RevertFailure")
        }
        throw
    }
    finally {
        if (Test-Path -LiteralPath $CheckpointPath) {
            Remove-DevKitPath -Path $CheckpointPath
        }
        if (Test-Path -LiteralPath $IndexFile) {
            Remove-DevKitPath -Path $IndexFile
        }
        if (Test-Path -LiteralPath ($IndexFile + '.lock')) {
            Remove-DevKitPath -Path ($IndexFile + '.lock')
        }
    }
}

function Invoke-DevKitSync {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [Parameter(Mandatory = $true)][ValidateSet('status', 'adopt', 'reset', 'uncommit', 'commit', 'branch', 'merge', 'cherry-pick', 'fetch', 'pull', 'push', 'rebase')][string]$SyncAction,
        [AllowEmptyString()][ValidateSet('product', 'devkit', 'workspace')][string]$Scope = '',
        [string]$To = '',
        [switch]$PreserveLocal,
        [AllowEmptyString()][string]$Message = '',
        [AllowEmptyString()][ValidateSet('', 'create', 'switch')][string]$BranchAction = '',
        [AllowEmptyString()][string]$Name = '',
        [AllowEmptyString()][string]$From = '',
        [AllowEmptyString()][string]$ProductCommit = '',
        [AllowEmptyString()][string]$DevkitCommit = '',
        [AllowEmptyCollection()][string[]]$ChildCommit = @(),
        [AllowEmptyString()][string]$Remote = '',
        [AllowEmptyString()][string]$Branch = '',
        [AllowEmptyString()][string]$ProductRemote = '',
        [AllowEmptyString()][string]$DevkitRemote = '',
        [AllowEmptyCollection()][string[]]$ChildRemote = @(),
        [AllowEmptyString()][string]$RebaseOnto = '',
        [switch]$ConfirmHistoryRewrite,
        [switch]$Approve
    )

    $ChildCommitValues = @($ChildCommit | Where-Object { $null -ne $_ } | ForEach-Object { [string]$_ } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    $ChildRemoteValues = @($ChildRemote | Where-Object { $null -ne $_ } | ForEach-Object { [string]$_ } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    $RemoteOptionUsed = (-not [string]::IsNullOrWhiteSpace($Remote)) -or
        (-not [string]::IsNullOrWhiteSpace($Branch)) -or
        (-not [string]::IsNullOrWhiteSpace($ProductRemote)) -or
        (-not [string]::IsNullOrWhiteSpace($DevkitRemote)) -or
        ($ChildRemoteValues.Count -gt 0)
    if ($SyncAction -notin @('fetch', 'pull', 'push') -and $RemoteOptionUsed) {
        throw 'Remote options require -SyncAction fetch, pull or push.'
    }
    $RebaseOptionUsed = (-not [string]::IsNullOrWhiteSpace($RebaseOnto)) -or [bool]$ConfirmHistoryRewrite
    if ($SyncAction -ne 'rebase' -and $RebaseOptionUsed) {
        throw 'Rebase options require -SyncAction rebase.'
    }
    if ($SyncAction -notin @('merge', 'cherry-pick') -and
        (-not [string]::IsNullOrWhiteSpace($ProductCommit) -or
            -not [string]::IsNullOrWhiteSpace($DevkitCommit) -or
            $ChildCommitValues.Count -gt 0)) {
        throw 'Merge and cherry-pick commit options require -SyncAction merge or cherry-pick.'
    }

    if ($SyncAction -ne 'branch' -and
        (-not [string]::IsNullOrWhiteSpace($BranchAction) -or
            -not [string]::IsNullOrWhiteSpace($Name) -or
            -not [string]::IsNullOrWhiteSpace($From))) {
        throw 'Branch options require -SyncAction branch.'
    }

    if ($SyncAction -eq 'branch') {
        if ([string]::IsNullOrWhiteSpace($BranchAction)) {
            throw 'Pass -BranchAction create or switch for branch.'
        }
        if ([string]::IsNullOrWhiteSpace($Name)) {
            throw 'Pass -Name with the local branch name for branch.'
        }
        if ([string]::IsNullOrWhiteSpace($Scope)) {
            throw 'Pass -Scope product, devkit or workspace for branch.'
        }
        if ($PreserveLocal) {
            throw 'Branch does not accept -PreserveLocal; it creates no snapshot and does not reset worktrees.'
        }
        if (-not [string]::IsNullOrWhiteSpace($Message)) {
            throw 'Branch does not accept -Message.'
        }
        if (-not [string]::IsNullOrWhiteSpace($To)) {
            throw 'Branch does not accept -To.'
        }
        if ($BranchAction -eq 'switch' -and -not [string]::IsNullOrWhiteSpace($From)) {
            throw 'Branch switch does not accept -From.'
        }
        $Plan = Get-DevKitSyncBranchPlan -ProjectRoot $ProjectRoot -BranchAction $BranchAction -Name $Name -Scope $Scope -From $From
        if (-not $Approve) {
            Show-DevKitSyncBranchPlan -Plan $Plan
            throw (New-DevKitExitException -ExitCode 3 -Message 'Branch requires -Approve. Review the plan and rerun with -Approve.')
        }
        Invoke-DevKitSyncBranch -Plan $Plan
        return
    }

    if ($SyncAction -eq 'commit') {
        if (-not [string]::IsNullOrWhiteSpace($Scope)) {
            throw 'Commit does not accept -Scope; stage tracked changes to select affected repositories.'
        }
        if ($PreserveLocal) {
            throw 'Commit does not accept -PreserveLocal; it creates no snapshot and does not reset worktrees.'
        }
        if ([string]::IsNullOrWhiteSpace($Message)) {
            throw 'Pass -Message with a non-empty commit message for commit.'
        }
        $Plan = Get-DevKitSyncCommitPlan -ProjectRoot $ProjectRoot -Message $Message
        if (-not $Approve) {
            Show-DevKitSyncCommitPlan -Plan $Plan
            throw (New-DevKitExitException -ExitCode 3 -Message 'Commit requires -Approve. Review the plan and rerun with -Approve.')
        }
        Invoke-DevKitSyncCommit -Plan $Plan
        return
    }

    if ($SyncAction -in @('merge', 'cherry-pick')) {
        $ActionLabel = Get-DevKitSyncMergeActionName -Action $SyncAction
        if ([string]::IsNullOrWhiteSpace($Scope)) {
            throw "Pass -Scope product, devkit or workspace for $($SyncAction)."
        }
        if (-not [string]::IsNullOrWhiteSpace($To)) {
            throw "$ActionLabel does not accept -To."
        }
        if (-not [string]::IsNullOrWhiteSpace($Message)) {
            throw "$ActionLabel does not accept -Message."
        }
        if ($PreserveLocal) {
            throw "$ActionLabel does not accept -PreserveLocal; it creates no local snapshot."
        }
        if ($Scope -eq 'product') {
            if ([string]::IsNullOrWhiteSpace($ProductCommit)) {
                throw "$ActionLabel scope product requires -ProductCommit."
            }
            if (-not [string]::IsNullOrWhiteSpace($DevkitCommit)) {
                throw "$ActionLabel scope product does not accept -DevkitCommit."
            }
            if ($ChildCommitValues.Count -gt 0) {
                throw "$ActionLabel scope product does not accept -ChildCommit."
            }
        }
        elseif ($Scope -eq 'devkit') {
            if ([string]::IsNullOrWhiteSpace($DevkitCommit)) {
                throw "$ActionLabel scope devkit requires -DevkitCommit."
            }
            if (-not [string]::IsNullOrWhiteSpace($ProductCommit)) {
                throw "$ActionLabel scope devkit does not accept -ProductCommit."
            }
            if ($ChildCommitValues.Count -gt 0) {
                throw "$ActionLabel scope devkit does not accept -ChildCommit."
            }
        }
        else {
            if ([string]::IsNullOrWhiteSpace($ProductCommit)) {
                throw "$ActionLabel scope workspace requires -ProductCommit."
            }
            if ([string]::IsNullOrWhiteSpace($DevkitCommit)) {
                throw "$ActionLabel scope workspace requires -DevkitCommit."
            }
        }
        $Plan = Get-DevKitSyncMergePlan -ProjectRoot $ProjectRoot -SyncAction $SyncAction -Scope $Scope -ProductCommit $ProductCommit -DevkitCommit $DevkitCommit -ChildCommit $ChildCommitValues
        if (-not $Approve) {
            Show-DevKitSyncMergePlan -Plan $Plan
            throw (New-DevKitExitException -ExitCode 3 -Message "$ActionLabel requires -Approve. Review the plan and rerun with -Approve.")
        }
        Invoke-DevKitSyncMerge -Plan $Plan
        return
    }

    if ($SyncAction -in @('fetch', 'pull', 'push')) {
        $ActionLabel = Get-DevKitSyncRemoteActionName -Action $SyncAction
        if ([string]::IsNullOrWhiteSpace($Scope)) {
            throw "Pass -Scope product, devkit or workspace for $SyncAction."
        }
        if (-not [string]::IsNullOrWhiteSpace($To)) {
            throw "$ActionLabel does not accept -To."
        }
        if (-not [string]::IsNullOrWhiteSpace($Message)) {
            throw "$ActionLabel does not accept -Message."
        }
        if (-not [string]::IsNullOrWhiteSpace($BranchAction) -or -not [string]::IsNullOrWhiteSpace($Name) -or -not [string]::IsNullOrWhiteSpace($From)) {
            throw "$ActionLabel does not accept branch creation or switch options."
        }
        if (-not [string]::IsNullOrWhiteSpace($ProductCommit) -or -not [string]::IsNullOrWhiteSpace($DevkitCommit) -or $ChildCommitValues.Count -gt 0) {
            throw "$ActionLabel does not accept merge or commit source options."
        }
        if ($PreserveLocal) {
            throw "$ActionLabel does not accept -PreserveLocal; it creates no local snapshot."
        }
        $Plan = Get-DevKitSyncRemotePlan `
            -ProjectRoot $ProjectRoot `
            -SyncAction $SyncAction `
            -Scope $Scope `
            -Remote $Remote `
            -Branch $Branch `
            -ProductRemote $ProductRemote `
            -DevkitRemote $DevkitRemote `
            -ChildRemote $ChildRemoteValues
        if (-not $Approve) {
            Show-DevKitSyncRemotePlan -Plan $Plan
            throw (New-DevKitExitException -ExitCode 3 -Message "$ActionLabel requires -Approve. Review the plan and rerun with -Approve.")
        }
        Invoke-DevKitSyncRemote -Plan $Plan
        return
    }

    if ($SyncAction -eq 'rebase') {
        Assert-DevKitSyncRebaseInteractive
        if ([string]::IsNullOrWhiteSpace($Scope)) {
            throw 'Pass -Scope product, devkit or workspace for rebase.'
        }
        if ([string]::IsNullOrWhiteSpace($RebaseOnto)) {
            throw 'Pass -RebaseOnto with the branch or commit to replay onto.'
        }
        if (-not [string]::IsNullOrWhiteSpace($To)) {
            throw 'Rebase does not accept -To.'
        }
        if (-not [string]::IsNullOrWhiteSpace($Message)) {
            throw 'Rebase does not accept -Message.'
        }
        if (-not [string]::IsNullOrWhiteSpace($BranchAction) -or -not [string]::IsNullOrWhiteSpace($Name) -or -not [string]::IsNullOrWhiteSpace($From)) {
            throw 'Rebase does not accept branch creation or switch options.'
        }
        if (-not [string]::IsNullOrWhiteSpace($ProductCommit) -or -not [string]::IsNullOrWhiteSpace($DevkitCommit) -or $ChildCommitValues.Count -gt 0) {
            throw 'Rebase does not accept merge or commit source options.'
        }
        if ($PreserveLocal) {
            throw 'Rebase does not accept -PreserveLocal; it creates no local snapshot.'
        }
        $Plan = Get-DevKitSyncRebasePlan -ProjectRoot $ProjectRoot -Scope $Scope -RebaseOnto $RebaseOnto
        if (-not $Approve) {
            Show-DevKitSyncRebasePlan -Plan $Plan
            throw (New-DevKitExitException -ExitCode 3 -Message 'Rebase requires -Approve. Review the plan and rerun with -Approve -ConfirmHistoryRewrite.')
        }
        if (-not $ConfirmHistoryRewrite) {
            Show-DevKitSyncRebasePlan -Plan $Plan
            throw (New-DevKitExitException -ExitCode 3 -Message 'Rebase rewrites history and changes existing commit ids. Rerun with -Approve -ConfirmHistoryRewrite to confirm.')
        }
        Invoke-DevKitSyncRebase -Plan $Plan
        return
    }

    if ($SyncAction -in @('reset', 'uncommit')) {
        if ([string]::IsNullOrWhiteSpace($Scope)) {
            throw 'Pass -Scope product, devkit or workspace for reset and uncommit.'
        }
        if ([string]::IsNullOrWhiteSpace($To)) {
            throw 'Pass -To with the full target commit or workspace checkpoint id.'
        }
        $Plan = Get-DevKitSyncResetPlan -ProjectRoot $ProjectRoot -SyncAction $SyncAction -Scope $Scope -To $To
        if (-not $Approve -or -not $PreserveLocal) {
            Show-DevKitSyncResetPlan -Plan $Plan
            $Missing = @()
            if (-not $Approve) { $Missing += '-Approve' }
            if (-not $PreserveLocal) { $Missing += '-PreserveLocal' }
            $Required = if ($Missing.Count -eq 2) { 'both -Approve and -PreserveLocal' } else { $Missing[0] }
            throw (New-DevKitExitException -ExitCode 3 -Message "Scoped reset and uncommit require $Required. Review the plan and rerun with both -Approve and -PreserveLocal.")
        }
        Invoke-DevKitSyncReset -Plan $Plan
        return
    }

    $Workspace = Get-DevKitSyncWorkspace -ProjectRoot $ProjectRoot
    $Checkpoint = Get-DevKitSyncCheckpoint -ProjectRoot $ProjectRoot
    $State = Get-DevKitSyncState -Workspace $Workspace -Checkpoint $Checkpoint

    $CheckpointId = if ($null -eq $Checkpoint) { 'none' } else { [string]$Checkpoint.commit }
    Write-Host "  Checkpoint: $CheckpointId"
    foreach ($Repository in @($Workspace.Product) + @($Workspace.Repositories) + @($Workspace.DevKit)) {
        $DisplayPath = (Get-DevKitRelativePath -RootPath $Workspace.ProjectRoot -Path $Repository.path) -replace '\\', '/'
        Write-Host ("  {0}  {1}  {2}  {3}  {4}" -f $Repository.id, $Repository.kind, $Repository.branch, $Repository.head, $DisplayPath)
        Write-Host ("    staged={0} unstaged={1} operation-in-progress={2} pin={3}" -f $Repository.staged, $Repository.unstaged, $Repository.inProgress, $Repository.pin)
    }
    Write-Host "  Inventory digest: $($Workspace.InventoryHash)"
    if (@($Workspace.InventoryResults).Count -eq 0) {
        Write-Host '  Inventory: current'
    }
    else {
        foreach ($Result in @($Workspace.InventoryResults)) {
            Write-Host ("  Inventory {0} {1} {2}" -f $Result.State, $Result.Path, $Result.Detail)
        }
        Write-Host "  Inventory differences: $(@($Workspace.InventoryResults).Count). Review them with devkit inventory -InventoryAction status."
    }
    Write-Host "  State: $State"
    $Hint = switch ($State) {
        'unpaired' { 'Review the current state, then run devkit sync -SyncAction adopt -Approve to anchor it.' }
        'external-change' { 'Review the direct Git change. Adopt it explicitly or use an owner-approved recovery workflow.' }
        'dirty' { 'Commit or stash tracked changes, then rerun status.' }
        'operation-in-progress' { 'Finish or abort the in-progress Git operation before adoption.' }
        'ambiguous' { 'Reconcile duplicate repository identities before adoption.' }
        'pin-drift' { 'Align the child HEAD and root gitlink through an explicit owner decision; DevKit will not move it.' }
        default { '' }
    }
    if (-not [string]::IsNullOrWhiteSpace($Hint)) {
        Write-Host "  Hint: $Hint"
    }

    if ($SyncAction -eq 'status') {
        $global:LASTEXITCODE = 0
        return
    }

    if ($State -eq 'dirty') {
        throw (New-DevKitExitException -ExitCode 4 -Message 'Adoption requires clean tracked worktrees. Review and commit or stash tracked changes first.')
    }
    if ($State -eq 'operation-in-progress') {
        throw (New-DevKitExitException -ExitCode 4 -Message 'Adoption is blocked while a merge, rebase, cherry-pick or revert is in progress. Finish it first.')
    }
    if ($State -eq 'ambiguous') {
        throw (New-DevKitExitException -ExitCode 4 -Message 'Adoption found ambiguous repository identities. Reconcile the workspace configuration first.')
    }
    if ($State -eq 'pin-drift') {
        throw (New-DevKitExitException -ExitCode 4 -Message 'Adoption found submodule pin drift. Align child commits to the recorded gitlinks before adopting; DevKit will not move them automatically.')
    }
    if ($State -eq 'paired') {
        Write-Host 'Workspace is already adopted; no new checkpoint was written.'
        $global:LASTEXITCODE = 0
        return
    }
    if (-not $Approve) {
        throw (New-DevKitExitException -ExitCode 3 -Message 'Adoption writes private sync metadata. Rerun with -Approve after reviewing status.')
    }

    $Created = New-DevKitSyncMetadataCommit -Workspace $Workspace
    $VerifiedState = Get-DevKitSyncState -Workspace $Workspace -Checkpoint $Created
    if ($VerifiedState -ne 'paired') {
        throw "Adoption verification failed: expected paired, got $VerifiedState."
    }
    Write-Host "Workspace adopted: $VerifiedState"
}
