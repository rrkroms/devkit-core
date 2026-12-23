# DevKit test suite: local sync branch creation and switching

function Get-SyncBranchRef {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$RepositoryPath,
        [Parameter(Mandatory = $true)][string]$Name
    )

    $Result = Invoke-TestGit -RepositoryPath $RepositoryPath -Arguments @('rev-parse', '--verify', ('refs/heads/' + $Name))
    if ($Result.ExitCode -ne 0) {
        return ''
    }
    return ([string]$Result.Output | Select-Object -Last 1).Trim()
}

function Get-SyncBranchRefs {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$RepositoryPath)

    $Result = Invoke-TestGit -RepositoryPath $RepositoryPath -Arguments @('for-each-ref', '--format=%(refname)', 'refs/heads')
    return @($Result.Output | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) } | ForEach-Object { ([string]$_).Trim() } | Sort-Object)
}

function Get-SyncBranchRemoteRefs {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$RepositoryPath)

    $Result = Invoke-TestGit -RepositoryPath $RepositoryPath -Arguments @('for-each-ref', '--format=%(refname)', 'refs/remotes')
    return @($Result.Output | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) } | ForEach-Object { ([string]$_).Trim() } | Sort-Object)
}

function Get-SyncBranchContent {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$Path)

    return [System.IO.File]::ReadAllText($Path)
}

function Get-SyncBranchLockFiles {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)]$Fixture)

    $Files = @()
    $SyncRoot = Join-Path $Fixture.Repo 'sync'
    if (Test-Path -LiteralPath $SyncRoot -PathType Container) {
        $Files += @(Get-ChildItem -LiteralPath $SyncRoot -File -ErrorAction SilentlyContinue | ForEach-Object { $_.Name })
    }
    return @($Files | Sort-Object)
}

Write-Host 'Test: branch argument gates and approval plans' -ForegroundColor Cyan
$BranchPlanFixture = New-SyncCommitFixture -Name 'sync-branch-plan'
$BranchPlanProductHead = Get-SyncCommitHead -RepositoryPath $BranchPlanFixture.Root
$BranchPlanPrivateHead = Get-SyncCommitHead -RepositoryPath $BranchPlanFixture.Repo
$BranchPlanProductBranch = Get-SyncCommitBranch -RepositoryPath $BranchPlanFixture.Root
$BranchPlanPrivateBranch = Get-SyncCommitBranch -RepositoryPath $BranchPlanFixture.Repo
$BranchPlanCheckpoint = Get-SyncCommitRef -RepositoryPath $BranchPlanFixture.Repo -Ref 'refs/devkit-sync/state'
$BranchPlanProductIndex = Get-DevKitFileHash -Path (Join-Path $BranchPlanFixture.Root '.git/index')
$BranchPlanPrivateIndex = Get-DevKitFileHash -Path (Join-Path $BranchPlanFixture.Repo '.git/index')
$BranchPlanProductRefs = Get-SyncBranchRefs -RepositoryPath $BranchPlanFixture.Root
$BranchPlanPrivateRefs = Get-SyncBranchRefs -RepositoryPath $BranchPlanFixture.Repo

$BranchNoAction = Invoke-DevKit -Arguments @('sync', '-Path', $BranchPlanFixture.Root, '-SyncAction', 'branch', '-Name', 'feature', '-Scope', 'product')
Write-Check -Condition ($BranchNoAction.ExitCode -eq 1 -and $BranchNoAction.Output -match 'Pass -BranchAction') -Message "branch requires -BranchAction: $($BranchNoAction.Output)"
$BranchNoName = Invoke-DevKit -Arguments @('sync', '-Path', $BranchPlanFixture.Root, '-SyncAction', 'branch', '-BranchAction', 'create', '-Scope', 'product')
Write-Check -Condition ($BranchNoName.ExitCode -eq 1 -and $BranchNoName.Output -match 'Pass -Name') -Message "branch requires -Name: $($BranchNoName.Output)"
$BranchNoScope = Invoke-DevKit -Arguments @('sync', '-Path', $BranchPlanFixture.Root, '-SyncAction', 'branch', '-BranchAction', 'create', '-Name', 'feature')
Write-Check -Condition ($BranchNoScope.ExitCode -eq 1 -and $BranchNoScope.Output -match 'Pass -Scope') -Message "branch requires -Scope: $($BranchNoScope.Output)"
$BranchSwitchFrom = Invoke-DevKit -Arguments @('sync', '-Path', $BranchPlanFixture.Root, '-SyncAction', 'branch', '-BranchAction', 'switch', '-Name', 'feature', '-Scope', 'product', '-From', $BranchPlanProductHead)
Write-Check -Condition ($BranchSwitchFrom.ExitCode -eq 1 -and $BranchSwitchFrom.Output -match 'does not accept -From') -Message "branch switch rejects -From: $($BranchSwitchFrom.Output)"
$BranchPreserve = Invoke-DevKit -Arguments @('sync', '-Path', $BranchPlanFixture.Root, '-SyncAction', 'branch', '-BranchAction', 'create', '-Name', 'feature', '-Scope', 'product', '-PreserveLocal')
Write-Check -Condition ($BranchPreserve.ExitCode -eq 1 -and $BranchPreserve.Output -match 'does not accept -PreserveLocal') -Message "branch rejects -PreserveLocal: $($BranchPreserve.Output)"
$BranchMessage = Invoke-DevKit -Arguments @('sync', '-Path', $BranchPlanFixture.Root, '-SyncAction', 'branch', '-BranchAction', 'create', '-Name', 'feature', '-Scope', 'product', '-Message', 'branch message')
Write-Check -Condition ($BranchMessage.ExitCode -eq 1 -and $BranchMessage.Output -match 'does not accept -Message') -Message "branch rejects -Message: $($BranchMessage.Output)"
$BranchTo = Invoke-DevKit -Arguments @('sync', '-Path', $BranchPlanFixture.Root, '-SyncAction', 'branch', '-BranchAction', 'create', '-Name', 'feature', '-Scope', 'product', '-To', $BranchPlanProductHead)
Write-Check -Condition ($BranchTo.ExitCode -eq 1 -and $BranchTo.Output -match 'does not accept -To') -Message "branch rejects -To: $($BranchTo.Output)"
$BranchNonBranch = Invoke-DevKit -Arguments @('sync', '-Path', $BranchPlanFixture.Root, '-SyncAction', 'status', '-BranchAction', 'create')
Write-Check -Condition ($BranchNonBranch.ExitCode -eq 1 -and $BranchNonBranch.Output -match 'Branch options require -SyncAction branch') -Message "non-branch sync rejects branch options: $($BranchNonBranch.Output)"
$BranchBadFrom = Invoke-DevKit -Arguments @('sync', '-Path', $BranchPlanFixture.Root, '-SyncAction', 'branch', '-BranchAction', 'create', '-Name', 'feature', '-Scope', 'product', '-From', 'abc', '-Approve')
Write-Check -Condition ($BranchBadFrom.ExitCode -eq 1 -and $BranchBadFrom.Output -match 'full 40-character commit id') -Message "branch create refuses a malformed source commit: $($BranchBadFrom.Output)"

$BranchCreatePlan = Invoke-DevKit -Arguments @('sync', '-Path', $BranchPlanFixture.Root, '-SyncAction', 'branch', '-BranchAction', 'create', '-Name', 'feature', '-Scope', 'product')
Write-Check -Condition ($BranchCreatePlan.ExitCode -eq 3) -Message "branch create plan without approval exits 3: $($BranchCreatePlan.Output)"
Write-Check -Condition ($BranchCreatePlan.Output -match '(?m)^Plan: branch create\r?$' -and $BranchCreatePlan.Output -match '(?m)^Action: create\r?$') -Message 'branch create plan prints its action'
Write-Check -Condition ($BranchCreatePlan.Output -match '(?m)^Scope: product\r?$' -and $BranchCreatePlan.Output -match '(?m)^Name: feature\r?$') -Message 'branch create plan prints scope and name'
Write-Check -Condition ($BranchCreatePlan.Output -match '(?m)^From: <current HEAD per repository>\r?$') -Message 'branch create plan names the default HEAD source'
Write-Check -Condition ($BranchCreatePlan.Output -match ('(?m)^Checkpoint: ' + [regex]::Escape($BranchPlanCheckpoint) + '\r?$')) -Message 'branch create plan prints the current checkpoint'
Write-Check -Condition ($BranchCreatePlan.Output -match ('(?m)^  product  ' + [regex]::Escape($BranchPlanProductBranch) + '  ' + [regex]::Escape($BranchPlanProductHead) + ' -> feature \(' + [regex]::Escape($BranchPlanProductHead) + '\)\r?$')) -Message 'branch create plan prints the repository branch, head and target'
Write-Check -Condition ($BranchCreatePlan.Output -match 'Metadata: none; create does not change the current branch, index or worktree\.') -Message 'branch create plan explains that no metadata is written'
Write-Check -Condition ($BranchCreatePlan.Output -match 'No changes have been made\. Rerun with -Approve') -Message 'branch create plan asks for explicit approval'
$BranchPlanProductHeadAfter = Get-SyncCommitHead -RepositoryPath $BranchPlanFixture.Root
$BranchPlanPrivateHeadAfter = Get-SyncCommitHead -RepositoryPath $BranchPlanFixture.Repo
$BranchPlanCheckpointAfter = Get-SyncCommitRef -RepositoryPath $BranchPlanFixture.Repo -Ref 'refs/devkit-sync/state'
$BranchPlanProductIndexAfter = Get-DevKitFileHash -Path (Join-Path $BranchPlanFixture.Root '.git/index')
$BranchPlanPrivateIndexAfter = Get-DevKitFileHash -Path (Join-Path $BranchPlanFixture.Repo '.git/index')
Write-Check -Condition ((Get-SyncBranchRef -RepositoryPath $BranchPlanFixture.Root -Name 'feature') -eq '' -and (Get-SyncBranchRef -RepositoryPath $BranchPlanFixture.Repo -Name 'feature') -eq '') -Message 'unapproved branch create plan creates no branch'
Write-Check -Condition ($BranchPlanProductHeadAfter -eq $BranchPlanProductHead -and $BranchPlanPrivateHeadAfter -eq $BranchPlanPrivateHead -and $BranchPlanCheckpointAfter -eq $BranchPlanCheckpoint) -Message 'unapproved branch create plan leaves every ref unchanged'
Write-Check -Condition ($BranchPlanProductIndexAfter -eq $BranchPlanProductIndex -and $BranchPlanPrivateIndexAfter -eq $BranchPlanPrivateIndex) -Message 'unapproved branch create plan leaves both indexes unchanged'
Write-Check -Condition ((@(Get-SyncBranchRefs -RepositoryPath $BranchPlanFixture.Root) -join ',') -eq ($BranchPlanProductRefs -join ',') -and (@(Get-SyncBranchRefs -RepositoryPath $BranchPlanFixture.Repo) -join ',') -eq ($BranchPlanPrivateRefs -join ',')) -Message 'unapproved branch create plan leaves branch refs unchanged'
Write-Check -Condition (@(Get-SyncBranchLockFiles -Fixture $BranchPlanFixture).Count -eq 0) -Message 'unapproved branch create plan leaves no lock or transient state'

$null = Invoke-TestGit -RepositoryPath $BranchPlanFixture.Root -Arguments @('branch', 'switch-target')
$BranchSwitchPlan = Invoke-DevKit -Arguments @('sync', '-Path', $BranchPlanFixture.Root, '-SyncAction', 'branch', '-BranchAction', 'switch', '-Name', 'switch-target', '-Scope', 'product')
Write-Check -Condition ($BranchSwitchPlan.ExitCode -eq 3) -Message "branch switch plan without approval exits 3: $($BranchSwitchPlan.Output)"
Write-Check -Condition ($BranchSwitchPlan.Output -match '(?m)^Plan: branch switch\r?$' -and $BranchSwitchPlan.Output -match '(?m)^Action: switch\r?$') -Message 'branch switch plan prints its action'
Write-Check -Condition ($BranchSwitchPlan.Output -notmatch '(?m)^From:') -Message 'branch switch plan does not print a source commit'
Write-Check -Condition ($BranchSwitchPlan.Output -match ('(?m)^  product  ' + [regex]::Escape($BranchPlanProductBranch) + ' -> switch-target  ' + [regex]::Escape($BranchPlanProductHead) + ' -> ' + [regex]::Escape($BranchPlanProductHead) + '\r?$')) -Message 'branch switch plan prints the current-to-target transition'
Write-Check -Condition ($BranchSwitchPlan.Output -match '(?m)^Metadata: operation=branch scope=product target=switch-target\r?$') -Message 'branch switch plan prints metadata intent'
Write-Check -Condition ($BranchSwitchPlan.Output -match 'No changes have been made\. Rerun with -Approve') -Message 'branch switch plan asks for explicit approval'
Write-Check -Condition ((Get-SyncCommitBranch -RepositoryPath $BranchPlanFixture.Root) -eq $BranchPlanProductBranch -and (Get-SyncCommitHead -RepositoryPath $BranchPlanFixture.Root) -eq $BranchPlanProductHead -and (Get-SyncCommitRef -RepositoryPath $BranchPlanFixture.Repo -Ref 'refs/devkit-sync/state') -eq $BranchPlanCheckpoint) -Message 'unapproved branch switch plan leaves the current branch, head and metadata unchanged'
Write-Check -Condition (@(Get-SyncBranchLockFiles -Fixture $BranchPlanFixture).Count -eq 0) -Message 'unapproved branch switch plan leaves no lock or transient state'

$BranchInvalidNames = @(
    @{ Name = '-bad'; Pattern = "must not start with '-'" },
    @{ Name = 'bad..name'; Pattern = 'not a valid local branch name' },
    @{ Name = 'bad name'; Pattern = 'not a valid local branch name' },
    @{ Name = 'HEAD'; Pattern = 'not a valid local branch name' },
    @{ Name = 'bad~1'; Pattern = 'not a valid local branch name' }
)
foreach ($BranchInvalidName in $BranchInvalidNames) {
    $BranchInvalid = Invoke-DevKit -Arguments @('sync', '-Path', $BranchPlanFixture.Root, '-SyncAction', 'branch', '-BranchAction', 'create', '-Name', $BranchInvalidName.Name, '-Scope', 'product', '-Approve')
    Write-Check -Condition ($BranchInvalid.ExitCode -eq 4 -and $BranchInvalid.Output -match $BranchInvalidName.Pattern) -Message "branch create refuses invalid name '$($BranchInvalidName.Name)': $($BranchInvalid.Output)"
}
Write-Check -Condition ((@(Get-SyncBranchRefs -RepositoryPath $BranchPlanFixture.Root) -join ',') -eq ((@($BranchPlanProductRefs) + 'refs/heads/switch-target' | Sort-Object) -join ',') -and (Get-SyncCommitRef -RepositoryPath $BranchPlanFixture.Repo -Ref 'refs/devkit-sync/state') -eq $BranchPlanCheckpoint) -Message 'invalid branch names create no branch or metadata'

$BranchCreateExisting = Invoke-DevKit -Arguments @('sync', '-Path', $BranchPlanFixture.Root, '-SyncAction', 'branch', '-BranchAction', 'create', '-Name', 'switch-target', '-Scope', 'product', '-Approve')
Write-Check -Condition ($BranchCreateExisting.ExitCode -eq 4 -and $BranchCreateExisting.Output -match "already exists locally in repository 'product'") -Message "branch create refuses an existing branch: $($BranchCreateExisting.Output)"
$BranchSwitchMissing = Invoke-DevKit -Arguments @('sync', '-Path', $BranchPlanFixture.Root, '-SyncAction', 'branch', '-BranchAction', 'switch', '-Name', 'absent-branch', '-Scope', 'product', '-Approve')
Write-Check -Condition ($BranchSwitchMissing.ExitCode -eq 4 -and $BranchSwitchMissing.Output -match "does not exist locally in repository 'product'") -Message "branch switch refuses a missing branch: $($BranchSwitchMissing.Output)"
Write-Check -Condition ((Get-SyncCommitBranch -RepositoryPath $BranchPlanFixture.Root) -eq $BranchPlanProductBranch -and (Get-SyncCommitHead -RepositoryPath $BranchPlanFixture.Root) -eq $BranchPlanProductHead -and (Get-SyncCommitRef -RepositoryPath $BranchPlanFixture.Repo -Ref 'refs/devkit-sync/state') -eq $BranchPlanCheckpoint) -Message 'existing and missing branch refusals change no branch or metadata'

Write-Host ''
Write-Host 'Test: branch create for all scopes' -ForegroundColor Cyan
$BranchCreateIndexBefore = Get-DevKitFileHash -Path (Join-Path $BranchPlanFixture.Root '.git/index')
$BranchProductCreate = Invoke-DevKit -Arguments @('sync', '-Path', $BranchPlanFixture.Root, '-SyncAction', 'branch', '-BranchAction', 'create', '-Name', 'feature-product', '-Scope', 'product', '-Approve')
Write-Check -Condition ($BranchProductCreate.ExitCode -eq 0) -Message "product branch create succeeds: $($BranchProductCreate.Output)"
Write-Check -Condition ($BranchProductCreate.Output -match 'Branch create completed\.' -and $BranchProductCreate.Output -match ('(?m)^  product  feature-product  ' + [regex]::Escape($BranchPlanProductHead) + '\r?$')) -Message 'product branch create prints the created branch target'
Write-Check -Condition ($BranchProductCreate.Output -match '(?m)^Metadata: none\r?$' -and $BranchProductCreate.Output -match 'State: paired \(unchanged\)') -Message 'product branch create reports no metadata and unchanged state'
Write-Check -Condition ((Get-SyncBranchRef -RepositoryPath $BranchPlanFixture.Root -Name 'feature-product') -eq $BranchPlanProductHead -and (Get-SyncBranchRef -RepositoryPath $BranchPlanFixture.Repo -Name 'feature-product') -eq '') -Message 'product branch create affects only the product repository'
Write-Check -Condition ((Get-SyncCommitBranch -RepositoryPath $BranchPlanFixture.Root) -eq $BranchPlanProductBranch -and (Get-SyncCommitHead -RepositoryPath $BranchPlanFixture.Root) -eq $BranchPlanProductHead -and [string]::IsNullOrWhiteSpace((Get-SyncCommitStatus -RepositoryPath $BranchPlanFixture.Root))) -Message 'product branch create leaves the current branch, head and worktree unchanged'
Write-Check -Condition ((Get-DevKitFileHash -Path (Join-Path $BranchPlanFixture.Root '.git/index')) -eq $BranchCreateIndexBefore) -Message 'product branch create leaves the product index unchanged'
Write-Check -Condition ((Get-SyncCommitRef -RepositoryPath $BranchPlanFixture.Repo -Ref 'refs/devkit-sync/state') -eq $BranchPlanCheckpoint) -Message 'product branch create writes no metadata'
Write-Check -Condition (@(Get-SyncBranchRemoteRefs -RepositoryPath $BranchPlanFixture.Root).Count -eq 0 -and @(Get-SyncBranchRemoteRefs -RepositoryPath $BranchPlanFixture.Repo).Count -eq 0) -Message 'product branch create creates no remote-tracking branch'

$BranchCreatePrivateIndexBefore = Get-DevKitFileHash -Path (Join-Path $BranchPlanFixture.Repo '.git/index')
$BranchPrivateCreate = Invoke-DevKit -Arguments @('sync', '-Path', $BranchPlanFixture.Root, '-SyncAction', 'branch', '-BranchAction', 'create', '-Name', 'feature-devkit', '-Scope', 'devkit', '-Approve')
Write-Check -Condition ($BranchPrivateCreate.ExitCode -eq 0) -Message "devkit branch create succeeds: $($BranchPrivateCreate.Output)"
Write-Check -Condition ($BranchPrivateCreate.Output -match 'Branch create completed\.' -and $BranchPrivateCreate.Output -match ('(?m)^  devkit  feature-devkit  ' + [regex]::Escape($BranchPlanPrivateHead) + '\r?$')) -Message 'devkit branch create prints the created branch target'
Write-Check -Condition ((Get-SyncBranchRef -RepositoryPath $BranchPlanFixture.Repo -Name 'feature-devkit') -eq $BranchPlanPrivateHead -and (Get-SyncBranchRef -RepositoryPath $BranchPlanFixture.Root -Name 'feature-devkit') -eq '') -Message 'devkit branch create affects only the private repository'
Write-Check -Condition ((Get-SyncCommitBranch -RepositoryPath $BranchPlanFixture.Repo) -eq $BranchPlanPrivateBranch -and (Get-SyncCommitHead -RepositoryPath $BranchPlanFixture.Repo) -eq $BranchPlanPrivateHead -and [string]::IsNullOrWhiteSpace((Get-SyncCommitStatus -RepositoryPath $BranchPlanFixture.Repo))) -Message 'devkit branch create leaves the current branch, head and worktree unchanged'
Write-Check -Condition ((Get-DevKitFileHash -Path (Join-Path $BranchPlanFixture.Repo '.git/index')) -eq $BranchCreatePrivateIndexBefore) -Message 'devkit branch create leaves the private index unchanged'
Write-Check -Condition ((Get-SyncCommitRef -RepositoryPath $BranchPlanFixture.Repo -Ref 'refs/devkit-sync/state') -eq $BranchPlanCheckpoint) -Message 'devkit branch create writes no metadata'

$BranchWorkspaceFixture = New-SyncCommitSubmoduleFixture -Name 'sync-branch-workspace'
$BranchWorkspaceChildHead = Get-SyncCommitHead -RepositoryPath $BranchWorkspaceFixture.Child
$BranchWorkspaceProductHead = Get-SyncCommitHead -RepositoryPath $BranchWorkspaceFixture.Root
$BranchWorkspacePrivateHead = Get-SyncCommitHead -RepositoryPath $BranchWorkspaceFixture.Repo
$BranchWorkspaceChildBranch = Get-SyncCommitBranch -RepositoryPath $BranchWorkspaceFixture.Child
$BranchWorkspaceProductBranch = Get-SyncCommitBranch -RepositoryPath $BranchWorkspaceFixture.Root
$BranchWorkspacePrivateBranch = Get-SyncCommitBranch -RepositoryPath $BranchWorkspaceFixture.Repo
$BranchWorkspaceCheckpoint = Get-SyncCommitRef -RepositoryPath $BranchWorkspaceFixture.Repo -Ref 'refs/devkit-sync/state'
$BranchWorkspacePlan = Get-DevKitSyncBranchPlan -ProjectRoot $BranchWorkspaceFixture.Root -BranchAction create -Name 'ws-feature' -Scope workspace
Write-Check -Condition ((@($BranchWorkspacePlan.Repositories | ForEach-Object { [string]$_.id }) -join ',') -eq 'child,product,devkit') -Message 'workspace branch plan orders configured children, product and devkit'
$BranchWorkspaceRemoteRefsBefore = @{
    child   = @(Get-SyncBranchRemoteRefs -RepositoryPath $BranchWorkspaceFixture.Child)
    product = @(Get-SyncBranchRemoteRefs -RepositoryPath $BranchWorkspaceFixture.Root)
    devkit  = @(Get-SyncBranchRemoteRefs -RepositoryPath $BranchWorkspaceFixture.Repo)
}
$BranchWorkspaceCreate = Invoke-DevKit -Arguments @('sync', '-Path', $BranchWorkspaceFixture.Root, '-SyncAction', 'branch', '-BranchAction', 'create', '-Name', 'ws-feature', '-Scope', 'workspace', '-Approve')
Write-Check -Condition ($BranchWorkspaceCreate.ExitCode -eq 0) -Message "workspace branch create succeeds: $($BranchWorkspaceCreate.Output)"
$BranchWorkspaceChildLine = [regex]::Match([string]$BranchWorkspaceCreate.Output, ('(?m)^  child  ws-feature  ' + [regex]::Escape($BranchWorkspaceChildHead) + '\r?$'))
$BranchWorkspaceProductLine = [regex]::Match([string]$BranchWorkspaceCreate.Output, ('(?m)^  product  ws-feature  ' + [regex]::Escape($BranchWorkspaceProductHead) + '\r?$'))
$BranchWorkspaceDevKitLine = [regex]::Match([string]$BranchWorkspaceCreate.Output, ('(?m)^  devkit  ws-feature  ' + [regex]::Escape($BranchWorkspacePrivateHead) + '\r?$'))
Write-Check -Condition ($BranchWorkspaceChildLine.Success -and $BranchWorkspaceProductLine.Success -and $BranchWorkspaceDevKitLine.Success -and $BranchWorkspaceChildLine.Index -lt $BranchWorkspaceProductLine.Index -and $BranchWorkspaceProductLine.Index -lt $BranchWorkspaceDevKitLine.Index) -Message 'workspace branch create reports child, product and devkit in order'
Write-Check -Condition ((Get-SyncBranchRef -RepositoryPath $BranchWorkspaceFixture.Child -Name 'ws-feature') -eq $BranchWorkspaceChildHead -and (Get-SyncBranchRef -RepositoryPath $BranchWorkspaceFixture.Root -Name 'ws-feature') -eq $BranchWorkspaceProductHead -and (Get-SyncBranchRef -RepositoryPath $BranchWorkspaceFixture.Repo -Name 'ws-feature') -eq $BranchWorkspacePrivateHead) -Message 'workspace branch create creates the branch at every repository head'
Write-Check -Condition ((Get-SyncCommitBranch -RepositoryPath $BranchWorkspaceFixture.Child) -eq $BranchWorkspaceChildBranch -and (Get-SyncCommitBranch -RepositoryPath $BranchWorkspaceFixture.Root) -eq $BranchWorkspaceProductBranch -and (Get-SyncCommitBranch -RepositoryPath $BranchWorkspaceFixture.Repo) -eq $BranchWorkspacePrivateBranch) -Message 'workspace branch create leaves every current branch unchanged'
Write-Check -Condition ((Get-SyncCommitHead -RepositoryPath $BranchWorkspaceFixture.Child) -eq $BranchWorkspaceChildHead -and (Get-SyncCommitHead -RepositoryPath $BranchWorkspaceFixture.Root) -eq $BranchWorkspaceProductHead -and (Get-SyncCommitHead -RepositoryPath $BranchWorkspaceFixture.Repo) -eq $BranchWorkspacePrivateHead) -Message 'workspace branch create leaves every head unchanged'
Write-Check -Condition ([string]::IsNullOrWhiteSpace((Get-SyncCommitStatus -RepositoryPath $BranchWorkspaceFixture.Child)) -and [string]::IsNullOrWhiteSpace((Get-SyncCommitStatus -RepositoryPath $BranchWorkspaceFixture.Root)) -and [string]::IsNullOrWhiteSpace((Get-SyncCommitStatus -RepositoryPath $BranchWorkspaceFixture.Repo))) -Message 'workspace branch create leaves every worktree clean'
Write-Check -Condition ((Get-SyncCommitRef -RepositoryPath $BranchWorkspaceFixture.Repo -Ref 'refs/devkit-sync/state') -eq $BranchWorkspaceCheckpoint) -Message 'workspace branch create writes no metadata'
Write-Check -Condition ((@(Get-SyncBranchRemoteRefs -RepositoryPath $BranchWorkspaceFixture.Child) -join ',') -eq ($BranchWorkspaceRemoteRefsBefore.child -join ',') -and (@(Get-SyncBranchRemoteRefs -RepositoryPath $BranchWorkspaceFixture.Root) -join ',') -eq ($BranchWorkspaceRemoteRefsBefore.product -join ',') -and (@(Get-SyncBranchRemoteRefs -RepositoryPath $BranchWorkspaceFixture.Repo) -join ',') -eq ($BranchWorkspaceRemoteRefsBefore.devkit -join ',')) -Message 'workspace branch create creates no remote-tracking branch'
Write-Check -Condition (@(Get-SyncBranchLockFiles -Fixture $BranchWorkspaceFixture).Count -eq 0) -Message 'workspace branch create removes the operation lock'

$BranchWorkspaceExisting = Invoke-DevKit -Arguments @('sync', '-Path', $BranchWorkspaceFixture.Root, '-SyncAction', 'branch', '-BranchAction', 'create', '-Name', 'ws-feature', '-Scope', 'workspace', '-Approve')
Write-Check -Condition ($BranchWorkspaceExisting.ExitCode -eq 4 -and $BranchWorkspaceExisting.Output -match "already exists locally in repository 'child'") -Message "workspace branch create refuses an existing child branch: $($BranchWorkspaceExisting.Output)"
$BranchWorkspaceMissing = Invoke-DevKit -Arguments @('sync', '-Path', $BranchWorkspaceFixture.Root, '-SyncAction', 'branch', '-BranchAction', 'switch', '-Name', 'ws-absent', '-Scope', 'workspace', '-Approve')
Write-Check -Condition ($BranchWorkspaceMissing.ExitCode -eq 4 -and $BranchWorkspaceMissing.Output -match "does not exist locally in repository 'child'") -Message "workspace branch switch refuses a missing child branch: $($BranchWorkspaceMissing.Output)"
Write-Check -Condition ((Get-SyncCommitRef -RepositoryPath $BranchWorkspaceFixture.Repo -Ref 'refs/devkit-sync/state') -eq $BranchWorkspaceCheckpoint) -Message 'workspace existing and missing branch refusals leave metadata unchanged'
$BranchWorkspaceFromMissing = Invoke-DevKit -Arguments @('sync', '-Path', $BranchWorkspaceFixture.Root, '-SyncAction', 'branch', '-BranchAction', 'create', '-Name', 'ws-from', '-Scope', 'workspace', '-From', $BranchWorkspaceProductHead, '-Approve')
Write-Check -Condition ($BranchWorkspaceFromMissing.ExitCode -eq 4 -and $BranchWorkspaceFromMissing.Output -match "not available locally in repository 'child'") -Message "workspace branch create refuses an unavailable source commit: $($BranchWorkspaceFromMissing.Output)"
Write-Check -Condition ((Get-SyncBranchRef -RepositoryPath $BranchWorkspaceFixture.Child -Name 'ws-from') -eq '' -and (Get-SyncBranchRef -RepositoryPath $BranchWorkspaceFixture.Root -Name 'ws-from') -eq '' -and (Get-SyncBranchRef -RepositoryPath $BranchWorkspaceFixture.Repo -Name 'ws-from') -eq '') -Message 'workspace unavailable source refusal creates no branch'

Write-Host ''
Write-Host 'Test: branch create with explicit source commit' -ForegroundColor Cyan
$BranchFromFixture = New-SyncCommitFixture -Name 'sync-branch-from'
$BranchFromOldProduct = Get-SyncCommitHead -RepositoryPath $BranchFromFixture.Root
$BranchFromPrivateHead = Get-SyncCommitHead -RepositoryPath $BranchFromFixture.Repo
$BranchFromProductBranch = Get-SyncCommitBranch -RepositoryPath $BranchFromFixture.Root
$BranchFromPrivateBranch = Get-SyncCommitBranch -RepositoryPath $BranchFromFixture.Repo
$BranchFromCheckpoint = Get-SyncCommitRef -RepositoryPath $BranchFromFixture.Repo -Ref 'refs/devkit-sync/state'
Write-DevKitTextFile -Path $BranchFromFixture.ProductFile -Content ('product v2' + [Environment]::NewLine)
$null = Invoke-TestGit -RepositoryPath $BranchFromFixture.Root -Arguments @('add', 'product-file.txt')
$BranchFromV2Commit = Invoke-TestGit -RepositoryPath $BranchFromFixture.Root -Arguments @('commit', '-m', 'Product v2')
Write-Check -Condition ($BranchFromV2Commit.ExitCode -eq 0) -Message 'branch source fixture creates a newer product commit'
$BranchFromNewProduct = Get-SyncCommitHead -RepositoryPath $BranchFromFixture.Root
$BranchFromIndexBefore = Get-DevKitFileHash -Path (Join-Path $BranchFromFixture.Root '.git/index')
$BranchFromProductCreate = Invoke-DevKit -Arguments @('sync', '-Path', $BranchFromFixture.Root, '-SyncAction', 'branch', '-BranchAction', 'create', '-Name', 'from-old', '-Scope', 'product', '-From', $BranchFromOldProduct, '-Approve')
Write-Check -Condition ($BranchFromProductCreate.ExitCode -eq 0) -Message "branch create with -From succeeds: $($BranchFromProductCreate.Output)"
Write-Check -Condition ((Get-SyncBranchRef -RepositoryPath $BranchFromFixture.Root -Name 'from-old') -eq $BranchFromOldProduct -and (Get-SyncCommitBranch -RepositoryPath $BranchFromFixture.Root) -eq $BranchFromProductBranch -and (Get-SyncCommitHead -RepositoryPath $BranchFromFixture.Root) -eq $BranchFromNewProduct) -Message 'branch create with -From creates at the old commit without moving HEAD'
Write-Check -Condition ([string]::IsNullOrWhiteSpace((Get-SyncCommitStatus -RepositoryPath $BranchFromFixture.Root)) -and (Get-SyncBranchContent -Path $BranchFromFixture.ProductFile) -match 'product v2') -Message 'branch create with -From leaves the newer worktree content untouched'
Write-Check -Condition ((Get-DevKitFileHash -Path (Join-Path $BranchFromFixture.Root '.git/index')) -eq $BranchFromIndexBefore) -Message 'branch create with -From leaves the product index unchanged'
Write-Check -Condition ((Get-SyncCommitRef -RepositoryPath $BranchFromFixture.Repo -Ref 'refs/devkit-sync/state') -eq $BranchFromCheckpoint) -Message 'branch create with -From writes no metadata'

$BranchFromUpper = Invoke-DevKit -Arguments @('sync', '-Path', $BranchFromFixture.Root, '-SyncAction', 'branch', '-BranchAction', 'create', '-Name', 'from-upper', '-Scope', 'product', '-From', $BranchFromOldProduct.ToUpperInvariant(), '-Approve')
Write-Check -Condition ($BranchFromUpper.ExitCode -eq 0 -and (Get-SyncBranchRef -RepositoryPath $BranchFromFixture.Root -Name 'from-upper') -eq $BranchFromOldProduct) -Message "branch create accepts an uppercase full source commit: $($BranchFromUpper.Output)"
$BranchFromMissingCommit = Invoke-DevKit -Arguments @('sync', '-Path', $BranchFromFixture.Root, '-SyncAction', 'branch', '-BranchAction', 'create', '-Name', 'from-missing', '-Scope', 'product', '-From', '0123456789abcdef0123456789abcdef01234567', '-Approve')
Write-Check -Condition ($BranchFromMissingCommit.ExitCode -eq 4 -and $BranchFromMissingCommit.Output -match "not available locally in repository 'product'") -Message "branch create refuses an unavailable source commit: $($BranchFromMissingCommit.Output)"
Write-Check -Condition ((Get-SyncBranchRef -RepositoryPath $BranchFromFixture.Root -Name 'from-missing') -eq '') -Message 'unavailable source commit creates no branch'

$BranchFromTag = Invoke-TestGit -RepositoryPath $BranchFromFixture.Root -Arguments @('tag', '-a', 'source-tag', '-m', 'Source tag', $BranchFromOldProduct)
Write-Check -Condition ($BranchFromTag.ExitCode -eq 0) -Message 'branch source fixture creates an annotated tag'
$BranchFromTagObject = Get-SyncCommitRef -RepositoryPath $BranchFromFixture.Root -Ref 'refs/tags/source-tag'
$BranchFromTagCreate = Invoke-DevKit -Arguments @('sync', '-Path', $BranchFromFixture.Root, '-SyncAction', 'branch', '-BranchAction', 'create', '-Name', 'from-tag', '-Scope', 'product', '-From', $BranchFromTagObject, '-Approve')
Write-Check -Condition ($BranchFromTagCreate.ExitCode -eq 4 -and $BranchFromTagCreate.Output -match 'does not resolve to the requested commit') -Message "branch create refuses a tag object id as a commit source: $($BranchFromTagCreate.Output)"
Write-Check -Condition ((Get-SyncBranchRef -RepositoryPath $BranchFromFixture.Root -Name 'from-tag') -eq '') -Message 'tag object source refusal creates no branch'

$BranchFromOldPrivate = Get-SyncCommitHead -RepositoryPath $BranchFromFixture.Repo
[System.IO.File]::AppendAllText($BranchFromFixture.PrivateFile, ('private v2 marker' + [Environment]::NewLine))
$null = Invoke-TestGit -RepositoryPath $BranchFromFixture.Repo -Arguments @('add', 'profile/AGENTS.md')
$BranchFromV2Private = Invoke-TestGit -RepositoryPath $BranchFromFixture.Repo -Arguments @('commit', '-m', 'Private v2')
Write-Check -Condition ($BranchFromV2Private.ExitCode -eq 0) -Message 'branch source fixture creates a newer private commit'
$BranchFromNewPrivate = Get-SyncCommitHead -RepositoryPath $BranchFromFixture.Repo
$BranchFromPrivateCreate = Invoke-DevKit -Arguments @('sync', '-Path', $BranchFromFixture.Root, '-SyncAction', 'branch', '-BranchAction', 'create', '-Name', 'private-old', '-Scope', 'devkit', '-From', $BranchFromOldPrivate, '-Approve')
Write-Check -Condition ($BranchFromPrivateCreate.ExitCode -eq 0) -Message "devkit branch create with -From succeeds: $($BranchFromPrivateCreate.Output)"
Write-Check -Condition ((Get-SyncBranchRef -RepositoryPath $BranchFromFixture.Repo -Name 'private-old') -eq $BranchFromOldPrivate -and (Get-SyncCommitBranch -RepositoryPath $BranchFromFixture.Repo) -eq $BranchFromPrivateBranch -and (Get-SyncCommitHead -RepositoryPath $BranchFromFixture.Repo) -eq $BranchFromNewPrivate) -Message 'devkit branch create with -From creates at the old commit without moving HEAD'
Write-Check -Condition ((Get-SyncBranchContent -Path $BranchFromFixture.PrivateFile) -match 'private v2 marker') -Message 'devkit branch create with -From leaves the newer worktree content untouched'
Write-Check -Condition ((Get-SyncBranchRef -RepositoryPath $BranchFromFixture.Root -Name 'private-old') -eq '' -and (Get-SyncCommitHead -RepositoryPath $BranchFromFixture.Root) -eq $BranchFromNewProduct) -Message 'devkit branch create with -From leaves the product unchanged'
Write-Check -Condition ((Get-SyncCommitRef -RepositoryPath $BranchFromFixture.Repo -Ref 'refs/devkit-sync/state') -eq $BranchFromCheckpoint) -Message 'devkit branch create with -From writes no metadata'

Write-Host ''
Write-Host 'Test: branch switch for product scope' -ForegroundColor Cyan
$BranchSwitchProductFixture = New-SyncCommitFixture -Name 'sync-branch-switch-product'
$BranchSwitchProductOriginalBranch = Get-SyncCommitBranch -RepositoryPath $BranchSwitchProductFixture.Root
$BranchSwitchProductV1 = Get-SyncCommitHead -RepositoryPath $BranchSwitchProductFixture.Root
$BranchSwitchProductPrivateHead = Get-SyncCommitHead -RepositoryPath $BranchSwitchProductFixture.Repo
$BranchSwitchProductPrivateBranch = Get-SyncCommitBranch -RepositoryPath $BranchSwitchProductFixture.Repo
$BranchSwitchProductOldCheckpoint = Get-SyncCommitRef -RepositoryPath $BranchSwitchProductFixture.Repo -Ref 'refs/devkit-sync/state'
$BranchSwitchProductCreate = Invoke-DevKit -Arguments @('sync', '-Path', $BranchSwitchProductFixture.Root, '-SyncAction', 'branch', '-BranchAction', 'create', '-Name', 'switch-v1', '-Scope', 'product', '-Approve')
Write-Check -Condition ($BranchSwitchProductCreate.ExitCode -eq 0 -and (Get-SyncBranchRef -RepositoryPath $BranchSwitchProductFixture.Root -Name 'switch-v1') -eq $BranchSwitchProductV1) -Message 'product switch fixture creates its target branch'
Write-DevKitTextFile -Path $BranchSwitchProductFixture.ProductFile -Content ('product v2' + [Environment]::NewLine)
$null = Invoke-TestGit -RepositoryPath $BranchSwitchProductFixture.Root -Arguments @('add', 'product-file.txt')
$BranchSwitchProductV2Commit = Invoke-TestGit -RepositoryPath $BranchSwitchProductFixture.Root -Arguments @('commit', '-m', 'Product v2 before switch')
Write-Check -Condition ($BranchSwitchProductV2Commit.ExitCode -eq 0) -Message 'product switch fixture creates a newer product commit'
$BranchSwitchProductV2 = Get-SyncCommitHead -RepositoryPath $BranchSwitchProductFixture.Root
$BranchSwitchProductRefsBefore = Get-SyncBranchRefs -RepositoryPath $BranchSwitchProductFixture.Root
$BranchSwitchProductPrivateIndex = Get-DevKitFileHash -Path (Join-Path $BranchSwitchProductFixture.Repo '.git/index')
$BranchSwitchProduct = Invoke-DevKit -Arguments @('sync', '-Path', $BranchSwitchProductFixture.Root, '-SyncAction', 'branch', '-BranchAction', 'switch', '-Name', 'switch-v1', '-Scope', 'product', '-Approve')
Write-Check -Condition ($BranchSwitchProduct.ExitCode -eq 0) -Message "product branch switch succeeds: $($BranchSwitchProduct.Output)"
Write-Check -Condition ($BranchSwitchProduct.Output -match 'Branch switch completed\.' -and $BranchSwitchProduct.Output -match ('(?m)^  product  ' + [regex]::Escape($BranchSwitchProductOriginalBranch) + ' -> switch-v1  ' + [regex]::Escape($BranchSwitchProductV2) + ' -> ' + [regex]::Escape($BranchSwitchProductV1) + '\r?$')) -Message 'product branch switch prints the branch and head transition'
Write-Check -Condition ((Get-SyncCommitBranch -RepositoryPath $BranchSwitchProductFixture.Root) -eq 'switch-v1' -and (Get-SyncCommitHead -RepositoryPath $BranchSwitchProductFixture.Root) -eq $BranchSwitchProductV1) -Message 'product branch switch moves HEAD to the target branch commit'
Write-Check -Condition ((Get-SyncBranchContent -Path $BranchSwitchProductFixture.ProductFile) -match 'product v1' -and (Get-SyncBranchContent -Path $BranchSwitchProductFixture.ProductFile) -notmatch 'product v2') -Message 'product branch switch updates the worktree to the target tree'
Write-Check -Condition ([string]::IsNullOrWhiteSpace((Get-SyncCommitStatus -RepositoryPath $BranchSwitchProductFixture.Root))) -Message 'product branch switch leaves the product worktree clean'
Write-Check -Condition ((@(Get-SyncBranchRefs -RepositoryPath $BranchSwitchProductFixture.Root) -join ',') -eq ($BranchSwitchProductRefsBefore -join ',')) -Message 'product branch switch deletes no branch'
Write-Check -Condition ((Get-SyncCommitBranch -RepositoryPath $BranchSwitchProductFixture.Repo) -eq $BranchSwitchProductPrivateBranch -and (Get-SyncCommitHead -RepositoryPath $BranchSwitchProductFixture.Repo) -eq $BranchSwitchProductPrivateHead) -Message 'product branch switch leaves the private repository unchanged'
Write-Check -Condition ((Get-DevKitFileHash -Path (Join-Path $BranchSwitchProductFixture.Repo '.git/index')) -eq $BranchSwitchProductPrivateIndex -and [string]::IsNullOrWhiteSpace((Get-SyncCommitStatus -RepositoryPath $BranchSwitchProductFixture.Repo))) -Message 'product branch switch leaves the private index and worktree unchanged'
$BranchSwitchProductNewCheckpoint = Get-SyncCommitRef -RepositoryPath $BranchSwitchProductFixture.Repo -Ref 'refs/devkit-sync/state'
$BranchSwitchProductMetadata = Get-SyncCommitCheckpoint -RepositoryPath $BranchSwitchProductFixture.Repo
Write-Check -Condition ($BranchSwitchProductNewCheckpoint -ne $BranchSwitchProductOldCheckpoint) -Message 'product branch switch appends a metadata checkpoint'
Write-Check -Condition ($BranchSwitchProduct.Output -match ('Metadata: ' + [regex]::Escape($BranchSwitchProductNewCheckpoint)) -and $BranchSwitchProduct.Output -match 'State: paired') -Message 'product branch switch prints the metadata checkpoint and resulting state'
Write-Check -Condition ($BranchSwitchProductMetadata.schema -eq 1 -and $BranchSwitchProductMetadata.operation -eq 'branch' -and [string]$BranchSwitchProductMetadata.scope -eq 'product' -and [string]$BranchSwitchProductMetadata.target -eq 'switch-v1') -Message 'branch switch metadata records operation, scope and target'
Write-Check -Condition ($null -eq $BranchSwitchProductMetadata.PSObject.Properties['commits']) -Message 'branch switch metadata has no commits array'
Write-Check -Condition ([string]$BranchSwitchProductMetadata.parent -eq $BranchSwitchProductOldCheckpoint -and (Get-SyncCommitRef -RepositoryPath $BranchSwitchProductFixture.Repo -Ref 'refs/devkit-sync/state^') -eq $BranchSwitchProductOldCheckpoint) -Message 'branch switch metadata appends to the previous checkpoint'
Write-Check -Condition ([string]$BranchSwitchProductMetadata.product.branch -eq 'switch-v1' -and [string]$BranchSwitchProductMetadata.product.head -eq $BranchSwitchProductV1) -Message 'branch switch metadata records the switched product branch and head'
Write-Check -Condition ([string]$BranchSwitchProductMetadata.devkit.branch -eq $BranchSwitchProductPrivateBranch -and [string]$BranchSwitchProductMetadata.devkit.head -eq $BranchSwitchProductPrivateHead) -Message 'product branch switch metadata records the unchanged private branch and head'
$BranchSwitchProductStatus = Invoke-DevKit -Arguments @('sync', '-Path', $BranchSwitchProductFixture.Root, '-SyncAction', 'status')
Write-Check -Condition ($BranchSwitchProductStatus.ExitCode -eq 0 -and $BranchSwitchProductStatus.Output -match 'State: paired') -Message 'product branch switch produces paired status'
Write-Check -Condition (@(Get-SyncBranchRemoteRefs -RepositoryPath $BranchSwitchProductFixture.Root).Count -eq 0 -and @(Get-SyncBranchRemoteRefs -RepositoryPath $BranchSwitchProductFixture.Repo).Count -eq 0) -Message 'product branch switch creates no remote-tracking branch'
Write-Check -Condition (@(Get-SyncBranchLockFiles -Fixture $BranchSwitchProductFixture).Count -eq 0) -Message 'product branch switch removes the operation lock and transient metadata'

Write-Host ''
Write-Host 'Test: branch switch for devkit scope' -ForegroundColor Cyan
$BranchSwitchDevKitFixture = New-SyncCommitFixture -Name 'sync-branch-switch-devkit'
$BranchSwitchDevKitV1 = Get-SyncCommitHead -RepositoryPath $BranchSwitchDevKitFixture.Repo
$BranchSwitchDevKitOriginalBranch = Get-SyncCommitBranch -RepositoryPath $BranchSwitchDevKitFixture.Repo
$BranchSwitchDevKitProductHead = Get-SyncCommitHead -RepositoryPath $BranchSwitchDevKitFixture.Root
$BranchSwitchDevKitProductBranch = Get-SyncCommitBranch -RepositoryPath $BranchSwitchDevKitFixture.Root
$BranchSwitchDevKitOldCheckpoint = Get-SyncCommitRef -RepositoryPath $BranchSwitchDevKitFixture.Repo -Ref 'refs/devkit-sync/state'
$BranchSwitchDevKitCreate = Invoke-DevKit -Arguments @('sync', '-Path', $BranchSwitchDevKitFixture.Root, '-SyncAction', 'branch', '-BranchAction', 'create', '-Name', 'private-v1', '-Scope', 'devkit', '-Approve')
Write-Check -Condition ($BranchSwitchDevKitCreate.ExitCode -eq 0 -and (Get-SyncBranchRef -RepositoryPath $BranchSwitchDevKitFixture.Repo -Name 'private-v1') -eq $BranchSwitchDevKitV1) -Message 'devkit switch fixture creates its target branch'
[System.IO.File]::AppendAllText($BranchSwitchDevKitFixture.PrivateFile, ('private v2 marker' + [Environment]::NewLine))
$null = Invoke-TestGit -RepositoryPath $BranchSwitchDevKitFixture.Repo -Arguments @('add', 'profile/AGENTS.md')
$BranchSwitchDevKitV2Commit = Invoke-TestGit -RepositoryPath $BranchSwitchDevKitFixture.Repo -Arguments @('commit', '-m', 'Private v2 before switch')
Write-Check -Condition ($BranchSwitchDevKitV2Commit.ExitCode -eq 0) -Message 'devkit switch fixture creates a newer private commit'
$BranchSwitchDevKitV2 = Get-SyncCommitHead -RepositoryPath $BranchSwitchDevKitFixture.Repo
$BranchSwitchDevKitRefsBefore = Get-SyncBranchRefs -RepositoryPath $BranchSwitchDevKitFixture.Repo
$BranchSwitchDevKit = Invoke-DevKit -Arguments @('sync', '-Path', $BranchSwitchDevKitFixture.Root, '-SyncAction', 'branch', '-BranchAction', 'switch', '-Name', 'private-v1', '-Scope', 'devkit', '-Approve')
Write-Check -Condition ($BranchSwitchDevKit.ExitCode -eq 0) -Message "devkit branch switch succeeds: $($BranchSwitchDevKit.Output)"
Write-Check -Condition ($BranchSwitchDevKit.Output -match 'Branch switch completed\.' -and $BranchSwitchDevKit.Output -match ('(?m)^  devkit  ' + [regex]::Escape($BranchSwitchDevKitOriginalBranch) + ' -> private-v1  ' + [regex]::Escape($BranchSwitchDevKitV2) + ' -> ' + [regex]::Escape($BranchSwitchDevKitV1) + '\r?$')) -Message 'devkit branch switch prints the branch and head transition'
Write-Check -Condition ((Get-SyncCommitBranch -RepositoryPath $BranchSwitchDevKitFixture.Repo) -eq 'private-v1' -and (Get-SyncCommitHead -RepositoryPath $BranchSwitchDevKitFixture.Repo) -eq $BranchSwitchDevKitV1) -Message 'devkit branch switch moves HEAD to the target branch commit'
Write-Check -Condition ((Get-SyncBranchContent -Path $BranchSwitchDevKitFixture.PrivateFile) -notmatch 'private v2 marker' -and [string]::IsNullOrWhiteSpace((Get-SyncCommitStatus -RepositoryPath $BranchSwitchDevKitFixture.Repo))) -Message 'devkit branch switch updates the private worktree to the target tree'
Write-Check -Condition ((@(Get-SyncBranchRefs -RepositoryPath $BranchSwitchDevKitFixture.Repo) -join ',') -eq ($BranchSwitchDevKitRefsBefore -join ',')) -Message 'devkit branch switch deletes no branch'
Write-Check -Condition ((Get-SyncCommitBranch -RepositoryPath $BranchSwitchDevKitFixture.Root) -eq $BranchSwitchDevKitProductBranch -and (Get-SyncCommitHead -RepositoryPath $BranchSwitchDevKitFixture.Root) -eq $BranchSwitchDevKitProductHead -and [string]::IsNullOrWhiteSpace((Get-SyncCommitStatus -RepositoryPath $BranchSwitchDevKitFixture.Root))) -Message 'devkit branch switch leaves the product repository unchanged'
$BranchSwitchDevKitNewCheckpoint = Get-SyncCommitRef -RepositoryPath $BranchSwitchDevKitFixture.Repo -Ref 'refs/devkit-sync/state'
$BranchSwitchDevKitMetadata = Get-SyncCommitCheckpoint -RepositoryPath $BranchSwitchDevKitFixture.Repo
Write-Check -Condition ($BranchSwitchDevKitNewCheckpoint -ne $BranchSwitchDevKitOldCheckpoint -and $BranchSwitchDevKit.Output -match 'State: paired') -Message 'devkit branch switch appends metadata and reports paired state'
Write-Check -Condition ($BranchSwitchDevKitMetadata.schema -eq 1 -and $BranchSwitchDevKitMetadata.operation -eq 'branch' -and [string]$BranchSwitchDevKitMetadata.scope -eq 'devkit' -and [string]$BranchSwitchDevKitMetadata.target -eq 'private-v1') -Message 'devkit branch switch metadata records operation, scope and target'
Write-Check -Condition ($null -eq $BranchSwitchDevKitMetadata.PSObject.Properties['commits'] -and [string]$BranchSwitchDevKitMetadata.parent -eq $BranchSwitchDevKitOldCheckpoint) -Message 'devkit branch switch metadata has no commits array and appends to the previous checkpoint'
Write-Check -Condition ([string]$BranchSwitchDevKitMetadata.devkit.branch -eq 'private-v1' -and [string]$BranchSwitchDevKitMetadata.devkit.head -eq $BranchSwitchDevKitV1) -Message 'devkit branch switch metadata records the switched private branch and head'
Write-Check -Condition ([string]$BranchSwitchDevKitMetadata.product.branch -eq $BranchSwitchDevKitProductBranch -and [string]$BranchSwitchDevKitMetadata.product.head -eq $BranchSwitchDevKitProductHead) -Message 'devkit branch switch metadata records the unchanged product branch and head'
$BranchSwitchDevKitValidate = Invoke-DevKit -Arguments @('validate', '-Path', $BranchSwitchDevKitFixture.Root)
Write-Check -Condition ($BranchSwitchDevKitValidate.ExitCode -eq 0) -Message 'devkit branch switch leaves a valid workspace'
Write-Check -Condition (@(Get-SyncBranchLockFiles -Fixture $BranchSwitchDevKitFixture).Count -eq 0) -Message 'devkit branch switch removes the operation lock and transient metadata'

Write-Host ''
Write-Host 'Test: branch switch for workspace scope' -ForegroundColor Cyan
$BranchSwitchWorkspaceFixture = New-SyncCommitSubmoduleFixture -Name 'sync-branch-switch-workspace'
$BranchSwitchWorkspaceChildHead = Get-SyncCommitHead -RepositoryPath $BranchSwitchWorkspaceFixture.Child
$BranchSwitchWorkspaceProductHead = Get-SyncCommitHead -RepositoryPath $BranchSwitchWorkspaceFixture.Root
$BranchSwitchWorkspacePrivateHead = Get-SyncCommitHead -RepositoryPath $BranchSwitchWorkspaceFixture.Repo
$BranchSwitchWorkspaceChildBranch = Get-SyncCommitBranch -RepositoryPath $BranchSwitchWorkspaceFixture.Child
$BranchSwitchWorkspaceProductBranch = Get-SyncCommitBranch -RepositoryPath $BranchSwitchWorkspaceFixture.Root
$BranchSwitchWorkspacePrivateBranch = Get-SyncCommitBranch -RepositoryPath $BranchSwitchWorkspaceFixture.Repo
$BranchSwitchWorkspaceOldCheckpoint = Get-SyncCommitRef -RepositoryPath $BranchSwitchWorkspaceFixture.Repo -Ref 'refs/devkit-sync/state'
$BranchSwitchWorkspaceCreate = Invoke-DevKit -Arguments @('sync', '-Path', $BranchSwitchWorkspaceFixture.Root, '-SyncAction', 'branch', '-BranchAction', 'create', '-Name', 'workspace-feature', '-Scope', 'workspace', '-Approve')
Write-Check -Condition ($BranchSwitchWorkspaceCreate.ExitCode -eq 0) -Message 'workspace switch fixture creates its target branch everywhere'
$BranchSwitchWorkspaceRemoteRefsBefore = @{
    child   = @(Get-SyncBranchRemoteRefs -RepositoryPath $BranchSwitchWorkspaceFixture.Child)
    product = @(Get-SyncBranchRemoteRefs -RepositoryPath $BranchSwitchWorkspaceFixture.Root)
    devkit  = @(Get-SyncBranchRemoteRefs -RepositoryPath $BranchSwitchWorkspaceFixture.Repo)
}
$BranchSwitchWorkspace = Invoke-DevKit -Arguments @('sync', '-Path', $BranchSwitchWorkspaceFixture.Root, '-SyncAction', 'branch', '-BranchAction', 'switch', '-Name', 'workspace-feature', '-Scope', 'workspace', '-Approve')
Write-Check -Condition ($BranchSwitchWorkspace.ExitCode -eq 0) -Message "workspace branch switch succeeds: $($BranchSwitchWorkspace.Output)"
$BranchSwitchWsChildLine = [regex]::Match([string]$BranchSwitchWorkspace.Output, ('  child  ' + [regex]::Escape($BranchSwitchWorkspaceChildBranch) + ' -> workspace-feature'))
$BranchSwitchWsProductLine = [regex]::Match([string]$BranchSwitchWorkspace.Output, ('  product  ' + [regex]::Escape($BranchSwitchWorkspaceProductBranch) + ' -> workspace-feature'))
$BranchSwitchWsDevKitLine = [regex]::Match([string]$BranchSwitchWorkspace.Output, ('  devkit  ' + [regex]::Escape($BranchSwitchWorkspacePrivateBranch) + ' -> workspace-feature'))
Write-Check -Condition ($BranchSwitchWsChildLine.Success -and $BranchSwitchWsProductLine.Success -and $BranchSwitchWsDevKitLine.Success -and $BranchSwitchWsChildLine.Index -lt $BranchSwitchWsProductLine.Index -and $BranchSwitchWsProductLine.Index -lt $BranchSwitchWsDevKitLine.Index) -Message 'workspace branch switch reports child, product and devkit in order'
Write-Check -Condition ((Get-SyncCommitBranch -RepositoryPath $BranchSwitchWorkspaceFixture.Child) -eq 'workspace-feature' -and (Get-SyncCommitBranch -RepositoryPath $BranchSwitchWorkspaceFixture.Root) -eq 'workspace-feature' -and (Get-SyncCommitBranch -RepositoryPath $BranchSwitchWorkspaceFixture.Repo) -eq 'workspace-feature') -Message 'workspace branch switch moves every branch to the target'
Write-Check -Condition ((Get-SyncCommitHead -RepositoryPath $BranchSwitchWorkspaceFixture.Child) -eq $BranchSwitchWorkspaceChildHead -and (Get-SyncCommitHead -RepositoryPath $BranchSwitchWorkspaceFixture.Root) -eq $BranchSwitchWorkspaceProductHead -and (Get-SyncCommitHead -RepositoryPath $BranchSwitchWorkspaceFixture.Repo) -eq $BranchSwitchWorkspacePrivateHead) -Message 'workspace branch switch preserves every target head'
Write-Check -Condition ([string]::IsNullOrWhiteSpace((Get-SyncCommitStatus -RepositoryPath $BranchSwitchWorkspaceFixture.Child)) -and [string]::IsNullOrWhiteSpace((Get-SyncCommitStatus -RepositoryPath $BranchSwitchWorkspaceFixture.Root)) -and [string]::IsNullOrWhiteSpace((Get-SyncCommitStatus -RepositoryPath $BranchSwitchWorkspaceFixture.Repo))) -Message 'workspace branch switch leaves every worktree clean'
$BranchSwitchWorkspacePin = ([string](Invoke-TestGit -RepositoryPath $BranchSwitchWorkspaceFixture.Root -Arguments @('ls-tree', 'HEAD', '--', 'child')).Output | Select-Object -Last 1).Trim()
Write-Check -Condition ($BranchSwitchWorkspacePin -match ('^160000\s+commit\s+' + [regex]::Escape($BranchSwitchWorkspaceChildHead) + '\t') -and (Get-SyncCommitHead -RepositoryPath $BranchSwitchWorkspaceFixture.Child) -eq $BranchSwitchWorkspaceChildHead) -Message 'workspace branch switch does not move the submodule pin'
$BranchSwitchWorkspaceNewCheckpoint = Get-SyncCommitRef -RepositoryPath $BranchSwitchWorkspaceFixture.Repo -Ref 'refs/devkit-sync/state'
$BranchSwitchWorkspaceMetadata = Get-SyncCommitCheckpoint -RepositoryPath $BranchSwitchWorkspaceFixture.Repo
Write-Check -Condition ($BranchSwitchWorkspaceNewCheckpoint -ne $BranchSwitchWorkspaceOldCheckpoint -and $BranchSwitchWorkspace.Output -match 'State: paired') -Message 'workspace branch switch appends metadata and reports paired state'
Write-Check -Condition ($BranchSwitchWorkspaceMetadata.schema -eq 1 -and $BranchSwitchWorkspaceMetadata.operation -eq 'branch' -and [string]$BranchSwitchWorkspaceMetadata.scope -eq 'workspace' -and [string]$BranchSwitchWorkspaceMetadata.target -eq 'workspace-feature') -Message 'workspace branch switch metadata records operation, scope and target'
Write-Check -Condition ($null -eq $BranchSwitchWorkspaceMetadata.PSObject.Properties['commits'] -and [string]$BranchSwitchWorkspaceMetadata.parent -eq $BranchSwitchWorkspaceOldCheckpoint) -Message 'workspace branch switch metadata has no commits array and appends to the previous checkpoint'
Write-Check -Condition ([string]$BranchSwitchWorkspaceMetadata.product.branch -eq 'workspace-feature' -and [string]$BranchSwitchWorkspaceMetadata.product.head -eq $BranchSwitchWorkspaceProductHead -and [string]$BranchSwitchWorkspaceMetadata.devkit.branch -eq 'workspace-feature' -and [string]$BranchSwitchWorkspaceMetadata.devkit.head -eq $BranchSwitchWorkspacePrivateHead) -Message 'workspace branch switch metadata records product and private branches'
$BranchSwitchWorkspaceChildMetadata = @($BranchSwitchWorkspaceMetadata.repositories)[0]
Write-Check -Condition (@($BranchSwitchWorkspaceMetadata.repositories).Count -eq 1 -and [string]$BranchSwitchWorkspaceChildMetadata.id -eq 'child' -and [string]$BranchSwitchWorkspaceChildMetadata.branch -eq 'workspace-feature' -and [string]$BranchSwitchWorkspaceChildMetadata.head -eq $BranchSwitchWorkspaceChildHead -and [string]$BranchSwitchWorkspaceChildMetadata.pin -eq $BranchSwitchWorkspaceChildHead) -Message 'workspace branch switch metadata records the child branch, head and pin'
Write-Check -Condition ((@(Get-SyncBranchRemoteRefs -RepositoryPath $BranchSwitchWorkspaceFixture.Child) -join ',') -eq ($BranchSwitchWorkspaceRemoteRefsBefore.child -join ',') -and (@(Get-SyncBranchRemoteRefs -RepositoryPath $BranchSwitchWorkspaceFixture.Root) -join ',') -eq ($BranchSwitchWorkspaceRemoteRefsBefore.product -join ',') -and (@(Get-SyncBranchRemoteRefs -RepositoryPath $BranchSwitchWorkspaceFixture.Repo) -join ',') -eq ($BranchSwitchWorkspaceRemoteRefsBefore.devkit -join ',')) -Message 'workspace branch switch creates no remote-tracking branch'
Write-Check -Condition (@(Get-SyncBranchLockFiles -Fixture $BranchSwitchWorkspaceFixture).Count -eq 0) -Message 'workspace branch switch removes the operation lock and transient metadata'

$BranchSwitchWorkspaceProductOnly = Invoke-DevKit -Arguments @('sync', '-Path', $BranchSwitchWorkspaceFixture.Root, '-SyncAction', 'branch', '-BranchAction', 'switch', '-Name', $BranchSwitchWorkspaceProductBranch, '-Scope', 'product', '-Approve')
Write-Check -Condition ($BranchSwitchWorkspaceProductOnly.ExitCode -eq 0) -Message "product scope switch inside a workspace succeeds: $($BranchSwitchWorkspaceProductOnly.Output)"
Write-Check -Condition ((Get-SyncCommitBranch -RepositoryPath $BranchSwitchWorkspaceFixture.Root) -eq $BranchSwitchWorkspaceProductBranch -and (Get-SyncCommitHead -RepositoryPath $BranchSwitchWorkspaceFixture.Root) -eq $BranchSwitchWorkspaceProductHead) -Message 'product scope switch changes only the product branch'
Write-Check -Condition ((Get-SyncCommitBranch -RepositoryPath $BranchSwitchWorkspaceFixture.Child) -eq 'workspace-feature' -and (Get-SyncCommitBranch -RepositoryPath $BranchSwitchWorkspaceFixture.Repo) -eq 'workspace-feature') -Message 'product scope switch leaves child and devkit branches unchanged'
$BranchSwitchWorkspaceProductMetadata = Get-SyncCommitCheckpoint -RepositoryPath $BranchSwitchWorkspaceFixture.Repo
Write-Check -Condition ($BranchSwitchWorkspaceProductMetadata.operation -eq 'branch' -and [string]$BranchSwitchWorkspaceProductMetadata.scope -eq 'product' -and [string]$BranchSwitchWorkspaceProductMetadata.target -eq $BranchSwitchWorkspaceProductBranch -and [string]$BranchSwitchWorkspaceProductMetadata.parent -eq $BranchSwitchWorkspaceNewCheckpoint) -Message 'product scope switch metadata records only the product target'

Write-Host ''
Write-Host 'Test: branch preflight refusals' -ForegroundColor Cyan
$BranchDirtyFixture = New-SyncCommitFixture -Name 'sync-branch-dirty'
$null = Invoke-TestGit -RepositoryPath $BranchDirtyFixture.Root -Arguments @('branch', 'dirty-target')
$BranchDirtyHead = Get-SyncCommitHead -RepositoryPath $BranchDirtyFixture.Root
$BranchDirtyBranch = Get-SyncCommitBranch -RepositoryPath $BranchDirtyFixture.Root
$BranchDirtyCheckpoint = Get-SyncCommitRef -RepositoryPath $BranchDirtyFixture.Repo -Ref 'refs/devkit-sync/state'
Write-DevKitTextFile -Path $BranchDirtyFixture.ProductFile -Content ('dirty tracked change' + [Environment]::NewLine)
$BranchDirtyCreate = Invoke-DevKit -Arguments @('sync', '-Path', $BranchDirtyFixture.Root, '-SyncAction', 'branch', '-BranchAction', 'create', '-Name', 'dirty-new', '-Scope', 'product', '-Approve')
Write-Check -Condition ($BranchDirtyCreate.ExitCode -eq 4 -and $BranchDirtyCreate.Output -match 'clean tracked worktrees') -Message "branch create refuses a dirty worktree: $($BranchDirtyCreate.Output)"
$BranchDirtySwitch = Invoke-DevKit -Arguments @('sync', '-Path', $BranchDirtyFixture.Root, '-SyncAction', 'branch', '-BranchAction', 'switch', '-Name', 'dirty-target', '-Scope', 'product', '-Approve')
Write-Check -Condition ($BranchDirtySwitch.ExitCode -eq 4 -and $BranchDirtySwitch.Output -match 'clean tracked worktrees') -Message "branch switch refuses a dirty worktree: $($BranchDirtySwitch.Output)"
Write-Check -Condition ((Get-SyncBranchRef -RepositoryPath $BranchDirtyFixture.Root -Name 'dirty-new') -eq '' -and (Get-SyncCommitBranch -RepositoryPath $BranchDirtyFixture.Root) -eq $BranchDirtyBranch -and (Get-SyncCommitHead -RepositoryPath $BranchDirtyFixture.Root) -eq $BranchDirtyHead -and (Get-SyncCommitRef -RepositoryPath $BranchDirtyFixture.Repo -Ref 'refs/devkit-sync/state') -eq $BranchDirtyCheckpoint) -Message 'dirty worktree refusal leaves branches, head and metadata unchanged'
$null = Invoke-TestGit -RepositoryPath $BranchDirtyFixture.Root -Arguments @('checkout', '--', 'product-file.txt')
[System.IO.File]::AppendAllText($BranchDirtyFixture.PrivateFile, ('dirty private tracked change' + [Environment]::NewLine))
$BranchDirtyOther = Invoke-DevKit -Arguments @('sync', '-Path', $BranchDirtyFixture.Root, '-SyncAction', 'branch', '-BranchAction', 'create', '-Name', 'dirty-other', '-Scope', 'product', '-Approve')
Write-Check -Condition ($BranchDirtyOther.ExitCode -eq 4 -and $BranchDirtyOther.Output -match 'clean tracked worktrees') -Message "branch preflight refuses a dirty non-affected repository: $($BranchDirtyOther.Output)"
Write-Check -Condition ((Get-SyncBranchRef -RepositoryPath $BranchDirtyFixture.Root -Name 'dirty-other') -eq '' -and (Get-SyncCommitRef -RepositoryPath $BranchDirtyFixture.Repo -Ref 'refs/devkit-sync/state') -eq $BranchDirtyCheckpoint) -Message 'dirty non-affected refusal creates no branch or metadata'

$BranchDetachedFixture = New-SyncCommitFixture -Name 'sync-branch-detached'
$null = Invoke-TestGit -RepositoryPath $BranchDetachedFixture.Root -Arguments @('branch', 'detached-target')
$BranchDetachedHead = Get-SyncCommitHead -RepositoryPath $BranchDetachedFixture.Root
$BranchDetachedCheckpoint = Get-SyncCommitRef -RepositoryPath $BranchDetachedFixture.Repo -Ref 'refs/devkit-sync/state'
$BranchDetachedRefs = Get-SyncBranchRefs -RepositoryPath $BranchDetachedFixture.Root
$null = Invoke-TestGit -RepositoryPath $BranchDetachedFixture.Root -Arguments @('checkout', '--detach', 'HEAD')
$BranchDetachedCreate = Invoke-DevKit -Arguments @('sync', '-Path', $BranchDetachedFixture.Root, '-SyncAction', 'branch', '-BranchAction', 'create', '-Name', 'detached-new', '-Scope', 'product', '-Approve')
Write-Check -Condition ($BranchDetachedCreate.ExitCode -eq 4 -and $BranchDetachedCreate.Output -match 'attached Git branches and resolved HEADs') -Message "branch create refuses a detached HEAD: $($BranchDetachedCreate.Output)"
$BranchDetachedSwitch = Invoke-DevKit -Arguments @('sync', '-Path', $BranchDetachedFixture.Root, '-SyncAction', 'branch', '-BranchAction', 'switch', '-Name', 'detached-target', '-Scope', 'product', '-Approve')
Write-Check -Condition ($BranchDetachedSwitch.ExitCode -eq 4 -and $BranchDetachedSwitch.Output -match 'attached Git branches and resolved HEADs') -Message "branch switch refuses a detached HEAD: $($BranchDetachedSwitch.Output)"
$BranchDetachedSymbolic = Invoke-TestGit -RepositoryPath $BranchDetachedFixture.Root -Arguments @('symbolic-ref', '--quiet', '--short', 'HEAD')
Write-Check -Condition ($BranchDetachedSymbolic.ExitCode -ne 0 -and (Get-SyncCommitHead -RepositoryPath $BranchDetachedFixture.Root) -eq $BranchDetachedHead -and (@(Get-SyncBranchRefs -RepositoryPath $BranchDetachedFixture.Root) -join ',') -eq ($BranchDetachedRefs -join ',') -and (Get-SyncCommitRef -RepositoryPath $BranchDetachedFixture.Repo -Ref 'refs/devkit-sync/state') -eq $BranchDetachedCheckpoint) -Message 'detached HEAD refusal stays detached and changes no branch or metadata'

$BranchInProgressFixture = New-SyncCommitFixture -Name 'sync-branch-in-progress'
$null = Invoke-TestGit -RepositoryPath $BranchInProgressFixture.Root -Arguments @('branch', 'in-progress-target')
$BranchInProgressCheckpoint = Get-SyncCommitRef -RepositoryPath $BranchInProgressFixture.Repo -Ref 'refs/devkit-sync/state'
Write-DevKitTextFile -Path (Join-Path $BranchInProgressFixture.Root '.git/MERGE_HEAD') -Content ($BranchInProgressFixture.ProductHead + [Environment]::NewLine)
$BranchInProgressCreate = Invoke-DevKit -Arguments @('sync', '-Path', $BranchInProgressFixture.Root, '-SyncAction', 'branch', '-BranchAction', 'create', '-Name', 'in-progress-new', '-Scope', 'product', '-Approve')
Write-Check -Condition ($BranchInProgressCreate.ExitCode -eq 4 -and $BranchInProgressCreate.Output -match 'no merge, rebase, cherry-pick or revert in progress') -Message "branch create refuses an in-progress operation: $($BranchInProgressCreate.Output)"
$BranchInProgressSwitch = Invoke-DevKit -Arguments @('sync', '-Path', $BranchInProgressFixture.Root, '-SyncAction', 'branch', '-BranchAction', 'switch', '-Name', 'in-progress-target', '-Scope', 'product', '-Approve')
Write-Check -Condition ($BranchInProgressSwitch.ExitCode -eq 4 -and $BranchInProgressSwitch.Output -match 'no merge, rebase, cherry-pick or revert in progress') -Message "branch switch refuses an in-progress operation: $($BranchInProgressSwitch.Output)"
Write-Check -Condition ((Get-SyncBranchRef -RepositoryPath $BranchInProgressFixture.Root -Name 'in-progress-new') -eq '' -and (Get-SyncCommitBranch -RepositoryPath $BranchInProgressFixture.Root) -eq $BranchInProgressFixture.ProductBranch -and (Get-SyncCommitRef -RepositoryPath $BranchInProgressFixture.Repo -Ref 'refs/devkit-sync/state') -eq $BranchInProgressCheckpoint) -Message 'in-progress refusal leaves branches and metadata unchanged'

$BranchDuplicateFixture = New-SyncCommitFixture -Name 'sync-branch-duplicate'
$BranchDuplicateCheckpoint = Get-SyncCommitRef -RepositoryPath $BranchDuplicateFixture.Repo -Ref 'refs/devkit-sync/state'
Set-TestConfig -Path (Join-Path $BranchDuplicateFixture.Repo 'config.json') -Mutate {
    param($Config)
    $Config.repositories = @(
        [pscustomobject]@{ id = 'dup'; path = '.devkit/profile'; kind = 'directory'; required = $true },
        [pscustomobject]@{ id = 'dup'; path = '.devkit/profile'; kind = 'directory'; required = $true }
    )
}
$BranchDuplicateCreate = Invoke-DevKit -Arguments @('sync', '-Path', $BranchDuplicateFixture.Root, '-SyncAction', 'branch', '-BranchAction', 'create', '-Name', 'dup-branch', '-Scope', 'product', '-Approve')
Write-Check -Condition ($BranchDuplicateCreate.ExitCode -eq 4 -and $BranchDuplicateCreate.Output -match "duplicate repository id 'dup'" -and $BranchDuplicateCreate.Output -match 'Branch preflight refused the workspace mapping') -Message "branch create refuses duplicate repository identities: $($BranchDuplicateCreate.Output)"
Write-Check -Condition ((Get-SyncBranchRef -RepositoryPath $BranchDuplicateFixture.Root -Name 'dup-branch') -eq '' -and (Get-SyncCommitRef -RepositoryPath $BranchDuplicateFixture.Repo -Ref 'refs/devkit-sync/state') -eq $BranchDuplicateCheckpoint) -Message 'duplicate identity refusal creates no branch or metadata'

$BranchPinFixture = New-SyncCommitSubmoduleFixture -Name 'sync-branch-pin-drift'
Write-DevKitTextFile -Path $BranchPinFixture.ChildFile -Content ('child drift' + [Environment]::NewLine)
$null = Invoke-TestGit -RepositoryPath $BranchPinFixture.Child -Arguments @('add', 'child.txt')
$BranchPinCommit = Invoke-TestGit -RepositoryPath $BranchPinFixture.Child -Arguments @('commit', '-m', 'Child drift')
Write-Check -Condition ($BranchPinCommit.ExitCode -eq 0) -Message 'pin drift fixture creates a child commit ahead of the root pin'
$BranchPinCheckpoint = Get-SyncCommitRef -RepositoryPath $BranchPinFixture.Repo -Ref 'refs/devkit-sync/state'
$BranchPinChildHead = Get-SyncCommitHead -RepositoryPath $BranchPinFixture.Child
$BranchPinCreate = Invoke-DevKit -Arguments @('sync', '-Path', $BranchPinFixture.Root, '-SyncAction', 'branch', '-BranchAction', 'create', '-Name', 'drift-branch', '-Scope', 'workspace', '-Approve')
Write-Check -Condition ($BranchPinCreate.ExitCode -eq 4 -and $BranchPinCreate.Output -match 'existing submodule pin drift') -Message "branch create refuses existing pin drift: $($BranchPinCreate.Output)"
Write-Check -Condition ((Get-SyncBranchRef -RepositoryPath $BranchPinFixture.Child -Name 'drift-branch') -eq '' -and (Get-SyncBranchRef -RepositoryPath $BranchPinFixture.Root -Name 'drift-branch') -eq '' -and (Get-SyncBranchRef -RepositoryPath $BranchPinFixture.Repo -Name 'drift-branch') -eq '' -and (Get-SyncCommitHead -RepositoryPath $BranchPinFixture.Child) -eq $BranchPinChildHead -and (Get-SyncCommitRef -RepositoryPath $BranchPinFixture.Repo -Ref 'refs/devkit-sync/state') -eq $BranchPinCheckpoint) -Message 'pin drift refusal creates no branch and moves no pin or metadata'

$BranchUnbornRoot = Join-Path $TestRoot (Get-SyncCommitPaddedName -Name 'sync-branch-unborn')
New-TestGitRepository -Path $BranchUnbornRoot
$BranchUnbornInit = Invoke-DevKit -Arguments @('init', '-Path', $BranchUnbornRoot, '-ProjectId', 'sync-branch-unborn')
$BranchUnbornSetup = Invoke-DevKit -Arguments @('setup', '-Path', $BranchUnbornRoot)
Write-Check -Condition ($BranchUnbornInit.ExitCode -eq 0 -and $BranchUnbornSetup.ExitCode -eq 0) -Message 'unborn branch fixture initializes and sets up'
$BranchUnborn = Invoke-DevKit -Arguments @('sync', '-Path', $BranchUnbornRoot, '-SyncAction', 'branch', '-BranchAction', 'create', '-Name', 'feature', '-Scope', 'product', '-Approve')
Write-Check -Condition ($BranchUnborn.ExitCode -eq 4 -and $BranchUnborn.Output -match 'Branch preflight refused the workspace mapping' -and $BranchUnborn.Output -match 'Could not resolve HEAD') -Message "branch create refuses an unresolved/unborn HEAD: $($BranchUnborn.Output)"

Write-Host ''
Write-Host 'Test: branch create and switch never execute hooks' -ForegroundColor Cyan
$BranchHookFixture = New-SyncCommitFixture -Name 'sync-branch-hooks'
$BranchHookV1 = Get-SyncCommitHead -RepositoryPath $BranchHookFixture.Root
$null = Invoke-TestGit -RepositoryPath $BranchHookFixture.Root -Arguments @('branch', 'hook-target')
Write-DevKitTextFile -Path $BranchHookFixture.ProductFile -Content ('product v2' + [Environment]::NewLine)
$null = Invoke-TestGit -RepositoryPath $BranchHookFixture.Root -Arguments @('add', 'product-file.txt')
$null = Invoke-TestGit -RepositoryPath $BranchHookFixture.Root -Arguments @('commit', '-m', 'Product v2 before hooks')
$BranchHookV2 = Get-SyncCommitHead -RepositoryPath $BranchHookFixture.Root
$BranchHookMarker = Join-Path $TestRoot 'sync-branch-hook-marker.txt'
$BranchHookScript = "#!/bin/sh`necho hook-ran > `"$($BranchHookMarker -replace '\\', '/')`"`nexit 1`n"
foreach ($BranchHookName in @('pre-commit', 'post-checkout', 'reference-transaction', 'post-rewrite', 'pre-auto-gc', 'post-merge')) {
    Write-DevKitTextFile -Path (Join-Path $BranchHookFixture.Root ('.git/hooks/' + $BranchHookName)) -Content $BranchHookScript
    Write-DevKitTextFile -Path (Join-Path $BranchHookFixture.Repo ('.git/hooks/' + $BranchHookName)) -Content $BranchHookScript
}
$null = Invoke-TestGit -RepositoryPath $BranchHookFixture.Root -Arguments @('config', 'core.hooksPath', '.git/hooks')
$null = Invoke-TestGit -RepositoryPath $BranchHookFixture.Repo -Arguments @('config', 'core.hooksPath', '.git/hooks')
$null = Invoke-TestGit -RepositoryPath $BranchHookFixture.Root -Arguments @('config', 'commit.gpgsign', 'true')
$null = Invoke-TestGit -RepositoryPath $BranchHookFixture.Repo -Arguments @('config', 'commit.gpgsign', 'true')
$BranchHookCreate = Invoke-DevKit -Arguments @('sync', '-Path', $BranchHookFixture.Root, '-SyncAction', 'branch', '-BranchAction', 'create', '-Name', 'hook-created', '-Scope', 'product', '-Approve')
Write-Check -Condition ($BranchHookCreate.ExitCode -eq 0 -and (Get-SyncBranchRef -RepositoryPath $BranchHookFixture.Root -Name 'hook-created') -eq $BranchHookV2) -Message "branch create succeeds with hooks configured: $($BranchHookCreate.Output)"
Write-Check -Condition (-not (Test-Path -LiteralPath $BranchHookMarker)) -Message 'branch create does not execute client-side hooks'
$BranchHookSwitch = Invoke-DevKit -Arguments @('sync', '-Path', $BranchHookFixture.Root, '-SyncAction', 'branch', '-BranchAction', 'switch', '-Name', 'hook-target', '-Scope', 'product', '-Approve')
Write-Check -Condition ($BranchHookSwitch.ExitCode -eq 0 -and (Get-SyncCommitBranch -RepositoryPath $BranchHookFixture.Root) -eq 'hook-target' -and (Get-SyncCommitHead -RepositoryPath $BranchHookFixture.Root) -eq $BranchHookV1) -Message "branch switch succeeds with hooks configured: $($BranchHookSwitch.Output)"
Write-Check -Condition (-not (Test-Path -LiteralPath $BranchHookMarker)) -Message 'branch switch does not execute client-side hooks or signing programs'
Write-Check -Condition ((Get-SyncBranchContent -Path $BranchHookFixture.ProductFile) -match 'product v1' -and [string]::IsNullOrWhiteSpace((Get-SyncCommitStatus -RepositoryPath $BranchHookFixture.Root))) -Message 'branch switch updates the tree cleanly with hooks configured'
Write-Check -Condition ((Get-SyncCommitRef -RepositoryPath $BranchHookFixture.Repo -Ref 'refs/devkit-sync/state') -ne $BranchHookFixture.Checkpoint -and @(Get-SyncBranchLockFiles -Fixture $BranchHookFixture).Count -eq 0) -Message 'branch switch writes metadata without hooks and removes transient state'

Write-Host ''
Write-Host 'Test: branch create failure rolls back created refs' -ForegroundColor Cyan
$BranchCreateRollbackFixture = New-SyncCommitFixture -Name 'sync-branch-create-rollback'
$BranchCreateRollbackProductHead = Get-SyncCommitHead -RepositoryPath $BranchCreateRollbackFixture.Root
$BranchCreateRollbackPrivateHead = Get-SyncCommitHead -RepositoryPath $BranchCreateRollbackFixture.Repo
$BranchCreateRollbackProductRefs = Get-SyncBranchRefs -RepositoryPath $BranchCreateRollbackFixture.Root
$BranchCreateRollbackPrivateRefs = Get-SyncBranchRefs -RepositoryPath $BranchCreateRollbackFixture.Repo
$BranchCreateRollbackCheckpoint = Get-SyncCommitRef -RepositoryPath $BranchCreateRollbackFixture.Repo -Ref 'refs/devkit-sync/state'
$BranchCreateRollbackLockDirectory = Join-Path $BranchCreateRollbackFixture.Repo '.git/refs/heads'
New-Item -ItemType Directory -Path $BranchCreateRollbackLockDirectory -Force | Out-Null
$BranchCreateRollbackLock = Join-Path $BranchCreateRollbackLockDirectory 'create-rollback.lock'
Write-DevKitTextFile -Path $BranchCreateRollbackLock -Content ''
$BranchCreateRollback = Invoke-DevKit -Arguments @('sync', '-Path', $BranchCreateRollbackFixture.Root, '-SyncAction', 'branch', '-BranchAction', 'create', '-Name', 'create-rollback', '-Scope', 'workspace', '-Approve')
Remove-Item -LiteralPath $BranchCreateRollbackLock -Force
Write-Check -Condition ($BranchCreateRollback.ExitCode -eq 4 -and $BranchCreateRollback.Output -match 'Branch create failed:') -Message "injected create failure exits 4 with the failing operation: $($BranchCreateRollback.Output)"
Write-Check -Condition ($BranchCreateRollback.Output -match 'Rollback completed\. Removed created branches in reverse order: product\.' -and $BranchCreateRollback.Output -match 'Metadata: unchanged') -Message 'create failure removes the already-created branch in reverse order'
Write-Check -Condition ((Get-SyncBranchRef -RepositoryPath $BranchCreateRollbackFixture.Root -Name 'create-rollback') -eq '' -and (Get-SyncBranchRef -RepositoryPath $BranchCreateRollbackFixture.Repo -Name 'create-rollback') -eq '') -Message 'create rollback removes the branch from every repository'
Write-Check -Condition ((@(Get-SyncBranchRefs -RepositoryPath $BranchCreateRollbackFixture.Root) -join ',') -eq ($BranchCreateRollbackProductRefs -join ',') -and (@(Get-SyncBranchRefs -RepositoryPath $BranchCreateRollbackFixture.Repo) -join ',') -eq ($BranchCreateRollbackPrivateRefs -join ',') -and (Get-SyncCommitHead -RepositoryPath $BranchCreateRollbackFixture.Root) -eq $BranchCreateRollbackProductHead -and (Get-SyncCommitHead -RepositoryPath $BranchCreateRollbackFixture.Repo) -eq $BranchCreateRollbackPrivateHead) -Message 'create rollback restores branch lists and heads'
Write-Check -Condition ((Get-SyncCommitRef -RepositoryPath $BranchCreateRollbackFixture.Repo -Ref 'refs/devkit-sync/state') -eq $BranchCreateRollbackCheckpoint -and @(Get-SyncBranchLockFiles -Fixture $BranchCreateRollbackFixture).Count -eq 0) -Message 'create rollback leaves metadata unchanged and removes the operation lock'

Write-Host ''
Write-Host 'Test: branch switch metadata failure rolls back in reverse order' -ForegroundColor Cyan
$BranchSwitchRollbackFixture = New-SyncCommitFixture -Name 'sync-branch-switch-rollback'
$BranchSwitchRollbackOriginalProductBranch = Get-SyncCommitBranch -RepositoryPath $BranchSwitchRollbackFixture.Root
$BranchSwitchRollbackOriginalPrivateBranch = Get-SyncCommitBranch -RepositoryPath $BranchSwitchRollbackFixture.Repo
$BranchSwitchRollbackCheckpoint = Get-SyncCommitRef -RepositoryPath $BranchSwitchRollbackFixture.Repo -Ref 'refs/devkit-sync/state'
$BranchSwitchRollbackCreate = Invoke-DevKit -Arguments @('sync', '-Path', $BranchSwitchRollbackFixture.Root, '-SyncAction', 'branch', '-BranchAction', 'create', '-Name', 'rb-target', '-Scope', 'workspace', '-Approve')
Write-Check -Condition ($BranchSwitchRollbackCreate.ExitCode -eq 0) -Message 'switch rollback fixture creates its target branch everywhere'
Write-DevKitTextFile -Path $BranchSwitchRollbackFixture.ProductFile -Content ('product rollback v2' + [Environment]::NewLine)
$null = Invoke-TestGit -RepositoryPath $BranchSwitchRollbackFixture.Root -Arguments @('add', 'product-file.txt')
$null = Invoke-TestGit -RepositoryPath $BranchSwitchRollbackFixture.Root -Arguments @('commit', '-m', 'Product rollback v2')
[System.IO.File]::AppendAllText($BranchSwitchRollbackFixture.PrivateFile, ('private rollback v2 marker' + [Environment]::NewLine))
$null = Invoke-TestGit -RepositoryPath $BranchSwitchRollbackFixture.Repo -Arguments @('add', 'profile/AGENTS.md')
$null = Invoke-TestGit -RepositoryPath $BranchSwitchRollbackFixture.Repo -Arguments @('commit', '-m', 'Private rollback v2')
$BranchSwitchRollbackProductV2 = Get-SyncCommitHead -RepositoryPath $BranchSwitchRollbackFixture.Root
$BranchSwitchRollbackPrivateV2 = Get-SyncCommitHead -RepositoryPath $BranchSwitchRollbackFixture.Repo
$BranchSwitchRollbackProductRefs = Get-SyncBranchRefs -RepositoryPath $BranchSwitchRollbackFixture.Root
$BranchSwitchRollbackPrivateRefs = Get-SyncBranchRefs -RepositoryPath $BranchSwitchRollbackFixture.Repo
$BranchSwitchRollbackRefDirectory = Join-Path $BranchSwitchRollbackFixture.Repo '.git/refs/devkit-sync'
New-Item -ItemType Directory -Path $BranchSwitchRollbackRefDirectory -Force | Out-Null
$BranchSwitchRollbackStateLock = Join-Path $BranchSwitchRollbackRefDirectory 'state.lock'
Write-DevKitTextFile -Path $BranchSwitchRollbackStateLock -Content ''
$BranchSwitchRollback = Invoke-DevKit -Arguments @('sync', '-Path', $BranchSwitchRollbackFixture.Root, '-SyncAction', 'branch', '-BranchAction', 'switch', '-Name', 'rb-target', '-Scope', 'workspace', '-Approve')
Remove-Item -LiteralPath $BranchSwitchRollbackStateLock -Force
Write-Check -Condition ($BranchSwitchRollback.ExitCode -eq 4 -and $BranchSwitchRollback.Output -match 'Branch switch failed:') -Message "injected metadata failure exits 4 with the failing operation: $($BranchSwitchRollback.Output)"
Write-Check -Condition ($BranchSwitchRollback.Output -match 'Rollback completed\. Restored repositories in reverse order: devkit, product\.' -and $BranchSwitchRollback.Output -match 'Metadata: unchanged') -Message 'metadata failure restores switched repositories in reverse order'
Write-Check -Condition ((Get-SyncCommitBranch -RepositoryPath $BranchSwitchRollbackFixture.Repo) -eq $BranchSwitchRollbackOriginalPrivateBranch -and (Get-SyncCommitHead -RepositoryPath $BranchSwitchRollbackFixture.Repo) -eq $BranchSwitchRollbackPrivateV2 -and (Get-SyncBranchContent -Path $BranchSwitchRollbackFixture.PrivateFile) -match 'private rollback v2 marker' -and [string]::IsNullOrWhiteSpace((Get-SyncCommitStatus -RepositoryPath $BranchSwitchRollbackFixture.Repo))) -Message 'metadata failure restores the private branch and tree'
Write-Check -Condition ((Get-SyncCommitBranch -RepositoryPath $BranchSwitchRollbackFixture.Root) -eq $BranchSwitchRollbackOriginalProductBranch -and (Get-SyncCommitHead -RepositoryPath $BranchSwitchRollbackFixture.Root) -eq $BranchSwitchRollbackProductV2 -and (Get-SyncBranchContent -Path $BranchSwitchRollbackFixture.ProductFile) -match 'product rollback v2' -and [string]::IsNullOrWhiteSpace((Get-SyncCommitStatus -RepositoryPath $BranchSwitchRollbackFixture.Root))) -Message 'metadata failure restores the product branch and tree'
Write-Check -Condition ((@(Get-SyncBranchRefs -RepositoryPath $BranchSwitchRollbackFixture.Root) -join ',') -eq ($BranchSwitchRollbackProductRefs -join ',') -and (@(Get-SyncBranchRefs -RepositoryPath $BranchSwitchRollbackFixture.Repo) -join ',') -eq ($BranchSwitchRollbackPrivateRefs -join ',') -and (Get-SyncCommitRef -RepositoryPath $BranchSwitchRollbackFixture.Repo -Ref 'refs/devkit-sync/state') -eq $BranchSwitchRollbackCheckpoint) -Message 'metadata failure rollback keeps the previous checkpoint and all branches'
$BranchSwitchRollbackStatus = Invoke-DevKit -Arguments @('sync', '-Path', $BranchSwitchRollbackFixture.Root, '-SyncAction', 'status')
Write-Check -Condition ($BranchSwitchRollbackStatus.ExitCode -eq 0 -and $BranchSwitchRollbackStatus.Output -match 'State: external-change') -Message 'metadata failure rollback restores the pre-existing external-change state'
Write-Check -Condition (@(Get-SyncBranchLockFiles -Fixture $BranchSwitchRollbackFixture).Count -eq 0) -Message 'metadata failure rollback removes the operation lock and transient metadata'

Write-Host ''
Write-Host 'Test: branch switch incomplete rollback reports exact partial state' -ForegroundColor Cyan
$BranchPartialFixture = New-SyncCommitFixture -Name 'sync-branch-partial'
$null = Invoke-TestGit -RepositoryPath $BranchPartialFixture.Root -Arguments @('branch', 'partial-target')
$BranchPartialOriginalBranch = Get-SyncCommitBranch -RepositoryPath $BranchPartialFixture.Root
$BranchPartialHead = Get-SyncCommitHead -RepositoryPath $BranchPartialFixture.Root
$BranchPartialRefs = Get-SyncBranchRefs -RepositoryPath $BranchPartialFixture.Root
$BranchPartialCheckpoint = Get-SyncCommitRef -RepositoryPath $BranchPartialFixture.Repo -Ref 'refs/devkit-sync/state'
$BranchPartialIndexLock = Join-Path $BranchPartialFixture.Root '.git/index.lock'
Write-DevKitTextFile -Path $BranchPartialIndexLock -Content ''
$BranchPartialSwitch = Invoke-DevKit -Arguments @('sync', '-Path', $BranchPartialFixture.Root, '-SyncAction', 'branch', '-BranchAction', 'switch', '-Name', 'partial-target', '-Scope', 'product', '-Approve')
Remove-Item -LiteralPath $BranchPartialIndexLock -Force
Write-Check -Condition ($BranchPartialSwitch.ExitCode -eq 4 -and $BranchPartialSwitch.Output -match 'Branch switch failed:') -Message "injected index failure exits 4 with the failing operation: $($BranchPartialSwitch.Output)"
Write-Check -Condition ($BranchPartialSwitch.Output -match 'Rollback incomplete\.' -and $BranchPartialSwitch.Output -match 'Affected repositories: product\.' -and $BranchPartialSwitch.Output -match 'product: touched=True branchRestored=True treeRestored=False' -and $BranchPartialSwitch.Output -match 'Metadata: unchanged') -Message 'incomplete switch rollback reports exact branch, tree and metadata state'
Write-Check -Condition ((Get-SyncCommitBranch -RepositoryPath $BranchPartialFixture.Root) -eq $BranchPartialOriginalBranch -and (Get-SyncCommitHead -RepositoryPath $BranchPartialFixture.Root) -eq $BranchPartialHead -and [string]::IsNullOrWhiteSpace((Get-SyncCommitStatus -RepositoryPath $BranchPartialFixture.Root))) -Message 'incomplete switch rollback still restores the previous symbolic ref and leaves the worktree clean'
Write-Check -Condition ((@(Get-SyncBranchRefs -RepositoryPath $BranchPartialFixture.Root) -join ',') -eq ($BranchPartialRefs -join ',') -and (Get-SyncCommitRef -RepositoryPath $BranchPartialFixture.Repo -Ref 'refs/devkit-sync/state') -eq $BranchPartialCheckpoint -and @(Get-SyncBranchLockFiles -Fixture $BranchPartialFixture).Count -eq 0) -Message 'incomplete switch rollback leaves metadata and branches unchanged and releases the lock'

Write-Host ''
Write-Host 'Test: branch operation lock revalidates the plan' -ForegroundColor Cyan
$BranchConcurrentFixture = New-SyncCommitFixture -Name 'sync-branch-concurrent'
$BranchConcurrentProductHead = Get-SyncCommitHead -RepositoryPath $BranchConcurrentFixture.Root
$BranchConcurrentCheckpoint = Get-SyncCommitRef -RepositoryPath $BranchConcurrentFixture.Repo -Ref 'refs/devkit-sync/state'
$BranchConcurrentPlan = Get-DevKitSyncBranchPlan -ProjectRoot $BranchConcurrentFixture.Root -BranchAction create -Name 'concurrent-new' -Scope product
$BranchConcurrentTree = ([string](Invoke-TestGit -RepositoryPath $BranchConcurrentFixture.Root -Arguments @('rev-parse', 'HEAD^{tree}')).Output | Select-Object -Last 1).Trim()
$BranchConcurrentCommitResult = Invoke-TestGit -RepositoryPath $BranchConcurrentFixture.Root -Arguments @('-c', 'user.name=DevKit Tests', '-c', 'user.email=devkit-tests@example.invalid', 'commit-tree', $BranchConcurrentTree, '-p', $BranchConcurrentProductHead, '-m', 'Concurrent direct commit')
$BranchConcurrentNewHead = ([string]$BranchConcurrentCommitResult.Output | Select-Object -Last 1).Trim()
$null = Invoke-TestGit -RepositoryPath $BranchConcurrentFixture.Root -Arguments @('update-ref', ('refs/heads/' + $BranchConcurrentFixture.ProductBranch), $BranchConcurrentNewHead, $BranchConcurrentProductHead)
$BranchConcurrentHeadError = $null
try {
    Invoke-DevKitSyncBranch -Plan $BranchConcurrentPlan | Out-Null
}
catch {
    $BranchConcurrentHeadError = $_
}
$BranchConcurrentHeadExit = if ($null -ne $BranchConcurrentHeadError) { Get-DevKitErrorExitCode -ErrorRecord $BranchConcurrentHeadError } else { 0 }
Write-Check -Condition ($BranchConcurrentHeadExit -eq 4 -and $null -ne $BranchConcurrentHeadError -and $BranchConcurrentHeadError.Exception.Message -match 'head changed') -Message "concurrent HEAD change exits 4 and reports the changed head: $(if ($null -ne $BranchConcurrentHeadError) { $BranchConcurrentHeadError.Exception.Message } else { 'no error' })"
Write-Check -Condition ($null -ne $BranchConcurrentHeadError -and $BranchConcurrentHeadError.Exception.Message -match 'No files were changed\.$') -Message 'concurrent HEAD refusal reports that no files were changed'
Write-Check -Condition ((Get-SyncBranchRef -RepositoryPath $BranchConcurrentFixture.Root -Name 'concurrent-new') -eq '' -and (Get-SyncCommitHead -RepositoryPath $BranchConcurrentFixture.Root) -eq $BranchConcurrentNewHead -and (Get-SyncCommitRef -RepositoryPath $BranchConcurrentFixture.Repo -Ref 'refs/devkit-sync/state') -eq $BranchConcurrentCheckpoint -and @(Get-SyncBranchLockFiles -Fixture $BranchConcurrentFixture).Count -eq 0) -Message 'concurrent HEAD refusal creates no branch and releases the lock'

$BranchConcurrentMetadataFixture = New-SyncCommitFixture -Name 'sync-branch-concurrent-metadata'
$BranchConcurrentMetadataHead = Get-SyncCommitHead -RepositoryPath $BranchConcurrentMetadataFixture.Root
$BranchConcurrentMetadataOldCheckpoint = Get-SyncCommitRef -RepositoryPath $BranchConcurrentMetadataFixture.Repo -Ref 'refs/devkit-sync/state'
$BranchConcurrentMetadataPlan = Get-DevKitSyncBranchPlan -ProjectRoot $BranchConcurrentMetadataFixture.Root -BranchAction create -Name 'concurrent-metadata' -Scope product
$BranchConcurrentPayload = (Get-SyncCommitCheckpoint -RepositoryPath $BranchConcurrentMetadataFixture.Repo) | ConvertTo-Json -Depth 20 | ConvertFrom-Json
$BranchConcurrentPayload.PSObject.Properties.Remove('commit')
$BranchConcurrentPayload.adoptedAt = (Get-Date).ToUniversalTime().ToString('o')
$BranchConcurrentMetadataCommit = New-SyncCommitTestMetadataCommit -RepositoryPath $BranchConcurrentMetadataFixture.Repo -Content (($BranchConcurrentPayload | ConvertTo-Json -Depth 20) + [Environment]::NewLine) -Parent $BranchConcurrentMetadataOldCheckpoint -Message 'Concurrent branch metadata checkpoint'
$null = Invoke-TestGit -RepositoryPath $BranchConcurrentMetadataFixture.Repo -Arguments @('update-ref', 'refs/devkit-sync/state', $BranchConcurrentMetadataCommit, $BranchConcurrentMetadataOldCheckpoint)
$BranchConcurrentMetadataError = $null
try {
    Invoke-DevKitSyncBranch -Plan $BranchConcurrentMetadataPlan | Out-Null
}
catch {
    $BranchConcurrentMetadataError = $_
}
$BranchConcurrentMetadataExit = if ($null -ne $BranchConcurrentMetadataError) { Get-DevKitErrorExitCode -ErrorRecord $BranchConcurrentMetadataError } else { 0 }
Write-Check -Condition ($BranchConcurrentMetadataExit -eq 4 -and $null -ne $BranchConcurrentMetadataError -and $BranchConcurrentMetadataError.Exception.Message -match 'Sync metadata changed') -Message "concurrent metadata change exits 4 and reports the changed checkpoint: $(if ($null -ne $BranchConcurrentMetadataError) { $BranchConcurrentMetadataError.Exception.Message } else { 'no error' })"
Write-Check -Condition ($null -ne $BranchConcurrentMetadataError -and $BranchConcurrentMetadataError.Exception.Message -match 'No files were changed\.$') -Message 'concurrent metadata refusal reports that no files were changed'
Write-Check -Condition ((Get-SyncBranchRef -RepositoryPath $BranchConcurrentMetadataFixture.Root -Name 'concurrent-metadata') -eq '' -and (Get-SyncCommitHead -RepositoryPath $BranchConcurrentMetadataFixture.Root) -eq $BranchConcurrentMetadataHead -and (Get-SyncCommitRef -RepositoryPath $BranchConcurrentMetadataFixture.Repo -Ref 'refs/devkit-sync/state') -eq $BranchConcurrentMetadataCommit -and @(Get-SyncBranchLockFiles -Fixture $BranchConcurrentMetadataFixture).Count -eq 0) -Message 'concurrent metadata refusal preserves the concurrent checkpoint and releases the lock'

Write-Host ''
