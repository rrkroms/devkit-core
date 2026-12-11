# DevKit test suite: Folders

    Write-Host 'Test: managed folders' -ForegroundColor Cyan
    $FolderProject = Join-Path $TestRoot 'folder-project'
    New-TestGitRepository -Path $FolderProject
    $FolderSource = Join-Path $TestRoot 'folder-source'
    New-Item -ItemType Directory -Path $FolderSource -Force | Out-Null
    [System.IO.File]::WriteAllText((Join-Path $FolderSource 'guide.md'), "# Folder guide`n")

    $FolderInit = Invoke-DevKit -Arguments @(
        'init', '-Path', $FolderProject,
        '-ProjectId', 'folder-project',
        '-ProjectName', 'Folder Project',
        '-WorkspaceKind', 'plain'
    )
    Write-Check -Condition ($FolderInit.ExitCode -eq 0) -Message "folder fixture initializes: $($FolderInit.Output)"

    Set-TestConfig -Path (Join-Path $FolderProject '.devkit/config.json') -Mutate {
        param($Config)
        $Config.folders = @(
            [pscustomobject]@{
                id       = 'docs'
                source   = $FolderSource
                target   = 'docs'
                exclude  = $true
                required = $true
            }
        )
    }

    $FolderSetup = Invoke-DevKit -Arguments @('setup', '-Path', $FolderProject)
    Write-Check -Condition ($FolderSetup.ExitCode -eq 0) -Message "folder setup succeeds: $($FolderSetup.Output)"
    Assert-Path -Path (Join-Path $FolderProject 'docs/guide.md') -Label 'folder link resolves'
    Assert-Content -Path (Join-Path $FolderProject 'docs/guide.md') -Pattern 'Folder guide' -Label 'folder link content'

    $FutureFile = Join-Path $FolderProject 'docs/future/new.md'
    New-Item -ItemType Directory -Path (Split-Path -Parent $FutureFile) -Force | Out-Null
    [System.IO.File]::WriteAllText($FutureFile, "future content`n")
    Assert-Path -Path (Join-Path $FolderSource 'future/new.md') -Label 'new subfolder is visible in the source'

    $FolderSetupAgain = Invoke-DevKit -Arguments @('setup', '-Path', $FolderProject)
    Write-Check -Condition ($FolderSetupAgain.ExitCode -eq 0) -Message 'folder setup is idempotent'
    Assert-Path -Path (Join-Path $FolderSource 'future/new.md') -Label 'new content survives setup'

    $FolderValidate = Invoke-DevKit -Arguments @('validate', '-Path', $FolderProject)
    Write-Check -Condition ($FolderValidate.ExitCode -eq 0) -Message "folder validate succeeds: $($FolderValidate.Output)"

    $FolderExclude = Get-TestExcludeText -RepositoryPath $FolderProject
    Write-Check -Condition ($FolderExclude -match [regex]::Escape('/docs')) -Message 'folder target is excluded'
    [System.IO.File]::WriteAllText((Join-Path $FolderProject 'project-file.txt'), "folder project content`n")
    Invoke-TestGit -RepositoryPath $FolderProject -Arguments @('add', 'project-file.txt') | Out-Null
    Invoke-TestGit -RepositoryPath $FolderProject -Arguments @('-c', 'user.name=DevKit', '-c', 'user.email=devkit@example.invalid', 'commit', '-m', 'Add folder project file') | Out-Null
    if ($LASTEXITCODE -ne 0) {
        throw 'Could not commit the project file in the folder test repository.'
    }
    $FolderStatus = Get-TestGitStatus -RepositoryPath $FolderProject
    Write-Check -Condition ([string]::IsNullOrWhiteSpace($FolderStatus)) -Message "folder target is not visible to git status: $FolderStatus"

    Set-TestConfig -Path (Join-Path $FolderProject '.devkit/config.json') -Mutate {
        param($Config)
        $Config.folders = @(
            [pscustomobject]@{
                id       = 'docs'
                source   = (Join-Path $TestRoot 'missing-folder-source')
                target   = 'docs'
                exclude  = $true
                required = $false
            }
        )
    }
    $OptionalFolderSetup = Invoke-DevKit -Arguments @('setup', '-Path', $FolderProject)
    Write-Check -Condition ($OptionalFolderSetup.ExitCode -eq 0) -Message 'optional missing folder source only warns'
    Write-Check -Condition ($OptionalFolderSetup.Output -match 'Folder ''docs'' source is missing') -Message 'optional missing folder warning names the folder'

    Set-TestConfig -Path (Join-Path $FolderProject '.devkit/config.json') -Mutate {
        param($Config)
        $Config.folders = @(
            [pscustomobject]@{
                id       = 'escape'
                source   = $FolderSource
                target   = '../outside-folder'
                exclude  = $true
                required = $true
            }
        )
    }
    $OutsideFolderSetup = Invoke-DevKit -Arguments @('setup', '-Path', $FolderProject)
    Write-Check -Condition ($OutsideFolderSetup.ExitCode -ne 0) -Message 'folder target outside the workspace is rejected'
    Write-Check -Condition ($OutsideFolderSetup.Output -match 'outside the workspace root') -Message 'outside folder target explains the problem'

    Set-TestConfig -Path (Join-Path $FolderProject '.devkit/config.json') -Mutate {
        param($Config)
        $Config.folders = @(
            [pscustomobject]@{
                id       = 'git-metadata'
                source   = $FolderSource
                target   = 'api/.git/hooks'
                exclude  = $true
                required = $true
            }
        )
    }
    $GitMetadataFolderSetup = Invoke-DevKit -Arguments @('setup', '-Path', $FolderProject)
    Write-Check -Condition ($GitMetadataFolderSetup.ExitCode -ne 0) -Message 'folder target inside .git is rejected'
    Write-Check -Condition ($GitMetadataFolderSetup.Output -match 'Git metadata directory') -Message 'git metadata target explains the problem'

    $Uploads = Join-Path $FolderProject 'uploads'
    New-Item -ItemType Directory -Path $Uploads -Force | Out-Null
    [System.IO.File]::WriteAllText((Join-Path $Uploads 'incoming.txt'), "upload content`n")
    Set-TestConfig -Path (Join-Path $FolderProject '.devkit/config.json') -Mutate {
        param($Config)
        $Config.folders = @(
            [pscustomobject]@{
                id       = 'uploads'
                mode     = 'manage'
                target   = 'uploads'
                exclude  = $true
                required = $true
            }
        )
    }
    $ManageSetup = Invoke-DevKit -Arguments @('setup', '-Path', $FolderProject)
    Write-Check -Condition ($ManageSetup.ExitCode -eq 0) -Message "manage folder setup succeeds: $($ManageSetup.Output)"
    $UploadsItem = Get-Item -LiteralPath $Uploads -Force
    Write-Check -Condition (-not ($UploadsItem.Attributes -band [System.IO.FileAttributes]::ReparsePoint)) -Message 'manage mode does not create a link'
    $ManageExclude = Get-TestExcludeText -RepositoryPath $FolderProject
    Write-Check -Condition ($ManageExclude -match [regex]::Escape('/uploads')) -Message 'managed folder target is excluded'
    $ManageValidate = Invoke-DevKit -Arguments @('validate', '-Path', $FolderProject)
    Write-Check -Condition ($ManageValidate.ExitCode -eq 0) -Message "manage folder validate succeeds: $($ManageValidate.Output)"

    Set-TestConfig -Path (Join-Path $FolderProject '.devkit/config.json') -Mutate {
        param($Config)
        $Config.folders = @(
            [pscustomobject]@{
                id       = 'uploads'
                mode     = 'manage'
                target   = 'missing-managed-folder'
                exclude  = $true
                required = $true
            }
        )
    }
    $ManageMissing = Invoke-DevKit -Arguments @('setup', '-Path', $FolderProject)
    Write-Check -Condition ($ManageMissing.ExitCode -ne 0) -Message 'required managed folder target must exist'
    Write-Check -Condition ($ManageMissing.Output -match 'target is missing') -Message 'missing managed target explains the problem'

    $TrackedUploads = Join-Path $FolderProject 'tracked-uploads'
    New-Item -ItemType Directory -Path $TrackedUploads -Force | Out-Null
    [System.IO.File]::WriteAllText((Join-Path $TrackedUploads 'tracked.txt'), "tracked content`n")
    Invoke-TestGit -RepositoryPath $FolderProject -Arguments @('add', 'tracked-uploads') | Out-Null
    Invoke-TestGit -RepositoryPath $FolderProject -Arguments @('-c', 'user.name=DevKit', '-c', 'user.email=devkit@example.invalid', 'commit', '-m', 'Track an upload folder') | Out-Null
    if ($LASTEXITCODE -ne 0) {
        throw 'Could not commit the tracked upload folder.'
    }
    Set-TestConfig -Path (Join-Path $FolderProject '.devkit/config.json') -Mutate {
        param($Config)
        $Config.folders = @(
            [pscustomobject]@{
                id       = 'tracked-uploads'
                mode     = 'manage'
                target   = 'tracked-uploads'
                exclude  = $true
                required = $true
            }
        )
    }
    $TrackedManage = Invoke-DevKit -Arguments @('setup', '-Path', $FolderProject)
    Write-Check -Condition ($TrackedManage.ExitCode -eq 4) -Message 'manage mode refuses a tracked target with exit code 4'
    Write-Check -Condition ($TrackedManage.Output -match 'Refusing to replace tracked path') -Message 'tracked managed target explains the refusal'

    Set-TestConfig -Path (Join-Path $FolderProject '.devkit/config.json') -Mutate {
        param($Config)
        $Config.folders = @(
            [pscustomobject]@{
                id       = 'uploads'
                mode     = 'manage'
                source   = $FolderSource
                target   = 'uploads'
                required = $true
            }
        )
    }
    $ManageWithSource = Invoke-DevKit -Arguments @('validate', '-Path', $FolderProject)
    Write-Check -Condition ($ManageWithSource.ExitCode -ne 0) -Message 'manage mode rejects source'
    Write-Check -Condition ($ManageWithSource.Output -match 'must not define source') -Message 'manage source error explains the rule'

    Set-TestConfig -Path (Join-Path $FolderProject '.devkit/config.json') -Mutate {
        param($Config)
        $Config.folders = @(
            [pscustomobject]@{
                id       = 'docs'
                mode     = 'copy'
                source   = $FolderSource
                target   = 'docs'
                required = $true
            }
        )
    }
    $BadMode = Invoke-DevKit -Arguments @('validate', '-Path', $FolderProject)
    Write-Check -Condition ($BadMode.ExitCode -ne 0) -Message 'unsupported folder mode is rejected'
    Write-Check -Condition ($BadMode.Output -match 'invalid mode') -Message 'invalid folder mode explains the problem'

    Set-TestConfig -Path (Join-Path $FolderProject '.devkit/config.json') -Mutate {
        param($Config)
        $Config.folders = @(
            [pscustomobject]@{ id = 'outer'; source = $FolderSource; target = 'outer'; required = $false },
            [pscustomobject]@{ id = 'inner'; source = $FolderSource; target = 'outer/inner'; required = $false }
        )
    }
    $NestedFolders = Invoke-DevKit -Arguments @('validate', '-Path', $FolderProject)
    Write-Check -Condition ($NestedFolders.ExitCode -ne 0) -Message 'nested folder targets are rejected'
    Write-Check -Condition ($NestedFolders.Output -match 'overlapping targets') -Message 'nested folder targets explain the problem'

    $FolderRepository = Join-Path $FolderProject 'api'
    New-TestGitRepository -Path $FolderRepository
    Set-TestConfig -Path (Join-Path $FolderProject '.devkit/config.json') -Mutate {
        param($Config)
        $Config.repositories = @(
            [pscustomobject]@{ id = 'api'; path = 'api'; kind = 'git'; required = $true }
        )
        $Config.folders = @(
            [pscustomobject]@{
                id       = 'api-docs'
                source   = $FolderSource
                target   = 'api/docs'
                exclude  = $true
                required = $true
            }
        )
    }
    $RepositoryFolderSetup = Invoke-DevKit -Arguments @('setup', '-Path', $FolderProject)
    Write-Check -Condition ($RepositoryFolderSetup.ExitCode -eq 0) -Message "folder inside a repository succeeds: $($RepositoryFolderSetup.Output)"
    Assert-Path -Path (Join-Path $FolderRepository 'docs/guide.md') -Label 'folder link inside the repository'
    $RepositoryFolderExclude = Get-TestExcludeText -RepositoryPath $FolderRepository
    Write-Check -Condition ($RepositoryFolderExclude -match [regex]::Escape('/docs')) -Message 'folder inside a repository is excluded there'
    $RepositoryFolderValidate = Invoke-DevKit -Arguments @('validate', '-Path', $FolderProject)
    Write-Check -Condition ($RepositoryFolderValidate.ExitCode -eq 0) -Message "folder inside a repository validates: $($RepositoryFolderValidate.Output)"

    Set-TestConfig -Path (Join-Path $FolderProject '.devkit/config.json') -Mutate {
        param($Config)
        $Config.folders = @(
            [pscustomobject]@{
                id       = 'api-link'
                source   = $FolderSource
                target   = 'api'
                exclude  = $true
                required = $true
            }
        )
    }
    $RepositoryConflict = Invoke-DevKit -Arguments @('setup', '-Path', $FolderProject)
    Write-Check -Condition ($RepositoryConflict.ExitCode -ne 0) -Message 'folder target cannot replace a configured repository'
    Write-Check -Condition ($RepositoryConflict.Output -match 'configured repository path') -Message 'repository conflict explains the problem'

    Set-TestConfig -Path (Join-Path $FolderProject '.devkit/config.json') -Mutate {
        param($Config)
        $Config.repositories = @()
        $Config.privateData.docs = [pscustomobject]@{
            source   = '.devkit/private/docs'
            target   = 'docs/private'
            required = $false
        }
        $Config.folders = @(
            [pscustomobject]@{
                id       = 'docs'
                source   = $FolderSource
                target   = 'docs'
                exclude  = $true
                required = $true
            }
        )
    }
    $PrivateConflict = Invoke-DevKit -Arguments @('setup', '-Path', $FolderProject)
    Write-Check -Condition ($PrivateConflict.ExitCode -ne 0) -Message 'folder target cannot overlap a private-data target'
    Write-Check -Condition ($PrivateConflict.Output -match 'overlaps a private-data target') -Message 'private-data conflict explains the problem'

    $SingleFileSource = Join-Path $TestRoot 'folder-single-file.md'
    [System.IO.File]::WriteAllText($SingleFileSource, "# Single file`n")
    Set-TestConfig -Path (Join-Path $FolderProject '.devkit/config.json') -Mutate {
        param($Config)
        $Config.repositories = @()
        $Config.privateData.docs = $null
        $Config.folders = @(
            [pscustomobject]@{
                id       = 'single-file'
                source   = $SingleFileSource
                target   = 'single-file.md'
                exclude  = $true
                required = $true
            }
        )
    }
    $FileFolderSetup = Invoke-DevKit -Arguments @('setup', '-Path', $FolderProject)
    Write-Check -Condition ($FileFolderSetup.ExitCode -eq 0) -Message "single-file folder setup succeeds: $($FileFolderSetup.Output)"
    Assert-Content -Path (Join-Path $FolderProject 'single-file.md') -Pattern 'Single file' -Label 'single-file link content'
    $FileFolderExclude = Get-TestExcludeText -RepositoryPath $FolderProject
    Write-Check -Condition ($FileFolderExclude -match [regex]::Escape('/single-file.md')) -Message 'single-file target is excluded'
    $FileFolderValidate = Invoke-DevKit -Arguments @('validate', '-Path', $FolderProject)
    Write-Check -Condition ($FileFolderValidate.ExitCode -eq 0) -Message "single-file folder validate succeeds: $($FileFolderValidate.Output)"

    Write-Host ''
