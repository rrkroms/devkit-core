Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function New-DevKitDefaultConfig {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectId,
        [Parameter(Mandatory = $true)][string]$ProjectName,
        [ValidateSet('plain', 'multi-repo', 'superproject', 'mixed')][string]$WorkspaceKind = 'plain',
        [ValidateSet('system', 'portable')][string]$EngineMode = 'system',
        [string]$EngineVersion = '',
        [hashtable]$ToolOverrides = @{},
        [string]$CoreRepository = '',
        [string]$ReportTarget = '',
        [string]$ReportRemote = ''
    )

    if ([string]::IsNullOrWhiteSpace($EngineVersion)) {
        $EngineVersion = '0.0.0'
        if (-not [string]::IsNullOrWhiteSpace($script:DevKitVersionPath) -and
            (Test-Path -LiteralPath $script:DevKitVersionPath -PathType Leaf)) {
            $EngineVersion = ((Get-Content -LiteralPath $script:DevKitVersionPath -Raw).Trim())
        }
    }

    $Registry = Read-DevKitToolRegistry -EngineRoot $script:DevKitSourceRoot
    $KnownTools = @{}
    foreach ($Tool in @($Registry.tools)) {
        $KnownTools[[string]$Tool.id] = $true
    }
    foreach ($ToolId in @($ToolOverrides.Keys)) {
        if (-not $KnownTools.ContainsKey([string]$ToolId)) {
            throw "Cannot set enablement for unknown tool id '$ToolId'."
        }
        if ($ToolOverrides[$ToolId] -isnot [bool]) {
            throw "Tool enablement override '$ToolId' must be boolean."
        }
    }
    $ToolValues = [ordered]@{}
    foreach ($Tool in @($Registry.tools)) {
        $Enabled = [bool]$Tool.defaultEnabled
        if ($ToolOverrides.ContainsKey([string]$Tool.id)) {
            $Enabled = [bool]$ToolOverrides[[string]$Tool.id]
        }
        $ToolValues[[string]$Tool.id] = $Enabled
    }

    return [pscustomobject]@{
        schemaVersion = 2
        project       = [pscustomobject]@{
            id   = $ProjectId
            name = $ProjectName
        }
        engine        = [pscustomobject]@{
            mode    = $EngineMode
            version = $EngineVersion
        }
        workspace     = [pscustomobject]@{
            kind   = $WorkspaceKind
            root   = '.'
            create = $true
        }
        git           = [pscustomobject]@{
            mode          = 'ask'
            onLimit       = 'ask-user'
            initialCommit = $true
        }
        maintainer    = [pscustomobject]@{
            coreRepository = $CoreRepository
            reportTarget   = $ReportTarget
            reportRemote   = $ReportRemote
        }
        repositories  = @()
        folders       = @()
        instructions  = [pscustomobject]@{
            profile = '.devkit/profile/AGENTS.md'
            context = '.devkit/profile/CONTEXT.md'
        }
        privateData   = [pscustomobject]@{
            docs     = $null
            datasets = @()
            secrets  = @()
        }
        tools         = [pscustomobject]$ToolValues
    }
}

function Test-DevKitConfig {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Config,
        [string]$ConfigPath = '<config>'
    )

    $SchemaVersion = Get-DevKitProperty -Object $Config -Name 'schemaVersion'
    if ($null -eq $SchemaVersion -or [int]$SchemaVersion -ne 2) {
        if ($null -ne $SchemaVersion -and [int]$SchemaVersion -eq 1) {
            throw 'Unsupported config schema 1. DevKit has no earlier project data; run devkit init in a new directory.'
        }
        if ($null -ne $SchemaVersion -and [int]$SchemaVersion -gt 2) {
            throw "Config '$ConfigPath' has schema $SchemaVersion, which is newer than this runtime (schema 2). Install a newer DevKit with: roms install devkit:=<version>"
        }
        throw "Config '$ConfigPath' has unsupported schemaVersion '$SchemaVersion'. Expected 2."
    }

    $Project = Get-DevKitProperty -Object $Config -Name 'project'
    $ProjectId = [string](Get-DevKitProperty -Object $Project -Name 'id' -Default '')
    if ([string]::IsNullOrWhiteSpace($ProjectId)) {
        throw "Config '$ConfigPath' is missing project.id."
    }
    if ($ProjectId -notmatch '^[a-z0-9][a-z0-9-]*$') {
        throw "Config '$ConfigPath' has invalid project.id '$ProjectId'. Use lowercase kebab-case."
    }
    $ProjectName = [string](Get-DevKitProperty -Object $Project -Name 'name' -Default '')
    if ([string]::IsNullOrWhiteSpace($ProjectName)) {
        throw "Config '$ConfigPath' is missing project.name."
    }

    $Engine = Get-DevKitProperty -Object $Config -Name 'engine'
    $EngineMode = [string](Get-DevKitProperty -Object $Engine -Name 'mode' -Default 'system')
    if ($EngineMode -notin @('system', 'portable')) {
        throw "Config '$ConfigPath' has invalid engine.mode '$EngineMode'. Use 'system' or 'portable'."
    }
    $EngineVersion = [string](Get-DevKitProperty -Object $Engine -Name 'version' -Default '')
    if ([string]::IsNullOrWhiteSpace($EngineVersion)) {
        throw "Config '$ConfigPath' is missing engine.version."
    }

    $Workspace = Get-DevKitProperty -Object $Config -Name 'workspace'
    $WorkspaceKind = [string](Get-DevKitProperty -Object $Workspace -Name 'kind' -Default 'plain')
    if ($WorkspaceKind -notin @('plain', 'multi-repo', 'superproject', 'mixed')) {
        throw "Config '$ConfigPath' has invalid workspace.kind '$WorkspaceKind'."
    }
    $WorkspaceRoot = [string](Get-DevKitProperty -Object $Workspace -Name 'root' -Default '.')
    if ([string]::IsNullOrWhiteSpace($WorkspaceRoot)) {
        throw "Config '$ConfigPath' has an empty workspace.root."
    }

    $Repositories = @(Get-DevKitProperty -Object $Config -Name 'repositories' -Default @())
    $SeenRepositoryIds = @{}
    $SeenRepositoryPaths = @{}
    foreach ($Repository in $Repositories) {
        $RepositoryId = [string](Get-DevKitProperty -Object $Repository -Name 'id' -Default '')
        if ([string]::IsNullOrWhiteSpace($RepositoryId)) {
            throw "Config '$ConfigPath' contains a repository without an id."
        }
        if ($RepositoryId -notmatch '^[a-z0-9][a-z0-9-]*$') {
            throw "Config '$ConfigPath' has invalid repository id '$RepositoryId'. Use lowercase kebab-case."
        }
        if ($SeenRepositoryIds.ContainsKey($RepositoryId)) {
            throw "Config '$ConfigPath' contains duplicate repository id '$RepositoryId'."
        }
        $SeenRepositoryIds[$RepositoryId] = $true

        $RepositoryPath = [string](Get-DevKitProperty -Object $Repository -Name 'path' -Default '')
        if ([string]::IsNullOrWhiteSpace($RepositoryPath)) {
            throw "Config '$ConfigPath' repository '$RepositoryId' is missing path."
        }
        if ($SeenRepositoryPaths.ContainsKey($RepositoryPath.ToLowerInvariant())) {
            throw "Config '$ConfigPath' contains duplicate repository path '$RepositoryPath'."
        }
        $SeenRepositoryPaths[$RepositoryPath.ToLowerInvariant()] = $true

        $RepositoryKind = [string](Get-DevKitProperty -Object $Repository -Name 'kind' -Default 'directory')
        if ($RepositoryKind -notin @('submodule', 'git', 'directory')) {
            throw "Config '$ConfigPath' repository '$RepositoryId' has invalid kind '$RepositoryKind'."
        }
    }

    $Folders = @(Get-DevKitProperty -Object $Config -Name 'folders' -Default @())
    $SeenFolderIds = @{}
    $SeenFolderTargets = @{}
    foreach ($Folder in $Folders) {
        $FolderId = [string](Get-DevKitProperty -Object $Folder -Name 'id' -Default '')
        if ([string]::IsNullOrWhiteSpace($FolderId)) {
            throw "Config '$ConfigPath' contains a folder without an id."
        }
        if ($FolderId -notmatch '^[a-z0-9][a-z0-9-]*$') {
            throw "Config '$ConfigPath' has invalid folder id '$FolderId'. Use lowercase kebab-case."
        }
        if ($SeenFolderIds.ContainsKey($FolderId)) {
            throw "Config '$ConfigPath' contains duplicate folder id '$FolderId'."
        }
        $SeenFolderIds[$FolderId] = $true

        $FolderMode = [string](Get-DevKitProperty -Object $Folder -Name 'mode' -Default 'link')
        if ($FolderMode -notin @('link', 'manage')) {
            throw "Config '$ConfigPath' folder '$FolderId' has invalid mode '$FolderMode'. Use 'link' or 'manage'."
        }

        $FolderSource = [string](Get-DevKitProperty -Object $Folder -Name 'source' -Default '')
        if ($FolderMode -eq 'link' -and [string]::IsNullOrWhiteSpace($FolderSource)) {
            throw "Config '$ConfigPath' folder '$FolderId' is missing source."
        }
        if ($FolderMode -eq 'manage' -and -not [string]::IsNullOrWhiteSpace($FolderSource)) {
            throw "Config '$ConfigPath' folder '$FolderId' has mode 'manage' and must not define source."
        }

        $FolderTarget = [string](Get-DevKitProperty -Object $Folder -Name 'target' -Default '')
        if ([string]::IsNullOrWhiteSpace($FolderTarget)) {
            throw "Config '$ConfigPath' folder '$FolderId' is missing target."
        }
        $TargetKey = $FolderTarget.ToLowerInvariant()
        if ($SeenFolderTargets.ContainsKey($TargetKey)) {
            throw "Config '$ConfigPath' contains duplicate folder target '$FolderTarget'."
        }
        $SeenFolderTargets[$TargetKey] = $true

        $FolderExclude = Get-DevKitProperty -Object $Folder -Name 'exclude' -Default $true
        if ($FolderExclude -isnot [bool]) {
            throw "Config '$ConfigPath' folder '$FolderId' has a non-boolean exclude value."
        }
        $FolderRequired = Get-DevKitProperty -Object $Folder -Name 'required' -Default $true
        if ($FolderRequired -isnot [bool]) {
            throw "Config '$ConfigPath' folder '$FolderId' has a non-boolean required value."
        }
    }

    $Instructions = Get-DevKitProperty -Object $Config -Name 'instructions'
    $ProfilePath = [string](Get-DevKitProperty -Object $Instructions -Name 'profile' -Default '.devkit/profile/AGENTS.md')
    if ([string]::IsNullOrWhiteSpace($ProfilePath)) {
        throw "Config '$ConfigPath' has an empty instructions.profile."
    }
    $ContextPath = [string](Get-DevKitProperty -Object $Instructions -Name 'context' -Default '.devkit/profile/CONTEXT.md')
    if ([string]::IsNullOrWhiteSpace($ContextPath)) {
        throw "Config '$ConfigPath' has an empty instructions.context."
    }

    $PrivateData = Get-DevKitProperty -Object $Config -Name 'privateData'
    if ($null -ne $PrivateData) {
        $Docs = Get-DevKitProperty -Object $PrivateData -Name 'docs'
        if ($null -ne $Docs) {
            $DocsSource = [string](Get-DevKitProperty -Object $Docs -Name 'source' -Default '')
            $DocsTarget = [string](Get-DevKitProperty -Object $Docs -Name 'target' -Default '')
            if ([string]::IsNullOrWhiteSpace($DocsSource) -or [string]::IsNullOrWhiteSpace($DocsTarget)) {
                throw "Config '$ConfigPath' privateData.docs requires source and target."
            }
        }

        $Datasets = @(Get-DevKitProperty -Object $PrivateData -Name 'datasets' -Default @())
        foreach ($Dataset in $Datasets) {
            $DatasetSource = [string](Get-DevKitProperty -Object $Dataset -Name 'source' -Default '')
            $DatasetTarget = [string](Get-DevKitProperty -Object $Dataset -Name 'target' -Default '')
            if ([string]::IsNullOrWhiteSpace($DatasetSource) -or [string]::IsNullOrWhiteSpace($DatasetTarget)) {
                throw "Config '$ConfigPath' contains a private dataset without source or target."
            }
            $Access = [string](Get-DevKitProperty -Object $Dataset -Name 'access' -Default 'read')
            if ($Access -notin @('read', 'deny', 'write')) {
                throw "Config '$ConfigPath' private dataset '$DatasetTarget' has invalid access '$Access'."
            }
        }

        $Secrets = @(Get-DevKitProperty -Object $PrivateData -Name 'secrets' -Default @())
        foreach ($Secret in $Secrets) {
            $SecretName = [string]$Secret
            if ($SecretName -notmatch '^[A-Za-z_][A-Za-z0-9_]*$') {
                throw "Config '$ConfigPath' has invalid secret name '$SecretName'. Use an environment variable name only."
            }
        }
    }

    $Maintainer = Get-DevKitProperty -Object $Config -Name 'maintainer'
    if ($null -ne $Maintainer) {
        $CoreRepository = [string](Get-DevKitProperty -Object $Maintainer -Name 'coreRepository' -Default '')
        if ($CoreRepository -match '[\x00-\x1f]') {
            throw "Config '$ConfigPath' has invalid maintainer.coreRepository. Control characters are not allowed."
        }
        $ReportTarget = [string](Get-DevKitProperty -Object $Maintainer -Name 'reportTarget' -Default '')
        if ($ReportTarget -match '[\x00-\x1f]') {
            throw "Config '$ConfigPath' has invalid maintainer.reportTarget. Control characters are not allowed."
        }
        if (-not [string]::IsNullOrWhiteSpace($ReportTarget) -and
            $ReportTarget -match '^[A-Za-z][A-Za-z0-9+.-]*://' -and
            $ReportTarget -notmatch '^https?://') {
            throw "Config '$ConfigPath' maintainer.reportTarget must be an http(s) URL or a local path."
        }
        $ReportRemote = [string](Get-DevKitProperty -Object $Maintainer -Name 'reportRemote' -Default '')
        if ($ReportRemote -match '[\x00-\x1f]') {
            throw "Config '$ConfigPath' has invalid maintainer.reportRemote. Control characters are not allowed."
        }
        if (-not [string]::IsNullOrWhiteSpace($ReportRemote) -and $ReportRemote -notmatch '^https?://') {
            throw "Config '$ConfigPath' maintainer.reportRemote must be an http(s) URL."
        }
    }

    $null = Get-DevKitProjectGitSettings -Config $Config -ConfigPath $ConfigPath

    return $true
}

function Read-DevKitConfig {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Path
    )

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "Config file not found: '$Path'"
    }
    $Raw = [System.IO.File]::ReadAllText($Path)
    try {
        $Config = $Raw | ConvertFrom-Json -ErrorAction Stop
    }
    catch {
        throw "Config '$Path' is not valid JSON. $($_.Exception.Message)"
    }
    $null = Test-DevKitConfig -Config $Config -ConfigPath $Path
    return $Config
}

function Write-DevKitConfig {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Config,
        [Parameter(Mandatory = $true)][string]$Path
    )

    $Json = $Config | ConvertTo-Json -Depth 20
    Write-DevKitTextFile -Path $Path -Content ($Json + [Environment]::NewLine)
}

function Get-DevKitEngineVersionFromConfig {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Config
    )

    $Engine = Get-DevKitProperty -Object $Config -Name 'engine'
    return [string](Get-DevKitProperty -Object $Engine -Name 'version' -Default '')
}

function Get-DevKitFolders {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Config
    )

    return @(Get-DevKitProperty -Object $Config -Name 'folders' -Default @())
}

function Get-DevKitPrivateData {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Config
    )

    return Get-DevKitProperty -Object $Config -Name 'privateData'
}

function Get-DevKitTools {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Config
    )

    return Get-DevKitProperty -Object $Config -Name 'tools'
}
