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
        [Parameter(Mandatory = $true)][string]$EngineRoot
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
        if ($StatusLine[0] -in @('-', '+', 'U')) {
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

function Get-DevKitPrivateTargetPath {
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

