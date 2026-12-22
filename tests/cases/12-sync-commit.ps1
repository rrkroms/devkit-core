# DevKit test suite: coordinated sync commits

$script:SyncCommitStandardBaseFixture = $null
$script:SyncCommitSubmoduleBaseFixture = $null

function Copy-SyncCommitTreeContent {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Source,
        [Parameter(Mandatory = $true)][string]$Destination
    )

    New-Item -ItemType Directory -Path $Destination -Force | Out-Null
    foreach ($Item in @(Get-ChildItem -LiteralPath $Source -Force)) {
        if (Test-DevKitIsLink -Item $Item) { continue }
        $DestinationPath = Join-Path $Destination $Item.Name
        if ($Item.PSIsContainer) {
            Copy-SyncCommitTreeContent -Source $Item.FullName -Destination $DestinationPath
        }
        else {
            Copy-Item -LiteralPath $Item.FullName -Destination $DestinationPath -Force
        }
    }
}

function Copy-SyncCommitTreeLinks {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Source,
        [Parameter(Mandatory = $true)][string]$Destination,
        [Parameter(Mandatory = $true)][string]$SourceRoot,
        [Parameter(Mandatory = $true)][string]$DestinationRoot
    )

    foreach ($Item in @(Get-ChildItem -LiteralPath $Source -Force)) {
        $DestinationPath = Join-Path $Destination $Item.Name
        if (Test-DevKitIsLink -Item $Item) {
            $Target = Get-DevKitLinkTarget -Path $Item.FullName
            $MappedTarget = $Target
            if (-not [string]::IsNullOrWhiteSpace([string]$Target) -and (Test-DevKitPathWithin -ParentPath $SourceRoot -ChildPath $Target)) {
                $Relative = Get-DevKitRelativePath -RootPath $SourceRoot -Path $Target
                $MappedTarget = Join-Path $DestinationRoot $Relative
            }
            if ($Item.PSIsContainer) {
                $null = New-DevKitDirectoryLink -LinkPath $DestinationPath -TargetPath $MappedTarget
            }
            else {
                $null = New-DevKitFileLink -LinkPath $DestinationPath -TargetPath $MappedTarget
            }
        }
        elseif ($Item.PSIsContainer) {
            Copy-SyncCommitTreeLinks -Source $Item.FullName -Destination $DestinationPath -SourceRoot $SourceRoot -DestinationRoot $DestinationRoot
        }
    }
}

function Copy-SyncCommitTree {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Source,
        [Parameter(Mandatory = $true)][string]$Destination,
        [string]$SourceRoot = '',
        [string]$DestinationRoot = ''
    )

    if ([string]::IsNullOrWhiteSpace($SourceRoot)) { $SourceRoot = $Source }
    if ([string]::IsNullOrWhiteSpace($DestinationRoot)) { $DestinationRoot = $Destination }
    Copy-SyncCommitTreeContent -Source $Source -Destination $Destination
    Copy-SyncCommitTreeLinks -Source $Source -Destination $Destination -SourceRoot $SourceRoot -DestinationRoot $DestinationRoot
}

function Get-SyncCommitHead {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$RepositoryPath)

    return ([string](Invoke-TestGit -RepositoryPath $RepositoryPath -Arguments @('rev-parse', 'HEAD')).Output | Select-Object -Last 1).Trim()
}

function Get-SyncCommitRef {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$RepositoryPath,
        [Parameter(Mandatory = $true)][string]$Ref
    )

    return ([string](Invoke-TestGit -RepositoryPath $RepositoryPath -Arguments @('rev-parse', $Ref)).Output | Select-Object -Last 1).Trim()
}

function Get-SyncCommitBranch {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$RepositoryPath)

    return ([string](Invoke-TestGit -RepositoryPath $RepositoryPath -Arguments @('symbolic-ref', '--quiet', '--short', 'HEAD')).Output | Select-Object -Last 1).Trim()
}

function Get-SyncCommitStatus {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$RepositoryPath)

    return ((Invoke-TestGit -RepositoryPath $RepositoryPath -Arguments @('status', '--porcelain')).Output -join "`n")
}

function Get-SyncCommitMessage {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$RepositoryPath)

    return ((Invoke-TestGit -RepositoryPath $RepositoryPath -Arguments @('log', '-1', '--format=%B')).Output -join "`n").Trim()
}

function Get-SyncCommitCheckpoint {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$RepositoryPath)

    $Text = (Invoke-TestGit -RepositoryPath $RepositoryPath -Arguments @('show', 'refs/devkit-sync/state:checkpoint.json')).Output -join "`n"
    return $Text | ConvertFrom-Json
}

function New-SyncCommitTestMetadataCommit {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$RepositoryPath,
        [Parameter(Mandatory = $true)][string]$Content,
        [string]$FileName = 'checkpoint.json',
        [string]$Parent = '',
        [string]$Message = 'Synthetic sync metadata commit'
    )

    $SyncRoot = Join-Path $RepositoryPath 'sync'
    New-Item -ItemType Directory -Path $SyncRoot -Force | Out-Null
    $Token = [guid]::NewGuid().ToString('N')
    $StageRelative = 'sync/synthetic-' + $Token + '.json'
    $StagePath = Join-Path $RepositoryPath $StageRelative
    $IndexFile = Join-Path $SyncRoot ('index-' + $Token)
    try {
        Write-DevKitTextFile -Path $StagePath -Content $Content
        $BlobResult = Invoke-DevKitScopedGit -RepositoryPath $RepositoryPath -Arguments @('hash-object', '-w', '--', $StageRelative)
        if ($BlobResult.ExitCode -ne 0) {
            throw "Synthetic metadata blob failed: $($BlobResult.Output -join ' ')"
        }
        $Blob = ([string]$BlobResult.Output | Select-Object -Last 1).Trim()
        $ReadResult = Invoke-DevKitScopedGit -RepositoryPath $RepositoryPath -IndexFile $IndexFile -Arguments @('read-tree', '--empty')
        if ($ReadResult.ExitCode -ne 0) {
            throw "Synthetic metadata index failed: $($ReadResult.Output -join ' ')"
        }
        $AddResult = Invoke-DevKitScopedGit -RepositoryPath $RepositoryPath -IndexFile $IndexFile -Arguments @('update-index', '--add', '--cacheinfo', ('100644,' + $Blob + ',' + $FileName))
        if ($AddResult.ExitCode -ne 0) {
            throw "Synthetic metadata staging failed: $($AddResult.Output -join ' ')"
        }
        $TreeResult = Invoke-DevKitScopedGit -RepositoryPath $RepositoryPath -IndexFile $IndexFile -Arguments @('write-tree')
        if ($TreeResult.ExitCode -ne 0) {
            throw "Synthetic metadata tree failed: $($TreeResult.Output -join ' ')"
        }
        $Tree = ([string]$TreeResult.Output | Select-Object -Last 1).Trim()
        $Arguments = @('commit-tree', $Tree)
        if (-not [string]::IsNullOrWhiteSpace($Parent)) {
            $Arguments += @('-p', $Parent)
        }
        $Arguments += @('-m', $Message)
        $CommitResult = Invoke-DevKitScopedGit -RepositoryPath $RepositoryPath -Arguments $Arguments
        if ($CommitResult.ExitCode -ne 0) {
            throw "Synthetic metadata commit failed: $($CommitResult.Output -join ' ')"
        }
        return ([string]$CommitResult.Output | Select-Object -Last 1).Trim()
    }
    finally {
        if (Test-Path -LiteralPath $StagePath) { Remove-Item -LiteralPath $StagePath -Force }
        if (Test-Path -LiteralPath $IndexFile) { Remove-Item -LiteralPath $IndexFile -Force }
        if (Test-Path -LiteralPath ($IndexFile + '.lock')) { Remove-Item -LiteralPath ($IndexFile + '.lock') -Force }
    }
}

function Get-SyncCommitPaddedName {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$Name)

    $Length = 48
    if ($Name.Length -gt $Length) {
        throw "Sync commit fixture name is too long: '$Name'"
    }
    return $Name + ('_' * ($Length - $Name.Length))
}

function New-SyncCommitStandardBase {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$Name)

    $Root = Join-Path $TestRoot (Get-SyncCommitPaddedName -Name $Name)
    New-TestGitRepository -Path $Root
    $null = Invoke-TestGit -RepositoryPath $Root -Arguments @('config', 'user.name', 'DevKit Tests')
    $null = Invoke-TestGit -RepositoryPath $Root -Arguments @('config', 'user.email', 'devkit-tests@example.invalid')
    $ProductFile = Join-Path $Root 'product-file.txt'
    Write-DevKitTextFile -Path $ProductFile -Content ('product v1' + [Environment]::NewLine)
    $null = Invoke-TestGit -RepositoryPath $Root -Arguments @('add', 'product-file.txt')
    $null = Invoke-TestGit -RepositoryPath $Root -Arguments @('commit', '-m', 'Product v1')

    $Init = Invoke-DevKit -Arguments @('init', '-Path', $Root, '-ProjectId', $Name)
    if ($Init.ExitCode -ne 0) { throw "Commit fixture init failed: $($Init.Output)" }
    $Setup = Invoke-DevKit -Arguments @('setup', '-Path', $Root)
    if ($Setup.ExitCode -ne 0) { throw "Commit fixture setup failed: $($Setup.Output)" }
    $Repo = Join-Path $Root '.devkit'
    $null = Invoke-TestGit -RepositoryPath $Repo -Arguments @('config', 'user.name', 'DevKit Tests')
    $null = Invoke-TestGit -RepositoryPath $Repo -Arguments @('config', 'user.email', 'devkit-tests@example.invalid')
    $null = Invoke-TestGit -RepositoryPath $Repo -Arguments @('add', '-A')
    $SetupAgain = Invoke-DevKit -Arguments @('setup', '-Path', $Root)
    if ($SetupAgain.ExitCode -ne 0) { throw "Commit fixture second setup failed: $($SetupAgain.Output)" }
    $null = Invoke-TestGit -RepositoryPath $Repo -Arguments @('add', '-A')
    $null = Invoke-TestGit -RepositoryPath $Repo -Arguments @('commit', '-m', 'Private baseline')
    $Adopt = Invoke-DevKit -Arguments @('sync', '-Path', $Root, '-SyncAction', 'adopt', '-Approve')
    if ($Adopt.ExitCode -ne 0) { throw "Commit fixture adoption failed: $($Adopt.Output)" }

    return [pscustomobject]@{
        Root         = $Root
        Repo         = $Repo
        ProductFile  = $ProductFile
        PrivateFile  = Join-Path $Repo 'profile/AGENTS.md'
        ProductHead  = Get-SyncCommitHead -RepositoryPath $Root
        PrivateHead  = Get-SyncCommitHead -RepositoryPath $Repo
        Checkpoint   = Get-SyncCommitRef -RepositoryPath $Repo -Ref 'refs/devkit-sync/state'
        ProductBranch = Get-SyncCommitBranch -RepositoryPath $Root
        PrivateBranch = Get-SyncCommitBranch -RepositoryPath $Repo
    }
}

function New-SyncCommitSubmoduleBase {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$Name)

    $Root = Join-Path $TestRoot (Get-SyncCommitPaddedName -Name $Name)
    $Source = Join-Path $TestRoot (Get-SyncCommitPaddedName -Name ($Name + '-source'))
    New-TestGitRepository -Path $Root
    New-TestGitRepository -Path $Source
    foreach ($Path in @($Root, $Source)) {
        $null = Invoke-TestGit -RepositoryPath $Path -Arguments @('config', 'user.name', 'DevKit Tests')
        $null = Invoke-TestGit -RepositoryPath $Path -Arguments @('config', 'user.email', 'devkit-tests@example.invalid')
    }
    Write-DevKitTextFile -Path (Join-Path $Root 'initial.txt') -Content ('initial product state' + [Environment]::NewLine)
    $null = Invoke-TestGit -RepositoryPath $Root -Arguments @('add', 'initial.txt')
    $null = Invoke-TestGit -RepositoryPath $Root -Arguments @('commit', '-m', 'Initial product state')
    Write-DevKitTextFile -Path (Join-Path $Source 'child.txt') -Content ('child v1' + [Environment]::NewLine)
    $null = Invoke-TestGit -RepositoryPath $Source -Arguments @('add', 'child.txt')
    $null = Invoke-TestGit -RepositoryPath $Source -Arguments @('commit', '-m', 'Child v1')
    $AddSubmodule = Invoke-TestGit -RepositoryPath $Root -Arguments @('-c', 'protocol.file.allow=always', 'submodule', 'add', $Source, 'child')
    if ($AddSubmodule.ExitCode -ne 0) { throw "Commit fixture submodule add failed: $($AddSubmodule.Output)" }
    $null = Invoke-TestGit -RepositoryPath $Root -Arguments @('commit', '-m', 'Product v1 with child')
    $Child = Join-Path $Root 'child'
    $null = Invoke-TestGit -RepositoryPath $Child -Arguments @('config', 'user.name', 'DevKit Tests')
    $null = Invoke-TestGit -RepositoryPath $Child -Arguments @('config', 'user.email', 'devkit-tests@example.invalid')

    $Init = Invoke-DevKit -Arguments @('init', '-Path', $Root, '-ProjectId', $Name, '-WorkspaceKind', 'superproject')
    if ($Init.ExitCode -ne 0) { throw "Commit submodule fixture init failed: $($Init.Output)" }
    Write-DevKitTextFile -Path (Join-Path $Root '.devkit/profile/repos/child/AGENTS.md') -Content ('# Child profile' + [Environment]::NewLine)
    Set-TestConfig -Path (Join-Path $Root '.devkit/config.json') -Mutate {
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
    $Repo = Join-Path $Root '.devkit'
    $null = Invoke-TestGit -RepositoryPath $Repo -Arguments @('config', 'user.name', 'DevKit Tests')
    $null = Invoke-TestGit -RepositoryPath $Repo -Arguments @('config', 'user.email', 'devkit-tests@example.invalid')
    $null = Invoke-TestGit -RepositoryPath $Repo -Arguments @('add', '-A')
    $Setup = Invoke-DevKit -Arguments @('setup', '-Path', $Root)
    if ($Setup.ExitCode -ne 0) { throw "Commit submodule fixture setup failed: $($Setup.Output)" }
    $SetupAgain = Invoke-DevKit -Arguments @('setup', '-Path', $Root)
    if ($SetupAgain.ExitCode -ne 0) { throw "Commit submodule fixture second setup failed: $($SetupAgain.Output)" }
    $null = Invoke-TestGit -RepositoryPath $Repo -Arguments @('add', '-A')
    $Scan = Invoke-DevKit -Arguments @('inventory', '-Path', $Root, '-InventoryAction', 'scan')
    if ($Scan.ExitCode -ne 0) { throw "Commit submodule fixture scan failed: $($Scan.Output)" }
    $null = Invoke-TestGit -RepositoryPath $Repo -Arguments @('add', '-A')
    $null = Invoke-TestGit -RepositoryPath $Repo -Arguments @('commit', '-m', 'Private baseline with child')
    $Adopt = Invoke-DevKit -Arguments @('sync', '-Path', $Root, '-SyncAction', 'adopt', '-Approve')
    if ($Adopt.ExitCode -ne 0) { throw "Commit submodule fixture adoption failed: $($Adopt.Output)" }

    return [pscustomobject]@{
        Root          = $Root
        Repo          = $Repo
        Child         = $Child
        ChildFile     = Join-Path $Child 'child.txt'
        ProductFile   = Join-Path $Root 'initial.txt'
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

function Get-SyncCommitStandardBase {
    if ($null -eq $script:SyncCommitStandardBaseFixture) {
        $script:SyncCommitStandardBaseFixture = New-SyncCommitStandardBase -Name 'sync-commit-base-standard'
    }
    return $script:SyncCommitStandardBaseFixture
}

function Get-SyncCommitSubmoduleBase {
    if ($null -eq $script:SyncCommitSubmoduleBaseFixture) {
        $script:SyncCommitSubmoduleBaseFixture = New-SyncCommitSubmoduleBase -Name 'sync-commit-base-submodule'
    }
    return $script:SyncCommitSubmoduleBaseFixture
}

function New-SyncCommitFixture {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$Name)

    $Base = Get-SyncCommitStandardBase
    $Destination = Join-Path $TestRoot (Get-SyncCommitPaddedName -Name $Name)
    Copy-SyncCommitTree -Source $Base.Root -Destination $Destination
    return [pscustomobject]@{
        Root          = $Destination
        Repo          = (Join-Path $Destination '.devkit')
        ProductFile   = Join-Path $Destination 'product-file.txt'
        PrivateFile   = Join-Path $Destination '.devkit/profile/AGENTS.md'
        ProductHead   = $Base.ProductHead
        PrivateHead   = $Base.PrivateHead
        Checkpoint    = $Base.Checkpoint
        ProductBranch = $Base.ProductBranch
        PrivateBranch = $Base.PrivateBranch
    }
}

function New-SyncCommitSubmoduleFixture {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$Name)

    $Base = Get-SyncCommitSubmoduleBase
    $Destination = Join-Path $TestRoot (Get-SyncCommitPaddedName -Name $Name)
    Copy-SyncCommitTree -Source $Base.Root -Destination $Destination
    return [pscustomobject]@{
        Root          = $Destination
        Repo          = (Join-Path $Destination '.devkit')
        Child         = (Join-Path $Destination 'child')
        ChildFile     = Join-Path $Destination 'child/child.txt'
        ProductFile   = Join-Path $Destination 'initial.txt'
        PrivateFile   = Join-Path $Destination '.devkit/profile/AGENTS.md'
        ProductHead   = $Base.ProductHead
        ChildHead     = $Base.ChildHead
        PrivateHead   = $Base.PrivateHead
        Checkpoint    = $Base.Checkpoint
        ProductBranch = $Base.ProductBranch
        ChildBranch   = $Base.ChildBranch
        PrivateBranch = $Base.PrivateBranch
    }
}

function Set-SyncCommitProductChange {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Fixture,
        [string]$Content = 'product v2'
    )

    Write-DevKitTextFile -Path $Fixture.ProductFile -Content ($Content + [Environment]::NewLine)
    $null = Invoke-TestGit -RepositoryPath $Fixture.Root -Arguments @('add', '--', (Split-Path -Leaf $Fixture.ProductFile))
}

function Set-SyncCommitPrivateChange {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Fixture,
        [string]$Content = 'private change'
    )

    [System.IO.File]::AppendAllText($Fixture.PrivateFile, ([Environment]::NewLine + $Content + [Environment]::NewLine))
    $Setup = Invoke-DevKit -Arguments @('setup', '-Path', $Fixture.Root)
    if ($Setup.ExitCode -ne 0) { throw "Private change setup failed: $($Setup.Output)" }
    $null = Invoke-TestGit -RepositoryPath $Fixture.Repo -Arguments @('add', '-A')
}

function Get-SyncCommitTransient {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)]$Fixture)

    return @(Get-ChildItem -LiteralPath (Join-Path $Fixture.Repo 'sync') -Directory -Filter 'commit-*' -ErrorAction SilentlyContinue)
}

function Get-SyncCommitBackups {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)]$Fixture)

    return @(Get-ChildItem -LiteralPath (Join-Path $Fixture.Repo 'backups') -Directory -Filter 'sync-commit-*' -ErrorAction SilentlyContinue)
}

Write-Host 'Test: commit approval plan is read-only' -ForegroundColor Cyan
$PlanFixture = New-SyncCommitFixture -Name 'sync-commit-plan'
Set-SyncCommitProductChange -Fixture $PlanFixture
$PlanOldProduct = Get-SyncCommitHead -RepositoryPath $PlanFixture.Root
$PlanOldPrivate = Get-SyncCommitHead -RepositoryPath $PlanFixture.Repo
$PlanOldCheckpoint = Get-SyncCommitRef -RepositoryPath $PlanFixture.Repo -Ref 'refs/devkit-sync/state'
$PlanIndexHash = Get-DevKitFileHash -Path (Join-Path $PlanFixture.Root '.git/index')
$Plan = Invoke-DevKit -Arguments @('sync', '-Path', $PlanFixture.Root, '-SyncAction', 'commit', '-Message', 'Plan message')
Write-Check -Condition ($Plan.ExitCode -eq 3) -Message "commit plan without approval exits 3: $($Plan.Output)"
Write-Check -Condition ($Plan.Output -match 'Plan: commit' -and $Plan.Output -match 'Action: commit') -Message 'commit plan prints its action'
Write-Check -Condition ($Plan.Output -match 'Message: Plan message') -Message 'commit plan prints the shared message'
Write-Check -Condition ($Plan.Output -match 'Affected repositories: product') -Message 'commit plan prints affected repository ids'
Write-Check -Condition ($Plan.Output -match ([regex]::Escape("product  role=root kind=git branch=$($PlanFixture.ProductBranch) head=$PlanOldProduct staged-tree=") + '[0-9a-f]{40}')) -Message 'commit plan prints branch, current HEAD and staged tree'
Write-Check -Condition ($Plan.Output -match 'Metadata: operation=commit scope=<empty> target=<empty> commits=product; message stored: no') -Message 'commit plan prints metadata intent'
Write-Check -Condition ($Plan.Output -match 'Expected state: paired') -Message 'commit plan prints the expected state'
Write-Check -Condition ($Plan.Output -match 'Rerun with -Approve') -Message 'commit plan asks for explicit approval'
$PlanProductAfter = Get-SyncCommitHead -RepositoryPath $PlanFixture.Root
$PlanPrivateAfter = Get-SyncCommitHead -RepositoryPath $PlanFixture.Repo
$PlanCheckpointAfter = Get-SyncCommitRef -RepositoryPath $PlanFixture.Repo -Ref 'refs/devkit-sync/state'
$PlanIndexAfter = Get-DevKitFileHash -Path (Join-Path $PlanFixture.Root '.git/index')
Write-Check -Condition ($PlanProductAfter -eq $PlanOldProduct -and $PlanPrivateAfter -eq $PlanOldPrivate -and $PlanCheckpointAfter -eq $PlanOldCheckpoint) -Message 'unapproved commit plan leaves every ref unchanged'
Write-Check -Condition ($PlanIndexAfter -eq $PlanIndexHash) -Message 'unapproved commit plan does not rewrite the product index'
Write-Check -Condition (@(Get-SyncCommitTransient -Fixture $PlanFixture).Count -eq 0 -and @(Get-SyncCommitBackups -Fixture $PlanFixture).Count -eq 0 -and -not (Test-Path -LiteralPath (Join-Path $PlanFixture.Repo 'sync/operation.lock'))) -Message 'unapproved commit plan writes no transient state or lock'

$MissingMessage = Invoke-DevKit -Arguments @('sync', '-Path', $PlanFixture.Root, '-SyncAction', 'commit')
Write-Check -Condition ($MissingMessage.ExitCode -eq 1 -and $MissingMessage.Output -match 'Pass -Message') -Message "commit requires a non-empty message: $($MissingMessage.Output)"
$ScopeCommit = Invoke-DevKit -Arguments @('sync', '-Path', $PlanFixture.Root, '-SyncAction', 'commit', '-Message', 'Scope message', '-Scope', 'product')
Write-Check -Condition ($ScopeCommit.ExitCode -eq 1 -and $ScopeCommit.Output -match 'does not accept -Scope') -Message "commit rejects a scope argument: $($ScopeCommit.Output)"
$PreserveCommit = Invoke-DevKit -Arguments @('sync', '-Path', $PlanFixture.Root, '-SyncAction', 'commit', '-Message', 'Preserve message', '-PreserveLocal')
Write-Check -Condition ($PreserveCommit.ExitCode -eq 1 -and $PreserveCommit.Output -match 'does not accept -PreserveLocal') -Message "commit rejects -PreserveLocal: $($PreserveCommit.Output)"

Write-Host ''
Write-Host 'Test: product-only commit' -ForegroundColor Cyan
$ProductFixture = New-SyncCommitFixture -Name 'sync-commit-product'
Set-SyncCommitProductChange -Fixture $ProductFixture
$ProductOld = Get-SyncCommitHead -RepositoryPath $ProductFixture.Root
$ProductOldPrivate = Get-SyncCommitHead -RepositoryPath $ProductFixture.Repo
$ProductOldCheckpoint = Get-SyncCommitRef -RepositoryPath $ProductFixture.Repo -Ref 'refs/devkit-sync/state'
$ProductCommit = Invoke-DevKit -Arguments @('sync', '-Path', $ProductFixture.Root, '-SyncAction', 'commit', '-Message', 'Product change message', '-Approve')
Write-Check -Condition ($ProductCommit.ExitCode -eq 0) -Message "product commit succeeds: $($ProductCommit.Output)"
$ProductNew = Get-SyncCommitHead -RepositoryPath $ProductFixture.Root
$ProductNewPrivate = Get-SyncCommitHead -RepositoryPath $ProductFixture.Repo
$ProductMetadata = Get-SyncCommitRef -RepositoryPath $ProductFixture.Repo -Ref 'refs/devkit-sync/state'
$ProductCheckpoint = Get-SyncCommitCheckpoint -RepositoryPath $ProductFixture.Repo
$ProductParent = Get-SyncCommitRef -RepositoryPath $ProductFixture.Root -Ref 'HEAD^'
$ProductMetadataParent = Get-SyncCommitRef -RepositoryPath $ProductFixture.Repo -Ref 'refs/devkit-sync/state^'
$ProductMetadataSubject = ((Invoke-TestGit -RepositoryPath $ProductFixture.Repo -Arguments @('log', '-1', '--format=%s', 'refs/devkit-sync/state')).Output -join "`n").Trim()
$ProductJson = (Invoke-TestGit -RepositoryPath $ProductFixture.Repo -Arguments @('show', 'refs/devkit-sync/state:checkpoint.json')).Output -join "`n"
Write-Check -Condition ($ProductNew -ne $ProductOld -and $ProductParent -eq $ProductOld) -Message 'product commit creates one commit on top of the old HEAD'
Write-Check -Condition ((Get-SyncCommitMessage -RepositoryPath $ProductFixture.Root) -eq 'Product change message') -Message 'product commit uses the requested message'
Write-Check -Condition ($ProductNewPrivate -eq $ProductOldPrivate) -Message 'product-only commit leaves the private repository unchanged'
Write-Check -Condition ($ProductCommit.Output -match 'Commit completed\.' -and $ProductCommit.Output -match ([regex]::Escape("  product  $($ProductFixture.ProductBranch)  $ProductOld -> $ProductNew"))) -Message 'product commit prints old and new product HEADs'
Write-Check -Condition ($ProductCommit.Output -match ([regex]::Escape("Metadata: $ProductMetadata")) -and $ProductCommit.Output -match 'State: paired') -Message 'product commit prints metadata and resulting state'
Write-Check -Condition ($ProductCheckpoint.schema -eq 1 -and $ProductCheckpoint.operation -eq 'commit' -and [string]$ProductCheckpoint.scope -eq '' -and [string]$ProductCheckpoint.target -eq '') -Message 'commit checkpoint is schema 1 with empty scope and target'
Write-Check -Condition ([string]$ProductCheckpoint.parent -eq $ProductOldCheckpoint -and $ProductMetadataParent -eq $ProductOldCheckpoint) -Message 'commit checkpoint appends to the previous checkpoint'
Write-Check -Condition (@($ProductCheckpoint.commits).Count -eq 1 -and [string]@($ProductCheckpoint.commits)[0].id -eq 'product' -and [string]@($ProductCheckpoint.commits)[0].previous -eq $ProductOld -and [string]@($ProductCheckpoint.commits)[0].head -eq $ProductNew) -Message 'commit checkpoint records product previous and head ids'
Write-Check -Condition ([string]$ProductCheckpoint.product.head -eq $ProductNew -and [string]$ProductCheckpoint.devkit.head -eq $ProductOldPrivate) -Message 'commit checkpoint records both workspace heads'
Write-Check -Condition ($ProductJson -notmatch [regex]::Escape('Product change message') -and $ProductMetadataSubject -notmatch [regex]::Escape('Product change message')) -Message 'commit metadata never stores the user message'
Write-Check -Condition ([string]::IsNullOrWhiteSpace((Get-SyncCommitStatus -RepositoryPath $ProductFixture.Root)) -and [string]::IsNullOrWhiteSpace((Get-SyncCommitStatus -RepositoryPath $ProductFixture.Repo))) -Message 'product commit leaves both worktrees clean'
Write-Check -Condition (@(Get-SyncCommitTransient -Fixture $ProductFixture).Count -eq 0 -and @(Get-SyncCommitBackups -Fixture $ProductFixture).Count -eq 0 -and -not (Test-Path -LiteralPath (Join-Path $ProductFixture.Repo 'sync/operation.lock'))) -Message 'successful product commit removes transient state and the operation lock'
$ProductStatus = Invoke-DevKit -Arguments @('sync', '-Path', $ProductFixture.Root, '-SyncAction', 'status')
$ProductValidate = Invoke-DevKit -Arguments @('validate', '-Path', $ProductFixture.Root)
Write-Check -Condition ($ProductStatus.ExitCode -eq 0 -and $ProductStatus.Output -match 'State: paired') -Message 'product commit leaves a paired workspace'
Write-Check -Condition ($ProductValidate.ExitCode -eq 0) -Message 'product commit passes ordinary validation'

Write-Host ''
Write-Host 'Test: private-only commit' -ForegroundColor Cyan
$PrivateFixture = New-SyncCommitFixture -Name 'sync-commit-private'
Set-SyncCommitPrivateChange -Fixture $PrivateFixture
$PrivateOldProduct = Get-SyncCommitHead -RepositoryPath $PrivateFixture.Root
$PrivateOld = Get-SyncCommitHead -RepositoryPath $PrivateFixture.Repo
$PrivateCommit = Invoke-DevKit -Arguments @('sync', '-Path', $PrivateFixture.Root, '-SyncAction', 'commit', '-Message', 'Private change message', '-Approve')
Write-Check -Condition ($PrivateCommit.ExitCode -eq 0) -Message "private commit succeeds: $($PrivateCommit.Output)"
$PrivateNew = Get-SyncCommitHead -RepositoryPath $PrivateFixture.Repo
$PrivateNewProduct = Get-SyncCommitHead -RepositoryPath $PrivateFixture.Root
$PrivateCheckpoint = Get-SyncCommitCheckpoint -RepositoryPath $PrivateFixture.Repo
Write-Check -Condition ($PrivateNew -ne $PrivateOld -and $PrivateNewProduct -eq $PrivateOldProduct) -Message 'private commit moves only the private branch'
Write-Check -Condition ((Get-SyncCommitMessage -RepositoryPath $PrivateFixture.Repo) -eq 'Private change message') -Message 'private commit uses the requested message'
Write-Check -Condition ($PrivateCommit.Output -match ([regex]::Escape("  devkit  $($PrivateFixture.PrivateBranch)  $PrivateOld -> $PrivateNew")) -and $PrivateCommit.Output -match 'State: paired') -Message 'private commit prints the private HEAD transition'
Write-Check -Condition (@($PrivateCheckpoint.commits).Count -eq 1 -and [string]@($PrivateCheckpoint.commits)[0].id -eq 'devkit' -and [string]$PrivateCheckpoint.devkit.head -eq $PrivateNew -and [string]$PrivateCheckpoint.product.head -eq $PrivateOldProduct) -Message 'private commit checkpoint records the private transition'
Write-Check -Condition ([string]::IsNullOrWhiteSpace((Get-SyncCommitStatus -RepositoryPath $PrivateFixture.Root)) -and [string]::IsNullOrWhiteSpace((Get-SyncCommitStatus -RepositoryPath $PrivateFixture.Repo))) -Message 'private commit leaves both worktrees clean'

Write-Host ''
Write-Host 'Test: coordinated product and private commit' -ForegroundColor Cyan
$CoordinatedFixture = New-SyncCommitFixture -Name 'sync-commit-coordinated'
Set-SyncCommitProductChange -Fixture $CoordinatedFixture -Content 'coordinated product'
Set-SyncCommitPrivateChange -Fixture $CoordinatedFixture -Content 'coordinated private'
$CoordinatedOldProduct = Get-SyncCommitHead -RepositoryPath $CoordinatedFixture.Root
$CoordinatedOldPrivate = Get-SyncCommitHead -RepositoryPath $CoordinatedFixture.Repo
$CoordinatedCommit = Invoke-DevKit -Arguments @('sync', '-Path', $CoordinatedFixture.Root, '-SyncAction', 'commit', '-Message', 'Shared coordinated message', '-Approve')
Write-Check -Condition ($CoordinatedCommit.ExitCode -eq 0) -Message "coordinated commit succeeds: $($CoordinatedCommit.Output)"
$CoordinatedNewProduct = Get-SyncCommitHead -RepositoryPath $CoordinatedFixture.Root
$CoordinatedNewPrivate = Get-SyncCommitHead -RepositoryPath $CoordinatedFixture.Repo
$CoordinatedCheckpoint = Get-SyncCommitCheckpoint -RepositoryPath $CoordinatedFixture.Repo
Write-Check -Condition ($CoordinatedNewProduct -ne $CoordinatedOldProduct -and $CoordinatedNewPrivate -ne $CoordinatedOldPrivate) -Message 'coordinated commit moves both branches'
Write-Check -Condition ((Get-SyncCommitMessage -RepositoryPath $CoordinatedFixture.Root) -eq 'Shared coordinated message' -and (Get-SyncCommitMessage -RepositoryPath $CoordinatedFixture.Repo) -eq 'Shared coordinated message') -Message 'coordinated commit uses the same message in both repositories'
Write-Check -Condition ($CoordinatedCommit.Output -match '  product  ' -and $CoordinatedCommit.Output -match '  devkit  ' -and $CoordinatedCommit.Output -match 'State: paired') -Message 'coordinated commit reports both HEAD transitions'
Write-Check -Condition (@($CoordinatedCheckpoint.commits).Count -eq 2 -and [string]@($CoordinatedCheckpoint.commits)[0].id -eq 'product' -and [string]@($CoordinatedCheckpoint.commits)[1].id -eq 'devkit') -Message 'coordinated checkpoint records product before private'
Write-Check -Condition ([string]@($CoordinatedCheckpoint.commits)[0].previous -eq $CoordinatedOldProduct -and [string]@($CoordinatedCheckpoint.commits)[0].head -eq $CoordinatedNewProduct -and [string]@($CoordinatedCheckpoint.commits)[1].previous -eq $CoordinatedOldPrivate -and [string]@($CoordinatedCheckpoint.commits)[1].head -eq $CoordinatedNewPrivate) -Message 'coordinated checkpoint records each previous and head id'
Write-Check -Condition ([string]::IsNullOrWhiteSpace((Get-SyncCommitStatus -RepositoryPath $CoordinatedFixture.Root)) -and [string]::IsNullOrWhiteSpace((Get-SyncCommitStatus -RepositoryPath $CoordinatedFixture.Repo))) -Message 'coordinated commit leaves both worktrees clean'

Write-Host ''
Write-Host 'Test: child-only commit and pin drift' -ForegroundColor Cyan
$ChildFixture = New-SyncCommitSubmoduleFixture -Name 'sync-commit-child'
Write-DevKitTextFile -Path $ChildFixture.ChildFile -Content ('child v2' + [Environment]::NewLine)
$null = Invoke-TestGit -RepositoryPath $ChildFixture.Child -Arguments @('add', 'child.txt')
$ChildOldProduct = Get-SyncCommitHead -RepositoryPath $ChildFixture.Root
$ChildOld = Get-SyncCommitHead -RepositoryPath $ChildFixture.Child
$ChildCommit = Invoke-DevKit -Arguments @('sync', '-Path', $ChildFixture.Root, '-SyncAction', 'commit', '-Message', 'Child change message', '-Approve')
Write-Check -Condition ($ChildCommit.ExitCode -eq 0) -Message "child-only commit succeeds: $($ChildCommit.Output)"
$ChildNew = Get-SyncCommitHead -RepositoryPath $ChildFixture.Child
$ChildNewProduct = Get-SyncCommitHead -RepositoryPath $ChildFixture.Root
$ChildCheckpoint = Get-SyncCommitCheckpoint -RepositoryPath $ChildFixture.Repo
$ChildPin = ((Invoke-TestGit -RepositoryPath $ChildFixture.Root -Arguments @('ls-tree', 'HEAD', '--', 'child')).Output -join "`n")
Write-Check -Condition ($ChildNew -ne $ChildOld -and $ChildNewProduct -eq $ChildOldProduct) -Message 'child commit moves only the child branch'
Write-Check -Condition ($ChildCommit.Output -match ([regex]::Escape("  child  $($ChildFixture.ChildBranch)  $ChildOld -> $ChildNew")) -and $ChildCommit.Output -match 'State: pin-drift') -Message 'child commit reports the child transition and pin drift'
Write-Check -Condition ($ChildPin -match ('^160000 commit ' + $ChildOld + '\s+child$')) -Message 'child commit never moves the root gitlink pin'
Write-Check -Condition (@($ChildCheckpoint.commits).Count -eq 1 -and [string]@($ChildCheckpoint.commits)[0].id -eq 'child' -and [string]@($ChildCheckpoint.commits)[0].previous -eq $ChildOld -and [string]@($ChildCheckpoint.commits)[0].head -eq $ChildNew) -Message 'child checkpoint records the child transition'
Write-Check -Condition ([string]$ChildCheckpoint.product.head -eq $ChildOldProduct -and [string]$ChildCheckpoint.repositories[0].head -eq $ChildNew -and [string]$ChildCheckpoint.repositories[0].pin -eq $ChildOld) -Message 'child checkpoint reports the unchanged product and stale pin'
Set-SyncCommitProductChange -Fixture $ChildFixture -Content 'product after child commit'
$ChildDriftPlan = Invoke-DevKit -Arguments @('sync', '-Path', $ChildFixture.Root, '-SyncAction', 'commit', '-Message', 'Drift message')
Write-Check -Condition ($ChildDriftPlan.ExitCode -eq 4 -and $ChildDriftPlan.Output -match 'existing submodule pin drift') -Message "commit refuses to build on existing pin drift: $($ChildDriftPlan.Output)"
Write-Check -Condition ((Get-SyncCommitHead -RepositoryPath $ChildFixture.Root) -eq $ChildOldProduct -and (Get-SyncCommitHead -RepositoryPath $ChildFixture.Child) -eq $ChildNew) -Message 'pin drift refusal leaves the product and child heads unchanged'

Write-Host ''
Write-Host 'Test: unaffected dirty repository reports dirty state' -ForegroundColor Cyan
$DirtyFixture = New-SyncCommitSubmoduleFixture -Name 'sync-commit-dirty'
Write-DevKitTextFile -Path $DirtyFixture.ChildFile -Content ('child dirty worktree' + [Environment]::NewLine)
Set-SyncCommitProductChange -Fixture $DirtyFixture -Content 'product with dirty child'
$DirtyOldProduct = Get-SyncCommitHead -RepositoryPath $DirtyFixture.Root
$DirtyOldChild = Get-SyncCommitHead -RepositoryPath $DirtyFixture.Child
$DirtyOldPrivate = Get-SyncCommitHead -RepositoryPath $DirtyFixture.Repo
$DirtyPlan = Invoke-DevKit -Arguments @('sync', '-Path', $DirtyFixture.Root, '-SyncAction', 'commit', '-Message', 'Dirty workspace')
Write-Check -Condition ($DirtyPlan.ExitCode -eq 3 -and $DirtyPlan.Output -match 'Expected state: dirty') -Message "commit plan reports the dirty expected state: $($DirtyPlan.Output)"
$DirtyCommit = Invoke-DevKit -Arguments @('sync', '-Path', $DirtyFixture.Root, '-SyncAction', 'commit', '-Message', 'Dirty workspace', '-Approve')
Write-Check -Condition ($DirtyCommit.ExitCode -eq 0 -and $DirtyCommit.Output -match 'State: dirty') -Message "commit allows an unaffected dirty repository: $($DirtyCommit.Output)"
$DirtyNewProduct = Get-SyncCommitHead -RepositoryPath $DirtyFixture.Root
$DirtyCheckpoint = Get-SyncCommitCheckpoint -RepositoryPath $DirtyFixture.Repo
Write-Check -Condition ($DirtyNewProduct -ne $DirtyOldProduct -and (Get-SyncCommitHead -RepositoryPath $DirtyFixture.Child) -eq $DirtyOldChild -and (Get-SyncCommitHead -RepositoryPath $DirtyFixture.Repo) -eq $DirtyOldPrivate) -Message 'dirty-state commit moves only the affected product repository'
Write-Check -Condition ((Get-SyncCommitStatus -RepositoryPath $DirtyFixture.Child) -match 'child\.txt') -Message 'dirty-state commit leaves the unaffected dirty worktree untouched'
Write-Check -Condition (@($DirtyCheckpoint.commits).Count -eq 1 -and [string]@($DirtyCheckpoint.commits)[0].id -eq 'product' -and [string]$DirtyCheckpoint.product.head -eq $DirtyNewProduct) -Message 'dirty-state checkpoint records the product commit'

Write-Host ''
Write-Host 'Test: staged gitlink refusal' -ForegroundColor Cyan
$GitlinkFixture = New-SyncCommitSubmoduleFixture -Name 'sync-commit-gitlink'
Write-DevKitTextFile -Path $GitlinkFixture.ChildFile -Content ('child v2' + [Environment]::NewLine)
$null = Invoke-TestGit -RepositoryPath $GitlinkFixture.Child -Arguments @('add', 'child.txt')
$null = Invoke-TestGit -RepositoryPath $GitlinkFixture.Child -Arguments @('commit', '-m', 'Child v2')
$null = Invoke-TestGit -RepositoryPath $GitlinkFixture.Root -Arguments @('add', 'child')
$GitlinkOldProduct = Get-SyncCommitHead -RepositoryPath $GitlinkFixture.Root
$GitlinkOldCheckpoint = Get-SyncCommitRef -RepositoryPath $GitlinkFixture.Repo -Ref 'refs/devkit-sync/state'
$GitlinkPlan = Invoke-DevKit -Arguments @('sync', '-Path', $GitlinkFixture.Root, '-SyncAction', 'commit', '-Message', 'Gitlink message')
Write-Check -Condition ($GitlinkPlan.ExitCode -eq 4 -and $GitlinkPlan.Output -match 'staged gitlink changes for configured children') -Message "commit refuses staged configured-child gitlinks: $($GitlinkPlan.Output)"
Write-Check -Condition ((Get-SyncCommitHead -RepositoryPath $GitlinkFixture.Root) -eq $GitlinkOldProduct -and (Get-SyncCommitRef -RepositoryPath $GitlinkFixture.Repo -Ref 'refs/devkit-sync/state') -eq $GitlinkOldCheckpoint) -Message 'staged gitlink refusal writes no refs'

Write-Host ''
Write-Host 'Test: empty and unstaged change refusals' -ForegroundColor Cyan
$NoChangeFixture = New-SyncCommitFixture -Name 'sync-commit-no-change'
$NoChangePlan = Invoke-DevKit -Arguments @('sync', '-Path', $NoChangeFixture.Root, '-SyncAction', 'commit', '-Message', 'No change')
Write-Check -Condition ($NoChangePlan.ExitCode -eq 4 -and $NoChangePlan.Output -match 'requires at least one non-empty staged change') -Message "commit refuses a workspace without staged changes: $($NoChangePlan.Output)"
$UnstagedFixture = New-SyncCommitFixture -Name 'sync-commit-unstaged'
Write-DevKitTextFile -Path $UnstagedFixture.ProductFile -Content ('unstaged product' + [Environment]::NewLine)
$UnstagedPlan = Invoke-DevKit -Arguments @('sync', '-Path', $UnstagedFixture.Root, '-SyncAction', 'commit', '-Message', 'Unstaged')
Write-Check -Condition ($UnstagedPlan.ExitCode -eq 4 -and $UnstagedPlan.Output -match 'requires at least one non-empty staged change') -Message "commit ignores unstaged-only changes: $($UnstagedPlan.Output)"
$EmptyFixture = New-SyncCommitFixture -Name 'sync-commit-empty'
Write-DevKitTextFile -Path (Join-Path $EmptyFixture.Root 'intent.txt') -Content ('intent content' + [Environment]::NewLine)
$null = Invoke-TestGit -RepositoryPath $EmptyFixture.Root -Arguments @('add', '-N', 'intent.txt')
$EmptyPlan = Invoke-DevKit -Arguments @('sync', '-Path', $EmptyFixture.Root, '-SyncAction', 'commit', '-Message', 'Empty')
Write-Check -Condition ($EmptyPlan.ExitCode -eq 4 -and $EmptyPlan.Output -match 'staged tree equal to its parent tree') -Message "commit refuses a staged tree equal to its parent: $($EmptyPlan.Output)"
$MixedFixture = New-SyncCommitFixture -Name 'sync-commit-mixed'
Set-SyncCommitProductChange -Fixture $MixedFixture -Content 'staged product'
[System.IO.File]::AppendAllText($MixedFixture.ProductFile, ('unstaged tail' + [Environment]::NewLine))
$MixedPlan = Invoke-DevKit -Arguments @('sync', '-Path', $MixedFixture.Root, '-SyncAction', 'commit', '-Message', 'Mixed')
Write-Check -Condition ($MixedPlan.ExitCode -eq 4 -and $MixedPlan.Output -match "no unstaged tracked changes in affected repository 'product'") -Message "commit refuses unstaged changes in an affected repository: $($MixedPlan.Output)"

Write-Host ''
Write-Host 'Test: commit preflight refusals' -ForegroundColor Cyan
$DetachedFixture = New-SyncCommitFixture -Name 'sync-commit-detached'
Set-SyncCommitProductChange -Fixture $DetachedFixture
$null = Invoke-TestGit -RepositoryPath $DetachedFixture.Root -Arguments @('checkout', '--detach', 'HEAD')
$DetachedPlan = Invoke-DevKit -Arguments @('sync', '-Path', $DetachedFixture.Root, '-SyncAction', 'commit', '-Message', 'Detached')
Write-Check -Condition ($DetachedPlan.ExitCode -eq 4 -and $DetachedPlan.Output -match 'attached Git branches and resolved HEADs') -Message "commit refuses a detached HEAD: $($DetachedPlan.Output)"
$InProgressFixture = New-SyncCommitFixture -Name 'sync-commit-in-progress'
Set-SyncCommitProductChange -Fixture $InProgressFixture
Write-DevKitTextFile -Path (Join-Path $InProgressFixture.Root '.git/MERGE_HEAD') -Content ($InProgressFixture.ProductHead + [Environment]::NewLine)
$InProgressPlan = Invoke-DevKit -Arguments @('sync', '-Path', $InProgressFixture.Root, '-SyncAction', 'commit', '-Message', 'In progress')
Write-Check -Condition ($InProgressPlan.ExitCode -eq 4 -and $InProgressPlan.Output -match 'no merge, rebase, cherry-pick or revert in progress') -Message "commit refuses an in-progress Git operation: $($InProgressPlan.Output)"
$DuplicateFixture = New-SyncCommitFixture -Name 'sync-commit-duplicate'
Set-SyncCommitProductChange -Fixture $DuplicateFixture
Set-TestConfig -Path (Join-Path $DuplicateFixture.Repo 'config.json') -Mutate {
    param($Config)
    $Config.repositories = @(
        [pscustomobject]@{ id = 'dup'; path = '.devkit/profile'; kind = 'directory'; required = $true },
        [pscustomobject]@{ id = 'dup'; path = '.devkit/profile'; kind = 'directory'; required = $true }
    )
}
$DuplicatePlan = Invoke-DevKit -Arguments @('sync', '-Path', $DuplicateFixture.Root, '-SyncAction', 'commit', '-Message', 'Duplicate')
Write-Check -Condition ($DuplicatePlan.ExitCode -eq 4 -and $DuplicatePlan.Output -match "duplicate repository id 'dup'") -Message "commit refuses duplicate repository identities: $($DuplicatePlan.Output)"
$MissingCheckpointFixture = New-SyncCommitFixture -Name 'sync-commit-missing-checkpoint'
Set-SyncCommitProductChange -Fixture $MissingCheckpointFixture
$null = Invoke-TestGit -RepositoryPath $MissingCheckpointFixture.Repo -Arguments @('update-ref', '-d', 'refs/devkit-sync/state')
$MissingCheckpointPlan = Invoke-DevKit -Arguments @('sync', '-Path', $MissingCheckpointFixture.Root, '-SyncAction', 'commit', '-Message', 'Missing checkpoint')
Write-Check -Condition ($MissingCheckpointPlan.ExitCode -eq 4 -and $MissingCheckpointPlan.Output -match 'requires an existing sync metadata checkpoint') -Message "commit refuses a workspace without a checkpoint: $($MissingCheckpointPlan.Output)"
$IdentityFixture = New-SyncCommitFixture -Name 'sync-commit-identity'
Set-SyncCommitProductChange -Fixture $IdentityFixture
$null = Invoke-TestGit -RepositoryPath $IdentityFixture.Root -Arguments @('config', 'user.name', ' ')
$IdentityCommit = Invoke-DevKit -Arguments @('sync', '-Path', $IdentityFixture.Root, '-SyncAction', 'commit', '-Message', 'Identity', '-Approve')
Write-Check -Condition ($IdentityCommit.ExitCode -eq 4 -and $IdentityCommit.Output -match 'Could not create the commit object') -Message "commit surfaces Git's identity error without preflight introspection: $($IdentityCommit.Output)"
Write-Check -Condition ($IdentityCommit.Output -match 'No commits were created') -Message "unresolvable identity creates no commits: $($IdentityCommit.Output)"
Write-Check -Condition ((Get-SyncCommitHead -RepositoryPath $IdentityFixture.Root) -eq $IdentityFixture.ProductHead) -Message 'unresolvable identity leaves the product branch unchanged'
$PinFixture = New-SyncCommitSubmoduleFixture -Name 'sync-commit-existing-pin-drift'
Write-DevKitTextFile -Path $PinFixture.ChildFile -Content ('child drift' + [Environment]::NewLine)
$null = Invoke-TestGit -RepositoryPath $PinFixture.Child -Arguments @('add', 'child.txt')
$null = Invoke-TestGit -RepositoryPath $PinFixture.Child -Arguments @('commit', '-m', 'Child drift')
Set-SyncCommitProductChange -Fixture $PinFixture -Content 'product with drift'
$PinPlan = Invoke-DevKit -Arguments @('sync', '-Path', $PinFixture.Root, '-SyncAction', 'commit', '-Message', 'Pin drift')
Write-Check -Condition ($PinPlan.ExitCode -eq 4 -and $PinPlan.Output -match 'existing submodule pin drift') -Message "commit refuses existing pin drift: $($PinPlan.Output)"

Write-Host ''
Write-Host 'Test: commit never executes hooks or signing programs' -ForegroundColor Cyan
$HookFixture = New-SyncCommitFixture -Name 'sync-commit-hooks'
Set-SyncCommitProductChange -Fixture $HookFixture
$HookMarker = Join-Path $TestRoot 'sync-commit-hook-marker.txt'
$HookScript = "#!/bin/sh`necho hook-ran > `"$($HookMarker -replace '\\', '/')`"`nexit 1`n"
foreach ($Name in @('pre-commit', 'prepare-commit-msg', 'commit-msg', 'post-commit')) {
    Write-DevKitTextFile -Path (Join-Path $HookFixture.Root ('.git/hooks/' + $Name)) -Content $HookScript
    Write-DevKitTextFile -Path (Join-Path $HookFixture.Repo ('.git/hooks/' + $Name)) -Content $HookScript
}
$null = Invoke-TestGit -RepositoryPath $HookFixture.Root -Arguments @('config', 'core.hooksPath', '.git/hooks')
$null = Invoke-TestGit -RepositoryPath $HookFixture.Repo -Arguments @('config', 'core.hooksPath', '.git/hooks')
$null = Invoke-TestGit -RepositoryPath $HookFixture.Root -Arguments @('config', 'commit.gpgsign', 'true')
$null = Invoke-TestGit -RepositoryPath $HookFixture.Repo -Arguments @('config', 'commit.gpgsign', 'true')
$HookCommit = Invoke-DevKit -Arguments @('sync', '-Path', $HookFixture.Root, '-SyncAction', 'commit', '-Message', 'Hook-free commit', '-Approve')
Write-Check -Condition ($HookCommit.ExitCode -eq 0) -Message "commit succeeds with hooks configured: $($HookCommit.Output)"
Write-Check -Condition (-not (Test-Path -LiteralPath $HookMarker)) -Message 'commit does not execute client-side hooks or signing programs'

Write-Host ''
Write-Host 'Test: ref-update failure rolls back' -ForegroundColor Cyan
$RefFailureFixture = New-SyncCommitFixture -Name 'sync-commit-ref-failure'
Set-SyncCommitProductChange -Fixture $RefFailureFixture
Set-SyncCommitPrivateChange -Fixture $RefFailureFixture
$RefFailureOldProduct = Get-SyncCommitHead -RepositoryPath $RefFailureFixture.Root
$RefFailureOldPrivate = Get-SyncCommitHead -RepositoryPath $RefFailureFixture.Repo
$RefFailureOldCheckpoint = Get-SyncCommitRef -RepositoryPath $RefFailureFixture.Repo -Ref 'refs/devkit-sync/state'
$RefFailureLockDirectory = Join-Path $RefFailureFixture.Repo '.git/refs/heads'
New-Item -ItemType Directory -Path $RefFailureLockDirectory -Force | Out-Null
$RefFailureLock = Join-Path $RefFailureLockDirectory ($RefFailureFixture.PrivateBranch + '.lock')
Write-DevKitTextFile -Path $RefFailureLock -Content ''
$RefFailure = Invoke-DevKit -Arguments @('sync', '-Path', $RefFailureFixture.Root, '-SyncAction', 'commit', '-Message', 'Ref failure', '-Approve')
Remove-Item -LiteralPath $RefFailureLock -Force
Write-Check -Condition ($RefFailure.ExitCode -eq 4 -and $RefFailure.Output -match 'Could not update branch') -Message "injected ref failure reports the failing branch: $($RefFailure.Output)"
Write-Check -Condition ($RefFailure.Output -match 'Rollback completed\. Restored repositories: product\.' -and $RefFailure.Output -match 'Metadata: unchanged') -Message 'ref failure rolls back the already-updated repository'
Write-Check -Condition ((Get-SyncCommitHead -RepositoryPath $RefFailureFixture.Root) -eq $RefFailureOldProduct -and (Get-SyncCommitHead -RepositoryPath $RefFailureFixture.Repo) -eq $RefFailureOldPrivate -and (Get-SyncCommitRef -RepositoryPath $RefFailureFixture.Repo -Ref 'refs/devkit-sync/state') -eq $RefFailureOldCheckpoint) -Message 'ref failure restores both branches and the previous checkpoint'
Write-Check -Condition ((Get-SyncCommitStatus -RepositoryPath $RefFailureFixture.Root) -match 'product-file\.txt' -and (Get-SyncCommitStatus -RepositoryPath $RefFailureFixture.Repo) -match 'profile/AGENTS\.md') -Message 'ref failure restores the staged changes'
Write-Check -Condition (@(Get-SyncCommitTransient -Fixture $RefFailureFixture).Count -eq 0 -and @(Get-SyncCommitBackups -Fixture $RefFailureFixture).Count -eq 0 -and -not (Test-Path -LiteralPath (Join-Path $RefFailureFixture.Repo 'sync/operation.lock'))) -Message 'complete ref rollback removes transient state and the lock'

Write-Host ''
Write-Host 'Test: metadata-write failure rolls back' -ForegroundColor Cyan
$MetadataFailureFixture = New-SyncCommitFixture -Name 'sync-commit-metadata-failure'
Set-SyncCommitProductChange -Fixture $MetadataFailureFixture
Set-SyncCommitPrivateChange -Fixture $MetadataFailureFixture
$MetadataFailureOldProduct = Get-SyncCommitHead -RepositoryPath $MetadataFailureFixture.Root
$MetadataFailureOldPrivate = Get-SyncCommitHead -RepositoryPath $MetadataFailureFixture.Repo
$MetadataFailureOldCheckpoint = Get-SyncCommitRef -RepositoryPath $MetadataFailureFixture.Repo -Ref 'refs/devkit-sync/state'
$MetadataFailureRefDirectory = Join-Path $MetadataFailureFixture.Repo '.git/refs/devkit-sync'
New-Item -ItemType Directory -Path $MetadataFailureRefDirectory -Force | Out-Null
$MetadataFailureLock = Join-Path $MetadataFailureRefDirectory 'state.lock'
Write-DevKitTextFile -Path $MetadataFailureLock -Content ''
$MetadataFailure = Invoke-DevKit -Arguments @('sync', '-Path', $MetadataFailureFixture.Root, '-SyncAction', 'commit', '-Message', 'Metadata failure', '-Approve')
Remove-Item -LiteralPath $MetadataFailureLock -Force
Write-Check -Condition ($MetadataFailure.ExitCode -eq 4 -and $MetadataFailure.Output -match 'Could not update sync metadata ref') -Message "injected metadata failure reports the failing write: $($MetadataFailure.Output)"
Write-Check -Condition ($MetadataFailure.Output -match 'Rollback completed\. Restored repositories: product, devkit\.' -and $MetadataFailure.Output -match 'Metadata: unchanged') -Message 'metadata failure rolls back both repositories'
Write-Check -Condition ((Get-SyncCommitHead -RepositoryPath $MetadataFailureFixture.Root) -eq $MetadataFailureOldProduct -and (Get-SyncCommitHead -RepositoryPath $MetadataFailureFixture.Repo) -eq $MetadataFailureOldPrivate -and (Get-SyncCommitRef -RepositoryPath $MetadataFailureFixture.Repo -Ref 'refs/devkit-sync/state') -eq $MetadataFailureOldCheckpoint) -Message 'metadata failure restores both branches and the previous checkpoint'
Write-Check -Condition ((Get-SyncCommitStatus -RepositoryPath $MetadataFailureFixture.Root) -match 'product-file\.txt' -and (Get-SyncCommitStatus -RepositoryPath $MetadataFailureFixture.Repo) -match 'profile/AGENTS\.md') -Message 'metadata failure restores the staged changes'
Write-Check -Condition (@(Get-SyncCommitTransient -Fixture $MetadataFailureFixture).Count -eq 0 -and @(Get-SyncCommitBackups -Fixture $MetadataFailureFixture).Count -eq 0 -and -not (Test-Path -LiteralPath (Join-Path $MetadataFailureFixture.Repo 'sync/operation.lock'))) -Message 'metadata failure leaves no transient state or lock'

Write-Host ''
Write-Host 'Test: incomplete rollback retains backups' -ForegroundColor Cyan
$IncompleteFixture = New-SyncCommitFixture -Name 'sync-commit-incomplete'
Set-SyncCommitProductChange -Fixture $IncompleteFixture
$IncompleteOldProduct = Get-SyncCommitHead -RepositoryPath $IncompleteFixture.Root
$IncompleteOldPrivate = Get-SyncCommitHead -RepositoryPath $IncompleteFixture.Repo
$IncompleteOldCheckpoint = Get-SyncCommitRef -RepositoryPath $IncompleteFixture.Repo -Ref 'refs/devkit-sync/state'
$IncompleteIndexLock = Join-Path $IncompleteFixture.Root '.git/index.lock'
Write-DevKitTextFile -Path $IncompleteIndexLock -Content ''
$Incomplete = Invoke-DevKit -Arguments @('sync', '-Path', $IncompleteFixture.Root, '-SyncAction', 'commit', '-Message', 'Incomplete rollback', '-Approve')
Remove-Item -LiteralPath $IncompleteIndexLock -Force
$IncompleteBackups = @(Get-SyncCommitBackups -Fixture $IncompleteFixture)
Write-Check -Condition ($Incomplete.ExitCode -eq 4 -and $Incomplete.Output -match 'Rollback incomplete\.') -Message "incomplete rollback is reported with exit 4: $($Incomplete.Output)"
Write-Check -Condition ($Incomplete.Output -match 'product: touched=True refRestored=True indexRestored=True contentRestored=False' -and $Incomplete.Output -match 'Metadata: unchanged') -Message 'incomplete rollback names repository ref, index, content and metadata state'
Write-Check -Condition ($IncompleteBackups.Count -eq 1 -and (Test-Path -LiteralPath (Join-Path $IncompleteBackups[0].FullName 'rollback.txt')) -and (Test-Path -LiteralPath (Join-Path $IncompleteBackups[0].FullName 'product/index'))) -Message 'incomplete rollback retains the index backups and report'
Write-Check -Condition ($Incomplete.Output -match [regex]::Escape($IncompleteBackups[0].FullName)) -Message 'incomplete rollback reports the retained backup path'
Write-Check -Condition ((Get-SyncCommitHead -RepositoryPath $IncompleteFixture.Root) -eq $IncompleteOldProduct -and (Get-SyncCommitHead -RepositoryPath $IncompleteFixture.Repo) -eq $IncompleteOldPrivate -and (Get-SyncCommitRef -RepositoryPath $IncompleteFixture.Repo -Ref 'refs/devkit-sync/state') -eq $IncompleteOldCheckpoint) -Message 'incomplete rollback still restores the updated ref and metadata'
Write-Check -Condition ((Get-SyncCommitStatus -RepositoryPath $IncompleteFixture.Root) -match 'product-file\.txt') -Message 'incomplete rollback restores the staged index'
Write-Check -Condition (@(Get-SyncCommitTransient -Fixture $IncompleteFixture).Count -eq 0 -and -not (Test-Path -LiteralPath (Join-Path $IncompleteFixture.Repo 'sync/operation.lock'))) -Message 'incomplete rollback moves transient state out and releases the lock'

Write-Host ''
Write-Host 'Test: setup changes tracked files before commit creation' -ForegroundColor Cyan
$SetupChangeFixture = New-SyncCommitFixture -Name 'sync-commit-setup-change'
[System.IO.File]::AppendAllText($SetupChangeFixture.PrivateFile, ([Environment]::NewLine + 'unstaged profile change' + [Environment]::NewLine))
Set-SyncCommitProductChange -Fixture $SetupChangeFixture
$SetupChangeOldProduct = Get-SyncCommitHead -RepositoryPath $SetupChangeFixture.Root
$SetupChangeOldPrivate = Get-SyncCommitHead -RepositoryPath $SetupChangeFixture.Repo
$SetupChangeOldCheckpoint = Get-SyncCommitRef -RepositoryPath $SetupChangeFixture.Repo -Ref 'refs/devkit-sync/state'
$SetupChange = Invoke-DevKit -Arguments @('sync', '-Path', $SetupChangeFixture.Root, '-SyncAction', 'commit', '-Message', 'Setup change', '-Approve')
Write-Check -Condition ($SetupChange.ExitCode -eq 4 -and $SetupChange.Output -match 'changed tracked files in repository') -Message "commit refuses setup changes to tracked files: $($SetupChange.Output)"
Write-Check -Condition ($SetupChange.Output -match 'Stage or revert them' -and $SetupChange.Output -match 'No commits were created') -Message 'setup change refusal asks the user to stage or revert'
Write-Check -Condition ((Get-SyncCommitHead -RepositoryPath $SetupChangeFixture.Root) -eq $SetupChangeOldProduct -and (Get-SyncCommitHead -RepositoryPath $SetupChangeFixture.Repo) -eq $SetupChangeOldPrivate -and (Get-SyncCommitRef -RepositoryPath $SetupChangeFixture.Repo -Ref 'refs/devkit-sync/state') -eq $SetupChangeOldCheckpoint) -Message 'setup change refusal creates no commits or metadata'
Write-Check -Condition ((Get-SyncCommitStatus -RepositoryPath $SetupChangeFixture.Root) -match 'product-file\.txt') -Message 'setup change refusal preserves the staged product change'
$null = Invoke-TestGit -RepositoryPath $SetupChangeFixture.Repo -Arguments @('add', '-A')
$SetupChangeRetry = Invoke-DevKit -Arguments @('sync', '-Path', $SetupChangeFixture.Root, '-SyncAction', 'commit', '-Message', 'Setup change', '-Approve')
Write-Check -Condition ($SetupChangeRetry.ExitCode -eq 0 -and $SetupChangeRetry.Output -match 'State: paired') -Message "commit succeeds after the user stages setup-changed tracked files: $($SetupChangeRetry.Output)"
$SetupChangeNewProduct = Get-SyncCommitHead -RepositoryPath $SetupChangeFixture.Root
$SetupChangeNewPrivate = Get-SyncCommitHead -RepositoryPath $SetupChangeFixture.Repo
$SetupChangeCheckpoint = Get-SyncCommitCheckpoint -RepositoryPath $SetupChangeFixture.Repo
Write-Check -Condition ($SetupChangeNewProduct -ne $SetupChangeOldProduct -and $SetupChangeNewPrivate -ne $SetupChangeOldPrivate) -Message 'setup change retry commits both affected repositories'
Write-Check -Condition (@($SetupChangeCheckpoint.commits).Count -eq 2 -and [string]@($SetupChangeCheckpoint.commits)[0].id -eq 'product' -and [string]@($SetupChangeCheckpoint.commits)[1].id -eq 'devkit') -Message 'setup change retry records product before private'

Write-Host ''
Write-Host 'Test: setup without tool migration and validation refusal' -ForegroundColor Cyan
$RealToolFixture = New-SyncCommitFixture -Name 'sync-commit-real-tool'
$RealToolRoot = Join-Path $RealToolFixture.Root '.opencode'
Remove-DevKitLinkPath -Path $RealToolRoot
New-Item -ItemType Directory -Path $RealToolRoot -Force | Out-Null
$RealToolKeep = Join-Path $RealToolRoot 'keep.txt'
Write-DevKitTextFile -Path $RealToolKeep -Content ('owner tool content' + [Environment]::NewLine)
$RealToolSetup = Invoke-DevKit -Arguments @('setup', '-Path', $RealToolFixture.Root, '-NoToolMigration')
Write-Check -Condition ($RealToolSetup.ExitCode -eq 0) -Message "setup -NoToolMigration accepts a real tool folder: $($RealToolSetup.Output)"
Write-Check -Condition ($RealToolSetup.Output -match 'Skipped real tool-folder migration') -Message 'setup -NoToolMigration reports the skipped migration'
$RealToolItem = Get-Item -LiteralPath $RealToolRoot -Force
Write-Check -Condition ($RealToolItem.PSIsContainer -and -not (Test-DevKitIsLink -Item $RealToolItem) -and [System.IO.File]::ReadAllText($RealToolKeep) -eq ('owner tool content' + [Environment]::NewLine)) -Message 'setup -NoToolMigration leaves the real tool folder untouched'
$RealToolNormalSetup = Invoke-DevKit -Arguments @('setup', '-Path', $RealToolFixture.Root)
Write-Check -Condition ($RealToolNormalSetup.ExitCode -eq 4 -and $RealToolNormalSetup.Output -match 'Migration is required') -Message 'ordinary setup still refuses a real tool folder'
Set-SyncCommitProductChange -Fixture $RealToolFixture -Content 'product with real tool'
$RealToolOldProduct = Get-SyncCommitHead -RepositoryPath $RealToolFixture.Root
$RealToolOldPrivate = Get-SyncCommitHead -RepositoryPath $RealToolFixture.Repo
$RealToolOldCheckpoint = Get-SyncCommitRef -RepositoryPath $RealToolFixture.Repo -Ref 'refs/devkit-sync/state'
$RealToolCommit = Invoke-DevKit -Arguments @('sync', '-Path', $RealToolFixture.Root, '-SyncAction', 'commit', '-Message', 'Real tool', '-Approve')
Write-Check -Condition ($RealToolCommit.ExitCode -eq 4 -and $RealToolCommit.Output -match 'is not a link') -Message "commit validation refuses an unmigrated real tool folder: $($RealToolCommit.Output)"
Write-Check -Condition ($RealToolCommit.Output -match 'No commits were created') -Message 'real tool validation refusal reports that no commits were created'
Write-Check -Condition ((Get-SyncCommitHead -RepositoryPath $RealToolFixture.Root) -eq $RealToolOldProduct -and (Get-SyncCommitHead -RepositoryPath $RealToolFixture.Repo) -eq $RealToolOldPrivate -and (Get-SyncCommitRef -RepositoryPath $RealToolFixture.Repo -Ref 'refs/devkit-sync/state') -eq $RealToolOldCheckpoint) -Message 'real tool validation refusal writes no refs'
Write-Check -Condition ([System.IO.File]::ReadAllText($RealToolKeep) -eq ('owner tool content' + [Environment]::NewLine)) -Message 'real tool validation refusal leaves the owner folder untouched'

Write-Host ''
Write-Host 'Test: setup failure before commit creation' -ForegroundColor Cyan
$SetupFailureFixture = New-SyncCommitFixture -Name 'sync-commit-setup-failure'
foreach ($Name in @('AGENTS.md', 'WORKSPACE_CONTEXT.md', '.opencode')) {
    Remove-DevKitLinkPath -Path (Join-Path $SetupFailureFixture.Root $Name)
}
$GeneratedRoot = Join-Path $SetupFailureFixture.Repo 'generated'
if (Test-Path -LiteralPath $GeneratedRoot) { Remove-Item -LiteralPath $GeneratedRoot -Recurse -Force }
Write-DevKitTextFile -Path $GeneratedRoot -Content ('blocked generated root' + [Environment]::NewLine)
Set-SyncCommitProductChange -Fixture $SetupFailureFixture
$SetupFailureOldProduct = Get-SyncCommitHead -RepositoryPath $SetupFailureFixture.Root
$SetupFailureOldPrivate = Get-SyncCommitHead -RepositoryPath $SetupFailureFixture.Repo
$SetupFailureOldCheckpoint = Get-SyncCommitRef -RepositoryPath $SetupFailureFixture.Repo -Ref 'refs/devkit-sync/state'
$SetupFailure = Invoke-DevKit -Arguments @('sync', '-Path', $SetupFailureFixture.Root, '-SyncAction', 'commit', '-Message', 'Setup failure', '-Approve')
Write-Check -Condition ($SetupFailure.ExitCode -eq 4 -and $SetupFailure.Output -match 'Commit failed:') -Message "setup failure is reported as a commit refusal: $($SetupFailure.Output)"
Write-Check -Condition ($SetupFailure.Output -match 'No commits were created') -Message 'setup failure reports that no commits were created'
Write-Check -Condition ((Get-SyncCommitHead -RepositoryPath $SetupFailureFixture.Root) -eq $SetupFailureOldProduct -and (Get-SyncCommitHead -RepositoryPath $SetupFailureFixture.Repo) -eq $SetupFailureOldPrivate -and (Get-SyncCommitRef -RepositoryPath $SetupFailureFixture.Repo -Ref 'refs/devkit-sync/state') -eq $SetupFailureOldCheckpoint) -Message 'setup failure writes no refs'
Write-Check -Condition (@(Get-SyncCommitTransient -Fixture $SetupFailureFixture).Count -eq 0 -and @(Get-SyncCommitBackups -Fixture $SetupFailureFixture).Count -eq 0 -and -not (Test-Path -LiteralPath (Join-Path $SetupFailureFixture.Repo 'sync/operation.lock'))) -Message 'setup failure leaves no transient state or lock'

Write-Host ''
Write-Host 'Test: concurrent changes refuse under the lock' -ForegroundColor Cyan
$ConcurrentFixture = New-SyncCommitFixture -Name 'sync-commit-concurrent'
Set-SyncCommitProductChange -Fixture $ConcurrentFixture
$ConcurrentOldProduct = Get-SyncCommitHead -RepositoryPath $ConcurrentFixture.Root
$ConcurrentOldCheckpoint = Get-SyncCommitRef -RepositoryPath $ConcurrentFixture.Repo -Ref 'refs/devkit-sync/state'
$ConcurrentHeadPlan = Get-DevKitSyncCommitPlan -ProjectRoot $ConcurrentFixture.Root -Message 'Concurrent head'
$ConcurrentTree = ([string](Invoke-TestGit -RepositoryPath $ConcurrentFixture.Root -Arguments @('rev-parse', 'HEAD^{tree}')).Output | Select-Object -Last 1).Trim()
$ConcurrentTreeCommit = Invoke-TestGit -RepositoryPath $ConcurrentFixture.Root -Arguments @('-c', 'user.name=DevKit Tests', '-c', 'user.email=devkit-tests@example.invalid', 'commit-tree', $ConcurrentTree, '-p', $ConcurrentOldProduct, '-m', 'Concurrent direct commit')
$ConcurrentNewHead = ([string]$ConcurrentTreeCommit.Output | Select-Object -Last 1).Trim()
$null = Invoke-TestGit -RepositoryPath $ConcurrentFixture.Root -Arguments @('update-ref', ('refs/heads/' + $ConcurrentFixture.ProductBranch), $ConcurrentNewHead, $ConcurrentOldProduct)
$ConcurrentHeadAfter = Get-SyncCommitHead -RepositoryPath $ConcurrentFixture.Root
$ConcurrentHeadError = $null
try {
    Invoke-DevKitSyncCommit -Plan $ConcurrentHeadPlan | Out-Null
}
catch {
    $ConcurrentHeadError = $_
}
$ConcurrentHeadExit = if ($null -ne $ConcurrentHeadError) { Get-DevKitErrorExitCode -ErrorRecord $ConcurrentHeadError } else { 0 }
Write-Check -Condition ($ConcurrentHeadExit -eq 4) -Message "concurrent HEAD change exits 4: $(if ($null -ne $ConcurrentHeadError) { $ConcurrentHeadError.Exception.Message } else { 'no error' })"
Write-Check -Condition ($null -ne $ConcurrentHeadError -and $ConcurrentHeadError.Exception.Message -match 'head changed') -Message 'concurrent HEAD change reports the changed head'
Write-Check -Condition ((Get-SyncCommitHead -RepositoryPath $ConcurrentFixture.Root) -eq $ConcurrentHeadAfter -and (Get-SyncCommitRef -RepositoryPath $ConcurrentFixture.Repo -Ref 'refs/devkit-sync/state') -eq $ConcurrentOldCheckpoint) -Message 'concurrent HEAD refusal leaves the concurrent head and metadata unchanged'
Write-Check -Condition (@(Get-SyncCommitTransient -Fixture $ConcurrentFixture).Count -eq 0 -and -not (Test-Path -LiteralPath (Join-Path $ConcurrentFixture.Repo 'sync/operation.lock'))) -Message 'concurrent HEAD refusal releases the lock without transient state'

$ConcurrentMappingFixture = New-SyncCommitFixture -Name 'sync-commit-concurrent-mapping'
Set-SyncCommitProductChange -Fixture $ConcurrentMappingFixture
$ConcurrentMappingPlan = Get-DevKitSyncCommitPlan -ProjectRoot $ConcurrentMappingFixture.Root -Message 'Concurrent mapping'
Set-TestConfig -Path (Join-Path $ConcurrentMappingFixture.Repo 'config.json') -Mutate {
    param($Config)
    $Config.repositories = @(
        [pscustomobject]@{ id = 'extra'; path = '.devkit/profile'; kind = 'directory'; required = $true }
    )
}
$ConcurrentMappingError = $null
try {
    Invoke-DevKitSyncCommit -Plan $ConcurrentMappingPlan | Out-Null
}
catch {
    $ConcurrentMappingError = $_
}
$ConcurrentMappingExit = if ($null -ne $ConcurrentMappingError) { Get-DevKitErrorExitCode -ErrorRecord $ConcurrentMappingError } else { 0 }
Write-Check -Condition ($ConcurrentMappingExit -eq 4 -and $null -ne $ConcurrentMappingError -and $ConcurrentMappingError.Exception.Message -match 'mappings changed') -Message "concurrent mapping change refuses under the lock: $(if ($null -ne $ConcurrentMappingError) { $ConcurrentMappingError.Exception.Message } else { 'no error' })"
Write-Check -Condition ((Get-SyncCommitHead -RepositoryPath $ConcurrentMappingFixture.Root) -eq $ConcurrentOldProduct -and (Get-SyncCommitRef -RepositoryPath $ConcurrentMappingFixture.Repo -Ref 'refs/devkit-sync/state') -eq $ConcurrentOldCheckpoint) -Message 'concurrent mapping refusal creates no commit or metadata'

$ConcurrentMetadataFixture = New-SyncCommitFixture -Name 'sync-commit-concurrent-metadata'
Set-SyncCommitProductChange -Fixture $ConcurrentMetadataFixture
$ConcurrentMetadataPlan = Get-DevKitSyncCommitPlan -ProjectRoot $ConcurrentMetadataFixture.Root -Message 'Concurrent metadata'
$ConcurrentPayload = (Get-SyncCommitCheckpoint -RepositoryPath $ConcurrentMetadataFixture.Repo) | ConvertTo-Json -Depth 20 | ConvertFrom-Json
$ConcurrentPayload.PSObject.Properties.Remove('commit')
$ConcurrentPayload.adoptedAt = (Get-Date).ToUniversalTime().ToString('o')
$ConcurrentMetadataCommit = New-SyncCommitTestMetadataCommit -RepositoryPath $ConcurrentMetadataFixture.Repo -Content (($ConcurrentPayload | ConvertTo-Json -Depth 20) + [Environment]::NewLine) -Parent $ConcurrentOldCheckpoint -Message 'Concurrent metadata checkpoint'
$null = Invoke-TestGit -RepositoryPath $ConcurrentMetadataFixture.Repo -Arguments @('update-ref', 'refs/devkit-sync/state', $ConcurrentMetadataCommit, $ConcurrentOldCheckpoint)
$ConcurrentMetadataError = $null
try {
    Invoke-DevKitSyncCommit -Plan $ConcurrentMetadataPlan | Out-Null
}
catch {
    $ConcurrentMetadataError = $_
}
$ConcurrentMetadataExit = if ($null -ne $ConcurrentMetadataError) { Get-DevKitErrorExitCode -ErrorRecord $ConcurrentMetadataError } else { 0 }
Write-Check -Condition ($ConcurrentMetadataExit -eq 4 -and $null -ne $ConcurrentMetadataError -and $ConcurrentMetadataError.Exception.Message -match 'Sync metadata changed') -Message "concurrent metadata change refuses under the lock: $(if ($null -ne $ConcurrentMetadataError) { $ConcurrentMetadataError.Exception.Message } else { 'no error' })"
Write-Check -Condition ((Get-SyncCommitHead -RepositoryPath $ConcurrentMetadataFixture.Root) -eq $ConcurrentOldProduct -and (Get-SyncCommitRef -RepositoryPath $ConcurrentMetadataFixture.Repo -Ref 'refs/devkit-sync/state') -eq $ConcurrentMetadataCommit) -Message 'concurrent metadata refusal preserves the concurrent checkpoint'

$ConcurrentTreeFixture = New-SyncCommitFixture -Name 'sync-commit-concurrent-tree'
Set-SyncCommitProductChange -Fixture $ConcurrentTreeFixture -Content 'first staged content'
$ConcurrentTreePlan = Get-DevKitSyncCommitPlan -ProjectRoot $ConcurrentTreeFixture.Root -Message 'Concurrent tree'
Write-DevKitTextFile -Path $ConcurrentTreeFixture.ProductFile -Content ('second staged content' + [Environment]::NewLine)
$null = Invoke-TestGit -RepositoryPath $ConcurrentTreeFixture.Root -Arguments @('add', 'product-file.txt')
$ConcurrentTreeError = $null
try {
    Invoke-DevKitSyncCommit -Plan $ConcurrentTreePlan | Out-Null
}
catch {
    $ConcurrentTreeError = $_
}
$ConcurrentTreeExit = if ($null -ne $ConcurrentTreeError) { Get-DevKitErrorExitCode -ErrorRecord $ConcurrentTreeError } else { 0 }
Write-Check -Condition ($ConcurrentTreeExit -eq 4 -and $null -ne $ConcurrentTreeError -and $ConcurrentTreeError.Exception.Message -match 'staged tree changed') -Message "concurrent staged-tree change refuses under the lock: $(if ($null -ne $ConcurrentTreeError) { $ConcurrentTreeError.Exception.Message } else { 'no error' })"
Write-Check -Condition ((Get-SyncCommitHead -RepositoryPath $ConcurrentTreeFixture.Root) -eq $ConcurrentOldProduct -and (Get-SyncCommitRef -RepositoryPath $ConcurrentTreeFixture.Repo -Ref 'refs/devkit-sync/state') -eq $ConcurrentOldCheckpoint) -Message 'concurrent staged-tree refusal creates no commit or metadata'
Write-Check -Condition ((Get-SyncCommitStatus -RepositoryPath $ConcurrentTreeFixture.Root) -match 'product-file\.txt') -Message 'concurrent staged-tree refusal preserves the newer staged content'
