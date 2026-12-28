# DevKit test suite: Sync rebase (Phase 10, approved draft specification)

function Get-SyncRebaseBackupRefs {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$RepositoryPath)

    $Result = Invoke-TestGit -RepositoryPath $RepositoryPath -Arguments @('for-each-ref', '--format=%(refname) %(objectname)', 'refs/devkit-sync/backup/')
    if ($Result.ExitCode -ne 0) {
        throw "Could not list rebase backup refs: $($Result.Output -join ' ')"
    }
    return @($Result.Output | ForEach-Object { [string]$_ } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
}

function Get-SyncRebaseTransient {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)]$Fixture)

    return @(Get-ChildItem -LiteralPath (Join-Path $Fixture.Repo 'sync') -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '^rebase-' })
}

Write-Host 'Test: rebase argument gates, unattended refusal and approval plan' -ForegroundColor Cyan
$RebaseFixture = New-SyncCommitFixture -Name 'sync-rebase-product'
$null = Set-SyncMergeLinkage -Fixture $RebaseFixture -Ids @('product')
$RebaseBaseHead = Get-SyncCommitHead -RepositoryPath $RebaseFixture.Root
$RebaseTarget = New-SyncMergeBranchCommit -RepositoryPath $RebaseFixture.Root -BranchName 'rebase-onto' -RelativePath 'rebase-target.txt' -Content ('target base' + [Environment]::NewLine) -Message 'Rebase target base'
Add-SyncMergeFileCommit -RepositoryPath $RebaseFixture.Root -RelativePath 'rebase-main.txt' -Content ('main line' + [Environment]::NewLine) -Message 'Rebase main work'
$RebaseOldHead = Get-SyncCommitHead -RepositoryPath $RebaseFixture.Root
$RebaseCheckpoint = Get-SyncCommitRef -RepositoryPath $RebaseFixture.Repo -Ref 'refs/devkit-sync/state'
$RebaseArgs = @('sync', '-Path', $RebaseFixture.Root, '-SyncAction', 'rebase', '-Scope', 'product', '-RebaseOnto', 'rebase-onto')

$RebaseMissingTarget = Invoke-DevKit -Arguments @('sync', '-Path', $RebaseFixture.Root, '-SyncAction', 'rebase', '-Scope', 'product', '-Approve', '-ConfirmHistoryRewrite')
Write-Check -Condition ($RebaseMissingTarget.ExitCode -eq 1 -and $RebaseMissingTarget.Output -match 'Pass -RebaseOnto') -Message "rebase requires -RebaseOnto: $($RebaseMissingTarget.Output)"
$RebaseOptionOnMerge = Invoke-DevKit -Arguments @('sync', '-Path', $RebaseFixture.Root, '-SyncAction', 'merge', '-Scope', 'product', '-ProductCommit', $RebaseOldHead, '-RebaseOnto', 'main', '-Approve')
Write-Check -Condition ($RebaseOptionOnMerge.ExitCode -eq 1 -and $RebaseOptionOnMerge.Output -match 'Rebase options require -SyncAction rebase') -Message "rebase options are refused outside rebase: $($RebaseOptionOnMerge.Output)"
$RebaseFlagOnMerge = Invoke-DevKit -Arguments @('sync', '-Path', $RebaseFixture.Root, '-SyncAction', 'merge', '-Scope', 'product', '-ProductCommit', $RebaseOldHead, '-ConfirmHistoryRewrite', '-Approve')
Write-Check -Condition ($RebaseFlagOnMerge.ExitCode -eq 1 -and $RebaseFlagOnMerge.Output -match 'Rebase options require -SyncAction rebase') -Message "rebase confirmation flag is refused outside rebase: $($RebaseFlagOnMerge.Output)"
$RebaseDashToken = Test-DevKitSyncRebaseTargetToken -Token '-bad'
$RebaseDashPlanError = ''
try { $null = Get-DevKitSyncRebasePlan -ProjectRoot $RebaseFixture.Root -Scope 'product' -RebaseOnto '-bad' } catch { $RebaseDashPlanError = [string]$_.Exception.Message }
Write-Check -Condition (-not $RebaseDashToken -and $RebaseDashPlanError -match 'without leading dashes') -Message "rebase refuses a leading-dash target: $RebaseDashPlanError"

$env:DEVKIT_UNATTENDED = '1'
$RebaseUnattended = Invoke-DevKit -Arguments ($RebaseArgs + @('-Approve', '-ConfirmHistoryRewrite'))
Remove-Item -LiteralPath 'Env:DEVKIT_UNATTENDED' -Force -ErrorAction SilentlyContinue
Write-Check -Condition ($RebaseUnattended.ExitCode -eq 4 -and $RebaseUnattended.Output -match 'refuses to run in an unattended context') -Message "rebase refuses unattended contexts: $($RebaseUnattended.Output)"
Write-Check -Condition ((Get-SyncCommitHead -RepositoryPath $RebaseFixture.Root) -eq $RebaseOldHead -and -not (Test-Path -LiteralPath (Join-Path $RebaseFixture.Repo 'sync/operation.lock'))) -Message 'unattended refusal changes nothing and writes no lock'

$RebaseUnknownTarget = Invoke-DevKit -Arguments @('sync', '-Path', $RebaseFixture.Root, '-SyncAction', 'rebase', '-Scope', 'product', '-RebaseOnto', 'no-such-rebase-target', '-Approve', '-ConfirmHistoryRewrite')
Write-Check -Condition ($RebaseUnknownTarget.ExitCode -eq 4 -and $RebaseUnknownTarget.Output -match "does not resolve to a commit in repository 'product'") -Message "rebase refuses an unknown target: $($RebaseUnknownTarget.Output)"

$RebasePlan = Invoke-DevKit -Arguments $RebaseArgs
Write-Check -Condition ($RebasePlan.ExitCode -eq 3 -and $RebasePlan.Output -match 'Rebase plan \(not applied\):' -and $RebasePlan.Output -match 'rebase-onto' -and $RebasePlan.Output -match 'commits 1' -and $RebasePlan.Output -match 'Backup refs: refs/devkit-sync/backup/rebase-') -Message "rebase prints a plan and exits 3 without -Approve: $($RebasePlan.Output)"
$RebasePlanConfirm = Invoke-DevKit -Arguments ($RebaseArgs + @('-Approve'))
Write-Check -Condition ($RebasePlanConfirm.ExitCode -eq 3 -and $RebasePlanConfirm.Output -match 'Rebase rewrites history and changes existing commit ids') -Message "rebase refuses approval without -ConfirmHistoryRewrite: $($RebasePlanConfirm.Output)"
Write-Check -Condition ((Get-SyncCommitHead -RepositoryPath $RebaseFixture.Root) -eq $RebaseOldHead -and (Get-SyncCommitRef -RepositoryPath $RebaseFixture.Repo -Ref 'refs/devkit-sync/state') -eq $RebaseCheckpoint -and @(Get-SyncRebaseBackupRefs -RepositoryPath $RebaseFixture.Root).Count -eq 0 -and @(Get-SyncRebaseTransient -Fixture $RebaseFixture).Count -eq 0 -and -not (Test-Path -LiteralPath (Join-Path $RebaseFixture.Repo 'sync/operation.lock'))) -Message 'rebase plan gates leave heads, metadata, backups and staging untouched'

$ForeignLockPath = Join-Path $RebaseFixture.Repo 'sync/operation.lock'
New-Item -ItemType Directory -Path (Join-Path $RebaseFixture.Repo 'sync') -Force | Out-Null
Set-Content -LiteralPath $ForeignLockPath -Value 'foreign'
$RebaseForeignLock = Invoke-DevKit -Arguments ($RebaseArgs + @('-Approve', '-ConfirmHistoryRewrite'))
Remove-Item -LiteralPath $ForeignLockPath -Force
Write-Check -Condition ($RebaseForeignLock.ExitCode -eq 4 -and $RebaseForeignLock.Output -match 'Another sync operation is active or left a lock') -Message "rebase refuses a foreign operation lock: $($RebaseForeignLock.Output)"

Write-Host 'Test: approved rebase rewrites the branch and rewrites metadata' -ForegroundColor Cyan
$RebaseResult = Invoke-DevKit -Arguments ($RebaseArgs + @('-Approve', '-ConfirmHistoryRewrite'))
$RebaseNewHead = Get-SyncCommitHead -RepositoryPath $RebaseFixture.Root
Write-Check -Condition ($RebaseResult.ExitCode -eq 0 -and $RebaseResult.Output -match 'Rebase completed\.' -and $RebaseResult.Output -match ('  product  main  ' + [regex]::Escape($RebaseOldHead) + ' -> ' + [regex]::Escape($RebaseNewHead)) -and $RebaseResult.Output -match 'Metadata: [0-9a-f]{40}' -and $RebaseResult.Output -match 'State: paired') -Message "approved rebase reports the transition, metadata and paired state: $($RebaseResult.Output)"
Write-Check -Condition ($RebaseNewHead -ne $RebaseOldHead) -Message 'rebase produced a new commit id'
$RebaseParent = Invoke-TestGit -RepositoryPath $RebaseFixture.Root -Arguments @('rev-parse', ($RebaseNewHead + '^'))
$RebaseParentHead = if ($RebaseParent.ExitCode -eq 0) { ([string]$RebaseParent.Output | Select-Object -Last 1).Trim() } else { '' }
Write-Check -Condition ($RebaseParentHead -eq $RebaseTarget) -Message "rebased commit sits on the requested target: $($RebaseParentHead)"
Write-Check -Condition ((Test-Path -LiteralPath (Join-Path $RebaseFixture.Root 'rebase-main.txt')) -and (Test-Path -LiteralPath (Join-Path $RebaseFixture.Root 'rebase-target.txt'))) -Message 'rebase kept the replayed change and the target content'
Write-Check -Condition (@(Get-SyncRebaseBackupRefs -RepositoryPath $RebaseFixture.Root).Count -eq 0 -and @(Get-SyncRebaseTransient -Fixture $RebaseFixture).Count -eq 0 -and -not (Test-Path -LiteralPath (Join-Path $RebaseFixture.Repo 'sync/operation.lock'))) -Message 'successful rebase removes backup refs, staging and the lock'
$RebaseStatus = Invoke-DevKit -Arguments @('sync', '-Path', $RebaseFixture.Root, '-SyncAction', 'status')
Write-Check -Condition ($RebaseStatus.ExitCode -eq 0 -and $RebaseStatus.Output -match 'State: paired') -Message "status is paired after rebase: $($RebaseStatus.Output)"

$PostRebaseSource = New-SyncMergeBranchCommit -RepositoryPath $RebaseFixture.Root -BranchName 'post-rebase-source' -RelativePath 'post-rebase.txt' -Content ('post rebase source' + [Environment]::NewLine) -Message 'Post rebase source'
$PostRebaseMerge = Invoke-DevKit -Arguments @('sync', '-Path', $RebaseFixture.Root, '-SyncAction', 'merge', '-Scope', 'product', '-ProductCommit', $PostRebaseSource, '-Approve')
Write-Check -Condition ($PostRebaseMerge.ExitCode -eq 0 -and $PostRebaseMerge.Output -match 'Merge completed\.' -and $PostRebaseMerge.Output -match 'State: paired') -Message "a rebase-written checkpoint still supports merge: $($PostRebaseMerge.Output)"

$RebaseWorkspaceMismatch = Invoke-DevKit -Arguments @('sync', '-Path', $RebaseFixture.Root, '-SyncAction', 'rebase', '-Scope', 'workspace', '-RebaseOnto', 'rebase-onto', '-Approve', '-ConfirmHistoryRewrite')
Write-Check -Condition ($RebaseWorkspaceMismatch.ExitCode -eq 4 -and $RebaseWorkspaceMismatch.Output -match 'scope workspace requires the latest checkpoint affected repositories to include product and devkit') -Message "workspace rebase requires product and devkit linkage: $($RebaseWorkspaceMismatch.Output)"

Write-Host 'Test: rebase conflict rolls back every repository and retains backup refs' -ForegroundColor Cyan
$RebaseConflictFixture = New-SyncCommitFixture -Name 'sync-rebase-conflict'
$null = Set-SyncMergeLinkage -Fixture $RebaseConflictFixture -Ids @('product')
$RebaseConflictTarget = New-SyncMergeBranchCommit -RepositoryPath $RebaseConflictFixture.Root -BranchName 'rebase-conflict-target' -RelativePath 'conflict.txt' -Content ('target version' + [Environment]::NewLine) -Message 'Rebase conflict target'
Add-SyncMergeFileCommit -RepositoryPath $RebaseConflictFixture.Root -RelativePath 'conflict.txt' -Content ('main version' + [Environment]::NewLine) -Message 'Rebase conflict main'
$RebaseConflictOldHead = Get-SyncCommitHead -RepositoryPath $RebaseConflictFixture.Root
$RebaseConflictCheckpoint = Get-SyncCommitRef -RepositoryPath $RebaseConflictFixture.Repo -Ref 'refs/devkit-sync/state'
$RebaseConflict = Invoke-DevKit -Arguments @('sync', '-Path', $RebaseConflictFixture.Root, '-SyncAction', 'rebase', '-Scope', 'product', '-RebaseOnto', 'rebase-conflict-target', '-Approve', '-ConfirmHistoryRewrite')
Write-Check -Condition ($RebaseConflict.ExitCode -eq 4 -and $RebaseConflict.Output -match 'Rebase failed:' -and $RebaseConflict.Output -match 'CONFLICT' -and $RebaseConflict.Output -match 'Rollback completed\.' -and $RebaseConflict.Output -match 'Restored repositories: product\.' -and $RebaseConflict.Output -match 'Backup refs were retained') -Message "rebase conflict exits 4 with a completed rollback and retained backups: $($RebaseConflict.Output)"
Write-Check -Condition ((Get-SyncCommitHead -RepositoryPath $RebaseConflictFixture.Root) -eq $RebaseConflictOldHead -and (Get-SyncCommitRef -RepositoryPath $RebaseConflictFixture.Repo -Ref 'refs/devkit-sync/state') -eq $RebaseConflictCheckpoint) -Message 'conflict rollback restores the branch and metadata exactly'
$RebaseConflictBackups = @(Get-SyncRebaseBackupRefs -RepositoryPath $RebaseConflictFixture.Root)
Write-Check -Condition ($RebaseConflictBackups.Count -eq 1 -and $RebaseConflictBackups[0].Contains($RebaseConflictOldHead)) -Message 'conflict rollback retains one backup ref at the original head'
$RebaseConflictStatus = Invoke-TestGit -RepositoryPath $RebaseConflictFixture.Root -Arguments @('status', '--porcelain', '--untracked-files=no')
Write-Check -Condition ($RebaseConflictStatus.ExitCode -eq 0 -and @($RebaseConflictStatus.Output | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) }).Count -eq 0) -Message 'conflict rollback leaves a clean tracked worktree'
Write-Check -Condition (@(Get-SyncRebaseTransient -Fixture $RebaseConflictFixture).Count -eq 0 -and -not (Test-Path -LiteralPath (Join-Path $RebaseConflictFixture.Repo 'sync/operation.lock'))) -Message 'conflict rollback removes staging and the lock'

Write-Host 'Test: metadata failure rolls back the completed rebase' -ForegroundColor Cyan
$RebaseMetaFixture = New-SyncCommitFixture -Name 'sync-rebase-metadata'
$null = Set-SyncMergeLinkage -Fixture $RebaseMetaFixture -Ids @('product')
$RebaseMetaTarget = New-SyncMergeBranchCommit -RepositoryPath $RebaseMetaFixture.Root -BranchName 'rebase-meta-target' -RelativePath 'rebase-meta-target.txt' -Content ('meta target' + [Environment]::NewLine) -Message 'Rebase metadata target'
Add-SyncMergeFileCommit -RepositoryPath $RebaseMetaFixture.Root -RelativePath 'rebase-meta-main.txt' -Content ('meta main' + [Environment]::NewLine) -Message 'Rebase metadata main'
$RebaseMetaOldHead = Get-SyncCommitHead -RepositoryPath $RebaseMetaFixture.Root
$RebaseMetaCheckpoint = Get-SyncCommitRef -RepositoryPath $RebaseMetaFixture.Repo -Ref 'refs/devkit-sync/state'
$StateLockPath = Join-Path $RebaseMetaFixture.Repo '.git/refs/devkit-sync/state.lock'
Set-Content -LiteralPath $StateLockPath -Value 'blocked'
$RebaseMetaFail = Invoke-DevKit -Arguments @('sync', '-Path', $RebaseMetaFixture.Root, '-SyncAction', 'rebase', '-Scope', 'product', '-RebaseOnto', 'rebase-meta-target', '-Approve', '-ConfirmHistoryRewrite')
Remove-Item -LiteralPath $StateLockPath -Force -ErrorAction SilentlyContinue
Write-Check -Condition ($RebaseMetaFail.ExitCode -eq 4 -and $RebaseMetaFail.Output -match 'Could not update sync metadata ref without replacing a concurrent checkpoint' -and $RebaseMetaFail.Output -match 'Rollback completed\.' -and $RebaseMetaFail.Output -match 'Restored repositories: product\.') -Message "metadata failure rolls back the completed rebase: $($RebaseMetaFail.Output)"
Write-Check -Condition ((Get-SyncCommitHead -RepositoryPath $RebaseMetaFixture.Root) -eq $RebaseMetaOldHead -and (Get-SyncCommitRef -RepositoryPath $RebaseMetaFixture.Repo -Ref 'refs/devkit-sync/state') -eq $RebaseMetaCheckpoint) -Message 'metadata failure restores the branch head and leaves the checkpoint unchanged'
Write-Check -Condition (@(Get-SyncRebaseBackupRefs -RepositoryPath $RebaseMetaFixture.Root).Count -eq 1 -and @(Get-SyncRebaseTransient -Fixture $RebaseMetaFixture).Count -eq 0) -Message 'metadata failure retains the backup ref and removes staging'
$RebaseMetaClean = Invoke-TestGit -RepositoryPath $RebaseMetaFixture.Root -Arguments @('status', '--porcelain', '--untracked-files=no')
Write-Check -Condition ($RebaseMetaClean.ExitCode -eq 0 -and @($RebaseMetaClean.Output | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) }).Count -eq 0) -Message 'metadata failure leaves a clean tracked worktree'

Write-Host 'Test: approved workspace rebase replays every affected repository' -ForegroundColor Cyan
$RebaseWsFixture = New-SyncMergeChildFixture -Name 'sync-rebase-workspace'
$null = Set-SyncMergeLinkage -Fixture $RebaseWsFixture -Ids @('child', 'product', 'devkit')
$RebaseWsChildOld = Get-SyncCommitHead -RepositoryPath $RebaseWsFixture.Child
$RebaseWsProductOld = Get-SyncCommitHead -RepositoryPath $RebaseWsFixture.Root
$RebaseWsDevkitOld = Get-SyncCommitHead -RepositoryPath $RebaseWsFixture.Repo
$RebaseWsChildTarget = New-SyncMergeBranchCommit -RepositoryPath $RebaseWsFixture.Child -BranchName 'rebase-onto' -RelativePath 'child-target.txt' -Content ('child target' + [Environment]::NewLine) -Message 'Workspace rebase child target'
$RebaseWsProductTarget = New-SyncMergeBranchCommit -RepositoryPath $RebaseWsFixture.Root -BranchName 'rebase-onto' -RelativePath 'product-target.txt' -Content ('product target' + [Environment]::NewLine) -Message 'Workspace rebase product target'
$RebaseWsDevkitTarget = New-SyncMergeBranchCommit -RepositoryPath $RebaseWsFixture.Repo -BranchName 'rebase-onto' -RelativePath 'devkit-target.txt' -Content ('devkit target' + [Environment]::NewLine) -Message 'Workspace rebase devkit target'
$RebaseWs = Invoke-DevKit -Arguments @('sync', '-Path', $RebaseWsFixture.Root, '-SyncAction', 'rebase', '-Scope', 'workspace', '-RebaseOnto', 'rebase-onto', '-Approve', '-ConfirmHistoryRewrite')
Write-Check -Condition ($RebaseWs.ExitCode -eq 0 -and $RebaseWs.Output -match 'Rebase completed\.' -and $RebaseWs.Output -match 'State: paired' -and $RebaseWs.Output -match 'Metadata: [0-9a-f]{40}') -Message "workspace rebase completes across all affected repositories: $($RebaseWs.Output)"
Write-Check -Condition ($RebaseWs.Output -match '  child  ' -and $RebaseWs.Output -match '  product  ' -and $RebaseWs.Output -match '  devkit  ') -Message 'workspace rebase reports a transition for child, product and devkit'
Write-Check -Condition ((Get-SyncCommitHead -RepositoryPath $RebaseWsFixture.Child) -eq $RebaseWsChildTarget -and (Get-SyncCommitHead -RepositoryPath $RebaseWsFixture.Root) -eq $RebaseWsProductTarget -and (Get-SyncCommitHead -RepositoryPath $RebaseWsFixture.Repo) -eq $RebaseWsDevkitTarget) -Message 'workspace rebase fast-forwarded each affected repository to its own target'
Write-Check -Condition (@(Get-SyncRebaseBackupRefs -RepositoryPath $RebaseWsFixture.Root).Count -eq 0 -and @(Get-SyncRebaseBackupRefs -RepositoryPath $RebaseWsFixture.Child).Count -eq 0 -and @(Get-SyncRebaseBackupRefs -RepositoryPath $RebaseWsFixture.Repo).Count -eq 0) -Message 'workspace rebase removed every backup ref'
$RebaseWsStatus = Invoke-DevKit -Arguments @('sync', '-Path', $RebaseWsFixture.Root, '-SyncAction', 'status')
Write-Check -Condition ($RebaseWsStatus.ExitCode -eq 0 -and $RebaseWsStatus.Output -match 'State: paired') -Message "status is paired after the workspace rebase: $($RebaseWsStatus.Output)"
