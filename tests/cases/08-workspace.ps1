# DevKit test suite: Workspace

    Write-Host 'Test: superproject' -ForegroundColor Cyan
    $SuperChild = Join-Path $TestRoot 'super-child-source'
    New-TestGitRepository -Path $SuperChild
    [System.IO.File]::WriteAllText((Join-Path $SuperChild 'README.md'), "# Super child`n")
    Invoke-TestGit -RepositoryPath $SuperChild -Arguments @('add', '.') | Out-Null
    Invoke-TestGit -RepositoryPath $SuperChild -Arguments @('-c', 'user.name=DevKit', '-c', 'user.email=devkit@example.invalid', 'commit', '-m', 'Initial child') | Out-Null
    if ($LASTEXITCODE -ne 0) {
        throw 'Could not create the superproject child commit.'
    }

    $Super = Join-Path $TestRoot 'super-project'
    New-TestGitRepository -Path $Super
    Invoke-TestGit -RepositoryPath $Super -Arguments @('-c', 'protocol.file.allow=always', 'submodule', 'add', $SuperChild, 'child') | Out-Null
    if ($LASTEXITCODE -ne 0) {
        throw 'Could not add the test submodule.'
    }
    Invoke-TestGit -RepositoryPath $Super -Arguments @('-c', 'user.name=DevKit', '-c', 'user.email=devkit@example.invalid', 'commit', '-m', 'Add test submodule') | Out-Null
    if ($LASTEXITCODE -ne 0) {
        throw 'Could not commit the test submodule.'
    }

    $SuperInit = Invoke-DevKit -Arguments @(
        'init', '-Path', $Super,
        '-ProjectId', 'super-project',
        '-ProjectName', 'Super Project',
        '-WorkspaceKind', 'superproject'
    )
    Write-Check -Condition ($SuperInit.ExitCode -eq 0) -Message "superproject init succeeds: $($SuperInit.Output)"
    Set-TestConfig -Path (Join-Path $Super '.devkit/config.json') -Mutate {
        param($Config)
        $Config.workspace.kind = 'superproject'
        $Config.repositories = @(
            [pscustomobject]@{ id = 'child'; path = 'child'; kind = 'submodule'; required = $true }
        )
    }
    $SuperProfileDir = Join-Path $Super '.devkit/profile/repos/child'
    New-Item -ItemType Directory -Path $SuperProfileDir -Force | Out-Null
    [System.IO.File]::WriteAllText((Join-Path $SuperProfileDir 'AGENTS.md'), "# Child profile`n`nRead the root AGENTS.md first.`n")

    $SuperSetup = Invoke-DevKit -Arguments @('setup', '-Path', $Super)
    Write-Check -Condition ($SuperSetup.ExitCode -eq 0) -Message "superproject setup succeeds: $($SuperSetup.Output)"
    $SuperValidate = Invoke-DevKit -Arguments @('validate', '-Path', $Super)
    Write-Check -Condition ($SuperValidate.ExitCode -eq 0) -Message "superproject validate succeeds: $($SuperValidate.Output)"
    Assert-Path -Path (Join-Path $Super 'child/AGENTS.md') -Label 'submodule AGENTS.md'
    Assert-Content -Path (Join-Path $Super 'child/AGENTS.md') -Pattern 'Child profile' -Label 'submodule profile content'
    $SuperChildExclude = Get-TestExcludeText -RepositoryPath (Join-Path $Super 'child')
    Write-Check -Condition ($SuperChildExclude -match [regex]::Escape('/AGENTS.md')) -Message 'submodule excludes its AGENTS.md'

    [System.IO.File]::WriteAllText((Join-Path $Super 'project-file.txt'), "superproject content`n")
    Invoke-TestGit -RepositoryPath $Super -Arguments @('add', 'project-file.txt') | Out-Null
    Invoke-TestGit -RepositoryPath $Super -Arguments @('-c', 'user.name=DevKit', '-c', 'user.email=devkit@example.invalid', 'commit', '-m', 'Add superproject file') | Out-Null
    if ($LASTEXITCODE -ne 0) {
        throw 'Could not commit the project file in the superproject.'
    }
    $SuperStatus = Get-TestGitStatus -RepositoryPath $Super
    Write-Check -Condition ([string]::IsNullOrWhiteSpace($SuperStatus)) -Message "superproject managed paths are not visible to git status: $SuperStatus"

    Write-Host ''
    Write-Host 'Test: force replacement backup' -ForegroundColor Cyan
    $BackupProject = Join-Path $TestRoot 'backup-project'
    New-Item -ItemType Directory -Path $BackupProject -Force | Out-Null
    $BackupInit = Invoke-DevKit -Arguments @('init', '-Path', $BackupProject, '-ProjectId', 'backup-project')
    Write-Check -Condition ($BackupInit.ExitCode -eq 0) -Message "backup fixture initializes: $($BackupInit.Output)"
    [System.IO.File]::WriteAllText((Join-Path $BackupProject 'AGENTS.md'), "user-owned content`n")
    $NoForce = Invoke-DevKit -Arguments @('setup', '-Path', $BackupProject)
    Write-Check -Condition ($NoForce.ExitCode -eq 4) -Message 'setup refuses to replace a regular file without -Force with exit code 4'
    Write-Check -Condition ($NoForce.Output -match 'Rerun with -Force') -Message 'setup explains the -Force requirement'

    $BackupRoot = Join-Path $BackupProject '.devkit/backups'
    $Forced = Invoke-DevKit -Arguments @('setup', '-Path', $BackupProject, '-Force')
    Write-Check -Condition ($Forced.ExitCode -eq 0) -Message "setup -Force succeeds: $($Forced.Output)"
    $BackupFiles = @(Get-ChildItem -LiteralPath $BackupRoot -Recurse -File -Filter 'AGENTS.md' -ErrorAction SilentlyContinue)
    Write-Check -Condition ($BackupFiles.Count -ge 1) -Message 'replaced file is backed up in .devkit/backups'
    if ($BackupFiles.Count -ge 1) {
        $BackupText = [System.IO.File]::ReadAllText($BackupFiles[0].FullName)
        Write-Check -Condition ($BackupText -match 'user-owned content') -Message 'backup contains the original content'
    }
    $ForcedValidate = Invoke-DevKit -Arguments @('validate', '-Path', $BackupProject)
    Write-Check -Condition ($ForcedValidate.ExitCode -eq 0) -Message 'validate passes after forced replacement'

    Write-Host ''
    Write-Host 'Test: invalid input' -ForegroundColor Cyan
    $Bad = Join-Path $TestRoot 'bad-project'
    New-Item -ItemType Directory -Path $Bad -Force | Out-Null
    $BadId = Invoke-DevKit -Arguments @('init', '-Path', $Bad, '-ProjectId', 'Bad_ID')
    Write-Check -Condition ($BadId.ExitCode -ne 0) -Message 'invalid project id is rejected'
    Write-Check -Condition ($BadId.Output -match 'invalid') -Message 'invalid project id explains the problem'

    $BadPrivate = Invoke-DevKit -Arguments @('init', '-Path', $Bad, '-ProjectId', 'bad-project', '-PrivateData', 'uploads')
    Write-Check -Condition ($BadPrivate.ExitCode -ne 0) -Message 'unknown private-data option is rejected'

    $BadConfigProject = Join-Path $TestRoot 'bad-config-project'
    New-Item -ItemType Directory -Path $BadConfigProject -Force | Out-Null
    $BadConfigInit = Invoke-DevKit -Arguments @('init', '-Path', $BadConfigProject, '-ProjectId', 'bad-config-project')
    Write-Check -Condition ($BadConfigInit.ExitCode -eq 0) -Message 'bad-config fixture initializes'
    Set-TestConfig -Path (Join-Path $BadConfigProject '.devkit/config.json') -Mutate {
        param($Config)
        $Config.repositories = @(
            [pscustomobject]@{ id = 'dup'; path = 'one'; kind = 'directory'; required = $false },
            [pscustomobject]@{ id = 'dup'; path = 'two'; kind = 'directory'; required = $false }
        )
    }
    $BadConfigValidate = Invoke-DevKit -Arguments @('validate', '-Path', $BadConfigProject)
    Write-Check -Condition ($BadConfigValidate.ExitCode -ne 0) -Message 'duplicate repository ids are rejected'
    Write-Check -Condition ($BadConfigValidate.Output -match 'duplicate repository id') -Message 'duplicate repository id explains the problem'

    Set-TestConfig -Path (Join-Path $BadConfigProject '.devkit/config.json') -Mutate {
        param($Config)
        $Config.repositories = @()
        $Config.folders = @(
            [pscustomobject]@{ id = 'one'; source = 'one'; target = 'same'; required = $false },
            [pscustomobject]@{ id = 'two'; source = 'two'; target = 'same'; required = $false }
        )
    }
    $BadFolderValidate = Invoke-DevKit -Arguments @('validate', '-Path', $BadConfigProject)
    Write-Check -Condition ($BadFolderValidate.ExitCode -ne 0) -Message 'duplicate folder targets are rejected'
    Write-Check -Condition ($BadFolderValidate.Output -match 'duplicate folder target') -Message 'duplicate folder target explains the problem'

    Set-TestConfig -Path (Join-Path $BadConfigProject '.devkit/config.json') -Mutate {
        param($Config)
        $Config.folders = @(
            [pscustomobject]@{ id = 'no-source'; target = 'docs'; required = $false }
        )
    }
    $NoSourceValidate = Invoke-DevKit -Arguments @('validate', '-Path', $BadConfigProject)
    Write-Check -Condition ($NoSourceValidate.ExitCode -ne 0) -Message 'link folder without source is rejected'
    Write-Check -Condition ($NoSourceValidate.Output -match 'missing source') -Message 'missing folder source explains the problem'

    Set-TestConfig -Path (Join-Path $BadConfigProject '.devkit/config.json') -Mutate {
        param($Config)
        $Config.folders = @(
            [pscustomobject]@{ id = 'no-target'; source = 'source'; required = $false }
        )
    }
    $NoTargetValidate = Invoke-DevKit -Arguments @('validate', '-Path', $BadConfigProject)
    Write-Check -Condition ($NoTargetValidate.ExitCode -ne 0) -Message 'folder without target is rejected'
    Write-Check -Condition ($NoTargetValidate.Output -match 'missing target') -Message 'missing folder target explains the problem'

    Set-TestConfig -Path (Join-Path $BadConfigProject '.devkit/config.json') -Mutate {
        param($Config)
        $Config.folders = @()
        $Config.maintainer.reportRemote = 'ftp://example.invalid/reports'
    }
    $BadRemoteValidate = Invoke-DevKit -Arguments @('validate', '-Path', $BadConfigProject)
    Write-Check -Condition ($BadRemoteValidate.ExitCode -ne 0) -Message 'non-HTTP reportRemote is rejected'
    Write-Check -Condition ($BadRemoteValidate.Output -match 'reportRemote must be an http') -Message 'reportRemote validation explains the problem'

    Write-Host ''
    Write-Host 'Test: doctor maintainer checks' -ForegroundColor Cyan
    Set-TestConfig -Path (Join-Path $Plain '.devkit/config.json') -Mutate {
        param($Config)
        $Config.maintainer.coreRepository = Join-Path $TestRoot 'missing-core'
        $Config.maintainer.reportTarget = Join-Path $TestRoot 'missing-inbox'
    }
    $MaintainerDoctor = Invoke-DevKit -Arguments @('doctor', '-Path', $Plain)
    Write-Check -Condition ($MaintainerDoctor.ExitCode -eq 0) -Message 'doctor passes with missing maintainer paths'
    Write-Check -Condition ($MaintainerDoctor.Output -match 'maintainer\.coreRepository points to a missing') -Message 'doctor warns about a missing core repository'
    Write-Check -Condition ($MaintainerDoctor.Output -match 'maintainer\.reportTarget points to a missing') -Message 'doctor warns about a missing report target'

    Write-Host ''
    Write-Host 'Test: doctor on an uninitialized folder' -ForegroundColor Cyan
    $Empty = Join-Path $TestRoot 'empty-project'
    New-Item -ItemType Directory -Path $Empty -Force | Out-Null
    $EmptyDoctor = Invoke-DevKit -Arguments @('doctor', '-Path', $Empty)
    Write-Check -Condition ($EmptyDoctor.ExitCode -eq 0) -Message 'doctor passes on an uninitialized folder'
    Write-Check -Condition ($EmptyDoctor.Output -match 'not initialized') -Message 'doctor reports an uninitialized project'

    Write-Host ''
    Write-Host 'Test: exit code mapping' -ForegroundColor Cyan
    $NoGitBin = Join-Path $TestRoot 'no-git-bin'
    New-Item -ItemType Directory -Path $NoGitBin -Force | Out-Null
    $SavedPath = $env:PATH
    $env:PATH = $NoGitBin
    try {
        $NoGitInit = Invoke-DevKit -Arguments @('init', '-Path', $TestRoot, '-ProjectId', 'no-git-probe')
        Write-Check -Condition ($NoGitInit.ExitCode -eq 5) -Message 'init without Git exits 5'
        Write-Check -Condition ($NoGitInit.Output -match 'Git was not found') -Message 'missing Git message is explicit'
    }
    finally {
        $env:PATH = $SavedPath
    }

    $Reinit = Invoke-DevKit -Arguments @('init', '-Path', $Plain)
    Write-Check -Condition ($Reinit.ExitCode -eq 4) -Message 'init refuses an existing config without -Force with exit code 4'
    Write-Check -Condition ($Reinit.Output -match 'already initialized') -Message 're-init refusal explains the -Force requirement'
    $UsageError = Invoke-DevKit -Arguments @('private', '-Path', $Plain, '-PrivateAction', 'collect')
    Write-Check -Condition ($UsageError.ExitCode -eq 1) -Message 'usage errors still exit 1'

    Write-Host ''
