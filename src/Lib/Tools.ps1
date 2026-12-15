Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Assert-DevKitToolRegistryRelativePath {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][AllowEmptyString()][string]$Value,
        [Parameter(Mandatory = $true)][string]$Field,
        [Parameter(Mandatory = $true)][string]$RegistryPath
    )

    if ([string]::IsNullOrWhiteSpace($Value)) {
        throw "Tool registry '$RegistryPath' has an empty $Field."
    }
    if ($Value -match '[\x00-\x1f]') {
        throw "Tool registry '$RegistryPath' field $Field contains control characters."
    }
    $Normalized = $Value -replace '\\', '/'
    if ($Normalized.StartsWith('/') -or $Normalized.Contains(':') -or [System.IO.Path]::IsPathRooted($Normalized)) {
        throw "Tool registry '$RegistryPath' field $Field must be a safe relative path: '$Value'."
    }
    foreach ($Segment in @($Normalized -split '/')) {
        if ([string]::IsNullOrWhiteSpace($Segment) -or $Segment -eq '.' -or $Segment -eq '..') {
            throw "Tool registry '$RegistryPath' field $Field is not normalized: '$Value'."
        }
    }
    return $Normalized
}

function Read-DevKitToolRegistry {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$EngineRoot,
        [string]$Path
    )

    if ([string]::IsNullOrWhiteSpace($Path)) {
        $Path = Join-Path $EngineRoot 'templates/tools.json'
    }
    $Path = Get-DevKitNormalizedPath -Path $Path
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "Tool registry not found: '$Path'"
    }
    try {
        $Registry = [System.IO.File]::ReadAllText($Path) | ConvertFrom-Json -ErrorAction Stop
    }
    catch {
        throw "Tool registry '$Path' is not valid JSON. $($_.Exception.Message)"
    }

    $Schema = Get-DevKitProperty -Object $Registry -Name 'schema' -Default 0
    if ($Schema -isnot [int] -and $Schema -isnot [long]) {
        throw "Tool registry '$Path' has a non-integer schema."
    }
    if ([int]$Schema -ne 1) {
        throw "Tool registry '$Path' has unsupported schema '$Schema'. Expected 1."
    }

    $Tools = @(Get-DevKitProperty -Object $Registry -Name 'tools' -Default @())
    if ($Tools.Count -eq 0) {
        throw "Tool registry '$Path' contains no tools."
    }

    $SeenIds = @{}
    $SeenRoots = @{}
    $SeenGeneratedRoots = @{}
    foreach ($Tool in $Tools) {
        $Id = [string](Get-DevKitProperty -Object $Tool -Name 'id' -Default '')
        if ($Id -notmatch '^[a-z0-9][a-z0-9-]*$') {
            throw "Tool registry '$Path' has invalid tool id '$Id'. Use lowercase kebab-case."
        }
        if ($SeenIds.ContainsKey($Id)) {
            throw "Tool registry '$Path' contains duplicate tool id '$Id'."
        }
        $SeenIds[$Id] = $true

        $RootLink = [string](Get-DevKitProperty -Object $Tool -Name 'rootLink' -Default '')
        if ($RootLink -notmatch '^\.[a-z0-9][a-z0-9-]*$') {
            throw "Tool registry '$Path' tool '$Id' has unsafe rootLink '$RootLink'."
        }
        if ($SeenRoots.ContainsKey($RootLink)) {
            throw "Tool registry '$Path' contains duplicate root link '$RootLink'."
        }
        $SeenRoots[$RootLink] = $true

        $GeneratedRoot = Assert-DevKitToolRegistryRelativePath `
            -Value ([string](Get-DevKitProperty -Object $Tool -Name 'generatedRoot' -Default '')) `
            -Field "generatedRoot for tool '$Id'" `
            -RegistryPath $Path
        if ($GeneratedRoot -cne "tools/$Id") {
            throw "Tool registry '$Path' tool '$Id' generatedRoot must be 'tools/$Id'."
        }
        if ($SeenGeneratedRoots.ContainsKey($GeneratedRoot)) {
            throw "Tool registry '$Path' contains duplicate generated root '$GeneratedRoot'."
        }
        $SeenGeneratedRoots[$GeneratedRoot] = $true

        $ConfigTemplate = Assert-DevKitToolRegistryRelativePath `
            -Value ([string](Get-DevKitProperty -Object $Tool -Name 'configTemplate' -Default '')) `
            -Field "configTemplate for tool '$Id'" `
            -RegistryPath $Path
        $ConfigTemplatePath = Join-Path $EngineRoot ('templates/' + $ConfigTemplate)
        if (-not (Test-Path -LiteralPath $ConfigTemplatePath -PathType Leaf)) {
            throw "Tool registry '$Path' tool '$Id' config template is missing: '$ConfigTemplatePath'."
        }

        $ConfigTarget = Assert-DevKitToolRegistryRelativePath `
            -Value ([string](Get-DevKitProperty -Object $Tool -Name 'configTarget' -Default '')) `
            -Field "configTarget for tool '$Id'" `
            -RegistryPath $Path
        $ConfigAdapter = [string](Get-DevKitProperty -Object $Tool -Name 'configAdapter' -Default '')
        if ($ConfigAdapter -notin @('opencode', 'copy')) {
            throw "Tool registry '$Path' tool '$Id' has unknown config adapter '$ConfigAdapter'."
        }

        $AgentDefinition = Assert-DevKitToolRegistryRelativePath `
            -Value ([string](Get-DevKitProperty -Object $Tool -Name 'agentDefinition' -Default '')) `
            -Field "agentDefinition for tool '$Id'" `
            -RegistryPath $Path
        if ($AgentDefinition.Contains('/') -or -not $AgentDefinition.EndsWith('.md', [System.StringComparison]::OrdinalIgnoreCase)) {
            throw "Tool registry '$Path' tool '$Id' agentDefinition must be a Markdown file name."
        }
        $AgentDirectory = Assert-DevKitToolRegistryRelativePath `
            -Value ([string](Get-DevKitProperty -Object $Tool -Name 'agentDirectory' -Default '')) `
            -Field "agentDirectory for tool '$Id'" `
            -RegistryPath $Path
        $SkillDirectory = Assert-DevKitToolRegistryRelativePath `
            -Value ([string](Get-DevKitProperty -Object $Tool -Name 'skillDirectory' -Default '')) `
            -Field "skillDirectory for tool '$Id'" `
            -RegistryPath $Path
        if ($AgentDirectory.Contains('/') -or $SkillDirectory.Contains('/') -or $AgentDirectory -eq $SkillDirectory) {
            throw "Tool registry '$Path' tool '$Id' agentDirectory and skillDirectory must be different single path segments."
        }
        $ConfigFirstSegment = ($ConfigTarget -split '/')[0]
        if ($ConfigFirstSegment -in @($AgentDirectory, $SkillDirectory)) {
            throw "Tool registry '$Path' tool '$Id' configTarget collides with a managed directory."
        }

        $DefaultEnabled = Get-DevKitProperty -Object $Tool -Name 'defaultEnabled'
        if ($DefaultEnabled -isnot [bool]) {
            throw "Tool registry '$Path' tool '$Id' defaultEnabled must be boolean."
        }

        $Tool.rootLink = $RootLink
        $Tool.generatedRoot = $GeneratedRoot
        $Tool.configTemplate = $ConfigTemplate
        $Tool.configTarget = $ConfigTarget
        $Tool.agentDefinition = $AgentDefinition
        $Tool.agentDirectory = $AgentDirectory
        $Tool.skillDirectory = $SkillDirectory
    }

    return $Registry
}

function Get-DevKitResolvedTools {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [Parameter(Mandatory = $true)][string]$EngineRoot,
        [Parameter(Mandatory = $true)]$Config,
        $Registry
    )

    if ($null -eq $Registry) {
        $Registry = Read-DevKitToolRegistry -EngineRoot $EngineRoot
    }
    $ConfigTools = Get-DevKitTools -Config $Config
    $Known = @{}
    foreach ($Tool in @($Registry.tools)) {
        $Known[[string]$Tool.id] = $true
    }
    if ($null -ne $ConfigTools) {
        foreach ($Property in @($ConfigTools.PSObject.Properties)) {
            if ($Property.Value -isnot [bool]) {
                throw "Config tools.$($Property.Name) must be boolean."
            }
            if (-not $Known.ContainsKey([string]$Property.Name) -and [bool]$Property.Value) {
                throw "Config enables unknown tool id '$($Property.Name)'. Add it to templates/tools.json or disable it."
            }
        }
    }

    $Resolved = @()
    foreach ($Tool in @($Registry.tools)) {
        $Enabled = [bool]$Tool.defaultEnabled
        $Property = $null
        if ($null -ne $ConfigTools) {
            $Property = $ConfigTools.PSObject.Properties[[string]$Tool.id]
        }
        if ($null -ne $Property) {
            $Enabled = [bool]$Property.Value
        }

        $GeneratedRoot = Join-Path (Get-DevKitGeneratedRoot -ProjectRoot $ProjectRoot) ($Tool.generatedRoot -replace '/', [System.IO.Path]::DirectorySeparatorChar)
        $ConfigTemplatePath = Join-Path $EngineRoot ('templates/' + $Tool.configTemplate)
        $ConfigTargetPath = Join-Path $GeneratedRoot ($Tool.configTarget -replace '/', [System.IO.Path]::DirectorySeparatorChar)
        $Resolved += [pscustomobject]@{
            id                 = [string]$Tool.id
            rootLink           = [string]$Tool.rootLink
            generatedRoot      = [string]$Tool.generatedRoot
            configTemplate     = [string]$Tool.configTemplate
            configTarget       = [string]$Tool.configTarget
            configAdapter      = [string]$Tool.configAdapter
            agentDefinition    = [string]$Tool.agentDefinition
            agentDirectory     = [string]$Tool.agentDirectory
            skillDirectory     = [string]$Tool.skillDirectory
            defaultEnabled     = [bool]$Tool.defaultEnabled
            Enabled            = $Enabled
            RootPath           = Join-Path $ProjectRoot $Tool.rootLink
            GeneratedPath      = $GeneratedRoot
            ConfigTemplatePath = $ConfigTemplatePath
            ConfigTargetPath   = $ConfigTargetPath
        }
    }
    return @($Resolved)
}

function Get-DevKitRealToolRootTools {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][object[]]$Tools
    )

    $Real = @()
    foreach ($Tool in @($Tools | Where-Object { $_.Enabled })) {
        $Item = Get-Item -LiteralPath $Tool.RootPath -Force -ErrorAction SilentlyContinue
        if ($null -ne $Item -and $Item.PSIsContainer -and -not (Test-DevKitIsLink -Item $Item)) {
            $Real += $Tool
        }
    }
    return @($Real)
}

function Get-DevKitGeneratedToolRegistryModel {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][object[]]$Tools
    )

    $Entries = @()
    foreach ($Tool in @($Tools | Where-Object { $_.Enabled })) {
        $GeneratedRelative = '.devkit/generated/' + ([string]$Tool.generatedRoot)
        $Entries += [pscustomobject][ordered]@{
            id              = [string]$Tool.id
            rootLink        = [string]$Tool.rootLink
            generatedRoot   = $GeneratedRelative
            configPath      = $GeneratedRelative + '/' + [string]$Tool.configTarget
            agentDefinition = [string]$Tool.agentDefinition
            agentDirectory  = [string]$Tool.agentDirectory
            skillDirectory  = [string]$Tool.skillDirectory
            skillsRoot      = '.devkit/generated/skills'
        }
    }
    return [pscustomobject][ordered]@{
        schema = 1
        tools  = @($Entries)
    }
}

function New-DevKitGeneratedToolRegistry {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [Parameter(Mandatory = $true)][object[]]$Tools
    )

    $Model = Get-DevKitGeneratedToolRegistryModel -Tools $Tools
    $Path = Join-Path (Get-DevKitGeneratedRoot -ProjectRoot $ProjectRoot) 'tools.json'
    Write-DevKitConfig -Config $Model -Path $Path
    return $Path
}

function Get-DevKitCanonicalSkillSources {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot
    )

    $Sources = @{}
    $Order = @()
    $InstalledRoot = Join-Path $ProjectRoot '.devkit/skills'
    if (Test-Path -LiteralPath $InstalledRoot -PathType Container) {
        foreach ($Item in @(Get-ChildItem -LiteralPath $InstalledRoot -Directory -Force |
                Where-Object { -not $_.Name.StartsWith('.', [System.StringComparison]::Ordinal) } |
                Sort-Object Name)) {
            if (-not $Sources.ContainsKey($Item.Name)) {
                $Order += $Item.Name
            }
            $Sources[$Item.Name] = $Item.FullName
        }
    }

    $ProfileRoot = Join-Path $ProjectRoot '.devkit/profile/skills'
    if (Test-Path -LiteralPath $ProfileRoot -PathType Container) {
        foreach ($Item in @(Get-ChildItem -LiteralPath $ProfileRoot -Directory | Sort-Object Name)) {
            if (-not $Sources.ContainsKey($Item.Name)) {
                $Order += $Item.Name
            }
            $Sources[$Item.Name] = $Item.FullName
        }
    }

    $Result = @()
    foreach ($Id in $Order) {
        $Result += [pscustomobject]@{
            Id         = $Id
            SourcePath = $Sources[$Id]
        }
    }
    return @($Result)
}

function New-DevKitGeneratedSharedSkills {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot
    )

    $TargetRoot = Join-Path (Get-DevKitGeneratedRoot -ProjectRoot $ProjectRoot) 'skills'
    Clear-DevKitGeneratedDirectory -Path $TargetRoot
    foreach ($Skill in @(Get-DevKitCanonicalSkillSources -ProjectRoot $ProjectRoot)) {
        Set-DevKitLink `
            -LinkPath (Join-Path $TargetRoot $Skill.Id) `
            -TargetPath $Skill.SourcePath `
            -Kind Directory `
            -AllowCopy `
            -Force | Out-Null
    }
    return $TargetRoot
}

function New-DevKitGeneratedToolConfig {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Tool,
        [Parameter(Mandatory = $true)][string]$WorkspaceRoot,
        [Parameter(Mandatory = $true)]$Config
    )

    $Parent = Split-Path -Parent $Tool.ConfigTargetPath
    if (-not (Test-Path -LiteralPath $Parent -PathType Container)) {
        New-Item -ItemType Directory -Path $Parent -Force | Out-Null
    }

    switch ($Tool.configAdapter) {
        'opencode' {
            $Base = [System.IO.File]::ReadAllText($Tool.ConfigTemplatePath) | ConvertFrom-Json
            $Permissions = @(Get-DevKitProperty -Object $Base -Name 'permissions' -Default @())
            foreach ($Rule in @(Get-DevKitPrivatePermissionRules -WorkspaceRoot $WorkspaceRoot -Config $Config)) {
                $Permissions += $Rule
            }
            $Base.permissions = $Permissions
            $Base.default_agent = 'project-devkit'
            $ConfigJson = $Base | ConvertTo-Json -Depth 20
            Write-DevKitTextFile -Path $Tool.ConfigTargetPath -Content ($ConfigJson + [Environment]::NewLine)
        }
        'copy' {
            Copy-Item -LiteralPath $Tool.ConfigTemplatePath -Destination $Tool.ConfigTargetPath -Force
        }
        default {
            throw "Unknown config adapter '$($Tool.configAdapter)' for tool '$($Tool.id)'."
        }
    }
}

function New-DevKitGeneratedToolFolder {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Tool,
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [Parameter(Mandatory = $true)][string]$WorkspaceRoot,
        [Parameter(Mandatory = $true)]$Config
    )

    Clear-DevKitGeneratedDirectory -Path $Tool.GeneratedPath
    New-DevKitGeneratedToolConfig -Tool $Tool -WorkspaceRoot $WorkspaceRoot -Config $Config

    $AgentsTarget = Join-Path $Tool.GeneratedPath $Tool.agentDirectory
    New-Item -ItemType Directory -Path $AgentsTarget -Force | Out-Null
    Add-DevKitGeneratedAgentDefinitionLinks `
        -SourceRoot (Get-DevKitGeneratedAgentsRoot -ProjectRoot $ProjectRoot) `
        -TargetDirectory $AgentsTarget `
        -DefinitionName $Tool.agentDefinition

    if ($Tool.id -eq 'opencode') {
        $ProfileAgents = Join-Path $ProjectRoot '.devkit/profile/agents'
        if (Test-Path -LiteralPath $ProfileAgents -PathType Container) {
            foreach ($File in @(Get-ChildItem -LiteralPath $ProfileAgents -File -Filter '*.md' | Sort-Object Name)) {
                Set-DevKitLink -LinkPath (Join-Path $AgentsTarget $File.Name) -TargetPath $File.FullName -Kind File -AllowCopy -Force | Out-Null
            }
        }
    }

    $SharedSkills = Join-Path (Get-DevKitGeneratedRoot -ProjectRoot $ProjectRoot) 'skills'
    Set-DevKitLink `
        -LinkPath (Join-Path $Tool.GeneratedPath $Tool.skillDirectory) `
        -TargetPath $SharedSkills `
        -Kind Directory `
        -AllowCopy `
        -Force | Out-Null

    return $Tool
}

function New-DevKitGeneratedTools {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [Parameter(Mandatory = $true)][string]$WorkspaceRoot,
        [Parameter(Mandatory = $true)]$Config,
        [Parameter(Mandatory = $true)][object[]]$Tools
    )

    $Generated = @()
    foreach ($Tool in @($Tools | Where-Object { $_.Enabled })) {
        $Generated += New-DevKitGeneratedToolFolder `
            -Tool $Tool `
            -ProjectRoot $ProjectRoot `
            -WorkspaceRoot $WorkspaceRoot `
            -Config $Config
    }
    return @($Generated)
}

function Set-DevKitGeneratedToolRoot {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Tool,
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [switch]$Force
    )

    $Item = Get-Item -LiteralPath $Tool.RootPath -Force -ErrorAction SilentlyContinue
    if ($null -ne $Item -and $Item.PSIsContainer -and -not (Test-DevKitIsLink -Item $Item)) {
        throw (New-DevKitExitException -ExitCode 4 -Message "Real tool directory '$($Tool.RootPath)' requires migration into '.devkit/profile/tools/$($Tool.id)'. The directory was not changed.")
    }

    $RootForce = [bool]$Force
    if ($null -ne $Item -and (Test-DevKitIsLink -Item $Item)) {
        $ExistingTarget = Get-DevKitLinkTarget -Path $Tool.RootPath
        $GeneratedRoot = Get-DevKitGeneratedRoot -ProjectRoot $ProjectRoot
        if ($ExistingTarget -and (Test-DevKitPathWithin -ParentPath $GeneratedRoot -ChildPath $ExistingTarget)) {
            $RootForce = $true
        }
    }
    return Set-DevKitLink -LinkPath $Tool.RootPath -TargetPath $Tool.GeneratedPath -Kind Directory -Force:$RootForce
}

function Remove-DevKitStaleToolLayout {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [Parameter(Mandatory = $true)][object[]]$Tools
    )

    $GeneratedRoot = Get-DevKitGeneratedRoot -ProjectRoot $ProjectRoot
    $ToolsRoot = Join-Path $GeneratedRoot 'tools'
    $Expected = @{}
    foreach ($Tool in @($Tools | Where-Object { $_.Enabled })) {
        $Expected[[string]$Tool.id] = $true
    }
    if (Test-Path -LiteralPath $ToolsRoot -PathType Container) {
        foreach ($Item in @(Get-ChildItem -LiteralPath $ToolsRoot -Force)) {
            if (-not $Expected.ContainsKey($Item.Name)) {
                Remove-DevKitPath -Path $Item.FullName
            }
        }
    }

    foreach ($LegacyName in @('opencode', 'openclaude')) {
        $LegacyPath = Join-Path $GeneratedRoot $LegacyName
        if (Test-Path -LiteralPath $LegacyPath) {
            Remove-DevKitPath -Path $LegacyPath
        }
    }

    foreach ($Tool in @($Tools | Where-Object { -not $_.Enabled })) {
        $Item = Get-Item -LiteralPath $Tool.RootPath -Force -ErrorAction SilentlyContinue
        if ($null -eq $Item) {
            continue
        }
        if (Test-DevKitIsLink -Item $Item) {
            $Target = Get-DevKitLinkTarget -Path $Tool.RootPath
            if ($Target -and (Test-DevKitPathWithin -ParentPath $GeneratedRoot -ChildPath $Target)) {
                Assert-DevKitPathNotTracked -Path $Tool.RootPath
                Remove-DevKitLinkPath -Path $Tool.RootPath
                continue
            }
        }
        Write-Host "Leaving disabled tool root untouched: $($Tool.RootPath)" -ForegroundColor Yellow
    }
}
