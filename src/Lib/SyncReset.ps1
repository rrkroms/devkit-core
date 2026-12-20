Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Save-DevKitSyncLocalItem {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [Parameter(Mandatory = $true)][string]$SourcePath,
        [Parameter(Mandatory = $true)][string]$SnapshotRoot
    )

    $Item = Get-Item -LiteralPath $SourcePath -Force -ErrorAction Stop
    $Relative = (Get-DevKitRelativePath -RootPath $ProjectRoot -Path $SourcePath) -replace '\\', '/'
    $Destination = Join-Path $SnapshotRoot $Relative
    $Parent = Split-Path -Parent $Destination
    if (-not (Test-Path -LiteralPath $Parent -PathType Container)) {
        New-Item -ItemType Directory -Path $Parent -Force | Out-Null
    }

    if (Test-DevKitIsLink -Item $Item) {
        $Target = Get-DevKitLinkTarget -Path $SourcePath
        if ([string]::IsNullOrWhiteSpace([string]$Target)) {
            throw "Local snapshot cannot record a link without a target: '$SourcePath'"
        }
        $Kind = if ($Item.PSIsContainer) { 'directory-link' } else { 'file-link' }
        return [pscustomobject]@{
            path = $Relative
            backup = ''
            kind = $Kind
            target = $Target
            sha256 = ''
        }
    }

    if ($Item.PSIsContainer) {
        New-Item -ItemType Directory -Path $Destination -Force | Out-Null
        $Entries = @([pscustomobject]@{
            path = $Relative
            backup = $Relative
            kind = 'directory'
            target = ''
            sha256 = ''
        })
        foreach ($Child in @(Get-ChildItem -LiteralPath $SourcePath -Force | Sort-Object Name)) {
            $Entries += @(Save-DevKitSyncLocalItem -ProjectRoot $ProjectRoot -SourcePath $Child.FullName -SnapshotRoot $SnapshotRoot)
        }
        return $Entries
    }

    Copy-Item -LiteralPath $SourcePath -Destination $Destination -Force
    $SourceHash = Get-DevKitFileHash -Path $SourcePath
    $BackupHash = Get-DevKitFileHash -Path $Destination
    if ($SourceHash -ne $BackupHash) {
        throw "Local snapshot hash verification failed for '$Relative'."
    }
    return [pscustomobject]@{
        path = $Relative
        backup = $Relative
        kind = 'file'
        target = ''
        sha256 = $SourceHash
    }
}

function Assert-DevKitSyncLocalSnapshot {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Snapshot
    )

    foreach ($Entry in @($Snapshot.Entries)) {
        $BackupPath = Join-Path $Snapshot.Root $Entry.backup
        if ($Entry.kind -eq 'file') {
            if (-not (Test-Path -LiteralPath $BackupPath -PathType Leaf)) {
                throw "Snapshot file is missing: '$BackupPath'"
            }
            if ((Get-DevKitFileHash -Path $BackupPath) -ne $Entry.sha256) {
                throw "Snapshot file hash differs: '$BackupPath'"
            }
        }
        elseif ($Entry.kind -in @('file-link', 'directory-link')) {
            if ([string]::IsNullOrWhiteSpace([string]$Entry.target)) {
                throw "Snapshot link entry has no target: '$($Entry.path)'"
            }
            if (-not [string]::IsNullOrWhiteSpace([string]$Entry.backup) -and
                (Get-DevKitLinkTarget -Path $BackupPath) -ne $Entry.target) {
                throw "Snapshot link target differs: '$BackupPath'"
            }
        }
        elseif (-not (Test-Path -LiteralPath $BackupPath -PathType Container)) {
            throw "Snapshot directory is missing: '$BackupPath'"
        }
    }
}

function Get-DevKitSyncCollectedSourceLinks {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot
    )

    $ManifestPath = Get-DevKitPrivateManifestPath -ProjectRoot $ProjectRoot
    if (-not (Test-Path -LiteralPath $ManifestPath -PathType Leaf)) {
        return @()
    }
    $Manifest = Read-DevKitPrivateManifest -ProjectRoot $ProjectRoot
    $Links = @()
    foreach ($Entry in @(Get-DevKitPrivateEntries -Manifest $Manifest)) {
        if ($Entry.status -ne 'linked') {
            continue
        }
        if ([string]::IsNullOrWhiteSpace($Entry.source) -or [string]::IsNullOrWhiteSpace($Entry.destination)) {
            throw "Private data manifest entry '$($Entry.id)' is linked but incomplete. Run devkit private verify."
        }
        $Relative = ($Entry.source -replace '\\', '/')
        $SourcePath = Join-Path $ProjectRoot $Relative
        $TargetPath = Get-DevKitNormalizedPath -Path (Join-Path $ProjectRoot $Entry.destination)
        $SourceItem = Get-Item -LiteralPath $SourcePath -Force -ErrorAction SilentlyContinue
        if ($null -ne $SourceItem) {
            if (-not (Test-DevKitIsLink -Item $SourceItem)) {
                throw "Collected private source is not its recorded link: '$Relative'. Run devkit private verify."
            }
            if ((Get-DevKitLinkTarget -Path $SourcePath) -ne $TargetPath) {
                throw "Collected private source link points elsewhere: '$Relative'. Run devkit private verify."
            }
        }
        $Kind = if ($Entry.kind -eq 'directory') { 'directory-link' } else { 'file-link' }
        $Links += [pscustomobject]@{
            path   = $Relative
            backup = ''
            kind   = $Kind
            target = $TargetPath
            sha256 = ''
        }
    }
    return $Links
}

function New-DevKitSyncLocalSnapshot {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot
    )

    $RepositoryPath = Join-Path $ProjectRoot '.devkit'
    $Id = 'sync-' + [guid]::NewGuid().ToString('N')
    $StagingRoot = Join-Path ([System.IO.Path]::GetTempPath()) $Id
    $FinalRoot = Join-Path $RepositoryPath ('backups/' + $Id)
    if ((Test-Path -LiteralPath $StagingRoot) -or (Test-Path -LiteralPath $FinalRoot)) {
        throw "Sync snapshot path already exists: '$FinalRoot'"
    }
    New-Item -ItemType Directory -Path $StagingRoot -Force | Out-Null
    try {
        $Entries = @()
        $Seen = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
        foreach ($Relative in @('profile/tools', 'config.local.json', 'reports/git.log', 'mounts')) {
            $SourcePath = Join-Path $RepositoryPath $Relative
            if (Test-Path -LiteralPath $SourcePath) {
                foreach ($Saved in @(Save-DevKitSyncLocalItem -ProjectRoot $ProjectRoot -SourcePath $SourcePath -SnapshotRoot $StagingRoot)) {
                    [void]$Seen.Add([string]$Saved.path)
                    $Entries += $Saved
                }
            }
        }
        foreach ($Link in @(Get-DevKitSyncCollectedSourceLinks -ProjectRoot $ProjectRoot)) {
            if ($Seen.Add([string]$Link.path)) {
                $Entries += $Link
            }
        }
        $Snapshot = [pscustomobject]@{
            Id = $Id
            Root = $StagingRoot
            FinalRoot = $FinalRoot
            Entries = $Entries
        }
        $Manifest = [pscustomobject][ordered]@{
            schema = 1
            id = $Id
            createdAt = (Get-Date).ToUniversalTime().ToString('o')
            entries = $Entries
        }
        Write-DevKitTextFile -Path (Join-Path $StagingRoot 'manifest.json') -Content (($Manifest | ConvertTo-Json -Depth 20) + [Environment]::NewLine)
        Assert-DevKitSyncLocalSnapshot -Snapshot $Snapshot
        return $Snapshot
    }
    catch {
        if (Test-Path -LiteralPath $StagingRoot) {
            Remove-DevKitTree -Path $StagingRoot
        }
        throw
    }
}

function Restore-DevKitSyncLocalSnapshot {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [Parameter(Mandatory = $true)]$Snapshot
    )

    Assert-DevKitSyncLocalSnapshot -Snapshot $Snapshot
    foreach ($Entry in @($Snapshot.Entries | Sort-Object { $_.path.Length })) {
        $SourcePath = Join-Path $ProjectRoot $Entry.path
        $BackupPath = Join-Path $Snapshot.Root $Entry.backup
        if ($Entry.kind -eq 'directory') {
            if (-not (Test-Path -LiteralPath $SourcePath -PathType Container)) {
                New-Item -ItemType Directory -Path $SourcePath -Force | Out-Null
            }
            continue
        }
        if ($Entry.kind -eq 'file') {
            $Matches = $false
            if (Test-Path -LiteralPath $SourcePath -PathType Leaf) {
                $SourceItem = Get-Item -LiteralPath $SourcePath -Force
                if (-not (Test-DevKitIsLink -Item $SourceItem)) {
                    $Matches = (Get-DevKitFileHash -Path $SourcePath) -eq $Entry.sha256
                }
            }
            if (-not $Matches) {
                if (Test-Path -LiteralPath $SourcePath) {
                    $SourceItem = Get-Item -LiteralPath $SourcePath -Force
                    if (Test-DevKitIsLink -Item $SourceItem) {
                        Remove-DevKitPath -Path $SourcePath
                    }
                }
                $Parent = Split-Path -Parent $SourcePath
                if (-not (Test-Path -LiteralPath $Parent -PathType Container)) {
                    New-Item -ItemType Directory -Path $Parent -Force | Out-Null
                }
                Copy-Item -LiteralPath $BackupPath -Destination $SourcePath -Force
            }
            if ((Get-DevKitFileHash -Path $SourcePath) -ne $Entry.sha256) {
                throw "Restored local file hash differs: '$SourcePath'"
            }
            continue
        }

        $Matches = (Test-Path -LiteralPath $SourcePath) -and (Get-DevKitLinkTarget -Path $SourcePath) -eq $Entry.target
        if (-not $Matches) {
            if (Test-Path -LiteralPath $SourcePath) {
                $SourceItem = Get-Item -LiteralPath $SourcePath -Force
                if (-not (Test-DevKitIsLink -Item $SourceItem)) {
                    throw "Refusing to replace an unexpected real local path with a link: '$SourcePath'"
                }
                Remove-DevKitPath -Path $SourcePath
            }
            $Parent = Split-Path -Parent $SourcePath
            if (-not (Test-Path -LiteralPath $Parent -PathType Container)) {
                New-Item -ItemType Directory -Path $Parent -Force | Out-Null
            }
            if ($Entry.kind -eq 'directory-link') {
                $null = New-DevKitDirectoryLink -LinkPath $SourcePath -TargetPath $Entry.target
            }
            else {
                $null = New-DevKitFileLink -LinkPath $SourcePath -TargetPath $Entry.target
            }
        }
        if ((Get-DevKitLinkTarget -Path $SourcePath) -ne $Entry.target) {
            throw "Restored local link target differs: '$SourcePath'"
        }
    }
}

function Complete-DevKitSyncLocalSnapshot {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Snapshot
    )

    Assert-DevKitSyncLocalSnapshot -Snapshot $Snapshot
    $BackupParent = Split-Path -Parent $Snapshot.FinalRoot
    $ParentItem = Get-Item -LiteralPath $BackupParent -Force -ErrorAction SilentlyContinue
    if ($null -ne $ParentItem -and (Test-DevKitIsLink -Item $ParentItem)) {
        throw "Sync backup parent must be a real directory: '$BackupParent'"
    }
    if (Test-Path -LiteralPath $Snapshot.FinalRoot) {
        throw "Sync snapshot destination already exists: '$($Snapshot.FinalRoot)'"
    }
    New-Item -ItemType Directory -Path $BackupParent -Force | Out-Null
    Move-Item -LiteralPath $Snapshot.Root -Destination $Snapshot.FinalRoot
    $Snapshot.Root = $Snapshot.FinalRoot
    Assert-DevKitSyncLocalSnapshot -Snapshot $Snapshot
}

function Assert-DevKitSyncResetTarget {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Repository,
        [Parameter(Mandatory = $true)][string]$Target
    )

    if ($Target -notmatch '^[0-9a-fA-F]{40}$') {
        throw 'Reset and uncommit targets must be full 40-character commit ids.'
    }
    $CommitResult = Invoke-DevKitScopedGit -RepositoryPath $Repository.path -Arguments @('rev-parse', '--verify', ($Target + '^{commit}'))
    if ($CommitResult.ExitCode -ne 0) {
        throw (New-DevKitExitException -ExitCode 4 -Message "Target commit is not available locally: '$Target'. Fetch or create it through an approved owner workflow first.")
    }
    $Resolved = ([string]$CommitResult.Output | Select-Object -Last 1).Trim()
    if ($Resolved -ne $Target.ToLowerInvariant()) {
        throw (New-DevKitExitException -ExitCode 4 -Message "Target does not resolve to the requested commit: '$Target'.")
    }
    $Ancestor = Invoke-DevKitScopedGit -RepositoryPath $Repository.path -Arguments @('merge-base', '--is-ancestor', $Target, $Repository.head)
    if ($Ancestor.ExitCode -eq 1) {
        throw (New-DevKitExitException -ExitCode 4 -Message "Target '$Target' is not an ancestor of repository '$($Repository.id)' HEAD.")
    }
    if ($Ancestor.ExitCode -ne 0) {
        throw "Could not verify target ancestry for repository '$($Repository.id)'. $($Ancestor.Output -join ' ')"
    }
}

function Assert-DevKitSyncWorkspaceTarget {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Workspace,
        [Parameter(Mandatory = $true)][string]$To,
        [Parameter(Mandatory = $true)]$CurrentCheckpoint
    )

    if ($To -notmatch '^[0-9a-fA-F]{40}$') {
        throw 'Workspace checkpoint targets must be full 40-character metadata commit ids.'
    }
    try {
        $Target = Get-DevKitSyncCheckpoint -ProjectRoot $Workspace.ProjectRoot -Commit $To
    }
    catch {
        $ExitCode = Get-DevKitErrorExitCode -ErrorRecord $_
        if ($ExitCode -eq 4) {
            throw
        }
        throw (New-DevKitExitException -ExitCode 4 -Message "Workspace target '$To' is not a complete DevKit sync checkpoint: $($_.Exception.Message)")
    }
    $TargetCommit = [string](Get-DevKitProperty -Object $Target -Name 'commit' -Default '')
    if ($TargetCommit -ne $To.ToLowerInvariant()) {
        throw (New-DevKitExitException -ExitCode 4 -Message "Workspace target '$To' did not resolve to the requested metadata commit.")
    }
    $Schema = [int](Get-DevKitProperty -Object $Target -Name 'schema' -Default 0)
    $Inventory = Get-DevKitProperty -Object $Target -Name 'inventory'
    $InventoryHash = [string](Get-DevKitProperty -Object $Inventory -Name 'sha256' -Default '')
    if ($Schema -ne 1 -or $InventoryHash -notmatch '^[0-9a-f]{64}$') {
        throw (New-DevKitExitException -ExitCode 4 -Message 'Workspace target is not a complete schema 1 checkpoint with an inventory digest.')
    }
    $TargetProduct = Get-DevKitProperty -Object $Target -Name 'product'
    $TargetDevKit = Get-DevKitProperty -Object $Target -Name 'devkit'
    $TargetProductBranch = [string](Get-DevKitProperty -Object $TargetProduct -Name 'branch' -Default '')
    $TargetProductHead = [string](Get-DevKitProperty -Object $TargetProduct -Name 'head' -Default '')
    $TargetDevKitBranch = [string](Get-DevKitProperty -Object $TargetDevKit -Name 'branch' -Default '')
    $TargetDevKitHead = [string](Get-DevKitProperty -Object $TargetDevKit -Name 'head' -Default '')
    if ($TargetProductHead -notmatch '^[0-9a-f]{40}$' -or $TargetDevKitHead -notmatch '^[0-9a-f]{40}$') {
        throw (New-DevKitExitException -ExitCode 4 -Message 'Workspace target is missing a product or private HEAD.')
    }
    if ($Workspace.Product.kind -ne 'git' -or [string]::IsNullOrWhiteSpace($Workspace.Product.branch) -or
        $Workspace.DevKit.kind -ne 'git' -or [string]::IsNullOrWhiteSpace($Workspace.DevKit.branch)) {
        throw (New-DevKitExitException -ExitCode 4 -Message 'Workspace reset requires attached product and private Git branches.')
    }
    if ($TargetProductBranch -ne [string]$Workspace.Product.branch -or
        $TargetDevKitBranch -ne [string]$Workspace.DevKit.branch) {
        throw (New-DevKitExitException -ExitCode 4 -Message 'Workspace target branches differ from current branches. Use the separate branch workflow instead of reset.')
    }
    Assert-DevKitSyncResetTarget -Repository $Workspace.Product -Target $TargetProductHead
    Assert-DevKitSyncResetTarget -Repository $Workspace.DevKit -Target $TargetDevKitHead

    $CurrentRepositories = @($Workspace.Repositories)
    $TargetRepositories = @(Get-DevKitProperty -Object $Target -Name 'repositories' -Default @())
    $CurrentIds = @($CurrentRepositories | ForEach-Object { [string]$_.id } | Sort-Object)
    $TargetIds = @($TargetRepositories | ForEach-Object { [string](Get-DevKitProperty -Object $_ -Name 'id' -Default '') } | Sort-Object)
    if (($CurrentIds -join ',') -ne ($TargetIds -join ',') -or
        @($TargetIds | Sort-Object -Unique).Count -ne $TargetIds.Count) {
        throw (New-DevKitExitException -ExitCode 4 -Message 'Workspace target repository mappings are missing, duplicate or different from current configuration.')
    }
    foreach ($Repository in $CurrentRepositories) {
        if ($Repository.kind -notin @('git', 'submodule') -or [string]::IsNullOrWhiteSpace($Repository.branch)) {
            throw (New-DevKitExitException -ExitCode 4 -Message "Workspace reset requires an attached Git repository for '$($Repository.id)'.")
        }
        $Recorded = @($TargetRepositories | Where-Object { [string](Get-DevKitProperty -Object $_ -Name 'id' -Default '') -eq [string]$Repository.id }) | Select-Object -First 1
        $RecordedBranch = [string](Get-DevKitProperty -Object $Recorded -Name 'branch' -Default '')
        $RecordedHead = [string](Get-DevKitProperty -Object $Recorded -Name 'head' -Default '')
        $RecordedPin = [string](Get-DevKitProperty -Object $Recorded -Name 'pin' -Default '')
        if ([string]::IsNullOrWhiteSpace($RecordedBranch) -or $RecordedHead -notmatch '^[0-9a-f]{40}$') {
            throw (New-DevKitExitException -ExitCode 4 -Message "Workspace target mapping for repository '$($Repository.id)' is incomplete.")
        }
        if ($RecordedBranch -ne [string]$Repository.branch) {
            throw (New-DevKitExitException -ExitCode 4 -Message "Workspace target branch differs for repository '$($Repository.id)'.")
        }
        Assert-DevKitSyncResetTarget -Repository $Repository -Target $RecordedHead
        if ($Repository.kind -eq 'submodule') {
            if ($RecordedPin -ne $RecordedHead) {
                throw (New-DevKitExitException -ExitCode 4 -Message "Workspace target has ambiguous pin data for submodule '$($Repository.id)'.")
            }
            $Relative = (Get-DevKitRelativePath -RootPath $Workspace.WorkspaceRoot -Path $Repository.path) -replace '\\', '/'
            $Tree = Invoke-DevKitScopedGit -RepositoryPath $Workspace.WorkspaceRoot -Arguments @('ls-tree', $TargetProductHead, '--', $Relative)
            $Line = if ($Tree.ExitCode -eq 0 -and $Tree.Output.Count -gt 0) { ([string]$Tree.Output[0]).Trim() } else { '' }
            if ($Line -notmatch '^160000\s+commit\s+([0-9a-f]{40})\t' -or $Matches[1] -ne $RecordedPin) {
                throw (New-DevKitExitException -ExitCode 4 -Message "Workspace target root gitlink does not match child '$($Repository.id)'.")
            }
        }
    }
    $CurrentCommit = [string](Get-DevKitProperty -Object $CurrentCheckpoint -Name 'commit' -Default '')
    $Ancestry = Invoke-DevKitScopedGit -RepositoryPath $Workspace.DevKit.path -Arguments @('merge-base', '--is-ancestor', $TargetCommit, $CurrentCommit)
    if ($Ancestry.ExitCode -eq 1) {
        throw (New-DevKitExitException -ExitCode 4 -Message "Workspace checkpoint '$To' is not an ancestor of the current sync metadata state.")
    }
    if ($Ancestry.ExitCode -ne 0) {
        throw "Could not verify workspace checkpoint ancestry. $($Ancestry.Output -join ' ')"
    }
    return $Target
}

function Assert-DevKitSyncResetPreflight {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Workspace,
        [Parameter(Mandatory = $true)][ValidateSet('reset', 'uncommit')][string]$SyncAction,
        [Parameter(Mandatory = $true)][ValidateSet('product', 'devkit', 'workspace')][string]$Scope,
        [Parameter(Mandatory = $true)][string]$To
    )

    $Statuses = @($Workspace.Product) + @($Workspace.Repositories) + @($Workspace.DevKit)
    if (@($Statuses | Where-Object { $_.inProgress }).Count -gt 0) {
        throw (New-DevKitExitException -ExitCode 4 -Message 'Reset requires no merge, rebase, cherry-pick or revert in progress.')
    }
    $Ids = @($Statuses | ForEach-Object { $_.id })
    if (@($Ids | Sort-Object -Unique).Count -ne $Ids.Count) {
        throw (New-DevKitExitException -ExitCode 4 -Message 'Reset found ambiguous repository identities.')
    }
    foreach ($Status in $Statuses) {
        if ($Status.kind -in @('git', 'submodule') -and
            ([string]::IsNullOrWhiteSpace([string]$Status.branch) -or [string]::IsNullOrWhiteSpace([string]$Status.head))) {
            throw (New-DevKitExitException -ExitCode 4 -Message "Reset requires attached Git branches and resolved HEADs in every workspace repository; '$($Status.id)' is detached or unresolved.")
        }
    }
    if (@($Statuses | Where-Object { -not [string]::IsNullOrWhiteSpace($_.pin) -and $_.head -ne $_.pin }).Count -gt 0) {
        throw (New-DevKitExitException -ExitCode 4 -Message 'Reset found existing submodule pin drift. Reconcile it through an owner decision first.')
    }
    if (@($Statuses | Where-Object { $_.dirty }).Count -gt 0) {
        throw (New-DevKitExitException -ExitCode 4 -Message 'Reset requires clean tracked worktrees in every workspace repository.')
    }
    $Checkpoint = Get-DevKitSyncCheckpoint -ProjectRoot $Workspace.ProjectRoot
    if ($null -eq $Checkpoint) {
        throw (New-DevKitExitException -ExitCode 4 -Message 'Reset requires an existing sync metadata checkpoint. Adopt the current state first.')
    }
    if ($Scope -eq 'workspace') {
        $TargetCheckpoint = Assert-DevKitSyncWorkspaceTarget -Workspace $Workspace -To $To -CurrentCheckpoint $Checkpoint
        return [pscustomobject]@{ Current = $Checkpoint; Target = $TargetCheckpoint }
    }

    $TargetRepository = if ($Scope -eq 'product') { $Workspace.Product } else { $Workspace.DevKit }
    if ($TargetRepository.kind -ne 'git' -or [string]::IsNullOrWhiteSpace($TargetRepository.branch)) {
        throw (New-DevKitExitException -ExitCode 4 -Message "$Scope reset requires an attached branch with a resolved HEAD.")
    }
    Assert-DevKitSyncResetTarget -Repository $TargetRepository -Target $To
    if ($Scope -eq 'product') {
        foreach ($Repository in @($Workspace.Repositories | Where-Object { $_.kind -eq 'submodule' })) {
            $Relative = (Get-DevKitRelativePath -RootPath $Workspace.WorkspaceRoot -Path $Repository.path) -replace '\\', '/'
            $Tree = Invoke-DevKitScopedGit -RepositoryPath $Workspace.WorkspaceRoot -Arguments @('ls-tree', $To, '--', $Relative)
            $Line = if ($Tree.ExitCode -eq 0 -and $Tree.Output.Count -gt 0) { ([string]$Tree.Output[0]).Trim() } else { '' }
            if ($Line -notmatch '^160000\s+commit\s+([0-9a-f]{40})\t') {
                throw (New-DevKitExitException -ExitCode 4 -Message "Product target has no unambiguous gitlink for submodule '$($Repository.id)'.")
            }
            if ($Matches[1] -ne $Repository.head) {
                throw (New-DevKitExitException -ExitCode 4 -Message "Product reset would leave submodule '$($Repository.id)' at a different pin. Use an explicit child decision or workspace reset; DevKit will not move it implicitly.")
            }
        }
    }
    return [pscustomobject]@{ Current = $Checkpoint; Target = $null }
}

function Assert-DevKitSyncWorkspaceUnchanged {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$InitialWorkspace,
        [Parameter(Mandatory = $true)]$CurrentWorkspace,
        [Parameter(Mandatory = $true)]$InitialCheckpoint,
        [Parameter(Mandatory = $true)]$CurrentCheckpoint
    )

    if ([string]$CurrentCheckpoint.commit -ne [string]$InitialCheckpoint.commit) {
        throw (New-DevKitExitException -ExitCode 4 -Message 'Sync metadata changed while acquiring the operation lock. No files were changed.')
    }
    $InitialStatuses = @($InitialWorkspace.Product) + @($InitialWorkspace.Repositories) + @($InitialWorkspace.DevKit)
    $CurrentStatuses = @($CurrentWorkspace.Product) + @($CurrentWorkspace.Repositories) + @($CurrentWorkspace.DevKit)
    if ($CurrentStatuses.Count -ne $InitialStatuses.Count) {
        throw (New-DevKitExitException -ExitCode 4 -Message 'Workspace repository mappings changed while acquiring the operation lock. No files were changed.')
    }
    $CurrentById = @{}
    foreach ($Status in $CurrentStatuses) {
        $CurrentById[[string]$Status.id] = $Status
    }
    foreach ($Initial in $InitialStatuses) {
        $Id = [string]$Initial.id
        if (-not $CurrentById.ContainsKey($Id)) {
            throw (New-DevKitExitException -ExitCode 4 -Message "Workspace repository '$Id' changed while acquiring the operation lock. No files were changed.")
        }
        $Current = $CurrentById[$Id]
        foreach ($Field in @('path', 'role', 'kind', 'branch', 'head', 'pin')) {
            if ([string]$Current.$Field -ne [string]$Initial.$Field) {
                throw (New-DevKitExitException -ExitCode 4 -Message "Workspace repository '$Id' $Field changed from '$([string]$Initial.$Field)' to '$([string]$Current.$Field)' while acquiring the operation lock. No files were changed.")
            }
        }
    }
}

function Enter-DevKitSyncOperationLock {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot
    )

    $SyncRoot = Join-Path $ProjectRoot '.devkit/sync'
    $Item = Get-Item -LiteralPath $SyncRoot -Force -ErrorAction SilentlyContinue
    if ($null -ne $Item -and ((Test-DevKitIsLink -Item $Item) -or -not $Item.PSIsContainer)) {
        throw (New-DevKitExitException -ExitCode 4 -Message "Sync lock directory must be a real directory: '$SyncRoot'")
    }
    New-Item -ItemType Directory -Path $SyncRoot -Force | Out-Null
    $Path = Join-Path $SyncRoot 'operation.lock'
    try {
        $Stream = New-Object System.IO.FileStream($Path, [System.IO.FileMode]::CreateNew, [System.IO.FileAccess]::ReadWrite, [System.IO.FileShare]::None)
    }
    catch {
        throw (New-DevKitExitException -ExitCode 4 -Message "Another sync operation is active or left a lock at '$Path'. Review and remove a stale lock only after confirming no operation is running.")
    }
    return [pscustomobject]@{ Path = $Path; Stream = $Stream }
}

function Reset-DevKitSyncRepositoryHard {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Repository,
        [Parameter(Mandatory = $true)][string]$Target
    )

    $Result = Invoke-DevKitScopedGit -RepositoryPath $Repository.path -Arguments @('reset', '--hard', $Target)
    if ($Result.ExitCode -ne 0) {
        throw "Git reset failed for repository '$($Repository.id)'. $($Result.Output -join ' ')"
    }
    $Head = Invoke-DevKitScopedGit -RepositoryPath $Repository.path -Arguments @('rev-parse', 'HEAD')
    $Actual = if ($Head.ExitCode -eq 0) { ([string]$Head.Output | Select-Object -Last 1).Trim() } else { '' }
    if ($Actual -ne $Target) {
        throw "Repository '$($Repository.id)' did not reach target '$Target'."
    }
}

function Reset-DevKitSyncRepositorySoft {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Repository,
        [Parameter(Mandatory = $true)][string]$Target
    )

    $Result = Invoke-DevKitScopedGit -RepositoryPath $Repository.path -Arguments @('reset', '--soft', $Target)
    if ($Result.ExitCode -ne 0) {
        throw "Git uncommit failed for repository '$($Repository.id)'. $($Result.Output -join ' ')"
    }
    $Head = Invoke-DevKitScopedGit -RepositoryPath $Repository.path -Arguments @('rev-parse', 'HEAD')
    $Actual = if ($Head.ExitCode -eq 0) { ([string]$Head.Output | Select-Object -Last 1).Trim() } else { '' }
    if ($Actual -ne $Target) {
        throw "Repository '$($Repository.id)' did not reach uncommit target '$Target'."
    }
}

function Restore-DevKitSyncRepositoryState {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Repository,
        [Parameter(Mandatory = $true)][string]$OriginalBranch,
        [Parameter(Mandatory = $true)][string]$OriginalHead,
        [Parameter(Mandatory = $true)][string]$ExpectedHead
    )

    $BranchResult = Invoke-DevKitScopedGit -RepositoryPath $Repository.path -Arguments @('symbolic-ref', '--quiet', '--short', 'HEAD')
    $CurrentBranch = if ($BranchResult.ExitCode -eq 0) { ([string]$BranchResult.Output | Select-Object -Last 1).Trim() } else { '' }
    if ($CurrentBranch -ne $OriginalBranch) {
        throw "Repository '$($Repository.id)' is attached to '$CurrentBranch' instead of '$OriginalBranch'; refusing to move it."
    }
    $HeadResult = Invoke-DevKitScopedGit -RepositoryPath $Repository.path -Arguments @('rev-parse', 'HEAD')
    $CurrentHead = if ($HeadResult.ExitCode -eq 0) { ([string]$HeadResult.Output | Select-Object -Last 1).Trim() } else { '' }
    if ($CurrentHead -ne $ExpectedHead -and $CurrentHead -ne $OriginalHead) {
        throw "Repository '$($Repository.id)' HEAD is '$CurrentHead' instead of expected '$ExpectedHead'; refusing to overwrite a concurrent change."
    }
    if ($CurrentHead -eq $OriginalHead) {
        $WorktreeDiff = Invoke-DevKitScopedGit -RepositoryPath $Repository.path -UseConfiguredAutoCrLf -Arguments @('diff', '--name-only', '--ignore-submodules=dirty')
        $StagedDiff = Invoke-DevKitScopedGit -RepositoryPath $Repository.path -UseConfiguredAutoCrLf -Arguments @('diff', '--cached', '--name-only', '--ignore-submodules=dirty')
        if ($WorktreeDiff.ExitCode -ne 0 -or $StagedDiff.ExitCode -ne 0) {
            throw "Repository '$($Repository.id)' tracked state could not be verified during rollback."
        }
        if ([string]::IsNullOrWhiteSpace(($WorktreeDiff.Output -join '')) -and
            [string]::IsNullOrWhiteSpace(($StagedDiff.Output -join ''))) {
            return $false
        }
    }
    elseif ($CurrentHead -eq $ExpectedHead) {
        $Update = Invoke-DevKitScopedGit -RepositoryPath $Repository.path -Arguments @('update-ref', ('refs/heads/' + $OriginalBranch), $OriginalHead, $ExpectedHead)
        if ($Update.ExitCode -ne 0) {
            throw "Repository '$($Repository.id)' branch could not be restored with an expected-old check. $($Update.Output -join ' ')"
        }
    }
    $Reset = Invoke-DevKitScopedGit -RepositoryPath $Repository.path -Arguments @('reset', '--hard', $OriginalHead)
    if ($Reset.ExitCode -ne 0) {
        throw "Repository '$($Repository.id)' content reset failed. $($Reset.Output -join ' ')"
    }
    $Verify = Invoke-DevKitScopedGit -RepositoryPath $Repository.path -Arguments @('rev-parse', 'HEAD')
    $Actual = if ($Verify.ExitCode -eq 0) { ([string]$Verify.Output | Select-Object -Last 1).Trim() } else { '' }
    if ($Actual -ne $OriginalHead) {
        throw "Repository '$($Repository.id)' did not return to original HEAD '$OriginalHead'."
    }
    return $true
}

function Get-DevKitSyncResetAffectedRepositories {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Workspace,
        [Parameter(Mandatory = $true)][ValidateSet('product', 'devkit', 'workspace')][string]$Scope
    )

    switch ($Scope) {
        'product' { return @($Workspace.Product) }
        'devkit' { return @($Workspace.DevKit) }
        default { return @($Workspace.Repositories) + @($Workspace.Product) + @($Workspace.DevKit) }
    }
}

function Get-DevKitSyncResetTargetHead {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Repository,
        [Parameter(Mandatory = $true)][ValidateSet('product', 'devkit', 'workspace')][string]$Scope,
        [Parameter(Mandatory = $true)][string]$To,
        $TargetCheckpoint
    )

    if ($Scope -ne 'workspace') {
        return $To
    }
    if ([string]$Repository.id -eq 'product') {
        $Product = Get-DevKitProperty -Object $TargetCheckpoint -Name 'product'
        return [string](Get-DevKitProperty -Object $Product -Name 'head' -Default '')
    }
    if ([string]$Repository.id -eq 'devkit') {
        $DevKit = Get-DevKitProperty -Object $TargetCheckpoint -Name 'devkit'
        return [string](Get-DevKitProperty -Object $DevKit -Name 'head' -Default '')
    }
    $Repositories = @(Get-DevKitProperty -Object $TargetCheckpoint -Name 'repositories' -Default @())
    $Recorded = $Repositories | Where-Object { [string](Get-DevKitProperty -Object $_ -Name 'id' -Default '') -eq [string]$Repository.id } | Select-Object -First 1
    return [string](Get-DevKitProperty -Object $Recorded -Name 'head' -Default '')
}

function Get-DevKitSyncResetPlan {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [Parameter(Mandatory = $true)][ValidateSet('reset', 'uncommit')][string]$SyncAction,
        [Parameter(Mandatory = $true)][ValidateSet('product', 'devkit', 'workspace')][string]$Scope,
        [Parameter(Mandatory = $true)][string]$To
    )

    $Workspace = Get-DevKitSyncWorkspace -ProjectRoot $ProjectRoot
    $Context = Assert-DevKitSyncResetPreflight -Workspace $Workspace -SyncAction $SyncAction -Scope $Scope -To $To
    $Affected = @(Get-DevKitSyncResetAffectedRepositories -Workspace $Workspace -Scope $Scope)
    $Repositories = @()
    foreach ($Repository in $Affected) {
        $Repositories += [pscustomobject]@{
            id     = [string]$Repository.id
            path   = [string]$Repository.path
            branch = [string]$Repository.branch
            head   = [string]$Repository.head
            target = [string](Get-DevKitSyncResetTargetHead -Repository $Repository -Scope $Scope -To $To -TargetCheckpoint $Context.Target)
        }
    }
    return [pscustomobject]@{
        ProjectRoot       = (Get-DevKitNormalizedPath -Path $ProjectRoot)
        Action            = $SyncAction
        Scope             = $Scope
        Target            = $To
        Workspace         = $Workspace
        CurrentCheckpoint = $Context.Current
        TargetCheckpoint  = $Context.Target
        Repositories      = $Repositories
        SnapshotRoots     = @('profile/tools/', 'config.local.json', 'reports/git.log', 'mounts')
    }
}

function Show-DevKitSyncResetPlan {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Plan
    )

    Write-Host "Plan: $($Plan.Action)"
    Write-Host "Scope: $($Plan.Scope)"
    Write-Host "Target: $($Plan.Target)"
    Write-Host 'Repositories:'
    foreach ($Repository in @($Plan.Repositories)) {
        Write-Host ("  {0}  {1}  {2} -> {3}" -f $Repository.id, $Repository.branch, $Repository.head, $Repository.target)
    }
    Write-Host ("Local snapshot: {0}" -f (@($Plan.SnapshotRoots) -join ', '))
    Write-Host 'Collected-source links: recorded from the private manifest without following or copying data.'
    Write-Host 'No changes have been made. Rerun with -Approve and -PreserveLocal to apply this plan.'
}

function Invoke-DevKitSyncReset {
    [CmdletBinding(DefaultParameterSetName = 'Plan')]
    param(
        [Parameter(Mandatory = $true, ParameterSetName = 'Plan')]$Plan,
        [Parameter(Mandatory = $true, ParameterSetName = 'Direct')][string]$ProjectRoot,
        [Parameter(Mandatory = $true, ParameterSetName = 'Direct')][ValidateSet('reset', 'uncommit')][string]$SyncAction,
        [Parameter(Mandatory = $true, ParameterSetName = 'Direct')][ValidateSet('product', 'devkit', 'workspace')][string]$Scope,
        [Parameter(Mandatory = $true, ParameterSetName = 'Direct')][string]$To
    )

    if ($PSCmdlet.ParameterSetName -eq 'Direct') {
        $Plan = Get-DevKitSyncResetPlan -ProjectRoot $ProjectRoot -SyncAction $SyncAction -Scope $Scope -To $To
    }
    $ProjectRoot = [string]$Plan.ProjectRoot
    $SyncAction = [string]$Plan.Action
    $Scope = [string]$Plan.Scope
    $To = [string]$Plan.Target
    $Workspace = $Plan.Workspace
    $PreviousCheckpoint = $Plan.CurrentCheckpoint
    $TargetCheckpoint = $Plan.TargetCheckpoint
    $Lock = Enter-DevKitSyncOperationLock -ProjectRoot $ProjectRoot
    $Snapshot = $null
    $Created = $null
    $MutationStarted = $false
    $SnapshotPromoted = $false
    $TrackedRepositories = New-Object System.Collections.ArrayList

    try {
        $LockedPlan = Get-DevKitSyncResetPlan -ProjectRoot $ProjectRoot -SyncAction $SyncAction -Scope $Scope -To $To
        Assert-DevKitSyncWorkspaceUnchanged `
            -InitialWorkspace $Workspace `
            -CurrentWorkspace $LockedPlan.Workspace `
            -InitialCheckpoint $PreviousCheckpoint `
            -CurrentCheckpoint $LockedPlan.CurrentCheckpoint
        $Workspace = $LockedPlan.Workspace
        $PreviousCheckpoint = $LockedPlan.CurrentCheckpoint
        $TargetCheckpoint = $LockedPlan.TargetCheckpoint
        $AffectedRepositories = @($LockedPlan.Repositories)

        try {
            $Snapshot = New-DevKitSyncLocalSnapshot -ProjectRoot $ProjectRoot
            $MutationStarted = $true
            foreach ($Repository in $AffectedRepositories) {
                $RepositoryTarget = [string]$Repository.target
                $Entry = [pscustomobject]@{
                    Id              = [string]$Repository.id
                    Path            = [string]$Repository.path
                    Branch          = [string]$Repository.branch
                    OriginalHead    = [string]$Repository.head
                    TargetHead      = $RepositoryTarget
                    Attempted       = $false
                }
                [void]$TrackedRepositories.Add($Entry)
                $Entry.Attempted = $true
                if ($SyncAction -eq 'uncommit') {
                    Reset-DevKitSyncRepositorySoft -Repository $Repository -Target $RepositoryTarget
                }
                else {
                    Reset-DevKitSyncRepositoryHard -Repository $Repository -Target $RepositoryTarget
                }
            }
            Restore-DevKitSyncLocalSnapshot -ProjectRoot $ProjectRoot -Snapshot $Snapshot
            if ($SyncAction -eq 'reset') {
                Invoke-DevKitSetup -Path $ProjectRoot -SkipToolMigration
                Invoke-DevKitInventory -ProjectRoot $ProjectRoot -InventoryAction verify
                Invoke-DevKitValidation -Path $ProjectRoot
            }
            $After = Get-DevKitSyncWorkspace -ProjectRoot $ProjectRoot
            $AfterStatuses = @($After.Product) + @($After.Repositories) + @($After.DevKit)
            if ($Scope -eq 'workspace' -and $SyncAction -eq 'reset') {
                $TargetInventory = Get-DevKitProperty -Object $TargetCheckpoint -Name 'inventory'
                $TargetDigest = [string](Get-DevKitProperty -Object $TargetInventory -Name 'sha256' -Default '')
                if ($After.InventoryHash -ne $TargetDigest) {
                    throw 'Workspace reset did not reproduce the target inventory digest.'
                }
            }
            if ($SyncAction -eq 'reset' -and @($AfterStatuses | Where-Object { $_.dirty }).Count -gt 0) {
                $DirtyDetails = @()
                foreach ($DirtyRepository in @($AfterStatuses | Where-Object { $_.dirty })) {
                    $Diff = Invoke-DevKitScopedGit -RepositoryPath $DirtyRepository.path -UseConfiguredAutoCrLf -Arguments @('diff', 'HEAD', '--name-only')
                    $DirtyDetails += $DirtyRepository.id + '=' + (($Diff.Output | ForEach-Object { [string]$_ }) -join ',')
                }
                throw "Post-reset setup or validation left tracked changes ($($DirtyDetails -join '; ')). The operation will be rolled back."
            }
            Complete-DevKitSyncLocalSnapshot -Snapshot $Snapshot
            $SnapshotPromoted = $true
            $Created = New-DevKitSyncMetadataCommit -Workspace $After -Operation $SyncAction -Scope $Scope -Target $To
            $CurrentCheckpoint = Get-DevKitSyncCheckpoint -ProjectRoot $ProjectRoot
            if ($null -eq $CurrentCheckpoint -or [string]$CurrentCheckpoint.commit -ne [string]$Created.commit) {
                throw 'Sync metadata changed concurrently after the checkpoint write.'
            }
            $VerifiedState = Get-DevKitSyncState -Workspace $After -Checkpoint $Created
            $ExpectedState = if ($SyncAction -eq 'uncommit') { 'dirty' } else { 'paired' }
            if ($VerifiedState -ne $ExpectedState) {
                throw "$SyncAction verification failed: expected $ExpectedState, got $VerifiedState."
            }
            Write-Host "Operation: $SyncAction"
            Write-Host "Scope: $Scope"
            Write-Host "Target: $To"
            Write-Host "Backup: $($Snapshot.Root)"
            Write-Host "State: $VerifiedState"
            $global:LASTEXITCODE = 0
        }
        catch {
            $Original = $_.Exception.Message
            $RollbackErrors = @()
            $RollbackReports = @()
            $RestoredIds = @()
            $UnchangedIds = @()
            $FailedIds = @()
            if ($MutationStarted) {
                if ($null -ne $Created) {
                    try {
                        $RollbackRef = Invoke-DevKitScopedGit -RepositoryPath $Workspace.DevKit.path -Arguments @('update-ref', 'refs/devkit-sync/state', $PreviousCheckpoint.commit, $Created.commit)
                        if ($RollbackRef.ExitCode -ne 0) { throw ($RollbackRef.Output -join ' ') }
                        $RollbackReports += 'metadata=restored'
                    }
                    catch {
                        $RollbackErrors += "metadata: $($_.Exception.Message)"
                        $RollbackReports += "metadata=failed: $($_.Exception.Message)"
                        $FailedIds += 'metadata'
                    }
                }
                for ($Index = $TrackedRepositories.Count - 1; $Index -ge 0; $Index--) {
                    $Entry = $TrackedRepositories[$Index]
                    if (-not $Entry.Attempted) {
                        continue
                    }
                    try {
                        $RollbackRepository = [pscustomobject]@{
                            id   = [string]$Entry.Id
                            path = [string]$Entry.Path
                        }
                        $Changed = Restore-DevKitSyncRepositoryState `
                            -Repository $RollbackRepository `
                            -OriginalBranch ([string]$Entry.Branch) `
                            -OriginalHead ([string]$Entry.OriginalHead) `
                            -ExpectedHead ([string]$Entry.TargetHead)
                        if ($Changed) {
                            $RestoredIds += [string]$Entry.Id
                            $RollbackReports += "$($Entry.Id)=restored"
                        }
                        else {
                            $UnchangedIds += [string]$Entry.Id
                        }
                    }
                    catch {
                        $RollbackErrors += "$($Entry.Id): $($_.Exception.Message)"
                        $RollbackReports += "$($Entry.Id)=failed: $($_.Exception.Message)"
                        $FailedIds += [string]$Entry.Id
                    }
                }
                try {
                    Restore-DevKitSyncLocalSnapshot -ProjectRoot $ProjectRoot -Snapshot $Snapshot
                    $RollbackReports += 'local=restored'
                }
                catch {
                    $RollbackErrors += "local restore: $($_.Exception.Message)"
                    $RollbackReports += "local=failed: $($_.Exception.Message)"
                    $FailedIds += 'local'
                }
                if ($null -ne $Snapshot) {
                    try {
                        if (-not $SnapshotPromoted) { Complete-DevKitSyncLocalSnapshot -Snapshot $Snapshot }
                        else { Assert-DevKitSyncLocalSnapshot -Snapshot $Snapshot }
                    }
                    catch {
                        $RollbackErrors += "snapshot: $($_.Exception.Message)"
                        $RollbackReports += "snapshot=failed: $($_.Exception.Message)"
                        $FailedIds += 'snapshot'
                    }
                }
            }
            elseif ($null -ne $Snapshot -and (Test-Path -LiteralPath $Snapshot.Root)) {
                Remove-DevKitTree -Path $Snapshot.Root
            }
            $BackupPath = if ($null -ne $Snapshot) { $Snapshot.Root } else { '' }
            if (-not $MutationStarted) {
                $RollbackText = 'No repositories or local files were changed.'
            }
            elseif ($RollbackErrors.Count -eq 0) {
                if ($RestoredIds.Count -gt 0) {
                    $RollbackText = "Rollback completed. Restored repositories: $($RestoredIds -join ', ')."
                }
                else {
                    $RollbackText = 'Rollback completed. No repository refs or content needed restoration.'
                }
            }
            else {
                $AttemptedIds = @($TrackedRepositories | Where-Object { $_.Attempted } | ForEach-Object { [string]$_.Id })
                $AffectedIds = if ($AttemptedIds.Count -gt 0) { $AttemptedIds -join ', ' } else { 'none' }
                $RollbackText = "Rollback incomplete. Affected repositories: $AffectedIds. Failed: $(@($FailedIds | Select-Object -Unique) -join ', '). Details: $($RollbackReports -join '; '); errors: $($RollbackErrors -join '; ')."
            }
            $BackupText = if ([string]::IsNullOrWhiteSpace($BackupPath)) { '' } else { " Backup: $BackupPath" }
            throw (New-DevKitExitException -ExitCode 4 -Message "$Scope $SyncAction failed: $Original $RollbackText$BackupText")
        }
    }
    finally {
        $Lock.Stream.Dispose()
        if (Test-Path -LiteralPath $Lock.Path) {
            [System.IO.File]::Delete($Lock.Path)
        }
    }
}
