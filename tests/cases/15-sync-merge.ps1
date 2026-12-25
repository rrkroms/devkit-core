# DevKit test suite: coordinated merge and cherry-pick

$script:SyncMergeChildBaseFixture = $null

function New-SyncMergeBranchCommit {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$RepositoryPath,
        [Parameter(Mandatory = $true)][string]$BranchName,
        [Parameter(Mandatory = $true)][string]$RelativePath,
        [Parameter(Mandatory = $true)][string]$Content,
        [Parameter(Mandatory = $true)][string]$Message
    )

    $OriginalBranch = Get-SyncCommitBranch -RepositoryPath $RepositoryPath
    $Checkout = Invoke-TestGit -RepositoryPath $RepositoryPath -Arguments @('checkout', '-b', $BranchName)
    if ($Checkout.ExitCode -ne 0) { throw "Could not create branch '$BranchName': $($Checkout.Output)" }
    $FullPath = Join-Path $RepositoryPath $RelativePath
    $Parent = Split-Path -Parent $FullPath
    if (-not [string]::IsNullOrWhiteSpace($Parent)) {
        New-Item -ItemType Directory -Path $Parent -Force | Out-Null
    }
    Write-DevKitTextFile -Path $FullPath -Content $Content
    $Add = Invoke-TestGit -RepositoryPath $RepositoryPath -Arguments @('add', '--', $RelativePath)
    if ($Add.ExitCode -ne 0) { throw "Could not stage source file '$RelativePath': $($Add.Output)" }
    $Commit = Invoke-TestGit -RepositoryPath $RepositoryPath -Arguments @('commit', '-m', $Message)
    if ($Commit.ExitCode -ne 0) { throw "Could not commit source change: $($Commit.Output)" }
    $Source = Get-SyncCommitHead -RepositoryPath $RepositoryPath
    $Back = Invoke-TestGit -RepositoryPath $RepositoryPath -Arguments @('checkout', $OriginalBranch)
    if ($Back.ExitCode -ne 0) { throw "Could not return to branch '$OriginalBranch': $($Back.Output)" }
    return $Source
}

function Add-SyncMergeFileCommit {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$RepositoryPath,
        [Parameter(Mandatory = $true)][string]$RelativePath,
        [Parameter(Mandatory = $true)][string]$Content,
        [Parameter(Mandatory = $true)][string]$Message
    )

    $FullPath = Join-Path $RepositoryPath $RelativePath
    $Parent = Split-Path -Parent $FullPath
    if (-not [string]::IsNullOrWhiteSpace($Parent)) {
        New-Item -ItemType Directory -Path $Parent -Force | Out-Null
    }
    Write-DevKitTextFile -Path $FullPath -Content $Content
    $Add = Invoke-TestGit -RepositoryPath $RepositoryPath -Arguments @('add', '--', $RelativePath)
    if ($Add.ExitCode -ne 0) { throw "Could not stage file '$RelativePath': $($Add.Output)" }
    $Commit = Invoke-TestGit -RepositoryPath $RepositoryPath -Arguments @('commit', '-m', $Message)
    if ($Commit.ExitCode -ne 0) { throw "Could not commit file '$RelativePath': $($Commit.Output)" }
    return Get-SyncCommitHead -RepositoryPath $RepositoryPath
}

function Set-SyncMergeFirstLine {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string]$Text
    )

    $Lines = @([System.IO.File]::ReadAllLines($Path))
    if ($Lines.Count -eq 0) {
        $Lines = @($Text)
    }
    else {
        $Lines[0] = $Text
    }
    $Encoding = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($Path, (($Lines -join [Environment]::NewLine) + [Environment]::NewLine), $Encoding)
}

function Add-SyncMergeConflictCommit {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$RepositoryPath,
        [Parameter(Mandatory = $true)][string]$RelativePath,
        [Parameter(Mandatory = $true)][string]$FirstLine
    )

    Set-SyncMergeFirstLine -Path (Join-Path $RepositoryPath $RelativePath) -Text $FirstLine
    $Add = Invoke-TestGit -RepositoryPath $RepositoryPath -Arguments @('add', '--', $RelativePath)
    if ($Add.ExitCode -ne 0) { throw "Could not stage conflict file '$RelativePath': $($Add.Output)" }
    $Commit = Invoke-TestGit -RepositoryPath $RepositoryPath -Arguments @('commit', '-m', ('Main conflict ' + $FirstLine))
    if ($Commit.ExitCode -ne 0) { throw "Could not commit conflict file '$RelativePath': $($Commit.Output)" }
    return Get-SyncCommitHead -RepositoryPath $RepositoryPath
}

function Update-SyncMergeCheckpoint {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Fixture,
        [Parameter(Mandatory = $true)][scriptblock]$Mutate,
        [string]$Message = 'Synthetic merge checkpoint'
    )

    $RepositoryPath = $Fixture.Repo
    $Old = Get-SyncCommitRef -RepositoryPath $RepositoryPath -Ref 'refs/devkit-sync/state'
    $Payload = Get-SyncCommitCheckpoint -RepositoryPath $RepositoryPath
    $Payload.PSObject.Properties.Remove('commit')
    & $Mutate $Payload
    $Payload.adoptedAt = (Get-Date).ToUniversalTime().ToString('o')
    $Json = ($Payload | ConvertTo-Json -Depth 20) + [Environment]::NewLine
    $New = New-SyncCommitTestMetadataCommit -RepositoryPath $RepositoryPath -Content $Json -Parent $Old -Message $Message
    $Update = Invoke-DevKitScopedGit -RepositoryPath $RepositoryPath -Arguments @('update-ref', 'refs/devkit-sync/state', $New, $Old)
    if ($Update.ExitCode -ne 0) { throw "Synthetic checkpoint update failed: $($Update.Output)" }
    return $New
}

function Set-SyncMergeLinkage {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Fixture,
        [Parameter(Mandatory = $true)][string[]]$Ids
    )

    $Target = $Fixture
    return Update-SyncMergeCheckpoint -Fixture $Fixture -Mutate {
        param($Payload)
        foreach ($Property in @('commits', 'affected')) {
            if ($null -ne $Payload.PSObject.Properties[$Property]) { $Payload.PSObject.Properties.Remove($Property) }
        }
        $Payload.operation = 'commit'
        $Payload.scope = ''
        $Payload.target = ''
        $Records = @()
        foreach ($Id in $Ids) {
            $RepositoryPath = if ($Id -eq 'product') { $Target.Root } elseif ($Id -eq 'devkit') { $Target.Repo } else { Join-Path $Target.Root $Id }
            $Head = Get-SyncCommitHead -RepositoryPath $RepositoryPath
            $Records += [pscustomobject][ordered]@{ id = $Id; previous = $Head; head = $Head }
        }
        $Payload | Add-Member -NotePropertyName 'commits' -NotePropertyValue $Records -Force
        $Payload.product.branch = Get-SyncCommitBranch -RepositoryPath $Target.Root
        $Payload.product.head = Get-SyncCommitHead -RepositoryPath $Target.Root
        $Payload.devkit.branch = Get-SyncCommitBranch -RepositoryPath $Target.Repo
        $Payload.devkit.head = Get-SyncCommitHead -RepositoryPath $Target.Repo
    }
}

function Get-SyncMergeTransient {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)]$Fixture)

    $SyncRoot = Join-Path $Fixture.Repo 'sync'
    return @(Get-ChildItem -LiteralPath $SyncRoot -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '^(merge|cherry-pick)-' })
}

function Get-SyncMergeBackups {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)]$Fixture)

    $BackupRoot = Join-Path $Fixture.Repo 'backups'
    return @(Get-ChildItem -LiteralPath $BackupRoot -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '^sync-(merge|cherry-pick)-' })
}

function Get-SyncMergeSyncFiles {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)]$Fixture)

    $SyncRoot = Join-Path $Fixture.Repo 'sync'
    if (-not (Test-Path -LiteralPath $SyncRoot -PathType Container)) { return @() }
    return @(Get-ChildItem -LiteralPath $SyncRoot -File -ErrorAction SilentlyContinue | ForEach-Object { $_.Name } | Sort-Object)
}

function Get-SyncMergeMarkers {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$RepositoryPath)

    $GitDir = Join-Path $RepositoryPath '.git'
    $Markers = @()
    foreach ($Name in @('MERGE_HEAD', 'CHERRY_PICK_HEAD', 'REVERT_HEAD', 'rebase-merge', 'rebase-apply')) {
        if (Test-Path -LiteralPath (Join-Path $GitDir $Name)) { $Markers += $Name }
    }
    return @($Markers)
}

function Get-SyncMergeIndexPath {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$RepositoryPath)

    return Join-Path $RepositoryPath '.git/index'
}

function Get-SyncMergeTrackedStatus {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$RepositoryPath)

    return ((Invoke-TestGit -RepositoryPath $RepositoryPath -Arguments @('status', '--porcelain', '--untracked-files=no')).Output -join "`n")
}

function Get-SyncMergeFileText {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$Path)

    return [System.IO.File]::ReadAllText($Path)
}

function New-SyncMergeChildBase {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$Name)

    $Root = Join-Path $TestRoot (Get-SyncCommitPaddedName -Name $Name)
    $Child = Join-Path $Root 'child'
    New-TestGitRepository -Path $Root
    New-TestGitRepository -Path $Child
    foreach ($Path in @($Root, $Child)) {
        $null = Invoke-TestGit -RepositoryPath $Path -Arguments @('config', 'user.name', 'DevKit Tests')
        $null = Invoke-TestGit -RepositoryPath $Path -Arguments @('config', 'user.email', 'devkit-tests@example.invalid')
    }
    Write-DevKitTextFile -Path (Join-Path $Root 'product-file.txt') -Content ('product v1' + [Environment]::NewLine)
    $null = Invoke-TestGit -RepositoryPath $Root -Arguments @('add', 'product-file.txt')
    $null = Invoke-TestGit -RepositoryPath $Root -Arguments @('commit', '-m', 'Product v1')
    Write-DevKitTextFile -Path (Join-Path $Child 'child.txt') -Content ('child v1' + [Environment]::NewLine)
    $null = Invoke-TestGit -RepositoryPath $Child -Arguments @('add', 'child.txt')
    $null = Invoke-TestGit -RepositoryPath $Child -Arguments @('commit', '-m', 'Child v1')

    $Init = Invoke-DevKit -Arguments @('init', '-Path', $Root, '-ProjectId', $Name, '-WorkspaceKind', 'multi-repo')
    if ($Init.ExitCode -ne 0) { throw "Merge child fixture init failed: $($Init.Output)" }
    $ProfileDir = Join-Path $Root '.devkit/profile/repos/child'
    New-Item -ItemType Directory -Path $ProfileDir -Force | Out-Null
    Write-DevKitTextFile -Path (Join-Path $ProfileDir 'AGENTS.md') -Content ('# Child profile' + [Environment]::NewLine)
    Set-TestConfig -Path (Join-Path $Root '.devkit/config.json') -Mutate {
        param($Config)
        $Config.repositories = @(
            [pscustomobject]@{
                id = 'child'
                path = 'child'
                kind = 'git'
                required = $true
                profile = '.devkit/profile/repos/child/AGENTS.md'
            }
        )
    }
    $Repo = Join-Path $Root '.devkit'
    $null = Invoke-TestGit -RepositoryPath $Repo -Arguments @('config', 'user.name', 'DevKit Tests')
    $null = Invoke-TestGit -RepositoryPath $Repo -Arguments @('config', 'user.email', 'devkit-tests@example.invalid')
    $null = Invoke-TestGit -RepositoryPath $Repo -Arguments @('add', '-A')
    $Setup = Invoke-DevKit -Arguments @('setup', '-Path', $Root)
    if ($Setup.ExitCode -ne 0) { throw "Merge child fixture setup failed: $($Setup.Output)" }
    $SetupAgain = Invoke-DevKit -Arguments @('setup', '-Path', $Root)
    if ($SetupAgain.ExitCode -ne 0) { throw "Merge child fixture second setup failed: $($SetupAgain.Output)" }
    $null = Invoke-TestGit -RepositoryPath $Repo -Arguments @('add', '-A')
    $Commit = Invoke-TestGit -RepositoryPath $Repo -Arguments @('commit', '-m', 'Private baseline with child')
    if ($Commit.ExitCode -ne 0) { throw "Merge child fixture private commit failed: $($Commit.Output)" }
    $Adopt = Invoke-DevKit -Arguments @('sync', '-Path', $Root, '-SyncAction', 'adopt', '-Approve')
    if ($Adopt.ExitCode -ne 0) { throw "Merge child fixture adoption failed: $($Adopt.Output)" }

    return [pscustomobject]@{
        Root          = $Root
        Repo          = $Repo
        Child         = $Child
        ChildFile     = Join-Path $Child 'child.txt'
        ProductFile   = Join-Path $Root 'product-file.txt'
        PrivateFile   = Join-Path $Repo 'profile/AGENTS.md'
        ProductHead   = Get-SyncCommitHead -RepositoryPath $Root
        ChildHead     = Get-SyncCommitHead -RepositoryPath $Child
        PrivateHead   = Get-SyncCommitHead -RepositoryPath $Repo
        Checkpoint    = Get-SyncCommitRef -RepositoryPath $Repo -Ref 'refs/devkit-sync/state'
        ProductBranch = Get-SyncCommitBranch -RepositoryPath $Root
        ChildBranch   = Get-SyncCommitBranch -RepositoryPath $Child
        PrivateBranch = Get-SyncCommitBranch -RepositoryPath $Repo
    }
}

function Get-SyncMergeChildBase {
    if ($null -eq $script:SyncMergeChildBaseFixture) {
        $script:SyncMergeChildBaseFixture = New-SyncMergeChildBase -Name 'sync-merge-base-child'
    }
    return $script:SyncMergeChildBaseFixture
}

function New-SyncMergeChildFixture {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$Name)

    $Base = Get-SyncMergeChildBase
    $Destination = Join-Path $TestRoot (Get-SyncCommitPaddedName -Name $Name)
    Copy-SyncCommitTree -Source $Base.Root -Destination $Destination
    return [pscustomobject]@{
        Root          = $Destination
        Repo          = (Join-Path $Destination '.devkit')
        Child         = (Join-Path $Destination 'child')
        ChildFile     = (Join-Path $Destination 'child/child.txt')
        ProductFile   = (Join-Path $Destination 'product-file.txt')
        PrivateFile   = (Join-Path $Destination '.devkit/profile/AGENTS.md')
        ProductHead   = $Base.ProductHead
        ChildHead     = $Base.ChildHead
        PrivateHead   = $Base.PrivateHead
        Checkpoint    = $Base.Checkpoint
        ProductBranch = $Base.ProductBranch
        ChildBranch   = $Base.ChildBranch
        PrivateBranch = $Base.PrivateBranch
    }
}

Write-Host 'Test: merge argument gates and approval plan' -ForegroundColor Cyan
$MergePlanFixture = New-SyncCommitFixture -Name 'sync-merge-plan'
$MergePlanSource = New-SyncMergeBranchCommit -RepositoryPath $MergePlanFixture.Root -BranchName 'merge-plan-source' -RelativePath 'feature-plan.txt' -Content 'feature plan' -Message 'Feature plan source'
Set-SyncCommitProductChange -Fixture $MergePlanFixture -Content 'product plan checkpoint'
$MergePlanCommit = Invoke-DevKit -Arguments @('sync', '-Path', $MergePlanFixture.Root, '-SyncAction', 'commit', '-Message', 'Merge plan checkpoint', '-Approve')
if ($MergePlanCommit.ExitCode -ne 0) { throw "Merge plan checkpoint failed: $($MergePlanCommit.Output)" }
$MergePlanHead = Get-SyncCommitHead -RepositoryPath $MergePlanFixture.Root
$MergePlanPrivateHead = Get-SyncCommitHead -RepositoryPath $MergePlanFixture.Repo
$MergePlanOldCheckpoint = Get-SyncCommitRef -RepositoryPath $MergePlanFixture.Repo -Ref 'refs/devkit-sync/state'
$MergePlanIndexHash = Get-DevKitFileHash -Path (Get-SyncMergeIndexPath -RepositoryPath $MergePlanFixture.Root)
$MergePlan = Invoke-DevKit -Arguments @('sync', '-Path', $MergePlanFixture.Root, '-SyncAction', 'merge', '-Scope', 'product', '-ProductCommit', $MergePlanSource)
Write-Check -Condition ($MergePlan.ExitCode -eq 3) -Message "merge plan without approval exits 3: $($MergePlan.Output)"
Write-Check -Condition ($MergePlan.Output -match 'Plan: merge' -and $MergePlan.Output -match 'Action: merge') -Message 'merge plan prints its action'
Write-Check -Condition ($MergePlan.Output -match 'Scope: product' -and $MergePlan.Output -match ('ProductCommit: ' + [regex]::Escape($MergePlanSource)) -and $MergePlan.Output -match ('Target: ' + [regex]::Escape($MergePlanSource))) -Message 'merge plan prints scope, product source and target'
Write-Check -Condition ($MergePlan.Output -match ('Checkpoint: ' + [regex]::Escape($MergePlanOldCheckpoint))) -Message 'merge plan prints the checkpoint'
Write-Check -Condition ($MergePlan.Output -match ('product  role=root kind=git branch=' + [regex]::Escape($MergePlanFixture.ProductBranch) + ' head=' + [regex]::Escape($MergePlanHead) + ' source=' + [regex]::Escape($MergePlanSource))) -Message 'merge plan prints the repository role, kind, branch, head and source'
Write-Check -Condition ($MergePlan.Output -match ('Metadata: operation=merge scope=product target=' + [regex]::Escape($MergePlanSource))) -Message 'merge plan prints metadata intent'
Write-Check -Condition ($MergePlan.Output -match 'No changes have been made\. Rerun with -Approve to apply this plan\.') -Message 'merge plan asks for explicit approval'
Write-Check -Condition ((Get-SyncCommitHead -RepositoryPath $MergePlanFixture.Root) -eq $MergePlanHead -and (Get-SyncCommitHead -RepositoryPath $MergePlanFixture.Repo) -eq $MergePlanPrivateHead -and (Get-SyncCommitRef -RepositoryPath $MergePlanFixture.Repo -Ref 'refs/devkit-sync/state') -eq $MergePlanOldCheckpoint) -Message 'unapproved merge plan leaves every ref unchanged'
Write-Check -Condition ((Get-DevKitFileHash -Path (Get-SyncMergeIndexPath -RepositoryPath $MergePlanFixture.Root)) -eq $MergePlanIndexHash -and [string]::IsNullOrWhiteSpace((Get-SyncCommitStatus -RepositoryPath $MergePlanFixture.Root))) -Message 'unapproved merge plan leaves the worktree and index unchanged'
Write-Check -Condition (@(Get-SyncMergeTransient -Fixture $MergePlanFixture).Count -eq 0 -and @(Get-SyncMergeBackups -Fixture $MergePlanFixture).Count -eq 0 -and @(Get-SyncMergeSyncFiles -Fixture $MergePlanFixture).Count -eq 0) -Message 'unapproved merge plan writes no transient state or lock'

$MergeNoScope = Invoke-DevKit -Arguments @('sync', '-Path', $MergePlanFixture.Root, '-SyncAction', 'merge', '-ProductCommit', $MergePlanSource)
Write-Check -Condition ($MergeNoScope.ExitCode -eq 1 -and $MergeNoScope.Output -match 'Pass -Scope product, devkit or workspace for merge\.') -Message "merge requires a scope: $($MergeNoScope.Output)"
$MergeProductMissing = Invoke-DevKit -Arguments @('sync', '-Path', $MergePlanFixture.Root, '-SyncAction', 'merge', '-Scope', 'product')
Write-Check -Condition ($MergeProductMissing.ExitCode -eq 1 -and $MergeProductMissing.Output -match 'Merge scope product requires -ProductCommit\.') -Message "product merge requires -ProductCommit: $($MergeProductMissing.Output)"
$MergeProductExtraDevkit = Invoke-DevKit -Arguments @('sync', '-Path', $MergePlanFixture.Root, '-SyncAction', 'merge', '-Scope', 'product', '-ProductCommit', $MergePlanSource, '-DevkitCommit', $MergePlanPrivateHead)
Write-Check -Condition ($MergeProductExtraDevkit.ExitCode -eq 1 -and $MergeProductExtraDevkit.Output -match 'scope product does not accept -DevkitCommit') -Message "product merge rejects -DevkitCommit: $($MergeProductExtraDevkit.Output)"
$MergeProductExtraChild = Invoke-DevKit -Arguments @('sync', '-Path', $MergePlanFixture.Root, '-SyncAction', 'merge', '-Scope', 'product', '-ProductCommit', $MergePlanSource, '-ChildCommit', ('child=' + $MergePlanSource))
Write-Check -Condition ($MergeProductExtraChild.ExitCode -eq 1 -and $MergeProductExtraChild.Output -match 'scope product does not accept -ChildCommit') -Message "product merge rejects -ChildCommit: $($MergeProductExtraChild.Output)"
$MergeDevkitMissing = Invoke-DevKit -Arguments @('sync', '-Path', $MergePlanFixture.Root, '-SyncAction', 'merge', '-Scope', 'devkit')
Write-Check -Condition ($MergeDevkitMissing.ExitCode -eq 1 -and $MergeDevkitMissing.Output -match 'Merge scope devkit requires -DevkitCommit\.') -Message "devkit merge requires -DevkitCommit: $($MergeDevkitMissing.Output)"
$MergeDevkitExtraProduct = Invoke-DevKit -Arguments @('sync', '-Path', $MergePlanFixture.Root, '-SyncAction', 'merge', '-Scope', 'devkit', '-DevkitCommit', $MergePlanPrivateHead, '-ProductCommit', $MergePlanSource)
Write-Check -Condition ($MergeDevkitExtraProduct.ExitCode -eq 1 -and $MergeDevkitExtraProduct.Output -match 'scope devkit does not accept -ProductCommit') -Message "devkit merge rejects -ProductCommit: $($MergeDevkitExtraProduct.Output)"
$MergeDevkitExtraChild = Invoke-DevKit -Arguments @('sync', '-Path', $MergePlanFixture.Root, '-SyncAction', 'merge', '-Scope', 'devkit', '-DevkitCommit', $MergePlanPrivateHead, '-ChildCommit', ('child=' + $MergePlanSource))
Write-Check -Condition ($MergeDevkitExtraChild.ExitCode -eq 1 -and $MergeDevkitExtraChild.Output -match 'scope devkit does not accept -ChildCommit') -Message "devkit merge rejects -ChildCommit: $($MergeDevkitExtraChild.Output)"
$MergeWorkspaceMissingProduct = Invoke-DevKit -Arguments @('sync', '-Path', $MergePlanFixture.Root, '-SyncAction', 'merge', '-Scope', 'workspace', '-DevkitCommit', $MergePlanPrivateHead)
Write-Check -Condition ($MergeWorkspaceMissingProduct.ExitCode -eq 1 -and $MergeWorkspaceMissingProduct.Output -match 'scope workspace requires -ProductCommit') -Message "workspace merge requires -ProductCommit: $($MergeWorkspaceMissingProduct.Output)"
$MergeWorkspaceMissingDevkit = Invoke-DevKit -Arguments @('sync', '-Path', $MergePlanFixture.Root, '-SyncAction', 'merge', '-Scope', 'workspace', '-ProductCommit', $MergePlanSource)
Write-Check -Condition ($MergeWorkspaceMissingDevkit.ExitCode -eq 1 -and $MergeWorkspaceMissingDevkit.Output -match 'scope workspace requires -DevkitCommit') -Message "workspace merge requires -DevkitCommit: $($MergeWorkspaceMissingDevkit.Output)"
$MergeRejectTo = Invoke-DevKit -Arguments @('sync', '-Path', $MergePlanFixture.Root, '-SyncAction', 'merge', '-Scope', 'product', '-ProductCommit', $MergePlanSource, '-To', $MergePlanSource)
Write-Check -Condition ($MergeRejectTo.ExitCode -eq 1 -and $MergeRejectTo.Output -match 'does not accept -To') -Message "merge rejects -To: $($MergeRejectTo.Output)"
$MergeRejectMessage = Invoke-DevKit -Arguments @('sync', '-Path', $MergePlanFixture.Root, '-SyncAction', 'merge', '-Scope', 'product', '-ProductCommit', $MergePlanSource, '-Message', 'Message')
Write-Check -Condition ($MergeRejectMessage.ExitCode -eq 1 -and $MergeRejectMessage.Output -match 'does not accept -Message') -Message "merge rejects -Message: $($MergeRejectMessage.Output)"
$MergeRejectPreserve = Invoke-DevKit -Arguments @('sync', '-Path', $MergePlanFixture.Root, '-SyncAction', 'merge', '-Scope', 'product', '-ProductCommit', $MergePlanSource, '-PreserveLocal')
Write-Check -Condition ($MergeRejectPreserve.ExitCode -eq 1 -and $MergeRejectPreserve.Output -match 'does not accept -PreserveLocal') -Message "merge rejects -PreserveLocal: $($MergeRejectPreserve.Output)"
$MergeRejectOtherAction = Invoke-DevKit -Arguments @('sync', '-Path', $MergePlanFixture.Root, '-SyncAction', 'status', '-ProductCommit', $MergePlanSource)
Write-Check -Condition ($MergeRejectOtherAction.ExitCode -eq 1 -and $MergeRejectOtherAction.Output -match 'require -SyncAction merge or cherry-pick') -Message "commit options require merge or cherry-pick: $($MergeRejectOtherAction.Output)"
$MergeBadProductCommit = Invoke-DevKit -Arguments @('sync', '-Path', $MergePlanFixture.Root, '-SyncAction', 'merge', '-Scope', 'product', '-ProductCommit', 'abc123')
Write-Check -Condition ($MergeBadProductCommit.ExitCode -eq 1 -and $MergeBadProductCommit.Output -match '-ProductCommit must be a full 40-character commit id') -Message "merge rejects a short product commit: $($MergeBadProductCommit.Output)"
$MergeBadDevkitCommit = Invoke-DevKit -Arguments @('sync', '-Path', $MergePlanFixture.Root, '-SyncAction', 'merge', '-Scope', 'devkit', '-DevkitCommit', 'abc123')
Write-Check -Condition ($MergeBadDevkitCommit.ExitCode -eq 1 -and $MergeBadDevkitCommit.Output -match '-DevkitCommit must be a full 40-character commit id') -Message "merge rejects a short devkit commit: $($MergeBadDevkitCommit.Output)"
$MergeBadChildCommit = Invoke-DevKit -Arguments @('sync', '-Path', $MergePlanFixture.Root, '-SyncAction', 'merge', '-Scope', 'workspace', '-ProductCommit', $MergePlanSource, '-DevkitCommit', $MergePlanPrivateHead, '-ChildCommit', 'child=abc')
Write-Check -Condition ($MergeBadChildCommit.ExitCode -eq 1 -and $MergeBadChildCommit.Output -match 'Child commits must use <id>=<40-character commit id>') -Message "merge rejects a malformed child commit: $($MergeBadChildCommit.Output)"
$MergeDuplicateChild = Invoke-DevKit -Arguments @('sync', '-Path', $MergePlanFixture.Root, '-SyncAction', 'merge', '-Scope', 'workspace', '-ProductCommit', $MergePlanSource, '-DevkitCommit', $MergePlanPrivateHead, '-ChildCommit', ('child=' + $MergePlanSource + ',child=' + $MergePlanSource))
Write-Check -Condition ($MergeDuplicateChild.ExitCode -eq 4 -and $MergeDuplicateChild.Output -match "Child commits contain duplicate repository id 'child'") -Message "merge rejects duplicate child commits: $($MergeDuplicateChild.Output)"
$MergeRejectMessagePick = Invoke-DevKit -Arguments @('sync', '-Path', $MergePlanFixture.Root, '-SyncAction', 'cherry-pick', '-Scope', 'product', '-ProductCommit', $MergePlanSource, '-Message', 'Message')
Write-Check -Condition ($MergeRejectMessagePick.ExitCode -eq 1 -and $MergeRejectMessagePick.Output -match 'Cherry-pick does not accept -Message') -Message "cherry-pick rejects -Message: $($MergeRejectMessagePick.Output)"
Write-Check -Condition ((Get-SyncCommitHead -RepositoryPath $MergePlanFixture.Root) -eq $MergePlanHead -and (Get-SyncCommitRef -RepositoryPath $MergePlanFixture.Repo -Ref 'refs/devkit-sync/state') -eq $MergePlanOldCheckpoint -and @(Get-SyncMergeTransient -Fixture $MergePlanFixture).Count -eq 0 -and @(Get-SyncMergeSyncFiles -Fixture $MergePlanFixture).Count -eq 0) -Message 'rejected merge arguments leave refs, metadata and staging unchanged'

Write-Host ''
Write-Host 'Test: merge linkage, scope and child matching refusals' -ForegroundColor Cyan
$MergeLinkFixture = New-SyncCommitFixture -Name 'sync-merge-linkage'
$null = Set-SyncMergeLinkage -Fixture $MergeLinkFixture -Ids @('product')
$MergeLinkProductHead = Get-SyncCommitHead -RepositoryPath $MergeLinkFixture.Root
$MergeLinkPrivateHead = Get-SyncCommitHead -RepositoryPath $MergeLinkFixture.Repo
$MergeLinkCheckpoint = Get-SyncCommitRef -RepositoryPath $MergeLinkFixture.Repo -Ref 'refs/devkit-sync/state'
$MergeMissingSource = Invoke-DevKit -Arguments @('sync', '-Path', $MergeLinkFixture.Root, '-SyncAction', 'merge', '-Scope', 'product', '-ProductCommit', ('0' * 40), '-Approve')
Write-Check -Condition ($MergeMissingSource.ExitCode -eq 4 -and $MergeMissingSource.Output -match 'source commit is not available locally') -Message "merge refuses a missing source commit: $($MergeMissingSource.Output)"
$MergeDanglingTree = ([string](Invoke-TestGit -RepositoryPath $MergeLinkFixture.Root -Arguments @('rev-parse', 'HEAD^{tree}')).Output | Select-Object -Last 1).Trim()
$MergeDanglingResult = Invoke-TestGit -RepositoryPath $MergeLinkFixture.Root -Arguments @('-c', 'user.name=DevKit Tests', '-c', 'user.email=devkit-tests@example.invalid', 'commit-tree', $MergeDanglingTree, '-p', $MergeLinkProductHead, '-m', 'Dangling merge source')
$MergeDangling = ([string]$MergeDanglingResult.Output | Select-Object -Last 1).Trim()
$MergeDanglingPlan = Invoke-DevKit -Arguments @('sync', '-Path', $MergeLinkFixture.Root, '-SyncAction', 'merge', '-Scope', 'product', '-ProductCommit', $MergeDangling)
Write-Check -Condition ($MergeDanglingPlan.ExitCode -eq 4 -and $MergeDanglingPlan.Output -match 'is not an ancestor of repository .product. HEAD and is not reachable from a local branch or tag') -Message "merge refuses an unreachable dangling commit: $($MergeDanglingPlan.Output)"
$MergeAncestorPlan = Invoke-DevKit -Arguments @('sync', '-Path', $MergeLinkFixture.Root, '-SyncAction', 'merge', '-Scope', 'product', '-ProductCommit', $MergeLinkProductHead)
Write-Check -Condition ($MergeAncestorPlan.ExitCode -eq 3 -and $MergeAncestorPlan.Output -match ('ProductCommit: ' + [regex]::Escape($MergeLinkProductHead))) -Message "merge plan accepts an ancestor source commit: $($MergeAncestorPlan.Output)"
$MergeTagSource = New-SyncMergeBranchCommit -RepositoryPath $MergeLinkFixture.Root -BranchName 'merge-tag-source' -RelativePath 'tag-source.txt' -Content 'tag source' -Message 'Tag source commit'
$TagResult = Invoke-TestGit -RepositoryPath $MergeLinkFixture.Root -Arguments @('tag', 'merge-source-tag', $MergeTagSource)
$DeleteBranchResult = Invoke-TestGit -RepositoryPath $MergeLinkFixture.Root -Arguments @('branch', '-D', 'merge-tag-source')
if ($TagResult.ExitCode -ne 0 -or $DeleteBranchResult.ExitCode -ne 0) { throw 'Could not prepare local-tag source fixture' }
$MergeTagPlan = Invoke-DevKit -Arguments @('sync', '-Path', $MergeLinkFixture.Root, '-SyncAction', 'merge', '-Scope', 'product', '-ProductCommit', $MergeTagSource.ToUpperInvariant())
Write-Check -Condition ($MergeTagPlan.ExitCode -eq 3 -and $MergeTagPlan.Output -match ('ProductCommit: ' + [regex]::Escape($MergeTagSource)) -and $MergeTagPlan.Output -match ('Target: ' + [regex]::Escape($MergeTagSource))) -Message 'merge plan accepts a local-tag reachable source and normalizes uppercase commits'
Write-Check -Condition ((Get-SyncCommitHead -RepositoryPath $MergeLinkFixture.Root) -eq $MergeLinkProductHead -and (Get-SyncCommitRef -RepositoryPath $MergeLinkFixture.Repo -Ref 'refs/devkit-sync/state') -eq $MergeLinkCheckpoint -and @(Get-SyncMergeTransient -Fixture $MergeLinkFixture).Count -eq 0) -Message 'source validation refusals and plans change no repository or metadata state'

$MergeAdoptFixture = New-SyncCommitFixture -Name 'sync-merge-adopt-linkage'
$MergeAdoptHead = Get-SyncCommitHead -RepositoryPath $MergeAdoptFixture.Root
$MergeAdopt = Invoke-DevKit -Arguments @('sync', '-Path', $MergeAdoptFixture.Root, '-SyncAction', 'merge', '-Scope', 'product', '-ProductCommit', $MergeAdoptHead, '-Approve')
Write-Check -Condition ($MergeAdopt.ExitCode -eq 4 -and $MergeAdopt.Output -match 'records no affected repositories \(missing linkage\)') -Message "merge refuses an adopt-only checkpoint without linkage: $($MergeAdopt.Output)"

$MergeMissingCheckpointFixture = New-SyncCommitFixture -Name 'sync-merge-no-checkpoint'
$null = Invoke-TestGit -RepositoryPath $MergeMissingCheckpointFixture.Repo -Arguments @('update-ref', '-d', 'refs/devkit-sync/state')
$MergeMissingCheckpointHead = Get-SyncCommitHead -RepositoryPath $MergeMissingCheckpointFixture.Root
$MergeMissingCheckpoint = Invoke-DevKit -Arguments @('sync', '-Path', $MergeMissingCheckpointFixture.Root, '-SyncAction', 'merge', '-Scope', 'product', '-ProductCommit', $MergeMissingCheckpointHead, '-Approve')
Write-Check -Condition ($MergeMissingCheckpoint.ExitCode -eq 4 -and $MergeMissingCheckpoint.Output -match 'requires an existing sync metadata checkpoint') -Message "merge refuses a workspace without a checkpoint: $($MergeMissingCheckpoint.Output)"

$MergeAmbiguousFixture = New-SyncCommitFixture -Name 'sync-merge-ambiguous'
$null = Update-SyncMergeCheckpoint -Fixture $MergeAmbiguousFixture -Mutate {
    param($Payload)
    $Record = [pscustomobject][ordered]@{ id = 'product'; previous = 'a'; head = 'a' }
    $Payload.operation = 'commit'
    $Payload | Add-Member -NotePropertyName 'commits' -NotePropertyValue @($Record) -Force
    $Payload | Add-Member -NotePropertyName 'affected' -NotePropertyValue @($Record) -Force
}
$MergeAmbiguousHead = Get-SyncCommitHead -RepositoryPath $MergeAmbiguousFixture.Root
$MergeBothArrays = Invoke-DevKit -Arguments @('sync', '-Path', $MergeAmbiguousFixture.Root, '-SyncAction', 'merge', '-Scope', 'product', '-ProductCommit', $MergeAmbiguousHead, '-Approve')
Write-Check -Condition ($MergeBothArrays.ExitCode -eq 4 -and $MergeBothArrays.Output -match 'latest checkpoint records both affected and commits lists') -Message "merge refuses both linkage arrays: $($MergeBothArrays.Output)"
$null = Update-SyncMergeCheckpoint -Fixture $MergeAmbiguousFixture -Mutate {
    param($Payload)
    if ($null -ne $Payload.PSObject.Properties['affected']) { $Payload.PSObject.Properties.Remove('affected') }
    $Payload.operation = 'branch'
    $Payload | Add-Member -NotePropertyName 'commits' -NotePropertyValue @([pscustomobject][ordered]@{ id = 'product'; previous = 'a'; head = 'a' }) -Force
}
$MergeWrongOperation = Invoke-DevKit -Arguments @('sync', '-Path', $MergeAmbiguousFixture.Root, '-SyncAction', 'merge', '-Scope', 'product', '-ProductCommit', $MergeAmbiguousHead, '-Approve')
Write-Check -Condition ($MergeWrongOperation.ExitCode -eq 4 -and $MergeWrongOperation.Output -match "operation 'branch' records a commits list") -Message "merge refuses a commits list on another operation: $($MergeWrongOperation.Output)"
$null = Update-SyncMergeCheckpoint -Fixture $MergeAmbiguousFixture -Mutate {
    param($Payload)
    if ($null -ne $Payload.PSObject.Properties['commits']) { $Payload.PSObject.Properties.Remove('commits') }
    $Payload.operation = 'commit'
    $Payload | Add-Member -NotePropertyName 'affected' -NotePropertyValue @([pscustomobject][ordered]@{ id = 'product'; previous = 'a'; head = 'a' }) -Force
}
$MergeWrongAffectedOperation = Invoke-DevKit -Arguments @('sync', '-Path', $MergeAmbiguousFixture.Root, '-SyncAction', 'merge', '-Scope', 'product', '-ProductCommit', $MergeAmbiguousHead, '-Approve')
Write-Check -Condition ($MergeWrongAffectedOperation.ExitCode -eq 4 -and $MergeWrongAffectedOperation.Output -match "operation 'commit' records an affected list") -Message "merge refuses an affected list on a commit checkpoint: $($MergeWrongAffectedOperation.Output)"
$null = Update-SyncMergeCheckpoint -Fixture $MergeAmbiguousFixture -Mutate {
    param($Payload)
    if ($null -ne $Payload.PSObject.Properties['affected']) { $Payload.PSObject.Properties.Remove('affected') }
    $Payload.operation = 'commit'
    $Payload | Add-Member -NotePropertyName 'commits' -NotePropertyValue @(
        [pscustomobject][ordered]@{ id = 'product'; previous = 'a'; head = 'a' },
        [pscustomobject][ordered]@{ id = 'product'; previous = 'b'; head = 'b' }
    ) -Force
}
$MergeDuplicateLinkage = Invoke-DevKit -Arguments @('sync', '-Path', $MergeAmbiguousFixture.Root, '-SyncAction', 'merge', '-Scope', 'product', '-ProductCommit', $MergeAmbiguousHead, '-Approve')
Write-Check -Condition ($MergeDuplicateLinkage.ExitCode -eq 4 -and $MergeDuplicateLinkage.Output -match 'refuses ambiguous repository linkage in the latest checkpoint') -Message "merge refuses duplicate checkpoint repository ids: $($MergeDuplicateLinkage.Output)"
$null = Update-SyncMergeCheckpoint -Fixture $MergeAmbiguousFixture -Mutate {
    param($Payload)
    $Payload.operation = 'commit'
    $Payload | Add-Member -NotePropertyName 'commits' -NotePropertyValue @([pscustomobject][ordered]@{ id = 'ghost'; previous = 'a'; head = 'a' }) -Force
}
$MergeUnknownLinkage = Invoke-DevKit -Arguments @('sync', '-Path', $MergeAmbiguousFixture.Root, '-SyncAction', 'merge', '-Scope', 'product', '-ProductCommit', $MergeAmbiguousHead, '-Approve')
Write-Check -Condition ($MergeUnknownLinkage.ExitCode -eq 4 -and $MergeUnknownLinkage.Output -match "names unknown repository 'ghost'") -Message "merge refuses an unknown checkpoint repository id: $($MergeUnknownLinkage.Output)"

$MergeScopeFixture = New-SyncCommitFixture -Name 'sync-merge-scope'
$MergeScopeProductHead = Get-SyncCommitHead -RepositoryPath $MergeScopeFixture.Root
$MergeScopePrivateHead = Get-SyncCommitHead -RepositoryPath $MergeScopeFixture.Repo
$null = Set-SyncMergeLinkage -Fixture $MergeScopeFixture -Ids @('product')
$MergeProductOnlyDevkit = Invoke-DevKit -Arguments @('sync', '-Path', $MergeScopeFixture.Root, '-SyncAction', 'merge', '-Scope', 'devkit', '-DevkitCommit', $MergeScopePrivateHead, '-Approve')
Write-Check -Condition ($MergeProductOnlyDevkit.ExitCode -eq 4 -and $MergeProductOnlyDevkit.Output -match 'scope devkit must match the affected repositories recorded by the latest checkpoint: product') -Message "product-only linkage refuses devkit scope: $($MergeProductOnlyDevkit.Output)"
$MergeProductOnlyWorkspace = Invoke-DevKit -Arguments @('sync', '-Path', $MergeScopeFixture.Root, '-SyncAction', 'merge', '-Scope', 'workspace', '-ProductCommit', $MergeScopeProductHead, '-DevkitCommit', $MergeScopePrivateHead, '-Approve')
Write-Check -Condition ($MergeProductOnlyWorkspace.ExitCode -eq 4 -and $MergeProductOnlyWorkspace.Output -match 'scope workspace requires the latest checkpoint affected repositories to include product and devkit: product') -Message "product-only linkage refuses workspace scope: $($MergeProductOnlyWorkspace.Output)"
$null = Set-SyncMergeLinkage -Fixture $MergeScopeFixture -Ids @('devkit')
$MergeDevkitOnlyProduct = Invoke-DevKit -Arguments @('sync', '-Path', $MergeScopeFixture.Root, '-SyncAction', 'merge', '-Scope', 'product', '-ProductCommit', $MergeScopeProductHead, '-Approve')
Write-Check -Condition ($MergeDevkitOnlyProduct.ExitCode -eq 4 -and $MergeDevkitOnlyProduct.Output -match 'scope product must match the affected repositories recorded by the latest checkpoint: devkit') -Message "devkit-only linkage refuses product scope: $($MergeDevkitOnlyProduct.Output)"
$MergeDevkitOnlyWorkspace = Invoke-DevKit -Arguments @('sync', '-Path', $MergeScopeFixture.Root, '-SyncAction', 'merge', '-Scope', 'workspace', '-ProductCommit', $MergeScopeProductHead, '-DevkitCommit', $MergeScopePrivateHead, '-Approve')
Write-Check -Condition ($MergeDevkitOnlyWorkspace.ExitCode -eq 4 -and $MergeDevkitOnlyWorkspace.Output -match 'scope workspace requires the latest checkpoint affected repositories to include product and devkit: devkit') -Message "devkit-only linkage refuses workspace scope: $($MergeDevkitOnlyWorkspace.Output)"
$null = Set-SyncMergeLinkage -Fixture $MergeScopeFixture -Ids @('product', 'devkit')
$MergeCombinedProduct = Invoke-DevKit -Arguments @('sync', '-Path', $MergeScopeFixture.Root, '-SyncAction', 'merge', '-Scope', 'product', '-ProductCommit', $MergeScopeProductHead, '-Approve')
Write-Check -Condition ($MergeCombinedProduct.ExitCode -eq 4 -and $MergeCombinedProduct.Output -match 'scope product must match the affected repositories recorded by the latest checkpoint: product, devkit') -Message "combined linkage refuses product-only scope: $($MergeCombinedProduct.Output)"
$MergeCombinedDevkit = Invoke-DevKit -Arguments @('sync', '-Path', $MergeScopeFixture.Root, '-SyncAction', 'merge', '-Scope', 'devkit', '-DevkitCommit', $MergeScopePrivateHead, '-Approve')
Write-Check -Condition ($MergeCombinedDevkit.ExitCode -eq 4 -and $MergeCombinedDevkit.Output -match 'scope devkit must match the affected repositories recorded by the latest checkpoint: product, devkit') -Message "combined linkage refuses devkit-only scope: $($MergeCombinedDevkit.Output)"

$MergeChildLinkFixture = New-SyncMergeChildFixture -Name 'sync-merge-child-link'
$MergeChildHeads = @{
    child   = Get-SyncCommitHead -RepositoryPath $MergeChildLinkFixture.Child
    product = Get-SyncCommitHead -RepositoryPath $MergeChildLinkFixture.Root
    devkit  = Get-SyncCommitHead -RepositoryPath $MergeChildLinkFixture.Repo
}
$null = Set-SyncMergeLinkage -Fixture $MergeChildLinkFixture -Ids @('child', 'product', 'devkit')
$MergeChildMissing = Invoke-DevKit -Arguments @('sync', '-Path', $MergeChildLinkFixture.Root, '-SyncAction', 'merge', '-Scope', 'workspace', '-ProductCommit', $MergeChildHeads.product, '-DevkitCommit', $MergeChildHeads.devkit, '-Approve')
Write-Check -Condition ($MergeChildMissing.ExitCode -eq 4 -and $MergeChildMissing.Output -match "scope workspace requires -ChildCommit for checkpoint-affected child 'child'") -Message "workspace merge requires a child commit for a linked child: $($MergeChildMissing.Output)"
$MergeChildUnknown = Invoke-DevKit -Arguments @('sync', '-Path', $MergeChildLinkFixture.Root, '-SyncAction', 'merge', '-Scope', 'workspace', '-ProductCommit', $MergeChildHeads.product, '-DevkitCommit', $MergeChildHeads.devkit, '-ChildCommit', ('ghost=' + $MergeChildHeads.child), '-Approve')
Write-Check -Condition ($MergeChildUnknown.ExitCode -eq 4 -and $MergeChildUnknown.Output -match "must name a configured child repository; 'ghost' is not one") -Message "workspace merge refuses an unknown child id: $($MergeChildUnknown.Output)"
$MergeChildReserved = Invoke-DevKit -Arguments @('sync', '-Path', $MergeChildLinkFixture.Root, '-SyncAction', 'merge', '-Scope', 'workspace', '-ProductCommit', $MergeChildHeads.product, '-DevkitCommit', $MergeChildHeads.devkit, '-ChildCommit', ('product=' + $MergeChildHeads.child), '-Approve')
Write-Check -Condition ($MergeChildReserved.ExitCode -eq 4 -and $MergeChildReserved.Output -match "must name a configured child repository; 'product' is not one") -Message "workspace merge refuses product as a child commit id: $($MergeChildReserved.Output)"
$null = Set-SyncMergeLinkage -Fixture $MergeChildLinkFixture -Ids @('product', 'devkit')
$MergeChildExtra = Invoke-DevKit -Arguments @('sync', '-Path', $MergeChildLinkFixture.Root, '-SyncAction', 'merge', '-Scope', 'workspace', '-ProductCommit', $MergeChildHeads.product, '-DevkitCommit', $MergeChildHeads.devkit, '-ChildCommit', ('child=' + $MergeChildHeads.child), '-Approve')
Write-Check -Condition ($MergeChildExtra.ExitCode -eq 4 -and $MergeChildExtra.Output -match "'child' is not an affected repository recorded by the latest checkpoint") -Message "workspace merge refuses an extra child commit: $($MergeChildExtra.Output)"

$MergePreflightFixture = New-SyncCommitFixture -Name 'sync-merge-preflight'
$null = Set-SyncMergeLinkage -Fixture $MergePreflightFixture -Ids @('product')
$MergePreflightHead = Get-SyncCommitHead -RepositoryPath $MergePreflightFixture.Root
$MergePreflightPrivateHead = Get-SyncCommitHead -RepositoryPath $MergePreflightFixture.Repo
$MergePreflightCheckpoint = Get-SyncCommitRef -RepositoryPath $MergePreflightFixture.Repo -Ref 'refs/devkit-sync/state'
Write-DevKitTextFile -Path $MergePreflightFixture.ProductFile -Content ('dirty product' + [Environment]::NewLine)
$MergeDirtyProduct = Invoke-DevKit -Arguments @('sync', '-Path', $MergePreflightFixture.Root, '-SyncAction', 'merge', '-Scope', 'product', '-ProductCommit', $MergePreflightHead, '-Approve')
Write-Check -Condition ($MergeDirtyProduct.ExitCode -eq 4 -and $MergeDirtyProduct.Output -match 'clean tracked worktrees') -Message "merge refuses a dirty product worktree: $($MergeDirtyProduct.Output)"
$null = Invoke-TestGit -RepositoryPath $MergePreflightFixture.Root -Arguments @('checkout', '--', 'product-file.txt')
[System.IO.File]::AppendAllText($MergePreflightFixture.PrivateFile, ('dirty private' + [Environment]::NewLine))
$MergeDirtyPrivate = Invoke-DevKit -Arguments @('sync', '-Path', $MergePreflightFixture.Root, '-SyncAction', 'merge', '-Scope', 'product', '-ProductCommit', $MergePreflightHead, '-Approve')
Write-Check -Condition ($MergeDirtyPrivate.ExitCode -eq 4 -and $MergeDirtyPrivate.Output -match 'clean tracked worktrees') -Message "merge refuses a dirty non-affected repository: $($MergeDirtyPrivate.Output)"
$null = Invoke-TestGit -RepositoryPath $MergePreflightFixture.Repo -Arguments @('checkout', '--', 'profile/AGENTS.md')
Write-DevKitTextFile -Path (Join-Path $MergePreflightFixture.Root '.git/MERGE_HEAD') -Content ($MergePreflightHead + [Environment]::NewLine)
$MergeInProgress = Invoke-DevKit -Arguments @('sync', '-Path', $MergePreflightFixture.Root, '-SyncAction', 'merge', '-Scope', 'product', '-ProductCommit', $MergePreflightHead, '-Approve')
Write-Check -Condition ($MergeInProgress.ExitCode -eq 4 -and $MergeInProgress.Output -match 'no merge, rebase, cherry-pick or revert in progress') -Message "merge refuses an in-progress product operation: $($MergeInProgress.Output)"
Remove-Item -LiteralPath (Join-Path $MergePreflightFixture.Root '.git/MERGE_HEAD') -Force
Write-DevKitTextFile -Path (Join-Path $MergePreflightFixture.Repo '.git/CHERRY_PICK_HEAD') -Content ($MergePreflightPrivateHead + [Environment]::NewLine)
$MergeInProgressPrivate = Invoke-DevKit -Arguments @('sync', '-Path', $MergePreflightFixture.Root, '-SyncAction', 'merge', '-Scope', 'product', '-ProductCommit', $MergePreflightHead, '-Approve')
Write-Check -Condition ($MergeInProgressPrivate.ExitCode -eq 4 -and $MergeInProgressPrivate.Output -match 'no merge, rebase, cherry-pick or revert in progress') -Message "merge refuses an in-progress non-affected operation: $($MergeInProgressPrivate.Output)"
Remove-Item -LiteralPath (Join-Path $MergePreflightFixture.Repo '.git/CHERRY_PICK_HEAD') -Force
$null = Invoke-TestGit -RepositoryPath $MergePreflightFixture.Root -Arguments @('checkout', '--detach', 'HEAD')
$MergeDetached = Invoke-DevKit -Arguments @('sync', '-Path', $MergePreflightFixture.Root, '-SyncAction', 'merge', '-Scope', 'product', '-ProductCommit', $MergePreflightHead, '-Approve')
Write-Check -Condition ($MergeDetached.ExitCode -eq 4 -and $MergeDetached.Output -match 'attached Git branches and resolved HEADs') -Message "merge refuses a detached HEAD: $($MergeDetached.Output)"
$null = Invoke-TestGit -RepositoryPath $MergePreflightFixture.Root -Arguments @('checkout', $MergePreflightFixture.ProductBranch)
Write-Check -Condition ((Get-SyncCommitHead -RepositoryPath $MergePreflightFixture.Root) -eq $MergePreflightHead -and (Get-SyncCommitRef -RepositoryPath $MergePreflightFixture.Repo -Ref 'refs/devkit-sync/state') -eq $MergePreflightCheckpoint -and @(Get-SyncMergeTransient -Fixture $MergePreflightFixture).Count -eq 0 -and @(Get-SyncMergeSyncFiles -Fixture $MergePreflightFixture).Count -eq 0) -Message 'dirty, in-progress and detached refusals leave all refs and staging unchanged'

$MergeDupFixture = New-SyncCommitFixture -Name 'sync-merge-duplicate'
$MergeDupHead = Get-SyncCommitHead -RepositoryPath $MergeDupFixture.Root
Set-TestConfig -Path (Join-Path $MergeDupFixture.Repo 'config.json') -Mutate {
    param($Config)
    $Config.repositories = @(
        [pscustomobject]@{ id = 'dup'; path = '.devkit/profile'; kind = 'directory'; required = $true },
        [pscustomobject]@{ id = 'dup'; path = '.devkit/profile'; kind = 'directory'; required = $true }
    )
}
$MergeDuplicateIds = Invoke-DevKit -Arguments @('sync', '-Path', $MergeDupFixture.Root, '-SyncAction', 'merge', '-Scope', 'product', '-ProductCommit', $MergeDupHead, '-Approve')
Write-Check -Condition ($MergeDuplicateIds.ExitCode -eq 4 -and $MergeDuplicateIds.Output -match "duplicate repository id 'dup'" -and $MergeDuplicateIds.Output -match 'Merge preflight refused the workspace mapping') -Message "merge refuses duplicate repository identities: $($MergeDuplicateIds.Output)"

$MergePinRefuseFixture = New-SyncCommitSubmoduleFixture -Name 'sync-merge-pin-refusal'
$MergePinRefuseHead = Get-SyncCommitHead -RepositoryPath $MergePinRefuseFixture.Root
Write-DevKitTextFile -Path $MergePinRefuseFixture.ChildFile -Content ('child drift' + [Environment]::NewLine)
$null = Invoke-TestGit -RepositoryPath $MergePinRefuseFixture.Child -Arguments @('add', 'child.txt')
$PinRefuseCommit = Invoke-TestGit -RepositoryPath $MergePinRefuseFixture.Child -Arguments @('commit', '-m', 'Child drift')
if ($PinRefuseCommit.ExitCode -ne 0) { throw 'Could not create pin drift commit' }
$MergePinRefuse = Invoke-DevKit -Arguments @('sync', '-Path', $MergePinRefuseFixture.Root, '-SyncAction', 'merge', '-Scope', 'product', '-ProductCommit', $MergePinRefuseHead, '-Approve')
Write-Check -Condition ($MergePinRefuse.ExitCode -eq 4 -and $MergePinRefuse.Output -match 'existing submodule pin drift') -Message "merge refuses existing submodule pin drift: $($MergePinRefuse.Output)"

$MergeUnbornRoot = Join-Path $TestRoot (Get-SyncCommitPaddedName -Name 'sync-merge-unborn')
New-TestGitRepository -Path $MergeUnbornRoot
$MergeUnbornInit = Invoke-DevKit -Arguments @('init', '-Path', $MergeUnbornRoot, '-ProjectId', 'sync-merge-unborn')
$MergeUnbornSetup = Invoke-DevKit -Arguments @('setup', '-Path', $MergeUnbornRoot)
Write-Check -Condition ($MergeUnbornInit.ExitCode -eq 0 -and $MergeUnbornSetup.ExitCode -eq 0) -Message 'unborn merge fixture initializes and sets up'
$MergeUnborn = Invoke-DevKit -Arguments @('sync', '-Path', $MergeUnbornRoot, '-SyncAction', 'merge', '-Scope', 'product', '-ProductCommit', ('a' * 40), '-Approve')
Write-Check -Condition ($MergeUnborn.ExitCode -eq 4 -and $MergeUnborn.Output -match 'Merge preflight refused the workspace mapping' -and $MergeUnborn.Output -match 'Could not resolve HEAD') -Message "merge refuses an unresolved/unborn HEAD: $($MergeUnborn.Output)"

Write-Host ''
Write-Host 'Test: product-only merge' -ForegroundColor Cyan
$MergeProductFixture = New-SyncCommitFixture -Name 'sync-merge-product'
$MergeProductSource = New-SyncMergeBranchCommit -RepositoryPath $MergeProductFixture.Root -BranchName 'merge-product-source' -RelativePath 'feature-product.txt' -Content ('feature product' + [Environment]::NewLine) -Message 'Feature product source'
Set-SyncCommitProductChange -Fixture $MergeProductFixture -Content 'product merge checkpoint'
$MergeProductCheckpointResult = Invoke-DevKit -Arguments @('sync', '-Path', $MergeProductFixture.Root, '-SyncAction', 'commit', '-Message', 'Product merge checkpoint', '-Approve')
if ($MergeProductCheckpointResult.ExitCode -ne 0) { throw "Product merge checkpoint failed: $($MergeProductCheckpointResult.Output)" }
$MergeProductOldHead = Get-SyncCommitHead -RepositoryPath $MergeProductFixture.Root
$MergeProductOldPrivate = Get-SyncCommitHead -RepositoryPath $MergeProductFixture.Repo
$MergeProductOldCheckpoint = Get-SyncCommitRef -RepositoryPath $MergeProductFixture.Repo -Ref 'refs/devkit-sync/state'
$MergeProductPrivateIndexHash = Get-DevKitFileHash -Path (Get-SyncMergeIndexPath -RepositoryPath $MergeProductFixture.Repo)
$MergeProductResult = Invoke-DevKit -Arguments @('sync', '-Path', $MergeProductFixture.Root, '-SyncAction', 'merge', '-Scope', 'product', '-ProductCommit', $MergeProductSource, '-Approve')
Write-Check -Condition ($MergeProductResult.ExitCode -eq 0 -and $MergeProductResult.Output -match 'Merge completed\.') -Message "product merge succeeds: $($MergeProductResult.Output)"
$MergeProductNewHead = Get-SyncCommitHead -RepositoryPath $MergeProductFixture.Root
$MergeProductMetadata = Get-SyncCommitRef -RepositoryPath $MergeProductFixture.Repo -Ref 'refs/devkit-sync/state'
Write-Check -Condition ($MergeProductNewHead -ne $MergeProductOldHead -and $MergeProductResult.Output -match ('  product  ' + [regex]::Escape($MergeProductFixture.ProductBranch) + '  ' + [regex]::Escape($MergeProductOldHead) + ' -> ' + [regex]::Escape($MergeProductNewHead))) -Message 'product merge reports the branch transition from old to new head'
Write-Check -Condition ($MergeProductResult.Output -match ('Metadata: ' + [regex]::Escape($MergeProductMetadata)) -and $MergeProductResult.Output -match 'State: paired') -Message 'product merge reports metadata and paired state'
Write-Check -Condition ((Get-SyncCommitBranch -RepositoryPath $MergeProductFixture.Root) -eq $MergeProductFixture.ProductBranch -and [string]::IsNullOrWhiteSpace((Get-SyncCommitStatus -RepositoryPath $MergeProductFixture.Root)) -and (Get-SyncMergeFileText -Path (Join-Path $MergeProductFixture.Root 'feature-product.txt')) -match 'feature product') -Message 'product merge keeps the branch, adds the feature file and leaves the worktree clean'
$MergeProductMergeParent = Invoke-TestGit -RepositoryPath $MergeProductFixture.Root -Arguments @('rev-parse', 'HEAD^2')
Write-Check -Condition ($MergeProductMergeParent.ExitCode -eq 0 -and ([string]$MergeProductMergeParent.Output | Select-Object -Last 1).Trim() -eq $MergeProductSource) -Message 'product merge creates a merge commit from the approved source'
Write-Check -Condition ((Get-SyncCommitHead -RepositoryPath $MergeProductFixture.Repo) -eq $MergeProductOldPrivate -and (Get-DevKitFileHash -Path (Get-SyncMergeIndexPath -RepositoryPath $MergeProductFixture.Repo)) -eq $MergeProductPrivateIndexHash -and [string]::IsNullOrWhiteSpace((Get-SyncCommitStatus -RepositoryPath $MergeProductFixture.Repo))) -Message 'product-only merge leaves the private repository unchanged'
$MergeProductCheckpoint = Get-SyncCommitCheckpoint -RepositoryPath $MergeProductFixture.Repo
Write-Check -Condition ($MergeProductCheckpoint.schema -eq 1 -and $MergeProductCheckpoint.operation -eq 'merge' -and [string]$MergeProductCheckpoint.scope -eq 'product' -and [string]$MergeProductCheckpoint.target -eq $MergeProductSource) -Message 'product merge metadata records operation, scope and target'
Write-Check -Condition ([string]$MergeProductCheckpoint.parent -eq $MergeProductOldCheckpoint -and $null -eq $MergeProductCheckpoint.PSObject.Properties['commits']) -Message 'product merge metadata appends to the previous checkpoint without a commits list'
$MergeProductAffected = @($MergeProductCheckpoint.affected)
Write-Check -Condition ($MergeProductAffected.Count -eq 1 -and [string]$MergeProductAffected[0].id -eq 'product' -and [string]$MergeProductAffected[0].previous -eq $MergeProductOldHead -and [string]$MergeProductAffected[0].head -eq $MergeProductNewHead -and [string]$MergeProductAffected[0].source -eq $MergeProductSource) -Message 'product merge metadata records the affected product transition'
Write-Check -Condition ([string]$MergeProductCheckpoint.product.branch -eq $MergeProductFixture.ProductBranch -and [string]$MergeProductCheckpoint.product.head -eq $MergeProductNewHead -and [string]$MergeProductCheckpoint.devkit.head -eq $MergeProductOldPrivate) -Message 'product merge metadata records the new product head and unchanged devkit head'
Write-Check -Condition (@(Get-SyncMergeTransient -Fixture $MergeProductFixture).Count -eq 0 -and @(Get-SyncMergeBackups -Fixture $MergeProductFixture).Count -eq 0 -and @(Get-SyncMergeSyncFiles -Fixture $MergeProductFixture).Count -eq 0) -Message 'product merge removes transient state, backups and the operation lock'
$MergeProductStatus = Invoke-DevKit -Arguments @('sync', '-Path', $MergeProductFixture.Root, '-SyncAction', 'status')
Write-Check -Condition ($MergeProductStatus.ExitCode -eq 0 -and $MergeProductStatus.Output -match 'State: paired') -Message "product merge finishes paired: $($MergeProductStatus.Output)"

Write-Host ''
Write-Host 'Test: product-only cherry-pick with uppercase commit' -ForegroundColor Cyan
$MergePickFixture = New-SyncCommitFixture -Name 'sync-merge-product-pick'
$MergePickSource = New-SyncMergeBranchCommit -RepositoryPath $MergePickFixture.Root -BranchName 'pick-product-source' -RelativePath 'feature-pick.txt' -Content ('feature pick' + [Environment]::NewLine) -Message 'Feature pick source'
Set-SyncCommitProductChange -Fixture $MergePickFixture -Content 'product pick checkpoint'
$MergePickCheckpointResult = Invoke-DevKit -Arguments @('sync', '-Path', $MergePickFixture.Root, '-SyncAction', 'commit', '-Message', 'Product pick checkpoint', '-Approve')
if ($MergePickCheckpointResult.ExitCode -ne 0) { throw "Product pick checkpoint failed: $($MergePickCheckpointResult.Output)" }
$MergePickOldHead = Get-SyncCommitHead -RepositoryPath $MergePickFixture.Root
$MergePickOldPrivate = Get-SyncCommitHead -RepositoryPath $MergePickFixture.Repo
$MergePickOldCheckpoint = Get-SyncCommitRef -RepositoryPath $MergePickFixture.Repo -Ref 'refs/devkit-sync/state'
$MergePickResult = Invoke-DevKit -Arguments @('sync', '-Path', $MergePickFixture.Root, '-SyncAction', 'cherry-pick', '-Scope', 'product', '-ProductCommit', $MergePickSource.ToUpperInvariant(), '-Approve')
Write-Check -Condition ($MergePickResult.ExitCode -eq 0 -and $MergePickResult.Output -match 'Cherry-pick completed\.') -Message "product cherry-pick succeeds: $($MergePickResult.Output)"
$MergePickNewHead = Get-SyncCommitHead -RepositoryPath $MergePickFixture.Root
$MergePickMetadata = Get-SyncCommitRef -RepositoryPath $MergePickFixture.Repo -Ref 'refs/devkit-sync/state'
Write-Check -Condition ($MergePickNewHead -ne $MergePickOldHead -and $MergePickResult.Output -match ('  product  ' + [regex]::Escape($MergePickFixture.ProductBranch) + '  ' + [regex]::Escape($MergePickOldHead) + ' -> ' + [regex]::Escape($MergePickNewHead)) -and $MergePickResult.Output -match 'State: paired') -Message 'product cherry-pick reports transition and paired state'
Write-Check -Condition ((Get-SyncMergeFileText -Path (Join-Path $MergePickFixture.Root 'feature-pick.txt')) -match 'feature pick' -and [string]::IsNullOrWhiteSpace((Get-SyncCommitStatus -RepositoryPath $MergePickFixture.Root)) -and @(Get-SyncMergeMarkers -RepositoryPath $MergePickFixture.Root).Count -eq 0) -Message 'product cherry-pick applies the source cleanly with no in-progress state'
$MergePickParent = Invoke-TestGit -RepositoryPath $MergePickFixture.Root -Arguments @('rev-parse', 'HEAD^1')
Write-Check -Condition ($MergePickParent.ExitCode -eq 0 -and ([string]$MergePickParent.Output | Select-Object -Last 1).Trim() -eq $MergePickOldHead) -Message 'cherry-pick creates a single-parent commit on the previous head'
$MergePickCheckpoint = Get-SyncCommitCheckpoint -RepositoryPath $MergePickFixture.Repo
$MergePickAffected = @($MergePickCheckpoint.affected)
Write-Check -Condition ($MergePickCheckpoint.operation -eq 'cherry-pick' -and [string]$MergePickCheckpoint.scope -eq 'product' -and [string]$MergePickCheckpoint.target -eq $MergePickSource -and [string]$MergePickCheckpoint.parent -eq $MergePickOldCheckpoint) -Message 'product cherry-pick metadata records normalized target and operation'
Write-Check -Condition ($MergePickAffected.Count -eq 1 -and [string]$MergePickAffected[0].id -eq 'product' -and [string]$MergePickAffected[0].previous -eq $MergePickOldHead -and [string]$MergePickAffected[0].head -eq $MergePickNewHead -and [string]$MergePickAffected[0].source -eq $MergePickSource) -Message 'product cherry-pick metadata records affected product and lowercase source'
Write-Check -Condition ((Get-SyncCommitHead -RepositoryPath $MergePickFixture.Repo) -eq $MergePickOldPrivate -and @(Get-SyncMergeTransient -Fixture $MergePickFixture).Count -eq 0 -and @(Get-SyncMergeBackups -Fixture $MergePickFixture).Count -eq 0 -and @(Get-SyncMergeSyncFiles -Fixture $MergePickFixture).Count -eq 0) -Message 'product cherry-pick leaves devkit unchanged and removes transient state'

Write-Host ''
Write-Host 'Test: devkit-only merge' -ForegroundColor Cyan
$MergeDevkitFixture = New-SyncCommitFixture -Name 'sync-merge-devkit'
$MergeDevkitSource = New-SyncMergeBranchCommit -RepositoryPath $MergeDevkitFixture.Repo -BranchName 'merge-devkit-source' -RelativePath 'profile/devkit-merge.md' -Content ('devkit merge' + [Environment]::NewLine) -Message 'Devkit merge source'
Set-SyncCommitPrivateChange -Fixture $MergeDevkitFixture -Content 'private merge checkpoint marker'
$MergeDevkitCheckpointResult = Invoke-DevKit -Arguments @('sync', '-Path', $MergeDevkitFixture.Root, '-SyncAction', 'commit', '-Message', 'Devkit merge checkpoint', '-Approve')
if ($MergeDevkitCheckpointResult.ExitCode -ne 0) { throw "Devkit merge checkpoint failed: $($MergeDevkitCheckpointResult.Output)" }
$MergeDevkitOldHead = Get-SyncCommitHead -RepositoryPath $MergeDevkitFixture.Repo
$MergeDevkitOldProduct = Get-SyncCommitHead -RepositoryPath $MergeDevkitFixture.Root
$MergeDevkitOldCheckpoint = Get-SyncCommitRef -RepositoryPath $MergeDevkitFixture.Repo -Ref 'refs/devkit-sync/state'
$MergeDevkitProductIndexHash = Get-DevKitFileHash -Path (Get-SyncMergeIndexPath -RepositoryPath $MergeDevkitFixture.Root)
$MergeDevkitResult = Invoke-DevKit -Arguments @('sync', '-Path', $MergeDevkitFixture.Root, '-SyncAction', 'merge', '-Scope', 'devkit', '-DevkitCommit', $MergeDevkitSource, '-Approve')
Write-Check -Condition ($MergeDevkitResult.ExitCode -eq 0 -and $MergeDevkitResult.Output -match 'Merge completed\.') -Message "devkit merge succeeds: $($MergeDevkitResult.Output)"
$MergeDevkitNewHead = Get-SyncCommitHead -RepositoryPath $MergeDevkitFixture.Repo
$MergeDevkitMetadataRef = Get-SyncCommitRef -RepositoryPath $MergeDevkitFixture.Repo -Ref 'refs/devkit-sync/state'
Write-Check -Condition ($MergeDevkitNewHead -ne $MergeDevkitOldHead -and $MergeDevkitResult.Output -match ('  devkit  ' + [regex]::Escape($MergeDevkitFixture.PrivateBranch) + '  ' + [regex]::Escape($MergeDevkitOldHead) + ' -> ' + [regex]::Escape($MergeDevkitNewHead)) -and $MergeDevkitResult.Output -match 'State: paired') -Message 'devkit merge reports transition and paired state'
Write-Check -Condition ((Get-SyncMergeFileText -Path (Join-Path $MergeDevkitFixture.Repo 'profile/devkit-merge.md')) -match 'devkit merge' -and [string]::IsNullOrWhiteSpace((Get-SyncCommitStatus -RepositoryPath $MergeDevkitFixture.Repo))) -Message 'devkit merge applies the source and leaves the worktree clean'
Write-Check -Condition ((Get-SyncCommitHead -RepositoryPath $MergeDevkitFixture.Root) -eq $MergeDevkitOldProduct -and (Get-DevKitFileHash -Path (Get-SyncMergeIndexPath -RepositoryPath $MergeDevkitFixture.Root)) -eq $MergeDevkitProductIndexHash -and [string]::IsNullOrWhiteSpace((Get-SyncCommitStatus -RepositoryPath $MergeDevkitFixture.Root))) -Message 'devkit-only merge leaves the product repository unchanged'
$MergeDevkitCheckpoint = Get-SyncCommitCheckpoint -RepositoryPath $MergeDevkitFixture.Repo
$MergeDevkitAffected = @($MergeDevkitCheckpoint.affected)
Write-Check -Condition ($MergeDevkitCheckpoint.operation -eq 'merge' -and [string]$MergeDevkitCheckpoint.scope -eq 'devkit' -and [string]$MergeDevkitCheckpoint.target -eq $MergeDevkitSource -and [string]$MergeDevkitCheckpoint.parent -eq $MergeDevkitOldCheckpoint) -Message 'devkit merge metadata records operation, scope and target'
Write-Check -Condition ($MergeDevkitAffected.Count -eq 1 -and [string]$MergeDevkitAffected[0].id -eq 'devkit' -and [string]$MergeDevkitAffected[0].previous -eq $MergeDevkitOldHead -and [string]$MergeDevkitAffected[0].head -eq $MergeDevkitNewHead -and [string]$MergeDevkitAffected[0].source -eq $MergeDevkitSource) -Message 'devkit merge metadata records the affected devkit transition'
Write-Check -Condition ([string]$MergeDevkitCheckpoint.devkit.head -eq $MergeDevkitNewHead -and [string]$MergeDevkitCheckpoint.product.head -eq $MergeDevkitOldProduct -and $MergeDevkitResult.Output -match ('Metadata: ' + [regex]::Escape($MergeDevkitMetadataRef))) -Message 'devkit merge metadata records the new devkit head and unchanged product head'
Write-Check -Condition (@(Get-SyncMergeTransient -Fixture $MergeDevkitFixture).Count -eq 0 -and @(Get-SyncMergeBackups -Fixture $MergeDevkitFixture).Count -eq 0 -and @(Get-SyncMergeSyncFiles -Fixture $MergeDevkitFixture).Count -eq 0) -Message 'devkit merge removes transient state, backups and the operation lock'

Write-Host ''
Write-Host 'Test: devkit-only cherry-pick' -ForegroundColor Cyan
$MergeDevkitPickFixture = New-SyncCommitFixture -Name 'sync-merge-devkit-pick'
$MergeDevkitPickSource = New-SyncMergeBranchCommit -RepositoryPath $MergeDevkitPickFixture.Repo -BranchName 'pick-devkit-source' -RelativePath 'profile/devkit-pick.md' -Content ('devkit pick' + [Environment]::NewLine) -Message 'Devkit pick source'
Set-SyncCommitPrivateChange -Fixture $MergeDevkitPickFixture -Content 'private pick checkpoint marker'
$MergeDevkitPickCheckpointResult = Invoke-DevKit -Arguments @('sync', '-Path', $MergeDevkitPickFixture.Root, '-SyncAction', 'commit', '-Message', 'Devkit pick checkpoint', '-Approve')
if ($MergeDevkitPickCheckpointResult.ExitCode -ne 0) { throw "Devkit pick checkpoint failed: $($MergeDevkitPickCheckpointResult.Output)" }
$MergeDevkitPickOldHead = Get-SyncCommitHead -RepositoryPath $MergeDevkitPickFixture.Repo
$MergeDevkitPickOldProduct = Get-SyncCommitHead -RepositoryPath $MergeDevkitPickFixture.Root
$MergeDevkitPickOldCheckpoint = Get-SyncCommitRef -RepositoryPath $MergeDevkitPickFixture.Repo -Ref 'refs/devkit-sync/state'
$MergeDevkitPickResult = Invoke-DevKit -Arguments @('sync', '-Path', $MergeDevkitPickFixture.Root, '-SyncAction', 'cherry-pick', '-Scope', 'devkit', '-DevkitCommit', $MergeDevkitPickSource, '-Approve')
Write-Check -Condition ($MergeDevkitPickResult.ExitCode -eq 0 -and $MergeDevkitPickResult.Output -match 'Cherry-pick completed\.' -and $MergeDevkitPickResult.Output -match 'State: paired') -Message "devkit cherry-pick succeeds: $($MergeDevkitPickResult.Output)"
$MergeDevkitPickNewHead = Get-SyncCommitHead -RepositoryPath $MergeDevkitPickFixture.Repo
$MergeDevkitPickCheckpoint = Get-SyncCommitCheckpoint -RepositoryPath $MergeDevkitPickFixture.Repo
$MergeDevkitPickAffected = @($MergeDevkitPickCheckpoint.affected)
Write-Check -Condition ($MergeDevkitPickNewHead -ne $MergeDevkitPickOldHead -and (Get-SyncMergeFileText -Path (Join-Path $MergeDevkitPickFixture.Repo 'profile/devkit-pick.md')) -match 'devkit pick' -and [string]::IsNullOrWhiteSpace((Get-SyncCommitStatus -RepositoryPath $MergeDevkitPickFixture.Repo)) -and @(Get-SyncMergeMarkers -RepositoryPath $MergeDevkitPickFixture.Repo).Count -eq 0) -Message 'devkit cherry-pick applies source cleanly with no in-progress state'
Write-Check -Condition ($MergeDevkitPickCheckpoint.operation -eq 'cherry-pick' -and [string]$MergeDevkitPickCheckpoint.scope -eq 'devkit' -and [string]$MergeDevkitPickCheckpoint.target -eq $MergeDevkitPickSource -and [string]$MergeDevkitPickCheckpoint.parent -eq $MergeDevkitPickOldCheckpoint) -Message 'devkit cherry-pick metadata records operation, scope and target'
Write-Check -Condition ($MergeDevkitPickAffected.Count -eq 1 -and [string]$MergeDevkitPickAffected[0].id -eq 'devkit' -and [string]$MergeDevkitPickAffected[0].previous -eq $MergeDevkitPickOldHead -and [string]$MergeDevkitPickAffected[0].head -eq $MergeDevkitPickNewHead -and [string]$MergeDevkitPickAffected[0].source -eq $MergeDevkitPickSource) -Message 'devkit cherry-pick metadata records the affected devkit transition'
Write-Check -Condition ((Get-SyncCommitHead -RepositoryPath $MergeDevkitPickFixture.Root) -eq $MergeDevkitPickOldProduct -and @(Get-SyncMergeTransient -Fixture $MergeDevkitPickFixture).Count -eq 0 -and @(Get-SyncMergeBackups -Fixture $MergeDevkitPickFixture).Count -eq 0 -and @(Get-SyncMergeSyncFiles -Fixture $MergeDevkitPickFixture).Count -eq 0) -Message 'devkit cherry-pick leaves product unchanged and removes transient state'

Write-Host ''
Write-Host 'Test: workspace merge with configured child' -ForegroundColor Cyan
$MergeWorkspaceFixture = New-SyncMergeChildFixture -Name 'sync-merge-workspace'
$MergeWorkspaceChildSource = New-SyncMergeBranchCommit -RepositoryPath $MergeWorkspaceFixture.Child -BranchName 'merge-child-source' -RelativePath 'child-feature.txt' -Content ('child feature' + [Environment]::NewLine) -Message 'Child workspace source'
$MergeWorkspaceProductSource = New-SyncMergeBranchCommit -RepositoryPath $MergeWorkspaceFixture.Root -BranchName 'merge-product-source' -RelativePath 'product-feature.txt' -Content ('product feature' + [Environment]::NewLine) -Message 'Product workspace source'
$MergeWorkspaceDevkitSource = New-SyncMergeBranchCommit -RepositoryPath $MergeWorkspaceFixture.Repo -BranchName 'merge-devkit-source' -RelativePath 'profile/devkit-feature.md' -Content ('devkit feature' + [Environment]::NewLine) -Message 'Devkit workspace source'
Write-DevKitTextFile -Path $MergeWorkspaceFixture.ChildFile -Content ('child v2 checkpoint' + [Environment]::NewLine)
$null = Invoke-TestGit -RepositoryPath $MergeWorkspaceFixture.Child -Arguments @('add', '--', 'child.txt')
Set-SyncCommitProductChange -Fixture $MergeWorkspaceFixture -Content 'product workspace checkpoint'
Set-SyncCommitPrivateChange -Fixture $MergeWorkspaceFixture -Content 'private workspace checkpoint marker'
$MergeWorkspaceCheckpointResult = Invoke-DevKit -Arguments @('sync', '-Path', $MergeWorkspaceFixture.Root, '-SyncAction', 'commit', '-Message', 'Workspace merge checkpoint', '-Approve')
if ($MergeWorkspaceCheckpointResult.ExitCode -ne 0) { throw "Workspace merge checkpoint failed: $($MergeWorkspaceCheckpointResult.Output)" }
$MergeWorkspaceOldChild = Get-SyncCommitHead -RepositoryPath $MergeWorkspaceFixture.Child
$MergeWorkspaceOldProduct = Get-SyncCommitHead -RepositoryPath $MergeWorkspaceFixture.Root
$MergeWorkspaceOldDevkit = Get-SyncCommitHead -RepositoryPath $MergeWorkspaceFixture.Repo
$MergeWorkspaceOldCheckpoint = Get-SyncCommitRef -RepositoryPath $MergeWorkspaceFixture.Repo -Ref 'refs/devkit-sync/state'
$MergeWorkspaceCheckpointContent = Get-SyncCommitCheckpoint -RepositoryPath $MergeWorkspaceFixture.Repo
Write-Check -Condition (@($MergeWorkspaceCheckpointContent.commits).Count -eq 3 -and (@($MergeWorkspaceCheckpointContent.commits) | ForEach-Object { [string]$_.id }) -join ',' -eq 'child,product,devkit') -Message 'workspace checkpoint records child, product and devkit linkage'
$MergeWorkspaceResult = Invoke-DevKit -Arguments @('sync', '-Path', $MergeWorkspaceFixture.Root, '-SyncAction', 'merge', '-Scope', 'workspace', '-ProductCommit', $MergeWorkspaceProductSource, '-DevkitCommit', $MergeWorkspaceDevkitSource, '-ChildCommit', ('child=' + $MergeWorkspaceChildSource), '-Approve')
Write-Check -Condition ($MergeWorkspaceResult.ExitCode -eq 0 -and $MergeWorkspaceResult.Output -match 'Merge completed\.' -and $MergeWorkspaceResult.Output -match 'State: paired') -Message "workspace merge succeeds: $($MergeWorkspaceResult.Output)"
$MergeWorkspaceNewChild = Get-SyncCommitHead -RepositoryPath $MergeWorkspaceFixture.Child
$MergeWorkspaceNewProduct = Get-SyncCommitHead -RepositoryPath $MergeWorkspaceFixture.Root
$MergeWorkspaceNewDevkit = Get-SyncCommitHead -RepositoryPath $MergeWorkspaceFixture.Repo
$MergeWorkspaceChildLine = [regex]::Match([string]$MergeWorkspaceResult.Output, ('  child  ' + [regex]::Escape($MergeWorkspaceFixture.ChildBranch) + '  ' + [regex]::Escape($MergeWorkspaceOldChild) + ' -> ' + [regex]::Escape($MergeWorkspaceNewChild)))
$MergeWorkspaceProductLine = [regex]::Match([string]$MergeWorkspaceResult.Output, ('  product  ' + [regex]::Escape($MergeWorkspaceFixture.ProductBranch) + '  ' + [regex]::Escape($MergeWorkspaceOldProduct) + ' -> ' + [regex]::Escape($MergeWorkspaceNewProduct)))
$MergeWorkspaceDevkitLine = [regex]::Match([string]$MergeWorkspaceResult.Output, ('  devkit  ' + [regex]::Escape($MergeWorkspaceFixture.PrivateBranch) + '  ' + [regex]::Escape($MergeWorkspaceOldDevkit) + ' -> ' + [regex]::Escape($MergeWorkspaceNewDevkit)))
Write-Check -Condition ($MergeWorkspaceChildLine.Success -and $MergeWorkspaceProductLine.Success -and $MergeWorkspaceDevkitLine.Success -and $MergeWorkspaceChildLine.Index -lt $MergeWorkspaceProductLine.Index -and $MergeWorkspaceProductLine.Index -lt $MergeWorkspaceDevkitLine.Index) -Message 'workspace merge reports child, product and devkit in apply order'
Write-Check -Condition ($MergeWorkspaceNewChild -ne $MergeWorkspaceOldChild -and $MergeWorkspaceNewProduct -ne $MergeWorkspaceOldProduct -and $MergeWorkspaceNewDevkit -ne $MergeWorkspaceOldDevkit) -Message 'workspace merge advances all three affected repositories'
Write-Check -Condition ((Get-SyncMergeFileText -Path (Join-Path $MergeWorkspaceFixture.Child 'child-feature.txt')) -match 'child feature' -and (Get-SyncMergeFileText -Path (Join-Path $MergeWorkspaceFixture.Root 'product-feature.txt')) -match 'product feature' -and (Get-SyncMergeFileText -Path (Join-Path $MergeWorkspaceFixture.Repo 'profile/devkit-feature.md')) -match 'devkit feature') -Message 'workspace merge applies every approved source file'
Write-Check -Condition ([string]::IsNullOrWhiteSpace((Get-SyncMergeTrackedStatus -RepositoryPath $MergeWorkspaceFixture.Child)) -and [string]::IsNullOrWhiteSpace((Get-SyncMergeTrackedStatus -RepositoryPath $MergeWorkspaceFixture.Root)) -and [string]::IsNullOrWhiteSpace((Get-SyncMergeTrackedStatus -RepositoryPath $MergeWorkspaceFixture.Repo))) -Message 'workspace merge leaves every repository worktree clean'
$MergeWorkspaceMetadata = Get-SyncCommitCheckpoint -RepositoryPath $MergeWorkspaceFixture.Repo
$MergeWorkspaceAffected = @($MergeWorkspaceMetadata.affected)
$MergeWorkspaceTarget = 'child=' + $MergeWorkspaceChildSource + ',product=' + $MergeWorkspaceProductSource + ',devkit=' + $MergeWorkspaceDevkitSource
Write-Check -Condition ($MergeWorkspaceMetadata.operation -eq 'merge' -and [string]$MergeWorkspaceMetadata.scope -eq 'workspace' -and [string]$MergeWorkspaceMetadata.target -eq $MergeWorkspaceTarget -and [string]$MergeWorkspaceMetadata.parent -eq $MergeWorkspaceOldCheckpoint) -Message 'workspace merge metadata records operation, scope and ordered target'
Write-Check -Condition ($MergeWorkspaceAffected.Count -eq 3 -and [string]$MergeWorkspaceAffected[0].id -eq 'child' -and [string]$MergeWorkspaceAffected[1].id -eq 'product' -and [string]$MergeWorkspaceAffected[2].id -eq 'devkit') -Message 'workspace merge metadata records affected repositories in apply order'
Write-Check -Condition ([string]$MergeWorkspaceAffected[0].previous -eq $MergeWorkspaceOldChild -and [string]$MergeWorkspaceAffected[0].head -eq $MergeWorkspaceNewChild -and [string]$MergeWorkspaceAffected[0].source -eq $MergeWorkspaceChildSource -and [string]$MergeWorkspaceAffected[1].previous -eq $MergeWorkspaceOldProduct -and [string]$MergeWorkspaceAffected[1].head -eq $MergeWorkspaceNewProduct -and [string]$MergeWorkspaceAffected[1].source -eq $MergeWorkspaceProductSource -and [string]$MergeWorkspaceAffected[2].previous -eq $MergeWorkspaceOldDevkit -and [string]$MergeWorkspaceAffected[2].head -eq $MergeWorkspaceNewDevkit -and [string]$MergeWorkspaceAffected[2].source -eq $MergeWorkspaceDevkitSource) -Message 'workspace merge metadata records every previous, head and source value'
$MergeWorkspaceChildMetadata = @($MergeWorkspaceMetadata.repositories)[0]
Write-Check -Condition ([string]$MergeWorkspaceChildMetadata.id -eq 'child' -and [string]$MergeWorkspaceChildMetadata.branch -eq $MergeWorkspaceFixture.ChildBranch -and [string]$MergeWorkspaceChildMetadata.head -eq $MergeWorkspaceNewChild -and [string]::IsNullOrWhiteSpace([string]$MergeWorkspaceChildMetadata.pin)) -Message 'workspace merge metadata records the child branch and head without a pin'
Write-Check -Condition (@(Get-SyncMergeTransient -Fixture $MergeWorkspaceFixture).Count -eq 0 -and @(Get-SyncMergeBackups -Fixture $MergeWorkspaceFixture).Count -eq 0 -and @(Get-SyncMergeSyncFiles -Fixture $MergeWorkspaceFixture).Count -eq 0) -Message 'workspace merge removes transient state, backups and the operation lock'

Write-Host ''
Write-Host 'Test: workspace cherry-pick for product and devkit' -ForegroundColor Cyan
$MergeWorkspacePickFixture = New-SyncCommitFixture -Name 'sync-merge-workspace-pick'
$MergeWorkspacePickProductSource = New-SyncMergeBranchCommit -RepositoryPath $MergeWorkspacePickFixture.Root -BranchName 'pick-workspace-product' -RelativePath 'pick-product.txt' -Content ('pick product' + [Environment]::NewLine) -Message 'Workspace product pick source'
$MergeWorkspacePickDevkitSource = New-SyncMergeBranchCommit -RepositoryPath $MergeWorkspacePickFixture.Repo -BranchName 'pick-workspace-devkit' -RelativePath 'profile/pick-devkit.md' -Content ('pick devkit' + [Environment]::NewLine) -Message 'Workspace devkit pick source'
Set-SyncCommitProductChange -Fixture $MergeWorkspacePickFixture -Content 'workspace pick product checkpoint'
Set-SyncCommitPrivateChange -Fixture $MergeWorkspacePickFixture -Content 'workspace pick private checkpoint'
$MergeWorkspacePickCheckpointResult = Invoke-DevKit -Arguments @('sync', '-Path', $MergeWorkspacePickFixture.Root, '-SyncAction', 'commit', '-Message', 'Workspace pick checkpoint', '-Approve')
if ($MergeWorkspacePickCheckpointResult.ExitCode -ne 0) { throw "Workspace pick checkpoint failed: $($MergeWorkspacePickCheckpointResult.Output)" }
$MergeWorkspacePickOldProduct = Get-SyncCommitHead -RepositoryPath $MergeWorkspacePickFixture.Root
$MergeWorkspacePickOldDevkit = Get-SyncCommitHead -RepositoryPath $MergeWorkspacePickFixture.Repo
$MergeWorkspacePickOldCheckpoint = Get-SyncCommitRef -RepositoryPath $MergeWorkspacePickFixture.Repo -Ref 'refs/devkit-sync/state'
$MergeWorkspacePickResult = Invoke-DevKit -Arguments @('sync', '-Path', $MergeWorkspacePickFixture.Root, '-SyncAction', 'cherry-pick', '-Scope', 'workspace', '-ProductCommit', $MergeWorkspacePickProductSource, '-DevkitCommit', $MergeWorkspacePickDevkitSource, '-Approve')
Write-Check -Condition ($MergeWorkspacePickResult.ExitCode -eq 0 -and $MergeWorkspacePickResult.Output -match 'Cherry-pick completed\.' -and $MergeWorkspacePickResult.Output -match 'State: paired') -Message "workspace cherry-pick succeeds: $($MergeWorkspacePickResult.Output)"
$MergeWorkspacePickNewProduct = Get-SyncCommitHead -RepositoryPath $MergeWorkspacePickFixture.Root
$MergeWorkspacePickNewDevkit = Get-SyncCommitHead -RepositoryPath $MergeWorkspacePickFixture.Repo
$MergeWorkspacePickProductLine = [regex]::Match([string]$MergeWorkspacePickResult.Output, ('  product  ' + [regex]::Escape($MergeWorkspacePickFixture.ProductBranch) + '  ' + [regex]::Escape($MergeWorkspacePickOldProduct) + ' -> ' + [regex]::Escape($MergeWorkspacePickNewProduct)))
$MergeWorkspacePickDevkitLine = [regex]::Match([string]$MergeWorkspacePickResult.Output, ('  devkit  ' + [regex]::Escape($MergeWorkspacePickFixture.PrivateBranch) + '  ' + [regex]::Escape($MergeWorkspacePickOldDevkit) + ' -> ' + [regex]::Escape($MergeWorkspacePickNewDevkit)))
Write-Check -Condition ($MergeWorkspacePickProductLine.Success -and $MergeWorkspacePickDevkitLine.Success -and $MergeWorkspacePickProductLine.Index -lt $MergeWorkspacePickDevkitLine.Index) -Message 'workspace cherry-pick reports product before devkit'
$MergeWorkspacePickMetadata = Get-SyncCommitCheckpoint -RepositoryPath $MergeWorkspacePickFixture.Repo
$MergeWorkspacePickAffected = @($MergeWorkspacePickMetadata.affected)
$MergeWorkspacePickTarget = 'product=' + $MergeWorkspacePickProductSource + ',devkit=' + $MergeWorkspacePickDevkitSource
Write-Check -Condition ($MergeWorkspacePickMetadata.operation -eq 'cherry-pick' -and [string]$MergeWorkspacePickMetadata.scope -eq 'workspace' -and [string]$MergeWorkspacePickMetadata.target -eq $MergeWorkspacePickTarget -and [string]$MergeWorkspacePickMetadata.parent -eq $MergeWorkspacePickOldCheckpoint) -Message 'workspace cherry-pick metadata records operation, scope and target'
Write-Check -Condition ($MergeWorkspacePickAffected.Count -eq 2 -and [string]$MergeWorkspacePickAffected[0].id -eq 'product' -and [string]$MergeWorkspacePickAffected[1].id -eq 'devkit' -and [string]$MergeWorkspacePickAffected[0].previous -eq $MergeWorkspacePickOldProduct -and [string]$MergeWorkspacePickAffected[0].head -eq $MergeWorkspacePickNewProduct -and [string]$MergeWorkspacePickAffected[0].source -eq $MergeWorkspacePickProductSource -and [string]$MergeWorkspacePickAffected[1].previous -eq $MergeWorkspacePickOldDevkit -and [string]$MergeWorkspacePickAffected[1].head -eq $MergeWorkspacePickNewDevkit -and [string]$MergeWorkspacePickAffected[1].source -eq $MergeWorkspacePickDevkitSource) -Message 'workspace cherry-pick metadata records both affected transitions'
Write-Check -Condition ([string]::IsNullOrWhiteSpace((Get-SyncCommitStatus -RepositoryPath $MergeWorkspacePickFixture.Root)) -and [string]::IsNullOrWhiteSpace((Get-SyncCommitStatus -RepositoryPath $MergeWorkspacePickFixture.Repo)) -and @(Get-SyncMergeMarkers -RepositoryPath $MergeWorkspacePickFixture.Root).Count -eq 0 -and @(Get-SyncMergeMarkers -RepositoryPath $MergeWorkspacePickFixture.Repo).Count -eq 0 -and @(Get-SyncMergeTransient -Fixture $MergeWorkspacePickFixture).Count -eq 0 -and @(Get-SyncMergeBackups -Fixture $MergeWorkspacePickFixture).Count -eq 0 -and @(Get-SyncMergeSyncFiles -Fixture $MergeWorkspacePickFixture).Count -eq 0) -Message 'workspace cherry-pick leaves clean worktrees and removes transient state'

Write-Host ''
Write-Host 'Test: workspace merge accepts submodule pin drift as final state' -ForegroundColor Cyan
$MergePinFixture = New-SyncCommitSubmoduleFixture -Name 'sync-merge-pin-drift'
$MergePinOldChild = Get-SyncCommitHead -RepositoryPath $MergePinFixture.Child
$MergePinOldProduct = Get-SyncCommitHead -RepositoryPath $MergePinFixture.Root
$MergePinOldDevkit = Get-SyncCommitHead -RepositoryPath $MergePinFixture.Repo
$MergePinTreeLine = ([string](Invoke-TestGit -RepositoryPath $MergePinFixture.Root -Arguments @('ls-tree', 'HEAD', '--', 'child')).Output | Select-Object -Last 1).Trim()
$null = Set-SyncMergeLinkage -Fixture $MergePinFixture -Ids @('child', 'product', 'devkit')
$MergePinChildSource = New-SyncMergeBranchCommit -RepositoryPath $MergePinFixture.Child -BranchName 'pin-child-source' -RelativePath 'child-feature.txt' -Content ('pin child feature' + [Environment]::NewLine) -Message 'Pin child source'
$MergePinProductSource = New-SyncMergeBranchCommit -RepositoryPath $MergePinFixture.Root -BranchName 'pin-product-source' -RelativePath 'product-feature.txt' -Content ('pin product feature' + [Environment]::NewLine) -Message 'Pin product source'
$MergePinDevkitSource = New-SyncMergeBranchCommit -RepositoryPath $MergePinFixture.Repo -BranchName 'pin-devkit-source' -RelativePath 'profile/pin-devkit.md' -Content ('pin devkit feature' + [Environment]::NewLine) -Message 'Pin devkit source'
$MergePinResult = Invoke-DevKit -Arguments @('sync', '-Path', $MergePinFixture.Root, '-SyncAction', 'merge', '-Scope', 'workspace', '-ProductCommit', $MergePinProductSource, '-DevkitCommit', $MergePinDevkitSource, '-ChildCommit', ('child=' + $MergePinChildSource), '-Approve')
Write-Check -Condition ($MergePinResult.ExitCode -eq 0 -and $MergePinResult.Output -match 'Merge completed\.' -and $MergePinResult.Output -match 'State: pin-drift') -Message "workspace merge reports pin-drift when the child moves ahead of the pin: $($MergePinResult.Output)"
$MergePinNewChild = Get-SyncCommitHead -RepositoryPath $MergePinFixture.Child
$MergePinNewProduct = Get-SyncCommitHead -RepositoryPath $MergePinFixture.Root
$MergePinNewDevkit = Get-SyncCommitHead -RepositoryPath $MergePinFixture.Repo
$MergePinTreeAfter = ([string](Invoke-TestGit -RepositoryPath $MergePinFixture.Root -Arguments @('ls-tree', 'HEAD', '--', 'child')).Output | Select-Object -Last 1).Trim()
Write-Check -Condition ($MergePinOldChild -ne $MergePinNewChild -and $MergePinOldProduct -ne $MergePinNewProduct -and $MergePinOldDevkit -ne $MergePinNewDevkit -and $MergePinTreeAfter -eq $MergePinTreeLine -and $MergePinTreeAfter -match ('^160000\s+commit\s+' + [regex]::Escape($MergePinOldChild) + '\t')) -Message 'workspace merge moves the child but preserves the existing root pin'
Write-Check -Condition ((Get-SyncCommitStatus -RepositoryPath $MergePinFixture.Root) -match 'child') -Message 'workspace merge leaves the expected gitlink drift visible in product status'
$MergePinMetadata = Get-SyncCommitCheckpoint -RepositoryPath $MergePinFixture.Repo
$MergePinAffected = @($MergePinMetadata.affected)
$MergePinChildMetadata = @($MergePinMetadata.repositories)[0]
Write-Check -Condition ($MergePinMetadata.operation -eq 'merge' -and [string]$MergePinMetadata.scope -eq 'workspace' -and $MergePinAffected.Count -eq 3 -and [string]$MergePinAffected[0].id -eq 'child' -and [string]$MergePinAffected[0].head -eq $MergePinNewChild -and [string]$MergePinChildMetadata.head -eq $MergePinNewChild -and [string]$MergePinChildMetadata.pin -eq $MergePinOldChild) -Message 'pin-drift metadata records the child head and old pin separately'
Write-Check -Condition (@(Get-SyncMergeTransient -Fixture $MergePinFixture).Count -eq 0 -and @(Get-SyncMergeBackups -Fixture $MergePinFixture).Count -eq 0 -and @(Get-SyncMergeSyncFiles -Fixture $MergePinFixture).Count -eq 0) -Message 'pin-drift merge removes transient state, backups and the operation lock'
$MergePinStatus = Invoke-DevKit -Arguments @('sync', '-Path', $MergePinFixture.Root, '-SyncAction', 'status')
Write-Check -Condition ($MergePinStatus.ExitCode -eq 0 -and $MergePinStatus.Output -match 'State: pin-drift') -Message 'pin-drift merge finishes in reported pin-drift state'

Write-Host ''
Write-Host 'Test: product merge conflict aborts and restores verified state' -ForegroundColor Cyan
$MergeConflictFixture = New-SyncCommitFixture -Name 'sync-merge-conflict-product'
$MergeConflictOriginalFile = Get-SyncMergeFileText -Path $MergeConflictFixture.ProductFile
$MergeConflictSource = New-SyncMergeBranchCommit -RepositoryPath $MergeConflictFixture.Root -BranchName 'conflict-product-source' -RelativePath 'product-file.txt' -Content ('feature conflict line' + [Environment]::NewLine) -Message 'Product conflict source'
$MergeConflictMainHead = Add-SyncMergeConflictCommit -RepositoryPath $MergeConflictFixture.Root -RelativePath 'product-file.txt' -FirstLine 'checkpoint conflict line'
$null = Set-SyncMergeLinkage -Fixture $MergeConflictFixture -Ids @('product')
$MergeConflictOldPrivate = Get-SyncCommitHead -RepositoryPath $MergeConflictFixture.Repo
$MergeConflictOldCheckpoint = Get-SyncCommitRef -RepositoryPath $MergeConflictFixture.Repo -Ref 'refs/devkit-sync/state'
$MergeConflictIndexHash = Get-DevKitFileHash -Path (Get-SyncMergeIndexPath -RepositoryPath $MergeConflictFixture.Root)
$MergeConflictPrivateIndexHash = Get-DevKitFileHash -Path (Get-SyncMergeIndexPath -RepositoryPath $MergeConflictFixture.Repo)
$MergeConflictResult = Invoke-DevKit -Arguments @('sync', '-Path', $MergeConflictFixture.Root, '-SyncAction', 'merge', '-Scope', 'product', '-ProductCommit', $MergeConflictSource, '-Approve')
Write-Check -Condition ($MergeConflictResult.ExitCode -eq 4 -and $MergeConflictResult.Output -match "Merge failed in repository 'product' for source commit") -Message "product merge conflict exits 4: $($MergeConflictResult.Output)"
Write-Check -Condition ($MergeConflictResult.Output -match 'Rollback completed\.' -and $MergeConflictResult.Output -match 'product: touched=True ref=restored index=restored worktree=restored verify=restored inProgress=none' -and $MergeConflictResult.Output -match 'Metadata: unchanged') -Message 'product conflict rollback reports verified ref, index, worktree and metadata state'
Write-Check -Condition ((Get-SyncCommitHead -RepositoryPath $MergeConflictFixture.Root) -eq $MergeConflictMainHead -and (Get-SyncCommitBranch -RepositoryPath $MergeConflictFixture.Root) -eq $MergeConflictFixture.ProductBranch -and (Get-DevKitFileHash -Path (Get-SyncMergeIndexPath -RepositoryPath $MergeConflictFixture.Root)) -eq $MergeConflictIndexHash) -Message 'product conflict rollback restores the exact head, branch and index'
$MergeConflictFileAfter = Get-SyncMergeFileText -Path $MergeConflictFixture.ProductFile
Write-Check -Condition ($MergeConflictFileAfter -match 'checkpoint conflict line' -and $MergeConflictFileAfter -notmatch '<<<<<<<|=======|>>>>>>>|feature conflict line' -and [string]::IsNullOrWhiteSpace((Get-SyncCommitStatus -RepositoryPath $MergeConflictFixture.Root)) -and @(Get-SyncMergeMarkers -RepositoryPath $MergeConflictFixture.Root).Count -eq 0) -Message 'product conflict rollback restores the pre-operation worktree without auto-resolution or markers'
Write-Check -Condition ((Get-SyncCommitHead -RepositoryPath $MergeConflictFixture.Repo) -eq $MergeConflictOldPrivate -and (Get-DevKitFileHash -Path (Get-SyncMergeIndexPath -RepositoryPath $MergeConflictFixture.Repo)) -eq $MergeConflictPrivateIndexHash -and (Get-SyncCommitRef -RepositoryPath $MergeConflictFixture.Repo -Ref 'refs/devkit-sync/state') -eq $MergeConflictOldCheckpoint) -Message 'product conflict rollback leaves the unaffected private repository and metadata unchanged'
Write-Check -Condition (@(Get-SyncMergeTransient -Fixture $MergeConflictFixture).Count -eq 0 -and @(Get-SyncMergeBackups -Fixture $MergeConflictFixture).Count -eq 0 -and @(Get-SyncMergeSyncFiles -Fixture $MergeConflictFixture).Count -eq 0) -Message 'completed product conflict rollback removes transient state, backups and the lock'

Write-Host ''
Write-Host 'Test: devkit cherry-pick conflict aborts and restores verified state' -ForegroundColor Cyan
$MergePickConflictFixture = New-SyncCommitFixture -Name 'sync-merge-conflict-pick'
$MergePickConflictSource = New-SyncMergeBranchCommit -RepositoryPath $MergePickConflictFixture.Repo -BranchName 'conflict-pick-source' -RelativePath 'profile/AGENTS.md' -Content ('# Feature conflict profile' + [Environment]::NewLine) -Message 'Private conflict pick source'
$MergePickConflictMainHead = Add-SyncMergeConflictCommit -RepositoryPath $MergePickConflictFixture.Repo -RelativePath 'profile/AGENTS.md' -FirstLine '# Checkpoint conflict profile'
$null = Set-SyncMergeLinkage -Fixture $MergePickConflictFixture -Ids @('devkit')
$MergePickConflictOldProduct = Get-SyncCommitHead -RepositoryPath $MergePickConflictFixture.Root
$MergePickConflictOldCheckpoint = Get-SyncCommitRef -RepositoryPath $MergePickConflictFixture.Repo -Ref 'refs/devkit-sync/state'
$MergePickConflictIndexHash = Get-DevKitFileHash -Path (Get-SyncMergeIndexPath -RepositoryPath $MergePickConflictFixture.Repo)
$MergePickConflictProductIndexHash = Get-DevKitFileHash -Path (Get-SyncMergeIndexPath -RepositoryPath $MergePickConflictFixture.Root)
$MergePickConflictResult = Invoke-DevKit -Arguments @('sync', '-Path', $MergePickConflictFixture.Root, '-SyncAction', 'cherry-pick', '-Scope', 'devkit', '-DevkitCommit', $MergePickConflictSource, '-Approve')
Write-Check -Condition ($MergePickConflictResult.ExitCode -eq 4 -and $MergePickConflictResult.Output -match "Cherry-pick failed in repository 'devkit' for source commit") -Message "devkit cherry-pick conflict exits 4: $($MergePickConflictResult.Output)"
Write-Check -Condition ($MergePickConflictResult.Output -match 'Rollback completed\.' -and $MergePickConflictResult.Output -match 'devkit: touched=True ref=restored index=restored worktree=restored verify=restored inProgress=none' -and $MergePickConflictResult.Output -match 'Metadata: unchanged') -Message 'devkit cherry-pick conflict rollback reports verified repository and metadata state'
Write-Check -Condition ((Get-SyncCommitHead -RepositoryPath $MergePickConflictFixture.Repo) -eq $MergePickConflictMainHead -and (Get-SyncCommitBranch -RepositoryPath $MergePickConflictFixture.Repo) -eq $MergePickConflictFixture.PrivateBranch -and (Get-DevKitFileHash -Path (Get-SyncMergeIndexPath -RepositoryPath $MergePickConflictFixture.Repo)) -eq $MergePickConflictIndexHash) -Message 'devkit cherry-pick conflict rollback restores the exact head, branch and index'
$MergePickConflictFileAfter = Get-SyncMergeFileText -Path $MergePickConflictFixture.PrivateFile
Write-Check -Condition ($MergePickConflictFileAfter -match 'Checkpoint conflict profile' -and $MergePickConflictFileAfter -notmatch '<<<<<<<|=======|>>>>>>>|Feature conflict profile' -and [string]::IsNullOrWhiteSpace((Get-SyncCommitStatus -RepositoryPath $MergePickConflictFixture.Repo)) -and @(Get-SyncMergeMarkers -RepositoryPath $MergePickConflictFixture.Repo).Count -eq 0) -Message 'devkit cherry-pick conflict rollback restores the pre-operation worktree without markers'
Write-Check -Condition ((Get-SyncCommitHead -RepositoryPath $MergePickConflictFixture.Root) -eq $MergePickConflictOldProduct -and (Get-DevKitFileHash -Path (Get-SyncMergeIndexPath -RepositoryPath $MergePickConflictFixture.Root)) -eq $MergePickConflictProductIndexHash -and (Get-SyncCommitRef -RepositoryPath $MergePickConflictFixture.Repo -Ref 'refs/devkit-sync/state') -eq $MergePickConflictOldCheckpoint) -Message 'devkit cherry-pick conflict rollback leaves product and metadata unchanged'
Write-Check -Condition (@(Get-SyncMergeTransient -Fixture $MergePickConflictFixture).Count -eq 0 -and @(Get-SyncMergeBackups -Fixture $MergePickConflictFixture).Count -eq 0 -and @(Get-SyncMergeSyncFiles -Fixture $MergePickConflictFixture).Count -eq 0) -Message 'completed cherry-pick conflict rollback removes transient state, backups and the lock'

Write-Host ''
Write-Host 'Test: workspace partial failure restores every affected repository' -ForegroundColor Cyan
$MergePartialFixture = New-SyncMergeChildFixture -Name 'sync-merge-partial'
$MergePartialChildSource = New-SyncMergeBranchCommit -RepositoryPath $MergePartialFixture.Child -BranchName 'partial-child-source' -RelativePath 'child-feature.txt' -Content ('child feature' + [Environment]::NewLine) -Message 'Partial child source'
$MergePartialProductSource = New-SyncMergeBranchCommit -RepositoryPath $MergePartialFixture.Root -BranchName 'partial-product-source' -RelativePath 'product-feature.txt' -Content ('product feature' + [Environment]::NewLine) -Message 'Partial product source'
$MergePartialDevkitSource = New-SyncMergeBranchCommit -RepositoryPath $MergePartialFixture.Repo -BranchName 'partial-devkit-source' -RelativePath 'profile/AGENTS.md' -Content ('# Feature partial conflict' + [Environment]::NewLine) -Message 'Partial devkit conflict source'
$MergePartialDevkitMain = Add-SyncMergeConflictCommit -RepositoryPath $MergePartialFixture.Repo -RelativePath 'profile/AGENTS.md' -FirstLine '# Checkpoint partial conflict'
$null = Set-SyncMergeLinkage -Fixture $MergePartialFixture -Ids @('child', 'product', 'devkit')
$MergePartialOldChild = Get-SyncCommitHead -RepositoryPath $MergePartialFixture.Child
$MergePartialOldProduct = Get-SyncCommitHead -RepositoryPath $MergePartialFixture.Root
$MergePartialOldDevkit = Get-SyncCommitHead -RepositoryPath $MergePartialFixture.Repo
$MergePartialOldCheckpoint = Get-SyncCommitRef -RepositoryPath $MergePartialFixture.Repo -Ref 'refs/devkit-sync/state'
$MergePartialChildIndexHash = Get-DevKitFileHash -Path (Get-SyncMergeIndexPath -RepositoryPath $MergePartialFixture.Child)
$MergePartialProductIndexHash = Get-DevKitFileHash -Path (Get-SyncMergeIndexPath -RepositoryPath $MergePartialFixture.Root)
$MergePartialDevkitIndexHash = Get-DevKitFileHash -Path (Get-SyncMergeIndexPath -RepositoryPath $MergePartialFixture.Repo)
$MergePartialResult = Invoke-DevKit -Arguments @('sync', '-Path', $MergePartialFixture.Root, '-SyncAction', 'merge', '-Scope', 'workspace', '-ProductCommit', $MergePartialProductSource, '-DevkitCommit', $MergePartialDevkitSource, '-ChildCommit', ('child=' + $MergePartialChildSource), '-Approve')
Write-Check -Condition ($MergePartialResult.ExitCode -eq 4 -and $MergePartialResult.Output -match "Merge failed in repository 'devkit' for source commit") -Message "workspace merge failure exits 4: $($MergePartialResult.Output)"
Write-Check -Condition ($MergePartialResult.Output -match 'Rollback completed\. Restored repositories: child, product, devkit\.' -and $MergePartialResult.Output -match 'Metadata: unchanged') -Message 'workspace partial failure rolls back all affected repositories in reverse order'
$MergePartialDetails = [regex]::Matches([string]$MergePartialResult.Output, '(child|product|devkit): touched=True ref=restored index=restored worktree=restored verify=restored inProgress=none')
Write-Check -Condition ($MergePartialDetails.Count -eq 3) -Message 'workspace partial failure reports verified state for every affected repository'
Write-Check -Condition ((Get-SyncCommitHead -RepositoryPath $MergePartialFixture.Child) -eq $MergePartialOldChild -and (Get-SyncCommitHead -RepositoryPath $MergePartialFixture.Root) -eq $MergePartialOldProduct -and (Get-SyncCommitHead -RepositoryPath $MergePartialFixture.Repo) -eq $MergePartialOldDevkit) -Message 'workspace partial failure restores every previous head'
Write-Check -Condition ((Get-DevKitFileHash -Path (Get-SyncMergeIndexPath -RepositoryPath $MergePartialFixture.Child)) -eq $MergePartialChildIndexHash -and (Get-DevKitFileHash -Path (Get-SyncMergeIndexPath -RepositoryPath $MergePartialFixture.Root)) -eq $MergePartialProductIndexHash -and (Get-DevKitFileHash -Path (Get-SyncMergeIndexPath -RepositoryPath $MergePartialFixture.Repo)) -eq $MergePartialDevkitIndexHash) -Message 'workspace partial failure restores every exact index'
Write-Check -Condition (-not (Test-Path -LiteralPath (Join-Path $MergePartialFixture.Child 'child-feature.txt')) -and -not (Test-Path -LiteralPath (Join-Path $MergePartialFixture.Root 'product-feature.txt')) -and (Get-SyncMergeFileText -Path $MergePartialFixture.PrivateFile) -match 'Checkpoint partial conflict' -and (Get-SyncMergeFileText -Path $MergePartialFixture.PrivateFile) -notmatch '<<<<<<<|Feature partial conflict') -Message 'workspace partial failure restores worktree content without auto-resolution'
Write-Check -Condition ([string]::IsNullOrWhiteSpace((Get-SyncMergeTrackedStatus -RepositoryPath $MergePartialFixture.Child)) -and [string]::IsNullOrWhiteSpace((Get-SyncMergeTrackedStatus -RepositoryPath $MergePartialFixture.Root)) -and [string]::IsNullOrWhiteSpace((Get-SyncMergeTrackedStatus -RepositoryPath $MergePartialFixture.Repo)) -and @(Get-SyncMergeMarkers -RepositoryPath $MergePartialFixture.Child).Count -eq 0 -and @(Get-SyncMergeMarkers -RepositoryPath $MergePartialFixture.Root).Count -eq 0 -and @(Get-SyncMergeMarkers -RepositoryPath $MergePartialFixture.Repo).Count -eq 0) -Message 'workspace partial failure leaves every worktree clean with no in-progress marker'
Write-Check -Condition ((Get-SyncCommitRef -RepositoryPath $MergePartialFixture.Repo -Ref 'refs/devkit-sync/state') -eq $MergePartialOldCheckpoint -and @(Get-SyncMergeTransient -Fixture $MergePartialFixture).Count -eq 0 -and @(Get-SyncMergeBackups -Fixture $MergePartialFixture).Count -eq 0 -and @(Get-SyncMergeSyncFiles -Fixture $MergePartialFixture).Count -eq 0) -Message 'workspace partial failure preserves metadata and removes transient state, backups and the lock'

Write-Host ''
Write-Host 'Test: merge and cherry-pick read affected linkage from a merge checkpoint' -ForegroundColor Cyan
$MergeChainFixture = New-SyncCommitFixture -Name 'sync-merge-chain'
$MergeChainFirstSource = New-SyncMergeBranchCommit -RepositoryPath $MergeChainFixture.Root -BranchName 'chain-source-1' -RelativePath 'chain-1.txt' -Content ('chain one' + [Environment]::NewLine) -Message 'Chain one source'
Set-SyncCommitProductChange -Fixture $MergeChainFixture -Content 'chain checkpoint'
$MergeChainCommitResult = Invoke-DevKit -Arguments @('sync', '-Path', $MergeChainFixture.Root, '-SyncAction', 'commit', '-Message', 'Chain checkpoint', '-Approve')
if ($MergeChainCommitResult.ExitCode -ne 0) { throw "Chain checkpoint failed: $($MergeChainCommitResult.Output)" }
$MergeChainFirstOld = Get-SyncCommitHead -RepositoryPath $MergeChainFixture.Root
$MergeChainFirstOldCheckpoint = Get-SyncCommitRef -RepositoryPath $MergeChainFixture.Repo -Ref 'refs/devkit-sync/state'
$MergeChainFirst = Invoke-DevKit -Arguments @('sync', '-Path', $MergeChainFixture.Root, '-SyncAction', 'merge', '-Scope', 'product', '-ProductCommit', $MergeChainFirstSource, '-Approve')
Write-Check -Condition ($MergeChainFirst.ExitCode -eq 0 -and $MergeChainFirst.Output -match 'Merge completed\.') -Message "chain first merge succeeds: $($MergeChainFirst.Output)"
$MergeChainFirstNew = Get-SyncCommitHead -RepositoryPath $MergeChainFixture.Root
$MergeChainFirstMetadata = Get-SyncCommitRef -RepositoryPath $MergeChainFixture.Repo -Ref 'refs/devkit-sync/state'
$MergeChainSecondSource = New-SyncMergeBranchCommit -RepositoryPath $MergeChainFixture.Root -BranchName 'chain-source-2' -RelativePath 'chain-2.txt' -Content ('chain two' + [Environment]::NewLine) -Message 'Chain two source'
$MergeChainPlan = Invoke-DevKit -Arguments @('sync', '-Path', $MergeChainFixture.Root, '-SyncAction', 'merge', '-Scope', 'product', '-ProductCommit', $MergeChainSecondSource)
Write-Check -Condition ($MergeChainPlan.ExitCode -eq 3 -and $MergeChainPlan.Output -match ('ProductCommit: ' + [regex]::Escape($MergeChainSecondSource))) -Message "merge plan accepts affected linkage from a merge checkpoint: $($MergeChainPlan.Output)"
$MergeChainSecond = Invoke-DevKit -Arguments @('sync', '-Path', $MergeChainFixture.Root, '-SyncAction', 'merge', '-Scope', 'product', '-ProductCommit', $MergeChainSecondSource, '-Approve')
Write-Check -Condition ($MergeChainSecond.ExitCode -eq 0 -and $MergeChainSecond.Output -match 'Merge completed\.') -Message "chain second merge succeeds: $($MergeChainSecond.Output)"
$MergeChainSecondHead = Get-SyncCommitHead -RepositoryPath $MergeChainFixture.Root
$MergeChainSecondMetadata = Get-SyncCommitRef -RepositoryPath $MergeChainFixture.Repo -Ref 'refs/devkit-sync/state'
$MergeChainSecondCheckpoint = Get-SyncCommitCheckpoint -RepositoryPath $MergeChainFixture.Repo
$MergeChainSecondAffected = @($MergeChainSecondCheckpoint.affected)
Write-Check -Condition ((Test-Path -LiteralPath (Join-Path $MergeChainFixture.Root 'chain-2.txt')) -and [string]::IsNullOrWhiteSpace((Get-SyncCommitStatus -RepositoryPath $MergeChainFixture.Root))) -Message 'chain second merge applies its source cleanly'
Write-Check -Condition ([string]$MergeChainSecondCheckpoint.parent -eq $MergeChainFirstMetadata -and [string]$MergeChainSecondCheckpoint.operation -eq 'merge' -and [string]$MergeChainSecondCheckpoint.scope -eq 'product') -Message 'chain second merge appends to the previous merge checkpoint'
Write-Check -Condition ($MergeChainSecondAffected.Count -eq 1 -and [string]$MergeChainSecondAffected[0].id -eq 'product' -and [string]$MergeChainSecondAffected[0].previous -eq $MergeChainFirstNew -and [string]$MergeChainSecondAffected[0].head -eq $MergeChainSecondHead -and [string]$MergeChainSecondAffected[0].source -eq $MergeChainSecondSource) -Message 'chain second merge records the affected product transition'
$MergeChainThirdSource = New-SyncMergeBranchCommit -RepositoryPath $MergeChainFixture.Root -BranchName 'chain-source-3' -RelativePath 'chain-3.txt' -Content ('chain three' + [Environment]::NewLine) -Message 'Chain three source'
$MergeChainThird = Invoke-DevKit -Arguments @('sync', '-Path', $MergeChainFixture.Root, '-SyncAction', 'cherry-pick', '-Scope', 'product', '-ProductCommit', $MergeChainThirdSource, '-Approve')
Write-Check -Condition ($MergeChainThird.ExitCode -eq 0 -and $MergeChainThird.Output -match 'Cherry-pick completed\.') -Message "cherry-pick accepts affected linkage from a merge checkpoint: $($MergeChainThird.Output)"
$MergeChainThirdCheckpoint = Get-SyncCommitCheckpoint -RepositoryPath $MergeChainFixture.Repo
Write-Check -Condition ($MergeChainThirdCheckpoint.operation -eq 'cherry-pick' -and [string]$MergeChainThirdCheckpoint.parent -eq $MergeChainSecondMetadata -and (Test-Path -LiteralPath (Join-Path $MergeChainFixture.Root 'chain-3.txt'))) -Message 'cherry-pick appends to the previous merge checkpoint and applies its source'
Write-Check -Condition (@(Get-SyncMergeTransient -Fixture $MergeChainFixture).Count -eq 0 -and @(Get-SyncMergeBackups -Fixture $MergeChainFixture).Count -eq 0 -and @(Get-SyncMergeSyncFiles -Fixture $MergeChainFixture).Count -eq 0) -Message 'chained operations remove transient state, backups and the lock'

Write-Host ''
Write-Host 'Test: merge refuses a remote-only source commit' -ForegroundColor Cyan
$MergeRemoteFixture = New-SyncCommitFixture -Name 'sync-merge-remote-source'
$null = Set-SyncMergeLinkage -Fixture $MergeRemoteFixture -Ids @('product')
$MergeRemoteHead = Get-SyncCommitHead -RepositoryPath $MergeRemoteFixture.Root
$MergeRemoteTree = ([string](Invoke-TestGit -RepositoryPath $MergeRemoteFixture.Root -Arguments @('rev-parse', 'HEAD^{tree}')).Output | Select-Object -Last 1).Trim()
$MergeRemoteCommitResult = Invoke-TestGit -RepositoryPath $MergeRemoteFixture.Root -Arguments @('-c', 'user.name=DevKit Tests', '-c', 'user.email=devkit-tests@example.invalid', 'commit-tree', $MergeRemoteTree, '-p', $MergeRemoteHead, '-m', 'Remote-only source')
$MergeRemoteSource = ([string]$MergeRemoteCommitResult.Output | Select-Object -Last 1).Trim()
$null = Invoke-TestGit -RepositoryPath $MergeRemoteFixture.Root -Arguments @('update-ref', 'refs/remotes/origin/feature', $MergeRemoteSource)
$MergeRemoteCheckpoint = Get-SyncCommitRef -RepositoryPath $MergeRemoteFixture.Repo -Ref 'refs/devkit-sync/state'
$MergeRemotePlan = Invoke-DevKit -Arguments @('sync', '-Path', $MergeRemoteFixture.Root, '-SyncAction', 'merge', '-Scope', 'product', '-ProductCommit', $MergeRemoteSource)
Write-Check -Condition ($MergeRemotePlan.ExitCode -eq 4 -and $MergeRemotePlan.Output -match "is not an ancestor of repository 'product' HEAD and is not reachable from a local branch or tag") -Message "merge refuses a remote-only source commit: $($MergeRemotePlan.Output)"
Write-Check -Condition ((Get-SyncCommitHead -RepositoryPath $MergeRemoteFixture.Root) -eq $MergeRemoteHead -and (Get-SyncCommitRef -RepositoryPath $MergeRemoteFixture.Repo -Ref 'refs/devkit-sync/state') -eq $MergeRemoteCheckpoint -and @(Get-SyncMergeTransient -Fixture $MergeRemoteFixture).Count -eq 0 -and @(Get-SyncMergeSyncFiles -Fixture $MergeRemoteFixture).Count -eq 0) -Message 'remote-only refusal changes no refs or staging state'

Write-Host ''
Write-Host 'Test: metadata failure after a clean merge rolls back the completed merge' -ForegroundColor Cyan
$MergeMetadataFixture = New-SyncCommitFixture -Name 'sync-merge-metadata-fail'
$MergeMetadataSource = New-SyncMergeBranchCommit -RepositoryPath $MergeMetadataFixture.Root -BranchName 'metadata-fail-source' -RelativePath 'metadata-fail.txt' -Content ('metadata fail feature' + [Environment]::NewLine) -Message 'Metadata fail source'
Set-SyncCommitProductChange -Fixture $MergeMetadataFixture -Content 'metadata fail checkpoint'
$MergeMetadataCommitResult = Invoke-DevKit -Arguments @('sync', '-Path', $MergeMetadataFixture.Root, '-SyncAction', 'commit', '-Message', 'Metadata fail checkpoint', '-Approve')
if ($MergeMetadataCommitResult.ExitCode -ne 0) { throw "Metadata fail checkpoint failed: $($MergeMetadataCommitResult.Output)" }
$MergeMetadataOldHead = Get-SyncCommitHead -RepositoryPath $MergeMetadataFixture.Root
$MergeMetadataOldPrivate = Get-SyncCommitHead -RepositoryPath $MergeMetadataFixture.Repo
$MergeMetadataOldCheckpoint = Get-SyncCommitRef -RepositoryPath $MergeMetadataFixture.Repo -Ref 'refs/devkit-sync/state'
$MergeMetadataProductIndex = Get-DevKitFileHash -Path (Get-SyncMergeIndexPath -RepositoryPath $MergeMetadataFixture.Root)
$StateLockDirectory = Join-Path $MergeMetadataFixture.Repo '.git/refs/devkit-sync'
New-Item -ItemType Directory -Path $StateLockDirectory -Force | Out-Null
$StateLock = Join-Path $StateLockDirectory 'state.lock'
Write-DevKitTextFile -Path $StateLock -Content ''
$MergeMetadataResult = Invoke-DevKit -Arguments @('sync', '-Path', $MergeMetadataFixture.Root, '-SyncAction', 'merge', '-Scope', 'product', '-ProductCommit', $MergeMetadataSource, '-Approve')
Remove-Item -LiteralPath $StateLock -Force
Write-Check -Condition ($MergeMetadataResult.ExitCode -eq 4 -and $MergeMetadataResult.Output -match 'Merge failed: Could not update sync metadata ref') -Message "metadata failure exits 4 with the failing operation: $($MergeMetadataResult.Output)"
Write-Check -Condition ($MergeMetadataResult.Output -match 'Rollback completed\. Restored repositories: product\.' -and $MergeMetadataResult.Output -match 'product: touched=True ref=restored index=restored worktree=restored verify=restored inProgress=none' -and $MergeMetadataResult.Output -match 'Metadata: unchanged') -Message 'metadata failure rollback reports verified repository and metadata state'
Write-Check -Condition ((Get-SyncCommitHead -RepositoryPath $MergeMetadataFixture.Root) -eq $MergeMetadataOldHead -and (Get-SyncCommitBranch -RepositoryPath $MergeMetadataFixture.Root) -eq $MergeMetadataFixture.ProductBranch -and (Get-DevKitFileHash -Path (Get-SyncMergeIndexPath -RepositoryPath $MergeMetadataFixture.Root)) -eq $MergeMetadataProductIndex -and -not (Test-Path -LiteralPath (Join-Path $MergeMetadataFixture.Root 'metadata-fail.txt')) -and [string]::IsNullOrWhiteSpace((Get-SyncCommitStatus -RepositoryPath $MergeMetadataFixture.Root))) -Message 'metadata failure rollback restores the exact pre-merge repository state'
Write-Check -Condition ((Get-SyncCommitHead -RepositoryPath $MergeMetadataFixture.Repo) -eq $MergeMetadataOldPrivate -and (Get-SyncCommitRef -RepositoryPath $MergeMetadataFixture.Repo -Ref 'refs/devkit-sync/state') -eq $MergeMetadataOldCheckpoint) -Message 'metadata failure rollback leaves the private repository and metadata ref unchanged'
Write-Check -Condition (@(Get-SyncMergeTransient -Fixture $MergeMetadataFixture).Count -eq 0 -and @(Get-SyncMergeBackups -Fixture $MergeMetadataFixture).Count -eq 0 -and @(Get-SyncMergeSyncFiles -Fixture $MergeMetadataFixture).Count -eq 0) -Message 'metadata failure rollback removes transient state, backups and the lock'

Write-Host ''
Write-Host 'Test: incomplete rollback retains a verified backup and reports every state' -ForegroundColor Cyan
$MergeIncompleteFixture = New-SyncCommitFixture -Name 'sync-merge-incomplete'
$MergeIncompleteOriginalFile = Get-SyncMergeFileText -Path $MergeIncompleteFixture.ProductFile
$MergeIncompleteSource = New-SyncMergeBranchCommit -RepositoryPath $MergeIncompleteFixture.Root -BranchName 'incomplete-source' -RelativePath 'product-file.txt' -Content ('incomplete conflict line' + [Environment]::NewLine) -Message 'Incomplete conflict source'
$MergeIncompleteMainHead = Add-SyncMergeConflictCommit -RepositoryPath $MergeIncompleteFixture.Root -RelativePath 'product-file.txt' -FirstLine 'incomplete main line'
$null = Set-SyncMergeLinkage -Fixture $MergeIncompleteFixture -Ids @('product')
$MergeIncompleteOldCheckpoint = Get-SyncCommitRef -RepositoryPath $MergeIncompleteFixture.Repo -Ref 'refs/devkit-sync/state'
$MergeIncompleteIndexLock = Join-Path $MergeIncompleteFixture.Root '.git/index.lock'
Write-DevKitTextFile -Path $MergeIncompleteIndexLock -Content ''
$MergeIncompleteResult = Invoke-DevKit -Arguments @('sync', '-Path', $MergeIncompleteFixture.Root, '-SyncAction', 'merge', '-Scope', 'product', '-ProductCommit', $MergeIncompleteSource, '-Approve')
Remove-Item -LiteralPath $MergeIncompleteIndexLock -Force
Write-Check -Condition ($MergeIncompleteResult.ExitCode -eq 4 -and $MergeIncompleteResult.Output -match 'Merge failed:') -Message "injected index failure exits 4 with the failing operation: $($MergeIncompleteResult.Output)"
Write-Check -Condition ($MergeIncompleteResult.Output -match 'Rollback incomplete\.' -and $MergeIncompleteResult.Output -match 'Affected repositories: product\.' -and $MergeIncompleteResult.Output -match 'product: touched=True ref=restored index=restored worktree=failed verify=failed inProgress=' -and $MergeIncompleteResult.Output -match 'Metadata: unchanged') -Message 'incomplete rollback reports the exact ref, index, worktree and metadata state'
$MergeIncompleteBackupText = [regex]::Match([string]$MergeIncompleteResult.Output, 'Retained backup: ([^\r\n]+)').Groups[1].Value.Trim().TrimEnd('.')
Write-Check -Condition (-not [string]::IsNullOrWhiteSpace($MergeIncompleteBackupText) -and (Test-Path -LiteralPath $MergeIncompleteBackupText -PathType Container)) -Message "incomplete rollback names a retained backup directory: $MergeIncompleteBackupText"
Write-Check -Condition ((Test-Path -LiteralPath (Join-Path $MergeIncompleteBackupText 'rollback.txt')) -and (Get-DevKitFileHash -Path (Join-Path $MergeIncompleteBackupText 'product/index')) -eq (Get-DevKitFileHash -Path (Get-SyncMergeIndexPath -RepositoryPath $MergeIncompleteFixture.Root))) -Message 'retained backup keeps the rollback report and the saved product index'
$MergeIncompleteReport = Get-SyncMergeFileText -Path (Join-Path $MergeIncompleteBackupText 'rollback.txt')
Write-Check -Condition ($MergeIncompleteReport -match 'Original error:' -and $MergeIncompleteReport -match 'Affected repositories: product' -and $MergeIncompleteReport -match 'product: touched=True' -and $MergeIncompleteReport -match 'Metadata: unchanged' -and $MergeIncompleteReport -match 'Retained backup:') -Message 'retained rollback report records the original error and per-repository state'
Write-Check -Condition ((Get-SyncCommitHead -RepositoryPath $MergeIncompleteFixture.Root) -eq $MergeIncompleteMainHead -and (Get-SyncCommitRef -RepositoryPath $MergeIncompleteFixture.Repo -Ref 'refs/devkit-sync/state') -eq $MergeIncompleteOldCheckpoint) -Message 'incomplete rollback still restores the ref and metadata'
Write-Check -Condition (@(Get-SyncMergeTransient -Fixture $MergeIncompleteFixture).Count -eq 0 -and @(Get-SyncMergeBackups -Fixture $MergeIncompleteFixture).Count -eq 1 -and @(Get-SyncMergeSyncFiles -Fixture $MergeIncompleteFixture).Count -eq 0) -Message 'incomplete rollback promotes the transient state to a retained backup and releases the lock'

Write-Host ''
Write-Host 'Test: merge and cherry-pick never execute hooks or signing programs' -ForegroundColor Cyan
$MergeHookFixture = New-SyncCommitFixture -Name 'sync-merge-hooks'
$MergeHookProductSource = New-SyncMergeBranchCommit -RepositoryPath $MergeHookFixture.Root -BranchName 'hook-merge-source' -RelativePath 'hook-merge.txt' -Content ('hook merge feature' + [Environment]::NewLine) -Message 'Hook merge source'
Set-SyncCommitProductChange -Fixture $MergeHookFixture -Content 'hook merge checkpoint'
$MergeHookCheckpointResult = Invoke-DevKit -Arguments @('sync', '-Path', $MergeHookFixture.Root, '-SyncAction', 'commit', '-Message', 'Hook merge checkpoint', '-Approve')
if ($MergeHookCheckpointResult.ExitCode -ne 0) { throw "Hook merge checkpoint failed: $($MergeHookCheckpointResult.Output)" }
$MergeHookDevkitSource = New-SyncMergeBranchCommit -RepositoryPath $MergeHookFixture.Repo -BranchName 'hook-pick-source' -RelativePath 'profile/hook-pick.md' -Content ('hook pick' + [Environment]::NewLine) -Message 'Hook pick source'
$MergeHookMarker = Join-Path $TestRoot 'sync-merge-hook-marker.txt'
$MergeHookScript = "#!/bin/sh`necho hook-ran > `"$($MergeHookMarker -replace '\\', '/')`"`nexit 1`n"
foreach ($MergeHookName in @('pre-commit', 'commit-msg', 'pre-merge-commit', 'post-merge', 'post-checkout', 'reference-transaction', 'pre-auto-gc', 'post-rewrite')) {
    Write-DevKitTextFile -Path (Join-Path $MergeHookFixture.Root ('.git/hooks/' + $MergeHookName)) -Content $MergeHookScript
    Write-DevKitTextFile -Path (Join-Path $MergeHookFixture.Repo ('.git/hooks/' + $MergeHookName)) -Content $MergeHookScript
}
$null = Invoke-TestGit -RepositoryPath $MergeHookFixture.Root -Arguments @('config', 'core.hooksPath', '.git/hooks')
$null = Invoke-TestGit -RepositoryPath $MergeHookFixture.Repo -Arguments @('config', 'core.hooksPath', '.git/hooks')
$null = Invoke-TestGit -RepositoryPath $MergeHookFixture.Root -Arguments @('config', 'commit.gpgsign', 'true')
$null = Invoke-TestGit -RepositoryPath $MergeHookFixture.Repo -Arguments @('config', 'commit.gpgsign', 'true')
$MergeHookMerge = Invoke-DevKit -Arguments @('sync', '-Path', $MergeHookFixture.Root, '-SyncAction', 'merge', '-Scope', 'product', '-ProductCommit', $MergeHookProductSource, '-Approve')
Write-Check -Condition ($MergeHookMerge.ExitCode -eq 0 -and $MergeHookMerge.Output -match 'Merge completed\.') -Message "merge succeeds with hooks configured: $($MergeHookMerge.Output)"
Write-Check -Condition (-not (Test-Path -LiteralPath $MergeHookMarker)) -Message 'merge does not execute client-side hooks or signing programs'
$null = Set-SyncMergeLinkage -Fixture $MergeHookFixture -Ids @('devkit')
$MergeHookPick = Invoke-DevKit -Arguments @('sync', '-Path', $MergeHookFixture.Root, '-SyncAction', 'cherry-pick', '-Scope', 'devkit', '-DevkitCommit', $MergeHookDevkitSource, '-Approve')
Write-Check -Condition ($MergeHookPick.ExitCode -eq 0 -and $MergeHookPick.Output -match 'Cherry-pick completed\.') -Message "cherry-pick succeeds with hooks configured: $($MergeHookPick.Output)"
Write-Check -Condition (-not (Test-Path -LiteralPath $MergeHookMarker) -and (Test-Path -LiteralPath (Join-Path $MergeHookFixture.Repo 'profile/hook-pick.md'))) -Message 'cherry-pick does not execute client-side hooks or signing programs'
Write-Check -Condition (@(Get-SyncMergeTransient -Fixture $MergeHookFixture).Count -eq 0 -and @(Get-SyncMergeSyncFiles -Fixture $MergeHookFixture).Count -eq 0) -Message 'hook-free operations remove transient state and the lock'

Write-Host ''
Write-Host 'Test: merge surfaces the Git identity error without introspection' -ForegroundColor Cyan
$MergeIdentityFixture = New-SyncCommitFixture -Name 'sync-merge-identity'
$MergeIdentitySource = New-SyncMergeBranchCommit -RepositoryPath $MergeIdentityFixture.Root -BranchName 'identity-source' -RelativePath 'identity.txt' -Content ('identity feature' + [Environment]::NewLine) -Message 'Identity source'
Set-SyncCommitProductChange -Fixture $MergeIdentityFixture -Content 'identity checkpoint'
$MergeIdentityCommitResult = Invoke-DevKit -Arguments @('sync', '-Path', $MergeIdentityFixture.Root, '-SyncAction', 'commit', '-Message', 'Identity checkpoint', '-Approve')
if ($MergeIdentityCommitResult.ExitCode -ne 0) { throw "Identity checkpoint failed: $($MergeIdentityCommitResult.Output)" }
$MergeIdentityOldHead = Get-SyncCommitHead -RepositoryPath $MergeIdentityFixture.Root
$MergeIdentityOldCheckpoint = Get-SyncCommitRef -RepositoryPath $MergeIdentityFixture.Repo -Ref 'refs/devkit-sync/state'
$null = Invoke-TestGit -RepositoryPath $MergeIdentityFixture.Root -Arguments @('config', 'user.name', ' ')
$MergeIdentityResult = Invoke-DevKit -Arguments @('sync', '-Path', $MergeIdentityFixture.Root, '-SyncAction', 'merge', '-Scope', 'product', '-ProductCommit', $MergeIdentitySource, '-Approve')
Write-Check -Condition ($MergeIdentityResult.ExitCode -eq 4 -and $MergeIdentityResult.Output -match "Merge failed in repository 'product'") -Message "merge surfaces Git's identity error without preflight introspection: $($MergeIdentityResult.Output)"
Write-Check -Condition ($MergeIdentityResult.Output -match 'name consists only of disallowed characters|identity unknown|Author identity unknown|Committer identity unknown') -Message "merge reports the underlying Git identity failure: $($MergeIdentityResult.Output)"
Write-Check -Condition ($MergeIdentityResult.Output -match 'Rollback completed\.' -and $MergeIdentityResult.Output -match 'Metadata: unchanged') -Message 'identity failure rollback reports verified repository and metadata state'
Write-Check -Condition ((Get-SyncCommitHead -RepositoryPath $MergeIdentityFixture.Root) -eq $MergeIdentityOldHead -and -not (Test-Path -LiteralPath (Join-Path $MergeIdentityFixture.Root 'identity.txt')) -and (Get-SyncCommitRef -RepositoryPath $MergeIdentityFixture.Repo -Ref 'refs/devkit-sync/state') -eq $MergeIdentityOldCheckpoint -and @(Get-SyncMergeTransient -Fixture $MergeIdentityFixture).Count -eq 0 -and @(Get-SyncMergeBackups -Fixture $MergeIdentityFixture).Count -eq 0) -Message 'identity failure changes no refs, worktree content or metadata'

Write-Host ''
Write-Host 'Test: merge respects the sync operation lock' -ForegroundColor Cyan
$MergeLockFixture = New-SyncCommitFixture -Name 'sync-merge-lock'
$MergeLockSource = New-SyncMergeBranchCommit -RepositoryPath $MergeLockFixture.Root -BranchName 'lock-source' -RelativePath 'lock.txt' -Content ('lock feature' + [Environment]::NewLine) -Message 'Lock source'
$null = Set-SyncMergeLinkage -Fixture $MergeLockFixture -Ids @('product')
$MergeLockHead = Get-SyncCommitHead -RepositoryPath $MergeLockFixture.Root
$MergeLockCheckpoint = Get-SyncCommitRef -RepositoryPath $MergeLockFixture.Repo -Ref 'refs/devkit-sync/state'
$MergeLockPath = Join-Path $MergeLockFixture.Repo 'sync/operation.lock'
New-Item -ItemType Directory -Path (Split-Path -Parent $MergeLockPath) -Force | Out-Null
Write-DevKitTextFile -Path $MergeLockPath -Content ''
$MergeLockResult = Invoke-DevKit -Arguments @('sync', '-Path', $MergeLockFixture.Root, '-SyncAction', 'merge', '-Scope', 'product', '-ProductCommit', $MergeLockSource, '-Approve')
Write-Check -Condition ($MergeLockResult.ExitCode -eq 4 -and $MergeLockResult.Output -match 'Another sync operation is active or left a lock' -and $MergeLockResult.Output -match 'No files were changed\.') -Message "foreign operation lock refuses merge: $($MergeLockResult.Output)"
Write-Check -Condition ((Test-Path -LiteralPath $MergeLockPath) -and (Get-SyncCommitHead -RepositoryPath $MergeLockFixture.Root) -eq $MergeLockHead -and (Get-SyncCommitRef -RepositoryPath $MergeLockFixture.Repo -Ref 'refs/devkit-sync/state') -eq $MergeLockCheckpoint -and @(Get-SyncMergeTransient -Fixture $MergeLockFixture).Count -eq 0 -and @(Get-SyncMergeBackups -Fixture $MergeLockFixture).Count -eq 0) -Message 'lock refusal leaves the foreign lock, refs and metadata untouched'
Remove-Item -LiteralPath $MergeLockPath -Force

Write-Host ''
Write-Host 'Test: merge operation lock revalidates the plan' -ForegroundColor Cyan
$MergeConcurrentFixture = New-SyncCommitFixture -Name 'sync-merge-concurrent'
$MergeConcurrentSource = New-SyncMergeBranchCommit -RepositoryPath $MergeConcurrentFixture.Root -BranchName 'concurrent-source' -RelativePath 'concurrent.txt' -Content ('concurrent feature' + [Environment]::NewLine) -Message 'Concurrent source'
$null = Set-SyncMergeLinkage -Fixture $MergeConcurrentFixture -Ids @('product')
$MergeConcurrentOldHead = Get-SyncCommitHead -RepositoryPath $MergeConcurrentFixture.Root
$MergeConcurrentCheckpoint = Get-SyncCommitRef -RepositoryPath $MergeConcurrentFixture.Repo -Ref 'refs/devkit-sync/state'
$MergeConcurrentPlan = Get-DevKitSyncMergePlan -ProjectRoot $MergeConcurrentFixture.Root -SyncAction merge -Scope product -ProductCommit $MergeConcurrentSource
$MergeConcurrentTree = ([string](Invoke-TestGit -RepositoryPath $MergeConcurrentFixture.Root -Arguments @('rev-parse', 'HEAD^{tree}')).Output | Select-Object -Last 1).Trim()
$MergeConcurrentCommitResult = Invoke-TestGit -RepositoryPath $MergeConcurrentFixture.Root -Arguments @('-c', 'user.name=DevKit Tests', '-c', 'user.email=devkit-tests@example.invalid', 'commit-tree', $MergeConcurrentTree, '-p', $MergeConcurrentOldHead, '-m', 'Concurrent direct commit')
$MergeConcurrentNewHead = ([string]$MergeConcurrentCommitResult.Output | Select-Object -Last 1).Trim()
$null = Invoke-TestGit -RepositoryPath $MergeConcurrentFixture.Root -Arguments @('update-ref', ('refs/heads/' + $MergeConcurrentFixture.ProductBranch), $MergeConcurrentNewHead, $MergeConcurrentOldHead)
$MergeConcurrentError = $null
try {
    Invoke-DevKitSyncMerge -Plan $MergeConcurrentPlan | Out-Null
}
catch {
    $MergeConcurrentError = $_
}
$MergeConcurrentExit = if ($null -ne $MergeConcurrentError) { Get-DevKitErrorExitCode -ErrorRecord $MergeConcurrentError } else { 0 }
Write-Check -Condition ($MergeConcurrentExit -eq 4 -and $null -ne $MergeConcurrentError -and $MergeConcurrentError.Exception.Message -match "Workspace repository 'product' head changed") -Message "concurrent HEAD change exits 4 and reports the changed head: $(if ($null -ne $MergeConcurrentError) { $MergeConcurrentError.Exception.Message } else { 'no error' })"
Write-Check -Condition ($null -ne $MergeConcurrentError -and $MergeConcurrentError.Exception.Message -match 'No files were changed\.$') -Message 'concurrent HEAD refusal reports that no files were changed'
Write-Check -Condition ((Get-SyncCommitHead -RepositoryPath $MergeConcurrentFixture.Root) -eq $MergeConcurrentNewHead -and (Get-SyncCommitRef -RepositoryPath $MergeConcurrentFixture.Repo -Ref 'refs/devkit-sync/state') -eq $MergeConcurrentCheckpoint -and @(Get-SyncMergeTransient -Fixture $MergeConcurrentFixture).Count -eq 0 -and @(Get-SyncMergeSyncFiles -Fixture $MergeConcurrentFixture).Count -eq 0) -Message 'concurrent HEAD refusal preserves the concurrent head and releases the lock'

$MergeConcurrentMetadataFixture = New-SyncCommitFixture -Name 'sync-merge-concurrent-meta'
$MergeConcurrentMetadataSource = New-SyncMergeBranchCommit -RepositoryPath $MergeConcurrentMetadataFixture.Root -BranchName 'concurrent-meta-source' -RelativePath 'concurrent-meta.txt' -Content ('concurrent metadata feature' + [Environment]::NewLine) -Message 'Concurrent metadata source'
$null = Set-SyncMergeLinkage -Fixture $MergeConcurrentMetadataFixture -Ids @('product')
$MergeConcurrentMetadataHead = Get-SyncCommitHead -RepositoryPath $MergeConcurrentMetadataFixture.Root
$MergeConcurrentMetadataOldCheckpoint = Get-SyncCommitRef -RepositoryPath $MergeConcurrentMetadataFixture.Repo -Ref 'refs/devkit-sync/state'
$MergeConcurrentMetadataPlan = Get-DevKitSyncMergePlan -ProjectRoot $MergeConcurrentMetadataFixture.Root -SyncAction merge -Scope product -ProductCommit $MergeConcurrentMetadataSource
$MergeConcurrentMetadataCommit = Update-SyncMergeCheckpoint -Fixture $MergeConcurrentMetadataFixture -Mutate {
    param($Payload)
    $Payload.adoptedAt = (Get-Date).ToUniversalTime().ToString('o')
} -Message 'Concurrent merge metadata checkpoint'
$MergeConcurrentMetadataError = $null
try {
    Invoke-DevKitSyncMerge -Plan $MergeConcurrentMetadataPlan | Out-Null
}
catch {
    $MergeConcurrentMetadataError = $_
}
$MergeConcurrentMetadataExit = if ($null -ne $MergeConcurrentMetadataError) { Get-DevKitErrorExitCode -ErrorRecord $MergeConcurrentMetadataError } else { 0 }
Write-Check -Condition ($MergeConcurrentMetadataExit -eq 4 -and $null -ne $MergeConcurrentMetadataError -and $MergeConcurrentMetadataError.Exception.Message -match 'Sync metadata changed while acquiring the operation lock') -Message "concurrent metadata change exits 4 and reports the changed checkpoint: $(if ($null -ne $MergeConcurrentMetadataError) { $MergeConcurrentMetadataError.Exception.Message } else { 'no error' })"
Write-Check -Condition ($null -ne $MergeConcurrentMetadataError -and $MergeConcurrentMetadataError.Exception.Message -match 'No files were changed\.$') -Message 'concurrent metadata refusal reports that no files were changed'
Write-Check -Condition ((Get-SyncCommitHead -RepositoryPath $MergeConcurrentMetadataFixture.Root) -eq $MergeConcurrentMetadataHead -and (Get-SyncCommitRef -RepositoryPath $MergeConcurrentMetadataFixture.Repo -Ref 'refs/devkit-sync/state') -eq $MergeConcurrentMetadataCommit -and @(Get-SyncMergeTransient -Fixture $MergeConcurrentMetadataFixture).Count -eq 0 -and @(Get-SyncMergeSyncFiles -Fixture $MergeConcurrentMetadataFixture).Count -eq 0) -Message 'concurrent metadata refusal preserves the concurrent checkpoint and releases the lock'

# END HELPERS
