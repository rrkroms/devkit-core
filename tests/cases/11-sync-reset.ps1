# DevKit test suite: scoped sync reset and uncommit

function New-SyncResetTestFixture {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Name,
        [switch]$WithCollectedSource
    )

    $Root = Join-Path $TestRoot $Name
    New-TestGitRepository -Path $Root
    $ProductFile = Join-Path $Root 'product-file.txt'
    Write-DevKitTextFile -Path $ProductFile -Content ('product v1' + [Environment]::NewLine)
    $null = Invoke-TestGit -RepositoryPath $Root -Arguments @('add', 'product-file.txt')
    $null = Invoke-TestGit -RepositoryPath $Root -Arguments @('-c', 'user.name=DevKit', '-c', 'user.email=devkit@example.invalid', 'commit', '-m', 'Product v1')
    $ProductTarget = ([string](Invoke-TestGit -RepositoryPath $Root -Arguments @('rev-parse', 'HEAD')).Output | Select-Object -Last 1).Trim()

    $Init = Invoke-DevKit -Arguments @('init', '-Path', $Root, '-ProjectId', $Name)
    if ($Init.ExitCode -ne 0) { throw "Reset fixture init failed: $($Init.Output)" }
    $Dataset = Join-Path $TestRoot ($Name + '-dataset')
    New-Item -ItemType Directory -Path $Dataset -Force | Out-Null
    Write-DevKitTextFile -Path (Join-Path $Dataset 'rows.csv') -Content ("id,value`n1,alpha`n")
    Set-TestConfig -Path (Join-Path $Root '.devkit/config.json') -Mutate {
        param($Config)
        $Config.privateData.datasets = @(
            [pscustomobject]@{
                source   = $Dataset
                target   = '.devkit/mounts/research'
                access   = 'read'
                required = $true
            }
        )
    }
    $CollectedSource = ''
    $CollectedDestination = ''
    $CollectedId = ''
    if ($WithCollectedSource) {
        $CollectedSource = Join-Path $Root 'notes/research.md'
        Write-DevKitTextFile -Path $CollectedSource -Content ('collected research body' + [Environment]::NewLine)
        $Collect = Invoke-DevKit -Arguments @(
            'private', '-Path', $Root, '-PrivateAction', 'collect',
            '-PrivateSource', 'notes/research.md', '-Approve'
        )
        if ($Collect.ExitCode -ne 0) { throw "Reset fixture collection failed: $($Collect.Output)" }
        $Manifest = [System.IO.File]::ReadAllText((Join-Path $Root '.devkit/private/manifest.json')) | ConvertFrom-Json
        $CollectedEntry = @($Manifest.entries)[0]
        $CollectedId = [string]$CollectedEntry.id
        $CollectedDestination = Join-Path $Root ([string]$CollectedEntry.destination)
    }
    Write-DevKitTextFile -Path (Join-Path $Root '.devkit/profile/tools/opencode/local.txt') -Content ('local overlay' + [Environment]::NewLine)
    Write-DevKitTextFile -Path (Join-Path $Root '.devkit/config.local.json') -Content ('{}' + [Environment]::NewLine)
    Write-DevKitTextFile -Path (Join-Path $Root '.devkit/reports/git.log') -Content ('local audit' + [Environment]::NewLine)
    $Setup = Invoke-DevKit -Arguments @('setup', '-Path', $Root)
    if ($Setup.ExitCode -ne 0) { throw "Reset fixture setup failed: $($Setup.Output)" }
    $SetupAgain = Invoke-DevKit -Arguments @('setup', '-Path', $Root)
    if ($SetupAgain.ExitCode -ne 0) { throw "Reset fixture second setup failed: $($SetupAgain.Output)" }

    $Repo = Join-Path $Root '.devkit'
    $null = Invoke-TestGit -RepositoryPath $Repo -Arguments @('add', '-A')
    $StageRefresh = Invoke-DevKit -Arguments @('setup', '-Path', $Root)
    if ($StageRefresh.ExitCode -ne 0) { throw "Reset fixture staged refresh failed: $($StageRefresh.Output)" }
    $null = Invoke-TestGit -RepositoryPath $Repo -Arguments @('add', '-A')
    $null = Invoke-TestGit -RepositoryPath $Repo -Arguments @('-c', 'user.name=DevKit', '-c', 'user.email=devkit@example.invalid', 'commit', '-m', 'Private v1')
    $DevKitTarget = ([string](Invoke-TestGit -RepositoryPath $Repo -Arguments @('rev-parse', 'HEAD')).Output | Select-Object -Last 1).Trim()
    $FirstAdopt = Invoke-DevKit -Arguments @('sync', '-Path', $Root, '-SyncAction', 'adopt', '-Approve')
    if ($FirstAdopt.ExitCode -ne 0) { throw "Reset fixture first adoption failed: $($FirstAdopt.Output)" }
    $FirstCheckpoint = ([string](Invoke-TestGit -RepositoryPath $Repo -Arguments @('rev-parse', 'refs/devkit-sync/state')).Output | Select-Object -Last 1).Trim()

    Write-DevKitTextFile -Path $ProductFile -Content ('product v2' + [Environment]::NewLine)
    $null = Invoke-TestGit -RepositoryPath $Root -Arguments @('add', 'product-file.txt')
    $null = Invoke-TestGit -RepositoryPath $Root -Arguments @('-c', 'user.name=DevKit', '-c', 'user.email=devkit@example.invalid', 'commit', '-m', 'Product v2')
    [System.IO.File]::AppendAllText((Join-Path $Repo 'profile/AGENTS.md'), ([Environment]::NewLine + 'Private v2' + [Environment]::NewLine))
    $Refresh = Invoke-DevKit -Arguments @('setup', '-Path', $Root)
    if ($Refresh.ExitCode -ne 0) { throw "Reset fixture refresh failed: $($Refresh.Output)" }
    $RefreshAgain = Invoke-DevKit -Arguments @('setup', '-Path', $Root)
    if ($RefreshAgain.ExitCode -ne 0) { throw "Reset fixture second refresh failed: $($RefreshAgain.Output)" }
    $null = Invoke-TestGit -RepositoryPath $Repo -Arguments @('add', '-A')
    $null = Invoke-TestGit -RepositoryPath $Repo -Arguments @('-c', 'user.name=DevKit', '-c', 'user.email=devkit@example.invalid', 'commit', '-m', 'Private v2')
    $SecondAdopt = Invoke-DevKit -Arguments @('sync', '-Path', $Root, '-SyncAction', 'adopt', '-Approve')
    if ($SecondAdopt.ExitCode -ne 0) { throw "Reset fixture second adoption failed: $($SecondAdopt.Output)" }

    return [pscustomobject]@{
        Root             = $Root
        Repo             = $Repo
        ProductFile      = $ProductFile
        Dataset          = $Dataset
        DatasetRows      = (Join-Path $Dataset 'rows.csv')
        ProductTarget    = $ProductTarget
        ProductCurrent   = ([string](Invoke-TestGit -RepositoryPath $Root -Arguments @('rev-parse', 'HEAD')).Output | Select-Object -Last 1).Trim()
        DevKitTarget     = $DevKitTarget
        DevKitCurrent    = ([string](Invoke-TestGit -RepositoryPath $Repo -Arguments @('rev-parse', 'HEAD')).Output | Select-Object -Last 1).Trim()
        FirstCheckpoint  = $FirstCheckpoint
        SecondCheckpoint = ([string](Invoke-TestGit -RepositoryPath $Repo -Arguments @('rev-parse', 'refs/devkit-sync/state')).Output | Select-Object -Last 1).Trim()
        CollectedSource = $CollectedSource
        CollectedDestination = $CollectedDestination
        CollectedId = $CollectedId
    }
}

function New-SyncSubmoduleResetTestFixture {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Name
    )

    $Super = Join-Path $TestRoot $Name
    $Child = Join-Path $TestRoot ($Name + '-source')
    New-TestGitRepository -Path $Super
    New-TestGitRepository -Path $Child
    Write-DevKitTextFile -Path (Join-Path $Super 'initial.txt') -Content ('initial product state' + [Environment]::NewLine)
    $null = Invoke-TestGit -RepositoryPath $Super -Arguments @('add', 'initial.txt')
    $null = Invoke-TestGit -RepositoryPath $Super -Arguments @('-c', 'user.name=DevKit', '-c', 'user.email=devkit@example.invalid', 'commit', '-m', 'Initial product state')
    $ProductRoot = ([string](Invoke-TestGit -RepositoryPath $Super -Arguments @('rev-parse', 'HEAD')).Output | Select-Object -Last 1).Trim()
    Write-DevKitTextFile -Path (Join-Path $Child 'child.txt') -Content ('child v1' + [Environment]::NewLine)
    $null = Invoke-TestGit -RepositoryPath $Child -Arguments @('add', 'child.txt')
    $null = Invoke-TestGit -RepositoryPath $Child -Arguments @('-c', 'user.name=DevKit', '-c', 'user.email=devkit@example.invalid', 'commit', '-m', 'Child v1')
    $null = Invoke-TestGit -RepositoryPath $Super -Arguments @('-c', 'protocol.file.allow=always', 'submodule', 'add', $Child, 'child')
    $null = Invoke-TestGit -RepositoryPath $Super -Arguments @('-c', 'user.name=DevKit', '-c', 'user.email=devkit@example.invalid', 'commit', '-m', 'Product v1 with child')
    $ProductTarget = ([string](Invoke-TestGit -RepositoryPath $Super -Arguments @('rev-parse', 'HEAD')).Output | Select-Object -Last 1).Trim()
    $SuperChild = Join-Path $Super 'child'
    $ChildTarget = ([string](Invoke-TestGit -RepositoryPath $SuperChild -Arguments @('rev-parse', 'HEAD')).Output | Select-Object -Last 1).Trim()

    $Init = Invoke-DevKit -Arguments @('init', '-Path', $Super, '-ProjectId', $Name, '-WorkspaceKind', 'superproject')
    if ($Init.ExitCode -ne 0) { throw "Submodule reset fixture init failed: $($Init.Output)" }
    Write-DevKitTextFile -Path (Join-Path $Super '.devkit/profile/repos/child/AGENTS.md') -Content ('# Child profile' + [Environment]::NewLine)
    Write-DevKitTextFile -Path (Join-Path $Super '.devkit/profile/tools/opencode/local.txt') -Content ('local overlay' + [Environment]::NewLine)
    Write-DevKitTextFile -Path (Join-Path $Super '.devkit/config.local.json') -Content ('{}' + [Environment]::NewLine)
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
    $Repo = Join-Path $Super '.devkit'
    $null = Invoke-TestGit -RepositoryPath $Repo -Arguments @('add', '-A')
    $StageRefresh = Invoke-DevKit -Arguments @('setup', '-Path', $Super)
    if ($StageRefresh.ExitCode -ne 0) { throw "Submodule reset fixture staged setup failed: $($StageRefresh.Output)" }
    $SetupAgain = Invoke-DevKit -Arguments @('setup', '-Path', $Super)
    if ($SetupAgain.ExitCode -ne 0) { throw "Submodule reset fixture second setup failed: $($SetupAgain.Output)" }
    $null = Invoke-TestGit -RepositoryPath $Repo -Arguments @('add', '-A')
    $StageScan = Invoke-DevKit -Arguments @('inventory', '-Path', $Super, '-InventoryAction', 'scan')
    if ($StageScan.ExitCode -ne 0) { throw "Submodule reset fixture staged scan failed: $($StageScan.Output)" }
    $null = Invoke-TestGit -RepositoryPath $Repo -Arguments @('add', '-A')
    $null = Invoke-TestGit -RepositoryPath $Repo -Arguments @('-c', 'user.name=DevKit', '-c', 'user.email=devkit@example.invalid', 'commit', '-m', 'Private v1 with child')
    $DevKitTarget = ([string](Invoke-TestGit -RepositoryPath $Repo -Arguments @('rev-parse', 'HEAD')).Output | Select-Object -Last 1).Trim()
    $FirstAdopt = Invoke-DevKit -Arguments @('sync', '-Path', $Super, '-SyncAction', 'adopt', '-Approve')
    if ($FirstAdopt.ExitCode -ne 0) { throw "Submodule reset fixture first adoption failed: $($FirstAdopt.Output)" }
    $FirstCheckpoint = ([string](Invoke-TestGit -RepositoryPath $Repo -Arguments @('rev-parse', 'refs/devkit-sync/state')).Output | Select-Object -Last 1).Trim()

    Write-DevKitTextFile -Path (Join-Path $SuperChild 'child.txt') -Content ('child v2' + [Environment]::NewLine)
    $null = Invoke-TestGit -RepositoryPath $SuperChild -Arguments @('add', 'child.txt')
    $null = Invoke-TestGit -RepositoryPath $SuperChild -Arguments @('-c', 'user.name=DevKit', '-c', 'user.email=devkit@example.invalid', 'commit', '-m', 'Child v2')
    $null = Invoke-TestGit -RepositoryPath $Super -Arguments @('add', 'child')
    $null = Invoke-TestGit -RepositoryPath $Super -Arguments @('-c', 'user.name=DevKit', '-c', 'user.email=devkit@example.invalid', 'commit', '-m', 'Product v2 with child')
    [System.IO.File]::AppendAllText((Join-Path $Repo 'profile/AGENTS.md'), ([Environment]::NewLine + 'Private v2' + [Environment]::NewLine))
    $Refresh = Invoke-DevKit -Arguments @('setup', '-Path', $Super)
    if ($Refresh.ExitCode -ne 0) { throw "Submodule reset fixture refresh failed: $($Refresh.Output)" }
    $RefreshAgain = Invoke-DevKit -Arguments @('setup', '-Path', $Super)
    if ($RefreshAgain.ExitCode -ne 0) { throw "Submodule reset fixture second refresh failed: $($RefreshAgain.Output)" }
    $null = Invoke-TestGit -RepositoryPath $Repo -Arguments @('add', '-A')
    $null = Invoke-TestGit -RepositoryPath $Repo -Arguments @('-c', 'user.name=DevKit', '-c', 'user.email=devkit@example.invalid', 'commit', '-m', 'Private v2 with child')
    $SecondAdopt = Invoke-DevKit -Arguments @('sync', '-Path', $Super, '-SyncAction', 'adopt', '-Approve')
    if ($SecondAdopt.ExitCode -ne 0) { throw "Submodule reset fixture second adoption failed: $($SecondAdopt.Output)" }

    return [pscustomobject]@{
        Root = $Super
        Repo = $Repo
        Child = $SuperChild
        ProductRoot = $ProductRoot
        ProductTarget = $ProductTarget
        ProductCurrent = ([string](Invoke-TestGit -RepositoryPath $Super -Arguments @('rev-parse', 'HEAD')).Output | Select-Object -Last 1).Trim()
        ChildTarget = $ChildTarget
        ChildCurrent = ([string](Invoke-TestGit -RepositoryPath $SuperChild -Arguments @('rev-parse', 'HEAD')).Output | Select-Object -Last 1).Trim()
        DevKitTarget = $DevKitTarget
        DevKitCurrent = ([string](Invoke-TestGit -RepositoryPath $Repo -Arguments @('rev-parse', 'HEAD')).Output | Select-Object -Last 1).Trim()
        FirstCheckpoint = $FirstCheckpoint
        SecondCheckpoint = ([string](Invoke-TestGit -RepositoryPath $Repo -Arguments @('rev-parse', 'refs/devkit-sync/state')).Output | Select-Object -Last 1).Trim()
    }
}

function New-SyncTestGitCommit {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$RepositoryPath,
        [Parameter(Mandatory = $true)][string]$Tree,
        [string]$Parent = '',
        [string]$Message = 'Synthetic test commit'
    )

    $Arguments = @('commit-tree', $Tree)
    if (-not [string]::IsNullOrWhiteSpace($Parent)) {
        $Arguments += @('-p', $Parent)
    }
    $Arguments += @('-m', $Message)
    $Result = Invoke-TestGit -RepositoryPath $RepositoryPath -Arguments $Arguments
    if ($Result.ExitCode -ne 0) {
        throw "Synthetic commit failed: $($Result.Output -join ' ')"
    }
    return ([string]($Result.Output | Select-Object -Last 1)).Trim()
}

function New-SyncTestMetadataCommit {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$RepositoryPath,
        [Parameter(Mandatory = $true)][string]$Content,
        [string]$FileName = 'checkpoint.json',
        [string]$Parent = '',
        [string]$Message = 'Synthetic metadata commit'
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
        if ($Blob -notmatch '^[0-9a-f]{40}$') {
            throw 'Synthetic metadata blob id is invalid.'
        }
        $ReadResult = Invoke-DevKitScopedGit -RepositoryPath $RepositoryPath -IndexFile $IndexFile -Arguments @('read-tree', '--empty')
        if ($ReadResult.ExitCode -ne 0) {
            throw "Synthetic metadata index failed: $($ReadResult.Output -join ' ')"
        }
        $CacheInfo = '100644,' + $Blob + ',' + $FileName
        $AddResult = Invoke-DevKitScopedGit -RepositoryPath $RepositoryPath -IndexFile $IndexFile -Arguments @('update-index', '--add', '--cacheinfo', $CacheInfo)
        if ($AddResult.ExitCode -ne 0) {
            throw "Synthetic metadata staging failed: $($AddResult.Output -join ' ')"
        }
        $TreeResult = Invoke-DevKitScopedGit -RepositoryPath $RepositoryPath -IndexFile $IndexFile -Arguments @('write-tree')
        if ($TreeResult.ExitCode -ne 0) {
            throw "Synthetic metadata tree failed: $($TreeResult.Output -join ' ')"
        }
        $Tree = ([string]$TreeResult.Output | Select-Object -Last 1).Trim()
        return New-SyncTestGitCommit -RepositoryPath $RepositoryPath -Tree $Tree -Parent $Parent -Message $Message
    }
    finally {
        if (Test-Path -LiteralPath $StagePath) { Remove-Item -LiteralPath $StagePath -Force }
        if (Test-Path -LiteralPath $IndexFile) { Remove-Item -LiteralPath $IndexFile -Force }
        if (Test-Path -LiteralPath ($IndexFile + '.lock')) { Remove-Item -LiteralPath ($IndexFile + '.lock') -Force }
    }
}

function Get-SyncFixtureCheckpoint {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Fixture
    )

    $Text = (Invoke-TestGit -RepositoryPath $Fixture.Repo -Arguments @('show', 'refs/devkit-sync/state:checkpoint.json')).Output -join "`n"
    return $Text | ConvertFrom-Json
}

function Copy-SyncCheckpointPayload {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Checkpoint
    )

    $Payload = $Checkpoint | ConvertTo-Json -Depth 20 | ConvertFrom-Json
    $Payload.PSObject.Properties.Remove('commit')
    return $Payload
}

Write-Host 'Test: reset approval and preservation gates' -ForegroundColor Cyan
$ResetFixture = New-SyncResetTestFixture -Name 'sync-reset-gates'
Write-Check -Condition ($ResetFixture.ProductCurrent -ne $ResetFixture.ProductTarget -and $ResetFixture.DevKitCurrent -ne $ResetFixture.DevKitTarget) -Message 'reset fixture has distinct ancestor targets'
$LocalOverlay = Join-Path $ResetFixture.Repo 'profile/tools/opencode/local.txt'
$LocalHashBefore = Get-DevKitFileHash -Path $LocalOverlay

$NoApproval = Invoke-DevKit -Arguments @('sync', '-Path', $ResetFixture.Root, '-SyncAction', 'reset', '-Scope', 'product', '-To', $ResetFixture.ProductTarget, '-PreserveLocal')
Write-Check -Condition ($NoApproval.ExitCode -eq 3) -Message "reset requires approval: $($NoApproval.Output)"
$NoPreserve = Invoke-DevKit -Arguments @('sync', '-Path', $ResetFixture.Root, '-SyncAction', 'reset', '-Scope', 'product', '-To', $ResetFixture.ProductTarget, '-Approve')
Write-Check -Condition ($NoPreserve.ExitCode -eq 3) -Message "reset requires local preservation: $($NoPreserve.Output)"
$NoScope = Invoke-DevKit -Arguments @('sync', '-Path', $ResetFixture.Root, '-SyncAction', 'reset', '-To', $ResetFixture.ProductTarget, '-Approve', '-PreserveLocal')
Write-Check -Condition ($NoScope.ExitCode -eq 1 -and $NoScope.Output -match 'Pass -Scope') -Message "reset requires an explicit scope: $($NoScope.Output)"
$NoTarget = Invoke-DevKit -Arguments @('sync', '-Path', $ResetFixture.Root, '-SyncAction', 'uncommit', '-Scope', 'product', '-Approve', '-PreserveLocal')
Write-Check -Condition ($NoTarget.ExitCode -eq 1 -and $NoTarget.Output -match 'Pass -To') -Message "uncommit requires an explicit target: $($NoTarget.Output)"
$NoGates = Invoke-DevKit -Arguments @('sync', '-Path', $ResetFixture.Root, '-SyncAction', 'reset', '-Scope', 'product', '-To', $ResetFixture.ProductTarget)
Write-Check -Condition ($NoGates.ExitCode -eq 3 -and $NoGates.Output -match 'both -Approve and -PreserveLocal') -Message "reset names both missing gates: $($NoGates.Output)"
$PlanText = [string]$NoGates.Output
$PlanChecks = @(
    @{ Pattern = '(?m)^Plan: reset\r?$'; Label = 'plan names the reset action' },
    @{ Pattern = '(?m)^Scope: product\r?$'; Label = 'plan names the product scope' },
    @{ Pattern = ('(?m)^Target: ' + [regex]::Escape($ResetFixture.ProductTarget) + '\r?$'); Label = 'plan names the full target commit' },
    @{ Pattern = ('(?m)^  product\s+\S+\s+' + [regex]::Escape($ResetFixture.ProductCurrent) + ' -> ' + [regex]::Escape($ResetFixture.ProductTarget) + '\r?$'); Label = 'plan shows the product branch and HEAD change' },
    @{ Pattern = '(?m)^Local snapshot: profile/tools/, config\.local\.json, reports/git\.log, mounts\r?$'; Label = 'plan lists the preserved local snapshot roots' },
    @{ Pattern = 'Collected-source links: recorded from the private manifest without following or copying data\.'; Label = 'plan explains collected-source link preservation' },
    @{ Pattern = 'No changes have been made\. Rerun with -Approve and -PreserveLocal to apply this plan\.'; Label = 'plan states that no changes were made' }
)
foreach ($PlanCheck in $PlanChecks) {
    Write-Check -Condition ($PlanText -match $PlanCheck.Pattern) -Message $PlanCheck.Label
}
Write-Check -Condition ($PlanText -notmatch 'local overlay|local audit') -Message 'plan does not expose local file values'

$ProductHeadAfterGates = ([string](Invoke-TestGit -RepositoryPath $ResetFixture.Root -Arguments @('rev-parse', 'HEAD')).Output | Select-Object -Last 1).Trim()
$DevKitHeadAfterGates = ([string](Invoke-TestGit -RepositoryPath $ResetFixture.Repo -Arguments @('rev-parse', 'HEAD')).Output | Select-Object -Last 1).Trim()
$MetadataAfterGates = ([string](Invoke-TestGit -RepositoryPath $ResetFixture.Repo -Arguments @('rev-parse', 'refs/devkit-sync/state')).Output | Select-Object -Last 1).Trim()
$BackupsAfterGates = @(Get-ChildItem -LiteralPath (Join-Path $ResetFixture.Repo 'backups') -Directory -Filter 'sync-*' -ErrorAction SilentlyContinue)
Write-Check -Condition ($ProductHeadAfterGates -eq $ResetFixture.ProductCurrent -and $DevKitHeadAfterGates -eq $ResetFixture.DevKitCurrent) -Message 'refused gates leave both working branches unchanged'
Write-Check -Condition ($MetadataAfterGates -eq $ResetFixture.SecondCheckpoint -and (Get-DevKitFileHash -Path $LocalOverlay) -eq $LocalHashBefore -and $BackupsAfterGates.Count -eq 0) -Message 'refused gates leave metadata and local content unchanged without a snapshot'

Write-Host ''
Write-Host 'Test: reset target and worktree refusals' -ForegroundColor Cyan
$ProductInvalid = Invoke-DevKit -Arguments @('sync', '-Path', $ResetFixture.Root, '-SyncAction', 'reset', '-Scope', 'product', '-To', 'abc', '-Approve', '-PreserveLocal')
Write-Check -Condition ($ProductInvalid.ExitCode -eq 1 -and $ProductInvalid.Output -match 'full 40-character commit ids') -Message "reset refuses a malformed target: $($ProductInvalid.Output)"
$MissingProductTarget = '0123456789abcdef0123456789abcdef01234567'
$ProductUnavailable = Invoke-DevKit -Arguments @('sync', '-Path', $ResetFixture.Root, '-SyncAction', 'reset', '-Scope', 'product', '-To', $MissingProductTarget, '-Approve', '-PreserveLocal')
Write-Check -Condition ($ProductUnavailable.ExitCode -eq 4 -and $ProductUnavailable.Output -match 'Target commit is not available locally') -Message "reset refuses an unavailable local target: $($ProductUnavailable.Output)"
$ProductTree = ([string](Invoke-TestGit -RepositoryPath $ResetFixture.Root -Arguments @('rev-parse', 'HEAD^{tree}')).Output | Select-Object -Last 1).Trim()
$DivergentProductCommit = New-SyncTestGitCommit -RepositoryPath $ResetFixture.Root -Tree $ProductTree -Message 'Divergent product commit'
$ProductDivergent = Invoke-DevKit -Arguments @('sync', '-Path', $ResetFixture.Root, '-SyncAction', 'reset', '-Scope', 'product', '-To', $DivergentProductCommit, '-Approve', '-PreserveLocal')
Write-Check -Condition ($ProductDivergent.ExitCode -eq 4 -and $ProductDivergent.Output -match "is not an ancestor of repository 'product' HEAD") -Message "reset refuses a divergent product target: $($ProductDivergent.Output)"

$ProductTextBeforeDirty = [System.IO.File]::ReadAllText($ResetFixture.ProductFile)
[System.IO.File]::AppendAllText($ResetFixture.ProductFile, ('dirty product change' + [Environment]::NewLine))
$DirtyReset = Invoke-DevKit -Arguments @('sync', '-Path', $ResetFixture.Root, '-SyncAction', 'reset', '-Scope', 'product', '-To', $ResetFixture.ProductTarget, '-Approve', '-PreserveLocal')
Write-Check -Condition ($DirtyReset.ExitCode -eq 4 -and $DirtyReset.Output -match 'Reset requires clean tracked worktrees') -Message "reset refuses a dirty tracked worktree: $($DirtyReset.Output)"
$DirtyRestore = Invoke-TestGit -RepositoryPath $ResetFixture.Root -Arguments @('checkout', '--', 'product-file.txt')
Write-Check -Condition ($DirtyRestore.ExitCode -eq 0 -and [System.IO.File]::ReadAllText($ResetFixture.ProductFile) -eq $ProductTextBeforeDirty) -Message 'dirty refusal fixture restores tracked content'

$ResetBranch = ([string](Invoke-TestGit -RepositoryPath $ResetFixture.Root -Arguments @('symbolic-ref', '--short', 'HEAD')).Output | Select-Object -Last 1).Trim()
$null = Invoke-TestGit -RepositoryPath $ResetFixture.Root -Arguments @('checkout', '--detach')
$DetachedReset = Invoke-DevKit -Arguments @('sync', '-Path', $ResetFixture.Root, '-SyncAction', 'reset', '-Scope', 'product', '-To', $ResetFixture.ProductTarget, '-Approve', '-PreserveLocal')
Write-Check -Condition ($DetachedReset.ExitCode -eq 4 -and $DetachedReset.Output -match "attached Git branches and resolved HEADs.*'product' is detached or unresolved") -Message "reset refuses a detached repository: $($DetachedReset.Output)"
$null = Invoke-TestGit -RepositoryPath $ResetFixture.Root -Arguments @('checkout', $ResetBranch)

$MergeHeadPath = Join-Path $ResetFixture.Root '.git/MERGE_HEAD'
Write-DevKitTextFile -Path $MergeHeadPath -Content ($ResetFixture.ProductCurrent + [Environment]::NewLine)
$InProgressReset = Invoke-DevKit -Arguments @('sync', '-Path', $ResetFixture.Root, '-SyncAction', 'reset', '-Scope', 'product', '-To', $ResetFixture.ProductTarget, '-Approve', '-PreserveLocal')
Write-Check -Condition ($InProgressReset.ExitCode -eq 4 -and $InProgressReset.Output -match 'Reset requires no merge, rebase, cherry-pick or revert in progress') -Message "reset refuses an in-progress Git operation: $($InProgressReset.Output)"
Remove-Item -LiteralPath $MergeHeadPath -Force

$SyncLockRoot = Join-Path $ResetFixture.Root '.devkit/sync'
New-Item -ItemType Directory -Path $SyncLockRoot -Force | Out-Null
$SyncLockPath = Join-Path $SyncLockRoot 'operation.lock'
Write-DevKitTextFile -Path $SyncLockPath -Content ''
$LockedReset = Invoke-DevKit -Arguments @('sync', '-Path', $ResetFixture.Root, '-SyncAction', 'reset', '-Scope', 'product', '-To', $ResetFixture.ProductTarget, '-Approve', '-PreserveLocal')
Write-Check -Condition ($LockedReset.ExitCode -eq 4 -and $LockedReset.Output -match 'Another sync operation is active or left a lock at') -Message "reset refuses an active or stale operation lock: $($LockedReset.Output)"
Remove-Item -LiteralPath $SyncLockPath -Force

$ProductHeadAfterRefusals = ([string](Invoke-TestGit -RepositoryPath $ResetFixture.Root -Arguments @('rev-parse', 'HEAD')).Output | Select-Object -Last 1).Trim()
$DevKitHeadAfterRefusals = ([string](Invoke-TestGit -RepositoryPath $ResetFixture.Repo -Arguments @('rev-parse', 'HEAD')).Output | Select-Object -Last 1).Trim()
$MetadataAfterRefusals = ([string](Invoke-TestGit -RepositoryPath $ResetFixture.Repo -Arguments @('rev-parse', 'refs/devkit-sync/state')).Output | Select-Object -Last 1).Trim()
$BackupsAfterRefusals = @(Get-ChildItem -LiteralPath (Join-Path $ResetFixture.Repo 'backups') -Directory -Filter 'sync-*' -ErrorAction SilentlyContinue)
Write-Check -Condition ($ProductHeadAfterRefusals -eq $ResetFixture.ProductCurrent -and $DevKitHeadAfterRefusals -eq $ResetFixture.DevKitCurrent -and $MetadataAfterRefusals -eq $ResetFixture.SecondCheckpoint) -Message 'target and worktree refusals leave refs unchanged'
Write-Check -Condition ($BackupsAfterRefusals.Count -eq 0 -and (Get-DevKitFileHash -Path $LocalOverlay) -eq $LocalHashBefore) -Message 'target and worktree refusals leave local content unchanged without snapshots'

Write-Host ''
Write-Host 'Test: reset refuses real tool migration' -ForegroundColor Cyan
$RealToolRoot = Join-Path $ResetFixture.Root '.opencode'
$RealToolKeep = Join-Path $RealToolRoot 'keep.txt'
Remove-DevKitLinkPath -Path $RealToolRoot
New-Item -ItemType Directory -Path $RealToolRoot -Force | Out-Null
Write-DevKitTextFile -Path $RealToolKeep -Content ('owner tool content' + [Environment]::NewLine)
$RealToolReset = Invoke-DevKit -Arguments @('sync', '-Path', $ResetFixture.Root, '-SyncAction', 'reset', '-Scope', 'product', '-To', $ResetFixture.ProductTarget, '-Approve', '-PreserveLocal')
Write-Check -Condition ($RealToolReset.ExitCode -eq 4 -and $RealToolReset.Output -match 'Real tool directories require explicit owner migration') -Message "reset refuses implicit real tool migration: $($RealToolReset.Output)"
Write-Check -Condition ($RealToolReset.Output -match 'Rollback completed\. Restored repositories: product\.') -Message "real tool refusal rolls back the product branch: $($RealToolReset.Output)"
$RealToolItem = Get-Item -LiteralPath $RealToolRoot -Force
$RealToolProductHead = ([string](Invoke-TestGit -RepositoryPath $ResetFixture.Root -Arguments @('rev-parse', 'HEAD')).Output | Select-Object -Last 1).Trim()
$RealToolPrivateHead = ([string](Invoke-TestGit -RepositoryPath $ResetFixture.Repo -Arguments @('rev-parse', 'HEAD')).Output | Select-Object -Last 1).Trim()
Write-Check -Condition ($RealToolItem.PSIsContainer -and -not (Test-DevKitIsLink -Item $RealToolItem) -and [System.IO.File]::ReadAllText($RealToolKeep) -eq ('owner tool content' + [Environment]::NewLine)) -Message 'real tool refusal leaves the owner tool directory untouched'
Write-Check -Condition ($RealToolProductHead -eq $ResetFixture.ProductCurrent -and $RealToolPrivateHead -eq $ResetFixture.DevKitCurrent -and (Get-DevKitFileHash -Path $LocalOverlay) -eq $LocalHashBefore) -Message 'real tool refusal restores refs and local content'
$RealToolBackups = @(Get-ChildItem -LiteralPath (Join-Path $ResetFixture.Repo 'backups') -Directory -Filter 'sync-*' -ErrorAction SilentlyContinue)
Write-Check -Condition ($RealToolBackups.Count -eq 1 -and (Test-Path -LiteralPath (Join-Path $RealToolBackups[0].FullName 'manifest.json') -PathType Leaf)) -Message 'real tool refusal retains its promoted backup'

Write-Host ''
Write-Host 'Test: protected product reset' -ForegroundColor Cyan
$ProductResetFixture = New-SyncResetTestFixture -Name 'sync-reset-product'
$ProductLocalOverlay = Join-Path $ProductResetFixture.Repo 'profile/tools/opencode/local.txt'
$ProductLocalConfig = Join-Path $ProductResetFixture.Repo 'config.local.json'
$ProductLocalAudit = Join-Path $ProductResetFixture.Repo 'reports/git.log'
$ProductMount = Join-Path $ProductResetFixture.Repo 'mounts/research'
$ProductRows = $ProductResetFixture.DatasetRows
$ProductMountTargetBefore = Get-DevKitLinkTarget -Path $ProductMount
$ProductRowsHashBefore = Get-DevKitFileHash -Path $ProductRows
$ProductLocalHashesBefore = @(
    (Get-DevKitFileHash -Path $ProductLocalOverlay),
    (Get-DevKitFileHash -Path $ProductLocalConfig),
    (Get-DevKitFileHash -Path $ProductLocalAudit)
)
$ProductReset = Invoke-DevKit -Arguments @('sync', '-Path', $ProductResetFixture.Root, '-SyncAction', 'reset', '-Scope', 'product', '-To', $ProductResetFixture.ProductTarget, '-Approve', '-PreserveLocal')
Write-Check -Condition ($ProductReset.ExitCode -eq 0) -Message "protected product reset succeeds: $($ProductReset.Output)"
$ProductResetHead = ([string](Invoke-TestGit -RepositoryPath $ProductResetFixture.Root -Arguments @('rev-parse', 'HEAD')).Output | Select-Object -Last 1).Trim()
$ProductResetPrivateHead = ([string](Invoke-TestGit -RepositoryPath $ProductResetFixture.Repo -Arguments @('rev-parse', 'HEAD')).Output | Select-Object -Last 1).Trim()
Write-Check -Condition ($ProductResetHead -eq $ProductResetFixture.ProductTarget) -Message 'product reset moves only the product branch to its target'
Write-Check -Condition ($ProductResetPrivateHead -eq $ProductResetFixture.DevKitCurrent) -Message 'product reset preserves the private working-branch HEAD'
Write-Check -Condition ([System.IO.File]::ReadAllText($ProductResetFixture.ProductFile) -eq ('product v1' + "`n")) -Message 'product reset restores tracked target content'
$ProductLocalHashesAfter = @(
    (Get-DevKitFileHash -Path $ProductLocalOverlay),
    (Get-DevKitFileHash -Path $ProductLocalConfig),
    (Get-DevKitFileHash -Path $ProductLocalAudit)
)
Write-Check -Condition (($ProductLocalHashesAfter -join ',') -eq ($ProductLocalHashesBefore -join ',')) -Message 'product reset preserves curated local file hashes'
Write-Check -Condition ((Get-DevKitLinkTarget -Path $ProductMount) -eq $ProductMountTargetBefore) -Message 'product reset preserves the dataset mount link target'
Write-Check -Condition ((Get-DevKitFileHash -Path $ProductRows) -eq $ProductRowsHashBefore) -Message 'product reset leaves external dataset content unchanged'
$ProductBackups = @(Get-ChildItem -LiteralPath (Join-Path $ProductResetFixture.Repo 'backups') -Directory -Filter 'sync-*' -ErrorAction SilentlyContinue)
Write-Check -Condition ($ProductBackups.Count -eq 1 -and (Test-Path -LiteralPath (Join-Path $ProductBackups[0].FullName 'manifest.json') -PathType Leaf)) -Message 'product reset retains one local snapshot manifest'
$ProductSnapshotManifest = Get-Content -LiteralPath (Join-Path $ProductBackups[0].FullName 'manifest.json') -Raw | ConvertFrom-Json
$ProductMountEntry = @($ProductSnapshotManifest.entries | Where-Object { $_.path -eq '.devkit/mounts/research' }) | Select-Object -First 1
$ProductDatasetEntries = @($ProductSnapshotManifest.entries | Where-Object { $_.path -like '.devkit/mounts/research/*' -or $_.path -like '*rows.csv' })
Write-Check -Condition ($null -ne $ProductMountEntry -and $ProductMountEntry.kind -eq 'directory-link' -and $ProductMountEntry.target -eq $ProductMountTargetBefore -and [string]::IsNullOrEmpty([string]$ProductMountEntry.backup)) -Message 'snapshot records the dataset mount link definition without copying it'
Write-Check -Condition ($ProductDatasetEntries.Count -eq 0 -and -not (Test-Path -LiteralPath (Join-Path $ProductBackups[0].FullName '.devkit/mounts/research'))) -Message 'snapshot does not materialize or enumerate dataset mount content'
$ProductLocalFileCases = @(
    [pscustomobject]@{ Path = '.devkit/profile/tools/opencode/local.txt'; Source = $ProductLocalOverlay },
    [pscustomobject]@{ Path = '.devkit/config.local.json'; Source = $ProductLocalConfig },
    [pscustomobject]@{ Path = '.devkit/reports/git.log'; Source = $ProductLocalAudit }
)
foreach ($LocalFileCase in $ProductLocalFileCases) {
    $LocalEntry = @($ProductSnapshotManifest.entries | Where-Object { $_.path -eq $LocalFileCase.Path }) | Select-Object -First 1
    $LocalBackupPath = if ($null -ne $LocalEntry -and -not [string]::IsNullOrWhiteSpace([string]$LocalEntry.backup)) { Join-Path $ProductBackups[0].FullName ([string]$LocalEntry.backup) } else { '' }
    $LocalSourceHash = Get-DevKitFileHash -Path $LocalFileCase.Source
    Write-Check -Condition ($null -ne $LocalEntry -and $LocalEntry.kind -eq 'file' -and [string]$LocalEntry.sha256 -eq $LocalSourceHash -and -not [string]::IsNullOrWhiteSpace($LocalBackupPath) -and (Test-Path -LiteralPath $LocalBackupPath -PathType Leaf) -and (Get-DevKitFileHash -Path $LocalBackupPath) -eq $LocalSourceHash) -Message "snapshot hash-verifies local file $($LocalFileCase.Path)"
}
$MountSnapshot = New-DevKitSyncLocalSnapshot -ProjectRoot $ProductResetFixture.Root
$MountSnapshotEntry = @($MountSnapshot.Entries | Where-Object { $_.path -eq '.devkit/mounts/research' }) | Select-Object -First 1
Remove-DevKitLinkPath -Path $ProductMount
Restore-DevKitSyncLocalSnapshot -ProjectRoot $ProductResetFixture.Root -Snapshot $MountSnapshot
Write-Check -Condition ($null -ne $MountSnapshotEntry -and $MountSnapshotEntry.kind -eq 'directory-link' -and (Get-DevKitLinkTarget -Path $ProductMount) -eq $ProductMountTargetBefore) -Message 'local snapshot restores a missing dataset mount link'
Remove-Item -LiteralPath $MountSnapshot.Root -Recurse -Force
$ProductResetMetadataText = (Invoke-TestGit -RepositoryPath $ProductResetFixture.Repo -Arguments @('show', 'refs/devkit-sync/state:checkpoint.json')).Output -join "`n"
$ProductResetMetadata = $ProductResetMetadataText | ConvertFrom-Json
Write-Check -Condition ($ProductResetMetadata.operation -eq 'reset' -and $ProductResetMetadata.scope -eq 'product' -and $ProductResetMetadata.target -eq $ProductResetFixture.ProductTarget) -Message 'product reset records operation scope and target'
Write-Check -Condition ($ProductResetMetadata.parent -eq $ProductResetFixture.SecondCheckpoint -and $ProductResetMetadata.product.head -eq $ProductResetFixture.ProductTarget -and $ProductResetMetadata.devkit.head -eq $ProductResetFixture.DevKitCurrent) -Message 'product reset appends metadata with the previous checkpoint and current private HEAD'
$ProductResetStatus = Invoke-DevKit -Arguments @('sync', '-Path', $ProductResetFixture.Root, '-SyncAction', 'status')
Write-Check -Condition ($ProductResetStatus.ExitCode -eq 0 -and $ProductResetStatus.Output -match 'State: paired') -Message "product reset finishes paired: $($ProductResetStatus.Output)"
$ProductResetValidate = Invoke-DevKit -Arguments @('validate', '-Path', $ProductResetFixture.Root)
Write-Check -Condition ($ProductResetValidate.ExitCode -eq 0) -Message 'product reset passes ordinary validation'

Write-Host ''
Write-Host 'Test: reset preserves collected private source links' -ForegroundColor Cyan
$CollectedResetFixture = New-SyncResetTestFixture -Name 'sync-reset-collected' -WithCollectedSource
$CollectedHashBefore = Get-DevKitFileHash -Path $CollectedResetFixture.CollectedDestination
Remove-DevKitLinkPath -Path $CollectedResetFixture.CollectedSource
Write-DevKitTextFile -Path $CollectedResetFixture.CollectedSource -Content ('divergent real source' + [Environment]::NewLine)
$DivergentSourceReset = Invoke-DevKit -Arguments @('sync', '-Path', $CollectedResetFixture.Root, '-SyncAction', 'reset', '-Scope', 'product', '-To', $CollectedResetFixture.ProductTarget, '-Approve', '-PreserveLocal')
Write-Check -Condition ($DivergentSourceReset.ExitCode -eq 4 -and $DivergentSourceReset.Output -match 'Collected private source is not its recorded link') -Message "reset refuses a replaced collected source link: $($DivergentSourceReset.Output)"
Write-Check -Condition ($DivergentSourceReset.Output -match 'No repositories or local files were changed\.') -Message 'collected source refusal reports no changes'
$DivergentSourceProductHead = ([string](Invoke-TestGit -RepositoryPath $CollectedResetFixture.Root -Arguments @('rev-parse', 'HEAD')).Output | Select-Object -Last 1).Trim()
$DivergentSourcePrivateHead = ([string](Invoke-TestGit -RepositoryPath $CollectedResetFixture.Repo -Arguments @('rev-parse', 'HEAD')).Output | Select-Object -Last 1).Trim()
Write-Check -Condition ($DivergentSourceProductHead -eq $CollectedResetFixture.ProductCurrent -and $DivergentSourcePrivateHead -eq $CollectedResetFixture.DevKitCurrent) -Message 'collected source refusal leaves both working branches unchanged'
Remove-Item -LiteralPath $CollectedResetFixture.CollectedSource -Force
$CollectedReset = Invoke-DevKit -Arguments @('sync', '-Path', $CollectedResetFixture.Root, '-SyncAction', 'reset', '-Scope', 'product', '-To', $CollectedResetFixture.ProductTarget, '-Approve', '-PreserveLocal')
Write-Check -Condition ($CollectedReset.ExitCode -eq 0) -Message "reset with a collected source link succeeds: $($CollectedReset.Output)"
$RestoredSourceItem = Get-Item -LiteralPath $CollectedResetFixture.CollectedSource -Force
$RestoredSourceTarget = Get-DevKitLinkTarget -Path $CollectedResetFixture.CollectedSource
Write-Check -Condition ((Test-DevKitIsLink -Item $RestoredSourceItem) -and (Test-DevKitSamePath -FirstPath $RestoredSourceTarget -SecondPath $CollectedResetFixture.CollectedDestination)) -Message 'local snapshot restores a missing collected source link'
Write-Check -Condition ((Get-DevKitFileHash -Path $CollectedResetFixture.CollectedDestination) -eq $CollectedHashBefore) -Message 'reset preserves collected private store content'
Write-Check -Condition ([System.IO.File]::ReadAllText($CollectedResetFixture.CollectedSource) -match 'collected research body') -Message 'restored collected source exposes the preserved private content'
$CollectedBackups = @(Get-ChildItem -LiteralPath (Join-Path $CollectedResetFixture.Repo 'backups') -Directory -Filter 'sync-*' -ErrorAction SilentlyContinue)
$CollectedBackupManifest = Get-Content -LiteralPath (Join-Path $CollectedBackups[0].FullName 'manifest.json') -Raw | ConvertFrom-Json
$CollectedSourceEntry = @($CollectedBackupManifest.entries | Where-Object { $_.path -eq 'notes/research.md' }) | Select-Object -First 1
$CollectedStoreEntries = @($CollectedBackupManifest.entries | Where-Object { $_.path -like '*private/collected*' })
Write-Check -Condition ($CollectedBackups.Count -eq 1 -and $null -ne $CollectedSourceEntry -and $CollectedSourceEntry.kind -eq 'file-link' -and (Test-DevKitSamePath -FirstPath ([string]$CollectedSourceEntry.target) -SecondPath $CollectedResetFixture.CollectedDestination) -and [string]::IsNullOrEmpty([string]$CollectedSourceEntry.backup) -and [string]::IsNullOrEmpty([string]$CollectedSourceEntry.sha256)) -Message 'snapshot records the collected source link definition without copying data'
Write-Check -Condition ($CollectedStoreEntries.Count -eq 0 -and -not (Test-Path -LiteralPath (Join-Path $CollectedBackups[0].FullName '.devkit/private/collected'))) -Message 'snapshot does not copy collected private store content'
$CollectedResetStatus = Invoke-DevKit -Arguments @('sync', '-Path', $CollectedResetFixture.Root, '-SyncAction', 'status')
Write-Check -Condition ($CollectedResetStatus.ExitCode -eq 0 -and $CollectedResetStatus.Output -match 'State: paired') -Message "collected source reset finishes paired: $($CollectedResetStatus.Output)"
$CollectedResetValidate = Invoke-DevKit -Arguments @('validate', '-Path', $CollectedResetFixture.Root)
Write-Check -Condition ($CollectedResetValidate.ExitCode -eq 0) -Message 'collected source reset passes ordinary validation'

Write-Host ''
Write-Host 'Test: protected devkit reset' -ForegroundColor Cyan
$DevKitResetFixture = New-SyncResetTestFixture -Name 'sync-reset-devkit'
$DevKitReset = Invoke-DevKit -Arguments @('sync', '-Path', $DevKitResetFixture.Root, '-SyncAction', 'reset', '-Scope', 'devkit', '-To', $DevKitResetFixture.DevKitTarget, '-Approve', '-PreserveLocal')
Write-Check -Condition ($DevKitReset.ExitCode -eq 0) -Message "protected devkit reset succeeds: $($DevKitReset.Output)"
$DevKitResetProductHead = ([string](Invoke-TestGit -RepositoryPath $DevKitResetFixture.Root -Arguments @('rev-parse', 'HEAD')).Output | Select-Object -Last 1).Trim()
$DevKitResetPrivateHead = ([string](Invoke-TestGit -RepositoryPath $DevKitResetFixture.Repo -Arguments @('rev-parse', 'HEAD')).Output | Select-Object -Last 1).Trim()
Write-Check -Condition ($DevKitResetPrivateHead -eq $DevKitResetFixture.DevKitTarget) -Message 'devkit reset moves only the private branch to its target'
Write-Check -Condition ($DevKitResetProductHead -eq $DevKitResetFixture.ProductCurrent) -Message 'devkit reset preserves the product working-branch HEAD'
Write-Check -Condition ([System.IO.File]::ReadAllText($DevKitResetFixture.ProductFile) -eq ('product v2' + [Environment]::NewLine)) -Message 'devkit reset preserves product content'
$DevKitProfileText = [System.IO.File]::ReadAllText((Join-Path $DevKitResetFixture.Repo 'profile/AGENTS.md'))
Write-Check -Condition ($DevKitProfileText -notmatch 'Private v2') -Message 'devkit reset restores private tracked target content'
$DevKitResetMetadata = ((Invoke-TestGit -RepositoryPath $DevKitResetFixture.Repo -Arguments @('show', 'refs/devkit-sync/state:checkpoint.json')).Output -join "`n") | ConvertFrom-Json
Write-Check -Condition ($DevKitResetMetadata.operation -eq 'reset' -and $DevKitResetMetadata.scope -eq 'devkit' -and $DevKitResetMetadata.target -eq $DevKitResetFixture.DevKitTarget) -Message 'devkit reset records operation scope and target'
Write-Check -Condition ($DevKitResetMetadata.parent -eq $DevKitResetFixture.SecondCheckpoint -and $DevKitResetMetadata.product.head -eq $DevKitResetFixture.ProductCurrent -and $DevKitResetMetadata.devkit.head -eq $DevKitResetFixture.DevKitTarget) -Message 'devkit reset appends metadata with current product and target private HEADs'
$DevKitResetStatus = Invoke-DevKit -Arguments @('sync', '-Path', $DevKitResetFixture.Root, '-SyncAction', 'status')
Write-Check -Condition ($DevKitResetStatus.ExitCode -eq 0 -and $DevKitResetStatus.Output -match 'State: paired') -Message "devkit reset finishes paired: $($DevKitResetStatus.Output)"
$DevKitResetValidate = Invoke-DevKit -Arguments @('validate', '-Path', $DevKitResetFixture.Root)
Write-Check -Condition ($DevKitResetValidate.ExitCode -eq 0) -Message 'devkit reset passes ordinary validation'

Write-Host ''
Write-Host 'Test: protected product uncommit' -ForegroundColor Cyan
$ProductUncommitFixture = New-SyncResetTestFixture -Name 'sync-uncommit-product'
$ProductUncommitGeneratedPath = Join-Path $ProductUncommitFixture.Repo 'generated/AGENTS.md'
$ProductUncommitGeneratedHash = Get-DevKitFileHash -Path $ProductUncommitGeneratedPath
$ProductUncommit = Invoke-DevKit -Arguments @('sync', '-Path', $ProductUncommitFixture.Root, '-SyncAction', 'uncommit', '-Scope', 'product', '-To', $ProductUncommitFixture.ProductTarget, '-Approve', '-PreserveLocal')
Write-Check -Condition ($ProductUncommit.ExitCode -eq 0) -Message "protected product uncommit succeeds: $($ProductUncommit.Output)"
$ProductUncommitHead = ([string](Invoke-TestGit -RepositoryPath $ProductUncommitFixture.Root -Arguments @('rev-parse', 'HEAD')).Output | Select-Object -Last 1).Trim()
$ProductUncommitPrivateHead = ([string](Invoke-TestGit -RepositoryPath $ProductUncommitFixture.Repo -Arguments @('rev-parse', 'HEAD')).Output | Select-Object -Last 1).Trim()
Write-Check -Condition ($ProductUncommitHead -eq $ProductUncommitFixture.ProductTarget) -Message 'product uncommit moves the product branch to its target'
Write-Check -Condition ($ProductUncommitPrivateHead -eq $ProductUncommitFixture.DevKitCurrent) -Message 'product uncommit preserves private HEAD'
Write-Check -Condition ([System.IO.File]::ReadAllText($ProductUncommitFixture.ProductFile) -eq ('product v2' + [Environment]::NewLine)) -Message 'product uncommit preserves current product content'
$ProductUncommitStaged = Invoke-TestGit -RepositoryPath $ProductUncommitFixture.Root -Arguments @('diff', '--cached', '--name-only')
Write-Check -Condition ($ProductUncommitStaged.Output -contains 'product-file.txt') -Message 'product uncommit leaves former committed content staged'
$ProductUncommitBackups = @(Get-ChildItem -LiteralPath (Join-Path $ProductUncommitFixture.Repo 'backups') -Directory -Filter 'sync-*' -ErrorAction SilentlyContinue)
Write-Check -Condition ($ProductUncommitBackups.Count -eq 1) -Message 'product uncommit retains its local snapshot'
$ProductUncommitMetadata = ((Invoke-TestGit -RepositoryPath $ProductUncommitFixture.Repo -Arguments @('show', 'refs/devkit-sync/state:checkpoint.json')).Output -join "`n") | ConvertFrom-Json
Write-Check -Condition ($ProductUncommitMetadata.operation -eq 'uncommit' -and $ProductUncommitMetadata.scope -eq 'product' -and $ProductUncommitMetadata.target -eq $ProductUncommitFixture.ProductTarget) -Message 'product uncommit records operation scope and target'
Write-Check -Condition ($ProductUncommitMetadata.parent -eq $ProductUncommitFixture.SecondCheckpoint -and $ProductUncommitMetadata.devkit.head -eq $ProductUncommitFixture.DevKitCurrent) -Message 'product uncommit appends audit metadata with current private HEAD'
Write-Check -Condition ((Get-DevKitFileHash -Path $ProductUncommitGeneratedPath) -eq $ProductUncommitGeneratedHash) -Message 'product uncommit does not run setup or regenerate tracked inputs'
$ProductUncommitStatus = Invoke-DevKit -Arguments @('sync', '-Path', $ProductUncommitFixture.Root, '-SyncAction', 'status')
Write-Check -Condition ($ProductUncommitStatus.Output -match 'State: dirty' -and $ProductUncommitStatus.Output -match 'staged=True') -Message "product uncommit reports staged dirty state: $($ProductUncommitStatus.Output)"

Write-Host ''
Write-Host 'Test: protected devkit uncommit' -ForegroundColor Cyan
$DevKitUncommitFixture = New-SyncResetTestFixture -Name 'sync-uncommit-devkit'
$DevKitUncommit = Invoke-DevKit -Arguments @('sync', '-Path', $DevKitUncommitFixture.Root, '-SyncAction', 'uncommit', '-Scope', 'devkit', '-To', $DevKitUncommitFixture.DevKitTarget, '-Approve', '-PreserveLocal')
Write-Check -Condition ($DevKitUncommit.ExitCode -eq 0) -Message "protected devkit uncommit succeeds: $($DevKitUncommit.Output)"
$DevKitUncommitProductHead = ([string](Invoke-TestGit -RepositoryPath $DevKitUncommitFixture.Root -Arguments @('rev-parse', 'HEAD')).Output | Select-Object -Last 1).Trim()
$DevKitUncommitPrivateHead = ([string](Invoke-TestGit -RepositoryPath $DevKitUncommitFixture.Repo -Arguments @('rev-parse', 'HEAD')).Output | Select-Object -Last 1).Trim()
Write-Check -Condition ($DevKitUncommitPrivateHead -eq $DevKitUncommitFixture.DevKitTarget -and $DevKitUncommitProductHead -eq $DevKitUncommitFixture.ProductCurrent) -Message 'devkit uncommit moves only private HEAD'
$DevKitUncommitStaged = Invoke-TestGit -RepositoryPath $DevKitUncommitFixture.Repo -Arguments @('diff', '--cached', '--name-only')
Write-Check -Condition ($DevKitUncommitStaged.Output -contains 'profile/AGENTS.md') -Message 'devkit uncommit leaves private target changes staged'
$DevKitUncommitMetadata = ((Invoke-TestGit -RepositoryPath $DevKitUncommitFixture.Repo -Arguments @('show', 'refs/devkit-sync/state:checkpoint.json')).Output -join "`n") | ConvertFrom-Json
Write-Check -Condition ($DevKitUncommitMetadata.operation -eq 'uncommit' -and $DevKitUncommitMetadata.scope -eq 'devkit' -and $DevKitUncommitMetadata.product.head -eq $DevKitUncommitFixture.ProductCurrent -and $DevKitUncommitMetadata.devkit.head -eq $DevKitUncommitFixture.DevKitTarget) -Message 'devkit uncommit records current product and target private HEADs'
$DevKitUncommitStatus = Invoke-DevKit -Arguments @('sync', '-Path', $DevKitUncommitFixture.Root, '-SyncAction', 'status')
Write-Check -Condition ($DevKitUncommitStatus.Output -match 'State: dirty' -and $DevKitUncommitStatus.Output -match 'staged=True') -Message 'devkit uncommit reports staged dirty state'

Write-Host ''
Write-Host 'Test: protected workspace reset' -ForegroundColor Cyan
$WorkspaceResetFixture = New-SyncResetTestFixture -Name 'sync-reset-workspace'
$WorkspaceInvalidCheckpoint = Invoke-DevKit -Arguments @('sync', '-Path', $WorkspaceResetFixture.Root, '-SyncAction', 'reset', '-Scope', 'workspace', '-To', 'abc', '-Approve', '-PreserveLocal')
Write-Check -Condition ($WorkspaceInvalidCheckpoint.ExitCode -eq 1 -and $WorkspaceInvalidCheckpoint.Output -match 'full 40-character metadata commit ids') -Message "workspace reset refuses a malformed checkpoint id: $($WorkspaceInvalidCheckpoint.Output)"
$MissingWorkspaceCheckpoint = '0123456789abcdef0123456789abcdef01234567'
$WorkspaceUnavailable = Invoke-DevKit -Arguments @('sync', '-Path', $WorkspaceResetFixture.Root, '-SyncAction', 'reset', '-Scope', 'workspace', '-To', $MissingWorkspaceCheckpoint, '-Approve', '-PreserveLocal')
Write-Check -Condition ($WorkspaceUnavailable.ExitCode -eq 4 -and $WorkspaceUnavailable.Output -match 'Workspace checkpoint is not available locally') -Message "workspace reset refuses an unavailable local checkpoint: $($WorkspaceUnavailable.Output)"
$CurrentWorkspaceCheckpoint = Get-SyncFixtureCheckpoint -Fixture $WorkspaceResetFixture
$DivergentWorkspacePayload = Copy-SyncCheckpointPayload -Checkpoint $CurrentWorkspaceCheckpoint
$DivergentWorkspaceCheckpoint = New-SyncTestMetadataCommit -RepositoryPath $WorkspaceResetFixture.Repo -Content (($DivergentWorkspacePayload | ConvertTo-Json -Depth 20) + [Environment]::NewLine) -Message 'Divergent workspace checkpoint'
$WorkspaceDivergent = Invoke-DevKit -Arguments @('sync', '-Path', $WorkspaceResetFixture.Root, '-SyncAction', 'reset', '-Scope', 'workspace', '-To', $DivergentWorkspaceCheckpoint, '-Approve', '-PreserveLocal')
Write-Check -Condition ($WorkspaceDivergent.ExitCode -eq 4 -and $WorkspaceDivergent.Output -match 'is not an ancestor of the current sync metadata state') -Message "workspace reset refuses a divergent checkpoint: $($WorkspaceDivergent.Output)"
$WorkspaceRefusalProductHead = ([string](Invoke-TestGit -RepositoryPath $WorkspaceResetFixture.Root -Arguments @('rev-parse', 'HEAD')).Output | Select-Object -Last 1).Trim()
$WorkspaceRefusalPrivateHead = ([string](Invoke-TestGit -RepositoryPath $WorkspaceResetFixture.Repo -Arguments @('rev-parse', 'HEAD')).Output | Select-Object -Last 1).Trim()
$WorkspaceRefusalMetadata = ([string](Invoke-TestGit -RepositoryPath $WorkspaceResetFixture.Repo -Arguments @('rev-parse', 'refs/devkit-sync/state')).Output | Select-Object -Last 1).Trim()
Write-Check -Condition ($WorkspaceRefusalProductHead -eq $WorkspaceResetFixture.ProductCurrent -and $WorkspaceRefusalPrivateHead -eq $WorkspaceResetFixture.DevKitCurrent -and $WorkspaceRefusalMetadata -eq $WorkspaceResetFixture.SecondCheckpoint) -Message 'workspace target refusals leave refs unchanged'
$WorkspaceTargetCheckpoint = ((Invoke-TestGit -RepositoryPath $WorkspaceResetFixture.Repo -Arguments @('show', ($WorkspaceResetFixture.FirstCheckpoint + ':checkpoint.json'))).Output -join "`n") | ConvertFrom-Json
$WorkspaceReset = Invoke-DevKit -Arguments @('sync', '-Path', $WorkspaceResetFixture.Root, '-SyncAction', 'reset', '-Scope', 'workspace', '-To', $WorkspaceResetFixture.FirstCheckpoint, '-Approve', '-PreserveLocal')
Write-Check -Condition ($WorkspaceReset.ExitCode -eq 0) -Message "protected workspace reset succeeds: $($WorkspaceReset.Output)"
$WorkspaceResetProductHead = ([string](Invoke-TestGit -RepositoryPath $WorkspaceResetFixture.Root -Arguments @('rev-parse', 'HEAD')).Output | Select-Object -Last 1).Trim()
$WorkspaceResetPrivateHead = ([string](Invoke-TestGit -RepositoryPath $WorkspaceResetFixture.Repo -Arguments @('rev-parse', 'HEAD')).Output | Select-Object -Last 1).Trim()
Write-Check -Condition ($WorkspaceResetProductHead -eq $WorkspaceResetFixture.ProductTarget -and $WorkspaceResetPrivateHead -eq $WorkspaceResetFixture.DevKitTarget) -Message 'workspace reset restores exact product and private HEADs'
Write-Check -Condition ([System.IO.File]::ReadAllText($WorkspaceResetFixture.ProductFile) -eq ('product v1' + "`n")) -Message 'workspace reset restores product target content'
Write-Check -Condition ([System.IO.File]::ReadAllText((Join-Path $WorkspaceResetFixture.Repo 'profile/AGENTS.md')) -notmatch 'Private v2') -Message 'workspace reset restores private target content'
$WorkspaceResetMetadata = ((Invoke-TestGit -RepositoryPath $WorkspaceResetFixture.Repo -Arguments @('show', 'refs/devkit-sync/state:checkpoint.json')).Output -join "`n") | ConvertFrom-Json
Write-Check -Condition ($WorkspaceResetMetadata.operation -eq 'reset' -and $WorkspaceResetMetadata.scope -eq 'workspace' -and $WorkspaceResetMetadata.target -eq $WorkspaceResetFixture.FirstCheckpoint) -Message 'workspace reset records operation scope and checkpoint target'
Write-Check -Condition ($WorkspaceResetMetadata.parent -eq $WorkspaceResetFixture.SecondCheckpoint -and $WorkspaceResetMetadata.inventory.sha256 -eq $WorkspaceTargetCheckpoint.inventory.sha256) -Message 'workspace reset appends metadata with the target inventory digest'
$WorkspaceResetStatus = Invoke-DevKit -Arguments @('sync', '-Path', $WorkspaceResetFixture.Root, '-SyncAction', 'status')
Write-Check -Condition ($WorkspaceResetStatus.Output -match 'State: paired') -Message "workspace reset finishes paired: $($WorkspaceResetStatus.Output)"
$WorkspaceResetValidate = Invoke-DevKit -Arguments @('validate', '-Path', $WorkspaceResetFixture.Root)
Write-Check -Condition ($WorkspaceResetValidate.ExitCode -eq 0) -Message 'workspace reset passes ordinary validation'

Write-Host ''
Write-Host 'Test: protected workspace uncommit' -ForegroundColor Cyan
$WorkspaceUncommitFixture = New-SyncResetTestFixture -Name 'sync-uncommit-workspace'
$WorkspaceUncommit = Invoke-DevKit -Arguments @('sync', '-Path', $WorkspaceUncommitFixture.Root, '-SyncAction', 'uncommit', '-Scope', 'workspace', '-To', $WorkspaceUncommitFixture.FirstCheckpoint, '-Approve', '-PreserveLocal')
Write-Check -Condition ($WorkspaceUncommit.ExitCode -eq 0) -Message "protected workspace uncommit succeeds: $($WorkspaceUncommit.Output)"
$WorkspaceUncommitProductHead = ([string](Invoke-TestGit -RepositoryPath $WorkspaceUncommitFixture.Root -Arguments @('rev-parse', 'HEAD')).Output | Select-Object -Last 1).Trim()
$WorkspaceUncommitPrivateHead = ([string](Invoke-TestGit -RepositoryPath $WorkspaceUncommitFixture.Repo -Arguments @('rev-parse', 'HEAD')).Output | Select-Object -Last 1).Trim()
Write-Check -Condition ($WorkspaceUncommitProductHead -eq $WorkspaceUncommitFixture.ProductTarget -and $WorkspaceUncommitPrivateHead -eq $WorkspaceUncommitFixture.DevKitTarget) -Message 'workspace uncommit moves product and private HEADs to recorded targets'
Write-Check -Condition ([System.IO.File]::ReadAllText($WorkspaceUncommitFixture.ProductFile) -eq ('product v2' + [Environment]::NewLine)) -Message 'workspace uncommit preserves current product content'
Write-Check -Condition ([System.IO.File]::ReadAllText((Join-Path $WorkspaceUncommitFixture.Repo 'profile/AGENTS.md')) -match 'Private v2') -Message 'workspace uncommit preserves current private content'
$WorkspaceUncommitProductStaged = Invoke-TestGit -RepositoryPath $WorkspaceUncommitFixture.Root -Arguments @('diff', '--cached', '--name-only')
$WorkspaceUncommitPrivateStaged = Invoke-TestGit -RepositoryPath $WorkspaceUncommitFixture.Repo -Arguments @('diff', '--cached', '--name-only')
Write-Check -Condition ($WorkspaceUncommitProductStaged.Output -contains 'product-file.txt' -and $WorkspaceUncommitPrivateStaged.Output -contains 'profile/AGENTS.md') -Message 'workspace uncommit leaves product and private changes staged'
$WorkspaceUncommitMetadata = ((Invoke-TestGit -RepositoryPath $WorkspaceUncommitFixture.Repo -Arguments @('show', 'refs/devkit-sync/state:checkpoint.json')).Output -join "`n") | ConvertFrom-Json
Write-Check -Condition ($WorkspaceUncommitMetadata.operation -eq 'uncommit' -and $WorkspaceUncommitMetadata.scope -eq 'workspace' -and $WorkspaceUncommitMetadata.target -eq $WorkspaceUncommitFixture.FirstCheckpoint) -Message 'workspace uncommit records operation scope and checkpoint target'
$WorkspaceUncommitStatus = Invoke-DevKit -Arguments @('sync', '-Path', $WorkspaceUncommitFixture.Root, '-SyncAction', 'status')
Write-Check -Condition ($WorkspaceUncommitStatus.Output -match 'State: dirty' -and $WorkspaceUncommitStatus.Output -match 'staged=True') -Message 'workspace uncommit reports staged dirty state'

Write-Host ''
Write-Host 'Test: workspace reset with recorded submodule pin' -ForegroundColor Cyan
$SubmoduleResetFixture = New-SyncSubmoduleResetTestFixture -Name 'sync-reset-submodule'
$ProductPinReset = Invoke-DevKit -Arguments @('sync', '-Path', $SubmoduleResetFixture.Root, '-SyncAction', 'reset', '-Scope', 'product', '-To', $SubmoduleResetFixture.ProductTarget, '-Approve', '-PreserveLocal')
Write-Check -Condition ($ProductPinReset.ExitCode -eq 4 -and $ProductPinReset.Output -match 'different pin') -Message "product-only reset refuses to strand a submodule pin: $($ProductPinReset.Output)"
$PinRefusalProductHead = ([string](Invoke-TestGit -RepositoryPath $SubmoduleResetFixture.Root -Arguments @('rev-parse', 'HEAD')).Output | Select-Object -Last 1).Trim()
$PinRefusalChildHead = ([string](Invoke-TestGit -RepositoryPath $SubmoduleResetFixture.Child -Arguments @('rev-parse', 'HEAD')).Output | Select-Object -Last 1).Trim()
Write-Check -Condition ($PinRefusalProductHead -eq $SubmoduleResetFixture.ProductCurrent -and $PinRefusalChildHead -eq $SubmoduleResetFixture.ChildCurrent) -Message 'pin refusal leaves product and child HEADs unchanged'

$PinDriftChild = Invoke-TestGit -RepositoryPath $SubmoduleResetFixture.Child -Arguments @('reset', '--hard', $SubmoduleResetFixture.ChildTarget)
Write-Check -Condition ($PinDriftChild.ExitCode -eq 0) -Message 'pin drift fixture moves the child HEAD'
$PinDriftReset = Invoke-DevKit -Arguments @('sync', '-Path', $SubmoduleResetFixture.Root, '-SyncAction', 'reset', '-Scope', 'product', '-To', $SubmoduleResetFixture.ProductTarget, '-Approve', '-PreserveLocal')
Write-Check -Condition ($PinDriftReset.ExitCode -eq 4 -and $PinDriftReset.Output -match 'Reset found existing submodule pin drift') -Message "reset refuses existing submodule pin drift: $($PinDriftReset.Output)"
$PinDriftRestore = Invoke-TestGit -RepositoryPath $SubmoduleResetFixture.Child -Arguments @('reset', '--hard', $SubmoduleResetFixture.ChildCurrent)
Write-Check -Condition ($PinDriftRestore.ExitCode -eq 0) -Message 'pin drift fixture restores the child HEAD'

$ProductMissingGitlinkReset = Invoke-DevKit -Arguments @('sync', '-Path', $SubmoduleResetFixture.Root, '-SyncAction', 'reset', '-Scope', 'product', '-To', $SubmoduleResetFixture.ProductRoot, '-Approve', '-PreserveLocal')
Write-Check -Condition ($ProductMissingGitlinkReset.ExitCode -eq 4 -and $ProductMissingGitlinkReset.Output -match "Product target has no unambiguous gitlink for submodule 'child'") -Message "product reset refuses a target without the child gitlink: $($ProductMissingGitlinkReset.Output)"

$SubmoduleCheckpoint = Get-SyncFixtureCheckpoint -Fixture $SubmoduleResetFixture
$MissingCheckpointCommit = New-SyncTestMetadataCommit -RepositoryPath $SubmoduleResetFixture.Repo -Content ('{}' + [Environment]::NewLine) -FileName 'other.json' -Message 'Metadata without checkpoint'
$WorkspaceIncompleteCommit = Invoke-DevKit -Arguments @('sync', '-Path', $SubmoduleResetFixture.Root, '-SyncAction', 'reset', '-Scope', 'workspace', '-To', $MissingCheckpointCommit, '-Approve', '-PreserveLocal')
Write-Check -Condition ($WorkspaceIncompleteCommit.ExitCode -eq 4 -and $WorkspaceIncompleteCommit.Output -match 'is not a complete DevKit sync checkpoint') -Message "workspace reset refuses metadata without checkpoint.json: $($WorkspaceIncompleteCommit.Output)"

$SchemaPayload = Copy-SyncCheckpointPayload -Checkpoint $SubmoduleCheckpoint
$SchemaPayload.schema = 2
$SchemaCommit = New-SyncTestMetadataCommit -RepositoryPath $SubmoduleResetFixture.Repo -Content (($SchemaPayload | ConvertTo-Json -Depth 20) + [Environment]::NewLine) -Message 'Schema 2 checkpoint'
$SchemaReset = Invoke-DevKit -Arguments @('sync', '-Path', $SubmoduleResetFixture.Root, '-SyncAction', 'reset', '-Scope', 'workspace', '-To', $SchemaCommit, '-Approve', '-PreserveLocal')
Write-Check -Condition ($SchemaReset.ExitCode -eq 4 -and $SchemaReset.Output -match 'not a complete schema 1 checkpoint with an inventory digest') -Message "workspace reset refuses a non-schema-1 checkpoint: $($SchemaReset.Output)"
$DigestPayload = Copy-SyncCheckpointPayload -Checkpoint $SubmoduleCheckpoint
$DigestPayload.inventory.sha256 = 'abc'
$DigestCommit = New-SyncTestMetadataCommit -RepositoryPath $SubmoduleResetFixture.Repo -Content (($DigestPayload | ConvertTo-Json -Depth 20) + [Environment]::NewLine) -Message 'Bad digest checkpoint'
$DigestReset = Invoke-DevKit -Arguments @('sync', '-Path', $SubmoduleResetFixture.Root, '-SyncAction', 'reset', '-Scope', 'workspace', '-To', $DigestCommit, '-Approve', '-PreserveLocal')
Write-Check -Condition ($DigestReset.ExitCode -eq 4 -and $DigestReset.Output -match 'not a complete schema 1 checkpoint with an inventory digest') -Message "workspace reset refuses a checkpoint without an inventory digest: $($DigestReset.Output)"

$BranchPayload = Copy-SyncCheckpointPayload -Checkpoint $SubmoduleCheckpoint
$BranchPayload.product.branch = 'elsewhere'
$BranchCommit = New-SyncTestMetadataCommit -RepositoryPath $SubmoduleResetFixture.Repo -Content (($BranchPayload | ConvertTo-Json -Depth 20) + [Environment]::NewLine) -Message 'Different branch checkpoint'
$BranchReset = Invoke-DevKit -Arguments @('sync', '-Path', $SubmoduleResetFixture.Root, '-SyncAction', 'reset', '-Scope', 'workspace', '-To', $BranchCommit, '-Approve', '-PreserveLocal')
Write-Check -Condition ($BranchReset.ExitCode -eq 4 -and $BranchReset.Output -match 'Workspace target branches differ from current branches') -Message "workspace reset refuses different checkpoint branches: $($BranchReset.Output)"

$MissingMappingPayload = Copy-SyncCheckpointPayload -Checkpoint $SubmoduleCheckpoint
$MissingMappingPayload.repositories = @()
$MissingMappingCommit = New-SyncTestMetadataCommit -RepositoryPath $SubmoduleResetFixture.Repo -Content (($MissingMappingPayload | ConvertTo-Json -Depth 20) + [Environment]::NewLine) -Message 'Missing mapping checkpoint'
$MissingMappingReset = Invoke-DevKit -Arguments @('sync', '-Path', $SubmoduleResetFixture.Root, '-SyncAction', 'reset', '-Scope', 'workspace', '-To', $MissingMappingCommit, '-Approve', '-PreserveLocal')
Write-Check -Condition ($MissingMappingReset.ExitCode -eq 4 -and $MissingMappingReset.Output -match 'repository mappings are missing, duplicate or different') -Message "workspace reset refuses missing repository mappings: $($MissingMappingReset.Output)"
$DuplicateMappingPayload = Copy-SyncCheckpointPayload -Checkpoint $SubmoduleCheckpoint
$DuplicateChild = @($DuplicateMappingPayload.repositories)[0] | ConvertTo-Json -Depth 10 | ConvertFrom-Json
$DuplicateMappingPayload.repositories = @($DuplicateChild, $DuplicateChild)
$DuplicateMappingCommit = New-SyncTestMetadataCommit -RepositoryPath $SubmoduleResetFixture.Repo -Content (($DuplicateMappingPayload | ConvertTo-Json -Depth 20) + [Environment]::NewLine) -Message 'Duplicate mapping checkpoint'
$DuplicateMappingReset = Invoke-DevKit -Arguments @('sync', '-Path', $SubmoduleResetFixture.Root, '-SyncAction', 'reset', '-Scope', 'workspace', '-To', $DuplicateMappingCommit, '-Approve', '-PreserveLocal')
Write-Check -Condition ($DuplicateMappingReset.ExitCode -eq 4 -and $DuplicateMappingReset.Output -match 'repository mappings are missing, duplicate or different') -Message "workspace reset refuses duplicate repository mappings: $($DuplicateMappingReset.Output)"
$DifferentMappingPayload = Copy-SyncCheckpointPayload -Checkpoint $SubmoduleCheckpoint
$DifferentChild = @($DifferentMappingPayload.repositories)[0]
$DifferentChild.id = 'other'
$DifferentMappingCommit = New-SyncTestMetadataCommit -RepositoryPath $SubmoduleResetFixture.Repo -Content (($DifferentMappingPayload | ConvertTo-Json -Depth 20) + [Environment]::NewLine) -Message 'Different mapping checkpoint'
$DifferentMappingReset = Invoke-DevKit -Arguments @('sync', '-Path', $SubmoduleResetFixture.Root, '-SyncAction', 'reset', '-Scope', 'workspace', '-To', $DifferentMappingCommit, '-Approve', '-PreserveLocal')
Write-Check -Condition ($DifferentMappingReset.ExitCode -eq 4 -and $DifferentMappingReset.Output -match 'repository mappings are missing, duplicate or different') -Message "workspace reset refuses different repository mappings: $($DifferentMappingReset.Output)"

$IncompleteMappingPayload = Copy-SyncCheckpointPayload -Checkpoint $SubmoduleCheckpoint
$IncompleteChild = @($IncompleteMappingPayload.repositories)[0]
$IncompleteChild.head = ''
$IncompleteMappingCommit = New-SyncTestMetadataCommit -RepositoryPath $SubmoduleResetFixture.Repo -Content (($IncompleteMappingPayload | ConvertTo-Json -Depth 20) + [Environment]::NewLine) -Message 'Incomplete mapping checkpoint'
$IncompleteMappingReset = Invoke-DevKit -Arguments @('sync', '-Path', $SubmoduleResetFixture.Root, '-SyncAction', 'reset', '-Scope', 'workspace', '-To', $IncompleteMappingCommit, '-Approve', '-PreserveLocal')
Write-Check -Condition ($IncompleteMappingReset.ExitCode -eq 4 -and $IncompleteMappingReset.Output -match "Workspace target mapping for repository 'child' is incomplete") -Message "workspace reset refuses an incomplete repository mapping: $($IncompleteMappingReset.Output)"
$RepoBranchPayload = Copy-SyncCheckpointPayload -Checkpoint $SubmoduleCheckpoint
$RepoBranchChild = @($RepoBranchPayload.repositories)[0]
$RepoBranchChild.branch = 'elsewhere'
$RepoBranchCommit = New-SyncTestMetadataCommit -RepositoryPath $SubmoduleResetFixture.Repo -Content (($RepoBranchPayload | ConvertTo-Json -Depth 20) + [Environment]::NewLine) -Message 'Different repository branch checkpoint'
$RepoBranchReset = Invoke-DevKit -Arguments @('sync', '-Path', $SubmoduleResetFixture.Root, '-SyncAction', 'reset', '-Scope', 'workspace', '-To', $RepoBranchCommit, '-Approve', '-PreserveLocal')
Write-Check -Condition ($RepoBranchReset.ExitCode -eq 4 -and $RepoBranchReset.Output -match "Workspace target branch differs for repository 'child'") -Message "workspace reset refuses a different repository branch: $($RepoBranchReset.Output)"

$PinPayload = Copy-SyncCheckpointPayload -Checkpoint $SubmoduleCheckpoint
$PinChild = @($PinPayload.repositories)[0]
$PinChild.head = $SubmoduleResetFixture.ChildCurrent
$PinChild.pin = $SubmoduleResetFixture.ChildTarget
$PinCommit = New-SyncTestMetadataCommit -RepositoryPath $SubmoduleResetFixture.Repo -Content (($PinPayload | ConvertTo-Json -Depth 20) + [Environment]::NewLine) -Message 'Ambiguous pin checkpoint'
$PinReset = Invoke-DevKit -Arguments @('sync', '-Path', $SubmoduleResetFixture.Root, '-SyncAction', 'reset', '-Scope', 'workspace', '-To', $PinCommit, '-Approve', '-PreserveLocal')
Write-Check -Condition ($PinReset.ExitCode -eq 4 -and $PinReset.Output -match "ambiguous pin data for submodule 'child'") -Message "workspace reset refuses ambiguous checkpoint pin data: $($PinReset.Output)"
$GitlinkPayload = Copy-SyncCheckpointPayload -Checkpoint $SubmoduleCheckpoint
$GitlinkPayload.product.head = $SubmoduleResetFixture.ProductTarget
$GitlinkChild = @($GitlinkPayload.repositories)[0]
$GitlinkChild.head = $SubmoduleResetFixture.ChildCurrent
$GitlinkChild.pin = $SubmoduleResetFixture.ChildCurrent
$GitlinkCommit = New-SyncTestMetadataCommit -RepositoryPath $SubmoduleResetFixture.Repo -Content (($GitlinkPayload | ConvertTo-Json -Depth 20) + [Environment]::NewLine) -Message 'Gitlink mismatch checkpoint'
$GitlinkReset = Invoke-DevKit -Arguments @('sync', '-Path', $SubmoduleResetFixture.Root, '-SyncAction', 'reset', '-Scope', 'workspace', '-To', $GitlinkCommit, '-Approve', '-PreserveLocal')
Write-Check -Condition ($GitlinkReset.ExitCode -eq 4 -and $GitlinkReset.Output -match "root gitlink does not match child 'child'") -Message "workspace reset refuses a checkpoint gitlink mismatch: $($GitlinkReset.Output)"
$AncestryPayload = Copy-SyncCheckpointPayload -Checkpoint $SubmoduleCheckpoint
$AncestryCommit = New-SyncTestMetadataCommit -RepositoryPath $SubmoduleResetFixture.Repo -Content (($AncestryPayload | ConvertTo-Json -Depth 20) + [Environment]::NewLine) -Message 'Unrelated valid checkpoint'
$AncestryReset = Invoke-DevKit -Arguments @('sync', '-Path', $SubmoduleResetFixture.Root, '-SyncAction', 'reset', '-Scope', 'workspace', '-To', $AncestryCommit, '-Approve', '-PreserveLocal')
Write-Check -Condition ($AncestryReset.ExitCode -eq 4 -and $AncestryReset.Output -match 'is not an ancestor of the current sync metadata state') -Message "workspace reset refuses a non-ancestor checkpoint: $($AncestryReset.Output)"

$SubmoduleRefusalProductHead = ([string](Invoke-TestGit -RepositoryPath $SubmoduleResetFixture.Root -Arguments @('rev-parse', 'HEAD')).Output | Select-Object -Last 1).Trim()
$SubmoduleRefusalChildHead = ([string](Invoke-TestGit -RepositoryPath $SubmoduleResetFixture.Child -Arguments @('rev-parse', 'HEAD')).Output | Select-Object -Last 1).Trim()
$SubmoduleRefusalPrivateHead = ([string](Invoke-TestGit -RepositoryPath $SubmoduleResetFixture.Repo -Arguments @('rev-parse', 'HEAD')).Output | Select-Object -Last 1).Trim()
$SubmoduleRefusalMetadata = ([string](Invoke-TestGit -RepositoryPath $SubmoduleResetFixture.Repo -Arguments @('rev-parse', 'refs/devkit-sync/state')).Output | Select-Object -Last 1).Trim()
$SubmoduleRefusalBackups = @(Get-ChildItem -LiteralPath (Join-Path $SubmoduleResetFixture.Repo 'backups') -Directory -Filter 'sync-*' -ErrorAction SilentlyContinue)
Write-Check -Condition ($SubmoduleRefusalProductHead -eq $SubmoduleResetFixture.ProductCurrent -and $SubmoduleRefusalChildHead -eq $SubmoduleResetFixture.ChildCurrent -and $SubmoduleRefusalPrivateHead -eq $SubmoduleResetFixture.DevKitCurrent -and $SubmoduleRefusalMetadata -eq $SubmoduleResetFixture.SecondCheckpoint) -Message 'workspace checkpoint refusals leave all repository refs unchanged'
Write-Check -Condition ($SubmoduleRefusalBackups.Count -eq 0) -Message 'workspace checkpoint refusals create no local snapshot'

$SubmoduleReset = Invoke-DevKit -Arguments @('sync', '-Path', $SubmoduleResetFixture.Root, '-SyncAction', 'reset', '-Scope', 'workspace', '-To', $SubmoduleResetFixture.FirstCheckpoint, '-Approve', '-PreserveLocal')
Write-Check -Condition ($SubmoduleReset.ExitCode -eq 0) -Message "workspace reset restores the recorded child and gitlink: $($SubmoduleReset.Output)"
$SubmoduleResetProductHead = ([string](Invoke-TestGit -RepositoryPath $SubmoduleResetFixture.Root -Arguments @('rev-parse', 'HEAD')).Output | Select-Object -Last 1).Trim()
$SubmoduleResetChildHead = ([string](Invoke-TestGit -RepositoryPath $SubmoduleResetFixture.Child -Arguments @('rev-parse', 'HEAD')).Output | Select-Object -Last 1).Trim()
$SubmoduleResetPrivateHead = ([string](Invoke-TestGit -RepositoryPath $SubmoduleResetFixture.Repo -Arguments @('rev-parse', 'HEAD')).Output | Select-Object -Last 1).Trim()
Write-Check -Condition ($SubmoduleResetProductHead -eq $SubmoduleResetFixture.ProductTarget -and $SubmoduleResetChildHead -eq $SubmoduleResetFixture.ChildTarget -and $SubmoduleResetPrivateHead -eq $SubmoduleResetFixture.DevKitTarget) -Message 'workspace reset restores product child and private targets'
$SubmoduleResetPin = ([string](Invoke-TestGit -RepositoryPath $SubmoduleResetFixture.Root -Arguments @('ls-tree', 'HEAD', '--', 'child')).Output | Select-Object -Last 1)
Write-Check -Condition ($SubmoduleResetPin -match $SubmoduleResetFixture.ChildTarget) -Message 'workspace reset root gitlink matches the recorded child target'
$SubmoduleResetMetadata = ((Invoke-TestGit -RepositoryPath $SubmoduleResetFixture.Repo -Arguments @('show', 'refs/devkit-sync/state:checkpoint.json')).Output -join "`n") | ConvertFrom-Json
$SubmoduleResetChildMetadata = @($SubmoduleResetMetadata.repositories | Where-Object { $_.id -eq 'child' }) | Select-Object -First 1
Write-Check -Condition ($SubmoduleResetMetadata.scope -eq 'workspace' -and $SubmoduleResetChildMetadata.head -eq $SubmoduleResetFixture.ChildTarget -and $SubmoduleResetChildMetadata.pin -eq $SubmoduleResetFixture.ChildTarget) -Message 'workspace reset metadata records matching child HEAD and pin'
$SubmoduleResetStatus = Invoke-DevKit -Arguments @('sync', '-Path', $SubmoduleResetFixture.Root, '-SyncAction', 'status')
Write-Check -Condition ($SubmoduleResetStatus.Output -match 'State: paired') -Message "workspace submodule reset finishes paired: $($SubmoduleResetStatus.Output)"
$SubmoduleResetValidate = Invoke-DevKit -Arguments @('validate', '-Path', $SubmoduleResetFixture.Root)
Write-Check -Condition ($SubmoduleResetValidate.ExitCode -eq 0) -Message 'workspace submodule reset passes ordinary validation'

Write-Host ''
Write-Host 'Test: reset checkpoint and mapping refusals' -ForegroundColor Cyan
$PreflightFixture = New-SyncResetTestFixture -Name 'sync-reset-preflight'
$NoCheckpointRef = Invoke-TestGit -RepositoryPath $PreflightFixture.Repo -Arguments @('update-ref', '-d', 'refs/devkit-sync/state')
Write-Check -Condition ($NoCheckpointRef.ExitCode -eq 0) -Message 'pre-adoption fixture removes its sync metadata ref'
$NoCheckpointReset = Invoke-DevKit -Arguments @('sync', '-Path', $PreflightFixture.Root, '-SyncAction', 'reset', '-Scope', 'product', '-To', $PreflightFixture.ProductTarget, '-Approve', '-PreserveLocal')
Write-Check -Condition ($NoCheckpointReset.ExitCode -eq 4 -and $NoCheckpointReset.Output -match 'Reset requires an existing sync metadata checkpoint') -Message "reset refuses a workspace without an adopted checkpoint: $($NoCheckpointReset.Output)"
$NoCheckpointProductHead = ([string](Invoke-TestGit -RepositoryPath $PreflightFixture.Root -Arguments @('rev-parse', 'HEAD')).Output | Select-Object -Last 1).Trim()
$NoCheckpointPrivateHead = ([string](Invoke-TestGit -RepositoryPath $PreflightFixture.Repo -Arguments @('rev-parse', 'HEAD')).Output | Select-Object -Last 1).Trim()
$NoCheckpointMetadata = Invoke-TestGit -RepositoryPath $PreflightFixture.Repo -Arguments @('rev-parse', '--verify', 'refs/devkit-sync/state')
$NoCheckpointBackups = @(Get-ChildItem -LiteralPath (Join-Path $PreflightFixture.Repo 'backups') -Directory -Filter 'sync-*' -ErrorAction SilentlyContinue)
Write-Check -Condition ($NoCheckpointProductHead -eq $PreflightFixture.ProductCurrent -and $NoCheckpointPrivateHead -eq $PreflightFixture.DevKitCurrent -and $NoCheckpointMetadata.ExitCode -ne 0 -and $NoCheckpointBackups.Count -eq 0) -Message 'no-checkpoint refusal writes no refs, snapshots or local changes'
$global:LASTEXITCODE = 0

Set-TestConfig -Path (Join-Path $PreflightFixture.Repo 'config.json') -Mutate {
    param($Config)
    $Config.repositories = @(
        [pscustomobject]@{ id = 'dup'; path = '.devkit/profile'; kind = 'directory'; required = $true },
        [pscustomobject]@{ id = 'dup'; path = '.devkit/profile'; kind = 'directory'; required = $true }
    )
}
$DuplicateReset = Invoke-DevKit -Arguments @('sync', '-Path', $PreflightFixture.Root, '-SyncAction', 'reset', '-Scope', 'product', '-To', $PreflightFixture.ProductTarget, '-Approve', '-PreserveLocal')
Write-Check -Condition ($DuplicateReset.ExitCode -eq 1 -and $DuplicateReset.Output -match "duplicate repository id 'dup'") -Message "reset refuses duplicate repository mappings before mutation: $($DuplicateReset.Output)"
$DuplicateProductHead = ([string](Invoke-TestGit -RepositoryPath $PreflightFixture.Root -Arguments @('rev-parse', 'HEAD')).Output | Select-Object -Last 1).Trim()
$DuplicatePrivateHead = ([string](Invoke-TestGit -RepositoryPath $PreflightFixture.Repo -Arguments @('rev-parse', 'HEAD')).Output | Select-Object -Last 1).Trim()
$DuplicateBackups = @(Get-ChildItem -LiteralPath (Join-Path $PreflightFixture.Repo 'backups') -Directory -Filter 'sync-*' -ErrorAction SilentlyContinue)
Write-Check -Condition ($DuplicateProductHead -eq $PreflightFixture.ProductCurrent -and $DuplicatePrivateHead -eq $PreflightFixture.DevKitCurrent -and $DuplicateBackups.Count -eq 0) -Message 'duplicate mapping refusal leaves workspace unchanged without snapshots'

Write-Host ''
Write-Host 'Test: reset metadata failure rolls back' -ForegroundColor Cyan
$RollbackFixture = New-SyncResetTestFixture -Name 'sync-reset-rollback'
$RollbackLocalOverlay = Join-Path $RollbackFixture.Repo 'profile/tools/opencode/local.txt'
$RollbackLocalHash = Get-DevKitFileHash -Path $RollbackLocalOverlay
$RollbackRefDirectory = Join-Path $RollbackFixture.Repo '.git/refs/devkit-sync'
New-Item -ItemType Directory -Path $RollbackRefDirectory -Force | Out-Null
$RollbackRefLock = Join-Path $RollbackRefDirectory 'state.lock'
Write-DevKitTextFile -Path $RollbackRefLock -Content ''
$RollbackReset = Invoke-DevKit -Arguments @('sync', '-Path', $RollbackFixture.Root, '-SyncAction', 'reset', '-Scope', 'product', '-To', $RollbackFixture.ProductTarget, '-Approve', '-PreserveLocal')
Remove-Item -LiteralPath $RollbackRefLock -Force
Write-Check -Condition ($RollbackReset.ExitCode -eq 4 -and $RollbackReset.Output -match 'product reset failed: Could not update sync metadata ref') -Message "injected metadata failure reports the failing operation: $($RollbackReset.Output)"
Write-Check -Condition ($RollbackReset.Output -match 'Rollback completed\. Restored repositories: product\.') -Message 'metadata failure rolls back the changed repository'
$RollbackBackupMatch = [regex]::Match([string]$RollbackReset.Output, 'Backup: ([^\r\n]+)')
$RollbackBackupPath = if ($RollbackBackupMatch.Success) { $RollbackBackupMatch.Groups[1].Value.Trim() } else { '' }
Write-Check -Condition ($RollbackBackupPath -match '[\\/]backups[\\/]sync-' -and (Test-Path -LiteralPath (Join-Path $RollbackBackupPath 'manifest.json') -PathType Leaf)) -Message 'metadata failure retains its promoted local snapshot backup'
$RollbackProductHead = ([string](Invoke-TestGit -RepositoryPath $RollbackFixture.Root -Arguments @('rev-parse', 'HEAD')).Output | Select-Object -Last 1).Trim()
$RollbackPrivateHead = ([string](Invoke-TestGit -RepositoryPath $RollbackFixture.Repo -Arguments @('rev-parse', 'HEAD')).Output | Select-Object -Last 1).Trim()
$RollbackMetadataRef = ([string](Invoke-TestGit -RepositoryPath $RollbackFixture.Repo -Arguments @('rev-parse', 'refs/devkit-sync/state')).Output | Select-Object -Last 1).Trim()
$RollbackBackups = @(Get-ChildItem -LiteralPath (Join-Path $RollbackFixture.Repo 'backups') -Directory -Filter 'sync-*' -ErrorAction SilentlyContinue)
Write-Check -Condition ($RollbackProductHead -eq $RollbackFixture.ProductCurrent -and $RollbackPrivateHead -eq $RollbackFixture.DevKitCurrent -and $RollbackMetadataRef -eq $RollbackFixture.SecondCheckpoint) -Message 'metadata failure restores product and private refs and keeps the previous checkpoint'
Write-Check -Condition ([System.IO.File]::ReadAllText($RollbackFixture.ProductFile) -eq ('product v2' + "`n")) -Message 'metadata failure restores product working content'
Write-Check -Condition ((Get-DevKitFileHash -Path $RollbackLocalOverlay) -eq $RollbackLocalHash) -Message 'metadata failure restores local snapshot files'
Write-Check -Condition ($RollbackBackups.Count -eq 1 -and -not (Test-Path -LiteralPath (Join-Path $RollbackFixture.Repo 'sync/operation.lock'))) -Message 'metadata failure retains one backup and releases the operation lock'

Write-Host ''
Write-Host 'Test: concurrent workspace changes refuse under the lock' -ForegroundColor Cyan
$ConcurrentFixture = New-SyncResetTestFixture -Name 'sync-reset-concurrent'
$ConcurrentProductHead = ([string](Invoke-TestGit -RepositoryPath $ConcurrentFixture.Root -Arguments @('rev-parse', 'HEAD')).Output | Select-Object -Last 1).Trim()

$ConcurrentHeadPlan = Get-DevKitSyncResetPlan -ProjectRoot $ConcurrentFixture.Root -SyncAction 'reset' -Scope 'product' -To $ConcurrentFixture.ProductTarget
Write-DevKitTextFile -Path $ConcurrentFixture.ProductFile -Content ('product concurrent' + [Environment]::NewLine)
$null = Invoke-TestGit -RepositoryPath $ConcurrentFixture.Root -Arguments @('add', 'product-file.txt')
$null = Invoke-TestGit -RepositoryPath $ConcurrentFixture.Root -Arguments @('-c', 'user.name=DevKit', '-c', 'user.email=devkit@example.invalid', 'commit', '-m', 'Concurrent product change')
$ConcurrentChangedHead = ([string](Invoke-TestGit -RepositoryPath $ConcurrentFixture.Root -Arguments @('rev-parse', 'HEAD')).Output | Select-Object -Last 1).Trim()
$ConcurrentHeadError = $null
try {
    Invoke-DevKitSyncReset -Plan $ConcurrentHeadPlan | Out-Null
}
catch {
    $ConcurrentHeadError = $_
}
$ConcurrentHeadExit = if ($null -ne $ConcurrentHeadError) { Get-DevKitErrorExitCode -ErrorRecord $ConcurrentHeadError } else { 0 }
$ConcurrentHeadMessage = if ($null -ne $ConcurrentHeadError) { [string]$ConcurrentHeadError.Exception.Message } else { '' }
Write-Check -Condition ($ConcurrentChangedHead -ne $ConcurrentProductHead -and $ConcurrentHeadExit -eq 4 -and $ConcurrentHeadMessage -match "Workspace repository 'product' head changed .* while acquiring the operation lock\. No files were changed\.") -Message "concurrent HEAD change refuses under the lock: $ConcurrentHeadMessage"
$ConcurrentProductRestore = Invoke-TestGit -RepositoryPath $ConcurrentFixture.Root -Arguments @('reset', '--hard', $ConcurrentFixture.ProductCurrent)
Write-Check -Condition ($ConcurrentProductRestore.ExitCode -eq 0) -Message 'concurrent HEAD fixture restores the product branch'
$global:LASTEXITCODE = 0

$ConcurrentMetadataPlan = Get-DevKitSyncResetPlan -ProjectRoot $ConcurrentFixture.Root -SyncAction 'reset' -Scope 'product' -To $ConcurrentFixture.ProductTarget
$ConcurrentMetadataPayload = Copy-SyncCheckpointPayload -Checkpoint (Get-SyncFixtureCheckpoint -Fixture $ConcurrentFixture)
$ConcurrentMetadataCommit = New-SyncTestMetadataCommit -RepositoryPath $ConcurrentFixture.Repo -Content (($ConcurrentMetadataPayload | ConvertTo-Json -Depth 20) + [Environment]::NewLine) -Parent $ConcurrentFixture.SecondCheckpoint -Message 'Concurrent metadata checkpoint'
$ConcurrentMetadataChange = Invoke-TestGit -RepositoryPath $ConcurrentFixture.Repo -Arguments @('update-ref', 'refs/devkit-sync/state', $ConcurrentMetadataCommit)
Write-Check -Condition ($ConcurrentMetadataChange.ExitCode -eq 0) -Message 'concurrent metadata fixture moves the sync metadata ref'
$ConcurrentMetadataError = $null
try {
    Invoke-DevKitSyncReset -Plan $ConcurrentMetadataPlan | Out-Null
}
catch {
    $ConcurrentMetadataError = $_
}
$ConcurrentMetadataExit = if ($null -ne $ConcurrentMetadataError) { Get-DevKitErrorExitCode -ErrorRecord $ConcurrentMetadataError } else { 0 }
$ConcurrentMetadataMessage = if ($null -ne $ConcurrentMetadataError) { [string]$ConcurrentMetadataError.Exception.Message } else { '' }
Write-Check -Condition ($ConcurrentMetadataExit -eq 4 -and $ConcurrentMetadataMessage -match 'Sync metadata changed while acquiring the operation lock\. No files were changed\.') -Message "concurrent metadata change refuses under the lock: $ConcurrentMetadataMessage"
$ConcurrentMetadataRestore = Invoke-TestGit -RepositoryPath $ConcurrentFixture.Repo -Arguments @('update-ref', 'refs/devkit-sync/state', $ConcurrentFixture.SecondCheckpoint, $ConcurrentMetadataCommit)
Write-Check -Condition ($ConcurrentMetadataRestore.ExitCode -eq 0) -Message 'concurrent metadata fixture restores the checkpoint ref'
$global:LASTEXITCODE = 0

$ConcurrentMappingPlan = Get-DevKitSyncResetPlan -ProjectRoot $ConcurrentFixture.Root -SyncAction 'reset' -Scope 'product' -To $ConcurrentFixture.ProductTarget
Set-TestConfig -Path (Join-Path $ConcurrentFixture.Repo 'config.json') -Mutate {
    param($Config)
    $Config.repositories = @(
        [pscustomobject]@{ id = 'extra'; path = '.devkit/profile'; kind = 'directory'; required = $true }
    )
}
$null = Invoke-TestGit -RepositoryPath $ConcurrentFixture.Repo -Arguments @('add', 'config.json')
$null = Invoke-TestGit -RepositoryPath $ConcurrentFixture.Repo -Arguments @('-c', 'user.name=DevKit', '-c', 'user.email=devkit@example.invalid', 'commit', '-m', 'Concurrent mapping change')
$ConcurrentMappingError = $null
try {
    Invoke-DevKitSyncReset -Plan $ConcurrentMappingPlan | Out-Null
}
catch {
    $ConcurrentMappingError = $_
}
$ConcurrentMappingExit = if ($null -ne $ConcurrentMappingError) { Get-DevKitErrorExitCode -ErrorRecord $ConcurrentMappingError } else { 0 }
$ConcurrentMappingMessage = if ($null -ne $ConcurrentMappingError) { [string]$ConcurrentMappingError.Exception.Message } else { '' }
Write-Check -Condition ($ConcurrentMappingExit -eq 4 -and $ConcurrentMappingMessage -match 'Workspace repository mappings changed while acquiring the operation lock\. No files were changed\.') -Message "concurrent mapping change refuses under the lock: $ConcurrentMappingMessage"
$ConcurrentMappingRestore = Invoke-TestGit -RepositoryPath $ConcurrentFixture.Repo -Arguments @('reset', '--hard', $ConcurrentFixture.DevKitCurrent)
Write-Check -Condition ($ConcurrentMappingRestore.ExitCode -eq 0) -Message 'concurrent mapping fixture restores the private branch and config'
$global:LASTEXITCODE = 0

$ConcurrentFinalProductHead = ([string](Invoke-TestGit -RepositoryPath $ConcurrentFixture.Root -Arguments @('rev-parse', 'HEAD')).Output | Select-Object -Last 1).Trim()
$ConcurrentFinalPrivateHead = ([string](Invoke-TestGit -RepositoryPath $ConcurrentFixture.Repo -Arguments @('rev-parse', 'HEAD')).Output | Select-Object -Last 1).Trim()
$ConcurrentFinalMetadata = ([string](Invoke-TestGit -RepositoryPath $ConcurrentFixture.Repo -Arguments @('rev-parse', 'refs/devkit-sync/state')).Output | Select-Object -Last 1).Trim()
$ConcurrentBackups = @(Get-ChildItem -LiteralPath (Join-Path $ConcurrentFixture.Repo 'backups') -Directory -Filter 'sync-*' -ErrorAction SilentlyContinue)
Write-Check -Condition ($ConcurrentFinalProductHead -eq $ConcurrentFixture.ProductCurrent -and $ConcurrentFinalPrivateHead -eq $ConcurrentFixture.DevKitCurrent -and $ConcurrentFinalMetadata -eq $ConcurrentFixture.SecondCheckpoint) -Message 'concurrent refusals leave workspace and metadata refs restored and unchanged'
Write-Check -Condition ($ConcurrentBackups.Count -eq 0 -and -not (Test-Path -LiteralPath (Join-Path $ConcurrentFixture.Repo 'sync/operation.lock'))) -Message 'concurrent refusals create no snapshots and release the operation lock'

Write-Host ''
