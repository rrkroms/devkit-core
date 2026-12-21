Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Assert-DevKitManagedFile {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string]$ExpectedPath,
        [Parameter(Mandatory = $true)][string]$Label
    )

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "$Label is missing: '$Path'. Run devkit setup."
    }
    $Item = Get-Item -LiteralPath $Path -Force -ErrorAction Stop
    if (Test-DevKitIsLink -Item $Item) {
        $ActualTarget = Get-DevKitLinkTarget -Path $Path
        if (-not $ActualTarget -or -not (Test-DevKitSamePath -FirstPath $ActualTarget -SecondPath $ExpectedPath)) {
            throw "$Label points to '$ActualTarget', not '$ExpectedPath'. Run devkit setup -Force."
        }
    }
    else {
        if ((Get-DevKitFileHash -Path $Path) -ne (Get-DevKitFileHash -Path $ExpectedPath)) {
            throw "$Label differs from the generated file '$ExpectedPath'. Run devkit setup -Force."
        }
    }
    Write-Host "OK  $Label -> $ExpectedPath" -ForegroundColor Green
}

function Assert-DevKitManagedDirectory {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string]$ExpectedPath,
        [Parameter(Mandatory = $true)][string]$Label
    )

    if (-not (Test-Path -LiteralPath $Path -PathType Container)) {
        throw "$Label is missing: '$Path'. Run devkit setup."
    }
    $Item = Get-Item -LiteralPath $Path -Force -ErrorAction Stop
    if (-not (Test-DevKitIsLink -Item $Item)) {
        throw "$Label is not a link: '$Path'. Run devkit setup -Force."
    }
    $ActualTarget = Get-DevKitLinkTarget -Path $Path
    if (-not $ActualTarget -or -not (Test-DevKitSamePath -FirstPath $ActualTarget -SecondPath $ExpectedPath)) {
        throw "$Label points to '$ActualTarget', not '$ExpectedPath'. Run devkit setup -Force."
    }
    Write-Host "OK  $Label -> $ExpectedPath" -ForegroundColor Green
}

function Assert-DevKitManagedDirectoryTree {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string]$ExpectedPath,
        [Parameter(Mandatory = $true)][string]$Label
    )

    if (-not (Test-Path -LiteralPath $Path -PathType Container)) {
        throw "$Label is missing: '$Path'. Run devkit setup."
    }
    $Item = Get-Item -LiteralPath $Path -Force -ErrorAction Stop
    if (Test-DevKitIsLink -Item $Item) {
        $ActualTarget = Get-DevKitLinkTarget -Path $Path
        if (-not $ActualTarget -or -not (Test-DevKitSamePath -FirstPath $ActualTarget -SecondPath $ExpectedPath)) {
            throw "$Label points to '$ActualTarget', not '$ExpectedPath'. Run devkit setup -Force."
        }
    }
    elseif ((Get-DevKitDirectoryContentHash -Path $Path) -ne (Get-DevKitDirectoryContentHash -Path $ExpectedPath)) {
        throw "$Label differs from the generated directory '$ExpectedPath'. Run devkit setup."
    }
    Write-Host "OK  $Label -> $ExpectedPath" -ForegroundColor Green
}

function Assert-DevKitCanonicalSkills {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [object[]]$Tools = @()
    )

    $SharedRoot = Join-Path (Get-DevKitGeneratedRoot -ProjectRoot $ProjectRoot) 'skills'
    if (-not (Test-Path -LiteralPath $SharedRoot -PathType Container)) {
        throw "Generated shared skills directory is missing: '$SharedRoot'. Run devkit setup."
    }
    $Expected = @{}
    foreach ($Skill in @(Get-DevKitCanonicalSkillSources -ProjectRoot $ProjectRoot -Tools $Tools)) {
        $Expected[$Skill.Id] = $true
        Assert-DevKitManagedDirectoryTree `
            -Path (Join-Path $SharedRoot $Skill.Id) `
            -ExpectedPath $Skill.SourcePath `
            -Label "Shared skill $($Skill.Id)"
    }
    foreach ($Item in @(Get-ChildItem -LiteralPath $SharedRoot -Force)) {
        if (-not $Expected.ContainsKey($Item.Name)) {
            throw "Generated shared skill entry is stale: '$($Item.FullName)'. Run devkit setup."
        }
    }
}

function Assert-DevKitGeneratedToolRegistry {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [Parameter(Mandatory = $true)][object[]]$Tools
    )

    $Path = Join-Path (Get-DevKitGeneratedRoot -ProjectRoot $ProjectRoot) 'tools.json'
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "Generated tool registry is missing: '$Path'. Run devkit setup."
    }
    try {
        $Actual = [System.IO.File]::ReadAllText($Path) | ConvertFrom-Json -ErrorAction Stop
    }
    catch {
        throw "Generated tool registry '$Path' is not valid JSON. Run devkit setup."
    }
    $Expected = Get-DevKitGeneratedToolRegistryModel -Tools $Tools
    if ([int](Get-DevKitProperty -Object $Actual -Name 'schema' -Default 0) -ne 1) {
        throw "Generated tool registry '$Path' has the wrong schema. Run devkit setup."
    }
    $ActualTools = @(Get-DevKitProperty -Object $Actual -Name 'tools' -Default @())
    if ($ActualTools.Count -ne $Expected.tools.Count) {
        throw "Generated tool registry '$Path' lists the wrong tools. Run devkit setup."
    }
    for ($Index = 0; $Index -lt $Expected.tools.Count; $Index++) {
        $ExpectedTool = $Expected.tools[$Index]
        $ActualTool = $ActualTools[$Index]
        foreach ($Property in @($ExpectedTool.PSObject.Properties)) {
            $ActualValue = Get-DevKitProperty -Object $ActualTool -Name $Property.Name -Default '<missing>'
            if ([string]$ActualValue -cne [string]$Property.Value) {
                throw "Generated tool registry entry '$($ExpectedTool.id)' has stale $($Property.Name). Run devkit setup."
            }
        }
        $ExpectedNames = @($ExpectedTool.PSObject.Properties.Name | Sort-Object)
        $ActualNames = @($ActualTool.PSObject.Properties.Name | Sort-Object)
        if (($ExpectedNames -join "`n") -cne ($ActualNames -join "`n")) {
            throw "Generated tool registry entry '$($ExpectedTool.id)' has unexpected fields. Run devkit setup."
        }
    }
    Write-Host "OK  Generated tool registry: $Path" -ForegroundColor Green
}

function Assert-DevKitGeneratedAgentFolders {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [Parameter(Mandatory = $true)][string]$EngineRoot,
        [Parameter(Mandatory = $true)]$Config,
        [Parameter(Mandatory = $true)][string]$Version
    )

    $SourceRoot = Join-Path $EngineRoot 'templates/agents'
    if (-not (Test-Path -LiteralPath $SourceRoot -PathType Container)) {
        return
    }

    $GeneratedRoot = Get-DevKitGeneratedRoot -ProjectRoot $ProjectRoot
    $LegacyRoot = Join-Path $GeneratedRoot 'agent-context'
    if (Test-Path -LiteralPath $LegacyRoot) {
        throw "Legacy generated agent context is stale: '$LegacyRoot'. Run devkit setup."
    }

    $TargetRoot = Get-DevKitGeneratedAgentsRoot -ProjectRoot $ProjectRoot
    if (-not (Test-Path -LiteralPath $TargetRoot -PathType Container)) {
        throw "Generated agent folders are missing: '$TargetRoot'. Run devkit setup."
    }

    $Project = Get-DevKitProperty -Object $Config -Name 'project'
    $ProjectId = [string](Get-DevKitProperty -Object $Project -Name 'id' -Default 'project')
    $ExpectedFiles = @{}
    $ExpectedDirectories = @{}
    foreach ($AgentDirectory in @(Get-ChildItem -LiteralPath $SourceRoot -Directory | Sort-Object Name)) {
        $ExpectedDirectories[$AgentDirectory.Name] = $true
        $TargetDirectory = Join-Path $TargetRoot $AgentDirectory.Name
        if (-not (Test-Path -LiteralPath $TargetDirectory -PathType Container)) {
            throw "Generated agent folder is missing: '$TargetDirectory'. Run devkit setup."
        }

        foreach ($File in @(Get-ChildItem -LiteralPath $AgentDirectory.FullName -File | Sort-Object Name)) {
            $TargetPath = Join-Path $TargetDirectory $File.Name
            $ExpectedFiles[('{0}/{1}' -f $AgentDirectory.Name, $File.Name)] = $true
            if (-not (Test-Path -LiteralPath $TargetPath -PathType Leaf)) {
                throw "Generated agent file is missing: '$TargetPath'. Run devkit setup."
            }
            if ($File.Name -in @('AGENT.md', 'AGENT.openclaude.md')) {
                if ((Get-DevKitFileHash -Path $TargetPath) -ne (Get-DevKitFileHash -Path $File.FullName)) {
                    throw "Generated agent definition is stale: '$TargetPath'. Run devkit setup."
                }
                continue
            }

            $RelativeTemplate = 'templates/agents/{0}/{1}' -f $AgentDirectory.Name, $File.Name
            $Body = [System.IO.File]::ReadAllText($File.FullName)
            $Expected = Get-DevKitAgentContextContent `
                -ProjectId $ProjectId `
                -Version $Version `
                -RelativeTemplate $RelativeTemplate `
                -Body $Body
            $Actual = [System.IO.File]::ReadAllText($TargetPath)
            if ($Actual -cne $Expected) {
                throw "Generated agent context is stale: '$TargetPath'. Run devkit setup."
            }
        }
    }

    foreach ($Directory in @(Get-ChildItem -LiteralPath $TargetRoot -Directory -Force)) {
        if (-not $ExpectedDirectories.ContainsKey($Directory.Name)) {
            throw "Generated agent folder is stale: '$($Directory.FullName)'. Run devkit setup."
        }
    }
    foreach ($File in @(Get-ChildItem -LiteralPath $TargetRoot -Recurse -File -Force)) {
        $RelativePath = $File.FullName.Substring($TargetRoot.Length).TrimStart('\', '/') -replace '\\', '/'
        if (-not $ExpectedFiles.ContainsKey($RelativePath)) {
            throw "Generated agent file is stale: '$($File.FullName)'. Run devkit setup."
        }
    }

    Write-Host "OK  Generated agent folders: $TargetRoot" -ForegroundColor Green
}

function Assert-DevKitToolAgentDefinitions {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [Parameter(Mandatory = $true)]$Tool
    )

    $AgentsRoot = Join-Path $Tool.GeneratedPath $Tool.agentDirectory
    if (-not (Test-Path -LiteralPath $AgentsRoot -PathType Container)) {
        throw "Generated $($Tool.id) agents directory is missing: '$AgentsRoot'. Run devkit setup."
    }

    $ExpectedFiles = @{}
    foreach ($Agent in @(Get-DevKitToolAgentSources -ProjectRoot $ProjectRoot -Tool $Tool)) {
        Assert-DevKitManagedFile `
            -Path (Join-Path $AgentsRoot $Agent.Name) `
            -ExpectedPath $Agent.SourcePath `
            -Label "$($Tool.id) agent $([System.IO.Path]::GetFileNameWithoutExtension($Agent.Name))"
        $ExpectedFiles[$Agent.Name] = $true
    }
    foreach ($Directory in @(Get-ChildItem -LiteralPath $AgentsRoot -Directory -Force)) {
        throw "Generated $($Tool.id) agents tree contains a nested directory that could register context as an agent: '$($Directory.FullName)'."
    }
    foreach ($File in @(Get-ChildItem -LiteralPath $AgentsRoot -File -Force)) {
        if (-not $ExpectedFiles.ContainsKey($File.Name)) {
            throw "Generated $($Tool.id) agents tree contains an unexpected file: '$($File.FullName)'. Run devkit setup."
        }
    }
}

function Assert-DevKitIgnored {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$RepositoryPath,
        [Parameter(Mandatory = $true)][string]$RelativePath,
        [Parameter(Mandatory = $true)][string]$Label
    )

    if (Test-DevKitGitTracked -RepositoryPath $RepositoryPath -RelativePath $RelativePath) {
        throw "$Label is tracked by Git: '$RepositoryPath/$RelativePath'"
    }
    if (-not (Test-DevKitGitIgnored -RepositoryPath $RepositoryPath -RelativePath $RelativePath)) {
        throw "$Label is not excluded locally: '$RepositoryPath/$RelativePath'. Run devkit setup."
    }
    Write-Host "OK  $Label excluded locally: $RelativePath" -ForegroundColor Green
}

function Assert-DevKitPrivateManifest {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot
    )

    $ManifestPath = Get-DevKitPrivateManifestPath -ProjectRoot $ProjectRoot
    if (-not (Test-Path -LiteralPath $ManifestPath -PathType Leaf)) {
        return
    }

    $Manifest = Read-DevKitPrivateManifest -ProjectRoot $ProjectRoot
    $PrivateRoot = Get-DevKitPrivateRoot -ProjectRoot $ProjectRoot
    $SeenIds = @{}
    foreach ($Entry in @(Get-DevKitPrivateEntries -Manifest $Manifest)) {
        if ([string]::IsNullOrWhiteSpace($Entry.id)) {
            throw "Private data manifest '$ManifestPath' contains an entry without an id."
        }
        if ($SeenIds.ContainsKey($Entry.id)) {
            throw "Private data manifest '$ManifestPath' contains duplicate entry id '$($Entry.id)'."
        }
        $SeenIds[$Entry.id] = $true
        if ([string]::IsNullOrWhiteSpace($Entry.source) -or [string]::IsNullOrWhiteSpace($Entry.destination)) {
            throw "Private data entry '$($Entry.id)' is missing source or destination."
        }
        if ($Entry.sha256 -notmatch '^[0-9a-f]{64}$') {
            throw "Private data entry '$($Entry.id)' has an invalid SHA-256 hash."
        }
        if ($Entry.status -notin @('linked', 'pruned', 'restored', 'collected')) {
            throw "Private data entry '$($Entry.id)' has invalid status '$($Entry.status)'."
        }
        if ($Entry.kind -notin @('file', 'directory')) {
            throw "Private data entry '$($Entry.id)' has invalid kind '$($Entry.kind)'."
        }
        if ($Entry.linkType -notin @('file', 'entry-folder')) {
            throw "Private data entry '$($Entry.id)' has invalid link type '$($Entry.linkType)'."
        }
        $DestinationFull = Resolve-DevKitProjectPath `
            -Value $Entry.destination `
            -ProjectRoot $ProjectRoot `
            -EngineRoot $script:DevKitSourceRoot
        if (-not (Test-DevKitPathWithin -ParentPath $PrivateRoot -ChildPath $DestinationFull)) {
            throw "Private data entry '$($Entry.id)' points outside .devkit/private."
        }
    }
    Write-Host "OK  Private data manifest: $ManifestPath" -ForegroundColor Green
}

function Assert-DevKitGeneratedToolContent {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Tool,
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [Parameter(Mandatory = $true)][string]$WorkspaceRoot,
        [Parameter(Mandatory = $true)]$Config,
        [Parameter(Mandatory = $true)][object[]]$Tools
    )

    $GeneratedRoot = Get-DevKitGeneratedRoot -ProjectRoot $ProjectRoot
    if (-not (Test-Path -LiteralPath $Tool.GeneratedPath -PathType Container)) {
        throw "Generated $($Tool.id) directory is missing: '$($Tool.GeneratedPath)'. Run devkit setup."
    }
    if (-not (Test-Path -LiteralPath $Tool.ConfigTargetPath -PathType Leaf)) {
        throw "Generated $($Tool.id) config is missing: '$($Tool.ConfigTargetPath)'. Run devkit setup."
    }
    if ($Tool.configAdapter -eq 'copy') {
        $ExpectedConfig = Get-DevKitToolConfigSource -Tool $Tool
        if ((Get-DevKitFileHash -Path $Tool.ConfigTargetPath) -ne (Get-DevKitFileHash -Path $ExpectedConfig)) {
            throw "Generated $($Tool.id) config is stale. Run devkit setup."
        }
    }

    if ($Tool.configAdapter -eq 'opencode') {
        $OpenCode = [System.IO.File]::ReadAllText($Tool.ConfigTargetPath) | ConvertFrom-Json
        $ExpectedOpenCode = Get-DevKitOpenCodeConfig -Tool $Tool -WorkspaceRoot $WorkspaceRoot -Config $Config
        if (($OpenCode | ConvertTo-Json -Depth 20) -cne ($ExpectedOpenCode | ConvertTo-Json -Depth 20)) {
            throw "Generated OpenCode config is stale. Run devkit setup."
        }
        if ([string](Get-DevKitProperty -Object $OpenCode -Name 'default_agent' -Default '') -ne 'project-devkit') {
            throw "Generated OpenCode config does not select the project-devkit agent."
        }
        foreach ($RequiredAgent in @('project-devkit', 'project-coder')) {
            if (-not (Test-Path -LiteralPath (Join-Path $Tool.GeneratedPath ($Tool.agentDirectory + '/' + $RequiredAgent + '.md')) -PathType Leaf)) {
                throw "Generated OpenCode $RequiredAgent agent is missing."
            }
        }
        $Permissions = @(Get-DevKitProperty -Object $OpenCode -Name 'permissions' -Default @())
        $HasExternalAsk = $false
        $HasEnvDeny = $false
        foreach ($Rule in $Permissions) {
            $Action = [string](Get-DevKitProperty -Object $Rule -Name 'action' -Default '')
            $Resource = [string](Get-DevKitProperty -Object $Rule -Name 'resource' -Default '')
            $Effect = [string](Get-DevKitProperty -Object $Rule -Name 'effect' -Default '')
            if ($Action -eq 'external_directory' -and $Effect -eq 'ask') {
                $HasExternalAsk = $true
            }
            if ($Action -eq 'read' -and $Resource -eq '*.env' -and $Effect -eq 'deny') {
                $HasEnvDeny = $true
            }
        }
        if (-not $HasExternalAsk) {
            throw "Generated OpenCode config is missing external_directory: ask."
        }
        if (-not $HasEnvDeny) {
            throw "Generated OpenCode config is missing the .env read deny."
        }

        foreach ($PrivateRule in @(Get-DevKitPrivatePermissionRules -WorkspaceRoot $WorkspaceRoot -Config $Config)) {
            $Found = $false
            foreach ($Rule in $Permissions) {
                if ([string](Get-DevKitProperty -Object $Rule -Name 'action' -Default '') -eq [string]$PrivateRule.action -and
                    [string](Get-DevKitProperty -Object $Rule -Name 'resource' -Default '') -eq [string]$PrivateRule.resource -and
                    [string](Get-DevKitProperty -Object $Rule -Name 'effect' -Default '') -eq [string]$PrivateRule.effect) {
                    $Found = $true
                    break
                }
            }
            if (-not $Found) {
                throw "Generated OpenCode config is missing private-data rule: $($PrivateRule.action) $($PrivateRule.resource) $($PrivateRule.effect)"
            }
        }
    }

    Assert-DevKitToolAgentDefinitions -ProjectRoot $ProjectRoot -Tool $Tool
    $SharedSkills = Join-Path $GeneratedRoot 'skills'
    Assert-DevKitManagedDirectoryTree `
        -Path (Join-Path $Tool.GeneratedPath $Tool.skillDirectory) `
        -ExpectedPath $SharedSkills `
        -Label "$($Tool.id) shared skills"

    $ExpectedTopLevel = @{}
    $ExpectedTopLevel[[string]$Tool.agentDirectory] = $true
    $ExpectedTopLevel[[string]$Tool.skillDirectory] = $true
    $ExpectedTopLevel[([string]$Tool.configTarget -split '/')[0]] = $true
    foreach ($Entry in @(Get-DevKitToolOverlayEntries -Tool $Tool)) {
        $TargetPath = Join-Path $Tool.GeneratedPath $Entry.Name
        if ($Entry.Kind -eq 'Directory') {
            Assert-DevKitManagedDirectoryTree -Path $TargetPath -ExpectedPath $Entry.SourcePath -Label "$($Tool.id) overlay $($Entry.Name)"
        }
        else {
            Assert-DevKitManagedFile -Path $TargetPath -ExpectedPath $Entry.SourcePath -Label "$($Tool.id) overlay $($Entry.Name)"
        }
        $ExpectedTopLevel[$Entry.Name] = $true
    }
    foreach ($Item in @(Get-ChildItem -LiteralPath $Tool.GeneratedPath -Force)) {
        if (-not $ExpectedTopLevel.ContainsKey($Item.Name)) {
            throw "Generated $($Tool.id) tool folder contains a stale entry: '$($Item.FullName)'. Run devkit setup."
        }
    }
}

function Invoke-DevKitValidation {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [string]$ConfigPath,
        [switch]$AllowPinDrift
    )

    if ([string]::IsNullOrWhiteSpace($ConfigPath)) {
        $ProjectRoot = Resolve-DevKitProjectRootPath -Path $Path
        $ConfigPath = Join-Path $ProjectRoot '.devkit/config.json'
    }
    else {
        $ProjectRoot = Get-DevKitProjectRoot -Path $Path
    }
    $ConfigPath = Get-DevKitNormalizedPath -Path $ConfigPath
    $Config = Read-DevKitConfig -Path $ConfigPath

    $EngineRoot = Get-DevKitEngineRoot -ProjectRoot $ProjectRoot -Config $Config
    $Compatibility = Assert-DevKitSchemaCompatibility -Config $Config -EngineRoot $EngineRoot
    foreach ($Hint in @($Compatibility.Hints)) {
        Write-Host "WARN $Hint" -ForegroundColor Yellow
    }
    $EngineVersion = Get-DevKitEngineVersion -EngineRoot $EngineRoot
    $ConfiguredVersion = Get-DevKitEngineVersionFromConfig -Config $Config
    if ($ConfiguredVersion -ne $EngineVersion) {
        Write-Host "WARN Config expects engine $ConfiguredVersion, but the installed engine is $EngineVersion." -ForegroundColor Yellow
    }

    $WorkspaceRoot = Get-DevKitWorkspaceRoot -ProjectRoot $ProjectRoot -EngineRoot $EngineRoot -Config $Config
    if (-not (Test-Path -LiteralPath $WorkspaceRoot -PathType Container)) {
        throw "Workspace root is missing: '$WorkspaceRoot'"
    }

    $ProjectGit = Assert-DevKitProjectGitRepository -ProjectRoot $ProjectRoot
    Assert-DevKitPrivateManifest -ProjectRoot $ProjectRoot
    Assert-DevKitInventoryManifest -ProjectRoot $ProjectRoot
    Assert-DevKitSkills -ProjectRoot $ProjectRoot -EngineRoot $EngineRoot

    $GeneratedRoot = Get-DevKitGeneratedRoot -ProjectRoot $ProjectRoot
    $GeneratedAgents = Join-Path $GeneratedRoot 'AGENTS.md'
    if (-not (Test-Path -LiteralPath $GeneratedAgents -PathType Leaf)) {
        throw "Generated AGENTS.md is missing: '$GeneratedAgents'. Run devkit setup."
    }
    $AgentsText = [System.IO.File]::ReadAllText($GeneratedAgents)
    if ($AgentsText -notmatch 'GENERATED by DevKit') {
        throw "Generated AGENTS.md does not contain the DevKit header: '$GeneratedAgents'"
    }
    Write-Host "OK  Generated AGENTS.md: $GeneratedAgents" -ForegroundColor Green

    Assert-DevKitManagedFile -Path (Join-Path $ProjectRoot 'AGENTS.md') -ExpectedPath $GeneratedAgents -Label 'AGENTS.md'

    $GeneratedContext = Join-Path $GeneratedRoot 'WORKSPACE_CONTEXT.md'
    if (Test-Path -LiteralPath $GeneratedContext -PathType Leaf) {
        Assert-DevKitManagedFile -Path (Join-Path $ProjectRoot 'WORKSPACE_CONTEXT.md') -ExpectedPath $GeneratedContext -Label 'WORKSPACE_CONTEXT.md'
    }

    Assert-DevKitGeneratedAgentFolders `
        -ProjectRoot $ProjectRoot `
        -EngineRoot $EngineRoot `
        -Config $Config `
        -Version $EngineVersion

    $ToolRegistry = Read-DevKitToolRegistry -EngineRoot $EngineRoot
    $Tools = @(Get-DevKitResolvedTools -ProjectRoot $ProjectRoot -EngineRoot $EngineRoot -Config $Config -Registry $ToolRegistry)
    Assert-DevKitCanonicalSkills -ProjectRoot $ProjectRoot -Tools $Tools
    Assert-DevKitGeneratedToolRegistry -ProjectRoot $ProjectRoot -Tools $Tools

    foreach ($LegacyName in @('opencode', 'openclaude')) {
        $LegacyPath = Join-Path $GeneratedRoot $LegacyName
        if (Test-Path -LiteralPath $LegacyPath) {
            throw "Legacy generated tool directory is stale: '$LegacyPath'. Run devkit setup."
        }
    }

    foreach ($Tool in $Tools) {
        if (-not $Tool.Enabled) {
            if (Test-Path -LiteralPath $Tool.GeneratedPath) {
                throw "Disabled tool '$($Tool.id)' has a stale generated directory: '$($Tool.GeneratedPath)'. Run devkit setup."
            }
            $RootItem = Get-Item -LiteralPath $Tool.RootPath -Force -ErrorAction SilentlyContinue
            if ($null -ne $RootItem -and (Test-DevKitIsLink -Item $RootItem)) {
                $RootTarget = Get-DevKitLinkTarget -Path $Tool.RootPath
                if ($RootTarget -and (Test-DevKitPathWithin -ParentPath $GeneratedRoot -ChildPath $RootTarget)) {
                    throw "Disabled tool '$($Tool.id)' has a stale managed root link: '$($Tool.RootPath)'. Run devkit setup."
                }
            }
            continue
        }

        Assert-DevKitManagedDirectory -Path $Tool.RootPath -ExpectedPath $Tool.GeneratedPath -Label $Tool.rootLink
        Assert-DevKitGeneratedToolContent `
            -Tool $Tool `
            -ProjectRoot $ProjectRoot `
            -WorkspaceRoot $WorkspaceRoot `
            -Config $Config `
            -Tools $Tools
    }

    $Repositories = @(Get-DevKitProperty -Object $Config -Name 'repositories' -Default @())
    $RepositoryPaths = @()
    foreach ($Repository in $Repositories) {
        $RepositoryInfo = Test-DevKitRepository `
            -Repository $Repository `
            -WorkspaceRoot $WorkspaceRoot `
            -ProjectRoot $ProjectRoot `
            -EngineRoot $EngineRoot `
            -AllowPinDrift:$AllowPinDrift
        $RepositoryPaths += $RepositoryInfo.Path

        $ProfileSource = Get-DevKitRepositoryProfileSource -Repository $Repository -ProjectRoot $ProjectRoot -EngineRoot $EngineRoot
        if (Test-Path -LiteralPath $ProfileSource -PathType Leaf) {
            $RepositoryAgents = Join-Path $RepositoryInfo.Path 'AGENTS.md'
            Assert-DevKitManagedFile -Path $RepositoryAgents -ExpectedPath $ProfileSource -Label "Repository $($RepositoryInfo.Id) AGENTS.md"
            if ($RepositoryInfo.IsGit) {
                Assert-DevKitIgnored -RepositoryPath $RepositoryInfo.Path -RelativePath 'AGENTS.md' -Label "Repository $($RepositoryInfo.Id) AGENTS.md"
            }
        }
        else {
            $ConfiguredProfile = [string](Get-DevKitProperty -Object $Repository -Name 'profile' -Default '')
            if (-not [string]::IsNullOrWhiteSpace($ConfiguredProfile)) {
                throw "Repository '$($RepositoryInfo.Id)' profile not found: '$ProfileSource'"
            }
            Write-Host "WARN Repository '$($RepositoryInfo.Id)' has no profile." -ForegroundColor Yellow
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
            elseif (-not (Test-Path -LiteralPath $DocsTarget)) {
                throw "Private docs target is missing: '$DocsTarget'. Run devkit setup."
            }
            else {
                Write-Host "OK  Private docs: $DocsTarget" -ForegroundColor Green
                if (Test-DevKitGitRepository -Path $WorkspaceRoot) {
                    $Entry = Get-DevKitExcludeEntry -BasePath $WorkspaceRoot -TargetPath $DocsTarget
                    if ($Entry) {
                        Assert-DevKitIgnored -RepositoryPath $WorkspaceRoot -RelativePath $Entry.TrimStart('/') -Label 'Private docs'
                    }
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
            if (-not (Test-Path -LiteralPath $DatasetTarget)) {
                throw "Private dataset target is missing: '$DatasetTarget'. Run devkit setup."
            }
            Write-Host "OK  Private dataset: $DatasetTarget" -ForegroundColor Green
            if (Test-DevKitGitRepository -Path $WorkspaceRoot) {
                $Entry = Get-DevKitExcludeEntry -BasePath $WorkspaceRoot -TargetPath $DatasetTarget
                if ($Entry) {
                    Assert-DevKitIgnored -RepositoryPath $WorkspaceRoot -RelativePath $Entry.TrimStart('/') -Label 'Private dataset'
                }
            }
        }

        $Secrets = @(Get-DevKitProperty -Object $PrivateData -Name 'secrets' -Default @())
        foreach ($Secret in $Secrets) {
            $SecretName = [string]$Secret
            if ([string]::IsNullOrEmpty([System.Environment]::GetEnvironmentVariable($SecretName))) {
                Write-Host "WARN Environment variable is not set: $SecretName" -ForegroundColor Yellow
            }
            else {
                Write-Host "OK  Environment variable is set: $SecretName" -ForegroundColor Green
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
        }
        else {
            if (-not $Folder.SourceExists) {
                if ($Folder.Required) {
                    throw "Folder '$($Folder.Id)' source is missing: '$($Folder.Source)'"
                }
                Write-Host "WARN Folder '$($Folder.Id)' source is missing: '$($Folder.Source)'" -ForegroundColor Yellow
                continue
            }
            if ($Folder.Kind -eq 'Directory') {
                Assert-DevKitManagedDirectory -Path $Folder.Target -ExpectedPath $Folder.Source -Label "Folder '$($Folder.Id)'"
            }
            else {
                Assert-DevKitManagedFile -Path $Folder.Target -ExpectedPath $Folder.Source -Label "Folder '$($Folder.Id)'"
            }
        }

        if ($Folder.Exclude) {
            $GitRoot = Get-DevKitGitRoot -Path (Split-Path -Parent $Folder.Target)
            if ($GitRoot) {
                $Entry = Get-DevKitExcludeEntry -BasePath $GitRoot -TargetPath $Folder.Target
                if ($Entry) {
                    Assert-DevKitIgnored -RepositoryPath $GitRoot -RelativePath $Entry.TrimStart('/') -Label "Folder '$($Folder.Id)'"
                }
            }
        }
    }

    $StatePath = Join-Path $ProjectRoot '.devkit/state.json'
    if (-not (Test-Path -LiteralPath $StatePath -PathType Leaf)) {
        throw "State file is missing: '$StatePath'. Run devkit setup."
    }
    $State = [System.IO.File]::ReadAllText($StatePath) | ConvertFrom-Json
    $ExpectedHash = Get-DevKitGeneratedHash -ProjectRoot $ProjectRoot -EngineRoot $EngineRoot -Config $Config
    $ActualHash = [string](Get-DevKitProperty -Object $State -Name 'configHash' -Default '')
    if ($ActualHash -ne $ExpectedHash) {
        throw "Config, profile or engine changed since the last setup. Run devkit setup."
    }

    if (Test-DevKitGitRepository -Path $WorkspaceRoot) {
        $ManagedRootPaths = @('.devkit', '.devkit/generated', 'AGENTS.md', 'WORKSPACE_CONTEXT.md')
        $ManagedRootPaths += @($Tools | Where-Object { $_.Enabled } | ForEach-Object { [string]$_.rootLink })
        foreach ($ManagedPath in $ManagedRootPaths) {
            if (Test-Path -LiteralPath (Join-Path $ProjectRoot $ManagedPath)) {
                Assert-DevKitIgnored -RepositoryPath $WorkspaceRoot -RelativePath $ManagedPath -Label "Managed root path $ManagedPath"
            }
        }
    }

    Write-Host ''
    $global:LASTEXITCODE = 0
    Write-Host 'DevKit validation passed.' -ForegroundColor Green
}
