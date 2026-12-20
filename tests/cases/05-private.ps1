# DevKit test suite: Private

    Write-Host 'Test: private data' -ForegroundColor Cyan
    $Private = Join-Path $TestRoot 'private-project'
    New-TestGitRepository -Path $Private
    $DatasetSource = Join-Path $TestRoot 'dataset-source'
    New-Item -ItemType Directory -Path $DatasetSource -Force | Out-Null
    [System.IO.File]::WriteAllText((Join-Path $DatasetSource 'rows.csv'), "id,value`n1,alpha`n")

    $PrivateInit = Invoke-DevKit -Arguments @(
        'init', '-Path', $Private,
        '-ProjectId', 'private-project',
        '-ProjectName', 'Private Project',
        '-WorkspaceKind', 'plain',
        '-PrivateData', 'docs,datasets,secrets'
    )
    Write-Check -Condition ($PrivateInit.ExitCode -eq 0) -Message "private init succeeds: $($PrivateInit.Output)"

    $DocsSource = Join-Path $Private '.devkit/private/docs'
    New-Item -ItemType Directory -Path $DocsSource -Force | Out-Null
    [System.IO.File]::WriteAllText((Join-Path $DocsSource 'guide.md'), "# Private guide`n")

    Set-TestConfig -Path (Join-Path $Private '.devkit/config.json') -Mutate {
        param($Config)
        $Config.privateData.docs.required = $true
        $Config.privateData.datasets = @(
            [pscustomobject]@{
                source   = $DatasetSource
                target   = '.devkit/mounts/research'
                access   = 'read'
                required = $true
            }
        )
        $Config.privateData.secrets = @('DEVKIT_TEST_SECRET')
    }

    $env:DEVKIT_TEST_SECRET = 'test-value'
    try {
        $PrivateSetup = Invoke-DevKit -Arguments @('setup', '-Path', $Private)
        Write-Check -Condition ($PrivateSetup.ExitCode -eq 0) -Message "private setup succeeds: $($PrivateSetup.Output)"
        $PrivateValidate = Invoke-DevKit -Arguments @('validate', '-Path', $Private)
        Write-Check -Condition ($PrivateValidate.ExitCode -eq 0) -Message "private validate succeeds: $($PrivateValidate.Output)"
        Write-Check -Condition ($PrivateValidate.Output -match 'Environment variable is set: DEVKIT_TEST_SECRET') -Message 'validate reports the secret name as set'
    }
    finally {
        Remove-Item Env:\DEVKIT_TEST_SECRET -ErrorAction SilentlyContinue
    }

    Assert-Path -Path (Join-Path $Private 'docs/private/guide.md') -Label 'private docs link'
    Assert-Path -Path (Join-Path $Private '.devkit/mounts/research/rows.csv') -Label 'dataset mount'
    Assert-Content -Path (Join-Path $Private '.devkit/generated/secrets.example.env') -Pattern 'DEVKIT_TEST_SECRET=' -Label 'secrets example lists names only'
    Assert-NoPath -Path (Join-Path $Private '.devkit/generated/secrets.example.env.test-value') -Label 'secret value is not written'

    $PrivateExclude = Get-TestExcludeText -RepositoryPath $Private
    Write-Check -Condition ($PrivateExclude -match [regex]::Escape('/docs/private')) -Message 'private docs target is excluded'
    Write-Check -Condition ($PrivateExclude -match [regex]::Escape('/.devkit/mounts/research')) -Message 'dataset target is excluded'
    [System.IO.File]::WriteAllText((Join-Path $Private 'project-file.txt'), "private project content`n")
    Invoke-TestGit -RepositoryPath $Private -Arguments @('add', 'project-file.txt') | Out-Null
    Invoke-TestGit -RepositoryPath $Private -Arguments @('-c', 'user.name=DevKit', '-c', 'user.email=devkit@example.invalid', 'commit', '-m', 'Add private project file') | Out-Null
    if ($LASTEXITCODE -ne 0) {
        throw 'Could not commit the project file in the private-data test repository.'
    }
    $PrivateStatus = Get-TestGitStatus -RepositoryPath $Private
    Write-Check -Condition ([string]::IsNullOrWhiteSpace($PrivateStatus)) -Message "private targets are not visible to git status: $PrivateStatus"

    $OpenCodeConfigPath = Join-Path $Private '.devkit/generated/tools/opencode/opencode.json'
    $OpenCodeConfig = [System.IO.File]::ReadAllText($OpenCodeConfigPath) | ConvertFrom-Json
    $PermissionText = $OpenCodeConfig.permissions | ConvertTo-Json -Depth 5
    Write-Check -Condition ($PermissionText -match 'docs/private/\*\*') -Message 'OpenCode denies edits under private docs'
    Write-Check -Condition ($PermissionText -match '\.devkit/mounts/research/\*\*') -Message 'OpenCode applies dataset access rules'

    Write-Host ''
    Write-Host 'Test: private data engine' -ForegroundColor Cyan
    $PrivateEngine = Join-Path $TestRoot 'private-engine-project'
    New-TestGitRepository -Path $PrivateEngine
    $PrivateEngineInit = Invoke-DevKit -Arguments @(
        'init', '-Path', $PrivateEngine,
        '-ProjectId', 'private-engine-project',
        '-ProjectName', 'Private Engine Project'
    )
    Write-Check -Condition ($PrivateEngineInit.ExitCode -eq 0) -Message "private engine init succeeds: $($PrivateEngineInit.Output)"
    $PrivateEngineSetup = Invoke-DevKit -Arguments @('setup', '-Path', $PrivateEngine)
    Write-Check -Condition ($PrivateEngineSetup.ExitCode -eq 0) -Message "private engine setup succeeds: $($PrivateEngineSetup.Output)"
    $PrivateEngineAddLock = Invoke-TestGit -RepositoryPath (Join-Path $PrivateEngine '.devkit') -Arguments @('add', 'skills/lock.json')
    $PrivateEngineCommitLock = Invoke-TestGit -RepositoryPath (Join-Path $PrivateEngine '.devkit') -Arguments @('commit', '-m', 'Record installed skills')
    Write-Check -Condition ($PrivateEngineAddLock.ExitCode -eq 0 -and $PrivateEngineCommitLock.ExitCode -eq 0) -Message 'skill lock is committed by the project owner after setup'

    New-Item -ItemType Directory -Path (Join-Path $PrivateEngine 'notes') -Force | Out-Null
    [System.IO.File]::WriteAllText((Join-Path $PrivateEngine 'notes/research.md'), "research body`n")

    [System.IO.File]::WriteAllText((Join-Path $PrivateEngine 'tracked.txt'), "tracked body`n")
    Invoke-TestGit -RepositoryPath $PrivateEngine -Arguments @('add', 'tracked.txt') | Out-Null
    Invoke-TestGit -RepositoryPath $PrivateEngine -Arguments @('-c', 'user.name=DevKit', '-c', 'user.email=devkit@example.invalid', 'commit', '-m', 'Add tracked file') | Out-Null
    $TrackedCollect = Invoke-DevKit -Arguments @(
        'private', '-Path', $PrivateEngine, '-PrivateAction', 'collect',
        '-PrivateSource', 'tracked.txt', '-Approve'
    )
    Write-Check -Condition ($TrackedCollect.ExitCode -eq 4) -Message 'tracked files are refused with exit code 4'
    Write-Check -Condition ($TrackedCollect.Output -match 'tracked file') -Message 'tracked refusal explains the problem'

    [System.IO.File]::WriteAllText((Join-Path $PrivateEngine '.env'), "TOKEN=1`n")
    $SecretCollect = Invoke-DevKit -Arguments @(
        'private', '-Path', $PrivateEngine, '-PrivateAction', 'collect',
        '-PrivateSource', '.env', '-Approve'
    )
    Write-Check -Condition ($SecretCollect.ExitCode -eq 4) -Message 'secret file names are refused with exit code 4'
    Write-Check -Condition ($SecretCollect.Output -match 'environment files are secrets') -Message 'secret refusal explains the problem'
    Remove-Item -LiteralPath (Join-Path $PrivateEngine '.env') -Force

    $OutsidePrivate = Join-Path $TestRoot 'outside-private.txt'
    [System.IO.File]::WriteAllText($OutsidePrivate, "outside data`n")
    $OutsideCollect = Invoke-DevKit -Arguments @(
        'private', '-Path', $PrivateEngine, '-PrivateAction', 'collect',
        '-PrivateSource', $OutsidePrivate, '-Approve'
    )
    Write-Check -Condition ($OutsideCollect.ExitCode -eq 4) -Message 'sources outside the project are refused with exit code 4'
    Write-Check -Condition ($OutsideCollect.Output -match 'must be inside the project') -Message 'outside refusal explains the problem'

    $GitMetadataCollect = Invoke-DevKit -Arguments @(
        'private', '-Path', $PrivateEngine, '-PrivateAction', 'collect',
        '-PrivateSource', '.git', '-Approve'
    )
    Write-Check -Condition ($GitMetadataCollect.ExitCode -eq 4) -Message 'Git metadata is refused with exit code 4'
    Write-Check -Condition ($GitMetadataCollect.Output -match 'Git metadata') -Message 'Git metadata refusal explains the problem'

    $WholeProjectCollect = Invoke-DevKit -Arguments @(
        'private', '-Path', $PrivateEngine, '-PrivateAction', 'collect',
        '-PrivateSource', '.', '-Approve'
    )
    Write-Check -Condition ($WholeProjectCollect.ExitCode -eq 4) -Message 'collecting the whole project is refused with exit code 4'
    Write-Check -Condition ($WholeProjectCollect.Output -match 'whole project') -Message 'whole-project refusal explains the problem'

    $EscapeCollect = Invoke-DevKit -Arguments @(
        'private', '-Path', $PrivateEngine, '-PrivateAction', 'collect',
        '-PrivateSource', 'notes/research.md', '-PrivateDestination', '../escape.md', '-Approve'
    )
    Write-Check -Condition ($EscapeCollect.ExitCode -eq 4) -Message 'a destination escape is refused with exit code 4'
    Write-Check -Condition ($EscapeCollect.Output -match 'devkit/private') -Message 'destination escape explains the problem'

    $CollectWaiting = Invoke-DevKit -Arguments @(
        'private', '-Path', $PrivateEngine, '-PrivateAction', 'collect',
        '-PrivateSource', 'notes/research.md'
    )
    Write-Check -Condition ($CollectWaiting.ExitCode -eq 3) -Message 'private collect waits for the commit approval'
    $CollectedCopy = Join-Path $PrivateEngine '.devkit/private/collected/research.md'
    Assert-Path -Path $CollectedCopy -Label 'staged private copy'
    Assert-Path -Path (Join-Path $PrivateEngine 'notes/research.md') -Label 'private source before approval'

    $Collect = Invoke-DevKit -Arguments @(
        'private', '-Path', $PrivateEngine, '-PrivateAction', 'collect',
        '-PrivateSource', 'notes/research.md', '-Approve'
    )
    Write-Check -Condition ($Collect.ExitCode -eq 0) -Message "private collect succeeds: $($Collect.Output)"
    $ManifestPath = Join-Path $PrivateEngine '.devkit/private/manifest.json'
    Assert-Path -Path $ManifestPath -Label 'private manifest'
    Assert-Path -Path (Join-Path $PrivateEngine 'notes/research.md') -Label 'private source after collection'
    $CollectedSourceItem = Get-Item -LiteralPath (Join-Path $PrivateEngine 'notes/research.md') -Force
    Write-Check -Condition ([bool]($CollectedSourceItem.Attributes -band [System.IO.FileAttributes]::ReparsePoint)) -Message 'private source is a link after collection'
    $Manifest = [System.IO.File]::ReadAllText($ManifestPath) | ConvertFrom-Json
    $ManifestEntries = @($Manifest.entries)
    Write-Check -Condition ($ManifestEntries.Count -eq 1) -Message 'manifest records one private entry'
    $PrivateEntry = $ManifestEntries[0]
    Write-Check -Condition ($PrivateEntry.source -eq 'notes/research.md') -Message 'manifest records the source path'
    Write-Check -Condition ($PrivateEntry.destination -eq '.devkit/private/collected/research.md') -Message 'manifest records the destination path'
    Write-Check -Condition ($PrivateEntry.sha256 -match '^[0-9a-f]{64}$') -Message 'manifest records a SHA-256 hash'
    Write-Check -Condition ($PrivateEntry.status -eq 'linked') -Message 'manifest records the linked status'
    Write-Check -Condition ($PrivateEntry.kind -eq 'file' -and $PrivateEntry.linkType -eq 'file') -Message 'manifest records file link semantics'
    $SourceHash = (Get-FileHash -LiteralPath (Join-Path $PrivateEngine 'notes/research.md') -Algorithm SHA256).Hash.ToLowerInvariant()
    Write-Check -Condition ($PrivateEntry.sha256 -eq $SourceHash) -Message 'manifest hash matches the source'
    $PrivateEngineExclude = Get-TestExcludeText -RepositoryPath $PrivateEngine
    Write-Check -Condition ($PrivateEngineExclude -match [regex]::Escape('/notes/research.md')) -Message 'collected source is excluded locally'
    $TrackedCopy = Invoke-TestGit -RepositoryPath (Join-Path $PrivateEngine '.devkit') -Arguments @('ls-files', '--', 'private/collected/research.md', 'private/manifest.json')
    Write-Check -Condition ($TrackedCopy.ExitCode -eq 0 -and @($TrackedCopy.Output).Count -eq 2) -Message 'private copy and manifest are committed'
    $PrivateEngineStatus = Get-TestGitStatus -RepositoryPath (Join-Path $PrivateEngine '.devkit')
    Write-Check -Condition ([string]::IsNullOrWhiteSpace($PrivateEngineStatus)) -Message "private engine repository is clean: $PrivateEngineStatus"

    $PrivateVerify = Invoke-DevKit -Arguments @('private', '-Path', $PrivateEngine, '-PrivateAction', 'verify')
    Write-Check -Condition ($PrivateVerify.ExitCode -eq 0) -Message "private verify succeeds: $($PrivateVerify.Output)"
    Write-Check -Condition ($PrivateVerify.Output -match 'verified') -Message 'private verify reports success'
    $PrivateVerifyOne = Invoke-DevKit -Arguments @('private', '-Path', $PrivateEngine, '-PrivateAction', 'verify', '-PrivateId', $PrivateEntry.id)
    Write-Check -Condition ($PrivateVerifyOne.ExitCode -eq 0) -Message 'private verify accepts one entry id'
    $PrivateList = Invoke-DevKit -Arguments @('private', '-Path', $PrivateEngine, '-PrivateAction', 'list')
    Write-Check -Condition ($PrivateList.ExitCode -eq 0 -and $PrivateList.Output -match $PrivateEntry.id) -Message 'private list shows the entry'
    $PrivateValidate = Invoke-DevKit -Arguments @('validate', '-Path', $PrivateEngine)
    Write-Check -Condition ($PrivateValidate.ExitCode -eq 0) -Message "validate accepts the private manifest: $($PrivateValidate.Output)"
    Write-Check -Condition ($PrivateValidate.Output -match 'Private data manifest') -Message 'validate reports the private manifest'

    $ManifestText = [System.IO.File]::ReadAllText($ManifestPath)
    $TamperedManifest = $ManifestText | ConvertFrom-Json
    @($TamperedManifest.entries)[0].sha256 = 'abc'
    [System.IO.File]::WriteAllText($ManifestPath, ($TamperedManifest | ConvertTo-Json -Depth 10))
    $TamperedValidate = Invoke-DevKit -Arguments @('validate', '-Path', $PrivateEngine)
    Write-Check -Condition ($TamperedValidate.ExitCode -ne 0) -Message 'validate rejects a bad private hash'
    Write-Check -Condition ($TamperedValidate.Output -match 'invalid SHA-256') -Message 'bad private hash explains the problem'
    [System.IO.File]::WriteAllText($ManifestPath, $ManifestText)

    $PruneWaiting = Invoke-DevKit -Arguments @('private', '-Path', $PrivateEngine, '-PrivateAction', 'prune', '-PrivateId', $PrivateEntry.id)
    Write-Check -Condition ($PruneWaiting.ExitCode -eq 3) -Message 'private prune requires approval with exit code 3'
    Write-Check -Condition ($PruneWaiting.Output -match 'Rerun with -Approve') -Message 'prune approval message is explicit'
    Assert-Path -Path (Join-Path $PrivateEngine 'notes/research.md') -Label 'private source after denied prune'

    $TrackedPruneSource = Invoke-TestGit -RepositoryPath $PrivateEngine -Arguments @('add', '-f', 'notes/research.md')
    Write-Check -Condition ($TrackedPruneSource.ExitCode -eq 0) -Message "prune fixture stages the source link: $($TrackedPruneSource.Output)"
    $TrackedPrune = Invoke-DevKit -Arguments @('private', '-Path', $PrivateEngine, '-PrivateAction', 'prune', '-PrivateId', $PrivateEntry.id, '-Approve')
    Write-Check -Condition ($TrackedPrune.ExitCode -eq 4) -Message 'prune refuses a tracked source link with exit code 4'
    Write-Check -Condition ($TrackedPrune.Output -match 'tracked') -Message 'tracked prune refusal explains the problem'
    $UntrackPruneSource = Invoke-TestGit -RepositoryPath $PrivateEngine -Arguments @('reset', '--', 'notes/research.md')
    Write-Check -Condition ($UntrackPruneSource.ExitCode -eq 0) -Message 'prune fixture unstages the source link'

    $Prune = Invoke-DevKit -Arguments @('private', '-Path', $PrivateEngine, '-PrivateAction', 'prune', '-PrivateId', $PrivateEntry.id, '-Approve')
    Write-Check -Condition ($Prune.ExitCode -eq 0) -Message "private prune succeeds: $($Prune.Output)"
    Assert-NoPath -Path (Join-Path $PrivateEngine 'notes/research.md') -Label 'private source after prune'
    Assert-Path -Path $CollectedCopy -Label 'private copy after prune'
    $VerifyPruned = Invoke-DevKit -Arguments @('private', '-Path', $PrivateEngine, '-PrivateAction', 'verify')
    Write-Check -Condition ($VerifyPruned.ExitCode -eq 0) -Message 'private verify accepts a pruned entry'

    $RestoreWaiting = Invoke-DevKit -Arguments @('private', '-Path', $PrivateEngine, '-PrivateAction', 'restore', '-PrivateId', $PrivateEntry.id)
    Write-Check -Condition ($RestoreWaiting.ExitCode -eq 3) -Message 'private restore requires approval with exit code 3'
    Assert-NoPath -Path (Join-Path $PrivateEngine 'notes/research.md') -Label 'private source after denied restore'

    $Restore = Invoke-DevKit -Arguments @('private', '-Path', $PrivateEngine, '-PrivateAction', 'restore', '-PrivateId', $PrivateEntry.id, '-Approve')
    Write-Check -Condition ($Restore.ExitCode -eq 0) -Message "private restore succeeds: $($Restore.Output)"
    Assert-Path -Path (Join-Path $PrivateEngine 'notes/research.md') -Label 'private source after restore'
    $RestoredSourceItem = Get-Item -LiteralPath (Join-Path $PrivateEngine 'notes/research.md') -Force
    Write-Check -Condition (-not [bool]($RestoredSourceItem.Attributes -band [System.IO.FileAttributes]::ReparsePoint)) -Message 'restored source is a real copy'
    Assert-Content -Path (Join-Path $PrivateEngine 'notes/research.md') -Pattern 'research body' -Label 'restored source content is intact'
    Assert-Path -Path $CollectedCopy -Label 'private copy after restore'
    $VerifyRestored = Invoke-DevKit -Arguments @('private', '-Path', $PrivateEngine, '-PrivateAction', 'verify')
    Write-Check -Condition ($VerifyRestored.ExitCode -eq 0) -Message 'private verify accepts a restored entry'
    $ListRestored = Invoke-DevKit -Arguments @('private', '-Path', $PrivateEngine, '-PrivateAction', 'list')
    Write-Check -Condition ($ListRestored.Output -match 'restored') -Message 'private list shows the restored status'

    Write-Host ''
    Write-Host 'Test: private directory link' -ForegroundColor Cyan
    $PrivateDirProject = Join-Path $TestRoot 'private-directory-project'
    New-TestGitRepository -Path $PrivateDirProject
    $PrivateDirInit = Invoke-DevKit -Arguments @(
        'init', '-Path', $PrivateDirProject,
        '-ProjectId', 'private-directory-project',
        '-ProjectName', 'Private Directory Project'
    )
    Write-Check -Condition ($PrivateDirInit.ExitCode -eq 0) -Message "private directory init succeeds: $($PrivateDirInit.Output)"
    $PrivateDirDataset = Join-Path $PrivateDirProject 'datasets/raw'
    New-Item -ItemType Directory -Path $PrivateDirDataset -Force | Out-Null
    [System.IO.File]::WriteAllText((Join-Path $PrivateDirDataset 'a.txt'), "alpha`n")
    [System.IO.File]::WriteAllText((Join-Path $PrivateDirDataset 'b.txt'), "beta`n")
    New-Item -ItemType Directory -Path (Join-Path $PrivateDirDataset 'empty') -Force | Out-Null

    $DirCollect = Invoke-DevKit -Arguments @(
        'private', '-Path', $PrivateDirProject, '-PrivateAction', 'collect',
        '-PrivateSource', 'datasets/raw', '-PrivateDestination', 'datasets/raw', '-Approve'
    )
    Write-Check -Condition ($DirCollect.ExitCode -eq 0) -Message "directory collect succeeds: $($DirCollect.Output)"
    $DirStore = Join-Path $PrivateDirProject '.devkit/private/datasets/raw'
    Assert-Path -Path (Join-Path $DirStore 'a.txt') -Label 'directory store file a'
    Assert-Path -Path (Join-Path $DirStore 'b.txt') -Label 'directory store file b'
    Assert-Path -Path (Join-Path $DirStore 'empty') -Label 'directory store keeps an empty subdirectory'
    $DirSourceItem = Get-Item -LiteralPath $PrivateDirDataset -Force
    Write-Check -Condition ([bool]($DirSourceItem.Attributes -band [System.IO.FileAttributes]::ReparsePoint)) -Message 'directory source is one entry link'
    $DirManifest = [System.IO.File]::ReadAllText((Join-Path $PrivateDirProject '.devkit/private/manifest.json')) | ConvertFrom-Json
    $DirEntry = @($DirManifest.entries)[0]
    Write-Check -Condition ($DirEntry.kind -eq 'directory' -and $DirEntry.linkType -eq 'entry-folder') -Message 'manifest records entry-folder semantics'
    Write-Check -Condition ($DirEntry.status -eq 'linked') -Message 'directory entry is linked'
    $DirExclude = Get-TestExcludeText -RepositoryPath $PrivateDirProject
    Write-Check -Condition ($DirExclude -match [regex]::Escape('/datasets/raw')) -Message 'directory source is excluded locally'

    [System.IO.File]::WriteAllText((Join-Path $PrivateDirDataset 'c.txt'), "gamma`n")
    Assert-Path -Path (Join-Path $DirStore 'c.txt') -Label 'new file is visible through the directory link'
    Remove-Item -LiteralPath (Join-Path $PrivateDirDataset 'c.txt') -Force

    $DirVerify = Invoke-DevKit -Arguments @('private', '-Path', $PrivateDirProject, '-PrivateAction', 'verify')
    Write-Check -Condition ($DirVerify.ExitCode -eq 0) -Message "directory verify succeeds: $($DirVerify.Output)"
    $DirPrune = Invoke-DevKit -Arguments @('private', '-Path', $PrivateDirProject, '-PrivateAction', 'prune', '-PrivateId', $DirEntry.id, '-Approve')
    Write-Check -Condition ($DirPrune.ExitCode -eq 0) -Message "directory prune succeeds: $($DirPrune.Output)"
    Assert-NoPath -Path $PrivateDirDataset -Label 'directory source after prune'
    Assert-Path -Path (Join-Path $DirStore 'a.txt') -Label 'directory store after prune'
    $DirRestore = Invoke-DevKit -Arguments @('private', '-Path', $PrivateDirProject, '-PrivateAction', 'restore', '-PrivateId', $DirEntry.id, '-Approve')
    Write-Check -Condition ($DirRestore.ExitCode -eq 0) -Message "directory restore succeeds: $($DirRestore.Output)"
    Assert-Content -Path (Join-Path $PrivateDirDataset 'a.txt') -Pattern 'alpha' -Label 'directory restore keeps content'
    $DirRestoredItem = Get-Item -LiteralPath $PrivateDirDataset -Force
    Write-Check -Condition (-not [bool]($DirRestoredItem.Attributes -band [System.IO.FileAttributes]::ReparsePoint)) -Message 'restored directory is a real copy'
    Assert-Path -Path (Join-Path $PrivateDirDataset 'empty') -Label 'directory restore keeps an empty subdirectory'
    Assert-Path -Path (Join-Path $DirStore 'b.txt') -Label 'directory store after restore'

    Write-Host ''
    Write-Host 'Test: private legacy manifest' -ForegroundColor Cyan
    $PrivateLegacy = Join-Path $TestRoot 'private-legacy-project'
    New-TestGitRepository -Path $PrivateLegacy
    $PrivateLegacyInit = Invoke-DevKit -Arguments @(
        'init', '-Path', $PrivateLegacy,
        '-ProjectId', 'private-legacy-project',
        '-ProjectName', 'Private Legacy Project'
    )
    Write-Check -Condition ($PrivateLegacyInit.ExitCode -eq 0) -Message "private legacy init succeeds: $($PrivateLegacyInit.Output)"
    $LegacySource = Join-Path $PrivateLegacy 'legacy.txt'
    $LegacyStore = Join-Path $PrivateLegacy '.devkit/private/collected/legacy.txt'
    $LegacyManifestPath = Join-Path $PrivateLegacy '.devkit/private/manifest.json'
    New-Item -ItemType Directory -Path (Split-Path -Parent $LegacyStore) -Force | Out-Null
    [System.IO.File]::WriteAllText($LegacySource, "legacy body`n")
    Copy-Item -LiteralPath $LegacySource -Destination $LegacyStore
    $LegacyHash = (Get-FileHash -LiteralPath $LegacySource -Algorithm SHA256).Hash.ToLowerInvariant()
    $LegacyPayload = [ordered]@{
        schema  = 1
        entries = @([ordered]@{
            id          = 'legacy000001'
            source      = 'legacy.txt'
            destination = '.devkit/private/collected/legacy.txt'
            sha256      = $LegacyHash
            size        = (Get-Item -LiteralPath $LegacySource -Force).Length
            collectedAt = (Get-Date).ToUniversalTime().ToString('o')
            status      = 'collected'
            prunedAt    = ''
            restoredAt  = ''
        })
    }
    [System.IO.File]::WriteAllText($LegacyManifestPath, (($LegacyPayload | ConvertTo-Json -Depth 10) + [Environment]::NewLine))
    $LegacyAdd = Invoke-TestGit -RepositoryPath (Join-Path $PrivateLegacy '.devkit') -Arguments @('add', '--', 'private/collected/legacy.txt', 'private/manifest.json')
    Write-Check -Condition ($LegacyAdd.ExitCode -eq 0) -Message 'legacy fixture stages the store and manifest'
    $LegacyCommit = Invoke-TestGit -RepositoryPath (Join-Path $PrivateLegacy '.devkit') -Arguments @('-c', 'user.name=DevKit Tests', '-c', 'user.email=devkit@example.invalid', 'commit', '-m', 'Legacy fixture')
    Write-Check -Condition ($LegacyCommit.ExitCode -eq 0) -Message 'legacy fixture commits the store and manifest'
    $LegacyVerify = Invoke-DevKit -Arguments @('private', '-Path', $PrivateLegacy, '-PrivateAction', 'verify')
    Write-Check -Condition ($LegacyVerify.ExitCode -eq 0) -Message "legacy verify accepts the collected entry: $($LegacyVerify.Output)"
    $LegacyOriginal = [System.IO.File]::ReadAllText($LegacySource)
    [System.IO.File]::WriteAllText($LegacySource, "changed body`n")
    $LegacyChangedPrune = Invoke-DevKit -Arguments @('private', '-Path', $PrivateLegacy, '-PrivateAction', 'prune', '-PrivateId', 'legacy000001', '-Approve')
    Write-Check -Condition ($LegacyChangedPrune.ExitCode -eq 4) -Message 'prune refuses a changed source with exit code 4'
    Write-Check -Condition ($LegacyChangedPrune.Output -match 'changed after collection') -Message 'changed-source refusal explains the problem'
    [System.IO.File]::WriteAllText($LegacySource, $LegacyOriginal)
    $LegacyPrune = Invoke-DevKit -Arguments @('private', '-Path', $PrivateLegacy, '-PrivateAction', 'prune', '-PrivateId', 'legacy000001', '-Approve')
    Write-Check -Condition ($LegacyPrune.ExitCode -eq 0) -Message "legacy prune deletes the source: $($LegacyPrune.Output)"
    Assert-NoPath -Path $LegacySource -Label 'legacy source after prune'
    Assert-Path -Path $LegacyStore -Label 'legacy store after prune'
    $LegacyManifest = [System.IO.File]::ReadAllText($LegacyManifestPath) | ConvertFrom-Json
    $LegacyEntry = @($LegacyManifest.entries)[0]
    Write-Check -Condition ($LegacyManifest.schema -eq 1) -Message 'legacy manifest keeps schema 1'
    Write-Check -Condition ($LegacyEntry.status -eq 'pruned') -Message 'legacy prune records the pruned status'
    $LegacyRestore = Invoke-DevKit -Arguments @('private', '-Path', $PrivateLegacy, '-PrivateAction', 'restore', '-PrivateId', 'legacy000001', '-Approve')
    Write-Check -Condition ($LegacyRestore.ExitCode -eq 0) -Message "legacy restore copies the source back: $($LegacyRestore.Output)"
    Assert-Content -Path $LegacySource -Pattern 'legacy body' -Label 'legacy restore keeps content'
    $LegacyRestoredItem = Get-Item -LiteralPath $LegacySource -Force
    Write-Check -Condition (-not [bool]($LegacyRestoredItem.Attributes -band [System.IO.FileAttributes]::ReparsePoint)) -Message 'legacy restore is a real copy'
    Assert-Path -Path $LegacyStore -Label 'legacy store after restore'

    Write-Host ''
    Write-Host 'Test: private data caps' -ForegroundColor Cyan
    $PrivateCaps = Join-Path $TestRoot 'private-caps-project'
    New-TestGitRepository -Path $PrivateCaps
    $PrivateCapsInit = Invoke-DevKit -Arguments @(
        'init', '-Path', $PrivateCaps,
        '-ProjectId', 'private-caps-project',
        '-ProjectName', 'Private Caps Project'
    )
    Write-Check -Condition ($PrivateCapsInit.ExitCode -eq 0) -Message "private caps init succeeds: $($PrivateCapsInit.Output)"
    $CapsBig = Join-Path $PrivateCaps 'big.bin'
    [System.IO.File]::WriteAllBytes($CapsBig, [byte[]]::new(20))
    $CapsFileError = ''
    try {
        Invoke-DevKitPrivateCollect -ProjectRoot $PrivateCaps -Source 'big.bin' -MaxFileBytes 10 -MaxTotalBytes 100 -Approve | Out-Null
    }
    catch {
        $CapsFileError = $_.Exception.Message
    }
    Write-Check -Condition ($CapsFileError -match 'per file') -Message 'per-file cap is enforced'
    Write-Check -Condition ($CapsFileError -match 'datasets mount') -Message 'per-file cap points to a datasets mount'
    Write-Check -Condition (Test-Path -LiteralPath $CapsBig -PathType Leaf) -Message 'capped source is untouched'

    $CapsTwo = Join-Path $PrivateCaps 'two'
    New-Item -ItemType Directory -Path $CapsTwo -Force | Out-Null
    [System.IO.File]::WriteAllText((Join-Path $CapsTwo 'a.txt'), '12345678')
    [System.IO.File]::WriteAllText((Join-Path $CapsTwo 'b.txt'), '12345678')
    $CapsTotalError = ''
    try {
        Invoke-DevKitPrivateCollect -ProjectRoot $PrivateCaps -Source 'two' -MaxFileBytes 100 -MaxTotalBytes 10 -Approve | Out-Null
    }
    catch {
        $CapsTotalError = $_.Exception.Message
    }
    Write-Check -Condition ($CapsTotalError -match 'across 2 files') -Message 'total cap is enforced across files'
    $CapsForced = $false
    try {
        Invoke-DevKitPrivateCollect -ProjectRoot $PrivateCaps -Source 'two' -MaxFileBytes 1 -MaxTotalBytes 1 -Force -Approve | Out-Null
        $CapsForced = $true
    }
    catch {
        Write-Host "  forced collect failed: $($_.Exception.Message)" -ForegroundColor Red
    }
    Write-Check -Condition $CapsForced -Message 'force bypasses both caps'

    Write-Host ''
    Write-Host 'Test: private data rollback' -ForegroundColor Cyan
    $PrivateRollback = Join-Path $TestRoot 'private-rollback-project'
    New-TestGitRepository -Path $PrivateRollback
    $PrivateRollbackInit = Invoke-DevKit -Arguments @(
        'init', '-Path', $PrivateRollback,
        '-ProjectId', 'private-rollback-project',
        '-ProjectName', 'Private Rollback Project'
    )
    Write-Check -Condition ($PrivateRollbackInit.ExitCode -eq 0) -Message "private rollback init succeeds: $($PrivateRollbackInit.Output)"
    $RollbackSource = Join-Path $PrivateRollback 'rollback.txt'
    [System.IO.File]::WriteAllText($RollbackSource, "rollback body`n")
    $RollbackError = ''
    $RollbackModule = Get-Module DevKit
    & $RollbackModule { function script:Set-DevKitLink { throw 'forced link failure' } }
    try {
        Invoke-DevKitPrivateCollect -ProjectRoot $PrivateRollback -Source 'rollback.txt' -Approve | Out-Null
    }
    catch {
        $RollbackError = $_.Exception.Message
    }
    finally {
        Import-Module (Join-Path $DevKitRoot 'src/DevKit.psd1') -Force
    }
    Write-Check -Condition ($RollbackError -match 'forced link failure') -Message 'link failure is reported'
    Assert-Content -Path $RollbackSource -Pattern 'rollback body' -Label 'rollback restores the source file'
    Assert-NoPath -Path (Join-Path $PrivateRollback '.devkit/private/collected/rollback.txt') -Label 'rollback removes the store copy'
    $RollbackManifest = Read-DevKitPrivateManifest -ProjectRoot $PrivateRollback
    Write-Check -Condition (@($RollbackManifest.entries).Count -eq 0) -Message 'rollback leaves no collected manifest entries'

    Write-Host ''
    Write-Host 'Test: unified private inventory' -ForegroundColor Cyan
    $InventoryProject = Join-Path $TestRoot 'inventory-project'
    New-TestGitRepository -Path $InventoryProject
    $InventoryDataset = Join-Path $TestRoot 'inventory-dataset-source'
    Write-DevKitTextFile -Path (Join-Path $InventoryDataset 'rows.csv') -Content ("id,value`n1,alpha`n")
    $InventoryInit = Invoke-DevKit -Arguments @(
        'init', '-Path', $InventoryProject,
        '-ProjectId', 'inventory-project',
        '-PrivateData', 'docs,datasets'
    )
    Write-Check -Condition ($InventoryInit.ExitCode -eq 0) -Message 'inventory fixture initializes'
    $InitialManifest = Read-DevKitPrivateManifest -ProjectRoot $InventoryProject
    Write-Check -Condition ($InitialManifest.schema -eq 3) -Message 'init creates schema 3 inventory manifest'
    Write-Check -Condition ($null -ne $InitialManifest.inventory) -Message 'init creates an empty unified inventory'
    $InitialTrackedManifest = Invoke-TestGit -RepositoryPath (Join-Path $InventoryProject '.devkit') -Arguments @('ls-files', '--', 'private/manifest.json')
    Write-Check -Condition ($InitialTrackedManifest.Output.Count -eq 1) -Message 'initial DevKit commit tracks the inventory manifest'

    Write-DevKitTextFile -Path (Join-Path $InventoryProject '.devkit/private/docs/guide.md') -Content ('# Private guide' + [Environment]::NewLine)
    Set-TestConfig -Path (Join-Path $InventoryProject '.devkit/config.json') -Mutate {
        param($Config)
        $Config.privateData.datasets = @(
            [pscustomobject]@{
                source   = $InventoryDataset
                target   = '.devkit/mounts/research'
                access   = 'read'
                required = $true
            }
        )
    }
    $null = Invoke-TestGit -RepositoryPath (Join-Path $InventoryProject '.devkit') -Arguments @('add', 'private/docs/guide.md', 'config.json')
    $null = Invoke-TestGit -RepositoryPath (Join-Path $InventoryProject '.devkit') -Arguments @('-c', 'user.name=DevKit', '-c', 'user.email=devkit@example.invalid', 'commit', '-m', 'Add inventory fixture inputs')

    $InventoryDocs = @('ROADMAP.md', '_PLAN.md', 'DECISIONS.md', 'IMPLEMENTATION_GUIDE.md', 'ARCHITECTURE_CHECKLIST.md', 'TASK_LIFECYCLE.md', 'TESTING.md')
    foreach ($Name in $InventoryDocs) {
        Write-DevKitTextFile -Path (Join-Path $InventoryProject "docs/$Name") -Content ("# $Name fixture`n")
    }
    Write-DevKitTextFile -Path (Join-Path $InventoryProject 'plan/notes.md') -Content ('# Development notes' + [Environment]::NewLine)
    $InventorySetup = Invoke-DevKit -Arguments @('setup', '-Path', $InventoryProject)
    Write-Check -Condition ($InventorySetup.ExitCode -eq 0) -Message "inventory setup succeeds: $($InventorySetup.Output)"
    $null = Invoke-TestGit -RepositoryPath (Join-Path $InventoryProject '.devkit') -Arguments @('add', 'skills/lock.json')
    $null = Invoke-TestGit -RepositoryPath (Join-Path $InventoryProject '.devkit') -Arguments @('-c', 'user.name=DevKit', '-c', 'user.email=devkit@example.invalid', 'commit', '-m', 'Record inventory skill lock')
    Write-DevKitTextFile -Path (Join-Path $InventoryProject '.devkit/profile/tools/opencode/local.json') -Content ('{"local":true}' + [Environment]::NewLine)
    Write-DevKitTextFile -Path (Join-Path $InventoryProject 'notes/research.md') -Content ('inventory collected body' + [Environment]::NewLine)
    $InventoryCollect = Invoke-DevKit -Arguments @(
        'private', '-Path', $InventoryProject, '-PrivateAction', 'collect',
        '-PrivateSource', 'notes/research.md', '-Approve'
    )
    Write-Check -Condition ($InventoryCollect.ExitCode -eq 0) -Message "inventory collect succeeds: $($InventoryCollect.Output)"
    $null = Add-DevKitGitExcludeEntries -RepositoryPath $InventoryProject -Entries @(
        '/docs/ROADMAP.md',
        '/docs/_PLAN.md',
        '/docs/DECISIONS.md',
        '/docs/IMPLEMENTATION_GUIDE.md',
        '/docs/ARCHITECTURE_CHECKLIST.md',
        '/plan/notes.md'
    )
    Write-DevKitTextFile -Path (Join-Path $InventoryProject '.devkit/sync/operation.lock') -Content ''
    $InventoryScan = Invoke-DevKit -Arguments @('inventory', '-Path', $InventoryProject, '-InventoryAction', 'scan')
    Write-Check -Condition ($InventoryScan.ExitCode -eq 0) -Message "inventory scan succeeds: $($InventoryScan.Output)"
    $InventorySelfEntry = @((Read-DevKitPrivateManifest -ProjectRoot $InventoryProject).inventory | Where-Object { $_.path -eq '.devkit/private/manifest.json' }) | Select-Object -First 1
    Write-Check -Condition ($null -ne $InventorySelfEntry -and [long]$InventorySelfEntry.size -eq 0) -Message 'inventory manifest uses a volatile self-size'
    $InventorySyncEntries = @((Read-DevKitPrivateManifest -ProjectRoot $InventoryProject).inventory | Where-Object { $_.path -like '.devkit/sync/*' })
    Write-Check -Condition ($InventorySyncEntries.Count -eq 0) -Message 'transient sync operation files stay out of the durable inventory'

    $InventoryList = Invoke-DevKit -Arguments @('inventory', '-Path', $InventoryProject, '-InventoryAction', 'list')
    Write-Check -Condition ($InventoryList.ExitCode -eq 0) -Message 'inventory list succeeds'
    Write-Check -Condition ($InventoryList.Output -match 'docs/ROADMAP\.md') -Message 'inventory includes private development docs'
    Write-Check -Condition ($InventoryList.Output -match 'docs/_PLAN\.md') -Message 'inventory includes docs-manager working plan'
    Write-Check -Condition ($InventoryList.Output -match 'docs/DECISIONS\.md') -Message 'inventory includes decisions'
    Write-Check -Condition ($InventoryList.Output -match 'docs/IMPLEMENTATION_GUIDE\.md') -Message 'inventory includes implementation guide'
    Write-Check -Condition ($InventoryList.Output -match 'docs/ARCHITECTURE_CHECKLIST\.md') -Message 'inventory includes architecture checklist'
    Write-Check -Condition ($InventoryList.Output -match 'plan/notes\.md') -Message 'inventory includes plan directory content'
    Write-Check -Condition ($InventoryList.Output -match 'profile/tools/opencode/local\.json') -Message 'inventory includes local-only tool config'
    Write-Check -Condition ($InventoryList.Output -match 'mount.*\.devkit/mounts/research|\.devkit/mounts/research') -Message 'inventory includes the dataset mount entry'
    Write-Check -Condition ($InventoryList.Output -match 'notes/research\.md') -Message 'inventory includes collected source link'
    Write-Check -Condition ($InventoryList.Output -match 'collected/research\.md') -Message 'inventory includes collected storage'
    Write-Check -Condition ($InventoryList.Output -notmatch 'TASK_LIFECYCLE\.md') -Message 'technical TASK_LIFECYCLE spec is not treated as a task note'
    Write-Check -Condition ($InventoryList.Output -notmatch 'TESTING\.md') -Message 'public testing doc is not automatically private'
    Write-Check -Condition ($InventoryList.Output -notmatch 'rows\.csv') -Message 'external dataset contents are not enumerated'

    $InventoryStatus = Invoke-DevKit -Arguments @('inventory', '-Path', $InventoryProject, '-InventoryAction', 'status')
    Write-Check -Condition ($InventoryStatus.ExitCode -eq 0) -Message 'inventory status succeeds after scan'
    Write-Check -Condition ($InventoryStatus.Output -match 'matches the live state') -Message 'inventory status confirms live state after scan'
    $InventoryVerify = Invoke-DevKit -Arguments @('inventory', '-Path', $InventoryProject, '-InventoryAction', 'verify')
    Write-Check -Condition ($InventoryVerify.ExitCode -eq 0) -Message "inventory verify succeeds: $($InventoryVerify.Output)"

    $InventoryManifestPath = Join-Path $InventoryProject '.devkit/private/manifest.json'
    $MigratedManifest = Read-DevKitPrivateManifest -ProjectRoot $InventoryProject
    $MigratedManifest.schema = 2
    $MigratedManifest.inventory = @()
    Write-DevKitPrivateManifest -ProjectRoot $InventoryProject -Manifest $MigratedManifest
    $MigrationScan = Invoke-DevKit -Arguments @('inventory', '-Path', $InventoryProject, '-InventoryAction', 'scan')
    Write-Check -Condition ($MigrationScan.ExitCode -eq 0) -Message 'inventory scan migrates schema 2 to schema 3'
    $MigratedResult = Read-DevKitPrivateManifest -ProjectRoot $InventoryProject
    Write-Check -Condition ($MigratedResult.schema -eq 3) -Message 'migration writes schema 3'
    Write-Check -Condition (@($MigratedResult.entries).Count -eq 1) -Message 'migration preserves collected lifecycle entries'
    Write-Check -Condition (@($MigratedResult.inventory | Where-Object { $_.id -like '*:source' }).Count -eq 1) -Message 'migration records collected source link metadata'

    Write-DevKitTextFile -Path (Join-Path $InventoryProject 'todo.md') -Content ('# Private task' + [Environment]::NewLine)
    $null = Invoke-TestGit -RepositoryPath $InventoryProject -Arguments @('add', 'todo.md')
    $null = Invoke-TestGit -RepositoryPath $InventoryProject -Arguments @('-c', 'user.name=DevKit', '-c', 'user.email=devkit@example.invalid', 'commit', '-m', 'Track private task publicly')
    $ViolationScan = Invoke-DevKit -Arguments @('inventory', '-Path', $InventoryProject, '-InventoryAction', 'scan')
    Write-Check -Condition ($ViolationScan.ExitCode -eq 0) -Message 'inventory scan records a product-tracking violation'
    $ViolationStatus = Invoke-DevKit -Arguments @('inventory', '-Path', $InventoryProject, '-InventoryAction', 'status')
    Write-Check -Condition ($ViolationStatus.Output -match 'product-tracking-violation') -Message 'inventory status detects product-tracked private data'
    Write-Check -Condition ($ViolationStatus.Output -match 'todo\.md') -Message 'inventory matches lowercase development filename'
    $ViolationVerify = Invoke-DevKit -Arguments @('inventory', '-Path', $InventoryProject, '-InventoryAction', 'verify')
    Write-Check -Condition ($ViolationVerify.ExitCode -eq 2) -Message 'inventory verify fails for product-tracked private data'

    [System.IO.File]::AppendAllText((Join-Path $InventoryProject 'docs/ROADMAP.md'), "more private roadmap`n")
    $DriftStatus = Invoke-DevKit -Arguments @('inventory', '-Path', $InventoryProject, '-InventoryAction', 'status')
    Write-Check -Condition ($DriftStatus.Output -match 'hash-drift') -Message 'inventory status detects content hash drift'
    $DriftVerify = Invoke-DevKit -Arguments @('inventory', '-Path', $InventoryProject, '-InventoryAction', 'verify')
    Write-Check -Condition ($DriftVerify.ExitCode -eq 2) -Message 'inventory verify fails for content drift'

    Write-Host ''
    Write-Host 'Test: inventory registration' -ForegroundColor Cyan
    $RegistrationProject = Join-Path $TestRoot 'inventory-registration-project'
    New-TestGitRepository -Path $RegistrationProject
    $RegistrationInit = Invoke-DevKit -Arguments @('init', '-Path', $RegistrationProject, '-ProjectId', 'inventory-registration-project')
    Write-Check -Condition ($RegistrationInit.ExitCode -eq 0) -Message 'registration fixture initializes'
    $RegistrationSetup = Invoke-DevKit -Arguments @('setup', '-Path', $RegistrationProject)
    Write-Check -Condition ($RegistrationSetup.ExitCode -eq 0) -Message 'registration setup succeeds'
    $null = Invoke-TestGit -RepositoryPath (Join-Path $RegistrationProject '.devkit') -Arguments @('add', 'skills/lock.json')
    $null = Invoke-TestGit -RepositoryPath (Join-Path $RegistrationProject '.devkit') -Arguments @('-c', 'user.name=DevKit', '-c', 'user.email=devkit@example.invalid', 'commit', '-m', 'Record registration skill lock')

    Write-DevKitTextFile -Path (Join-Path $RegistrationProject 'notes/custom.md') -Content ('# Custom private note' + [Environment]::NewLine)
    $RegisterExcluded = Invoke-DevKit -Arguments @('inventory', '-Path', $RegistrationProject, '-InventoryAction', 'register', '-InventoryPath', 'notes/custom.md', '-InventoryTracking', 'product-excluded')
    Write-Check -Condition ($RegisterExcluded.ExitCode -eq 0) -Message "register product-excluded succeeds: $($RegisterExcluded.Output)"
    $RegistrationExclude = Get-TestExcludeText -RepositoryPath $RegistrationProject
    Write-Check -Condition ($RegistrationExclude -match [regex]::Escape('/notes/custom.md')) -Message 'registration adds the product-local exclude'

    Write-DevKitTextFile -Path (Join-Path $RegistrationProject '.devkit/local/scratch.md') -Content ('# Local scratch' + [Environment]::NewLine)
    $RegisterIgnored = Invoke-DevKit -Arguments @('inventory', '-Path', $RegistrationProject, '-InventoryAction', 'register', '-InventoryPath', '.devkit/local/scratch.md', '-InventoryTracking', 'devkit-ignored')
    Write-Check -Condition ($RegisterIgnored.ExitCode -eq 0) -Message "register devkit-ignored succeeds: $($RegisterIgnored.Output)"
    $RegistrationIgnore = [System.IO.File]::ReadAllText((Join-Path $RegistrationProject '.devkit/.gitignore'))
    Write-Check -Condition ($RegistrationIgnore -match '(?m)^/local/scratch\.md\r?$') -Message 'registration adds the custom DevKit ignore rule'

    Write-DevKitTextFile -Path (Join-Path $RegistrationProject '.devkit/private/custom-source.md') -Content ('# Private source' + [Environment]::NewLine)
    $RegisterTracked = Invoke-DevKit -Arguments @('inventory', '-Path', $RegistrationProject, '-InventoryAction', 'register', '-InventoryPath', '.devkit/private/custom-source.md', '-InventoryTracking', 'devkit-tracked')
    Write-Check -Condition ($RegisterTracked.ExitCode -eq 0) -Message "register devkit-tracked succeeds: $($RegisterTracked.Output)"
    $BeforeCommitList = Invoke-DevKit -Arguments @('inventory', '-Path', $RegistrationProject, '-InventoryAction', 'list')
    Write-Check -Condition ($BeforeCommitList.Output -match 'unclassified.*custom-source\.md') -Message 'devkit-tracked registration waits for the private commit'
    $null = Invoke-TestGit -RepositoryPath (Join-Path $RegistrationProject '.devkit') -Arguments @('add', 'private/custom-source.md', 'private/manifest.json', '.gitignore')
    $null = Invoke-TestGit -RepositoryPath (Join-Path $RegistrationProject '.devkit') -Arguments @('-c', 'user.name=DevKit', '-c', 'user.email=devkit@example.invalid', 'commit', '-m', 'Register private source')
    $RegisteredSourceScan = Invoke-DevKit -Arguments @('inventory', '-Path', $RegistrationProject, '-InventoryAction', 'scan')
    Write-Check -Condition ($RegisteredSourceScan.ExitCode -eq 0) -Message 'registered source scan succeeds after commit'
    $RegisteredSourceList = Invoke-DevKit -Arguments @('inventory', '-Path', $RegistrationProject, '-InventoryAction', 'list')
    Write-Check -Condition ($RegisteredSourceList.Output -match 'devkit-tracked.*custom-source\.md') -Message 'committed registration becomes devkit-tracked'

    $RegistrationDataset = Join-Path $TestRoot 'registration-dataset'
    New-Item -ItemType Directory -Path $RegistrationDataset -Force | Out-Null
    Write-DevKitTextFile -Path (Join-Path $RegistrationDataset 'rows.csv') -Content ("id,value`n1,alpha`n")
    $null = New-DevKitDirectoryLink -LinkPath (Join-Path $RegistrationProject '.devkit/mounts/external') -TargetPath $RegistrationDataset
    $RegisterExternal = Invoke-DevKit -Arguments @('inventory', '-Path', $RegistrationProject, '-InventoryAction', 'register', '-InventoryPath', '.devkit/mounts/external', '-InventoryTracking', 'external-link')
    Write-Check -Condition ($RegisterExternal.ExitCode -eq 0) -Message "register external-link succeeds: $($RegisterExternal.Output)"
    $ExternalList = Invoke-DevKit -Arguments @('inventory', '-Path', $RegistrationProject, '-InventoryAction', 'list')
    Write-Check -Condition ($ExternalList.Output -match 'external-link.*\.devkit/mounts/external') -Message 'external-link registration persists after reconciliation'
    Write-Check -Condition ($ExternalList.Output -notmatch 'rows\.csv') -Message 'external-link registration does not enumerate target contents'
    $RegistrationVerify = Invoke-DevKit -Arguments @('inventory', '-Path', $RegistrationProject, '-InventoryAction', 'verify')
    Write-Check -Condition ($RegistrationVerify.ExitCode -eq 0) -Message "inventory verify passes after registration: $($RegistrationVerify.Output)"

    Write-DevKitTextFile -Path (Join-Path $RegistrationProject '.env') -Content ('TOKEN=example' + [Environment]::NewLine)
    $RegisterSecret = Invoke-DevKit -Arguments @('inventory', '-Path', $RegistrationProject, '-InventoryAction', 'register', '-InventoryPath', '.env', '-InventoryTracking', 'product-excluded')
    Write-Check -Condition ($RegisterSecret.ExitCode -eq 4) -Message 'registration refuses secret files'
    Write-Check -Condition ($RegisterSecret.Output -match 'environment files are secrets') -Message 'secret registration error explains the refusal'

    Write-DevKitTextFile -Path (Join-Path $RegistrationProject 'notes/tracked.md') -Content ('# Already tracked' + [Environment]::NewLine)
    $null = Invoke-TestGit -RepositoryPath $RegistrationProject -Arguments @('add', 'notes/tracked.md')
    $null = Invoke-TestGit -RepositoryPath $RegistrationProject -Arguments @('-c', 'user.name=DevKit', '-c', 'user.email=devkit@example.invalid', 'commit', '-m', 'Track registration candidate')
    $RegisterTrackedViolation = Invoke-DevKit -Arguments @('inventory', '-Path', $RegistrationProject, '-InventoryAction', 'register', '-InventoryPath', 'notes/tracked.md', '-InventoryTracking', 'product-excluded')
    Write-Check -Condition ($RegisterTrackedViolation.ExitCode -eq 4) -Message 'registration refuses a product-tracked candidate'
    Write-Check -Condition ($RegisterTrackedViolation.Output -match 'Untrack it first') -Message 'tracked registration error explains the owner action'

    Write-DevKitTextFile -Path (Join-Path $RegistrationProject 'notes/outside.md') -Content ('# Outside devkit' + [Environment]::NewLine)
    $RegisterOutside = Invoke-DevKit -Arguments @('inventory', '-Path', $RegistrationProject, '-InventoryAction', 'register', '-InventoryPath', 'notes/outside.md', '-InventoryTracking', 'devkit-tracked')
    Write-Check -Condition ($RegisterOutside.ExitCode -eq 4) -Message 'devkit-tracked registration refuses a path outside .devkit'
    $RegisterAlreadyTracked = Invoke-DevKit -Arguments @('inventory', '-Path', $RegistrationProject, '-InventoryAction', 'register', '-InventoryPath', '.devkit/private/custom-source.md', '-InventoryTracking', 'devkit-ignored')
    Write-Check -Condition ($RegisterAlreadyTracked.ExitCode -eq 4) -Message 'devkit-ignored registration refuses an already tracked file'
    $RegisterEscape = Invoke-DevKit -Arguments @('inventory', '-Path', $RegistrationProject, '-InventoryAction', 'register', '-InventoryPath', '../outside.md', '-InventoryTracking', 'product-excluded')
    Write-Check -Condition ($RegisterEscape.ExitCode -eq 4) -Message 'registration refuses path traversal'

    Write-Host ''
