# DevKit test suite: Sync

    Write-Host 'Test: sync status and adoption' -ForegroundColor Cyan
    $SyncProject = Join-Path $TestRoot 'sync-project'
    New-TestGitRepository -Path $SyncProject
    Write-DevKitTextFile -Path (Join-Path $SyncProject 'product-file.txt') -Content ('initial product state' + [Environment]::NewLine)
    $null = Invoke-TestGit -RepositoryPath $SyncProject -Arguments @('add', 'product-file.txt')
    $null = Invoke-TestGit -RepositoryPath $SyncProject -Arguments @('-c', 'user.name=DevKit', '-c', 'user.email=devkit@example.invalid', 'commit', '-m', 'Initial product commit')
    $SyncInit = Invoke-DevKit -Arguments @('init', '-Path', $SyncProject, '-ProjectId', 'sync-project')
    Write-Check -Condition ($SyncInit.ExitCode -eq 0) -Message 'sync fixture initializes'
    $SyncSetup = Invoke-DevKit -Arguments @('setup', '-Path', $SyncProject)
    Write-Check -Condition ($SyncSetup.ExitCode -eq 0) -Message 'sync setup succeeds'
    $null = Invoke-TestGit -RepositoryPath (Join-Path $SyncProject '.devkit') -Arguments @('add', '-A')
    $null = Invoke-TestGit -RepositoryPath (Join-Path $SyncProject '.devkit') -Arguments @('-c', 'user.name=DevKit', '-c', 'user.email=devkit@example.invalid', 'commit', '-m', 'Record initial private state')
    $SyncRepo = Join-Path $SyncProject '.devkit'
    $ProductHeadBefore = ([string](Invoke-TestGit -RepositoryPath $SyncProject -Arguments @('rev-parse', 'HEAD')).Output | Select-Object -Last 1).Trim()
    $DevKitHeadBefore = ([string](Invoke-TestGit -RepositoryPath $SyncRepo -Arguments @('rev-parse', 'HEAD')).Output | Select-Object -Last 1).Trim()

    $Unpaired = Invoke-DevKit -Arguments @('sync', '-Path', $SyncProject, '-SyncAction', 'status')
    Write-Check -Condition ($Unpaired.ExitCode -eq 0) -Message 'sync status is read-only'
    Write-Check -Condition ($Unpaired.Output -match 'State: unpaired' -and $Unpaired.Output -match 'Checkpoint: none') -Message 'fresh workspace is unpaired and has no checkpoint'
    $NoApproval = Invoke-DevKit -Arguments @('sync', '-Path', $SyncProject, '-SyncAction', 'adopt')
    Write-Check -Condition ($NoApproval.ExitCode -eq 3) -Message "adoption requires approval: exit=$($NoApproval.ExitCode) output=$($NoApproval.Output)"
    $MissingRef = Invoke-TestGit -RepositoryPath $SyncRepo -Arguments @('rev-parse', '--verify', 'refs/devkit-sync/state')
    Write-Check -Condition ($MissingRef.ExitCode -ne 0) -Message 'unapproved adoption writes no metadata ref'
    $UserCheckpointPath = Join-Path $SyncRepo 'checkpoint.json'
    $UserCheckpointContent = 'user-owned checkpoint placeholder' + [Environment]::NewLine
    Write-DevKitTextFile -Path $UserCheckpointPath -Content $UserCheckpointContent
    [System.IO.File]::AppendAllText((Join-Path $SyncRepo '.git/info/exclude'), ([Environment]::NewLine + '/checkpoint.json' + [Environment]::NewLine))

    $Adopt = Invoke-DevKit -Arguments @('sync', '-Path', $SyncProject, '-SyncAction', 'adopt', '-Approve')
    Write-Check -Condition ($Adopt.ExitCode -eq 0) -Message "sync adopt succeeds: $($Adopt.Output)"
    $RefResult = Invoke-TestGit -RepositoryPath $SyncRepo -Arguments @('show', 'refs/devkit-sync/state:checkpoint.json')
    Write-Check -Condition ($RefResult.ExitCode -eq 0) -Message 'approved adoption writes checkpoint metadata'
    $UserCheckpointPreserved = (Test-Path -LiteralPath $UserCheckpointPath -PathType Leaf) -and
        [System.IO.File]::ReadAllText($UserCheckpointPath) -eq $UserCheckpointContent
    Write-Check -Condition $UserCheckpointPreserved -Message 'adoption preserves a user-owned checkpoint path'
    Remove-Item -LiteralPath $UserCheckpointPath -Force -ErrorAction SilentlyContinue
    if ($RefResult.ExitCode -eq 0) {
        $Checkpoint = ($RefResult.Output -join "`n") | ConvertFrom-Json
        Write-Check -Condition ($Checkpoint.schema -eq 1 -and $Checkpoint.operation -eq 'adopt') -Message 'checkpoint uses schema 1 and records adoption'
        Write-Check -Condition ([string]$Checkpoint.product.head -eq $ProductHeadBefore) -Message 'checkpoint records product HEAD without changing it'
        Write-Check -Condition ([string]$Checkpoint.devkit.head -eq $DevKitHeadBefore) -Message 'checkpoint records private HEAD without changing it'
    }
    $ProductHeadAfter = ([string](Invoke-TestGit -RepositoryPath $SyncProject -Arguments @('rev-parse', 'HEAD')).Output | Select-Object -Last 1).Trim()
    $DevKitHeadAfter = ([string](Invoke-TestGit -RepositoryPath $SyncRepo -Arguments @('rev-parse', 'HEAD')).Output | Select-Object -Last 1).Trim()
    Write-Check -Condition ($ProductHeadAfter -eq $ProductHeadBefore) -Message 'adoption does not create a product commit'
    Write-Check -Condition ($DevKitHeadAfter -eq $DevKitHeadBefore) -Message 'adoption does not create a private working-branch commit'
    $ManifestHash = Get-DevKitFileHash -Path (Join-Path $SyncProject '.devkit/private/manifest.json')
    Write-Check -Condition ([string]$Checkpoint.inventory.sha256 -eq $ManifestHash) -Message 'checkpoint records the inventory digest'
    $Paired = Invoke-DevKit -Arguments @('sync', '-Path', $SyncProject, '-SyncAction', 'status')
    Write-Check -Condition ($Paired.Output -match 'State: paired' -and $Paired.Output -match 'Checkpoint: [0-9a-f]{40}') -Message 'adoption produces paired state and reports its checkpoint'
    $Validate = Invoke-DevKit -Arguments @('validate', '-Path', $SyncProject)
    Write-Check -Condition ($Validate.ExitCode -eq 0) -Message 'validation passes after adoption'

    $FirstRef = ([string](Invoke-TestGit -RepositoryPath $SyncRepo -Arguments @('rev-parse', 'refs/devkit-sync/state')).Output | Select-Object -Last 1).Trim()
    $AdoptAgain = Invoke-DevKit -Arguments @('sync', '-Path', $SyncProject, '-SyncAction', 'adopt', '-Approve')
    Write-Check -Condition ($AdoptAgain.ExitCode -eq 0) -Message 'already paired adoption is a no-op'
    $SecondRef = ([string](Invoke-TestGit -RepositoryPath $SyncRepo -Arguments @('rev-parse', 'refs/devkit-sync/state')).Output | Select-Object -Last 1).Trim()
    Write-Check -Condition ($SecondRef -eq $FirstRef) -Message 'idempotent adoption does not add a checkpoint'

    Write-DevKitTextFile -Path (Join-Path $SyncProject 'product-file.txt') -Content ('product change' + [Environment]::NewLine)
    $null = Invoke-TestGit -RepositoryPath $SyncProject -Arguments @('add', 'product-file.txt')
    $null = Invoke-TestGit -RepositoryPath $SyncProject -Arguments @('-c', 'user.name=DevKit', '-c', 'user.email=devkit@example.invalid', 'commit', '-m', 'Product direct commit')
    $ExternalProduct = Invoke-DevKit -Arguments @('sync', '-Path', $SyncProject, '-SyncAction', 'status')
    Write-Check -Condition ($ExternalProduct.Output -match 'State: external-change') -Message "direct product commit is detected as external change: $($ExternalProduct.Output)"
    $AdoptProduct = Invoke-DevKit -Arguments @('sync', '-Path', $SyncProject, '-SyncAction', 'adopt', '-Approve')
    Write-Check -Condition ($AdoptProduct.ExitCode -eq 0) -Message "direct product change adopts successfully: exit=$($AdoptProduct.ExitCode) output=$($AdoptProduct.Output)"
    $ProductCheckpoint = ((Invoke-TestGit -RepositoryPath $SyncRepo -Arguments @('show', 'refs/devkit-sync/state:checkpoint.json')).Output -join "`n") | ConvertFrom-Json
    $ProductMetadataParent = ([string](Invoke-TestGit -RepositoryPath $SyncRepo -Arguments @('rev-parse', 'refs/devkit-sync/state^')).Output | Select-Object -Last 1).Trim()
    Write-Check -Condition ($ProductCheckpoint.parent -eq $FirstRef -and $ProductMetadataParent -eq $FirstRef) -Message 'adoption appends metadata with the previous checkpoint as parent'
    $PairedProduct = Invoke-DevKit -Arguments @('sync', '-Path', $SyncProject, '-SyncAction', 'status')
    Write-Check -Condition ($PairedProduct.Output -match 'State: paired') -Message "direct product adoption becomes paired: $($PairedProduct.Output)"

    Write-DevKitTextFile -Path (Join-Path $SyncProject '.devkit/profile/notes.md') -Content ('# Private note' + [Environment]::NewLine)
    $null = Invoke-TestGit -RepositoryPath $SyncRepo -Arguments @('add', 'profile/notes.md')
    $null = Invoke-TestGit -RepositoryPath $SyncRepo -Arguments @('-c', 'user.name=DevKit', '-c', 'user.email=devkit@example.invalid', 'commit', '-m', 'Private direct commit')
    $ExternalPrivate = Invoke-DevKit -Arguments @('sync', '-Path', $SyncProject, '-SyncAction', 'status')
    Write-Check -Condition ($ExternalPrivate.Output -match 'State: external-change') -Message "direct private commit is detected as external change: $($ExternalPrivate.Output)"
    Write-Check -Condition ($ExternalPrivate.Output -match 'Inventory new-unregistered \.devkit/profile/notes\.md') -Message "sync status reports live inventory differences: $($ExternalPrivate.Output)"
    $AdoptPrivate = Invoke-DevKit -Arguments @('sync', '-Path', $SyncProject, '-SyncAction', 'adopt', '-Approve')
    Write-Check -Condition ($AdoptPrivate.ExitCode -eq 0) -Message "direct private change adopts successfully: exit=$($AdoptPrivate.ExitCode) output=$($AdoptPrivate.Output)"
    $PairedPrivate = Invoke-DevKit -Arguments @('sync', '-Path', $SyncProject, '-SyncAction', 'status')
    Write-Check -Condition ($PairedPrivate.Output -match 'State: paired') -Message "direct private adoption becomes paired: $($PairedPrivate.Output)"

    [System.IO.File]::AppendAllText((Join-Path $SyncRepo 'profile/notes.md'), 'dirty private change')
    $DirtyPrivate = Invoke-DevKit -Arguments @('sync', '-Path', $SyncProject, '-SyncAction', 'status')
    Write-Check -Condition ($DirtyPrivate.Output -match 'State: dirty') -Message 'sync status detects tracked private dirt'
    $DirtyPrivateAdopt = Invoke-DevKit -Arguments @('sync', '-Path', $SyncProject, '-SyncAction', 'adopt', '-Approve')
    Write-Check -Condition ($DirtyPrivateAdopt.ExitCode -eq 4 -and $DirtyPrivateAdopt.Output -match 'State: dirty') -Message 'dirty private worktree refuses adoption'
    $null = Invoke-TestGit -RepositoryPath $SyncRepo -Arguments @('restore', '--', 'profile/notes.md')
    $CleanPrivate = Invoke-DevKit -Arguments @('sync', '-Path', $SyncProject, '-SyncAction', 'status')
    Write-Check -Condition ($CleanPrivate.Output -match 'State: paired') -Message 'restoring private content restores paired state'

    [System.IO.File]::AppendAllText((Join-Path $SyncProject 'product-file.txt'), 'dirty product change')
    $Dirty = Invoke-DevKit -Arguments @('sync', '-Path', $SyncProject, '-SyncAction', 'status')
    Write-Check -Condition ($Dirty.Output -match 'State: dirty') -Message 'sync status detects tracked dirt'
    $DirtyRefBefore = ([string](Invoke-TestGit -RepositoryPath $SyncRepo -Arguments @('rev-parse', 'refs/devkit-sync/state')).Output | Select-Object -Last 1).Trim()
    $DirtyAdopt = Invoke-DevKit -Arguments @('sync', '-Path', $SyncProject, '-SyncAction', 'adopt', '-Approve')
    Write-Check -Condition ($DirtyAdopt.ExitCode -eq 4) -Message 'dirty tracked worktree refuses adoption'
    $DirtyRefAfter = ([string](Invoke-TestGit -RepositoryPath $SyncRepo -Arguments @('rev-parse', 'refs/devkit-sync/state')).Output | Select-Object -Last 1).Trim()
    Write-Check -Condition ($DirtyRefAfter -eq $DirtyRefBefore) -Message 'dirty refusal does not write a checkpoint'
    $null = Invoke-TestGit -RepositoryPath $SyncProject -Arguments @('restore', '--', 'product-file.txt')

    Write-DevKitTextFile -Path (Join-Path $SyncProject '.git/MERGE_HEAD') -Content ('0123456789012345678901234567890123456789' + [Environment]::NewLine)
    $InProgress = Invoke-DevKit -Arguments @('sync', '-Path', $SyncProject, '-SyncAction', 'status')
    Write-Check -Condition ($InProgress.Output -match 'State: operation-in-progress') -Message 'sync status detects an in-progress operation'
    $InProgressAdopt = Invoke-DevKit -Arguments @('sync', '-Path', $SyncProject, '-SyncAction', 'adopt', '-Approve')
    Write-Check -Condition ($InProgressAdopt.ExitCode -eq 4) -Message 'in-progress operation refuses adoption'
    Remove-Item -LiteralPath (Join-Path $SyncProject '.git/MERGE_HEAD') -Force

    $PrivateHeadBeforeReset = ([string](Invoke-TestGit -RepositoryPath $SyncRepo -Arguments @('rev-parse', 'HEAD')).Output | Select-Object -Last 1).Trim()
    $null = Invoke-TestGit -RepositoryPath $SyncProject -Arguments @('reset', '--hard', 'HEAD~1')
    $ResetStatus = Invoke-DevKit -Arguments @('sync', '-Path', $SyncProject, '-SyncAction', 'status')
    Write-Check -Condition ($ResetStatus.Output -match 'State: external-change') -Message 'direct product reset is detected as external change'
    $AdoptReset = Invoke-DevKit -Arguments @('sync', '-Path', $SyncProject, '-SyncAction', 'adopt', '-Approve')
    Write-Check -Condition ($AdoptReset.ExitCode -eq 0) -Message 'direct product reset adopts current state'
    $PrivateHeadAfterReset = ([string](Invoke-TestGit -RepositoryPath $SyncRepo -Arguments @('rev-parse', 'HEAD')).Output | Select-Object -Last 1).Trim()
    Write-Check -Condition ($PrivateHeadAfterReset -eq $PrivateHeadBeforeReset) -Message 'direct product reset leaves private history untouched'

    Write-Host ''
    Write-Host 'Test: submodule pin drift' -ForegroundColor Cyan
    $Super = Join-Path $TestRoot 'sync-superproject'
    $Child = Join-Path $TestRoot 'sync-child'
    New-TestGitRepository -Path $Super
    New-TestGitRepository -Path $Child
    Write-DevKitTextFile -Path (Join-Path $Child 'child.txt') -Content ('child source' + [Environment]::NewLine)
    $null = Invoke-TestGit -RepositoryPath $Child -Arguments @('add', 'child.txt')
    $null = Invoke-TestGit -RepositoryPath $Child -Arguments @('-c', 'user.name=DevKit', '-c', 'user.email=devkit@example.invalid', 'commit', '-m', 'Child initial commit')
    $null = Invoke-TestGit -RepositoryPath $Super -Arguments @('-c', 'protocol.file.allow=always', 'submodule', 'add', $Child, 'child')
    $null = Invoke-TestGit -RepositoryPath $Super -Arguments @('-c', 'user.name=DevKit', '-c', 'user.email=devkit@example.invalid', 'commit', '-m', 'Add child submodule')
    $SuperInit = Invoke-DevKit -Arguments @('init', '-Path', $Super, '-ProjectId', 'sync-superproject', '-WorkspaceKind', 'superproject')
    Write-Check -Condition ($SuperInit.ExitCode -eq 0) -Message 'submodule fixture initializes'
    Write-DevKitTextFile -Path (Join-Path $Super '.devkit/profile/repos/child/AGENTS.md') -Content ('# Child profile' + [Environment]::NewLine)
    Set-TestConfig -Path (Join-Path $Super '.devkit/config.json') -Mutate {
        param($Config)
        $Config.repositories = @(
            [pscustomobject]@{
                id = 'child'
                path = 'child'
                kind = 'submodule'
                required = $true
                profile = '.devkit/profile/repos/child/AGENTS.md'
            }
        )
    }
    $SuperSetup = Invoke-DevKit -Arguments @('setup', '-Path', $Super)
    Write-Check -Condition ($SuperSetup.ExitCode -eq 0) -Message "submodule setup succeeds: $($SuperSetup.Output)"
    $null = Invoke-TestGit -RepositoryPath $Super -Arguments @('add', '-A')
    $null = Invoke-TestGit -RepositoryPath $Super -Arguments @('-c', 'user.name=DevKit', '-c', 'user.email=devkit@example.invalid', 'commit', '-m', 'Record superproject state')
    $null = Invoke-TestGit -RepositoryPath (Join-Path $Super '.devkit') -Arguments @('add', '-A')
    $null = Invoke-TestGit -RepositoryPath (Join-Path $Super '.devkit') -Arguments @('-c', 'user.name=DevKit', '-c', 'user.email=devkit@example.invalid', 'commit', '-m', 'Record private superproject state')
    $SuperAdopt = Invoke-DevKit -Arguments @('sync', '-Path', $Super, '-SyncAction', 'adopt', '-Approve')
    Write-Check -Condition ($SuperAdopt.ExitCode -eq 0) -Message "submodule initial adoption succeeds: $($SuperAdopt.Output)"
    $SuperPaired = Invoke-DevKit -Arguments @('sync', '-Path', $Super, '-SyncAction', 'status')
    Write-Check -Condition ($SuperPaired.Output -match 'State: paired') -Message 'aligned submodule is paired'

    $SuperChild = Join-Path $Super 'child'
    Write-DevKitTextFile -Path (Join-Path $SuperChild 'child.txt') -Content ('child changed' + [Environment]::NewLine)
    $null = Invoke-TestGit -RepositoryPath $SuperChild -Arguments @('add', 'child.txt')
    $null = Invoke-TestGit -RepositoryPath $SuperChild -Arguments @('-c', 'user.name=DevKit', '-c', 'user.email=devkit@example.invalid', 'commit', '-m', 'Child moves beyond pin')
    $PinDrift = Invoke-DevKit -Arguments @('sync', '-Path', $Super, '-SyncAction', 'status')
    Write-Check -Condition ($PinDrift.Output -match 'State: pin-drift') -Message "sync status detects submodule pin drift: $($PinDrift.Output)"
    $PinRefBefore = ([string](Invoke-TestGit -RepositoryPath (Join-Path $Super '.devkit') -Arguments @('rev-parse', 'refs/devkit-sync/state')).Output | Select-Object -Last 1).Trim()
    $PinAdopt = Invoke-DevKit -Arguments @('sync', '-Path', $Super, '-SyncAction', 'adopt', '-Approve')
    Write-Check -Condition ($PinAdopt.ExitCode -eq 4) -Message "pin drift refuses adoption: $($PinAdopt.Output)"
    $PinRefAfter = ([string](Invoke-TestGit -RepositoryPath (Join-Path $Super '.devkit') -Arguments @('rev-parse', 'refs/devkit-sync/state')).Output | Select-Object -Last 1).Trim()
    Write-Check -Condition ($PinRefAfter -eq $PinRefBefore) -Message 'pin-drift refusal does not write a checkpoint'
    $RootPin = ([string](Invoke-TestGit -RepositoryPath $Super -Arguments @('ls-tree', 'HEAD', '--', 'child')).Output | Select-Object -Last 1)
    Write-Check -Condition ($RootPin -match '^160000') -Message 'pin-drift refusal leaves the root gitlink unchanged'

    $PinnedChildHead = ([string]$RootPin -split '\s+')[2]
    $null = Invoke-TestGit -RepositoryPath $SuperChild -Arguments @('reset', '--hard', $PinnedChildHead)
    $ChildGitDir = ([string](Invoke-TestGit -RepositoryPath $SuperChild -Arguments @('rev-parse', '--git-dir')).Output | Select-Object -Last 1).Trim()
    if (-not [System.IO.Path]::IsPathRooted($ChildGitDir)) {
        $ChildGitDir = Join-Path $SuperChild $ChildGitDir
    }
    $ChildMergeHead = Join-Path $ChildGitDir 'MERGE_HEAD'
    Write-DevKitTextFile -Path $ChildMergeHead -Content ('0123456789012345678901234567890123456789' + [Environment]::NewLine)
    $ChildInProgress = Invoke-DevKit -Arguments @('sync', '-Path', $Super, '-SyncAction', 'status')
    Write-Check -Condition ($ChildInProgress.Output -match 'State: operation-in-progress') -Message "sync status detects a submodule operation in its real Git directory: $($ChildInProgress.Output)"
    $ChildInProgressAdopt = Invoke-DevKit -Arguments @('sync', '-Path', $Super, '-SyncAction', 'adopt', '-Approve')
    Write-Check -Condition ($ChildInProgressAdopt.ExitCode -eq 4 -and $ChildInProgressAdopt.Output -match 'State: operation-in-progress') -Message "submodule operation refuses adoption: $($ChildInProgressAdopt.Output)"
    Remove-Item -LiteralPath $ChildMergeHead -Force
    $ChildOperationCleared = Invoke-DevKit -Arguments @('sync', '-Path', $Super, '-SyncAction', 'status')
    Write-Check -Condition ($ChildOperationCleared.Output -match 'State: paired') -Message "clearing the submodule operation restores paired state: $($ChildOperationCleared.Output)"

    [System.IO.File]::AppendAllText((Join-Path $SuperChild 'child.txt'), 'dirty child change')
    $DirtyChild = Invoke-DevKit -Arguments @('sync', '-Path', $Super, '-SyncAction', 'status')
    Write-Check -Condition ($DirtyChild.Output -match 'State: dirty') -Message 'sync status detects tracked dirt inside a child'
    $DirtyChildAdopt = Invoke-DevKit -Arguments @('sync', '-Path', $Super, '-SyncAction', 'adopt', '-Approve')
    Write-Check -Condition ($DirtyChildAdopt.ExitCode -eq 4 -and $DirtyChildAdopt.Output -match 'State: dirty') -Message 'dirty child refuses adoption'
    $null = Invoke-TestGit -RepositoryPath $SuperChild -Arguments @('restore', '--', 'child.txt')
    $CleanChild = Invoke-DevKit -Arguments @('sync', '-Path', $Super, '-SyncAction', 'status')
    Write-Check -Condition ($CleanChild.Output -match 'State: paired') -Message 'restoring the child restores paired state'

    Set-TestConfig -Path (Join-Path $Super '.devkit/config.json') -Mutate {
        param($Config)
        $FirstRepository = @($Config.repositories)[0]
        $Config.repositories = @($FirstRepository, $FirstRepository)
    }
    $null = Invoke-TestGit -RepositoryPath (Join-Path $Super '.devkit') -Arguments @('add', 'config.json')
    $null = Invoke-TestGit -RepositoryPath (Join-Path $Super '.devkit') -Arguments @('-c', 'user.name=DevKit', '-c', 'user.email=devkit@example.invalid', 'commit', '-m', 'Duplicate repository identity fixture')
    $DuplicateRefBefore = ([string](Invoke-TestGit -RepositoryPath (Join-Path $Super '.devkit') -Arguments @('rev-parse', 'refs/devkit-sync/state')).Output | Select-Object -Last 1).Trim()
    $DuplicateStatus = Invoke-DevKit -Arguments @('sync', '-Path', $Super, '-SyncAction', 'status')
    Write-Check -Condition ($DuplicateStatus.ExitCode -eq 1 -and $DuplicateStatus.Output -match "duplicate repository id 'child'") -Message "duplicate repository identities produce a clear config error: $($DuplicateStatus.Output)"
    $DuplicateAdopt = Invoke-DevKit -Arguments @('sync', '-Path', $Super, '-SyncAction', 'adopt', '-Approve')
    Write-Check -Condition ($DuplicateAdopt.ExitCode -eq 1 -and $DuplicateAdopt.Output -match "duplicate repository id 'child'") -Message 'duplicate repository identities refuse adoption before metadata writes'
    $DuplicateRefAfter = ([string](Invoke-TestGit -RepositoryPath (Join-Path $Super '.devkit') -Arguments @('rev-parse', 'refs/devkit-sync/state')).Output | Select-Object -Last 1).Trim()
    Write-Check -Condition ($DuplicateRefAfter -eq $DuplicateRefBefore) -Message 'ambiguous refusal does not write a checkpoint'

    Write-Host ''
    Write-Host 'Test: unborn HEAD refusal' -ForegroundColor Cyan
    $Unborn = Join-Path $TestRoot 'sync-unborn'
    New-TestGitRepository -Path $Unborn
    $UnbornInit = Invoke-DevKit -Arguments @('init', '-Path', $Unborn, '-ProjectId', 'sync-unborn')
    Write-Check -Condition ($UnbornInit.ExitCode -eq 0) -Message 'unborn fixture initializes'
    $UnbornSetup = Invoke-DevKit -Arguments @('setup', '-Path', $Unborn)
    Write-Check -Condition ($UnbornSetup.ExitCode -eq 0) -Message 'unborn fixture setup succeeds'
    $UnbornStatus = Invoke-DevKit -Arguments @('sync', '-Path', $Unborn, '-SyncAction', 'status')
    Write-Check -Condition ($UnbornStatus.ExitCode -eq 1 -and $UnbornStatus.Output -match 'Could not resolve HEAD') -Message "unborn product HEAD fails with actionable text: $($UnbornStatus.Output)"

    Write-Host ''

. (Join-Path $PSScriptRoot '11-sync-reset.ps1')
. (Join-Path $PSScriptRoot '12-sync-commit.ps1')
. (Join-Path $PSScriptRoot '13-sync-branch.ps1')
. (Join-Path $PSScriptRoot '15-sync-merge.ps1')
. (Join-Path $PSScriptRoot '16-sync-remote.ps1')
. (Join-Path $PSScriptRoot '17-sync-rebase.ps1')
