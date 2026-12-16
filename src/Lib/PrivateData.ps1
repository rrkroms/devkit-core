Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Get-DevKitPrivateRoot {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot
    )

    return Join-Path $ProjectRoot '.devkit/private'
}

function Get-DevKitPrivateManifestPath {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot
    )

    return Join-Path (Get-DevKitPrivateRoot -ProjectRoot $ProjectRoot) 'manifest.json'
}

function New-DevKitPrivateManifest {
    [CmdletBinding()]
    param()

    return [pscustomobject]@{
        schema    = 3
        entries   = @()
        inventory = @()
    }
}

function Read-DevKitPrivateManifest {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [switch]$AllowMissing
    )

    $Path = Get-DevKitPrivateManifestPath -ProjectRoot $ProjectRoot
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        if ($AllowMissing) {
            return New-DevKitPrivateManifest
        }
        throw "Private data manifest not found: '$Path'. Run devkit private collect first."
    }

    $Item = Get-Item -LiteralPath $Path -Force
    if (Test-DevKitIsLink -Item $Item) {
        throw (New-DevKitExitException -ExitCode 4 -Message 'The private data manifest must not be a link.')
    }

    try {
        $Raw = [System.IO.File]::ReadAllText($Path) | ConvertFrom-Json -ErrorAction Stop
    }
    catch {
        throw "Private data manifest '$Path' is not valid JSON. $($_.Exception.Message)"
    }

    $SchemaValue = Get-DevKitProperty -Object $Raw -Name 'schema'
    $SchemaNumber = 0
    if ($null -eq $SchemaValue -or -not [int]::TryParse([string]$SchemaValue, [ref]$SchemaNumber) -or $SchemaNumber -notin @(1, 2, 3)) {
        throw "Private data manifest '$Path' has unsupported schema '$SchemaValue'. Expected 1, 2 or 3."
    }

    return [pscustomobject]@{
        schema    = $SchemaNumber
        entries   = @(Get-DevKitProperty -Object $Raw -Name 'entries' -Default @())
        inventory = @(Get-DevKitProperty -Object $Raw -Name 'inventory' -Default @())
    }
}

function Write-DevKitPrivateManifest {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [Parameter(Mandatory = $true)]$Manifest
    )

    $Path = Get-DevKitPrivateManifestPath -ProjectRoot $ProjectRoot
    $Parent = Split-Path -Parent $Path
    if (-not (Test-Path -LiteralPath $Parent -PathType Container)) {
        New-Item -ItemType Directory -Path $Parent -Force | Out-Null
    }
    $Item = Get-Item -LiteralPath $Path -Force -ErrorAction SilentlyContinue
    if ($null -ne $Item -and (Test-DevKitIsLink -Item $Item)) {
        throw (New-DevKitExitException -ExitCode 4 -Message 'The private data manifest must not be a link.')
    }

    $Json = $Manifest | ConvertTo-Json -Depth 10
    $TempPath = $Path + '.tmp'
    Write-DevKitTextFile -Path $TempPath -Content ($Json + [Environment]::NewLine)
    Move-Item -LiteralPath $TempPath -Destination $Path -Force
}

function Get-DevKitPrivateEntries {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Manifest
    )

    $Entries = @()
    foreach ($Entry in @(Get-DevKitProperty -Object $Manifest -Name 'entries' -Default @())) {
        if ($null -eq $Entry) {
            continue
        }
        $Entries += [pscustomobject]@{
            id          = [string](Get-DevKitProperty -Object $Entry -Name 'id' -Default '')
            source      = [string](Get-DevKitProperty -Object $Entry -Name 'source' -Default '')
            destination = [string](Get-DevKitProperty -Object $Entry -Name 'destination' -Default '')
            kind        = [string](Get-DevKitProperty -Object $Entry -Name 'kind' -Default 'file')
            linkType    = [string](Get-DevKitProperty -Object $Entry -Name 'linkType' -Default 'file')
            sha256      = [string](Get-DevKitProperty -Object $Entry -Name 'sha256' -Default '')
            size        = [long](Get-DevKitProperty -Object $Entry -Name 'size' -Default 0)
            collectedAt = [string](Get-DevKitProperty -Object $Entry -Name 'collectedAt' -Default '')
            status      = [string](Get-DevKitProperty -Object $Entry -Name 'status' -Default 'collected')
            prunedAt    = [string](Get-DevKitProperty -Object $Entry -Name 'prunedAt' -Default '')
            restoredAt  = [string](Get-DevKitProperty -Object $Entry -Name 'restoredAt' -Default '')
        }
    }
    return $Entries
}

function Get-DevKitPrivateSensitiveReason {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Name
    )

    if ($Name -match '^\.env$' -or ($Name -match '^\.env\.' -and $Name -notmatch '^\.env\.example$')) {
        return 'environment files are secrets'
    }
    if ($Name -match '(?i)\.(pem|key|pfx|p12|kdbx|keystore|jks|secret|secrets)$') {
        return 'key and secret containers are not allowed'
    }
    if ($Name -match '(?i)^(id_rsa|id_dsa|id_ecdsa|id_ed25519)$') {
        return 'private keys are not allowed'
    }
    if ($Name -match '(?i)^(credentials|secrets?)(\..*)?$') {
        return 'credential files are not allowed'
    }
    return ''
}

function Get-DevKitPrivateFileList {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$RootPath,
        [switch]$RefuseSkipped
    )

    $Results = New-Object System.Collections.ArrayList
    $Stack = New-Object System.Collections.Stack
    $Stack.Push($RootPath)
    while ($Stack.Count -gt 0) {
        $Directory = [string]$Stack.Pop()
        foreach ($Item in @(Get-ChildItem -LiteralPath $Directory -Force -ErrorAction Stop)) {
            if ($Item.Name -eq '.git' -or $Item.Name -eq '.devkit') {
                if ($RefuseSkipped) {
                    throw (New-DevKitExitException -ExitCode 4 -Message "Refusing to collect a directory that contains '$($Item.Name)' metadata: '$($Item.FullName)'.")
                }
                continue
            }
            if (Test-DevKitIsLink -Item $Item) {
                if ($RefuseSkipped) {
                    throw (New-DevKitExitException -ExitCode 4 -Message "Refusing to collect a directory that contains a link: '$($Item.FullName)'.")
                }
                continue
            }
            if ($Item.PSIsContainer) {
                $Stack.Push($Item.FullName)
            }
            else {
                [void]$Results.Add($Item.FullName)
            }
        }
    }
    return @($Results)
}

function Get-DevKitPrivateTreeState {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$RootPath
    )

    $Item = Get-Item -LiteralPath $RootPath -Force -ErrorAction Stop
    if (-not $Item.PSIsContainer) {
        throw "Expected a directory for the tree hash: '$RootPath'"
    }

    $Records = @()
    $Total = [long]0
    foreach ($File in @(Get-DevKitPrivateFileList -RootPath $RootPath)) {
        $Relative = (Get-DevKitRelativePath -RootPath $RootPath -Path $File) -replace '\\', '/'
        $Size = [long]((Get-Item -LiteralPath $File -Force).Length)
        $Total += $Size
        $Records += [pscustomobject]@{
            Relative = $Relative
            Hash     = Get-DevKitFileHash -Path $File
            Size     = $Size
        }
    }

    $Records = @($Records | Sort-Object -Property Relative)
    $Lines = @($Records | ForEach-Object { "{0}`0{1}" -f $_.Relative, $_.Hash })
    return [pscustomobject]@{
        Hash  = Get-DevKitStringHash -Value ($Lines -join "`n")
        Size  = $Total
        Count = $Records.Count
        Files = @($Records)
    }
}

function Get-DevKitPrivateUnitState {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Path
    )

    $Item = Get-Item -LiteralPath $Path -Force -ErrorAction Stop
    if ($Item.PSIsContainer) {
        $Tree = Get-DevKitPrivateTreeState -RootPath $Path
        return [pscustomobject]@{
            Kind = 'directory'
            Hash = $Tree.Hash
            Size = $Tree.Size
        }
    }

    return [pscustomobject]@{
        Kind = 'file'
        Hash = Get-DevKitFileHash -Path $Path
        Size = [long]$Item.Length
    }
}

function Format-DevKitPrivateSize {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][long]$Bytes
    )

    if ($Bytes -lt 1MB) {
        return ('{0} bytes' -f $Bytes)
    }
    return ('{0:0.#} MB' -f ($Bytes / 1MB))
}

function Assert-DevKitPrivateSize {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string[]]$Files,
        [Parameter(Mandatory = $true)][long]$MaxFileBytes,
        [Parameter(Mandatory = $true)][long]$MaxTotalBytes,
        [switch]$Force
    )

    if ($Force) {
        return
    }

    $Total = [long]0
    foreach ($File in $Files) {
        $Size = [long]((Get-Item -LiteralPath $File -Force).Length)
        if ($Size -gt $MaxFileBytes) {
            throw (New-DevKitExitException -ExitCode 4 -Message ("Private data is too large: {0} in '{1}' (limit {2} per file). Move datasets to a datasets mount, or rerun with -Force." -f (Format-DevKitPrivateSize -Bytes $Size), $File, (Format-DevKitPrivateSize -Bytes $MaxFileBytes)))
        }
        $Total += $Size
    }

    if ($Total -gt $MaxTotalBytes) {
        throw (New-DevKitExitException -ExitCode 4 -Message ("Private data is too large: {0} across {1} files (limit {2}). Move datasets to a datasets mount, or rerun with -Force." -f (Format-DevKitPrivateSize -Bytes $Total), @($Files).Count, (Format-DevKitPrivateSize -Bytes $MaxTotalBytes)))
    }
}

function Assert-DevKitPrivateStoreCommitted {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [Parameter(Mandatory = $true)][string]$Destination,
        [Parameter(Mandatory = $true)][string]$DestinationFull
    )

    $DevKitRoot = Join-Path $ProjectRoot '.devkit'
    $RepositoryRelative = Get-DevKitPrivateRepositoryRelativePath -ProjectRoot $ProjectRoot -Path $DestinationFull
    $List = Invoke-DevKitScopedGit -RepositoryPath $DevKitRoot -Arguments @('ls-files', '--', $RepositoryRelative)
    $Tracked = @($List.Output | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) })
    if ($List.ExitCode -ne 0 -or $Tracked.Count -eq 0) {
        throw "Collected copy is not committed: '$Destination'. Commit it before pruning the source."
    }
    $Status = Invoke-DevKitScopedGit -RepositoryPath $DevKitRoot -Arguments @('status', '--porcelain', '--', $RepositoryRelative)
    if (@($Status.Output | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) }).Count -gt 0) {
        throw "Collected copy has uncommitted changes: '$Destination'. Commit it before pruning the source."
    }
}

function Get-DevKitPrivateRepositoryRoot {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Path
    )

    if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
        return ''
    }
    $Directory = $Path
    if (Test-Path -LiteralPath $Path -PathType Leaf) {
        $Directory = Split-Path -Parent $Path
    }
    if ([string]::IsNullOrWhiteSpace($Directory)) {
        return ''
    }

    $Result = Invoke-DevKitScopedGit -RepositoryPath $Directory -Arguments @('rev-parse', '--show-toplevel')
    if ($Result.ExitCode -ne 0 -or $Result.Output.Count -eq 0) {
        return ''
    }
    $TopLevel = [string]($Result.Output | Select-Object -Last 1)
    if ([string]::IsNullOrWhiteSpace($TopLevel)) {
        return ''
    }
    return Get-DevKitNormalizedPath -Path $TopLevel.Trim()
}

function Get-DevKitPrivateSourceState {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Path
    )

    $RepositoryRoot = Get-DevKitPrivateRepositoryRoot -Path $Path
    if ([string]::IsNullOrWhiteSpace($RepositoryRoot)) {
        return [pscustomobject]@{
            RepositoryRoot = ''
            Tracked        = $false
            Dirty          = $false
        }
    }

    $Relative = Get-DevKitRelativePath -RootPath $RepositoryRoot -Path $Path
    $Tracked = (Invoke-DevKitScopedGit -RepositoryPath $RepositoryRoot -Arguments @('ls-files', '--error-unmatch', '--', $Relative)).ExitCode -eq 0
    $Status = Invoke-DevKitScopedGit -RepositoryPath $RepositoryRoot -Arguments @('status', '--porcelain', '--untracked-files=all', '--', $Relative)
    $Dirty = $false
    foreach ($Line in @($Status.Output)) {
        $Text = [string]$Line
        if ([string]::IsNullOrWhiteSpace($Text)) {
            continue
        }
        if (-not $Text.StartsWith('??')) {
            $Dirty = $true
            break
        }
    }

    return [pscustomobject]@{
        RepositoryRoot = $RepositoryRoot
        Tracked        = [bool]$Tracked
        Dirty          = [bool]$Dirty
    }
}

function Assert-DevKitPrivateSource {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [Parameter(Mandatory = $true)][string]$SourcePath,
        [switch]$IsDirectory
    )

    $FullPath = Get-DevKitNormalizedPath -Path $SourcePath
    if (-not (Test-Path -LiteralPath $FullPath)) {
        throw "Private data source not found: '$FullPath'"
    }
    if (Test-DevKitSamePath -FirstPath $ProjectRoot -SecondPath $FullPath) {
        throw (New-DevKitExitException -ExitCode 4 -Message 'Refusing to collect the whole project. Pass a file or a subdirectory.')
    }
    if (-not (Test-DevKitPathWithin -ParentPath $ProjectRoot -ChildPath $FullPath)) {
        throw (New-DevKitExitException -ExitCode 4 -Message "Private data source must be inside the project: '$FullPath'")
    }

    $Relative = (Get-DevKitRelativePath -RootPath $ProjectRoot -Path $FullPath) -replace '\\', '/'
    $Segments = @($Relative -split '/')
    if ($Segments -contains '.git') {
        throw (New-DevKitExitException -ExitCode 4 -Message 'Refusing to collect Git metadata.')
    }
    if ($Segments -contains '.devkit') {
        throw (New-DevKitExitException -ExitCode 4 -Message 'Refusing to collect data already inside the project DevKit repository.')
    }

    $Item = Get-Item -LiteralPath $FullPath -Force
    if (Test-DevKitIsLink -Item $Item) {
        throw (New-DevKitExitException -ExitCode 4 -Message "Refusing to follow a link: '$FullPath'")
    }
    if ($IsDirectory -and -not $Item.PSIsContainer) {
        throw "Expected a directory: '$FullPath'"
    }
    if (-not $IsDirectory -and $Item.PSIsContainer) {
        throw "Expected a file: '$FullPath'"
    }

    $Files = @()
    if ($IsDirectory) {
        $Files = @(Get-DevKitPrivateFileList -RootPath $FullPath -RefuseSkipped)
    }
    else {
        $Files = @($FullPath)
    }
    if ($Files.Count -eq 0) {
        throw "No files found under '$FullPath'."
    }

    foreach ($File in $Files) {
        $Leaf = Split-Path -Leaf $File
        $Reason = Get-DevKitPrivateSensitiveReason -Name $Leaf
        if (-not [string]::IsNullOrWhiteSpace($Reason)) {
            throw (New-DevKitExitException -ExitCode 4 -Message "Refusing to collect '$Leaf': $Reason.")
        }

        $State = Get-DevKitPrivateSourceState -Path $File
        if ($State.Tracked) {
            throw (New-DevKitExitException -ExitCode 4 -Message "Refusing to collect a tracked file: '$File'. Commit, remove or untrack it first.")
        }
        if ($State.Dirty) {
            throw (New-DevKitExitException -ExitCode 4 -Message "Refusing to collect a file with uncommitted changes: '$File'.")
        }
    }

    return $Files
}

function Resolve-DevKitPrivateDestination {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [string]$Destination = '',
        [Parameter(Mandatory = $true)][string]$SourcePath,
        [switch]$SourceIsDirectory
    )

    $PrivateRoot = Get-DevKitPrivateRoot -ProjectRoot $ProjectRoot
    $Value = $Destination.Trim()
    if ([string]::IsNullOrWhiteSpace($Value)) {
        $Value = 'collected/' + (Split-Path -Leaf $SourcePath)
    }
    $HadTrailingSeparator = $Value.EndsWith('/') -or $Value.EndsWith('\')
    $Value = ($Value -replace '\\', '/').Trim('/')
    if ([System.IO.Path]::IsPathRooted($Value) -or $Value -match '(^|/)\.\.(/|$)') {
        throw (New-DevKitExitException -ExitCode 4 -Message "Private data destination must be a relative path under .devkit/private: '$Destination'")
    }

    $FullPath = Get-DevKitNormalizedPath -Path (Join-Path $PrivateRoot $Value)
    if (-not (Test-DevKitPathWithin -ParentPath $PrivateRoot -ChildPath $FullPath)) {
        throw (New-DevKitExitException -ExitCode 4 -Message "Private data destination escapes .devkit/private: '$Destination'")
    }

    if (-not $SourceIsDirectory) {
        $IsContainer = Test-Path -LiteralPath $FullPath -PathType Container
        if ($HadTrailingSeparator -or $IsContainer) {
            $FullPath = Join-Path $FullPath (Split-Path -Leaf $SourcePath)
        }
    }

    return Get-DevKitNormalizedPath -Path $FullPath
}

function Get-DevKitPrivateProjectRelativePath {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [Parameter(Mandatory = $true)][string]$Path
    )

    return (Get-DevKitRelativePath -RootPath $ProjectRoot -Path $Path) -replace '\\', '/'
}

function Get-DevKitPrivateRepositoryRelativePath {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [Parameter(Mandatory = $true)][string]$Path
    )

    $DevKitRoot = Join-Path $ProjectRoot '.devkit'
    return (Get-DevKitRelativePath -RootPath $DevKitRoot -Path $Path) -replace '\\', '/'
}

function Invoke-DevKitPrivateCommit {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [Parameter(Mandatory = $true)][string[]]$Paths,
        [Parameter(Mandatory = $true)][string]$Message,
        [switch]$Approve
    )

    $AddArguments = @('add', '--') + $Paths
    $Add = Invoke-DevKitProjectGitCommand -Path $ProjectRoot -Arguments $AddArguments -Approve:$Approve
    if ($Add.ExitCode -ne 0) {
        return $Add
    }
    return Invoke-DevKitProjectGitCommand -Path $ProjectRoot -Arguments @('commit', '-m', $Message) -Approve:$Approve
}

function Invoke-DevKitPrivateCollect {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [Parameter(Mandatory = $true)][string]$Source,
        [string]$Destination = '',
        [switch]$Force,
        [long]$MaxFileBytes = 100MB,
        [long]$MaxTotalBytes = 500MB,
        [switch]$Approve
    )

    $SourceFull = Resolve-DevKitProjectPath `
        -Value $Source `
        -ProjectRoot $ProjectRoot `
        -EngineRoot $script:DevKitSourceRoot
    $SourceItem = Get-Item -LiteralPath $SourceFull -Force
    $SourceIsDirectory = [bool]$SourceItem.PSIsContainer

    $SourceRelative = Get-DevKitPrivateProjectRelativePath -ProjectRoot $ProjectRoot -Path $SourceFull
    $Manifest = Read-DevKitPrivateManifest -ProjectRoot $ProjectRoot -AllowMissing
    $Entries = @(Get-DevKitPrivateEntries -Manifest $Manifest)
    $Existing = @($Entries | Where-Object { $_.source -eq $SourceRelative } | Select-Object -First 1)
    if ($Existing.Count -gt 0 -and $Existing[0].status -eq 'linked') {
        $Entry = $Existing[0]
        $DestinationFull = Resolve-DevKitProjectPath `
            -Value $Entry.destination `
            -ProjectRoot $ProjectRoot `
            -EngineRoot $script:DevKitSourceRoot
        $LinkState = Get-DevKitLinkState -LinkPath $SourceFull -TargetPath $DestinationFull
        if (-not $LinkState.IsLink -or -not $LinkState.Matches) {
            throw "Private data '$SourceRelative' is linked but the source link is missing or points elsewhere. Run devkit private verify."
        }
        if ((Get-DevKitPrivateUnitState -Path $DestinationFull).Hash -ne $Entry.sha256) {
            throw "Private data '$SourceRelative' does not match the manifest. Run devkit private verify."
        }
        $CommitPaths = @('private/manifest.json')
        $CommitPath = Get-DevKitPrivateRepositoryRelativePath -ProjectRoot $ProjectRoot -Path $DestinationFull
        if ($CommitPaths -notcontains $CommitPath) {
            $CommitPaths += $CommitPath
        }
        $Commit = Invoke-DevKitPrivateCommit `
            -ProjectRoot $ProjectRoot `
            -Paths $CommitPaths `
            -Message 'Collect private data (resume)' `
            -Approve:$Approve
        return [pscustomobject]@{
            ExitCode     = $Commit.ExitCode
            Entries      = @($Entry)
            ManifestPath = (Get-DevKitPrivateManifestPath -ProjectRoot $ProjectRoot)
            Commit       = $Commit
        }
    }
    if ($Existing.Count -gt 0) {
        throw "Private data '$SourceRelative' already has a manifest entry with status '$($Existing[0].status)'. Run devkit private verify or devkit private list."
    }

    $Files = @(Assert-DevKitPrivateSource -ProjectRoot $ProjectRoot -SourcePath $SourceFull -IsDirectory:$SourceIsDirectory)
    Assert-DevKitPrivateSize `
        -Files $Files `
        -MaxFileBytes $MaxFileBytes `
        -MaxTotalBytes $MaxTotalBytes `
        -Force:$Force

    $DestinationFull = Resolve-DevKitPrivateDestination `
        -ProjectRoot $ProjectRoot `
        -Destination $Destination `
        -SourcePath $SourceFull `
        -SourceIsDirectory:$SourceIsDirectory
    if ($SourceIsDirectory -and (Test-Path -LiteralPath $DestinationFull -PathType Leaf)) {
        throw (New-DevKitExitException -ExitCode 4 -Message "Private data destination is a file, not a directory: '$DestinationFull'")
    }
    if ($SourceIsDirectory -and (Test-Path -LiteralPath $DestinationFull -PathType Container)) {
        throw (New-DevKitExitException -ExitCode 4 -Message "Private data destination already exists: '$DestinationFull'")
    }
    if (-not $SourceIsDirectory -and (Test-Path -LiteralPath $DestinationFull -PathType Container)) {
        throw (New-DevKitExitException -ExitCode 4 -Message "Private data destination is a directory, not a file: '$DestinationFull'")
    }

    $DestinationRelative = Get-DevKitPrivateProjectRelativePath -ProjectRoot $ProjectRoot -Path $DestinationFull

    $SourceState = Get-DevKitPrivateSourceState -Path $SourceFull
    $RepositoryRoot = $SourceState.RepositoryRoot

    $PrivateRoot = Get-DevKitPrivateRoot -ProjectRoot $ProjectRoot
    if (-not (Test-Path -LiteralPath $PrivateRoot -PathType Container)) {
        New-Item -ItemType Directory -Path $PrivateRoot -Force | Out-Null
    }

    $StagingRoot = Join-Path $PrivateRoot ('.staging/' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $StagingRoot -Force | Out-Null
    $UnitRoot = Join-Path $StagingRoot (Split-Path -Leaf $SourceFull)
    $CreatedStore = $false
    try {
        if ($SourceIsDirectory) {
            Copy-Item -LiteralPath $SourceFull -Destination $UnitRoot -Recurse -Force
        }
        else {
            Copy-Item -LiteralPath $SourceFull -Destination $UnitRoot -Force
        }

        foreach ($File in $Files) {
            $StagePath = if ($SourceIsDirectory) {
                $Relative = Get-DevKitRelativePath -RootPath $SourceFull -Path $File
                Join-Path $UnitRoot $Relative
            }
            else {
                $UnitRoot
            }
            if (-not (Test-Path -LiteralPath $StagePath -PathType Leaf)) {
                throw "Staged file is missing: '$StagePath'."
            }
            $SourceHash = Get-DevKitFileHash -Path $File
            $StageHash = Get-DevKitFileHash -Path $StagePath
            if ($SourceHash -ne $StageHash) {
                throw "Hash mismatch while copying '$File'."
            }
        }

        if (-not $SourceIsDirectory -and (Test-Path -LiteralPath $DestinationFull -PathType Leaf)) {
            if ((Get-DevKitFileHash -Path $DestinationFull) -ne (Get-DevKitFileHash -Path $UnitRoot)) {
                throw (New-DevKitExitException -ExitCode 4 -Message "A different file already exists at '$DestinationFull'. Refusing to overwrite it.")
            }
        }
        else {
            $DestinationParent = Split-Path -Parent $DestinationFull
            if (-not [string]::IsNullOrWhiteSpace($DestinationParent) -and -not (Test-Path -LiteralPath $DestinationParent -PathType Container)) {
                New-Item -ItemType Directory -Path $DestinationParent -Force | Out-Null
            }
            Move-Item -LiteralPath $UnitRoot -Destination $DestinationFull
            $CreatedStore = $true
        }
    }
    finally {
        if (Test-Path -LiteralPath $StagingRoot) {
            Remove-Item -LiteralPath $StagingRoot -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    $LinkKind = if ($SourceIsDirectory) { 'Directory' } else { 'File' }
    $LinkType = if ($SourceIsDirectory) { 'entry-folder' } else { 'file' }
    try {
        if ($SourceIsDirectory) {
            Remove-DevKitTree -Path $SourceFull
        }
        else {
            Remove-Item -LiteralPath $SourceFull -Force
        }
        Set-DevKitLink -LinkPath $SourceFull -TargetPath $DestinationFull -Kind $LinkKind | Out-Null
        if (-not [string]::IsNullOrWhiteSpace($RepositoryRoot)) {
            $ExcludeEntry = Get-DevKitExcludeEntry -BasePath $RepositoryRoot -TargetPath $SourceFull
            if (-not [string]::IsNullOrWhiteSpace($ExcludeEntry)) {
                Add-DevKitGitExcludeEntries -RepositoryPath $RepositoryRoot -Entries @($ExcludeEntry) | Out-Null
            }
        }
    }
    catch {
        $Failure = $_
        try {
            $Partial = Get-Item -LiteralPath $SourceFull -Force -ErrorAction SilentlyContinue
            if ($null -ne $Partial -and (Test-DevKitIsLink -Item $Partial)) {
                Remove-DevKitLinkPath -Path $SourceFull
            }
        }
        catch {
        }
        try {
            if (-not (Test-Path -LiteralPath $SourceFull) -and (Test-Path -LiteralPath $DestinationFull)) {
                if ($CreatedStore) {
                    Move-Item -LiteralPath $DestinationFull -Destination $SourceFull
                }
                else {
                    Copy-DevKitPath -SourcePath $DestinationFull -DestinationPath $SourceFull
                }
            }
        }
        catch {
            throw "Private data rollback failed. The collected copy remains at '$DestinationFull'. $($_.Exception.Message)"
        }
        throw $Failure
    }

    $UnitState = Get-DevKitPrivateUnitState -Path $DestinationFull
    $Now = (Get-Date).ToUniversalTime().ToString('o')
    $Entry = [pscustomobject]@{
        id          = [guid]::NewGuid().ToString('N').Substring(0, 12)
        source      = $SourceRelative
        destination = $DestinationRelative
        kind        = if ($SourceIsDirectory) { 'directory' } else { 'file' }
        linkType    = $LinkType
        sha256      = $UnitState.Hash
        size        = $UnitState.Size
        collectedAt = $Now
        status      = 'linked'
        prunedAt    = ''
        restoredAt  = ''
    }

    $Entries += $Entry
    $Manifest.entries = @($Entries)
    $Manifest.schema = 3
    Write-DevKitPrivateManifest -ProjectRoot $ProjectRoot -Manifest $Manifest
    $ExpectedTrackedPaths = @($DestinationRelative, '.devkit/private/manifest.json')
    $null = New-DevKitInventoryScan -ProjectRoot $ProjectRoot -ExpectedTrackedPaths $ExpectedTrackedPaths

    $CommitPaths = @('private/manifest.json')
    $CommitPath = Get-DevKitPrivateRepositoryRelativePath -ProjectRoot $ProjectRoot -Path $DestinationFull
    if ($CommitPaths -notcontains $CommitPath) {
        $CommitPaths += $CommitPath
    }

    $Commit = Invoke-DevKitPrivateCommit `
        -ProjectRoot $ProjectRoot `
        -Paths $CommitPaths `
        -Message ("Collect private data ({0} files)" -f $Files.Count) `
        -Approve:$Approve

    return [pscustomobject]@{
        ExitCode     = $Commit.ExitCode
        Entries      = @($Entry)
        ManifestPath = (Get-DevKitPrivateManifestPath -ProjectRoot $ProjectRoot)
        Commit       = $Commit
    }
}

function Invoke-DevKitPrivateVerify {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [string]$Id = ''
    )

    $Manifest = Read-DevKitPrivateManifest -ProjectRoot $ProjectRoot
    $Entries = @(Get-DevKitPrivateEntries -Manifest $Manifest)
    if (-not [string]::IsNullOrWhiteSpace($Id)) {
        $Entries = @($Entries | Where-Object { $_.id -eq $Id })
        if ($Entries.Count -eq 0) {
            throw "Private data entry not found: '$Id'"
        }
    }

    $Results = @()
    $Failed = 0
    foreach ($Entry in $Entries) {
        $DestinationFull = Resolve-DevKitProjectPath `
            -Value $Entry.destination `
            -ProjectRoot $ProjectRoot `
            -EngineRoot $script:DevKitSourceRoot
        $SourceFull = Resolve-DevKitProjectPath `
            -Value $Entry.source `
            -ProjectRoot $ProjectRoot `
            -EngineRoot $script:DevKitSourceRoot
        $IsDirectory = $Entry.kind -eq 'directory'

        $DestinationHash = ''
        $DestinationOk = $false
        if ($IsDirectory) {
            if (Test-Path -LiteralPath $DestinationFull -PathType Container) {
                $DestinationState = Get-DevKitPrivateTreeState -RootPath $DestinationFull
                $DestinationHash = $DestinationState.Hash
                $DestinationOk = $DestinationHash -eq $Entry.sha256
            }
        }
        elseif (Test-Path -LiteralPath $DestinationFull -PathType Leaf) {
            $DestinationHash = Get-DevKitFileHash -Path $DestinationFull
            $DestinationOk = $DestinationHash -eq $Entry.sha256
        }

        $SourceOk = $true
        switch ($Entry.status) {
            'linked' {
                $LinkState = Get-DevKitLinkState -LinkPath $SourceFull -TargetPath $DestinationFull
                $SourceOk = [bool]$LinkState.IsLink -and [bool]$LinkState.Matches
            }
            'pruned' {
                $SourceOk = -not (Test-Path -LiteralPath $SourceFull)
            }
            'restored' {
                if ($IsDirectory) {
                    $SourceOk = (Test-Path -LiteralPath $SourceFull -PathType Container) -and
                        ((Get-DevKitPrivateTreeState -RootPath $SourceFull).Hash -eq $Entry.sha256)
                }
                else {
                    $SourceOk = (Test-Path -LiteralPath $SourceFull -PathType Leaf) -and
                        ((Get-DevKitFileHash -Path $SourceFull) -eq $Entry.sha256)
                }
            }
            'collected' {
                $SourceOk = (Test-Path -LiteralPath $SourceFull -PathType Leaf) -and
                    ((Get-DevKitFileHash -Path $SourceFull) -eq $Entry.sha256)
            }
            default {
                $SourceOk = $false
            }
        }

        $Ok = $DestinationOk -and $SourceOk
        if (-not $Ok) {
            $Failed++
        }
        $Results += [pscustomobject]@{
            Id              = $Entry.id
            Source          = $Entry.source
            Destination     = $Entry.destination
            Kind            = $Entry.kind
            Status          = $Entry.status
            DestinationOk   = $DestinationOk
            SourceOk        = $SourceOk
            DestinationHash = $DestinationHash
            ExpectedHash    = $Entry.sha256
            Ok              = $Ok
        }
    }

    return [pscustomobject]@{
        Ok      = ($Failed -eq 0)
        Failed  = $Failed
        Results = $Results
    }
}

function Get-DevKitPrivatePruneTargets {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [string]$Id = '',
        [switch]$All
    )

    $Manifest = Read-DevKitPrivateManifest -ProjectRoot $ProjectRoot
    $Entries = @(Get-DevKitPrivateEntries -Manifest $Manifest)
    if ($All) {
        $Targets = @($Entries | Where-Object { $_.status -in @('linked', 'collected') })
    }
    elseif (-not [string]::IsNullOrWhiteSpace($Id)) {
        $Targets = @($Entries | Where-Object { $_.id -eq $Id })
        if ($Targets.Count -eq 0) {
            throw "Private data entry not found: '$Id'"
        }
    }
    else {
        throw 'Pass -PrivateId or -PrivateAll to prune private data.'
    }

    if ($Targets.Count -eq 0) {
        throw 'No collected private data entries match the request.'
    }
    return [pscustomobject]@{
        Manifest = $Manifest
        Entries  = $Entries
        Targets  = $Targets
    }
}

function Invoke-DevKitPrivatePrune {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [string]$Id = '',
        [switch]$All,
        [switch]$Approve
    )

    if (-not $Approve) {
        throw (New-DevKitExitException -ExitCode 3 -Message 'Pruning removes the source link and keeps the private copy. Rerun with -Approve only after the collected copy is committed.')
    }

    $Selection = Get-DevKitPrivatePruneTargets -ProjectRoot $ProjectRoot -Id $Id -All:$All
    $Pruned = @()
    $Prepared = @()
    $Now = (Get-Date).ToUniversalTime().ToString('o')

    foreach ($Entry in $Selection.Targets) {
        if ($Entry.status -notin @('linked', 'collected')) {
            throw "Private data entry '$($Entry.id)' is not in the linked or collected state."
        }
        $DestinationFull = Resolve-DevKitProjectPath `
            -Value $Entry.destination `
            -ProjectRoot $ProjectRoot `
            -EngineRoot $script:DevKitSourceRoot
        $SourceFull = Resolve-DevKitProjectPath `
            -Value $Entry.source `
            -ProjectRoot $ProjectRoot `
            -EngineRoot $script:DevKitSourceRoot
        $IsDirectory = $Entry.kind -eq 'directory'

        if ($IsDirectory) {
            if (-not (Test-Path -LiteralPath $DestinationFull -PathType Container)) {
                throw "Collected copy is missing: '$($Entry.destination)'. Run devkit private verify."
            }
            if ((Get-DevKitPrivateTreeState -RootPath $DestinationFull).Hash -ne $Entry.sha256) {
                throw "Collected copy does not match the manifest: '$($Entry.destination)'. Run devkit private verify."
            }
        }
        else {
            if (-not (Test-Path -LiteralPath $DestinationFull -PathType Leaf)) {
                throw "Collected copy is missing: '$($Entry.destination)'. Run devkit private verify."
            }
            if ((Get-DevKitFileHash -Path $DestinationFull) -ne $Entry.sha256) {
                throw "Collected copy does not match the manifest: '$($Entry.destination)'. Run devkit private verify."
            }
        }

        Assert-DevKitPrivateStoreCommitted `
            -ProjectRoot $ProjectRoot `
            -Destination $Entry.destination `
            -DestinationFull $DestinationFull

        if ($Entry.status -eq 'linked') {
            $LinkState = Get-DevKitLinkState -LinkPath $SourceFull -TargetPath $DestinationFull
            if (-not $LinkState.IsLink -or -not $LinkState.Matches) {
                throw "Source is not the expected link: '$($Entry.source)'. Run devkit private verify."
            }
            $State = Get-DevKitPrivateSourceState -Path $SourceFull
            if ($State.Tracked) {
                throw (New-DevKitExitException -ExitCode 4 -Message "Source link is tracked: '$($Entry.source)'. Refusing to remove it.")
            }
            $Prepared += [pscustomobject]@{
                Entry  = $Entry
                Source = $SourceFull
                Action = 'link'
            }
            continue
        }

        if (-not (Test-Path -LiteralPath $SourceFull -PathType Leaf)) {
            throw "Source is already missing: '$($Entry.source)'. Run devkit private verify or devkit private restore."
        }
        if ((Get-DevKitFileHash -Path $SourceFull) -ne $Entry.sha256) {
            throw (New-DevKitExitException -ExitCode 4 -Message "Source changed after collection: '$($Entry.source)'. Refusing to delete it.")
        }
        $State = Get-DevKitPrivateSourceState -Path $SourceFull
        if ($State.Tracked) {
            throw (New-DevKitExitException -ExitCode 4 -Message "Source is tracked: '$($Entry.source)'. Refusing to delete it.")
        }
        if ($State.Dirty) {
            throw (New-DevKitExitException -ExitCode 4 -Message "Source has uncommitted changes: '$($Entry.source)'. Refusing to delete it.")
        }
        $Prepared += [pscustomobject]@{
            Entry  = $Entry
            Source = $SourceFull
            Action = 'copy'
        }
    }

    foreach ($Item in $Prepared) {
        if ($Item.Action -eq 'link') {
            Remove-DevKitLinkPath -Path $Item.Source
        }
        else {
            Remove-Item -LiteralPath $Item.Source -ErrorAction Stop
        }
        $Item.Entry.status = 'pruned'
        $Item.Entry.prunedAt = $Now
        $Pruned += $Item.Entry
    }

    $Selection.Manifest.entries = @($Selection.Entries)
    Write-DevKitPrivateManifest -ProjectRoot $ProjectRoot -Manifest $Selection.Manifest

    $Commit = Invoke-DevKitPrivateCommit `
        -ProjectRoot $ProjectRoot `
        -Paths @('private/manifest.json') `
        -Message ("Prune collected private data ({0} entries)" -f $Pruned.Count) `
        -Approve

    return [pscustomobject]@{
        ExitCode     = $Commit.ExitCode
        Entries      = $Pruned
        ManifestPath = (Get-DevKitPrivateManifestPath -ProjectRoot $ProjectRoot)
        Commit       = $Commit
    }
}

function Invoke-DevKitPrivateRestore {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [Parameter(Mandatory = $true)][string]$Id,
        [switch]$Approve
    )

    if (-not $Approve) {
        throw (New-DevKitExitException -ExitCode 3 -Message 'Restoring writes the original path back into the project. Rerun with -Approve.')
    }

    $Manifest = Read-DevKitPrivateManifest -ProjectRoot $ProjectRoot
    $Entries = @(Get-DevKitPrivateEntries -Manifest $Manifest)
    $Entry = @($Entries | Where-Object { $_.id -eq $Id } | Select-Object -First 1)
    if ($Entry.Count -eq 0) {
        throw "Private data entry not found: '$Id'"
    }
    $Entry = $Entry[0]
    if ($Entry.status -ne 'pruned') {
        throw "Private data entry '$Id' is not pruned and cannot be restored."
    }
    $IsDirectory = $Entry.kind -eq 'directory'

    $SourceFull = Resolve-DevKitProjectPath `
        -Value $Entry.source `
        -ProjectRoot $ProjectRoot `
        -EngineRoot $script:DevKitSourceRoot
    $DestinationFull = Resolve-DevKitProjectPath `
        -Value $Entry.destination `
        -ProjectRoot $ProjectRoot `
        -EngineRoot $script:DevKitSourceRoot
    if (Test-Path -LiteralPath $SourceFull) {
        throw (New-DevKitExitException -ExitCode 4 -Message "Source already exists: '$($Entry.source)'. Refusing to overwrite it.")
    }

    if ($IsDirectory) {
        if (-not (Test-Path -LiteralPath $DestinationFull -PathType Container)) {
            throw "Collected copy is missing: '$($Entry.destination)'."
        }
        if ((Get-DevKitPrivateTreeState -RootPath $DestinationFull).Hash -ne $Entry.sha256) {
            throw "Collected copy does not match the manifest: '$($Entry.destination)'."
        }
    }
    else {
        if (-not (Test-Path -LiteralPath $DestinationFull -PathType Leaf)) {
            throw "Collected copy is missing: '$($Entry.destination)'."
        }
        if ((Get-DevKitFileHash -Path $DestinationFull) -ne $Entry.sha256) {
            throw "Collected copy does not match the manifest: '$($Entry.destination)'."
        }
    }

    Copy-DevKitPath -SourcePath $DestinationFull -DestinationPath $SourceFull
    if ($IsDirectory) {
        $RestoredHash = (Get-DevKitPrivateTreeState -RootPath $SourceFull).Hash
    }
    else {
        $RestoredHash = Get-DevKitFileHash -Path $SourceFull
    }
    if ($RestoredHash -ne $Entry.sha256) {
        if ($IsDirectory) {
            Remove-DevKitTree -Path $SourceFull -ErrorAction SilentlyContinue
        }
        else {
            Remove-Item -LiteralPath $SourceFull -Force -ErrorAction SilentlyContinue
        }
        throw 'The restored copy hash does not match the manifest. The restored path was removed.'
    }

    $Entry.status = 'restored'
    $Entry.restoredAt = (Get-Date).ToUniversalTime().ToString('o')
    $Manifest.entries = @($Entries)
    Write-DevKitPrivateManifest -ProjectRoot $ProjectRoot -Manifest $Manifest

    $Commit = Invoke-DevKitPrivateCommit `
        -ProjectRoot $ProjectRoot `
        -Paths @('private/manifest.json') `
        -Message ("Restore private data entry {0}" -f $Entry.id) `
        -Approve

    return [pscustomobject]@{
        ExitCode     = $Commit.ExitCode
        Entry        = $Entry
        ManifestPath = (Get-DevKitPrivateManifestPath -ProjectRoot $ProjectRoot)
        Commit       = $Commit
    }
}

function Get-DevKitPrivateDataList {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot
    )

    $Manifest = Read-DevKitPrivateManifest -ProjectRoot $ProjectRoot -AllowMissing
    return @(Get-DevKitPrivateEntries -Manifest $Manifest)
}
