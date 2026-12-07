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
        schema  = 1
        entries = @()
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
        throw 'The private data manifest must not be a link.'
    }

    try {
        $Raw = [System.IO.File]::ReadAllText($Path) | ConvertFrom-Json -ErrorAction Stop
    }
    catch {
        throw "Private data manifest '$Path' is not valid JSON. $($_.Exception.Message)"
    }

    $Schema = Get-DevKitProperty -Object $Raw -Name 'schema'
    if ($null -eq $Schema -or [int]$Schema -ne 1) {
        throw "Private data manifest '$Path' has unsupported schema '$Schema'. Expected 1."
    }

    return [pscustomobject]@{
        schema  = 1
        entries = @(Get-DevKitProperty -Object $Raw -Name 'entries' -Default @())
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
        throw 'The private data manifest must not be a link.'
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
        [Parameter(Mandatory = $true)][string]$RootPath
    )

    $Results = New-Object System.Collections.ArrayList
    $Stack = New-Object System.Collections.Stack
    $Stack.Push($RootPath)
    while ($Stack.Count -gt 0) {
        $Directory = [string]$Stack.Pop()
        foreach ($Item in @(Get-ChildItem -LiteralPath $Directory -Force -ErrorAction Stop)) {
            if ($Item.Name -eq '.git' -or $Item.Name -eq '.devkit') {
                continue
            }
            if (Test-DevKitIsLink -Item $Item) {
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
    if (-not (Test-DevKitPathWithin -ParentPath $ProjectRoot -ChildPath $FullPath)) {
        throw "Private data source must be inside the project: '$FullPath'"
    }
    if (Test-DevKitSamePath -FirstPath $ProjectRoot -SecondPath $FullPath) {
        throw 'Refusing to collect the whole project. Pass a file or a subdirectory.'
    }

    $Relative = (Get-DevKitRelativePath -RootPath $ProjectRoot -Path $FullPath) -replace '\\', '/'
    $Segments = @($Relative -split '/')
    if ($Segments -contains '.git') {
        throw 'Refusing to collect Git metadata.'
    }
    if ($Segments -contains '.devkit') {
        throw 'Refusing to collect data already inside the project DevKit repository.'
    }

    $Item = Get-Item -LiteralPath $FullPath -Force
    if (Test-DevKitIsLink -Item $Item) {
        throw "Refusing to follow a link: '$FullPath'"
    }
    if ($IsDirectory -and -not $Item.PSIsContainer) {
        throw "Expected a directory: '$FullPath'"
    }
    if (-not $IsDirectory -and $Item.PSIsContainer) {
        throw "Expected a file: '$FullPath'"
    }

    $Files = @()
    if ($IsDirectory) {
        $Files = @(Get-DevKitPrivateFileList -RootPath $FullPath)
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
            throw "Refusing to collect '$Leaf': $Reason."
        }

        $State = Get-DevKitPrivateSourceState -Path $File
        if ($State.Tracked) {
            throw "Refusing to collect a tracked file: '$File'. Commit, remove or untrack it first."
        }
        if ($State.Dirty) {
            throw "Refusing to collect a file with uncommitted changes: '$File'."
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
        throw "Private data destination must be a relative path under .devkit/private: '$Destination'"
    }

    $FullPath = Get-DevKitNormalizedPath -Path (Join-Path $PrivateRoot $Value)
    if (-not (Test-DevKitPathWithin -ParentPath $PrivateRoot -ChildPath $FullPath)) {
        throw "Private data destination escapes .devkit/private: '$Destination'"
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
        [switch]$Approve
    )

    $SourceFull = Resolve-DevKitProjectPath `
        -Value $Source `
        -ProjectRoot $ProjectRoot `
        -EngineRoot $script:DevKitSourceRoot
    $SourceItem = Get-Item -LiteralPath $SourceFull -Force
    $SourceIsDirectory = [bool]$SourceItem.PSIsContainer

    $Files = @(Assert-DevKitPrivateSource -ProjectRoot $ProjectRoot -SourcePath $SourceFull -IsDirectory:$SourceIsDirectory)
    $DestinationFull = Resolve-DevKitPrivateDestination `
        -ProjectRoot $ProjectRoot `
        -Destination $Destination `
        -SourcePath $SourceFull `
        -SourceIsDirectory:$SourceIsDirectory

    if ($SourceIsDirectory -and (Test-Path -LiteralPath $DestinationFull -PathType Leaf)) {
        throw "Private data destination is a file, not a directory: '$DestinationFull'"
    }

    $PrivateRoot = Get-DevKitPrivateRoot -ProjectRoot $ProjectRoot
    if (-not (Test-Path -LiteralPath $PrivateRoot -PathType Container)) {
        New-Item -ItemType Directory -Path $PrivateRoot -Force | Out-Null
    }

    $StagingRoot = Join-Path $PrivateRoot ('.staging/' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $StagingRoot -Force | Out-Null
    $Staged = @()
    try {
        foreach ($File in $Files) {
            $Relative = if ($SourceIsDirectory) {
                Get-DevKitRelativePath -RootPath $SourceFull -Path $File
            }
            else {
                Split-Path -Leaf $File
            }
            $StagePath = Join-Path $StagingRoot $Relative
            $Parent = Split-Path -Parent $StagePath
            if (-not (Test-Path -LiteralPath $Parent -PathType Container)) {
                New-Item -ItemType Directory -Path $Parent -Force | Out-Null
            }
            Copy-Item -LiteralPath $File -Destination $StagePath
            $SourceHash = Get-DevKitFileHash -Path $File
            $StageHash = Get-DevKitFileHash -Path $StagePath
            if ($SourceHash -ne $StageHash) {
                throw "Hash mismatch while copying '$File'."
            }
            $FinalPath = if ($SourceIsDirectory) {
                Join-Path $DestinationFull $Relative
            }
            else {
                $DestinationFull
            }
            $Staged += [pscustomobject]@{
                Source   = $File
                Stage    = $StagePath
                Final    = Get-DevKitNormalizedPath -Path $FinalPath
                Sha256   = $SourceHash
                Size     = [long]((Get-Item -LiteralPath $File).Length)
            }
        }

        foreach ($Item in $Staged) {
            if (-not (Test-DevKitPathWithin -ParentPath $PrivateRoot -ChildPath $Item.Final)) {
                throw "Private data destination escapes .devkit/private: '$($Item.Final)'"
            }
            if (Test-Path -LiteralPath $Item.Final -PathType Leaf) {
                if ((Get-DevKitFileHash -Path $Item.Final) -ne $Item.Sha256) {
                    throw "A different file already exists at '$($Item.Final)'. Refusing to overwrite it."
                }
            }
            elseif (Test-Path -LiteralPath $Item.Final -PathType Container) {
                throw "Private data destination is a directory: '$($Item.Final)'"
            }
        }

        foreach ($Item in $Staged) {
            $Parent = Split-Path -Parent $Item.Final
            if (-not (Test-Path -LiteralPath $Parent -PathType Container)) {
                New-Item -ItemType Directory -Path $Parent -Force | Out-Null
            }
            if (Test-Path -LiteralPath $Item.Final -PathType Leaf) {
                Remove-Item -LiteralPath $Item.Stage -Force
            }
            else {
                Move-Item -LiteralPath $Item.Stage -Destination $Item.Final
            }
        }
    }
    finally {
        if (Test-Path -LiteralPath $StagingRoot) {
            Remove-Item -LiteralPath $StagingRoot -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    $Manifest = Read-DevKitPrivateManifest -ProjectRoot $ProjectRoot -AllowMissing
    $Entries = @(Get-DevKitPrivateEntries -Manifest $Manifest)
    $Collected = @()
    $CommitPaths = @('private/manifest.json')
    $Now = (Get-Date).ToUniversalTime().ToString('o')

    foreach ($Item in $Staged) {
        $SourceRelative = Get-DevKitPrivateProjectRelativePath -ProjectRoot $ProjectRoot -Path $Item.Source
        $DestinationRelative = Get-DevKitPrivateProjectRelativePath -ProjectRoot $ProjectRoot -Path $Item.Final
        $Existing = @($Entries | Where-Object { $_.source -eq $SourceRelative -and $_.status -eq 'collected' } | Select-Object -First 1)
        if ($Existing.Count -gt 0) {
            $Entry = $Existing[0]
            if ($Entry.sha256 -ne $Item.Sha256) {
                throw "Private data '$SourceRelative' is already collected with a different hash. Run devkit private verify."
            }
            $Collected += $Entry
        }
        else {
            $Entry = [pscustomobject]@{
                id          = [guid]::NewGuid().ToString('N').Substring(0, 12)
                source      = $SourceRelative
                destination = $DestinationRelative
                sha256      = $Item.Sha256
                size        = $Item.Size
                collectedAt = $Now
                status      = 'collected'
                prunedAt    = ''
                restoredAt  = ''
            }
            $Entries += $Entry
            $Collected += $Entry
        }
        $CommitPath = Get-DevKitPrivateRepositoryRelativePath -ProjectRoot $ProjectRoot -Path $Item.Final
        if ($CommitPaths -notcontains $CommitPath) {
            $CommitPaths += $CommitPath
        }
    }

    $Manifest.entries = @($Entries)
    Write-DevKitPrivateManifest -ProjectRoot $ProjectRoot -Manifest $Manifest

    $Commit = Invoke-DevKitPrivateCommit `
        -ProjectRoot $ProjectRoot `
        -Paths $CommitPaths `
        -Message ("Collect private data ({0} files)" -f $Collected.Count) `
        -Approve:$Approve

    return [pscustomobject]@{
        ExitCode     = $Commit.ExitCode
        Entries      = $Collected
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

        $DestinationHash = ''
        $DestinationOk = $false
        if (Test-Path -LiteralPath $DestinationFull -PathType Leaf) {
            $DestinationHash = Get-DevKitFileHash -Path $DestinationFull
            $DestinationOk = $DestinationHash -eq $Entry.sha256
        }

        $SourceOk = $true
        if ($Entry.status -eq 'collected' -or $Entry.status -eq 'restored') {
            $SourceOk = (Test-Path -LiteralPath $SourceFull -PathType Leaf) -and
                ((Get-DevKitFileHash -Path $SourceFull) -eq $Entry.sha256)
        }
        elseif ($Entry.status -eq 'pruned') {
            $SourceOk = -not (Test-Path -LiteralPath $SourceFull)
        }

        $Ok = $DestinationOk -and $SourceOk
        if (-not $Ok) {
            $Failed++
        }
        $Results += [pscustomobject]@{
            Id              = $Entry.id
            Source          = $Entry.source
            Destination     = $Entry.destination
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
        $Targets = @($Entries | Where-Object { $_.status -eq 'collected' })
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
        throw 'Pruning deletes the original files. Rerun with -Approve only after the collected copy is committed.'
    }

    $Selection = Get-DevKitPrivatePruneTargets -ProjectRoot $ProjectRoot -Id $Id -All:$All
    $DevKitRoot = Join-Path $ProjectRoot '.devkit'
    $Pruned = @()
    $Prepared = @()
    $Now = (Get-Date).ToUniversalTime().ToString('o')

    foreach ($Entry in $Selection.Targets) {
        if ($Entry.status -ne 'collected') {
            throw "Private data entry '$($Entry.id)' is not in the collected state."
        }
        $DestinationFull = Resolve-DevKitProjectPath `
            -Value $Entry.destination `
            -ProjectRoot $ProjectRoot `
            -EngineRoot $script:DevKitSourceRoot
        $SourceFull = Resolve-DevKitProjectPath `
            -Value $Entry.source `
            -ProjectRoot $ProjectRoot `
            -EngineRoot $script:DevKitSourceRoot

        if (-not (Test-Path -LiteralPath $DestinationFull -PathType Leaf)) {
            throw "Collected copy is missing: '$($Entry.destination)'. Run devkit private verify."
        }
        if ((Get-DevKitFileHash -Path $DestinationFull) -ne $Entry.sha256) {
            throw "Collected copy does not match the manifest: '$($Entry.destination)'. Run devkit private verify."
        }

        $RepositoryRelative = Get-DevKitPrivateRepositoryRelativePath -ProjectRoot $ProjectRoot -Path $DestinationFull
        $Tracked = Invoke-DevKitScopedGit -RepositoryPath $DevKitRoot -Arguments @('ls-files', '--error-unmatch', '--', $RepositoryRelative)
        if ($Tracked.ExitCode -ne 0) {
            throw "Collected copy is not committed: '$($Entry.destination)'. Commit it before pruning the source."
        }
        $Status = Invoke-DevKitScopedGit -RepositoryPath $DevKitRoot -Arguments @('status', '--porcelain', '--', $RepositoryRelative)
        if (@($Status.Output | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) }).Count -gt 0) {
            throw "Collected copy has uncommitted changes: '$($Entry.destination)'. Commit it before pruning the source."
        }

        if (-not (Test-Path -LiteralPath $SourceFull -PathType Leaf)) {
            throw "Source is already missing: '$($Entry.source)'. Run devkit private verify or devkit private restore."
        }
        if ((Get-DevKitFileHash -Path $SourceFull) -ne $Entry.sha256) {
            throw "Source changed after collection: '$($Entry.source)'. Refusing to delete it."
        }
        $State = Get-DevKitPrivateSourceState -Path $SourceFull
        if ($State.Tracked) {
            throw "Source is tracked: '$($Entry.source)'. Refusing to delete it."
        }
        if ($State.Dirty) {
            throw "Source has uncommitted changes: '$($Entry.source)'. Refusing to delete it."
        }

        $Prepared += [pscustomobject]@{
            Entry  = $Entry
            Source = $SourceFull
        }
    }

    foreach ($Item in $Prepared) {
        Remove-Item -LiteralPath $Item.Source -ErrorAction Stop
        $Item.Entry.status = 'pruned'
        $Item.Entry.prunedAt = $Now
        $Pruned += $Item.Entry
    }

    $Selection.Manifest.entries = @($Selection.Entries)
    Write-DevKitPrivateManifest -ProjectRoot $ProjectRoot -Manifest $Selection.Manifest

    $Commit = Invoke-DevKitPrivateCommit `
        -ProjectRoot $ProjectRoot `
        -Paths @('private/manifest.json') `
        -Message ("Prune collected private data ({0} files)" -f $Pruned.Count) `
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
        throw 'Restoring writes the original file back into the project. Rerun with -Approve.'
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

    $SourceFull = Resolve-DevKitProjectPath `
        -Value $Entry.source `
        -ProjectRoot $ProjectRoot `
        -EngineRoot $script:DevKitSourceRoot
    $DestinationFull = Resolve-DevKitProjectPath `
        -Value $Entry.destination `
        -ProjectRoot $ProjectRoot `
        -EngineRoot $script:DevKitSourceRoot
    if (Test-Path -LiteralPath $SourceFull) {
        throw "Source already exists: '$($Entry.source)'. Refusing to overwrite it."
    }
    if (-not (Test-Path -LiteralPath $DestinationFull -PathType Leaf)) {
        throw "Collected copy is missing: '$($Entry.destination)'."
    }
    if ((Get-DevKitFileHash -Path $DestinationFull) -ne $Entry.sha256) {
        throw "Collected copy does not match the manifest: '$($Entry.destination)'."
    }

    $Parent = Split-Path -Parent $SourceFull
    if (-not (Test-Path -LiteralPath $Parent -PathType Container)) {
        New-Item -ItemType Directory -Path $Parent -Force | Out-Null
    }
    Copy-Item -LiteralPath $DestinationFull -Destination $SourceFull
    if ((Get-DevKitFileHash -Path $SourceFull) -ne $Entry.sha256) {
        Remove-Item -LiteralPath $SourceFull -Force -ErrorAction SilentlyContinue
        throw 'The restored file hash does not match the manifest. The copy was removed.'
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
