# DevKit test suite: coordinated fetch, pull and push

function New-SyncRemoteBare {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$Name)

    $Bare = Join-Path $TestRoot ((Get-SyncCommitPaddedName -Name $Name) + '.git')
    $Init = Invoke-TestGit -RepositoryPath $TestRoot -Arguments @('init', '--bare', $Bare)
    if ($Init.ExitCode -ne 0) { throw "Could not create bare remote '$Name': $($Init.Output -join ' ')" }
    return $Bare
}

function Add-SyncRemote {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$RepositoryPath,
        [Parameter(Mandatory = $true)][string]$Name,
        [Parameter(Mandatory = $true)][string]$Url
    )

    $Result = Invoke-TestGit -RepositoryPath $RepositoryPath -Arguments @('remote', 'add', $Name, $Url)
    if ($Result.ExitCode -ne 0) { throw "Could not add remote '$Name': $($Result.Output -join ' ')" }
}

function Push-SyncRemoteRef {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$RepositoryPath,
        [Parameter(Mandatory = $true)][string]$Remote,
        [Parameter(Mandatory = $true)][string]$LocalRef,
        [Parameter(Mandatory = $true)][string]$RemoteRef
    )

    $Result = Invoke-TestGit -RepositoryPath $RepositoryPath -Arguments @('push', '--quiet', $Remote, ($LocalRef + ':' + $RemoteRef))
    if ($Result.ExitCode -ne 0) { throw "Could not seed remote '$Remote' $RemoteRef`: $($Result.Output -join ' ')" }
}

function Add-SyncRemoteCommit {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Name,
        [Parameter(Mandatory = $true)][string]$Bare,
        [Parameter(Mandatory = $true)][string]$Branch,
        [Parameter(Mandatory = $true)][string]$RelativePath,
        [Parameter(Mandatory = $true)][string]$Content,
        [Parameter(Mandatory = $true)][string]$Message
    )

    $Work = Join-Path $TestRoot (Get-SyncCommitPaddedName -Name $Name)
    $Clone = Invoke-TestGit -RepositoryPath $TestRoot -Arguments @('clone', '--quiet', '--branch', $Branch, $Bare, $Work)
    if ($Clone.ExitCode -ne 0) { throw "Could not clone remote '$Name': $($Clone.Output -join ' ')" }
    $null = Invoke-TestGit -RepositoryPath $Work -Arguments @('config', 'user.name', 'DevKit Tests')
    $null = Invoke-TestGit -RepositoryPath $Work -Arguments @('config', 'user.email', 'devkit-tests@example.invalid')
    $FullPath = Join-Path $Work $RelativePath
    $Parent = Split-Path -Parent $FullPath
    if (-not [string]::IsNullOrWhiteSpace($Parent)) { New-Item -ItemType Directory -Path $Parent -Force | Out-Null }
    Write-DevKitTextFile -Path $FullPath -Content $Content
    $Add = Invoke-TestGit -RepositoryPath $Work -Arguments @('add', '--', $RelativePath)
    if ($Add.ExitCode -ne 0) { throw "Could not stage remote commit file: $($Add.Output -join ' ')" }
    $Commit = Invoke-TestGit -RepositoryPath $Work -Arguments @('commit', '-m', $Message)
    if ($Commit.ExitCode -ne 0) { throw "Could not commit remote change: $($Commit.Output -join ' ')" }
    $Head = ([string]((Invoke-TestGit -RepositoryPath $Work -Arguments @('rev-parse', 'HEAD')).Output | Select-Object -Last 1)).Trim()
    $Push = Invoke-TestGit -RepositoryPath $Work -Arguments @('push', '--quiet', 'origin', ('refs/heads/' + $Branch + ':refs/heads/' + $Branch))
    if ($Push.ExitCode -ne 0) { throw "Could not push remote change: $($Push.Output -join ' ')" }
    return $Head
}

function Get-SyncRemoteRef {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Bare,
        [Parameter(Mandatory = $true)][string]$Ref
    )

    $Result = Invoke-TestGit -RepositoryPath $Bare -Arguments @('rev-parse', '--verify', $Ref)
    if ($Result.ExitCode -ne 0) { return '' }
    return ([string]($Result.Output | Select-Object -Last 1)).Trim()
}

function Get-SyncRemoteTrackingRef {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$RepositoryPath,
        [Parameter(Mandatory = $true)][string]$Ref
    )

    $Result = Invoke-TestGit -RepositoryPath $RepositoryPath -Arguments @('rev-parse', '--verify', $Ref)
    if ($Result.ExitCode -ne 0) { return '' }
    return ([string]($Result.Output | Select-Object -Last 1)).Trim()
}

function Get-SyncRemoteTrackedStatus {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$RepositoryPath)

    return ((Invoke-TestGit -RepositoryPath $RepositoryPath -Arguments @('status', '--porcelain', '--untracked-files=no')).Output -join "`n")
}

function Set-SyncRemoteUrl {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$RepositoryPath,
        [Parameter(Mandatory = $true)][string]$Name,
        [Parameter(Mandatory = $true)][string]$Url
    )

    $Result = Invoke-TestGit -RepositoryPath $RepositoryPath -Arguments @('remote', 'set-url', $Name, $Url)
    if ($Result.ExitCode -ne 0) { throw "Could not update remote '$Name': $($Result.Output -join ' ')" }
}

function Set-SyncRemoteBareHook {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Bare,
        [Parameter(Mandatory = $true)][string]$RejectRef,
        [string]$Message = 'remote policy rejects ref'
    )

    $HookPath = Join-Path $Bare 'hooks/pre-receive'
    $Lines = @(
        '#!/bin/sh',
        'while read old new ref; do',
        ('  if [ "$ref" = "' + $RejectRef + '" ]; then'),
        ('    echo "' + $Message + '" >&2'),
        '    exit 1',
        '  fi',
        'done',
        'exit 0',
        ''
    )
    [System.IO.File]::WriteAllText($HookPath, ($Lines -join "`n"), (New-Object System.Text.UTF8Encoding($false)))
}

function Remove-SyncRemoteBareHook {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$Bare)

    $HookPath = Join-Path $Bare 'hooks/pre-receive'
    if (Test-Path -LiteralPath $HookPath) { Remove-Item -LiteralPath $HookPath -Force }
}

function New-SyncRemoteTwoChildFixture {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$Name)

    $Root = Join-Path $TestRoot (Get-SyncCommitPaddedName -Name $Name)
    $Alpha = Join-Path $Root 'alpha'
    $Beta = Join-Path $Root 'beta'
    New-TestGitRepository -Path $Root
    New-TestGitRepository -Path $Alpha
    New-TestGitRepository -Path $Beta
    foreach ($Path in @($Root, $Alpha, $Beta)) {
        $null = Invoke-TestGit -RepositoryPath $Path -Arguments @('config', 'user.name', 'DevKit Tests')
        $null = Invoke-TestGit -RepositoryPath $Path -Arguments @('config', 'user.email', 'devkit-tests@example.invalid')
    }
    Write-DevKitTextFile -Path (Join-Path $Root 'product-file.txt') -Content ('product remote v1' + [Environment]::NewLine)
    $null = Invoke-TestGit -RepositoryPath $Root -Arguments @('add', 'product-file.txt')
    $null = Invoke-TestGit -RepositoryPath $Root -Arguments @('commit', '-m', 'Product remote v1')
    Write-DevKitTextFile -Path (Join-Path $Alpha 'alpha.txt') -Content ('alpha v1' + [Environment]::NewLine)
    $null = Invoke-TestGit -RepositoryPath $Alpha -Arguments @('add', 'alpha.txt')
    $null = Invoke-TestGit -RepositoryPath $Alpha -Arguments @('commit', '-m', 'Alpha v1')
    Write-DevKitTextFile -Path (Join-Path $Beta 'beta.txt') -Content ('beta v1' + [Environment]::NewLine)
    $null = Invoke-TestGit -RepositoryPath $Beta -Arguments @('add', 'beta.txt')
    $null = Invoke-TestGit -RepositoryPath $Beta -Arguments @('commit', '-m', 'Beta v1')

    $Init = Invoke-DevKit -Arguments @('init', '-Path', $Root, '-ProjectId', $Name, '-WorkspaceKind', 'multi-repo')
    if ($Init.ExitCode -ne 0) { throw "Remote two-child fixture init failed: $($Init.Output)" }
    foreach ($Id in @('alpha', 'beta')) {
        $ProfileDir = Join-Path $Root ('.devkit/profile/repos/' + $Id)
        New-Item -ItemType Directory -Path $ProfileDir -Force | Out-Null
        Write-DevKitTextFile -Path (Join-Path $ProfileDir 'AGENTS.md') -Content ("# $Id profile" + [Environment]::NewLine)
    }
    Set-TestConfig -Path (Join-Path $Root '.devkit/config.json') -Mutate {
        param($Config)
        $Config.repositories = @(
            [pscustomobject]@{
                id = 'alpha'
                path = 'alpha'
                kind = 'git'
                required = $true
                profile = '.devkit/profile/repos/alpha/AGENTS.md'
            },
            [pscustomobject]@{
                id = 'beta'
                path = 'beta'
                kind = 'git'
                required = $true
                profile = '.devkit/profile/repos/beta/AGENTS.md'
            }
        )
    }
    $Repo = Join-Path $Root '.devkit'
    $null = Invoke-TestGit -RepositoryPath $Repo -Arguments @('config', 'user.name', 'DevKit Tests')
    $null = Invoke-TestGit -RepositoryPath $Repo -Arguments @('config', 'user.email', 'devkit-tests@example.invalid')
    $null = Invoke-TestGit -RepositoryPath $Repo -Arguments @('add', '-A')
    $Setup = Invoke-DevKit -Arguments @('setup', '-Path', $Root)
    if ($Setup.ExitCode -ne 0) { throw "Remote two-child fixture setup failed: $($Setup.Output)" }
    $SetupAgain = Invoke-DevKit -Arguments @('setup', '-Path', $Root)
    if ($SetupAgain.ExitCode -ne 0) { throw "Remote two-child fixture second setup failed: $($SetupAgain.Output)" }
    $null = Invoke-TestGit -RepositoryPath $Repo -Arguments @('add', '-A')
    $Commit = Invoke-TestGit -RepositoryPath $Repo -Arguments @('commit', '-m', 'Private baseline with two children')
    if ($Commit.ExitCode -ne 0) { throw "Remote two-child fixture private commit failed: $($Commit.Output)" }
    $Adopt = Invoke-DevKit -Arguments @('sync', '-Path', $Root, '-SyncAction', 'adopt', '-Approve')
    if ($Adopt.ExitCode -ne 0) { throw "Remote two-child fixture adoption failed: $($Adopt.Output)" }

    return [pscustomobject]@{
        Root          = $Root
        Repo          = $Repo
        Alpha         = $Alpha
        Beta          = $Beta
        AlphaFile     = Join-Path $Alpha 'alpha.txt'
        BetaFile      = Join-Path $Beta 'beta.txt'
        ProductFile   = Join-Path $Root 'product-file.txt'
        PrivateFile   = Join-Path $Repo 'profile/AGENTS.md'
        ProductHead   = Get-SyncCommitHead -RepositoryPath $Root
        AlphaHead     = Get-SyncCommitHead -RepositoryPath $Alpha
        BetaHead      = Get-SyncCommitHead -RepositoryPath $Beta
        PrivateHead   = Get-SyncCommitHead -RepositoryPath $Repo
        Checkpoint    = Get-SyncCommitRef -RepositoryPath $Repo -Ref 'refs/devkit-sync/state'
        ProductBranch = Get-SyncCommitBranch -RepositoryPath $Root
        AlphaBranch   = Get-SyncCommitBranch -RepositoryPath $Alpha
        BetaBranch    = Get-SyncCommitBranch -RepositoryPath $Beta
        PrivateBranch = Get-SyncCommitBranch -RepositoryPath $Repo
    }
}

Write-Host 'Test: fetch plan and approved fetch report drift without merging' -ForegroundColor Cyan
$FetchFixture = New-SyncCommitFixture -Name 'sync-remote-fetch'
$FetchBare = New-SyncRemoteBare -Name 'sync-remote-fetch-bare'
Add-SyncRemote -RepositoryPath $FetchFixture.Root -Name 'origin' -Url $FetchBare
Push-SyncRemoteRef -RepositoryPath $FetchFixture.Root -Remote 'origin' -LocalRef ('refs/heads/' + $FetchFixture.ProductBranch) -RemoteRef ('refs/heads/' + $FetchFixture.ProductBranch)
$FetchRemoteHead = Add-SyncRemoteCommit -Name 'sync-remote-fetch-work' -Bare $FetchBare -Branch $FetchFixture.ProductBranch -RelativePath 'remote-file.txt' -Content ('remote change' + [Environment]::NewLine) -Message 'Remote change'
$FetchLocalHead = Get-SyncCommitHead -RepositoryPath $FetchFixture.Root
$FetchPrivateHead = Get-SyncCommitHead -RepositoryPath $FetchFixture.Repo
$FetchCheckpoint = Get-SyncCommitRef -RepositoryPath $FetchFixture.Repo -Ref 'refs/devkit-sync/state'

$FetchPlan = Invoke-DevKit -Arguments @('sync', '-Path', $FetchFixture.Root, '-SyncAction', 'fetch', '-Scope', 'product', '-Remote', 'origin')
Write-Check -Condition ($FetchPlan.ExitCode -eq 3) -Message "fetch plan without approval exits 3: $($FetchPlan.Output)"
Write-Check -Condition ($FetchPlan.Output -match 'Plan: fetch' -and $FetchPlan.Output -match 'Action: fetch' -and $FetchPlan.Output -match 'Scope: product') -Message 'fetch plan prints action and scope'
Write-Check -Condition ($FetchPlan.Output -match 'remote=origin' -and $FetchPlan.Output.Contains($FetchBare)) -Message 'fetch plan prints remote name and URL'
Write-Check -Condition ($FetchPlan.Output -match ('branch=' + [regex]::Escape($FetchFixture.ProductBranch) + '.*drift=behind')) -Message "fetch plan reports remote-ahead drift: $($FetchPlan.Output)"
Write-Check -Condition ($FetchPlan.Output -match 'Metadata: none; fetch updates remote-tracking refs only and never merges\.') -Message 'fetch plan states it never merges'
Write-Check -Condition ((Get-SyncCommitHead -RepositoryPath $FetchFixture.Root) -eq $FetchLocalHead -and (Get-SyncCommitHead -RepositoryPath $FetchFixture.Repo) -eq $FetchPrivateHead) -Message 'unapproved fetch plan leaves local branches unchanged'
Write-Check -Condition ((Get-SyncRemoteTrackingRef -RepositoryPath $FetchFixture.Root -Ref ('refs/remotes/origin/' + $FetchFixture.ProductBranch)) -eq $FetchLocalHead) -Message 'unapproved fetch plan leaves the remote-tracking ref unchanged'
Write-Check -Condition ((Get-SyncCommitRef -RepositoryPath $FetchFixture.Repo -Ref 'refs/devkit-sync/state') -eq $FetchCheckpoint) -Message 'unapproved fetch plan leaves metadata unchanged'

$FetchApply = Invoke-DevKit -Arguments @('sync', '-Path', $FetchFixture.Root, '-SyncAction', 'fetch', '-Scope', 'product', '-Remote', 'origin', '-Approve')
Write-Check -Condition ($FetchApply.ExitCode -eq 0) -Message "approved fetch succeeds: $($FetchApply.Output)"
Write-Check -Condition ($FetchApply.Output -match 'Fetch completed\.' -and $FetchApply.Output -match 'Metadata: unchanged') -Message 'fetch reports completion and unchanged metadata'
Write-Check -Condition ($FetchApply.Output -match ('refs/remotes/origin/' + [regex]::Escape($FetchFixture.ProductBranch) + '\s+\S+ -> ' + [regex]::Escape($FetchRemoteHead))) -Message 'fetch reports remote-tracking ref update'
Write-Check -Condition ($FetchApply.Output -match 'drift=behind') -Message 'fetch reports drift after apply'
Write-Check -Condition ((Get-SyncRemoteTrackingRef -RepositoryPath $FetchFixture.Root -Ref ('refs/remotes/origin/' + $FetchFixture.ProductBranch)) -eq $FetchRemoteHead) -Message 'fetch updates remote-tracking ref to remote commit'
Write-Check -Condition ((Get-SyncCommitHead -RepositoryPath $FetchFixture.Root) -eq $FetchLocalHead) -Message 'fetch never merges or moves the local branch'
Write-Check -Condition ((Get-SyncCommitHead -RepositoryPath $FetchFixture.Repo) -eq $FetchPrivateHead -and (Get-SyncCommitRef -RepositoryPath $FetchFixture.Repo -Ref 'refs/devkit-sync/state') -eq $FetchCheckpoint) -Message 'fetch leaves private branch and metadata unchanged'

$FetchBranchReject = Invoke-DevKit -Arguments @('sync', '-Path', $FetchFixture.Root, '-SyncAction', 'fetch', '-Scope', 'product', '-Remote', 'origin', '-Branch', $FetchFixture.ProductBranch)
Write-Check -Condition ($FetchBranchReject.ExitCode -eq 1 -and $FetchBranchReject.Output -match 'Fetch does not accept -Branch') -Message "fetch rejects -Branch: $($FetchBranchReject.Output)"
$FetchMissingRemoteOption = Invoke-DevKit -Arguments @('sync', '-Path', $FetchFixture.Root, '-SyncAction', 'fetch', '-Scope', 'product')
Write-Check -Condition ($FetchMissingRemoteOption.ExitCode -eq 1 -and $FetchMissingRemoteOption.Output -match 'Fetch scope product requires -Remote') -Message "fetch requires -Remote: $($FetchMissingRemoteOption.Output)"
$FetchUnknownRemote = Invoke-DevKit -Arguments @('sync', '-Path', $FetchFixture.Root, '-SyncAction', 'fetch', '-Scope', 'product', '-Remote', 'missing-remote')
Write-Check -Condition ($FetchUnknownRemote.ExitCode -eq 4 -and $FetchUnknownRemote.Output -match "Remote 'missing-remote' is not configured in repository 'product'") -Message "fetch refuses a missing configured remote: $($FetchUnknownRemote.Output)"
$FetchBadRemoteName = Invoke-DevKit -Arguments @('sync', '-Path', $FetchFixture.Root, '-SyncAction', 'fetch', '-Scope', 'product', '-Remote', '--upload-pack=bad')
Write-Check -Condition ($FetchBadRemoteName.ExitCode -eq 4 -and $FetchBadRemoteName.Output -match 'Remote name is not valid') -Message "fetch refuses an invalid remote name: $($FetchBadRemoteName.Output)"

Write-Host ''
Write-Host 'Test: remote URL credential refusal and redaction' -ForegroundColor Cyan
$CredentialFixture = New-SyncCommitFixture -Name 'sync-remote-credential'
$CredentialSecret = 'supersecret-token-value'
$CredentialUrl = 'https://devkit-user:' + $CredentialSecret + '@example.invalid/private.git'
$null = Invoke-TestGit -RepositoryPath $CredentialFixture.Root -Arguments @('remote', 'add', 'origin', $CredentialUrl)
$CredentialPlan = Invoke-DevKit -Arguments @('sync', '-Path', $CredentialFixture.Root, '-SyncAction', 'fetch', '-Scope', 'product', '-Remote', 'origin')
Write-Check -Condition ($CredentialPlan.ExitCode -eq 4 -and $CredentialPlan.Output -match 'contains user information or credentials') -Message "credential remote URL is refused: $($CredentialPlan.Output)"
Write-Check -Condition (-not $CredentialPlan.Output.Contains($CredentialSecret) -and -not $CredentialPlan.Output.Contains('devkit-user')) -Message 'credential refusal never prints user information or secrets'

Write-Host ''
Write-Host 'Test: approved pull fetches then merges through checkpoint linkage' -ForegroundColor Cyan
$PullFixture = New-SyncCommitFixture -Name 'sync-remote-pull'
$null = Set-SyncMergeLinkage -Fixture $PullFixture -Ids @('product')
$PullBare = New-SyncRemoteBare -Name 'sync-remote-pull-bare'
Add-SyncRemote -RepositoryPath $PullFixture.Root -Name 'origin' -Url $PullBare
Push-SyncRemoteRef -RepositoryPath $PullFixture.Root -Remote 'origin' -LocalRef ('refs/heads/' + $PullFixture.ProductBranch) -RemoteRef ('refs/heads/' + $PullFixture.ProductBranch)
$PullRemoteHead = Add-SyncRemoteCommit -Name 'sync-remote-pull-work' -Bare $PullBare -Branch $PullFixture.ProductBranch -RelativePath 'pull-remote.txt' -Content ('pulled content' + [Environment]::NewLine) -Message 'Pull remote change'
$PullOldProduct = Get-SyncCommitHead -RepositoryPath $PullFixture.Root
$PullOldPrivate = Get-SyncCommitHead -RepositoryPath $PullFixture.Repo
$PullOldCheckpoint = Get-SyncCommitRef -RepositoryPath $PullFixture.Repo -Ref 'refs/devkit-sync/state'

$PullPlan = Invoke-DevKit -Arguments @('sync', '-Path', $PullFixture.Root, '-SyncAction', 'pull', '-Scope', 'product', '-Remote', 'origin', '-Branch', $PullFixture.ProductBranch)
Write-Check -Condition ($PullPlan.ExitCode -eq 3) -Message "pull plan without approval exits 3: $($PullPlan.Output)"
Write-Check -Condition ($PullPlan.Output -match 'Plan: pull' -and $PullPlan.Output -match ('Branch: ' + [regex]::Escape($PullFixture.ProductBranch)) -and $PullPlan.Output -match ('ProductCommit: ' + [regex]::Escape($PullRemoteHead))) -Message 'pull plan prints branch and approved remote source commit'
Write-Check -Condition ($PullPlan.Output -match ('Metadata: operation=merge scope=product target=' + [regex]::Escape($PullRemoteHead))) -Message 'pull plan prints merge metadata intent'
Write-Check -Condition ((Get-SyncCommitHead -RepositoryPath $PullFixture.Root) -eq $PullOldProduct -and (Get-SyncRemoteTrackingRef -RepositoryPath $PullFixture.Root -Ref ('refs/remotes/origin/' + $PullFixture.ProductBranch)) -eq $PullOldProduct) -Message 'unapproved pull plan does not fetch or merge'

$PullApply = Invoke-DevKit -Arguments @('sync', '-Path', $PullFixture.Root, '-SyncAction', 'pull', '-Scope', 'product', '-Remote', 'origin', '-Branch', $PullFixture.ProductBranch, '-Approve')
Write-Check -Condition ($PullApply.ExitCode -eq 0) -Message "approved pull succeeds: $($PullApply.Output)"
Write-Check -Condition ($PullApply.Output -match 'Pull completed\.' -and $PullApply.Output -match 'State: paired') -Message 'pull reports completion through the merge engine'
Write-Check -Condition ($PullApply.Output -match ('Fetched:') -and $PullApply.Output -match ('remote=origin')) -Message 'pull reports its fetch step'
$PullNewProduct = Get-SyncCommitHead -RepositoryPath $PullFixture.Root
$PullNewCheckpoint = Get-SyncCommitRef -RepositoryPath $PullFixture.Repo -Ref 'refs/devkit-sync/state'
$PullCheckpoint = Get-SyncCommitCheckpoint -RepositoryPath $PullFixture.Repo
Write-Check -Condition ($PullNewProduct -eq $PullRemoteHead -and $PullNewProduct -ne $PullOldProduct) -Message 'approved pull merges the fetched remote commit into the working branch'
Write-Check -Condition ((Get-SyncRemoteTrackingRef -RepositoryPath $PullFixture.Root -Ref ('refs/remotes/origin/' + $PullFixture.ProductBranch)) -eq $PullRemoteHead) -Message 'approved pull updates the remote-tracking ref'
Write-Check -Condition ([string]$PullCheckpoint.operation -eq 'merge' -and [string]$PullCheckpoint.scope -eq 'product' -and [string]$PullCheckpoint.target -eq $PullRemoteHead) -Message 'pull writes merge metadata with the source commit'
Write-Check -Condition (@($PullCheckpoint.affected).Count -eq 1 -and [string]@($PullCheckpoint.affected)[0].id -eq 'product' -and [string]@($PullCheckpoint.affected)[0].head -eq $PullRemoteHead -and [string]@($PullCheckpoint.affected)[0].previous -eq $PullOldProduct) -Message 'pull metadata records affected linkage'
Write-Check -Condition ([string]$PullCheckpoint.parent -eq $PullOldCheckpoint -and $PullNewCheckpoint -ne $PullOldCheckpoint) -Message 'pull checkpoint appends to the previous checkpoint'

Write-Host ''
Write-Host 'Test: approved pull refuses wrong branch and missing remote branch' -ForegroundColor Cyan
$PullBadBranch = Invoke-DevKit -Arguments @('sync', '-Path', $PullFixture.Root, '-SyncAction', 'pull', '-Scope', 'product', '-Remote', 'origin', '-Branch', 'other-branch', '-Approve')
Write-Check -Condition ($PullBadBranch.ExitCode -eq 4 -and $PullBadBranch.Output -match "requires branch 'other-branch' to be checked out in repository 'product'") -Message "pull refuses a branch that is not checked out: $($PullBadBranch.Output)"
$EmptyPullFixture = New-SyncCommitFixture -Name 'sync-remote-pull-missing'
$null = Set-SyncMergeLinkage -Fixture $EmptyPullFixture -Ids @('product')
$EmptyPullBare = New-SyncRemoteBare -Name 'sync-remote-pull-missing-bare'
Add-SyncRemote -RepositoryPath $EmptyPullFixture.Root -Name 'origin' -Url $EmptyPullBare
$PullMissingBranch = Invoke-DevKit -Arguments @('sync', '-Path', $EmptyPullFixture.Root, '-SyncAction', 'pull', '-Scope', 'product', '-Remote', 'origin', '-Branch', $EmptyPullFixture.ProductBranch)
Write-Check -Condition ($PullMissingBranch.ExitCode -eq 4 -and $PullMissingBranch.Output -match "requires remote branch '$($EmptyPullFixture.ProductBranch)' on remote 'origin' for repository 'product'") -Message "pull refuses a missing remote branch: $($PullMissingBranch.Output)"

Write-Host ''
Write-Host 'Test: push publishes product branch and refuses force' -ForegroundColor Cyan
$PushFixture = New-SyncCommitFixture -Name 'sync-remote-push-product'
$PushBare = New-SyncRemoteBare -Name 'sync-remote-push-product-bare'
Add-SyncRemote -RepositoryPath $PushFixture.Root -Name 'origin' -Url $PushBare
$PushOldPrivate = Get-SyncCommitHead -RepositoryPath $PushFixture.Repo
$PushOldCheckpoint = Get-SyncCommitRef -RepositoryPath $PushFixture.Repo -Ref 'refs/devkit-sync/state'

$PushPlan = Invoke-DevKit -Arguments @('sync', '-Path', $PushFixture.Root, '-SyncAction', 'push', '-Scope', 'product', '-Remote', 'origin', '-Branch', $PushFixture.ProductBranch)
Write-Check -Condition ($PushPlan.ExitCode -eq 3) -Message "push plan without approval exits 3: $($PushPlan.Output)"
Write-Check -Condition ($PushPlan.Output -match 'Plan: push' -and $PushPlan.Output -match 'Updates:' -and $PushPlan.Output -match 'remote=origin') -Message 'push plan prints ordered update list and remote'
Write-Check -Condition ($PushPlan.Output -match 'Metadata: not published for scope product') -Message 'product push plan states metadata is not published'
Write-Check -Condition ((Get-SyncRemoteRef -Bare $PushBare -Ref ('refs/heads/' + $PushFixture.ProductBranch)) -eq '') -Message 'unapproved push plan publishes nothing'

$PushApply = Invoke-DevKit -Arguments @('sync', '-Path', $PushFixture.Root, '-SyncAction', 'push', '-Scope', 'product', '-Remote', 'origin', '-Branch', $PushFixture.ProductBranch, '-Approve')
Write-Check -Condition ($PushApply.ExitCode -eq 0) -Message "approved product push succeeds: $($PushApply.Output)"
Write-Check -Condition ($PushApply.Output -match 'Push completed\.' -and $PushApply.Output -match 'State: paired' -and $PushApply.Output -match 'Metadata: unchanged') -Message 'product push reports completion and unchanged local metadata'
Write-Check -Condition ((Get-SyncRemoteRef -Bare $PushBare -Ref ('refs/heads/' + $PushFixture.ProductBranch)) -eq (Get-SyncCommitHead -RepositoryPath $PushFixture.Root)) -Message 'product push updates the remote branch to local HEAD'
Write-Check -Condition ((Get-SyncCommitHead -RepositoryPath $PushFixture.Repo) -eq $PushOldPrivate -and (Get-SyncCommitRef -RepositoryPath $PushFixture.Repo -Ref 'refs/devkit-sync/state') -eq $PushOldCheckpoint) -Message 'product push leaves private branch and metadata unchanged'

$ForceFixture = New-SyncCommitFixture -Name 'sync-remote-push-force'
$ForceBare = New-SyncRemoteBare -Name 'sync-remote-push-force-bare'
Add-SyncRemote -RepositoryPath $ForceFixture.Root -Name 'origin' -Url $ForceBare
Push-SyncRemoteRef -RepositoryPath $ForceFixture.Root -Remote 'origin' -LocalRef ('refs/heads/' + $ForceFixture.ProductBranch) -RemoteRef ('refs/heads/' + $ForceFixture.ProductBranch)
$ForceRemoteHead = Add-SyncRemoteCommit -Name 'sync-remote-push-force-work' -Bare $ForceBare -Branch $ForceFixture.ProductBranch -RelativePath 'remote-force.txt' -Content ('remote diverged' + [Environment]::NewLine) -Message 'Remote diverged'
Set-SyncCommitProductChange -Fixture $ForceFixture -Content 'local diverged'
$ForceLocalCommit = Invoke-DevKit -Arguments @('sync', '-Path', $ForceFixture.Root, '-SyncAction', 'commit', '-Message', 'Local diverged', '-Approve')
if ($ForceLocalCommit.ExitCode -ne 0) { throw "Force fixture local commit failed: $($ForceLocalCommit.Output)" }
$ForceLocalHead = Get-SyncCommitHead -RepositoryPath $ForceFixture.Root
$ForceCheckpoint = Get-SyncCommitRef -RepositoryPath $ForceFixture.Repo -Ref 'refs/devkit-sync/state'
$ForcePush = Invoke-DevKit -Arguments @('sync', '-Path', $ForceFixture.Root, '-SyncAction', 'push', '-Scope', 'product', '-Remote', 'origin', '-Branch', $ForceFixture.ProductBranch, '-Approve')
Write-Check -Condition ($ForcePush.ExitCode -eq 4 -and $ForcePush.Output -match 'would require force' -and $ForcePush.Output -match 'never force-pushes') -Message "push refuses a non-fast-forward update: $($ForcePush.Output)"
Write-Check -Condition ((Get-SyncRemoteRef -Bare $ForceBare -Ref ('refs/heads/' + $ForceFixture.ProductBranch)) -eq $ForceRemoteHead) -Message 'force refusal leaves the remote branch unchanged'
Write-Check -Condition ((Get-SyncCommitHead -RepositoryPath $ForceFixture.Root) -eq $ForceLocalHead -and (Get-SyncCommitRef -RepositoryPath $ForceFixture.Repo -Ref 'refs/devkit-sync/state') -eq $ForceCheckpoint) -Message 'force refusal leaves local branches and metadata unchanged'

Write-Host ''
Write-Host 'Test: devkit push publishes branch then metadata' -ForegroundColor Cyan
$DevkitPushFixture = New-SyncCommitFixture -Name 'sync-remote-push-devkit'
$DevkitPushBare = New-SyncRemoteBare -Name 'sync-remote-push-devkit-bare'
Add-SyncRemote -RepositoryPath $DevkitPushFixture.Repo -Name 'private' -Url $DevkitPushBare
$DevkitPushHead = Get-SyncCommitHead -RepositoryPath $DevkitPushFixture.Repo
$DevkitPushCheckpoint = Get-SyncCommitRef -RepositoryPath $DevkitPushFixture.Repo -Ref 'refs/devkit-sync/state'
$DevkitPushPlan = Invoke-DevKit -Arguments @('sync', '-Path', $DevkitPushFixture.Root, '-SyncAction', 'push', '-Scope', 'devkit', '-Remote', 'private', '-Branch', $DevkitPushFixture.PrivateBranch)
Write-Check -Condition ($DevkitPushPlan.ExitCode -eq 3 -and $DevkitPushPlan.Output -match 'refs/devkit-sync/state' -and $DevkitPushPlan.Output -match 'published last') -Message "devkit push plan documents metadata publication last: $($DevkitPushPlan.Output)"
$DevkitPushApply = Invoke-DevKit -Arguments @('sync', '-Path', $DevkitPushFixture.Root, '-SyncAction', 'push', '-Scope', 'devkit', '-Remote', 'private', '-Branch', $DevkitPushFixture.PrivateBranch, '-Approve')
Write-Check -Condition ($DevkitPushApply.ExitCode -eq 0) -Message "approved devkit push succeeds: $($DevkitPushApply.Output)"
Write-Check -Condition ((Get-SyncRemoteRef -Bare $DevkitPushBare -Ref ('refs/heads/' + $DevkitPushFixture.PrivateBranch)) -eq $DevkitPushHead -and (Get-SyncRemoteRef -Bare $DevkitPushBare -Ref 'refs/devkit-sync/state') -eq $DevkitPushCheckpoint) -Message 'devkit push updates the private branch and metadata ref'
$BranchIndex = $DevkitPushApply.Output.IndexOf('refs/heads/' + $DevkitPushFixture.PrivateBranch)
$MetadataIndex = $DevkitPushApply.Output.IndexOf('refs/devkit-sync/state')
Write-Check -Condition ($BranchIndex -ge 0 -and $MetadataIndex -gt $BranchIndex) -Message 'devkit push reports the branch before metadata'

Write-Host ''
Write-Host 'Test: additional remote URL credential refusals and fetch drift states' -ForegroundColor Cyan
$QuerySecret = 'query-token-secret-value'
Set-SyncRemoteUrl -RepositoryPath $CredentialFixture.Root -Name 'origin' -Url ('https://example.invalid/private.git?access_token=' + $QuerySecret)
$QueryUrlResult = Invoke-DevKit -Arguments @('sync', '-Path', $CredentialFixture.Root, '-SyncAction', 'fetch', '-Scope', 'product', '-Remote', 'origin')
Write-Check -Condition ($QueryUrlResult.ExitCode -eq 4 -and $QueryUrlResult.Output -match 'contains user information or credentials') -Message "credential query URL is refused: $($QueryUrlResult.Output)"
Write-Check -Condition (-not $QueryUrlResult.Output.Contains($QuerySecret)) -Message 'credential query refusal never prints the token'
Set-SyncRemoteUrl -RepositoryPath $CredentialFixture.Root -Name 'origin' -Url 'git@example.invalid:private/repo.git'
$ScpUrlResult = Invoke-DevKit -Arguments @('sync', '-Path', $CredentialFixture.Root, '-SyncAction', 'fetch', '-Scope', 'product', '-Remote', 'origin')
Write-Check -Condition ($ScpUrlResult.ExitCode -eq 4 -and $ScpUrlResult.Output -match 'contains user information or credentials') -Message "scp-style remote URL is refused: $($ScpUrlResult.Output)"
Write-Check -Condition (-not $ScpUrlResult.Output.Contains('git@example.invalid')) -Message 'scp-style refusal never prints user information'

$EmptyPullHead = Get-SyncCommitHead -RepositoryPath $EmptyPullFixture.Root
$EmptyFetch = Invoke-DevKit -Arguments @('sync', '-Path', $EmptyPullFixture.Root, '-SyncAction', 'fetch', '-Scope', 'product', '-Remote', 'origin', '-Approve')
Write-Check -Condition ($EmptyFetch.ExitCode -eq 0 -and $EmptyFetch.Output -match 'Fetch completed\.' -and $EmptyFetch.Output -match 'drift=remote-missing') -Message "approved fetch on an empty remote reports remote-missing drift: $($EmptyFetch.Output)"
Write-Check -Condition ((Get-SyncCommitHead -RepositoryPath $EmptyPullFixture.Root) -eq $EmptyPullHead) -Message 'empty remote fetch leaves local branches unchanged'

$DriftFixture = New-SyncCommitFixture -Name 'sync-remote-drift'
$DriftBare = New-SyncRemoteBare -Name 'sync-remote-drift-bare'
Add-SyncRemote -RepositoryPath $DriftFixture.Root -Name 'origin' -Url $DriftBare
Push-SyncRemoteRef -RepositoryPath $DriftFixture.Root -Remote 'origin' -LocalRef ('refs/heads/' + $DriftFixture.ProductBranch) -RemoteRef ('refs/heads/' + $DriftFixture.ProductBranch)
Set-SyncCommitProductChange -Fixture $DriftFixture -Content 'local ahead drift'
$DriftLocalCommit = Invoke-TestGit -RepositoryPath $DriftFixture.Root -Arguments @('commit', '-m', 'Local ahead drift')
if ($DriftLocalCommit.ExitCode -ne 0) { throw "Drift fixture local commit failed: $($DriftLocalCommit.Output -join ' ')" }
$DriftLocalHead = Get-SyncCommitHead -RepositoryPath $DriftFixture.Root
$DriftTrackingHead = Get-SyncRemoteTrackingRef -RepositoryPath $DriftFixture.Root -Ref ('refs/remotes/origin/' + $DriftFixture.ProductBranch)
$DriftAheadPlan = Invoke-DevKit -Arguments @('sync', '-Path', $DriftFixture.Root, '-SyncAction', 'fetch', '-Scope', 'product', '-Remote', 'origin')
Write-Check -Condition ($DriftAheadPlan.ExitCode -eq 3 -and $DriftAheadPlan.Output -match 'drift=ahead') -Message "fetch plan reports local-ahead drift: $($DriftAheadPlan.Output)"
Write-Check -Condition ((Get-SyncCommitHead -RepositoryPath $DriftFixture.Root) -eq $DriftLocalHead -and (Get-SyncRemoteTrackingRef -RepositoryPath $DriftFixture.Root -Ref ('refs/remotes/origin/' + $DriftFixture.ProductBranch)) -eq $DriftTrackingHead) -Message 'ahead drift plan changes no local or remote-tracking refs'
$DriftRemoteHead = Add-SyncRemoteCommit -Name 'sync-remote-drift-work' -Bare $DriftBare -Branch $DriftFixture.ProductBranch -RelativePath 'remote-drift.txt' -Content ('remote drift' + [Environment]::NewLine) -Message 'Remote drift change'
$DriftDivergedPlan = Invoke-DevKit -Arguments @('sync', '-Path', $DriftFixture.Root, '-SyncAction', 'fetch', '-Scope', 'product', '-Remote', 'origin')
Write-Check -Condition ($DriftDivergedPlan.ExitCode -eq 3 -and $DriftDivergedPlan.Output -match 'drift=diverged' -and $DriftDivergedPlan.Output.Contains($DriftLocalHead) -and $DriftDivergedPlan.Output.Contains($DriftRemoteHead)) -Message "fetch plan reports diverged drift with both commits: $($DriftDivergedPlan.Output)"
Write-Check -Condition ((Get-SyncRemoteTrackingRef -RepositoryPath $DriftFixture.Root -Ref ('refs/remotes/origin/' + $DriftFixture.ProductBranch)) -eq $DriftTrackingHead -and (Get-SyncCommitHead -RepositoryPath $DriftFixture.Root) -eq $DriftLocalHead) -Message 'diverged fetch plan leaves local and tracking refs unchanged'

Write-Host ''
Write-Host 'Test: workspace fetch uses per-repository remotes and validates the map' -ForegroundColor Cyan
$WsFetchFixture = New-SyncMergeChildFixture -Name 'sync-remote-ws-fetch'
$WsFetchProductBare = New-SyncRemoteBare -Name 'sync-remote-ws-fetch-product'
$WsFetchChildBare = New-SyncRemoteBare -Name 'sync-remote-ws-fetch-child'
$WsFetchDevkitBare = New-SyncRemoteBare -Name 'sync-remote-ws-fetch-devkit'
Add-SyncRemote -RepositoryPath $WsFetchFixture.Root -Name 'origin' -Url $WsFetchProductBare
Add-SyncRemote -RepositoryPath $WsFetchFixture.Child -Name 'fork' -Url $WsFetchChildBare
Add-SyncRemote -RepositoryPath $WsFetchFixture.Repo -Name 'private' -Url $WsFetchDevkitBare
Push-SyncRemoteRef -RepositoryPath $WsFetchFixture.Root -Remote 'origin' -LocalRef ('refs/heads/' + $WsFetchFixture.ProductBranch) -RemoteRef ('refs/heads/' + $WsFetchFixture.ProductBranch)
Push-SyncRemoteRef -RepositoryPath $WsFetchFixture.Child -Remote 'fork' -LocalRef ('refs/heads/' + $WsFetchFixture.ChildBranch) -RemoteRef ('refs/heads/' + $WsFetchFixture.ChildBranch)
Push-SyncRemoteRef -RepositoryPath $WsFetchFixture.Repo -Remote 'private' -LocalRef ('refs/heads/' + $WsFetchFixture.PrivateBranch) -RemoteRef ('refs/heads/' + $WsFetchFixture.PrivateBranch)
Push-SyncRemoteRef -RepositoryPath $WsFetchFixture.Repo -Remote 'private' -LocalRef 'refs/devkit-sync/state' -RemoteRef 'refs/devkit-sync/state'
$WsFetchRemoteMetadata = Get-SyncRemoteRef -Bare $WsFetchDevkitBare -Ref 'refs/devkit-sync/state'
$WsFetchProductRemote = Add-SyncRemoteCommit -Name 'sync-remote-ws-fetch-product-work' -Bare $WsFetchProductBare -Branch $WsFetchFixture.ProductBranch -RelativePath 'product-remote.txt' -Content ('product remote fetch' + [Environment]::NewLine) -Message 'Product remote fetch change'
$WsFetchChildRemote = Add-SyncRemoteCommit -Name 'sync-remote-ws-fetch-child-work' -Bare $WsFetchChildBare -Branch $WsFetchFixture.ChildBranch -RelativePath 'child-remote.txt' -Content ('child remote fetch' + [Environment]::NewLine) -Message 'Child remote fetch change'
$WsFetchDevkitRemote = Add-SyncRemoteCommit -Name 'sync-remote-ws-fetch-devkit-work' -Bare $WsFetchDevkitBare -Branch $WsFetchFixture.PrivateBranch -RelativePath 'profile/remote-fetch.md' -Content ('devkit remote fetch' + [Environment]::NewLine) -Message 'Devkit remote fetch change'
$WsFetchProductLocal = Get-SyncCommitHead -RepositoryPath $WsFetchFixture.Root
$WsFetchChildLocal = Get-SyncCommitHead -RepositoryPath $WsFetchFixture.Child
$WsFetchDevkitLocal = Get-SyncCommitHead -RepositoryPath $WsFetchFixture.Repo
$WsFetchCheckpoint = Get-SyncCommitRef -RepositoryPath $WsFetchFixture.Repo -Ref 'refs/devkit-sync/state'
$WsFetchProductTracking = Get-SyncRemoteTrackingRef -RepositoryPath $WsFetchFixture.Root -Ref ('refs/remotes/origin/' + $WsFetchFixture.ProductBranch)
$WsFetchChildTracking = Get-SyncRemoteTrackingRef -RepositoryPath $WsFetchFixture.Child -Ref ('refs/remotes/fork/' + $WsFetchFixture.ChildBranch)
$WsFetchDevkitTracking = Get-SyncRemoteTrackingRef -RepositoryPath $WsFetchFixture.Repo -Ref ('refs/remotes/private/' + $WsFetchFixture.PrivateBranch)
$WsFetchArgs = @('sync', '-Path', $WsFetchFixture.Root, '-SyncAction', 'fetch', '-Scope', 'workspace', '-ProductRemote', 'origin', '-DevkitRemote', 'private', '-ChildRemote', 'child=fork')

$WsFetchPlan = Invoke-DevKit -Arguments $WsFetchArgs
Write-Check -Condition ($WsFetchPlan.ExitCode -eq 3 -and $WsFetchPlan.Output -match 'Plan: fetch' -and $WsFetchPlan.Output -match 'Scope: workspace') -Message "workspace fetch plan without approval exits 3: $($WsFetchPlan.Output)"
Write-Check -Condition ($WsFetchPlan.Output.Contains('product  remote=origin') -and $WsFetchPlan.Output.Contains('child  remote=fork') -and $WsFetchPlan.Output.Contains('devkit  remote=private') -and $WsFetchPlan.Output.Contains($WsFetchProductBare) -and $WsFetchPlan.Output.Contains($WsFetchChildBare) -and $WsFetchPlan.Output.Contains($WsFetchDevkitBare)) -Message 'workspace fetch plan prints each remote name and URL'
Write-Check -Condition ($WsFetchPlan.Output -match ('product\s+remote=origin\s+branch=' + [regex]::Escape($WsFetchFixture.ProductBranch) + '\s+remote=' + [regex]::Escape($WsFetchProductRemote) + '\s+local=' + [regex]::Escape($WsFetchProductLocal) + '\s+drift=behind')) -Message "workspace fetch plan reports product drift: $($WsFetchPlan.Output)"
Write-Check -Condition ($WsFetchPlan.Output -match ('child\s+remote=fork\s+branch=' + [regex]::Escape($WsFetchFixture.ChildBranch) + '\s+remote=' + [regex]::Escape($WsFetchChildRemote) + '\s+local=' + [regex]::Escape($WsFetchChildLocal) + '\s+drift=behind')) -Message 'workspace fetch plan reports child drift'
Write-Check -Condition ($WsFetchPlan.Output -match ('devkit\s+remote=private\s+branch=' + [regex]::Escape($WsFetchFixture.PrivateBranch) + '\s+remote=' + [regex]::Escape($WsFetchDevkitRemote) + '\s+local=' + [regex]::Escape($WsFetchDevkitLocal) + '\s+drift=behind')) -Message 'workspace fetch plan reports devkit drift'
Write-Check -Condition ($WsFetchPlan.Output.Contains('Metadata: none; fetch updates remote-tracking refs only and never merges.')) -Message 'workspace fetch plan states it never merges'
Write-Check -Condition ((Get-SyncCommitHead -RepositoryPath $WsFetchFixture.Root) -eq $WsFetchProductLocal -and (Get-SyncCommitHead -RepositoryPath $WsFetchFixture.Child) -eq $WsFetchChildLocal -and (Get-SyncCommitHead -RepositoryPath $WsFetchFixture.Repo) -eq $WsFetchDevkitLocal) -Message 'workspace fetch plan leaves all local branches unchanged'
Write-Check -Condition ((Get-SyncRemoteTrackingRef -RepositoryPath $WsFetchFixture.Root -Ref ('refs/remotes/origin/' + $WsFetchFixture.ProductBranch)) -eq $WsFetchProductTracking -and (Get-SyncRemoteTrackingRef -RepositoryPath $WsFetchFixture.Child -Ref ('refs/remotes/fork/' + $WsFetchFixture.ChildBranch)) -eq $WsFetchChildTracking -and (Get-SyncRemoteTrackingRef -RepositoryPath $WsFetchFixture.Repo -Ref ('refs/remotes/private/' + $WsFetchFixture.PrivateBranch)) -eq $WsFetchDevkitTracking) -Message 'workspace fetch plan leaves all remote-tracking refs unchanged'
Write-Check -Condition ((Get-SyncCommitRef -RepositoryPath $WsFetchFixture.Repo -Ref 'refs/devkit-sync/state') -eq $WsFetchCheckpoint -and (Get-SyncRemoteRef -Bare $WsFetchDevkitBare -Ref 'refs/devkit-sync/state') -eq $WsFetchRemoteMetadata) -Message 'workspace fetch plan leaves local and remote metadata unchanged'

$WsFetchNoProductRemote = Invoke-DevKit -Arguments @('sync', '-Path', $WsFetchFixture.Root, '-SyncAction', 'fetch', '-Scope', 'workspace', '-DevkitRemote', 'private', '-ChildRemote', 'child=fork')
Write-Check -Condition ($WsFetchNoProductRemote.ExitCode -eq 1 -and $WsFetchNoProductRemote.Output -match 'scope workspace requires -ProductRemote') -Message "workspace fetch requires -ProductRemote: $($WsFetchNoProductRemote.Output)"
$WsFetchNoDevkitRemote = Invoke-DevKit -Arguments @('sync', '-Path', $WsFetchFixture.Root, '-SyncAction', 'fetch', '-Scope', 'workspace', '-ProductRemote', 'origin', '-ChildRemote', 'child=fork')
Write-Check -Condition ($WsFetchNoDevkitRemote.ExitCode -eq 1 -and $WsFetchNoDevkitRemote.Output -match 'scope workspace requires -DevkitRemote') -Message "workspace fetch requires -DevkitRemote: $($WsFetchNoDevkitRemote.Output)"
$WsFetchNoChildRemote = Invoke-DevKit -Arguments @('sync', '-Path', $WsFetchFixture.Root, '-SyncAction', 'fetch', '-Scope', 'workspace', '-ProductRemote', 'origin', '-DevkitRemote', 'private')
Write-Check -Condition ($WsFetchNoChildRemote.ExitCode -eq 4 -and $WsFetchNoChildRemote.Output -match "scope workspace requires -ChildRemote for configured child 'child'") -Message "workspace fetch requires a remote for every configured child: $($WsFetchNoChildRemote.Output)"
$WsFetchUnknownChild = Invoke-DevKit -Arguments @('sync', '-Path', $WsFetchFixture.Root, '-SyncAction', 'fetch', '-Scope', 'workspace', '-ProductRemote', 'origin', '-DevkitRemote', 'private', '-ChildRemote', 'ghost=fork')
Write-Check -Condition ($WsFetchUnknownChild.ExitCode -eq 4 -and $WsFetchUnknownChild.Output -match "must name a configured child repository; 'ghost' is not one") -Message "workspace fetch refuses an unknown child remote id: $($WsFetchUnknownChild.Output)"
$WsFetchDuplicateChild = Invoke-DevKit -Arguments @('sync', '-Path', $WsFetchFixture.Root, '-SyncAction', 'fetch', '-Scope', 'workspace', '-ProductRemote', 'origin', '-DevkitRemote', 'private', '-ChildRemote', 'child=fork,child=fork')
Write-Check -Condition ($WsFetchDuplicateChild.ExitCode -eq 4 -and $WsFetchDuplicateChild.Output -match "duplicate repository id 'child'") -Message "workspace fetch refuses duplicate child remote ids: $($WsFetchDuplicateChild.Output)"
$WsFetchMalformedChild = Invoke-DevKit -Arguments @('sync', '-Path', $WsFetchFixture.Root, '-SyncAction', 'fetch', '-Scope', 'workspace', '-ProductRemote', 'origin', '-DevkitRemote', 'private', '-ChildRemote', 'child-fork')
Write-Check -Condition ($WsFetchMalformedChild.ExitCode -eq 1 -and $WsFetchMalformedChild.Output -match 'child remotes must use <id>=<remote>') -Message "workspace fetch refuses a malformed child remote map: $($WsFetchMalformedChild.Output)"
$WsFetchSharedRemote = Invoke-DevKit -Arguments @('sync', '-Path', $WsFetchFixture.Root, '-SyncAction', 'fetch', '-Scope', 'workspace', '-Remote', 'origin', '-ProductRemote', 'origin', '-DevkitRemote', 'private', '-ChildRemote', 'child=fork')
Write-Check -Condition ($WsFetchSharedRemote.ExitCode -eq 1 -and $WsFetchSharedRemote.Output -match 'scope workspace does not accept -Remote') -Message "workspace fetch refuses a shared -Remote: $($WsFetchSharedRemote.Output)"
$WsFetchSingleExtra = Invoke-DevKit -Arguments @('sync', '-Path', $WsFetchFixture.Root, '-SyncAction', 'fetch', '-Scope', 'product', '-Remote', 'origin', '-ProductRemote', 'origin')
Write-Check -Condition ($WsFetchSingleExtra.ExitCode -eq 1 -and $WsFetchSingleExtra.Output -match 'scope product does not accept -ProductRemote') -Message "single-repo fetch refuses workspace remote options: $($WsFetchSingleExtra.Output)"
$StatusRemoteReject = Invoke-DevKit -Arguments @('sync', '-Path', $WsFetchFixture.Root, '-SyncAction', 'status', '-Remote', 'origin')
Write-Check -Condition ($StatusRemoteReject.ExitCode -eq 1 -and $StatusRemoteReject.Output -match 'Remote options require -SyncAction fetch, pull or push') -Message "non-remote sync actions reject remote options: $($StatusRemoteReject.Output)"

$WsFetchApply = Invoke-DevKit -Arguments ($WsFetchArgs + @('-Approve'))
Write-Check -Condition ($WsFetchApply.ExitCode -eq 0 -and $WsFetchApply.Output -match 'Fetch completed\.' -and $WsFetchApply.Output -match 'Metadata: unchanged') -Message "approved workspace fetch succeeds: $($WsFetchApply.Output)"
Write-Check -Condition ($WsFetchApply.Output -match ('refs/remotes/origin/' + [regex]::Escape($WsFetchFixture.ProductBranch) + '\s+\S+ -> ' + [regex]::Escape($WsFetchProductRemote)) -and $WsFetchApply.Output -match ('refs/remotes/fork/' + [regex]::Escape($WsFetchFixture.ChildBranch) + '\s+\S+ -> ' + [regex]::Escape($WsFetchChildRemote)) -and $WsFetchApply.Output -match ('refs/remotes/private/' + [regex]::Escape($WsFetchFixture.PrivateBranch) + '\s+\S+ -> ' + [regex]::Escape($WsFetchDevkitRemote))) -Message 'workspace fetch reports every updated remote-tracking ref'
Write-Check -Condition ((Get-SyncRemoteTrackingRef -RepositoryPath $WsFetchFixture.Root -Ref ('refs/remotes/origin/' + $WsFetchFixture.ProductBranch)) -eq $WsFetchProductRemote -and (Get-SyncRemoteTrackingRef -RepositoryPath $WsFetchFixture.Child -Ref ('refs/remotes/fork/' + $WsFetchFixture.ChildBranch)) -eq $WsFetchChildRemote -and (Get-SyncRemoteTrackingRef -RepositoryPath $WsFetchFixture.Repo -Ref ('refs/remotes/private/' + $WsFetchFixture.PrivateBranch)) -eq $WsFetchDevkitRemote) -Message 'workspace fetch updates every remote-tracking ref'
Write-Check -Condition ((Get-SyncCommitHead -RepositoryPath $WsFetchFixture.Root) -eq $WsFetchProductLocal -and (Get-SyncCommitHead -RepositoryPath $WsFetchFixture.Child) -eq $WsFetchChildLocal -and (Get-SyncCommitHead -RepositoryPath $WsFetchFixture.Repo) -eq $WsFetchDevkitLocal) -Message 'workspace fetch never merges into or moves local branches'
Write-Check -Condition ((Get-SyncCommitRef -RepositoryPath $WsFetchFixture.Repo -Ref 'refs/devkit-sync/state') -eq $WsFetchCheckpoint -and (Get-SyncRemoteRef -Bare $WsFetchDevkitBare -Ref 'refs/devkit-sync/state') -eq $WsFetchRemoteMetadata -and -not (Test-Path -LiteralPath (Join-Path $WsFetchFixture.Repo 'sync/operation.lock'))) -Message 'workspace fetch leaves metadata unchanged and releases the operation lock'

Write-Host ''
Write-Host 'Test: workspace pull fetches and merges checkpoint-affected repositories' -ForegroundColor Cyan
$WsPullFixture = New-SyncMergeChildFixture -Name 'sync-remote-ws-pull'
$null = Set-SyncMergeLinkage -Fixture $WsPullFixture -Ids @('child', 'product', 'devkit')
$WsPullProductBare = New-SyncRemoteBare -Name 'sync-remote-ws-pull-product'
$WsPullChildBare = New-SyncRemoteBare -Name 'sync-remote-ws-pull-child'
$WsPullDevkitBare = New-SyncRemoteBare -Name 'sync-remote-ws-pull-devkit'
Add-SyncRemote -RepositoryPath $WsPullFixture.Root -Name 'origin' -Url $WsPullProductBare
Add-SyncRemote -RepositoryPath $WsPullFixture.Child -Name 'fork' -Url $WsPullChildBare
Add-SyncRemote -RepositoryPath $WsPullFixture.Repo -Name 'private' -Url $WsPullDevkitBare
Push-SyncRemoteRef -RepositoryPath $WsPullFixture.Root -Remote 'origin' -LocalRef ('refs/heads/' + $WsPullFixture.ProductBranch) -RemoteRef ('refs/heads/' + $WsPullFixture.ProductBranch)
Push-SyncRemoteRef -RepositoryPath $WsPullFixture.Child -Remote 'fork' -LocalRef ('refs/heads/' + $WsPullFixture.ChildBranch) -RemoteRef ('refs/heads/' + $WsPullFixture.ChildBranch)
Push-SyncRemoteRef -RepositoryPath $WsPullFixture.Repo -Remote 'private' -LocalRef ('refs/heads/' + $WsPullFixture.PrivateBranch) -RemoteRef ('refs/heads/' + $WsPullFixture.PrivateBranch)
$WsPullProductRemote = Add-SyncRemoteCommit -Name 'sync-remote-ws-pull-product-work' -Bare $WsPullProductBare -Branch $WsPullFixture.ProductBranch -RelativePath 'product-pull.txt' -Content ('product remote pull' + [Environment]::NewLine) -Message 'Product remote pull change'
$WsPullChildRemote = Add-SyncRemoteCommit -Name 'sync-remote-ws-pull-child-work' -Bare $WsPullChildBare -Branch $WsPullFixture.ChildBranch -RelativePath 'child-pull.txt' -Content ('child remote pull' + [Environment]::NewLine) -Message 'Child remote pull change'
$WsPullDevkitRemote = Add-SyncRemoteCommit -Name 'sync-remote-ws-pull-devkit-work' -Bare $WsPullDevkitBare -Branch $WsPullFixture.PrivateBranch -RelativePath 'profile/remote-pull.md' -Content ('devkit remote pull' + [Environment]::NewLine) -Message 'Devkit remote pull change'
$WsPullOldProduct = Get-SyncCommitHead -RepositoryPath $WsPullFixture.Root
$WsPullOldChild = Get-SyncCommitHead -RepositoryPath $WsPullFixture.Child
$WsPullOldDevkit = Get-SyncCommitHead -RepositoryPath $WsPullFixture.Repo
$WsPullOldCheckpoint = Get-SyncCommitRef -RepositoryPath $WsPullFixture.Repo -Ref 'refs/devkit-sync/state'
$WsPullBranch = $WsPullFixture.ProductBranch
$WsPullProductTracking = Get-SyncRemoteTrackingRef -RepositoryPath $WsPullFixture.Root -Ref ('refs/remotes/origin/' + $WsPullFixture.ProductBranch)
$WsPullChildTracking = Get-SyncRemoteTrackingRef -RepositoryPath $WsPullFixture.Child -Ref ('refs/remotes/fork/' + $WsPullFixture.ChildBranch)
$WsPullDevkitTracking = Get-SyncRemoteTrackingRef -RepositoryPath $WsPullFixture.Repo -Ref ('refs/remotes/private/' + $WsPullFixture.PrivateBranch)
$WsPullTarget = ('child=' + $WsPullChildRemote + ',product=' + $WsPullProductRemote + ',devkit=' + $WsPullDevkitRemote)
$WsPullArgs = @('sync', '-Path', $WsPullFixture.Root, '-SyncAction', 'pull', '-Scope', 'workspace', '-ProductRemote', 'origin', '-DevkitRemote', 'private', '-ChildRemote', 'child=fork', '-Branch', $WsPullBranch)

$WsPullPlan = Invoke-DevKit -Arguments $WsPullArgs
Write-Check -Condition ($WsPullPlan.ExitCode -eq 3 -and $WsPullPlan.Output -match 'Plan: pull' -and $WsPullPlan.Output -match 'Scope: workspace') -Message "workspace pull plan without approval exits 3: $($WsPullPlan.Output)"
Write-Check -Condition ($WsPullPlan.Output.Contains('ProductCommit: ' + $WsPullProductRemote) -and $WsPullPlan.Output.Contains('DevkitCommit: ' + $WsPullDevkitRemote) -and $WsPullPlan.Output.Contains('ChildCommit: child=' + $WsPullChildRemote)) -Message 'workspace pull plan prints every remote source commit'
Write-Check -Condition ($WsPullPlan.Output -match ('child\s+role=repository kind=git branch=' + [regex]::Escape($WsPullFixture.ChildBranch) + ' head=' + [regex]::Escape($WsPullOldChild) + ' remote=fork remoteBranch=' + [regex]::Escape($WsPullFixture.ChildBranch) + ' remoteCommit=' + [regex]::Escape($WsPullChildRemote)) -and $WsPullPlan.Output -match ('product\s+role=root kind=git branch=' + [regex]::Escape($WsPullFixture.ProductBranch) + ' head=' + [regex]::Escape($WsPullOldProduct) + ' remote=origin remoteBranch=' + [regex]::Escape($WsPullFixture.ProductBranch) + ' remoteCommit=' + [regex]::Escape($WsPullProductRemote)) -and $WsPullPlan.Output -match ('devkit\s+role=devkit kind=git branch=' + [regex]::Escape($WsPullFixture.PrivateBranch) + ' head=' + [regex]::Escape($WsPullOldDevkit) + ' remote=private remoteBranch=' + [regex]::Escape($WsPullFixture.PrivateBranch) + ' remoteCommit=' + [regex]::Escape($WsPullDevkitRemote))) -Message 'workspace pull plan prints repository branches, remotes and remote commits'
Write-Check -Condition ($WsPullPlan.Output.Contains('Target: ' + $WsPullTarget) -and $WsPullPlan.Output.Contains('Metadata: operation=merge scope=workspace target=' + $WsPullTarget)) -Message 'workspace pull plan prints target and merge metadata intent'
Write-Check -Condition ((Get-SyncCommitHead -RepositoryPath $WsPullFixture.Root) -eq $WsPullOldProduct -and (Get-SyncCommitHead -RepositoryPath $WsPullFixture.Child) -eq $WsPullOldChild -and (Get-SyncCommitHead -RepositoryPath $WsPullFixture.Repo) -eq $WsPullOldDevkit) -Message 'workspace pull plan leaves all local branches unchanged'
Write-Check -Condition ((Get-SyncRemoteTrackingRef -RepositoryPath $WsPullFixture.Root -Ref ('refs/remotes/origin/' + $WsPullFixture.ProductBranch)) -eq $WsPullProductTracking -and (Get-SyncRemoteTrackingRef -RepositoryPath $WsPullFixture.Child -Ref ('refs/remotes/fork/' + $WsPullFixture.ChildBranch)) -eq $WsPullChildTracking -and (Get-SyncRemoteTrackingRef -RepositoryPath $WsPullFixture.Repo -Ref ('refs/remotes/private/' + $WsPullFixture.PrivateBranch)) -eq $WsPullDevkitTracking) -Message 'workspace pull plan leaves remote-tracking refs unchanged'
Write-Check -Condition ((Get-SyncCommitRef -RepositoryPath $WsPullFixture.Repo -Ref 'refs/devkit-sync/state') -eq $WsPullOldCheckpoint) -Message 'workspace pull plan leaves metadata unchanged'

$WsPullNoChild = Invoke-DevKit -Arguments @('sync', '-Path', $WsPullFixture.Root, '-SyncAction', 'pull', '-Scope', 'workspace', '-ProductRemote', 'origin', '-DevkitRemote', 'private', '-Branch', $WsPullBranch)
Write-Check -Condition ($WsPullNoChild.ExitCode -eq 4 -and $WsPullNoChild.Output -match "scope workspace requires -ChildRemote for checkpoint-affected child 'child'") -Message "workspace pull requires a child remote for every affected child: $($WsPullNoChild.Output)"
$WsPullWrongScope = Invoke-DevKit -Arguments @('sync', '-Path', $WsPullFixture.Root, '-SyncAction', 'pull', '-Scope', 'product', '-Remote', 'origin', '-Branch', $WsPullBranch)
Write-Check -Condition ($WsPullWrongScope.ExitCode -eq 4 -and $WsPullWrongScope.Output -match 'scope product must match the affected repositories recorded by the latest checkpoint') -Message "workspace pull refuses a scope that mismatches checkpoint linkage: $($WsPullWrongScope.Output)"
$WsPullProductId = Invoke-DevKit -Arguments @('sync', '-Path', $WsPullFixture.Root, '-SyncAction', 'pull', '-Scope', 'workspace', '-ProductRemote', 'origin', '-DevkitRemote', 'private', '-ChildRemote', 'product=origin', '-Branch', $WsPullBranch)
Write-Check -Condition ($WsPullProductId.ExitCode -eq 4 -and $WsPullProductId.Output -match "must name a configured child repository; 'product' is not one") -Message "workspace pull refuses a non-child remote id: $($WsPullProductId.Output)"

$WsPullApply = Invoke-DevKit -Arguments ($WsPullArgs + @('-Approve'))
Write-Check -Condition ($WsPullApply.ExitCode -eq 0 -and $WsPullApply.Output -match 'Fetched:' -and $WsPullApply.Output -match 'Pull completed\.' -and $WsPullApply.Output -match 'State: paired') -Message "approved workspace pull fetches and merges every affected repository: $($WsPullApply.Output)"
Write-Check -Condition ((Get-SyncCommitHead -RepositoryPath $WsPullFixture.Root) -eq $WsPullProductRemote -and (Get-SyncCommitHead -RepositoryPath $WsPullFixture.Child) -eq $WsPullChildRemote -and (Get-SyncCommitHead -RepositoryPath $WsPullFixture.Repo) -eq $WsPullDevkitRemote) -Message 'workspace pull advances every affected working branch to its remote commit'
Write-Check -Condition ((Get-SyncRemoteTrackingRef -RepositoryPath $WsPullFixture.Root -Ref ('refs/remotes/origin/' + $WsPullFixture.ProductBranch)) -eq $WsPullProductRemote -and (Get-SyncRemoteTrackingRef -RepositoryPath $WsPullFixture.Child -Ref ('refs/remotes/fork/' + $WsPullFixture.ChildBranch)) -eq $WsPullChildRemote -and (Get-SyncRemoteTrackingRef -RepositoryPath $WsPullFixture.Repo -Ref ('refs/remotes/private/' + $WsPullFixture.PrivateBranch)) -eq $WsPullDevkitRemote) -Message 'workspace pull updates every remote-tracking ref'
$WsPullCheckpoint = Get-SyncCommitCheckpoint -RepositoryPath $WsPullFixture.Repo
$WsPullAffected = @($WsPullCheckpoint.affected)
Write-Check -Condition ([string]$WsPullCheckpoint.operation -eq 'merge' -and [string]$WsPullCheckpoint.scope -eq 'workspace' -and [string]$WsPullCheckpoint.target -eq $WsPullTarget -and [string]$WsPullCheckpoint.parent -eq $WsPullOldCheckpoint) -Message 'workspace pull writes merge metadata with scope, target and parent checkpoint'
Write-Check -Condition ($WsPullAffected.Count -eq 3 -and [string]$WsPullAffected[0].id -eq 'child' -and [string]$WsPullAffected[1].id -eq 'product' -and [string]$WsPullAffected[2].id -eq 'devkit' -and [string]$WsPullAffected[0].previous -eq $WsPullOldChild -and [string]$WsPullAffected[0].head -eq $WsPullChildRemote -and [string]$WsPullAffected[0].source -eq $WsPullChildRemote -and [string]$WsPullAffected[1].previous -eq $WsPullOldProduct -and [string]$WsPullAffected[1].head -eq $WsPullProductRemote -and [string]$WsPullAffected[1].source -eq $WsPullProductRemote -and [string]$WsPullAffected[2].previous -eq $WsPullOldDevkit -and [string]$WsPullAffected[2].head -eq $WsPullDevkitRemote -and [string]$WsPullAffected[2].source -eq $WsPullDevkitRemote) -Message 'workspace pull metadata records affected transitions and fetched source commits'
Write-Check -Condition ((-not (Test-Path -LiteralPath (Join-Path $WsPullFixture.Repo 'sync/operation.lock'))) -and [string]::IsNullOrWhiteSpace((Get-SyncRemoteTrackedStatus -RepositoryPath $WsPullFixture.Root)) -and [string]::IsNullOrWhiteSpace((Get-SyncRemoteTrackedStatus -RepositoryPath $WsPullFixture.Child)) -and [string]::IsNullOrWhiteSpace((Get-SyncRemoteTrackedStatus -RepositoryPath $WsPullFixture.Repo))) -Message 'workspace pull leaves clean worktrees and releases the operation lock'

Write-Host ''
Write-Host 'Test: approved pull rolls back the local merge on conflict' -ForegroundColor Cyan
$PullConflictFixture = New-SyncCommitFixture -Name 'sync-remote-pull-conflict'
$null = Set-SyncMergeLinkage -Fixture $PullConflictFixture -Ids @('product')
$PullConflictBare = New-SyncRemoteBare -Name 'sync-remote-pull-conflict-bare'
Add-SyncRemote -RepositoryPath $PullConflictFixture.Root -Name 'origin' -Url $PullConflictBare
Push-SyncRemoteRef -RepositoryPath $PullConflictFixture.Root -Remote 'origin' -LocalRef ('refs/heads/' + $PullConflictFixture.ProductBranch) -RemoteRef ('refs/heads/' + $PullConflictFixture.ProductBranch)
Set-SyncCommitProductChange -Fixture $PullConflictFixture -Content 'local conflict line'
$PullConflictCommit = Invoke-DevKit -Arguments @('sync', '-Path', $PullConflictFixture.Root, '-SyncAction', 'commit', '-Message', 'Local conflict change', '-Approve')
if ($PullConflictCommit.ExitCode -ne 0) { throw "Pull conflict local commit failed: $($PullConflictCommit.Output)" }
$PullConflictLocalHead = Get-SyncCommitHead -RepositoryPath $PullConflictFixture.Root
$PullConflictOldCheckpoint = Get-SyncCommitRef -RepositoryPath $PullConflictFixture.Repo -Ref 'refs/devkit-sync/state'
$PullConflictRemoteHead = Add-SyncRemoteCommit -Name 'sync-remote-pull-conflict-work' -Bare $PullConflictBare -Branch $PullConflictFixture.ProductBranch -RelativePath 'product-file.txt' -Content ('remote conflict line' + [Environment]::NewLine) -Message 'Remote conflict change'
$PullConflictResult = Invoke-DevKit -Arguments @('sync', '-Path', $PullConflictFixture.Root, '-SyncAction', 'pull', '-Scope', 'product', '-Remote', 'origin', '-Branch', $PullConflictFixture.ProductBranch, '-Approve')
Write-Check -Condition ($PullConflictResult.ExitCode -eq 4 -and $PullConflictResult.Output -match 'Pull failed' -and $PullConflictResult.Output -match "Merge failed in repository 'product'" -and $PullConflictResult.Output -match 'Rollback completed\.' -and $PullConflictResult.Output -match 'Metadata: unchanged') -Message "pull conflict exits 4 through pull and merge rollback reporting: $($PullConflictResult.Output)"
Write-Check -Condition ((Get-SyncCommitHead -RepositoryPath $PullConflictFixture.Root) -eq $PullConflictLocalHead -and (Get-SyncCommitBranch -RepositoryPath $PullConflictFixture.Root) -eq $PullConflictFixture.ProductBranch -and (Get-SyncCommitRef -RepositoryPath $PullConflictFixture.Repo -Ref 'refs/devkit-sync/state') -eq $PullConflictOldCheckpoint) -Message 'pull conflict restores the working branch and leaves metadata unchanged'
Write-Check -Condition ([string]::IsNullOrWhiteSpace((Get-SyncCommitStatus -RepositoryPath $PullConflictFixture.Root)) -and @(Get-SyncMergeMarkers -RepositoryPath $PullConflictFixture.Root).Count -eq 0 -and (Get-SyncRemoteTrackingRef -RepositoryPath $PullConflictFixture.Root -Ref ('refs/remotes/origin/' + $PullConflictFixture.ProductBranch)) -eq $PullConflictRemoteHead -and -not (Test-Path -LiteralPath (Join-Path $PullConflictFixture.Repo 'sync/operation.lock'))) -Message 'pull conflict leaves a clean worktree, no operation markers, fetched tracking ref and no lock'

Write-Host ''
Write-Host 'Test: workspace push validates child remotes and publishes in documented order' -ForegroundColor Cyan
$WsPushFixture = New-SyncRemoteTwoChildFixture -Name 'sync-remote-ws-push'
$null = Set-SyncMergeLinkage -Fixture $WsPushFixture -Ids @('alpha', 'product', 'devkit')
$WsPushBranch = $WsPushFixture.ProductBranch
$WsPushProductBare = New-SyncRemoteBare -Name 'sync-remote-ws-push-product'
$WsPushAlphaBare = New-SyncRemoteBare -Name 'sync-remote-ws-push-alpha'
$WsPushBetaBare = New-SyncRemoteBare -Name 'sync-remote-ws-push-beta'
$WsPushDevkitBare = New-SyncRemoteBare -Name 'sync-remote-ws-push-devkit'
Add-SyncRemote -RepositoryPath $WsPushFixture.Root -Name 'origin' -Url $WsPushProductBare
Add-SyncRemote -RepositoryPath $WsPushFixture.Alpha -Name 'alpha-remote' -Url $WsPushAlphaBare
Add-SyncRemote -RepositoryPath $WsPushFixture.Beta -Name 'beta-remote' -Url $WsPushBetaBare
Add-SyncRemote -RepositoryPath $WsPushFixture.Repo -Name 'private' -Url $WsPushDevkitBare
$WsPushArgs = @('sync', '-Path', $WsPushFixture.Root, '-SyncAction', 'push', '-Scope', 'workspace', '-ProductRemote', 'origin', '-DevkitRemote', 'private', '-ChildRemote', 'alpha=alpha-remote,beta=beta-remote', '-Branch', $WsPushBranch)
$WsPushOldCheckpoint = Get-SyncCommitRef -RepositoryPath $WsPushFixture.Repo -Ref 'refs/devkit-sync/state'

$WsPushNoChild = Invoke-DevKit -Arguments @('sync', '-Path', $WsPushFixture.Root, '-SyncAction', 'push', '-Scope', 'workspace', '-ProductRemote', 'origin', '-DevkitRemote', 'private', '-Branch', $WsPushBranch)
Write-Check -Condition ($WsPushNoChild.ExitCode -eq 4 -and $WsPushNoChild.Output -match "scope workspace requires -ChildRemote for checkpoint-affected child 'alpha'") -Message "workspace push requires a child remote for every affected child: $($WsPushNoChild.Output)"
$WsPushExtraChild = Invoke-DevKit -Arguments @('sync', '-Path', $WsPushFixture.Root, '-SyncAction', 'push', '-Scope', 'workspace', '-ProductRemote', 'origin', '-DevkitRemote', 'private', '-ChildRemote', 'alpha=alpha-remote,beta=beta-remote', '-Branch', $WsPushBranch)
Write-Check -Condition ($WsPushExtraChild.ExitCode -eq 4 -and $WsPushExtraChild.Output -match "is not an affected repository recorded by the latest checkpoint") -Message "workspace push refuses an unaffected child remote: $($WsPushExtraChild.Output)"
$WsPushDuplicateChild = Invoke-DevKit -Arguments @('sync', '-Path', $WsPushFixture.Root, '-SyncAction', 'push', '-Scope', 'workspace', '-ProductRemote', 'origin', '-DevkitRemote', 'private', '-ChildRemote', 'alpha=alpha-remote,alpha=alpha-remote', '-Branch', $WsPushBranch)
Write-Check -Condition ($WsPushDuplicateChild.ExitCode -eq 4 -and $WsPushDuplicateChild.Output -match "duplicate repository id 'alpha'") -Message "workspace push refuses duplicate child remote ids: $($WsPushDuplicateChild.Output)"
$WsPushMalformedChild = Invoke-DevKit -Arguments @('sync', '-Path', $WsPushFixture.Root, '-SyncAction', 'push', '-Scope', 'workspace', '-ProductRemote', 'origin', '-DevkitRemote', 'private', '-ChildRemote', 'alpha-alpha-remote', '-Branch', $WsPushBranch)
Write-Check -Condition ($WsPushMalformedChild.ExitCode -eq 1 -and $WsPushMalformedChild.Output -match 'child remotes must use <id>=<remote>') -Message "workspace push refuses a malformed child remote map: $($WsPushMalformedChild.Output)"
$WsPushWrongBranch = Invoke-DevKit -Arguments @('sync', '-Path', $WsPushFixture.Root, '-SyncAction', 'push', '-Scope', 'workspace', '-ProductRemote', 'origin', '-DevkitRemote', 'private', '-ChildRemote', 'alpha=alpha-remote', '-Branch', 'other-branch', '-Approve')
Write-Check -Condition ($WsPushWrongBranch.ExitCode -eq 4 -and $WsPushWrongBranch.Output -match "requires branch 'other-branch' to be checked out in repository 'alpha'") -Message "workspace push requires the matching checked-out branch first: $($WsPushWrongBranch.Output)"

$null = Set-SyncMergeLinkage -Fixture $WsPushFixture -Ids @('beta', 'alpha', 'product', 'devkit')
$WsPushCheckpoint = Get-SyncCommitRef -RepositoryPath $WsPushFixture.Repo -Ref 'refs/devkit-sync/state'
$WsPushMissingBeta = Invoke-DevKit -Arguments @('sync', '-Path', $WsPushFixture.Root, '-SyncAction', 'push', '-Scope', 'workspace', '-ProductRemote', 'origin', '-DevkitRemote', 'private', '-ChildRemote', 'alpha=alpha-remote', '-Branch', $WsPushBranch)
Write-Check -Condition ($WsPushMissingBeta.ExitCode -eq 4 -and $WsPushMissingBeta.Output -match "scope workspace requires -ChildRemote for checkpoint-affected child 'beta'") -Message "workspace push requires every linked child remote: $($WsPushMissingBeta.Output)"
$WsPushPlan = Invoke-DevKit -Arguments $WsPushArgs
Write-Check -Condition ($WsPushPlan.ExitCode -eq 3 -and $WsPushPlan.Output -match 'Plan: push' -and $WsPushPlan.Output -match 'Scope: workspace') -Message "workspace push plan without approval exits 3: $($WsPushPlan.Output)"
$WsPushExpectedLines = @(
    ("1. alpha  remote=alpha-remote  ref=refs/heads/" + $WsPushBranch + "  local=" + $WsPushFixture.AlphaHead + "  remote=new"),
    ("2. beta  remote=beta-remote  ref=refs/heads/" + $WsPushBranch + "  local=" + $WsPushFixture.BetaHead + "  remote=new"),
    ("3. product  remote=origin  ref=refs/heads/" + $WsPushBranch + "  local=" + $WsPushFixture.ProductHead + "  remote=new"),
    ("4. devkit  remote=private  ref=refs/heads/" + $WsPushFixture.PrivateBranch + "  local=" + $WsPushFixture.PrivateHead + "  remote=new"),
    ("5. devkit  remote=private  ref=refs/devkit-sync/state  local=" + $WsPushCheckpoint + "  remote=new")
)
$WsPushAllLines = $true
foreach ($ExpectedLine in $WsPushExpectedLines) {
    if (-not $WsPushPlan.Output.Contains($ExpectedLine)) { $WsPushAllLines = $false }
}
Write-Check -Condition $WsPushAllLines -Message "workspace push plan lists configured children, product, private branch and metadata in order: $($WsPushPlan.Output)"
Write-Check -Condition ($WsPushPlan.Output.Contains('Metadata: refs/devkit-sync/state commit=' + $WsPushCheckpoint + ' (published last)')) -Message 'workspace push plan states metadata is published last'
Write-Check -Condition ((Get-SyncRemoteRef -Bare $WsPushAlphaBare -Ref ('refs/heads/' + $WsPushBranch)) -eq '' -and (Get-SyncRemoteRef -Bare $WsPushBetaBare -Ref ('refs/heads/' + $WsPushBranch)) -eq '' -and (Get-SyncRemoteRef -Bare $WsPushProductBare -Ref ('refs/heads/' + $WsPushBranch)) -eq '' -and (Get-SyncRemoteRef -Bare $WsPushDevkitBare -Ref ('refs/heads/' + $WsPushFixture.PrivateBranch)) -eq '' -and (Get-SyncRemoteRef -Bare $WsPushDevkitBare -Ref 'refs/devkit-sync/state') -eq '') -Message 'unapproved workspace push publishes no remote refs'
Write-Check -Condition ((Get-SyncCommitRef -RepositoryPath $WsPushFixture.Repo -Ref 'refs/devkit-sync/state') -eq $WsPushCheckpoint) -Message 'unapproved workspace push leaves local metadata unchanged'

$WsPushApply = Invoke-DevKit -Arguments ($WsPushArgs + @('-Approve'))
Write-Check -Condition ($WsPushApply.ExitCode -eq 0 -and $WsPushApply.Output -match 'Push completed\.' -and $WsPushApply.Output -match 'State: paired' -and $WsPushApply.Output.Contains('Metadata: ' + $WsPushCheckpoint)) -Message "approved workspace push succeeds: $($WsPushApply.Output)"
Write-Check -Condition ((Get-SyncRemoteRef -Bare $WsPushAlphaBare -Ref ('refs/heads/' + $WsPushBranch)) -eq $WsPushFixture.AlphaHead -and (Get-SyncRemoteRef -Bare $WsPushBetaBare -Ref ('refs/heads/' + $WsPushBranch)) -eq $WsPushFixture.BetaHead -and (Get-SyncRemoteRef -Bare $WsPushProductBare -Ref ('refs/heads/' + $WsPushBranch)) -eq $WsPushFixture.ProductHead -and (Get-SyncRemoteRef -Bare $WsPushDevkitBare -Ref ('refs/heads/' + $WsPushFixture.PrivateBranch)) -eq $WsPushFixture.PrivateHead -and (Get-SyncRemoteRef -Bare $WsPushDevkitBare -Ref 'refs/devkit-sync/state') -eq $WsPushCheckpoint) -Message 'workspace push updates every branch and metadata remote ref'
$WsPushOutputAll = $true
foreach ($ExpectedText in @('alpha', 'beta', 'product', 'refs/devkit-sync/state')) {
    if (-not $WsPushApply.Output.Contains($ExpectedText)) { $WsPushOutputAll = $false }
}
$WsPushAlphaIndex = $WsPushApply.Output.IndexOf("alpha  remote=alpha-remote  ref=refs/heads/" + $WsPushBranch)
$WsPushBetaIndex = $WsPushApply.Output.IndexOf("beta  remote=beta-remote  ref=refs/heads/" + $WsPushBranch)
$WsPushProductIndex = $WsPushApply.Output.IndexOf("product  remote=origin  ref=refs/heads/" + $WsPushBranch)
$WsPushDevkitIndex = $WsPushApply.Output.IndexOf("devkit  remote=private  ref=refs/heads/" + $WsPushFixture.PrivateBranch)
$WsPushMetadataIndex = $WsPushApply.Output.IndexOf("devkit  remote=private  ref=refs/devkit-sync/state")
Write-Check -Condition ($WsPushOutputAll -and $WsPushAlphaIndex -ge 0 -and $WsPushBetaIndex -gt $WsPushAlphaIndex -and $WsPushProductIndex -gt $WsPushBetaIndex -and $WsPushDevkitIndex -gt $WsPushProductIndex -and $WsPushMetadataIndex -gt $WsPushDevkitIndex) -Message 'workspace push reports updates in configured-child, product, private-branch, metadata order'
Write-Check -Condition ((Get-SyncCommitHead -RepositoryPath $WsPushFixture.Root) -eq $WsPushFixture.ProductHead -and (Get-SyncCommitHead -RepositoryPath $WsPushFixture.Alpha) -eq $WsPushFixture.AlphaHead -and (Get-SyncCommitHead -RepositoryPath $WsPushFixture.Beta) -eq $WsPushFixture.BetaHead -and (Get-SyncCommitHead -RepositoryPath $WsPushFixture.Repo) -eq $WsPushFixture.PrivateHead -and (Get-SyncCommitRef -RepositoryPath $WsPushFixture.Repo -Ref 'refs/devkit-sync/state') -eq $WsPushCheckpoint -and -not (Test-Path -LiteralPath (Join-Path $WsPushFixture.Repo 'sync/operation.lock'))) -Message 'workspace push leaves local branches and metadata unchanged and releases the lock'

Write-Host ''
Write-Host 'Test: workspace push refuses force before any update and reports partial publication' -ForegroundColor Cyan
$WsForceProductBare = New-SyncRemoteBare -Name 'sync-remote-ws-force-product'
$WsForceAlphaBare = New-SyncRemoteBare -Name 'sync-remote-ws-force-alpha'
$WsForceBetaBare = New-SyncRemoteBare -Name 'sync-remote-ws-force-beta'
$WsForceDevkitBare = New-SyncRemoteBare -Name 'sync-remote-ws-force-devkit'
Set-SyncRemoteUrl -RepositoryPath $WsPushFixture.Root -Name 'origin' -Url $WsForceProductBare
Set-SyncRemoteUrl -RepositoryPath $WsPushFixture.Alpha -Name 'alpha-remote' -Url $WsForceAlphaBare
Set-SyncRemoteUrl -RepositoryPath $WsPushFixture.Beta -Name 'beta-remote' -Url $WsForceBetaBare
Set-SyncRemoteUrl -RepositoryPath $WsPushFixture.Repo -Name 'private' -Url $WsForceDevkitBare
Push-SyncRemoteRef -RepositoryPath $WsPushFixture.Root -Remote 'origin' -LocalRef ('refs/heads/' + $WsPushBranch) -RemoteRef ('refs/heads/' + $WsPushBranch)
$WsForceRemoteHead = Add-SyncRemoteCommit -Name 'sync-remote-ws-force-work' -Bare $WsForceProductBare -Branch $WsPushBranch -RelativePath 'force-ws.txt' -Content ('remote force ahead' + [Environment]::NewLine) -Message 'Remote ws force ahead'
$WsForcePush = Invoke-DevKit -Arguments ($WsPushArgs + @('-Approve'))
Write-Check -Condition ($WsForcePush.ExitCode -eq 4 -and $WsForcePush.Output -match 'would require force' -and $WsForcePush.Output -match 'never force-pushes' -and $WsForcePush.Output -match 'No remote updates were published') -Message "workspace push refuses any force-requiring update before publishing: $($WsForcePush.Output)"
Write-Check -Condition ((Get-SyncRemoteRef -Bare $WsForceAlphaBare -Ref ('refs/heads/' + $WsPushBranch)) -eq '' -and (Get-SyncRemoteRef -Bare $WsForceBetaBare -Ref ('refs/heads/' + $WsPushBranch)) -eq '' -and (Get-SyncRemoteRef -Bare $WsForceProductBare -Ref ('refs/heads/' + $WsPushBranch)) -eq $WsForceRemoteHead -and (Get-SyncRemoteRef -Bare $WsForceDevkitBare -Ref ('refs/heads/' + $WsPushFixture.PrivateBranch)) -eq '' -and (Get-SyncRemoteRef -Bare $WsForceDevkitBare -Ref 'refs/devkit-sync/state') -eq '') -Message 'force preflight leaves every remote ref unchanged'
Write-Check -Condition ((Get-SyncCommitHead -RepositoryPath $WsPushFixture.Root) -eq $WsPushFixture.ProductHead -and (Get-SyncCommitRef -RepositoryPath $WsPushFixture.Repo -Ref 'refs/devkit-sync/state') -eq $WsPushCheckpoint) -Message 'force preflight leaves local refs and metadata unchanged'

$WsPartialProductBare = New-SyncRemoteBare -Name 'sync-remote-ws-partial-product'
$WsPartialAlphaBare = New-SyncRemoteBare -Name 'sync-remote-ws-partial-alpha'
$WsPartialBetaBare = New-SyncRemoteBare -Name 'sync-remote-ws-partial-beta'
$WsPartialDevkitBare = New-SyncRemoteBare -Name 'sync-remote-ws-partial-devkit'
Set-SyncRemoteUrl -RepositoryPath $WsPushFixture.Root -Name 'origin' -Url $WsPartialProductBare
Set-SyncRemoteUrl -RepositoryPath $WsPushFixture.Alpha -Name 'alpha-remote' -Url $WsPartialAlphaBare
Set-SyncRemoteUrl -RepositoryPath $WsPushFixture.Beta -Name 'beta-remote' -Url $WsPartialBetaBare
Set-SyncRemoteUrl -RepositoryPath $WsPushFixture.Repo -Name 'private' -Url $WsPartialDevkitBare
Set-SyncRemoteBareHook -Bare $WsPartialDevkitBare -RejectRef 'refs/devkit-sync/state' -Message 'metadata publication rejected'
$WsPartialPush = Invoke-DevKit -Arguments ($WsPushArgs + @('-Approve'))
$WsPartialSucceeded = @(
    ("alpha:alpha-remote:refs/heads/" + $WsPushBranch + "@" + $WsPushFixture.AlphaHead),
    ("beta:beta-remote:refs/heads/" + $WsPushBranch + "@" + $WsPushFixture.BetaHead),
    ("product:origin:refs/heads/" + $WsPushBranch + "@" + $WsPushFixture.ProductHead),
    ("devkit:private:refs/heads/" + $WsPushFixture.PrivateBranch + "@" + $WsPushFixture.PrivateHead)
)
Write-Check -Condition ($WsPartialPush.ExitCode -eq 4 -and $WsPartialPush.Output -match 'Push partial publication\.') -Message "metadata push failure reports partial publication: $($WsPartialPush.Output)"
Write-Check -Condition ($WsPartialPush.Output.Contains('Succeeded: ' + ($WsPartialSucceeded -join ', '))) -Message 'partial publication lists exactly the succeeded remote refs'
Write-Check -Condition ($WsPartialPush.Output.Contains('Failed: devkit:private:refs/devkit-sync/state@' + $WsPushCheckpoint) -and $WsPartialPush.Output.Contains('Not attempted: none')) -Message 'partial publication lists the failed metadata ref and no unattempted refs'
Write-Check -Condition ($WsPartialPush.Output.Contains('Remote updates cannot be rolled back by DevKit.') -and $WsPartialPush.Output.Contains('Recovery: inspect the listed remote refs') -and $WsPartialPush.Output.Contains('never force')) -Message 'partial publication reports non-rollback recovery steps'
Write-Check -Condition ((Get-SyncRemoteRef -Bare $WsPartialAlphaBare -Ref ('refs/heads/' + $WsPushBranch)) -eq $WsPushFixture.AlphaHead -and (Get-SyncRemoteRef -Bare $WsPartialBetaBare -Ref ('refs/heads/' + $WsPushBranch)) -eq $WsPushFixture.BetaHead -and (Get-SyncRemoteRef -Bare $WsPartialProductBare -Ref ('refs/heads/' + $WsPushBranch)) -eq $WsPushFixture.ProductHead -and (Get-SyncRemoteRef -Bare $WsPartialDevkitBare -Ref ('refs/heads/' + $WsPushFixture.PrivateBranch)) -eq $WsPushFixture.PrivateHead -and (Get-SyncRemoteRef -Bare $WsPartialDevkitBare -Ref 'refs/devkit-sync/state') -eq '') -Message 'partial publication publishes working branches but never metadata after a failure'
Write-Check -Condition ((Get-SyncCommitRef -RepositoryPath $WsPushFixture.Repo -Ref 'refs/devkit-sync/state') -eq $WsPushCheckpoint -and -not (Test-Path -LiteralPath (Join-Path $WsPushFixture.Repo 'sync/operation.lock'))) -Message 'partial publication leaves local metadata unchanged and releases the lock'
Remove-SyncRemoteBareHook -Bare $WsPartialDevkitBare
$WsRecoveryPush = Invoke-DevKit -Arguments ($WsPushArgs + @('-Approve'))
Write-Check -Condition ($WsRecoveryPush.ExitCode -eq 0 -and $WsRecoveryPush.Output -match 'Push completed\.' -and (Get-SyncRemoteRef -Bare $WsPartialDevkitBare -Ref 'refs/devkit-sync/state') -eq $WsPushCheckpoint) -Message "a new approved push publishes the remaining metadata ref after recovery: $($WsRecoveryPush.Output)"

$WsFirstProductBare = New-SyncRemoteBare -Name 'sync-remote-ws-first-product'
$WsFirstAlphaBare = New-SyncRemoteBare -Name 'sync-remote-ws-first-alpha'
$WsFirstBetaBare = New-SyncRemoteBare -Name 'sync-remote-ws-first-beta'
$WsFirstDevkitBare = New-SyncRemoteBare -Name 'sync-remote-ws-first-devkit'
Set-SyncRemoteUrl -RepositoryPath $WsPushFixture.Root -Name 'origin' -Url $WsFirstProductBare
Set-SyncRemoteUrl -RepositoryPath $WsPushFixture.Alpha -Name 'alpha-remote' -Url $WsFirstAlphaBare
Set-SyncRemoteUrl -RepositoryPath $WsPushFixture.Beta -Name 'beta-remote' -Url $WsFirstBetaBare
Set-SyncRemoteUrl -RepositoryPath $WsPushFixture.Repo -Name 'private' -Url $WsFirstDevkitBare
Set-SyncRemoteBareHook -Bare $WsFirstAlphaBare -RejectRef ('refs/heads/' + $WsPushBranch) -Message 'alpha branch rejected'
$WsFirstFail = Invoke-DevKit -Arguments ($WsPushArgs + @('-Approve'))
$WsFirstNotAttempted = @(
    ("beta:beta-remote:refs/heads/" + $WsPushBranch + "@" + $WsPushFixture.BetaHead),
    ("product:origin:refs/heads/" + $WsPushBranch + "@" + $WsPushFixture.ProductHead),
    ("devkit:private:refs/heads/" + $WsPushFixture.PrivateBranch + "@" + $WsPushFixture.PrivateHead),
    ("devkit:private:refs/devkit-sync/state@" + $WsPushCheckpoint)
)
Write-Check -Condition ($WsFirstFail.ExitCode -eq 4 -and $WsFirstFail.Output -match 'Push failed\.' -and $WsFirstFail.Output.Contains('Succeeded: none') -and $WsFirstFail.Output.Contains('Failed: alpha:alpha-remote:refs/heads/' + $WsPushBranch + '@' + $WsPushFixture.AlphaHead)) -Message "first-update failure reports push failed with the failing ref: $($WsFirstFail.Output)"
Write-Check -Condition ($WsFirstFail.Output.Contains('Not attempted: ' + ($WsFirstNotAttempted -join ', '))) -Message 'first-update failure lists every remaining ref as not attempted'
Write-Check -Condition ((Get-SyncRemoteRef -Bare $WsFirstAlphaBare -Ref ('refs/heads/' + $WsPushBranch)) -eq '' -and (Get-SyncRemoteRef -Bare $WsFirstBetaBare -Ref ('refs/heads/' + $WsPushBranch)) -eq '' -and (Get-SyncRemoteRef -Bare $WsFirstProductBare -Ref ('refs/heads/' + $WsPushBranch)) -eq '' -and (Get-SyncRemoteRef -Bare $WsFirstDevkitBare -Ref ('refs/heads/' + $WsPushFixture.PrivateBranch)) -eq '' -and (Get-SyncRemoteRef -Bare $WsFirstDevkitBare -Ref 'refs/devkit-sync/state') -eq '') -Message 'first-update failure publishes no remote refs'
Remove-SyncRemoteBareHook -Bare $WsFirstAlphaBare

Write-Host ''
Write-Host 'Test: remote preflight refuses dirty, in-progress, detached and pin drift' -ForegroundColor Cyan
$RemotePreflightFixture = New-SyncCommitFixture -Name 'sync-remote-preflight'
$RemotePreflightBare = New-SyncRemoteBare -Name 'sync-remote-preflight-bare'
Add-SyncRemote -RepositoryPath $RemotePreflightFixture.Root -Name 'origin' -Url $RemotePreflightBare
$RemotePreflightHead = Get-SyncCommitHead -RepositoryPath $RemotePreflightFixture.Root
$RemotePreflightPrivateHead = Get-SyncCommitHead -RepositoryPath $RemotePreflightFixture.Repo
$RemotePreflightCheckpoint = Get-SyncCommitRef -RepositoryPath $RemotePreflightFixture.Repo -Ref 'refs/devkit-sync/state'
$RemotePreflightFetchArgs = @('sync', '-Path', $RemotePreflightFixture.Root, '-SyncAction', 'fetch', '-Scope', 'product', '-Remote', 'origin', '-Approve')

Write-DevKitTextFile -Path $RemotePreflightFixture.ProductFile -Content ('dirty remote product' + [Environment]::NewLine)
$RemoteDirtyProduct = Invoke-DevKit -Arguments $RemotePreflightFetchArgs
Write-Check -Condition ($RemoteDirtyProduct.ExitCode -eq 4 -and $RemoteDirtyProduct.Output -match 'requires clean tracked worktrees') -Message "remote preflight refuses a dirty product worktree: $($RemoteDirtyProduct.Output)"
$null = Invoke-TestGit -RepositoryPath $RemotePreflightFixture.Root -Arguments @('checkout', '--', 'product-file.txt')
[System.IO.File]::AppendAllText($RemotePreflightFixture.PrivateFile, ('dirty remote private' + [Environment]::NewLine))
$RemoteDirtyPrivate = Invoke-DevKit -Arguments $RemotePreflightFetchArgs
Write-Check -Condition ($RemoteDirtyPrivate.ExitCode -eq 4 -and $RemoteDirtyPrivate.Output -match 'requires clean tracked worktrees') -Message "remote preflight refuses a dirty devkit worktree: $($RemoteDirtyPrivate.Output)"
$null = Invoke-TestGit -RepositoryPath $RemotePreflightFixture.Repo -Arguments @('checkout', '--', 'profile/AGENTS.md')

Write-DevKitTextFile -Path (Join-Path $RemotePreflightFixture.Root '.git/MERGE_HEAD') -Content ($RemotePreflightHead + [Environment]::NewLine)
$RemoteInProgressProduct = Invoke-DevKit -Arguments $RemotePreflightFetchArgs
Write-Check -Condition ($RemoteInProgressProduct.ExitCode -eq 4 -and $RemoteInProgressProduct.Output -match 'no merge, rebase, cherry-pick or revert in progress') -Message "remote preflight refuses an in-progress product operation: $($RemoteInProgressProduct.Output)"
Remove-Item -LiteralPath (Join-Path $RemotePreflightFixture.Root '.git/MERGE_HEAD') -Force
Write-DevKitTextFile -Path (Join-Path $RemotePreflightFixture.Repo '.git/CHERRY_PICK_HEAD') -Content ($RemotePreflightPrivateHead + [Environment]::NewLine)
$RemoteInProgressDevkit = Invoke-DevKit -Arguments $RemotePreflightFetchArgs
Write-Check -Condition ($RemoteInProgressDevkit.ExitCode -eq 4 -and $RemoteInProgressDevkit.Output -match 'no merge, rebase, cherry-pick or revert in progress') -Message "remote preflight refuses an in-progress devkit operation: $($RemoteInProgressDevkit.Output)"
Remove-Item -LiteralPath (Join-Path $RemotePreflightFixture.Repo '.git/CHERRY_PICK_HEAD') -Force

$null = Invoke-TestGit -RepositoryPath $RemotePreflightFixture.Root -Arguments @('checkout', '--detach', 'HEAD')
$RemoteDetached = Invoke-DevKit -Arguments $RemotePreflightFetchArgs
Write-Check -Condition ($RemoteDetached.ExitCode -eq 4 -and $RemoteDetached.Output -match 'requires attached Git branches and resolved HEADs') -Message "remote preflight refuses a detached HEAD: $($RemoteDetached.Output)"
$null = Invoke-TestGit -RepositoryPath $RemotePreflightFixture.Root -Arguments @('checkout', $RemotePreflightFixture.ProductBranch)
Write-Check -Condition ((Get-SyncCommitHead -RepositoryPath $RemotePreflightFixture.Root) -eq $RemotePreflightHead -and (Get-SyncCommitHead -RepositoryPath $RemotePreflightFixture.Repo) -eq $RemotePreflightPrivateHead -and (Get-SyncCommitRef -RepositoryPath $RemotePreflightFixture.Repo -Ref 'refs/devkit-sync/state') -eq $RemotePreflightCheckpoint -and [string]::IsNullOrWhiteSpace((Get-SyncRemoteTrackedStatus -RepositoryPath $RemotePreflightFixture.Root)) -and [string]::IsNullOrWhiteSpace((Get-SyncRemoteTrackedStatus -RepositoryPath $RemotePreflightFixture.Repo)) -and -not (Test-Path -LiteralPath (Join-Path $RemotePreflightFixture.Repo 'sync/operation.lock'))) -Message 'remote preflight refusals leave refs, metadata and worktrees unchanged with no lock'

$RemotePinFixture = New-SyncCommitSubmoduleFixture -Name 'sync-remote-pin'
$RemotePinBare = New-SyncRemoteBare -Name 'sync-remote-pin-bare'
Add-SyncRemote -RepositoryPath $RemotePinFixture.Root -Name 'origin' -Url $RemotePinBare
$RemotePinProductHead = Get-SyncCommitHead -RepositoryPath $RemotePinFixture.Root
$RemotePinChildHead = Get-SyncCommitHead -RepositoryPath $RemotePinFixture.Child
$RemotePinPrivateHead = Get-SyncCommitHead -RepositoryPath $RemotePinFixture.Repo
$RemotePinCheckpoint = Get-SyncCommitRef -RepositoryPath $RemotePinFixture.Repo -Ref 'refs/devkit-sync/state'
Write-DevKitTextFile -Path $RemotePinFixture.ChildFile -Content ('remote pin drift child' + [Environment]::NewLine)
$null = Invoke-TestGit -RepositoryPath $RemotePinFixture.Child -Arguments @('add', 'child.txt')
$RemotePinCommit = Invoke-TestGit -RepositoryPath $RemotePinFixture.Child -Arguments @('commit', '-m', 'Remote pin drift child')
if ($RemotePinCommit.ExitCode -ne 0) { throw "Remote pin drift child commit failed: $($RemotePinCommit.Output -join ' ')" }
$RemotePinDrift = Invoke-DevKit -Arguments @('sync', '-Path', $RemotePinFixture.Root, '-SyncAction', 'fetch', '-Scope', 'product', '-Remote', 'origin', '-Approve')
Write-Check -Condition ($RemotePinDrift.ExitCode -eq 4 -and $RemotePinDrift.Output -match 'existing submodule pin drift') -Message "remote preflight refuses existing submodule pin drift: $($RemotePinDrift.Output)"
Write-Check -Condition ((Get-SyncCommitHead -RepositoryPath $RemotePinFixture.Root) -eq $RemotePinProductHead -and (Get-SyncCommitHead -RepositoryPath $RemotePinFixture.Child) -ne $RemotePinChildHead -and (Get-SyncCommitHead -RepositoryPath $RemotePinFixture.Repo) -eq $RemotePinPrivateHead -and (Get-SyncCommitRef -RepositoryPath $RemotePinFixture.Repo -Ref 'refs/devkit-sync/state') -eq $RemotePinCheckpoint -and -not (Test-Path -LiteralPath (Join-Path $RemotePinFixture.Repo 'sync/operation.lock'))) -Message 'pin drift refusal leaves refs and metadata unchanged and writes no lock'

Write-Host ''
Write-Host 'Test: push preflight requires a paired checkpoint and an existing checkpoint' -ForegroundColor Cyan
$RemoteStateFixture = New-SyncCommitFixture -Name 'sync-remote-state'
$RemoteStateBare = New-SyncRemoteBare -Name 'sync-remote-state-bare'
Add-SyncRemote -RepositoryPath $RemoteStateFixture.Root -Name 'origin' -Url $RemoteStateBare
$RemoteStatePushArgs = @('sync', '-Path', $RemoteStateFixture.Root, '-SyncAction', 'push', '-Scope', 'product', '-Remote', 'origin', '-Branch', $RemoteStateFixture.ProductBranch)
Write-DevKitTextFile -Path $RemoteStateFixture.ProductFile -Content ('external push change' + [Environment]::NewLine)
$null = Invoke-TestGit -RepositoryPath $RemoteStateFixture.Root -Arguments @('add', '-A')
$RemoteStateCommit = Invoke-TestGit -RepositoryPath $RemoteStateFixture.Root -Arguments @('commit', '-m', 'External change for push preflight')
if ($RemoteStateCommit.ExitCode -ne 0) { throw "Remote state fixture commit failed: $($RemoteStateCommit.Output -join ' ')" }
$RemoteStateLocalHead = Get-SyncCommitHead -RepositoryPath $RemoteStateFixture.Root
$RemoteStateCheckpoint = Get-SyncCommitRef -RepositoryPath $RemoteStateFixture.Repo -Ref 'refs/devkit-sync/state'
$RemoteExternalPush = Invoke-DevKit -Arguments ($RemoteStatePushArgs + @('-Approve'))
Write-Check -Condition ($RemoteExternalPush.ExitCode -eq 4 -and $RemoteExternalPush.Output -match "requires workspace state paired; current state is 'external-change'") -Message "push refuses an external workspace change: $($RemoteExternalPush.Output)"
Write-Check -Condition ((Get-SyncRemoteRef -Bare $RemoteStateBare -Ref ('refs/heads/' + $RemoteStateFixture.ProductBranch)) -eq '' -and (Get-SyncCommitHead -RepositoryPath $RemoteStateFixture.Root) -eq $RemoteStateLocalHead -and (Get-SyncCommitRef -RepositoryPath $RemoteStateFixture.Repo -Ref 'refs/devkit-sync/state') -eq $RemoteStateCheckpoint) -Message 'external-change refusal publishes nothing and leaves local state unchanged'

$RemoteNoCheckpointFixture = New-SyncCommitFixture -Name 'sync-remote-no-checkpoint'
$RemoteNoCheckpointBare = New-SyncRemoteBare -Name 'sync-remote-no-checkpoint-bare'
Add-SyncRemote -RepositoryPath $RemoteNoCheckpointFixture.Root -Name 'origin' -Url $RemoteNoCheckpointBare
$RemoteNoCheckpointDelete = Invoke-TestGit -RepositoryPath $RemoteNoCheckpointFixture.Repo -Arguments @('update-ref', '-d', 'refs/devkit-sync/state')
if ($RemoteNoCheckpointDelete.ExitCode -ne 0) { throw "Could not remove metadata ref for fixture: $($RemoteNoCheckpointDelete.Output -join ' ')" }
$RemoteNoCheckpointPush = Invoke-DevKit -Arguments @('sync', '-Path', $RemoteNoCheckpointFixture.Root, '-SyncAction', 'push', '-Scope', 'product', '-Remote', 'origin', '-Branch', $RemoteNoCheckpointFixture.ProductBranch, '-Approve')
Write-Check -Condition ($RemoteNoCheckpointPush.ExitCode -eq 4 -and $RemoteNoCheckpointPush.Output -match 'requires an existing sync metadata checkpoint') -Message "push refuses a missing sync metadata checkpoint: $($RemoteNoCheckpointPush.Output)"
$RemoteNoCheckpointPull = Invoke-DevKit -Arguments @('sync', '-Path', $RemoteNoCheckpointFixture.Root, '-SyncAction', 'pull', '-Scope', 'product', '-Remote', 'origin', '-Branch', $RemoteNoCheckpointFixture.ProductBranch, '-Approve')
Write-Check -Condition ($RemoteNoCheckpointPull.ExitCode -eq 4 -and $RemoteNoCheckpointPull.Output -match 'requires an existing sync metadata checkpoint') -Message "pull refuses a missing sync metadata checkpoint: $($RemoteNoCheckpointPull.Output)"
$RemoteNoCheckpointFetch = Invoke-DevKit -Arguments @('sync', '-Path', $RemoteNoCheckpointFixture.Root, '-SyncAction', 'fetch', '-Scope', 'product', '-Remote', 'origin', '-Approve')
Write-Check -Condition ($RemoteNoCheckpointFetch.ExitCode -eq 0 -and $RemoteNoCheckpointFetch.Output -match 'Fetch completed\.' -and $RemoteNoCheckpointFetch.Output -match 'Metadata: unchanged') -Message "fetch works without a sync metadata checkpoint: $($RemoteNoCheckpointFetch.Output)"
