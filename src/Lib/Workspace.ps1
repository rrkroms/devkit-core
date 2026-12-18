Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Get-DevKitProjectRoot {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Path
    )

    if (-not (Test-Path -LiteralPath $Path -PathType Container)) {
        throw "Project directory not found: '$Path'"
    }
    return Get-DevKitNormalizedPath -Path ((Resolve-Path -LiteralPath $Path).Path)
}

function Get-DevKitPlaceholderVariables {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [Parameter(Mandatory = $true)][string]$EngineRoot
    )

    return @{
        project   = $ProjectRoot
        workspace = $ProjectRoot
        devkit    = $EngineRoot
        home      = (Get-DevKitUserHome)
    }
}

function Get-DevKitWorkspaceRoot {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [Parameter(Mandatory = $true)][string]$EngineRoot,
        [Parameter(Mandatory = $true)]$Config
    )

    $Workspace = Get-DevKitProperty -Object $Config -Name 'workspace'
    $RootValue = [string](Get-DevKitProperty -Object $Workspace -Name 'root' -Default '.')
    $Variables = Get-DevKitPlaceholderVariables -ProjectRoot $ProjectRoot -EngineRoot $EngineRoot
    $Resolved = Resolve-DevKitPlaceholders -Value $RootValue -Variables $Variables
    if (-not [System.IO.Path]::IsPathRooted($Resolved)) {
        $Resolved = Join-Path $ProjectRoot $Resolved
    }
    return Get-DevKitNormalizedPath -Path $Resolved
}

function Initialize-DevKitWorkspaceRoot {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$WorkspaceRoot,
        [Parameter(Mandatory = $true)]$Config
    )

    $Workspace = Get-DevKitProperty -Object $Config -Name 'workspace'
    $Create = [bool](Get-DevKitProperty -Object $Workspace -Name 'create' -Default $true)
    if (Test-Path -LiteralPath $WorkspaceRoot -PathType Container) {
        return
    }
    if (-not $Create) {
        throw "Workspace root does not exist and workspace.create is false: '$WorkspaceRoot'"
    }
    New-Item -ItemType Directory -Path $WorkspaceRoot -Force | Out-Null
    Write-Host "Created workspace root: $WorkspaceRoot" -ForegroundColor Green
}

function Get-DevKitRepositoryPath {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$WorkspaceRoot,
        [Parameter(Mandatory = $true)]$Repository,
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [Parameter(Mandatory = $true)][string]$EngineRoot
    )

    $PathValue = [string](Get-DevKitProperty -Object $Repository -Name 'path' -Default '')
    $Variables = Get-DevKitPlaceholderVariables -ProjectRoot $ProjectRoot -EngineRoot $EngineRoot
    $Resolved = Resolve-DevKitPlaceholders -Value $PathValue -Variables $Variables
    if (-not [System.IO.Path]::IsPathRooted($Resolved)) {
        $Resolved = Join-Path $WorkspaceRoot $Resolved
    }
    return Get-DevKitNormalizedPath -Path $Resolved
}

function Test-DevKitRepository {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Repository,
        [Parameter(Mandatory = $true)][string]$WorkspaceRoot,
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [Parameter(Mandatory = $true)][string]$EngineRoot,
        [switch]$AllowPinDrift
    )

    $RepositoryId = [string](Get-DevKitProperty -Object $Repository -Name 'id' -Default '')
    $RepositoryKind = [string](Get-DevKitProperty -Object $Repository -Name 'kind' -Default 'directory')
    $Required = [bool](Get-DevKitProperty -Object $Repository -Name 'required' -Default $true)
    $RepositoryPath = Get-DevKitRepositoryPath -WorkspaceRoot $WorkspaceRoot -Repository $Repository -ProjectRoot $ProjectRoot -EngineRoot $EngineRoot

    if (-not (Test-Path -LiteralPath $RepositoryPath)) {
        if ($Required) {
            throw "Repository '$RepositoryId' is missing: '$RepositoryPath'"
        }
        Write-Host "WARN Repository '$RepositoryId' is missing: '$RepositoryPath'" -ForegroundColor Yellow
        return [pscustomobject]@{
            Id     = $RepositoryId
            Path   = $RepositoryPath
            Kind   = $RepositoryKind
            Exists = $false
            IsGit  = $false
        }
    }

    if ($RepositoryKind -eq 'directory') {
        if (-not (Test-Path -LiteralPath $RepositoryPath -PathType Container)) {
            throw "Repository '$RepositoryId' is not a directory: '$RepositoryPath'"
        }
        return [pscustomobject]@{
            Id     = $RepositoryId
            Path   = $RepositoryPath
            Kind   = $RepositoryKind
            Exists = $true
            IsGit  = $false
        }
    }

    if (-not (Test-Path -LiteralPath $RepositoryPath -PathType Container)) {
        throw "Repository '$RepositoryId' is not a directory: '$RepositoryPath'"
    }
    if (-not (Test-DevKitGitRepository -Path $RepositoryPath)) {
        throw "Repository '$RepositoryId' is not a Git repository root: '$RepositoryPath'"
    }

    if ($RepositoryKind -eq 'submodule') {
        if (-not (Test-DevKitGitRepository -Path $WorkspaceRoot)) {
            throw "Repository '$RepositoryId' is declared as a submodule, but the workspace root is not a Git repository: '$WorkspaceRoot'"
        }
        $GitModules = Join-Path $WorkspaceRoot '.gitmodules'
        if (-not (Test-Path -LiteralPath $GitModules -PathType Leaf)) {
            throw "Repository '$RepositoryId' is declared as a submodule, but .gitmodules is missing: '$GitModules'"
        }
        if (-not (Test-DevKitPathWithin -ParentPath $WorkspaceRoot -ChildPath $RepositoryPath)) {
            throw "Repository '$RepositoryId' is declared as a submodule but is outside the workspace root: '$RepositoryPath'"
        }
        $RelativeRepositoryPath = Get-DevKitRelativePath -RootPath $WorkspaceRoot -Path $RepositoryPath
        $StatusResult = Invoke-DevKitGit -RepositoryPath $WorkspaceRoot -Arguments @('submodule', 'status', '--', $RelativeRepositoryPath)
        if ($StatusResult.ExitCode -ne 0) {
            throw "Could not read submodule status for '$RepositoryId' in '$WorkspaceRoot'."
        }
        $StatusLine = ([string]($StatusResult.Output | Select-Object -Last 1))
        if ([string]::IsNullOrWhiteSpace($StatusLine)) {
            throw "Repository '$RepositoryId' is not registered as a submodule in '$WorkspaceRoot'."
        }
        if ($StatusLine[0] -in @('-', 'U') -or ($StatusLine[0] -eq '+' -and -not $AllowPinDrift)) {
            throw "Submodule '$RepositoryId' is not initialized at its pinned commit: $StatusLine"
        }
    }

    return [pscustomobject]@{
        Id     = $RepositoryId
        Path   = $RepositoryPath
        Kind   = $RepositoryKind
        Exists = $true
        IsGit  = $true
    }
}

function Get-DevKitRepositoryProfileSource {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Repository,
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [Parameter(Mandatory = $true)][string]$EngineRoot
    )

    $RepositoryId = [string](Get-DevKitProperty -Object $Repository -Name 'id' -Default '')
    $ProfileValue = [string](Get-DevKitProperty -Object $Repository -Name 'profile' -Default '')
    if ([string]::IsNullOrWhiteSpace($ProfileValue)) {
        $ProfileValue = ".devkit/profile/repos/$RepositoryId/AGENTS.md"
    }
    $Variables = Get-DevKitPlaceholderVariables -ProjectRoot $ProjectRoot -EngineRoot $EngineRoot
    $Resolved = Resolve-DevKitPlaceholders -Value $ProfileValue -Variables $Variables
    if (-not [System.IO.Path]::IsPathRooted($Resolved)) {
        $Resolved = Join-Path $ProjectRoot $Resolved
    }
    return Get-DevKitNormalizedPath -Path $Resolved
}

function Get-DevKitManagedTargetPath {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$TargetValue,
        [Parameter(Mandatory = $true)][string]$BasePath,
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [Parameter(Mandatory = $true)][string]$EngineRoot
    )

    $Variables = Get-DevKitPlaceholderVariables -ProjectRoot $ProjectRoot -EngineRoot $EngineRoot
    $Resolved = Resolve-DevKitPlaceholders -Value $TargetValue -Variables $Variables
    if (-not [System.IO.Path]::IsPathRooted($Resolved)) {
        $Resolved = Join-Path $BasePath $Resolved
    }
    return Get-DevKitNormalizedPath -Path $Resolved
}

function Assert-DevKitManagedTargetPath {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$TargetPath,
        [Parameter(Mandatory = $true)][string]$WorkspaceRoot,
        [Parameter(Mandatory = $true)][string]$Label
    )

    if (Test-DevKitSamePath -FirstPath $TargetPath -SecondPath $WorkspaceRoot) {
        throw "$Label target cannot be the workspace root: '$TargetPath'"
    }
    if (-not (Test-DevKitPathWithin -ParentPath $WorkspaceRoot -ChildPath $TargetPath)) {
        throw "$Label target is outside the workspace root: '$TargetPath'"
    }

    $Relative = (Get-DevKitRelativePath -RootPath $WorkspaceRoot -Path $TargetPath) -replace '\\', '/'
    $Normalized = $Relative.Trim('/').ToLowerInvariant()
    $Reserved = @('.git', '.devkit', '.opencode', '.openclaude', 'agents.md', 'workspace_context.md')
    foreach ($ReservedPath in $Reserved) {
        if ($Normalized -eq $ReservedPath -or $Normalized.StartsWith($ReservedPath + '/')) {
            throw "$Label target is reserved: '$Relative'"
        }
    }
    if (@($Normalized.Split('/')) -contains '.git') {
        throw "$Label target is inside a Git metadata directory: '$Relative'"
    }
}

function Resolve-DevKitFolder {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Folder,
        [Parameter(Mandatory = $true)][string]$WorkspaceRoot,
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [Parameter(Mandatory = $true)][string]$EngineRoot
    )

    $FolderId = [string](Get-DevKitProperty -Object $Folder -Name 'id' -Default '')
    $Mode = [string](Get-DevKitProperty -Object $Folder -Name 'mode' -Default 'link')
    $TargetValue = [string](Get-DevKitProperty -Object $Folder -Name 'target' -Default '')
    $Required = [bool](Get-DevKitProperty -Object $Folder -Name 'required' -Default $true)
    $Exclude = [bool](Get-DevKitProperty -Object $Folder -Name 'exclude' -Default $true)

    $Target = Get-DevKitManagedTargetPath -TargetValue $TargetValue -BasePath $WorkspaceRoot -ProjectRoot $ProjectRoot -EngineRoot $EngineRoot
    Assert-DevKitManagedTargetPath -TargetPath $Target -WorkspaceRoot $WorkspaceRoot -Label "Folder '$FolderId'"

    $Source = $null
    $SourceExists = $false
    $TargetExists = Test-Path -LiteralPath $Target
    $Kind = $null

    if ($Mode -eq 'manage') {
        if (Test-Path -LiteralPath $Target -PathType Container) {
            $Kind = 'Directory'
        }
        elseif (Test-Path -LiteralPath $Target -PathType Leaf) {
            $Kind = 'File'
        }
        elseif ($TargetExists) {
            throw "Folder '$FolderId' target is neither a file nor a directory: '$Target'"
        }
    }
    else {
        $SourceValue = [string](Get-DevKitProperty -Object $Folder -Name 'source' -Default '')
        $Source = Resolve-DevKitProjectPath -Value $SourceValue -ProjectRoot $ProjectRoot -EngineRoot $EngineRoot
        $SourceExists = Test-Path -LiteralPath $Source

        if (Test-DevKitSamePath -FirstPath $Source -SecondPath $Target) {
            throw "Folder '$FolderId' source and target are the same path: '$Source'"
        }
        if ((Test-DevKitPathWithin -ParentPath $Source -ChildPath $Target) -or
            (Test-DevKitPathWithin -ParentPath $Target -ChildPath $Source)) {
            throw "Folder '$FolderId' source and target overlap: '$Source' -> '$Target'"
        }

        if (Test-Path -LiteralPath $Source -PathType Container) {
            $Kind = 'Directory'
        }
        elseif (Test-Path -LiteralPath $Source -PathType Leaf) {
            $Kind = 'File'
        }
        elseif ($SourceExists) {
            throw "Folder '$FolderId' source is neither a file nor a directory: '$Source'"
        }
    }

    return [pscustomobject]@{
        Id           = $FolderId
        Mode         = $Mode
        Source       = $Source
        Target       = $Target
        Kind         = $Kind
        Required     = $Required
        Exclude      = $Exclude
        SourceExists = $SourceExists
        TargetExists = $TargetExists
    }
}

function Get-DevKitResolvedFolders {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Config,
        [Parameter(Mandatory = $true)][string]$WorkspaceRoot,
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [Parameter(Mandatory = $true)][string]$EngineRoot
    )

    $Resolved = @()
    foreach ($Folder in @(Get-DevKitFolders -Config $Config)) {
        $Resolved += Resolve-DevKitFolder `
            -Folder $Folder `
            -WorkspaceRoot $WorkspaceRoot `
            -ProjectRoot $ProjectRoot `
            -EngineRoot $EngineRoot
    }

    for ($FirstIndex = 0; $FirstIndex -lt $Resolved.Count; $FirstIndex++) {
        for ($SecondIndex = $FirstIndex + 1; $SecondIndex -lt $Resolved.Count; $SecondIndex++) {
            $First = $Resolved[$FirstIndex]
            $Second = $Resolved[$SecondIndex]
            if (Test-DevKitSamePath -FirstPath $First.Target -SecondPath $Second.Target) {
                throw "Folders '$($First.Id)' and '$($Second.Id)' share target '$($First.Target)'."
            }
            if ((Test-DevKitPathWithin -ParentPath $First.Target -ChildPath $Second.Target) -or
                (Test-DevKitPathWithin -ParentPath $Second.Target -ChildPath $First.Target)) {
                throw "Folders '$($First.Id)' and '$($Second.Id)' have overlapping targets: '$($First.Target)' and '$($Second.Target)'."
            }
        }
    }

    return $Resolved
}

function Get-DevKitPrivateTargetPaths {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Config,
        [Parameter(Mandatory = $true)][string]$WorkspaceRoot,
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [Parameter(Mandatory = $true)][string]$EngineRoot
    )

    $Targets = @()
    $PrivateData = Get-DevKitPrivateData -Config $Config
    if ($null -eq $PrivateData) {
        return $Targets
    }

    $Docs = Get-DevKitProperty -Object $PrivateData -Name 'docs'
    if ($null -ne $Docs) {
        $DocsTargetValue = [string](Get-DevKitProperty -Object $Docs -Name 'target' -Default '')
        $Targets += Get-DevKitPrivateTargetPath `
            -TargetValue $DocsTargetValue `
            -BasePath $WorkspaceRoot `
            -ProjectRoot $ProjectRoot `
            -EngineRoot $EngineRoot
    }

    $Datasets = @(Get-DevKitProperty -Object $PrivateData -Name 'datasets' -Default @())
    foreach ($Dataset in $Datasets) {
        $DatasetTargetValue = [string](Get-DevKitProperty -Object $Dataset -Name 'target' -Default '')
        $Targets += Get-DevKitPrivateTargetPath `
            -TargetValue $DatasetTargetValue `
            -BasePath $WorkspaceRoot `
            -ProjectRoot $ProjectRoot `
            -EngineRoot $EngineRoot
    }

    return $Targets
}

function Assert-DevKitFolderTargetConflicts {
    [CmdletBinding()]
    param(
        [object[]]$Folders = @(),
        [string[]]$RepositoryPaths = @(),
        [string[]]$PrivateTargets = @()
    )

    foreach ($Folder in $Folders) {
        foreach ($RepositoryPath in $RepositoryPaths) {
            if (Test-DevKitSamePath -FirstPath $Folder.Target -SecondPath $RepositoryPath) {
                throw "Folder '$($Folder.Id)' target is a configured repository path: '$RepositoryPath'"
            }
            if (Test-DevKitPathWithin -ParentPath $Folder.Target -ChildPath $RepositoryPath) {
                throw "Folder '$($Folder.Id)' target contains a configured repository: '$($Folder.Target)' contains '$RepositoryPath'"
            }
            $RepositoryAgents = Join-Path $RepositoryPath 'AGENTS.md'
            if (Test-DevKitSamePath -FirstPath $Folder.Target -SecondPath $RepositoryAgents) {
                throw "Folder '$($Folder.Id)' target conflicts with the repository profile link: '$RepositoryAgents'"
            }
        }

        foreach ($PrivateTarget in $PrivateTargets) {
            if ((Test-DevKitSamePath -FirstPath $Folder.Target -SecondPath $PrivateTarget) -or
                (Test-DevKitPathWithin -ParentPath $Folder.Target -ChildPath $PrivateTarget) -or
                (Test-DevKitPathWithin -ParentPath $PrivateTarget -ChildPath $Folder.Target)) {
                throw "Folder '$($Folder.Id)' target overlaps a private-data target: '$($Folder.Target)' and '$PrivateTarget'"
            }
        }
    }
}

function Get-DevKitPrivateTargetPath {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$TargetValue,
        [Parameter(Mandatory = $true)][string]$BasePath,
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [Parameter(Mandatory = $true)][string]$EngineRoot
    )

    return Get-DevKitManagedTargetPath -TargetValue $TargetValue -BasePath $BasePath -ProjectRoot $ProjectRoot -EngineRoot $EngineRoot
}

function Resolve-DevKitProjectPath {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Value,
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [Parameter(Mandatory = $true)][string]$EngineRoot
    )

    $Variables = Get-DevKitPlaceholderVariables -ProjectRoot $ProjectRoot -EngineRoot $EngineRoot
    $Resolved = Resolve-DevKitPlaceholders -Value $Value -Variables $Variables
    if (-not [System.IO.Path]::IsPathRooted($Resolved)) {
        $Resolved = Join-Path $ProjectRoot $Resolved
    }
    return Get-DevKitNormalizedPath -Path $Resolved
}

function Get-DevKitExcludeEntry {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$BasePath,
        [Parameter(Mandatory = $true)][string]$TargetPath
    )

    $BaseFull = Get-DevKitNormalizedPath -Path $BasePath
    $TargetFull = Get-DevKitNormalizedPath -Path $TargetPath
    if (-not (Test-DevKitPathWithin -ParentPath $BaseFull -ChildPath $TargetFull)) {
        return $null
    }
    $Relative = Get-DevKitRelativePath -RootPath $BaseFull -Path $TargetFull
    if ($Relative -eq '.') {
        return $null
    }
    $Entry = '/' + ($Relative -replace '\\', '/').Trim('/')
    return $Entry
}

