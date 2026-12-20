Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Get-DevKitInventoryDevelopmentNames {
    [CmdletBinding()]
    param()

    return @(
        'ROADMAP.md', 'TODO.md', 'TASK.md', 'TASKS.md', 'BACKLOG.md',
        'PLAN.md', 'PLANS.md', 'AGENT.md', 'AGENTS.md', 'CONTEXT.md',
        'WORKSPACE_CONTEXT.md', 'NOTES.md', 'DEV-NOTES.md', 'SCRATCH.md',
        'SCRATCHPAD.md', 'DECISIONS.md', 'IMPLEMENTATION_GUIDE.md',
        'ARCHITECTURE_CHECKLIST.md', '_PLAN.md'
    )
}

function Test-DevKitInventoryDevelopmentName {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Name
    )

    if ($Name -in @(Get-DevKitInventoryDevelopmentNames)) {
        return $true
    }
    return $Name.EndsWith('.private.md', [System.StringComparison]::OrdinalIgnoreCase) -or
        $Name.EndsWith('.local.md', [System.StringComparison]::OrdinalIgnoreCase)
}

function Get-DevKitInventoryRelativePath {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [Parameter(Mandatory = $true)][string]$Path
    )

    return (Get-DevKitRelativePath -RootPath $ProjectRoot -Path $Path) -replace '\\', '/'
}

function Get-DevKitInventoryLinkDisplayTarget {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [Parameter(Mandatory = $true)][string]$TargetPath
    )

    if (Test-DevKitPathWithin -ParentPath $ProjectRoot -ChildPath $TargetPath) {
        return Get-DevKitInventoryRelativePath -ProjectRoot $ProjectRoot -Path $TargetPath
    }
    return $TargetPath
}

function Get-DevKitInventoryManagement {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$RelativePath,
        [Parameter(Mandatory = $true)][string]$Kind,
        [Parameter(Mandatory = $true)][bool]$IsLink
    )

    $Path = $RelativePath -replace '\\', '/'
    if ($Path -eq '.devkit/private/manifest.json') { return 'inventory' }
    if ($Path -eq '.devkit/config.json') { return 'config' }
    if ($Path -eq '.devkit/config.local.json') { return 'local-config' }
    if ($Path -eq '.devkit/.gitignore') { return 'git-ignore' }
    if ($Path -eq '.devkit/state.json') { return 'generated-state' }
    if ($Path -eq '.devkit/skills/lock.json') { return 'skill-lock' }
    if ($Path -eq '.devkit/reports/git.log') { return 'audit' }
    if ($Path -eq '.devkit/profile/AGENTS.md') { return 'agent-instructions' }
    if ($Path -eq '.devkit/profile/CONTEXT.md') { return 'project-context' }
    if ($Path -eq 'AGENTS.md' -or $Path -eq 'WORKSPACE_CONTEXT.md') {
        if ($IsLink) { return 'generated-link' }
        return 'agent-instructions'
    }
    if ($Path -in @('.opencode', '.openclaude')) { return 'generated-link' }
    if ($Path.StartsWith('.devkit/private/.staging/')) { return 'temporary' }
    if ($Path.StartsWith('.devkit/private/') -and $Path.EndsWith('.tmp', [System.StringComparison]::OrdinalIgnoreCase)) { return 'temporary' }
    if ($Path.StartsWith('.devkit/reports/') -and $Path.EndsWith('.tmp', [System.StringComparison]::OrdinalIgnoreCase)) { return 'temporary' }
    if ($Path.StartsWith('.devkit/private/collected/')) { return 'collected' }
    if ($Path.StartsWith('.devkit/private/docs/')) { return 'private-docs' }
    if ($Path.StartsWith('.devkit/private/context/')) { return 'private-docs' }
    if ($Path.StartsWith('.devkit/private/')) { return 'private-source' }
    if ($Path.StartsWith('.devkit/generated/')) { return 'generated' }
    if ($Path.StartsWith('.devkit/engine/')) { return 'runtime-artifact' }
    if ($Path.StartsWith('.devkit/profile/tools/')) { return 'local-overlay' }
    if ($Path.StartsWith('.devkit/profile/tool-templates/')) { return 'tool-template' }
    if ($Path.StartsWith('.devkit/profile/agents/')) { return 'agent-definition' }
    if ($Path.StartsWith('.devkit/profile/repos/')) { return 'agent-definition' }
    if ($Path.StartsWith('.devkit/profile/skills/')) { return 'skill' }
    if ($Path.StartsWith('.devkit/profile/')) { return 'profile-source' }
    if ($Path.StartsWith('.devkit/skills/')) { return 'runtime-artifact' }
    if ($Path.StartsWith('.devkit/backups/')) { return 'backup' }
    if ($Path.StartsWith('.devkit/mounts/')) { return 'mount' }
    if ($Path.StartsWith('.devkit/reports/')) { return 'report' }
    if ($Path.StartsWith('plan/') -or $Path.StartsWith('plans/')) { return 'development-plan' }
    if (Test-DevKitInventoryDevelopmentName -Name (Split-Path -Leaf $Path)) { return 'development-document' }
    return 'project-data'
}

function Get-DevKitInventoryProductRepositoryRoot {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [Parameter(Mandatory = $true)][string]$RelativePath
    )

    $FullPath = Join-Path $ProjectRoot $RelativePath
    $Item = Get-Item -LiteralPath $FullPath -Force -ErrorAction SilentlyContinue
    $PathForGit = $FullPath
    if ($null -ne $Item -and (Test-DevKitIsLink -Item $Item)) {
        $PathForGit = Split-Path -Parent $FullPath
    }
    $RepositoryRoot = Get-DevKitPrivateRepositoryRoot -Path $PathForGit
    $global:LASTEXITCODE = 0
    return $RepositoryRoot
}

function Get-DevKitInventoryGitPathSet {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$RepositoryPath,
        [Parameter(Mandatory = $true)][string[]]$Arguments,
        [AllowEmptyCollection()][string[]]$InputLines = @(),
        [switch]$AllowExitCodeOne,
        [switch]$Z
    )

    if ($Z) {
        $ArgumentResults = @()
        for ($Offset = 0; $Offset -lt $InputLines.Count; $Offset += 100) {
            $End = [Math]::Min($Offset + 99, $InputLines.Count - 1)
            $Chunk = @($InputLines[$Offset..$End])
            $ChunkArguments = @('-c', 'core.quotePath=false', $Arguments[0], '--') + $Chunk
            $ChunkResult = Invoke-DevKitScopedGit -RepositoryPath $RepositoryPath -Arguments $ChunkArguments
            if ($ChunkResult.ExitCode -ne 0 -and (-not $AllowExitCodeOne -or $ChunkResult.ExitCode -ne 1)) {
                throw "Could not inspect Git inventory paths in '$RepositoryPath'. $($ChunkResult.Output -join ' ')"
            }
            $ArgumentResults += $ChunkResult.Output
        }
        $Result = [pscustomobject]@{
            ExitCode = 0
            Output   = $ArgumentResults
        }
    }
    else {
        $Result = Invoke-DevKitScopedGit -RepositoryPath $RepositoryPath -Arguments $Arguments
    }
    if ($Result.ExitCode -ne 0 -and (-not $AllowExitCodeOne -or $Result.ExitCode -ne 1)) {
        throw "Could not inspect Git inventory paths in '$RepositoryPath'. $($Result.Output -join ' ')"
    }
    $Set = @{}
    foreach ($Line in $Result.Output) {
        $Value = ([string]$Line).Trim() -replace '\\', '/'
        if (-not [string]::IsNullOrWhiteSpace($Value)) {
            $Set[$Value] = $true
        }
    }
    return $Set
}

function Get-DevKitInventorySafeGitPath {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [Parameter(Mandatory = $true)]$Item
    )

    $FullPath = [string]$Item.FullName
    if (Test-DevKitIsLink -Item (Get-Item -LiteralPath $FullPath -Force)) {
        return $FullPath
    }
    $Current = Split-Path -Parent $FullPath
    $LinkPath = ''
    while (-not [string]::IsNullOrWhiteSpace($Current)) {
        if (Test-DevKitSamePath -FirstPath $Current -SecondPath $ProjectRoot) {
            break
        }
        $ItemInfo = Get-Item -LiteralPath $Current -Force -ErrorAction SilentlyContinue
        if ($null -ne $ItemInfo -and (Test-DevKitIsLink -Item $ItemInfo)) {
            $LinkPath = $Current
        }
        $Parent = Split-Path -Parent $Current
        if ($Parent -eq $Current) {
            break
        }
        $Current = $Parent
    }
    if (-not [string]::IsNullOrWhiteSpace($LinkPath)) {
        return $LinkPath
    }
    return $FullPath
}

function Get-DevKitInventoryGitContext {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [Parameter(Mandatory = $true)][object[]]$Items
    )

    $DevKitRepository = Join-Path $ProjectRoot '.devkit'
    $DevKitPaths = @($Items | Where-Object { $_.Path.StartsWith('.devkit/') } | ForEach-Object {
            $SafePath = Get-DevKitInventorySafeGitPath -ProjectRoot $ProjectRoot -Item $_
            $SafePath.Substring((Join-Path $ProjectRoot '.devkit').Length + 1) -replace '\\', '/'
        })
    $DevKitTracked = Get-DevKitInventoryGitPathSet -RepositoryPath $DevKitRepository -Arguments @('ls-files')
    $DevKitIgnored = Get-DevKitInventoryGitPathSet -RepositoryPath $DevKitRepository -Arguments @('check-ignore', '--stdin') -InputLines $DevKitPaths -AllowExitCodeOne -Z

    $ItemRoots = @{}
    $ItemGitPaths = @{}
    $Groups = @{}
    foreach ($Item in $Items) {
        if ($Item.Path.StartsWith('.devkit/')) {
            continue
        }
        $Root = Get-DevKitInventoryProductRepositoryRoot -ProjectRoot $ProjectRoot -RelativePath $Item.Path
        if ([string]::IsNullOrWhiteSpace($Root)) {
            continue
        }
        $ItemRoots[$Item.Path] = $Root
        $SafePath = Get-DevKitInventorySafeGitPath -ProjectRoot $ProjectRoot -Item $Item
        $GitPath = (Get-DevKitRelativePath -RootPath $Root -Path $SafePath) -replace '\\', '/'
        $ItemGitPaths[$Item.Path] = $GitPath
        if (-not $Groups.ContainsKey($Root)) {
            $Groups[$Root] = New-Object System.Collections.ArrayList
        }
        $null = $Groups[$Root].Add($GitPath)
    }

    $ProductTracked = @{}
    $ProductIgnored = @{}
    foreach ($Root in $Groups.Keys) {
        $ProductTracked[$Root] = Get-DevKitInventoryGitPathSet -RepositoryPath $Root -Arguments @('ls-files')
        $ProductIgnored[$Root] = Get-DevKitInventoryGitPathSet -RepositoryPath $Root -Arguments @('check-ignore', '--stdin') -InputLines @($Groups[$Root]) -AllowExitCodeOne -Z
    }

    return [pscustomobject]@{
        DevKitTracked  = $DevKitTracked
        DevKitIgnored  = $DevKitIgnored
        ItemRoots      = $ItemRoots
        ItemGitPaths   = $ItemGitPaths
        ProductTracked = $ProductTracked
        ProductIgnored = $ProductIgnored
    }
}

function Get-DevKitInventoryTracking {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [Parameter(Mandatory = $true)][string]$RelativePath,
        [string[]]$ExpectedTrackedPaths = @(),
        $GitContext
    )

    if ($RelativePath -in $ExpectedTrackedPaths) {
        return 'devkit-tracked'
    }
    if ($null -ne $GitContext) {
        if ($RelativePath.StartsWith('.devkit/')) {
            $Relative = $RelativePath.Substring('.devkit/'.Length)
            if ($GitContext.DevKitTracked.ContainsKey($Relative)) {
                return 'devkit-tracked'
            }
            if ($GitContext.DevKitIgnored.ContainsKey($Relative)) {
                return 'devkit-ignored'
            }
            return 'unclassified'
        }
        if ($GitContext.ItemRoots.ContainsKey($RelativePath)) {
            $Root = $GitContext.ItemRoots[$RelativePath]
            $GitPath = $GitContext.ItemGitPaths[$RelativePath]
            if ($GitContext.ProductTracked[$Root].ContainsKey($GitPath)) {
                return 'product-tracked-violation'
            }
            if ($GitContext.ProductIgnored[$Root].ContainsKey($GitPath)) {
                return 'product-excluded'
            }
        }
        return 'unclassified'
    }
    if ($RelativePath.StartsWith('.devkit/')) {
        $RepositoryPath = Join-Path $ProjectRoot '.devkit'
        $Relative = $RelativePath.Substring('.devkit/'.Length)
        if (Test-DevKitGitTracked -RepositoryPath $RepositoryPath -RelativePath $Relative) {
            return 'devkit-tracked'
        }
        if (Test-DevKitGitIgnored -RepositoryPath $RepositoryPath -RelativePath $Relative) {
            return 'devkit-ignored'
        }
        return 'unclassified'
    }

    $RepositoryRoot = Get-DevKitInventoryProductRepositoryRoot -ProjectRoot $ProjectRoot -RelativePath $RelativePath
    if (-not [string]::IsNullOrWhiteSpace($RepositoryRoot)) {
        $Tracked = Invoke-DevKitScopedGit -RepositoryPath $RepositoryRoot -Arguments @('ls-files', '--error-unmatch', '--', $RelativePath)
        if ($Tracked.ExitCode -eq 0) {
            return 'product-tracked-violation'
        }
        if (Test-DevKitGitIgnored -RepositoryPath $RepositoryRoot -RelativePath $RelativePath) {
            return 'product-excluded'
        }
    }
    return 'unclassified'
}

function Get-DevKitInventoryTreeItems {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [Parameter(Mandatory = $true)][string]$Root,
        [Parameter(Mandatory = $true)][string]$RelativeBase,
        [int]$Depth = 0
    )

    if ($Depth -gt 64 -or -not (Test-Path -LiteralPath $Root -PathType Container)) {
        return @()
    }
    $Items = @()
    foreach ($Item in @(Get-ChildItem -LiteralPath $Root -Force | Sort-Object Name)) {
        if ($Item.Name -eq '.git') {
            continue
        }
        $Relative = if ([string]::IsNullOrWhiteSpace($RelativeBase)) { $Item.Name } else { $RelativeBase + '/' + $Item.Name }
        if ($Relative -eq '.devkit/sync' -and $Item.PSIsContainer -and -not (Test-DevKitIsLink -Item $Item)) {
            continue
        }
        $IsLink = Test-DevKitIsLink -Item $Item
        $Kind = if ($Item.PSIsContainer) { 'directory' } else { 'file' }
        if ($IsLink) {
            $Kind = if ($Item.PSIsContainer) { 'directory-link' } else { 'file-link' }
        }
        $Target = ''
        if ($IsLink) {
            $RawTarget = Get-DevKitLinkTarget -Path $Item.FullName
            if ($RawTarget) {
                $Target = Get-DevKitInventoryLinkDisplayTarget -ProjectRoot $ProjectRoot -TargetPath $RawTarget
            }
        }
        if (-not $Item.PSIsContainer -or $IsLink) {
            $Items += [pscustomobject]@{
                Path   = $Relative
                FullName = $Item.FullName
                Kind   = $Kind
                Target = $Target
            }
        }
        if ($Item.PSIsContainer -and -not $IsLink) {
            $Items += @(Get-DevKitInventoryTreeItems -ProjectRoot $ProjectRoot -Root $Item.FullName -RelativeBase $Relative -Depth ($Depth + 1))
        }
    }
    return @($Items)
}

function Get-DevKitInventoryConfiguredItems {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        $Config,
        [switch]$AllowPinDrift
    )

    $Items = @()
    if ($null -eq $Config) {
        return $Items
    }
    $EngineRoot = Get-DevKitEngineRoot -ProjectRoot $ProjectRoot -Config $Config
    $WorkspaceRoot = Get-DevKitWorkspaceRoot -ProjectRoot $ProjectRoot -EngineRoot $EngineRoot -Config $Config
    $PrivateData = Get-DevKitPrivateData -Config $Config
    if ($null -ne $PrivateData) {
        $Docs = Get-DevKitProperty -Object $PrivateData -Name 'docs'
        if ($null -ne $Docs) {
            $TargetValue = [string](Get-DevKitProperty -Object $Docs -Name 'target' -Default '')
            if (-not [string]::IsNullOrWhiteSpace($TargetValue)) {
                $Target = Get-DevKitPrivateTargetPath -TargetValue $TargetValue -BasePath $WorkspaceRoot -ProjectRoot $ProjectRoot -EngineRoot $EngineRoot
                $Item = Get-Item -LiteralPath $Target -Force -ErrorAction SilentlyContinue
                if ($null -ne $Item) {
                    $IsLink = Test-DevKitIsLink -Item $Item
                    $RawTarget = if ($IsLink) { Get-DevKitLinkTarget -Path $Target } else { '' }
                    $Items += [pscustomobject]@{
                        Path = Get-DevKitInventoryRelativePath -ProjectRoot $ProjectRoot -Path $Target
                        FullName = $Item.FullName
                        Kind = if ($IsLink) { if ($Item.PSIsContainer) { 'directory-link' } else { 'file-link' } } elseif ($Item.PSIsContainer) { 'directory' } else { 'file' }
                        Target = if ($RawTarget) { Get-DevKitInventoryLinkDisplayTarget -ProjectRoot $ProjectRoot -TargetPath $RawTarget } else { '' }
                        Management = 'private-docs-target'
                    }
                }
            }
        }
        foreach ($Dataset in @(Get-DevKitProperty -Object $PrivateData -Name 'datasets' -Default @())) {
            $TargetValue = [string](Get-DevKitProperty -Object $Dataset -Name 'target' -Default '')
            if ([string]::IsNullOrWhiteSpace($TargetValue)) {
                continue
            }
            $Target = Get-DevKitPrivateTargetPath -TargetValue $TargetValue -BasePath $WorkspaceRoot -ProjectRoot $ProjectRoot -EngineRoot $EngineRoot
            $Item = Get-Item -LiteralPath $Target -Force -ErrorAction SilentlyContinue
            if ($null -eq $Item) {
                continue
            }
            $IsLink = Test-DevKitIsLink -Item $Item
            $RawTarget = if ($IsLink) { Get-DevKitLinkTarget -Path $Target } else { '' }
            $Items += [pscustomobject]@{
                Path = Get-DevKitInventoryRelativePath -ProjectRoot $ProjectRoot -Path $Target
                FullName = $Item.FullName
                Kind = if ($IsLink) { if ($Item.PSIsContainer) { 'directory-link' } else { 'file-link' } } elseif ($Item.PSIsContainer) { 'directory' } else { 'file' }
                Target = if ($RawTarget) { Get-DevKitInventoryLinkDisplayTarget -ProjectRoot $ProjectRoot -TargetPath $RawTarget } else { '' }
                Management = 'mount'
            }
        }
    }

    foreach ($Repository in @(Get-DevKitProperty -Object $Config -Name 'repositories' -Default @())) {
        $Info = Test-DevKitRepository -Repository $Repository -WorkspaceRoot $WorkspaceRoot -ProjectRoot $ProjectRoot -EngineRoot $EngineRoot -AllowPinDrift:$AllowPinDrift
        $Profile = Get-DevKitRepositoryProfileSource -Repository $Repository -ProjectRoot $ProjectRoot -EngineRoot $EngineRoot
        if (-not (Test-Path -LiteralPath $Profile -PathType Leaf)) {
            continue
        }
        $Target = Join-Path $Info.Path 'AGENTS.md'
        $Item = Get-Item -LiteralPath $Target -Force -ErrorAction SilentlyContinue
        if ($null -eq $Item) {
            continue
        }
        $IsLink = Test-DevKitIsLink -Item $Item
        $RawTarget = if ($IsLink) { Get-DevKitLinkTarget -Path $Target } else { '' }
        $Items += [pscustomobject]@{
            Path = Get-DevKitInventoryRelativePath -ProjectRoot $ProjectRoot -Path $Target
            FullName = $Item.FullName
            Kind = if ($IsLink) { 'file-link' } else { 'file' }
            Target = if ($RawTarget) { Get-DevKitInventoryLinkDisplayTarget -ProjectRoot $ProjectRoot -TargetPath $RawTarget } else { '' }
            Management = 'generated-link'
        }
    }
    return @($Items)
}

function Get-DevKitInventoryItems {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        $Config,
        $Manifest,
        [switch]$AllowPinDrift
    )

    $Items = @()
    $DevKitRoot = Join-Path $ProjectRoot '.devkit'
    if (Test-Path -LiteralPath $DevKitRoot -PathType Container) {
        $Items += @(Get-DevKitInventoryTreeItems -ProjectRoot $ProjectRoot -Root $DevKitRoot -RelativeBase '.devkit')
    }

    foreach ($Item in @(Get-ChildItem -LiteralPath $ProjectRoot -File -Force | Sort-Object Name)) {
        if (-not (Test-DevKitInventoryDevelopmentName -Name $Item.Name)) {
            continue
        }
        $IsLink = Test-DevKitIsLink -Item $Item
        $Kind = if ($IsLink) { 'file-link' } else { 'file' }
        $Target = ''
        if ($IsLink) {
            $RawTarget = Get-DevKitLinkTarget -Path $Item.FullName
            if ($RawTarget) {
                $Target = Get-DevKitInventoryLinkDisplayTarget -ProjectRoot $ProjectRoot -TargetPath $RawTarget
            }
        }
        $Items += [pscustomobject]@{
            Path   = $Item.Name
            FullName = $Item.FullName
            Kind   = $Kind
            Target = $Target
        }
    }

    foreach ($Name in @('docs', 'doc', 'documentation', 'wiki', 'adr', 'rfcs', 'specs', 'design')) {
        $Root = Join-Path $ProjectRoot $Name
        if (Test-Path -LiteralPath $Root -PathType Container) {
            $Candidates = @(Get-DevKitInventoryTreeItems -ProjectRoot $ProjectRoot -Root $Root -RelativeBase $Name)
            $Items += @($Candidates | Where-Object { Test-DevKitInventoryDevelopmentName -Name (Split-Path -Leaf $_.Path) })
        }
    }

    foreach ($Name in @('plan', 'plans')) {
        $Root = Join-Path $ProjectRoot $Name
        if (Test-Path -LiteralPath $Root -PathType Container) {
            $Items += @(Get-DevKitInventoryTreeItems -ProjectRoot $ProjectRoot -Root $Root -RelativeBase $Name)
        }
    }

    foreach ($Name in @('.opencode', '.openclaude')) {
        $Path = Join-Path $ProjectRoot $Name
        $Item = Get-Item -LiteralPath $Path -Force -ErrorAction SilentlyContinue
        if ($null -eq $Item) {
            continue
        }
        $IsLink = Test-DevKitIsLink -Item $Item
        if ($IsLink) {
            $RawTarget = Get-DevKitLinkTarget -Path $Path
            $Target = ''
            if ($RawTarget) {
                $Target = Get-DevKitInventoryLinkDisplayTarget -ProjectRoot $ProjectRoot -TargetPath $RawTarget
            }
            $Items += [pscustomobject]@{
                Path   = $Name
                FullName = $Item.FullName
                Kind   = 'directory-link'
                Target = $Target
            }
        }
        else {
            $Items += @(Get-DevKitInventoryTreeItems -ProjectRoot $ProjectRoot -Root $Path -RelativeBase $Name)
        }
    }

    $Items += @(Get-DevKitInventoryConfiguredItems -ProjectRoot $ProjectRoot -Config $Config -AllowPinDrift:$AllowPinDrift)
    foreach ($Recorded in @(Get-DevKitProperty -Object $Manifest -Name 'inventory' -Default @())) {
        $RecordedPath = Join-Path $ProjectRoot $Recorded.path
        $RecordedItem = Get-Item -LiteralPath $RecordedPath -Force -ErrorAction SilentlyContinue
        if ($null -eq $RecordedItem) {
            continue
        }
        $IsLink = Test-DevKitIsLink -Item $RecordedItem
        $RawTarget = if ($IsLink) { Get-DevKitLinkTarget -Path $RecordedPath } else { '' }
        $Items += [pscustomobject]@{
            Path = [string]$Recorded.path
            FullName = $RecordedItem.FullName
            Kind = if ($IsLink) { if ($RecordedItem.PSIsContainer) { 'directory-link' } else { 'file-link' } } elseif ($RecordedItem.PSIsContainer) { 'directory' } else { 'file' }
            Target = if ($RawTarget) { Get-DevKitInventoryLinkDisplayTarget -ProjectRoot $ProjectRoot -TargetPath $RawTarget } else { '' }
        }
    }
    foreach ($Collected in @(Get-DevKitPrivateEntries -Manifest $Manifest)) {
        if ([string]::IsNullOrWhiteSpace($Collected.source)) {
            continue
        }
        $SourcePath = Join-Path $ProjectRoot $Collected.source
        $SourceItem = Get-Item -LiteralPath $SourcePath -Force -ErrorAction SilentlyContinue
        if ($null -eq $SourceItem) {
            continue
        }
        $IsLink = Test-DevKitIsLink -Item $SourceItem
        $RawTarget = if ($IsLink) { Get-DevKitLinkTarget -Path $SourcePath } else { '' }
        $Items += [pscustomobject]@{
            Path = $Collected.source
            FullName = $SourceItem.FullName
            Kind = if ($IsLink) { if ($SourceItem.PSIsContainer) { 'directory-link' } else { 'file-link' } } elseif ($SourceItem.PSIsContainer) { 'directory' } else { 'file' }
            Target = if ($RawTarget) { Get-DevKitInventoryLinkDisplayTarget -ProjectRoot $ProjectRoot -TargetPath $RawTarget } else { '' }
        }
    }
    $Preferred = @{}
    $Order = @()
    foreach ($Item in $Items) {
        $Key = $Item.Path + '|' + $Item.Kind
        if (-not $Preferred.ContainsKey($Key)) {
            $Preferred[$Key] = $Item
            $Order += $Key
            continue
        }
        $Existing = $Preferred[$Key]
        $ExistingManagement = [string](Get-DevKitProperty -Object $Existing -Name 'Management' -Default '')
        $ItemManagement = [string](Get-DevKitProperty -Object $Item -Name 'Management' -Default '')
        if ([string]::IsNullOrWhiteSpace($ExistingManagement) -and -not [string]::IsNullOrWhiteSpace($ItemManagement)) {
            $Preferred[$Key] = $Item
        }
    }
    return @($Order | ForEach-Object { $Preferred[$_] })
}

function Get-DevKitInventoryEntry {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [Parameter(Mandatory = $true)]$Item,
        [Parameter(Mandatory = $true)][hashtable]$CollectedByDestination,
        [Parameter(Mandatory = $true)][hashtable]$CollectedBySource,
        [Parameter(Mandatory = $true)][hashtable]$RecordedByPath,
        [string[]]$ExpectedTrackedPaths = @(),
        $GitContext
    )

    $RelativePath = $Item.Path -replace '\\', '/'
    $Management = if (-not [string]::IsNullOrWhiteSpace([string](Get-DevKitProperty -Object $Item -Name 'Management' -Default ''))) {
        [string]$Item.Management
    }
    else {
        Get-DevKitInventoryManagement -RelativePath $RelativePath -Kind $Item.Kind -IsLink ($Item.Kind -in @('file-link', 'directory-link'))
    }
    $Tracking = Get-DevKitInventoryTracking -ProjectRoot $ProjectRoot -RelativePath $RelativePath -ExpectedTrackedPaths $ExpectedTrackedPaths -GitContext $GitContext
    $Id = 'inv_' + (Get-DevKitStringHash -Value $RelativePath).Substring(0, 12)
    $GroupId = ''
    if ($CollectedByDestination.ContainsKey($RelativePath)) {
        $Collected = $CollectedByDestination[$RelativePath]
        $Id = [string]$Collected.id
        $GroupId = [string]$Collected.id
        $Management = 'collected'
    }
    elseif ($CollectedBySource.ContainsKey($RelativePath)) {
        $Collected = $CollectedBySource[$RelativePath]
        $Id = [string]$Collected.id + ':source'
        $GroupId = [string]$Collected.id
        $Management = 'collected-source'
    }

    if ($RecordedByPath.ContainsKey($RelativePath)) {
        $Recorded = $RecordedByPath[$RelativePath]
        if ($Recorded.tracking -eq 'external-link' -and $Item.Kind -in @('file-link', 'directory-link')) {
            $Tracking = 'external-link'
        }
    }

    $Hash = ''
    $Size = [long]0
    if ($Item.Kind -eq 'file') {
        $File = Get-Item -LiteralPath $Item.FullName -Force
        $Size = if ($RelativePath -eq '.devkit/private/manifest.json') { [long]0 } else { [long]$File.Length }
        if ($Management -in @('config', 'agent-instructions', 'project-context', 'agent-definition', 'skill', 'skill-lock', 'tool-template', 'profile-source', 'private-source', 'private-docs', 'collected', 'development-document', 'development-plan', 'report')) {
            $Hash = Get-DevKitFileHash -Path $Item.FullName
        }
    }

    return [pscustomobject][ordered]@{
        id         = $Id
        path       = $RelativePath
        kind       = [string]$Item.Kind
        class      = $Management
        management = $Management
        tracking   = $Tracking
        scope      = if ($Tracking -eq 'devkit-tracked') { 'shared' } else { 'machine' }
        target     = [string]$Item.Target
        groupId    = $GroupId
        sha256     = $Hash
        size       = $Size
    }
}

function Get-DevKitLiveInventory {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [Parameter(Mandatory = $true)]$Manifest,
        $Config,
        [string[]]$ExpectedTrackedPaths = @(),
        [switch]$AllowPinDrift
    )

    $CollectedByDestination = @{}
    $CollectedBySource = @{}
    foreach ($Collected in @(Get-DevKitPrivateEntries -Manifest $Manifest)) {
        if (-not [string]::IsNullOrWhiteSpace($Collected.destination)) {
            $CollectedByDestination[$Collected.destination] = $Collected
        }
        if (-not [string]::IsNullOrWhiteSpace($Collected.source)) {
            $CollectedBySource[$Collected.source] = $Collected
        }
    }

    $RecordedByPath = @{}
    foreach ($Entry in @(Get-DevKitProperty -Object $Manifest -Name 'inventory' -Default @())) {
        $RecordedByPath[[string]$Entry.path] = $Entry
    }
    $Items = @(Get-DevKitInventoryItems -ProjectRoot $ProjectRoot -Config $Config -Manifest $Manifest -AllowPinDrift:$AllowPinDrift)
    $GitContext = Get-DevKitInventoryGitContext -ProjectRoot $ProjectRoot -Items $Items
    $Entries = @()
    foreach ($Item in $Items) {
        $Entries += Get-DevKitInventoryEntry `
            -ProjectRoot $ProjectRoot `
            -Item $Item `
            -CollectedByDestination $CollectedByDestination `
            -CollectedBySource $CollectedBySource `
            -RecordedByPath $RecordedByPath `
            -ExpectedTrackedPaths $ExpectedTrackedPaths `
            -GitContext $GitContext
    }
    return @($Entries | Sort-Object -Property path, kind -Unique)
}

function Resolve-DevKitInventoryRegistrationPath {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [Parameter(Mandatory = $true)][AllowEmptyString()][string]$Path
    )

    $Value = $Path.Trim()
    if ([string]::IsNullOrWhiteSpace($Value) -or $Value -match '[\x00-\x1f]') {
        throw (New-DevKitExitException -ExitCode 4 -Message 'Inventory registration requires a safe project-relative path.')
    }
    $Normalized = $Value -replace '\\', '/'
    if ([System.IO.Path]::IsPathRooted($Normalized) -or $Normalized.Contains(':') -or $Normalized -match '(^|/)\.\.(/|$)') {
        throw (New-DevKitExitException -ExitCode 4 -Message "Inventory path must stay inside the project: '$Path'")
    }
    $FullPath = Get-DevKitNormalizedPath -Path (Join-Path $ProjectRoot $Normalized)
    if (-not (Test-DevKitPathWithin -ParentPath $ProjectRoot -ChildPath $FullPath)) {
        throw (New-DevKitExitException -ExitCode 4 -Message "Inventory path must stay inside the project: '$Path'")
    }
    if ($Normalized -match '(^|/)\.git(/|$)') {
        throw (New-DevKitExitException -ExitCode 4 -Message 'Refusing to register Git metadata.')
    }
    return $FullPath
}

function New-DevKitInventoryRegistration {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][ValidateSet('devkit-tracked', 'devkit-ignored', 'product-excluded', 'external-link')][string]$Tracking
    )

    $FullPath = Resolve-DevKitInventoryRegistrationPath -ProjectRoot $ProjectRoot -Path $Path
    $Item = Get-Item -LiteralPath $FullPath -Force -ErrorAction SilentlyContinue
    if ($null -eq $Item) {
        throw (New-DevKitExitException -ExitCode 4 -Message "Inventory path not found: '$FullPath'")
    }
    $IsLink = Test-DevKitIsLink -Item $Item
    if ($IsLink -and -not $Item.PSIsContainer) {
        $Items = @([pscustomobject]@{ FullName = $Item.FullName; Kind = 'file-link' })
    }
    elseif ($IsLink) {
        $Items = @([pscustomobject]@{ FullName = $Item.FullName; Kind = 'directory-link' })
    }
    elseif (-not $Item.PSIsContainer) {
        $Items = @([pscustomobject]@{ FullName = $Item.FullName; Kind = 'file' })
    }
    else {
        $Items = @(Get-DevKitInventoryTreeItems -ProjectRoot $ProjectRoot -Root $FullPath -RelativeBase '')
    }
    if ($Items.Count -eq 0) {
        throw (New-DevKitExitException -ExitCode 4 -Message "No files found to register under '$FullPath'.")
    }

    $RelativePaths = @()
    foreach ($InventoryItem in $Items) {
        $Leaf = Split-Path -Leaf $InventoryItem.FullName
        $Reason = Get-DevKitPrivateSensitiveReason -Name $Leaf
        if (-not [string]::IsNullOrWhiteSpace($Reason)) {
            throw (New-DevKitExitException -ExitCode 4 -Message "Refusing to register '$Leaf': $Reason.")
        }
        $Relative = Get-DevKitInventoryRelativePath -ProjectRoot $ProjectRoot -Path $InventoryItem.FullName
        $RelativePaths += $Relative
        $CurrentTracking = Get-DevKitInventoryTracking -ProjectRoot $ProjectRoot -RelativePath $Relative
        if ($CurrentTracking -eq 'product-tracked-violation') {
            throw (New-DevKitExitException -ExitCode 4 -Message "Refusing to register a product-tracked private candidate: '$Relative'. Untrack it first.")
        }
    }

    switch ($Tracking) {
        'devkit-tracked' {
            foreach ($Relative in $RelativePaths) {
                if (-not $Relative.StartsWith('.devkit/')) {
                    throw (New-DevKitExitException -ExitCode 4 -Message "devkit-tracked registration requires a path under .devkit; use private collect or product-excluded for '$Relative'.")
                }
                $CurrentTracking = Get-DevKitInventoryTracking -ProjectRoot $ProjectRoot -RelativePath $Relative
                if ($CurrentTracking -eq 'devkit-ignored') {
                    throw (New-DevKitExitException -ExitCode 4 -Message "Cannot mark '$Relative' as devkit-tracked because it is explicitly ignored. Reconcile the ignore rule first.")
                }
            }
        }
        'devkit-ignored' {
            $RepositoryPath = Join-Path $ProjectRoot '.devkit'
            $Entries = @()
            foreach ($Relative in $RelativePaths) {
                if (-not $Relative.StartsWith('.devkit/')) {
                    throw (New-DevKitExitException -ExitCode 4 -Message "devkit-ignored registration requires a path under .devkit: '$Relative'")
                }
                $CurrentTracking = Get-DevKitInventoryTracking -ProjectRoot $ProjectRoot -RelativePath $Relative
                if ($CurrentTracking -eq 'devkit-tracked') {
                    throw (New-DevKitExitException -ExitCode 4 -Message "Cannot ignore a file already tracked by DevKit Git: '$Relative'. Untrack it first.")
                }
                $Entries += '/' + $Relative.Substring('.devkit/'.Length)
            }
            $null = Add-DevKitProjectGitIgnoreEntries -RepositoryPath $RepositoryPath -Entries $Entries
        }
        'product-excluded' {
            $ExcludeGroups = @{}
            foreach ($Relative in $RelativePaths) {
                if ($Relative.StartsWith('.devkit/')) {
                    continue
                }
                $RepositoryRoot = Get-DevKitInventoryProductRepositoryRoot -ProjectRoot $ProjectRoot -RelativePath $Relative
                if ([string]::IsNullOrWhiteSpace($RepositoryRoot)) {
                    throw (New-DevKitExitException -ExitCode 4 -Message "Cannot exclude '$Relative' because no product Git repository was found.")
                }
                $Full = Join-Path $ProjectRoot $Relative
                if (-not $ExcludeGroups.ContainsKey($RepositoryRoot)) {
                    $ExcludeGroups[$RepositoryRoot] = @()
                }
                $ExcludeGroups[$RepositoryRoot] += Get-DevKitExcludeEntry -BasePath $RepositoryRoot -TargetPath $Full
            }
            if ($ExcludeGroups.Count -eq 0) {
                throw (New-DevKitExitException -ExitCode 4 -Message 'product-excluded registration requires a path outside .devkit.')
            }
            foreach ($RepositoryRoot in $ExcludeGroups.Keys) {
                $null = Add-DevKitGitExcludeEntries -RepositoryPath $RepositoryRoot -Entries $ExcludeGroups[$RepositoryRoot]
            }
        }
        'external-link' {
            if (-not $IsLink) {
                throw (New-DevKitExitException -ExitCode 4 -Message 'external-link registration requires an existing file or directory link.')
            }
        }
    }

    $Manifest = New-DevKitInventoryScan -ProjectRoot $ProjectRoot
    if ($Tracking -eq 'external-link') {
        foreach ($Entry in @($Manifest.inventory)) {
            if ($Entry.path -in $RelativePaths) {
                $Entry.tracking = 'external-link'
            }
        }
        Write-DevKitPrivateManifest -ProjectRoot $ProjectRoot -Manifest $Manifest
    }
    Write-Host "OK  Registered $($RelativePaths.Count) inventory entries as $Tracking (no commit)." -ForegroundColor Green
    return [pscustomobject]@{
        Path    = $Path
        Tracking = $Tracking
        Count   = $RelativePaths.Count
        Manifest = $Manifest
    }
}

function New-DevKitInventoryScan {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [string[]]$ExpectedTrackedPaths = @()
    )

    $Manifest = Read-DevKitPrivateManifest -ProjectRoot $ProjectRoot -AllowMissing
    $Config = Read-DevKitConfig -Path (Join-Path $ProjectRoot '.devkit/config.json')
    $Manifest.schema = 3
    $Inventory = @(Get-DevKitLiveInventory -ProjectRoot $ProjectRoot -Manifest $Manifest -Config $Config -ExpectedTrackedPaths $ExpectedTrackedPaths)
    if ($null -ne $Manifest.PSObject.Properties['inventory']) {
        $Manifest.inventory = $Inventory
    }
    else {
        $Manifest | Add-Member -NotePropertyName 'inventory' -NotePropertyValue $Inventory
    }
    Write-DevKitPrivateManifest -ProjectRoot $ProjectRoot -Manifest $Manifest
    Write-Host "OK  Private inventory: $(@($Manifest.inventory).Count) entries -> $(Get-DevKitPrivateManifestPath -ProjectRoot $ProjectRoot)" -ForegroundColor Green
    $global:LASTEXITCODE = 0
    return $Manifest
}

function Get-DevKitInventoryComparison {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [switch]$AllowPinDrift
    )

    $Manifest = Read-DevKitPrivateManifest -ProjectRoot $ProjectRoot -AllowMissing
    $Config = Read-DevKitConfig -Path (Join-Path $ProjectRoot '.devkit/config.json')
    $Recorded = @{}
    foreach ($Entry in @(Get-DevKitProperty -Object $Manifest -Name 'inventory' -Default @())) {
        $Recorded[[string]$Entry.path] = $Entry
    }
    $Live = @{}
    foreach ($Entry in @(Get-DevKitLiveInventory -ProjectRoot $ProjectRoot -Manifest $Manifest -Config $Config -AllowPinDrift:$AllowPinDrift)) {
        $Live[$Entry.path] = $Entry
    }

    $Results = @()
    foreach ($Path in @($Recorded.Keys | Sort-Object)) {
        if (-not $Live.ContainsKey($Path)) {
            $Results += [pscustomobject]@{ State = 'missing'; Path = $Path; Detail = 'Recorded entry is absent from disk.' }
            continue
        }
        $Old = $Recorded[$Path]
        $New = $Live[$Path]
        if ([string]$Old.tracking -ne [string]$New.tracking) {
            $Results += [pscustomobject]@{ State = 'wrong-tracking-class'; Path = $Path; Detail = "$($Old.tracking) -> $($New.tracking)" }
        }
        if ([string]$Old.management -ne [string]$New.management) {
            $Results += [pscustomobject]@{ State = 'class-drift'; Path = $Path; Detail = "$($Old.management) -> $($New.management)" }
        }
        if ([string]$Old.target -cne [string]$New.target) {
            $Results += [pscustomobject]@{ State = 'link-drift'; Path = $Path; Detail = 'Link target changed.' }
        }
        if (-not [string]::IsNullOrWhiteSpace([string]$Old.sha256) -and -not [string]::IsNullOrWhiteSpace([string]$New.sha256) -and
            [string]$Old.sha256 -ne [string]$New.sha256) {
            $Results += [pscustomobject]@{ State = 'hash-drift'; Path = $Path; Detail = 'Content hash changed.' }
        }
    }
    foreach ($Path in @($Live.Keys | Sort-Object)) {
        if (-not $Recorded.ContainsKey($Path)) {
            $Results += [pscustomobject]@{ State = 'new-unregistered'; Path = $Path; Detail = 'Live entry is not recorded in the inventory.' }
        }
        $Entry = $Live[$Path]
        if ($Entry.tracking -eq 'unclassified') {
            $Results += [pscustomobject]@{ State = 'unclassified'; Path = $Path; Detail = 'Tracking class requires review.' }
        }
        if ($Entry.tracking -eq 'product-tracked-violation') {
            $Results += [pscustomobject]@{ State = 'product-tracking-violation'; Path = $Path; Detail = 'Private candidate is tracked by product Git.' }
        }
    }
    $global:LASTEXITCODE = 0
    return @($Results | Sort-Object -Property State, Path -Unique)
}

function Test-DevKitInventory {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot
    )

    $Results = @(Get-DevKitInventoryComparison -ProjectRoot $ProjectRoot)
    return [pscustomobject]@{
        Ok      = ($Results.Count -eq 0)
        Results = $Results
    }
}

function Assert-DevKitInventoryManifest {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot
    )

    $Path = Get-DevKitPrivateManifestPath -ProjectRoot $ProjectRoot
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        return
    }
    $Manifest = Read-DevKitPrivateManifest -ProjectRoot $ProjectRoot
    if ($Manifest.schema -lt 3) {
        return
    }
    $Seen = @{}
    foreach ($Entry in @(Get-DevKitProperty -Object $Manifest -Name 'inventory' -Default @())) {
        foreach ($Field in @('id', 'path', 'kind', 'class', 'management', 'tracking', 'scope')) {
            if ([string]::IsNullOrWhiteSpace([string](Get-DevKitProperty -Object $Entry -Name $Field -Default ''))) {
                throw "Private inventory entry is missing $Field in '$Path'."
            }
        }
        if ($Seen.ContainsKey([string]$Entry.id)) {
            throw "Private inventory contains duplicate id '$($Entry.id)' in '$Path'."
        }
        $Seen[[string]$Entry.id] = $true
        if ($Entry.kind -notin @('file', 'directory', 'file-link', 'directory-link')) {
            throw "Private inventory entry '$($Entry.id)' has invalid kind '$($Entry.kind)'."
        }
        if ($Entry.tracking -notin @('devkit-tracked', 'devkit-ignored', 'product-excluded', 'product-tracked-violation', 'external-link', 'unclassified')) {
            throw "Private inventory entry '$($Entry.id)' has invalid tracking '$($Entry.tracking)'."
        }
        if ($Entry.scope -notin @('shared', 'machine')) {
            throw "Private inventory entry '$($Entry.id)' has invalid scope '$($Entry.scope)'."
        }
        if (-not [string]::IsNullOrWhiteSpace([string]$Entry.sha256) -and [string]$Entry.sha256 -notmatch '^[0-9a-f]{64}$') {
            throw "Private inventory entry '$($Entry.id)' has an invalid SHA-256 hash."
        }
    }
}
