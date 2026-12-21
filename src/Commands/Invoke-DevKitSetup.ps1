Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Invoke-DevKitSetup {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [string]$ConfigPath,
        [switch]$Force,
        [switch]$DryRun,
        [switch]$SkipValidate,
        [switch]$SkipToolMigration,
        [switch]$NoToolMigration
    )

    $ProjectRoot = Get-DevKitProjectRoot -Path $Path
    if ([string]::IsNullOrWhiteSpace($ConfigPath)) {
        $ConfigPath = Join-Path $ProjectRoot '.devkit/config.json'
    }
    $ConfigPath = Get-DevKitNormalizedPath -Path $ConfigPath
    $Config = Read-DevKitConfig -Path $ConfigPath

    $EngineRoot = Get-DevKitEngineRoot -ProjectRoot $ProjectRoot -Config $Config
    $EngineVersion = Get-DevKitEngineVersion -EngineRoot $EngineRoot
    $ConfiguredVersion = Get-DevKitEngineVersionFromConfig -Config $Config
    if ($ConfiguredVersion -ne $EngineVersion) {
        Write-Host "WARN Config expects engine $ConfiguredVersion, but the installed engine is $EngineVersion." -ForegroundColor Yellow
    }

    $WorkspaceRoot = Get-DevKitWorkspaceRoot -ProjectRoot $ProjectRoot -EngineRoot $EngineRoot -Config $Config
    $ToolRegistry = Read-DevKitToolRegistry -EngineRoot $EngineRoot
    $Tools = @(Get-DevKitResolvedTools -ProjectRoot $ProjectRoot -EngineRoot $EngineRoot -Config $Config -Registry $ToolRegistry)
    $RealToolRoots = @(Get-DevKitRealToolRootTools -Tools $Tools)
    if (-not $NoToolMigration) {
        foreach ($Tool in $RealToolRoots) {
            Assert-DevKitPathNotTracked -Path $Tool.RootPath
        }
    }
    if ($SkipToolMigration -and -not $NoToolMigration -and $RealToolRoots.Count -gt 0) {
        $RootList = (@($RealToolRoots | ForEach-Object { $_.RootPath }) -join ', ')
        throw (New-DevKitExitException -ExitCode 4 -Message "Real tool directories require explicit owner migration and are not migrated during reset: $RootList. No files were changed.")
    }
    foreach ($Tool in @($Tools | Where-Object { $_.Enabled -and (Test-Path -LiteralPath $_.OverlayPath) })) {
        Assert-DevKitPathNotTracked -Path $Tool.OverlayPath
    }
    $GitSettings = Get-DevKitProjectGitSettings -Config $Config -ConfigPath $ConfigPath
    $ProjectGitRoot = Get-DevKitProjectGitRoot -ProjectRoot $ProjectRoot
    $ProjectGitExists = Test-DevKitProjectGitRepository -ProjectRoot $ProjectRoot

    if ($DryRun) {
        Write-Host 'DRY RUN - no files will be changed.' -ForegroundColor Cyan
        Write-Host "  Project:   $ProjectRoot"
        Write-Host "  Config:    $ConfigPath"
        Write-Host "  Engine:    $EngineRoot ($EngineVersion)"
        Write-Host "  Workspace: $WorkspaceRoot"
        foreach ($Tool in $Tools) {
            Write-Host ("  Tool:      {0} enabled={1} root={2}" -f $Tool.id, $Tool.Enabled, $Tool.rootLink)
        }
        foreach ($Tool in $RealToolRoots) {
            if ($NoToolMigration) {
                Write-Host "  Migration skipped: $($Tool.RootPath) -> .devkit/profile/tools/$($Tool.id)"
            }
            else {
                Write-Host "  Migration required: $($Tool.RootPath) -> .devkit/profile/tools/$($Tool.id) (use -Force)"
            }
        }
        Write-Host "  DevKit Git:$ProjectGitRoot (mode: $($GitSettings.Mode), initialized: $ProjectGitExists)"
        Write-Host "  Generated: $(Join-Path $ProjectRoot '.devkit/generated')"
        $SkillCatalog = Read-DevKitSkillCatalog -Path (Get-DevKitSkillCatalogPath -EngineRoot $EngineRoot)
        $MandatorySkills = @($SkillCatalog.skills | Where-Object { $_.install -eq 'mandatory' })
        Write-Host "  Skills:    $($MandatorySkills.Count) mandatory"
        return
    }

    if ($RealToolRoots.Count -gt 0 -and -not $Force -and -not $NoToolMigration) {
        $RootList = (@($RealToolRoots | ForEach-Object { $_.RootPath }) -join ', ')
        throw (New-DevKitExitException -ExitCode 4 -Message "Migration is required for real tool directories: $RootList. Run devkit setup -Path '$ProjectRoot' -Force. No files were changed.")
    }
    if (-not $NoToolMigration) {
        foreach ($Tool in $RealToolRoots) {
            if (Test-Path -LiteralPath $Tool.OverlayPath) {
                throw (New-DevKitExitException -ExitCode 4 -Message "Tool overlay destination already exists: '$($Tool.OverlayPath)'. Refusing to merge or overwrite it. The real tool directory was not changed.")
            }
        }
    }
    $RealToolIds = @{}
    foreach ($Tool in $RealToolRoots) {
        $RealToolIds[[string]$Tool.id] = $true
    }

    $SkillSummary = Install-DevKitMandatorySkills -ProjectRoot $ProjectRoot -EngineRoot $EngineRoot
    $ProjectGit = Initialize-DevKitProjectGitRepository -ProjectRoot $ProjectRoot -InitialCommit $GitSettings.InitialCommit
    Initialize-DevKitWorkspaceRoot -WorkspaceRoot $WorkspaceRoot -Config $Config

    $GeneratedRoot = Get-DevKitGeneratedRoot -ProjectRoot $ProjectRoot
    $MigrationStates = @()
    try {
        New-Item -ItemType Directory -Path $GeneratedRoot -Force | Out-Null

        $GeneratedAgents = New-DevKitGeneratedAgents -ProjectRoot $ProjectRoot -EngineRoot $EngineRoot -Config $Config
        $GeneratedContext = New-DevKitGeneratedContext -ProjectRoot $ProjectRoot -EngineRoot $EngineRoot -Config $Config
        $GeneratedAgentsRoot = New-DevKitGeneratedAgentFolders -ProjectRoot $ProjectRoot -EngineRoot $EngineRoot -Config $Config
        $LegacyAgentContextRoot = Join-Path $GeneratedRoot 'agent-context'
        if (Test-Path -LiteralPath $LegacyAgentContextRoot) {
            Remove-DevKitPath -Path $LegacyAgentContextRoot
        }
        $GeneratedSecrets = New-DevKitGeneratedSecrets -ProjectRoot $ProjectRoot -Config $Config

        if (-not $SkipToolMigration -and -not $NoToolMigration) {
            foreach ($Tool in $RealToolRoots) {
                $MigrationStates += Start-DevKitToolMigration -Tool $Tool -ProjectRoot $ProjectRoot -Tools $Tools
            }
        }

        $GeneratedSkills = New-DevKitGeneratedSharedSkills -ProjectRoot $ProjectRoot -Tools $Tools
        $GeneratedTools = @(New-DevKitGeneratedTools -ProjectRoot $ProjectRoot -WorkspaceRoot $WorkspaceRoot -Config $Config -Tools $Tools)
        $GeneratedToolRegistry = New-DevKitGeneratedToolRegistry -ProjectRoot $ProjectRoot -Tools $Tools

        $LinkResults = @()

        $LinkResults += Set-DevKitLink -LinkPath (Join-Path $ProjectRoot 'AGENTS.md') -TargetPath $GeneratedAgents -Kind File -AllowCopy -Force:$Force
        if ($GeneratedContext) {
            $LinkResults += Set-DevKitLink -LinkPath (Join-Path $ProjectRoot 'WORKSPACE_CONTEXT.md') -TargetPath $GeneratedContext -Kind File -AllowCopy -Force:$Force
        }
        foreach ($Tool in $GeneratedTools) {
            if ($NoToolMigration -and $RealToolIds.ContainsKey([string]$Tool.id)) {
                Write-Host "Skipped real tool-folder migration: $($Tool.RootPath)" -ForegroundColor Yellow
                continue
            }
            $Migration = $MigrationStates | Where-Object { $_.Tool.id -eq $Tool.id } | Select-Object -First 1
            if ($null -ne $Migration) {
                $LinkResults += Complete-DevKitToolMigration `
                    -Migration $Migration `
                    -ProjectRoot $ProjectRoot `
                    -WorkspaceRoot $WorkspaceRoot `
                    -Config $Config `
                    -Tools $Tools
            }
            else {
                $LinkResults += Set-DevKitGeneratedToolRoot -Tool $Tool -ProjectRoot $ProjectRoot -Force:$Force
            }
        }
        Remove-DevKitStaleToolLayout -ProjectRoot $ProjectRoot -Tools $Tools
    }
    catch {
        $SetupFailure = $_.Exception.Message
        if ($MigrationStates.Count -gt 0) {
            $RollbackErrors = @(Restore-DevKitToolMigrations -Migrations $MigrationStates -ProjectRoot $ProjectRoot)
            if ($RollbackErrors.Count -gt 0) {
                throw "Setup failed: $SetupFailure $($RollbackErrors -join ' ')"
            }
            Write-Host 'Setup failed; migrated tool roots and new overlays were rolled back.' -ForegroundColor Yellow
        }
        throw
    }

    $RepositoryExcludes = @{}
    $RepositoryPaths = @()
    $Repositories = @(Get-DevKitProperty -Object $Config -Name 'repositories' -Default @())
    foreach ($Repository in $Repositories) {
        $RepositoryInfo = Test-DevKitRepository `
            -Repository $Repository `
            -WorkspaceRoot $WorkspaceRoot `
            -ProjectRoot $ProjectRoot `
            -EngineRoot $EngineRoot
        $RepositoryPaths += $RepositoryInfo.Path

        $ProfileSource = Get-DevKitRepositoryProfileSource -Repository $Repository -ProjectRoot $ProjectRoot -EngineRoot $EngineRoot
        if (Test-Path -LiteralPath $ProfileSource -PathType Leaf) {
            $RepositoryAgentsPath = Join-Path $RepositoryInfo.Path 'AGENTS.md'
            $LinkResults += Set-DevKitLink -LinkPath $RepositoryAgentsPath -TargetPath $ProfileSource -Kind File -AllowCopy -Force:$Force
            if ($RepositoryInfo.IsGit) {
                if (-not $RepositoryExcludes.ContainsKey($RepositoryInfo.Path)) {
                    $RepositoryExcludes[$RepositoryInfo.Path] = @()
                }
                $RepositoryExcludes[$RepositoryInfo.Path] += '/AGENTS.md'
            }
        }
        else {
            $ConfiguredProfile = [string](Get-DevKitProperty -Object $Repository -Name 'profile' -Default '')
            if (-not [string]::IsNullOrWhiteSpace($ConfiguredProfile)) {
                throw "Repository '$($RepositoryInfo.Id)' profile not found: '$ProfileSource'"
            }
            Write-Host "WARN Repository '$($RepositoryInfo.Id)' has no profile; skipping AGENTS.md link." -ForegroundColor Yellow
        }
    }

    $PrivateTargets = @(Get-DevKitPrivateTargetPaths `
        -Config $Config `
        -WorkspaceRoot $WorkspaceRoot `
        -ProjectRoot $ProjectRoot `
        -EngineRoot $EngineRoot)
    $Folders = @(Get-DevKitResolvedFolders `
        -Config $Config `
        -WorkspaceRoot $WorkspaceRoot `
        -ProjectRoot $ProjectRoot `
        -EngineRoot $EngineRoot)
    Assert-DevKitFolderTargetConflicts -Folders $Folders -RepositoryPaths $RepositoryPaths -PrivateTargets $PrivateTargets

    $RootExcludes = @(
        '/.devkit',
        '/.devkit/engine',
        '/.devkit/generated',
        '/.devkit/private',
        '/.devkit/state.json',
        '/.devkit/config.local.json'
    )
    if (Test-Path -LiteralPath (Join-Path $ProjectRoot 'AGENTS.md')) {
        $RootExcludes += '/AGENTS.md'
    }
    if ($GeneratedContext) {
        $RootExcludes += '/WORKSPACE_CONTEXT.md'
    }
    foreach ($Tool in @($Tools | Where-Object { $_.Enabled })) {
        $RootExcludes += '/' + [string]$Tool.rootLink
    }

    $PrivateData = Get-DevKitPrivateData -Config $Config
    if ($null -ne $PrivateData) {
        $Docs = Get-DevKitProperty -Object $PrivateData -Name 'docs'
        if ($null -ne $Docs) {
            $DocsSourceValue = [string](Get-DevKitProperty -Object $Docs -Name 'source' -Default '')
            $DocsTargetValue = [string](Get-DevKitProperty -Object $Docs -Name 'target' -Default '')
            $DocsRequired = [bool](Get-DevKitProperty -Object $Docs -Name 'required' -Default $false)
            $DocsSource = Resolve-DevKitProjectPath -Value $DocsSourceValue -ProjectRoot $ProjectRoot -EngineRoot $EngineRoot
            $DocsTarget = Get-DevKitPrivateTargetPath -TargetValue $DocsTargetValue -BasePath $WorkspaceRoot -ProjectRoot $ProjectRoot -EngineRoot $EngineRoot
            if (-not (Test-Path -LiteralPath $DocsSource)) {
                if ($DocsRequired) {
                    throw "Private docs source is missing: '$DocsSource'"
                }
                Write-Host "WARN Private docs source is missing: '$DocsSource'" -ForegroundColor Yellow
            }
            else {
                $DocsKind = if (Test-Path -LiteralPath $DocsSource -PathType Container) { 'Directory' } else { 'File' }
                $LinkResults += Set-DevKitLink -LinkPath $DocsTarget -TargetPath $DocsSource -Kind $DocsKind -Force:$Force
                $Entry = Get-DevKitExcludeEntry -BasePath $WorkspaceRoot -TargetPath $DocsTarget
                if ($Entry) {
                    $RootExcludes += $Entry
                }
            }
        }

        $Datasets = @(Get-DevKitProperty -Object $PrivateData -Name 'datasets' -Default @())
        foreach ($Dataset in $Datasets) {
            $DatasetSourceValue = [string](Get-DevKitProperty -Object $Dataset -Name 'source' -Default '')
            $DatasetTargetValue = [string](Get-DevKitProperty -Object $Dataset -Name 'target' -Default '')
            $DatasetRequired = [bool](Get-DevKitProperty -Object $Dataset -Name 'required' -Default $true)
            $DatasetSource = Resolve-DevKitProjectPath -Value $DatasetSourceValue -ProjectRoot $ProjectRoot -EngineRoot $EngineRoot
            $DatasetTarget = Get-DevKitPrivateTargetPath -TargetValue $DatasetTargetValue -BasePath $WorkspaceRoot -ProjectRoot $ProjectRoot -EngineRoot $EngineRoot
            if (-not (Test-Path -LiteralPath $DatasetSource)) {
                if ($DatasetRequired) {
                    throw "Private dataset source is missing: '$DatasetSource'"
                }
                Write-Host "WARN Private dataset source is missing: '$DatasetSource'" -ForegroundColor Yellow
                continue
            }
            $DatasetKind = if (Test-Path -LiteralPath $DatasetSource -PathType Container) { 'Directory' } else { 'File' }
            $LinkResults += Set-DevKitLink -LinkPath $DatasetTarget -TargetPath $DatasetSource -Kind $DatasetKind -Force:$Force
            $Entry = Get-DevKitExcludeEntry -BasePath $WorkspaceRoot -TargetPath $DatasetTarget
            if ($Entry) {
                $RootExcludes += $Entry
            }
        }
    }

    foreach ($Folder in $Folders) {
        if ($Folder.Mode -eq 'manage') {
            if (-not $Folder.TargetExists) {
                if ($Folder.Required) {
                    throw "Folder '$($Folder.Id)' target is missing: '$($Folder.Target)'"
                }
                Write-Host "WARN Folder '$($Folder.Id)' target is missing: '$($Folder.Target)'" -ForegroundColor Yellow
                continue
            }
            if ($Folder.Exclude) {
                Assert-DevKitPathNotTracked -Path $Folder.Target
            }
        }
        else {
            if (-not $Folder.SourceExists) {
                if ($Folder.Required) {
                    throw "Folder '$($Folder.Id)' source is missing: '$($Folder.Source)'"
                }
                Write-Host "WARN Folder '$($Folder.Id)' source is missing: '$($Folder.Source)'" -ForegroundColor Yellow
                continue
            }
            $LinkResults += Set-DevKitLink -LinkPath $Folder.Target -TargetPath $Folder.Source -Kind $Folder.Kind -Force:$Force
        }

        if ($Folder.Exclude) {
            $GitRoot = Get-DevKitGitRoot -Path (Split-Path -Parent $Folder.Target)
            if ($GitRoot) {
                $Entry = Get-DevKitExcludeEntry -BasePath $GitRoot -TargetPath $Folder.Target
                if ($Entry) {
                    if (Test-DevKitSamePath -FirstPath $GitRoot -SecondPath $WorkspaceRoot) {
                        $RootExcludes += $Entry
                    }
                    else {
                        if (-not $RepositoryExcludes.ContainsKey($GitRoot)) {
                            $RepositoryExcludes[$GitRoot] = @()
                        }
                        $RepositoryExcludes[$GitRoot] += $Entry
                    }
                }
            }
        }
    }

    if (Test-DevKitGitRepository -Path $WorkspaceRoot) {
        $RootExcludePath = Add-DevKitGitExcludeEntries -RepositoryPath $WorkspaceRoot -Entries $RootExcludes
        if ($RootExcludePath) {
            Write-Host "Updated local Git excludes: $RootExcludePath" -ForegroundColor Green
        }
    }
    foreach ($RepositoryPath in $RepositoryExcludes.Keys) {
        $Entries = @($RepositoryExcludes[$RepositoryPath] | Select-Object -Unique)
        $ExcludePath = Add-DevKitGitExcludeEntries -RepositoryPath $RepositoryPath -Entries $Entries
        if ($ExcludePath) {
            Write-Host "Updated local Git excludes: $ExcludePath" -ForegroundColor Green
        }
    }

    $Project = Get-DevKitProperty -Object $Config -Name 'project'
    $ProjectId = [string](Get-DevKitProperty -Object $Project -Name 'id' -Default 'project')
    $StatePath = Join-Path $ProjectRoot '.devkit/state.json'
    $State = [pscustomobject]@{
        schemaVersion = 1
        projectId     = $ProjectId
        engineMode    = [string](Get-DevKitProperty -Object (Get-DevKitProperty -Object $Config -Name 'engine') -Name 'mode' -Default 'system')
        engineVersion = $EngineVersion
        generatedAt   = (Get-Date).ToString('o')
        configHash    = Get-DevKitGeneratedHash -ProjectRoot $ProjectRoot -EngineRoot $EngineRoot -Config $Config
        links         = @($LinkResults | ForEach-Object {
            [pscustomobject]@{
                path     = $_.Path
                target   = $_.Target
                kind     = $_.Kind
                linkType = $_.LinkType
                state    = $_.State
            }
        })
    }
    Write-DevKitConfig -Config $State -Path $StatePath
    $null = New-DevKitInventoryScan -ProjectRoot $ProjectRoot

    Write-Host ''
    Write-Host "Setup complete for '$ProjectId'." -ForegroundColor Green
    Write-Host "  AGENTS.md:    $GeneratedAgents"
    if ($GeneratedContext) {
        Write-Host "  Context:      $GeneratedContext"
    }
    Write-Host "  Agent folders: $GeneratedAgentsRoot"
    Write-Host "  Shared skills: $GeneratedSkills"
    Write-Host "  Tool registry: $GeneratedToolRegistry"
    foreach ($Tool in $GeneratedTools) {
        Write-Host ("  Tool:         {0} -> {1}" -f $Tool.id, $Tool.GeneratedPath)
    }
    Write-Host ("  Skills:       {0} installed, {1} up to date" -f $SkillSummary.Installed, $SkillSummary.Skipped)
    if ($GeneratedSecrets) {
        Write-Host "  Secrets file: $GeneratedSecrets (names only)"
    }
    Write-Host "  DevKit Git:   $($ProjectGit.RepositoryPath) (mode: $($GitSettings.Mode))"
    $GitStatusText = Get-DevKitProjectGitStatusText -ProjectRoot $ProjectRoot
    if ([string]::IsNullOrWhiteSpace($GitStatusText)) {
        Write-Host '  Git state:    clean' -ForegroundColor Green
    }
    else {
        Write-Host '  Git state:    uncommitted changes; review with devkit-git.ps1 status' -ForegroundColor Yellow
    }

    $SkipAutomaticValidation = $NoToolMigration -and $RealToolRoots.Count -gt 0
    if (-not $SkipValidate -and -not $SkipAutomaticValidation) {
        Invoke-DevKitValidation -Path $ProjectRoot -ConfigPath $ConfigPath
    }
}
