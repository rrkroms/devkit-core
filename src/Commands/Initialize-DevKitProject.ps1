Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Copy-DevKitEnginePayload {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$SourceRoot,
        [Parameter(Mandatory = $true)][string]$DestinationRoot,
        [switch]$Force
    )

    if (Test-DevKitSamePath -FirstPath $SourceRoot -SecondPath $DestinationRoot) {
        return
    }

    if (Test-Path -LiteralPath $DestinationRoot) {
        if (-not $Force) {
            throw "Engine destination already exists: '$DestinationRoot'. Rerun with -Force to replace it."
        }
        $HasEngine = Test-Path -LiteralPath (Join-Path $DestinationRoot 'devkit.ps1') -PathType Leaf
        $HasEntries = $null -ne (Get-ChildItem -LiteralPath $DestinationRoot -Force | Select-Object -First 1)
        if (-not $HasEngine -and $HasEntries) {
            throw "Refusing to replace '$DestinationRoot' because it is not empty and does not look like a DevKit engine. Remove it manually."
        }
        Remove-DevKitPath -Path $DestinationRoot
    }
    New-Item -ItemType Directory -Path $DestinationRoot -Force | Out-Null

    foreach ($ItemName in @('devkit.ps1', 'devkit-git.ps1', 'VERSION', 'src', 'templates', 'docs')) {
        $SourcePath = Join-Path $SourceRoot $ItemName
        if (-not (Test-Path -LiteralPath $SourcePath)) {
            throw "Engine payload item is missing: '$SourcePath'"
        }
        Copy-Item -LiteralPath $SourcePath -Destination $DestinationRoot -Recurse -Force
    }

    if (-not (Test-Path -LiteralPath (Join-Path $DestinationRoot 'devkit.ps1') -PathType Leaf)) {
        throw "Engine payload copy failed: '$(Join-Path $DestinationRoot 'devkit.ps1')' is missing."
    }
}

function Initialize-DevKitProject {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [string]$ProjectId,
        [string]$ProjectName,
        [ValidateSet('plain', 'multi-repo', 'superproject', 'mixed')][string]$WorkspaceKind = 'plain',
        [ValidateSet('vendored', 'global')][string]$EngineMode = 'vendored',
        [string[]]$PrivateData = @('none'),
        [bool]$OpenCode = $true,
        [bool]$OpenClaude = $false,
        [string]$CoreRepository = '',
        [string]$ReportRemote = '',
        [switch]$Force
    )

    if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
        throw 'Git is required for the project DevKit repository. Install Git and rerun devkit init.'
    }

    if (-not (Test-Path -LiteralPath $Path -PathType Container)) {
        New-Item -ItemType Directory -Path $Path -Force | Out-Null
    }
    $ProjectRoot = Get-DevKitProjectRoot -Path $Path
    $DevKitDir = Join-Path $ProjectRoot '.devkit'
    $ConfigPath = Join-Path $DevKitDir 'config.json'

    $ExistingMaintainer = $null
    if (Test-Path -LiteralPath $ConfigPath -PathType Leaf) {
        try {
            $ExistingConfig = [System.IO.File]::ReadAllText($ConfigPath) | ConvertFrom-Json -ErrorAction Stop
            $ExistingMaintainer = Get-DevKitProperty -Object $ExistingConfig -Name 'maintainer'
        }
        catch {
            $ExistingMaintainer = $null
        }
    }

    if (Test-Path -LiteralPath $ConfigPath -PathType Leaf) {
        if (-not $Force) {
            throw "Project already initialized: '$ConfigPath'. Rerun with -Force to replace the config."
        }
        $ConfigBackup = Backup-DevKitPath -Path $ConfigPath
        Write-Host "Backed up existing config to '$ConfigBackup'" -ForegroundColor Yellow
    }

    $LeafName = Split-Path -Leaf $ProjectRoot
    if ([string]::IsNullOrWhiteSpace($ProjectId)) {
        $ProjectId = ($LeafName.ToLowerInvariant() -replace '[^a-z0-9]+', '-').Trim('-')
        if ([string]::IsNullOrWhiteSpace($ProjectId)) {
            $ProjectId = 'project'
        }
    }
    if ($ProjectId -notmatch '^[a-z0-9][a-z0-9-]*$') {
        throw "ProjectId '$ProjectId' is invalid. Use lowercase kebab-case."
    }
    if ([string]::IsNullOrWhiteSpace($ProjectName)) {
        $ProjectName = $LeafName
    }

    $Selections = @()
    if ($null -ne $PrivateData) {
        $Selections = @($PrivateData | ForEach-Object { ([string]$_).ToLowerInvariant() })
    }
    if ($Selections.Count -eq 0) {
        $Selections = @('none')
    }
    $AllowedSelections = @('docs', 'datasets', 'secrets', 'none')
    foreach ($Selection in $Selections) {
        if ($Selection -notin $AllowedSelections) {
            throw "Unknown private data option '$Selection'. Use docs, datasets, secrets or none."
        }
    }
    if (($Selections -contains 'none') -and ($Selections.Count -gt 1)) {
        throw "Private data option 'none' cannot be combined with other options."
    }

    $EnableDocs = $Selections -contains 'docs'
    $EnableDatasets = $Selections -contains 'datasets'
    $EnableSecrets = $Selections -contains 'secrets'

    $ContextRelativePath = '.devkit/profile/CONTEXT.md'
    if ($EnableDocs) {
        $ContextRelativePath = '.devkit/private/context/CONTEXT.md'
    }

    New-Item -ItemType Directory -Path $DevKitDir -Force | Out-Null
    $ProfileDir = Join-Path $DevKitDir 'profile'
    New-Item -ItemType Directory -Path $ProfileDir -Force | Out-Null
    New-Item -ItemType Directory -Path (Join-Path $ProfileDir 'repos') -Force | Out-Null
    if ($EnableDocs) {
        New-Item -ItemType Directory -Path (Join-Path $DevKitDir 'private/context') -Force | Out-Null
    }

    $TemplateRoot = Join-Path $script:DevKitSourceRoot 'templates/project/.devkit'
    $ProfileTemplate = Join-Path $TemplateRoot 'profile/AGENTS.md'
    $ContextTemplate = Join-Path $TemplateRoot 'profile/CONTEXT.md'
    if (-not (Test-Path -LiteralPath $ProfileTemplate -PathType Leaf)) {
        throw "Project template is missing: '$ProfileTemplate'"
    }
    if (-not (Test-Path -LiteralPath $ContextTemplate -PathType Leaf)) {
        throw "Project template is missing: '$ContextTemplate'"
    }

    $ProfileTarget = Join-Path $DevKitDir 'profile/AGENTS.md'
    if (-not (Test-Path -LiteralPath $ProfileTarget -PathType Leaf)) {
        $Content = [System.IO.File]::ReadAllText($ProfileTemplate)
        $Content = $Content.Replace('{{PROJECT_ID}}', $ProjectId).Replace('{{PROJECT_NAME}}', $ProjectName)
        Write-DevKitTextFile -Path $ProfileTarget -Content $Content
    }

    $ContextTarget = Join-Path $ProjectRoot $ContextRelativePath
    if (-not (Test-Path -LiteralPath $ContextTarget -PathType Leaf)) {
        $Content = [System.IO.File]::ReadAllText($ContextTemplate)
        $Content = $Content.Replace('{{PROJECT_ID}}', $ProjectId).Replace('{{PROJECT_NAME}}', $ProjectName)
        Write-DevKitTextFile -Path $ContextTarget -Content $Content
    }

    $EngineVersion = ((Get-Content -LiteralPath (Join-Path $script:DevKitSourceRoot 'VERSION') -Raw).Trim())

    $ExplicitCoreRepository = $CoreRepository
    $ExplicitReportRemote = $ReportRemote
    $CoreRepository = ''
    $ReportTarget = ''
    $ReportRemote = ''
    if ($null -ne $ExistingMaintainer) {
        $CoreRepository = [string](Get-DevKitProperty -Object $ExistingMaintainer -Name 'coreRepository' -Default '')
        $ReportTarget = [string](Get-DevKitProperty -Object $ExistingMaintainer -Name 'reportTarget' -Default '')
        $ReportRemote = [string](Get-DevKitProperty -Object $ExistingMaintainer -Name 'reportRemote' -Default '')
    }
    if (-not [string]::IsNullOrWhiteSpace($ExplicitCoreRepository)) {
        $CoreRepository = Get-DevKitNormalizedPath -Path $ExplicitCoreRepository
    }
    if (-not [string]::IsNullOrWhiteSpace($ExplicitReportRemote)) {
        $ReportRemote = $ExplicitReportRemote.Trim()
    }

    if ([string]::IsNullOrWhiteSpace($CoreRepository)) {
        $MarkerPath = Join-Path $script:DevKitSourceRoot '.devkit-core-source'
        if (Test-Path -LiteralPath $MarkerPath -PathType Leaf) {
            $MarkerValue = (Get-Content -LiteralPath $MarkerPath -Raw).Trim()
            if (-not [string]::IsNullOrWhiteSpace($MarkerValue) -and
                $MarkerValue -notmatch '[\x00-\x1f]' -and
                [System.IO.Path]::IsPathRooted($MarkerValue)) {
                $MarkerValue = Get-DevKitNormalizedPath -Path $MarkerValue
                if ((Test-Path -LiteralPath (Join-Path $MarkerValue 'VERSION') -PathType Leaf) -and
                    (Test-Path -LiteralPath (Join-Path $MarkerValue 'devkit-git.ps1') -PathType Leaf)) {
                    $CoreRepository = $MarkerValue
                }
            }
        }
    }
    if ([string]::IsNullOrWhiteSpace($CoreRepository)) {
        $SourceRoot = Get-DevKitNormalizedPath -Path $script:DevKitSourceRoot
        $SourceParent = Split-Path -Parent $SourceRoot
        $SourceParentName = Split-Path -Leaf $SourceParent
        $SourceIsVendoredEngine = ((Split-Path -Leaf $SourceRoot) -eq 'engine') -and ($SourceParentName -eq '.devkit')
        if (-not $SourceIsVendoredEngine) {
            $CoreRepository = $SourceRoot
        }
    }
    if ([string]::IsNullOrWhiteSpace($CoreRepository)) {
        $EnvironmentCore = [System.Environment]::GetEnvironmentVariable('DEVKIT_CORE_REPOSITORY')
        if (-not [string]::IsNullOrWhiteSpace($EnvironmentCore)) {
            $CoreRepository = Get-DevKitNormalizedPath -Path $EnvironmentCore
        }
    }
    if ([string]::IsNullOrWhiteSpace($ReportTarget) -and -not [string]::IsNullOrWhiteSpace($CoreRepository)) {
        if (Test-Path -LiteralPath (Join-Path $CoreRepository '.git')) {
            $ReportTarget = Join-Path $CoreRepository 'reports/inbox'
        }
    }

    $Config = New-DevKitDefaultConfig `
        -ProjectId $ProjectId `
        -ProjectName $ProjectName `
        -WorkspaceKind $WorkspaceKind `
        -EngineMode $EngineMode `
        -EngineVersion $EngineVersion `
        -OpenCode $OpenCode `
        -OpenClaude $OpenClaude `
        -CoreRepository $CoreRepository `
        -ReportTarget $ReportTarget `
        -ReportRemote $ReportRemote

    if ($EnableDocs) {
        $Config.instructions.context = $ContextRelativePath
        $DocsDir = Join-Path $DevKitDir 'private/docs'
        New-Item -ItemType Directory -Path $DocsDir -Force | Out-Null
        $Config.privateData.docs = [pscustomobject]@{
            source   = '.devkit/private/docs'
            target   = 'docs/private'
            required = $false
        }
    }

    Write-DevKitConfig -Config $Config -Path $ConfigPath

    if ($EngineMode -eq 'vendored') {
        $EngineDestination = Join-Path $DevKitDir 'engine'
        Copy-DevKitEnginePayload -SourceRoot $script:DevKitSourceRoot -DestinationRoot $EngineDestination -Force:$Force
    }

    $GitSettings = Get-DevKitProjectGitSettings -Config $Config -ConfigPath $ConfigPath
    $ProjectGit = Initialize-DevKitProjectGitRepository -ProjectRoot $ProjectRoot -InitialCommit $GitSettings.InitialCommit

    if (Test-DevKitGitRepository -Path $ProjectRoot) {
        $ExcludeEntries = @('/.devkit')
        $ExcludePath = Add-DevKitGitExcludeEntries -RepositoryPath $ProjectRoot -Entries $ExcludeEntries
        if ($ExcludePath) {
            Write-Host "Updated local Git excludes: $ExcludePath" -ForegroundColor Green
        }
    }

    Write-Host "Initialized project '$ProjectId' at $ProjectRoot" -ForegroundColor Green
    Write-Host "  Config: $ConfigPath"
    Write-Host "  Engine: $EngineMode"
    Write-Host "  DevKit Git: $($ProjectGit.RepositoryPath) (mode: $($GitSettings.Mode))"
    if (-not [string]::IsNullOrWhiteSpace($CoreRepository)) {
        Write-Host "  Maintainer: $CoreRepository"
    }
    if (-not [string]::IsNullOrWhiteSpace($ReportTarget)) {
        Write-Host "  Reports: $ReportTarget"
    }
    if ($EnableDocs) {
        Write-Host '  Private docs: .devkit/private/docs -> docs/private'
        Write-Host "  Private context: $ContextRelativePath"
    }
    if ($EnableDatasets) {
        Write-Host '  Private datasets: add entries under privateData.datasets in the config.'
    }
    if ($EnableSecrets) {
        Write-Host '  Secrets: add environment variable names under privateData.secrets in the config.'
    }

    return [pscustomobject]@{
        ProjectRoot = $ProjectRoot
        ConfigPath  = $ConfigPath
        EngineMode  = $EngineMode
        GitMode     = $GitSettings.Mode
        GitPath     = $ProjectGit.RepositoryPath
    }
}
