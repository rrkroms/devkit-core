Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Get-DevKitSkillsRoot {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot
    )

    return Join-Path $ProjectRoot '.devkit/skills'
}

function Get-DevKitSkillInstallPath {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [Parameter(Mandatory = $true)][string]$Id
    )

    return Join-Path (Get-DevKitSkillsRoot -ProjectRoot $ProjectRoot) $Id
}

function Get-DevKitSkillLockPath {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot
    )

    return Join-Path (Get-DevKitSkillsRoot -ProjectRoot $ProjectRoot) 'lock.json'
}

function Get-DevKitSkillCatalogPath {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$EngineRoot
    )

    return Join-Path $EngineRoot 'templates/skills/catalog.json'
}

function Assert-DevKitSkillId {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Id
    )

    if ($Id -notmatch '^[a-z0-9][a-z0-9-]*$') {
        throw "Invalid skill id '$Id'. Use lowercase kebab-case."
    }
    return $Id
}

function ConvertTo-DevKitSkillEntry {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Entry,
        [Parameter(Mandatory = $true)][string]$Context,
        [switch]$RequireInstall,
        [switch]$RequireHash
    )

    if ($null -eq $Entry) {
        throw "$Context contains an empty skill entry."
    }

    $Id = [string](Get-DevKitProperty -Object $Entry -Name 'id' -Default '')
    if ($Id -notmatch '^[a-z0-9][a-z0-9-]*$') {
        throw "$Context has invalid skill id '$Id'. Use lowercase kebab-case."
    }

    $Source = ([string](Get-DevKitProperty -Object $Entry -Name 'source' -Default '')).Trim()
    if ([string]::IsNullOrWhiteSpace($Source)) {
        throw "$Context skill '$Id' is missing source."
    }
    if ($Source -match '[\x00-\x1f]' -or $Source.StartsWith('-', [System.StringComparison]::Ordinal)) {
        throw "$Context skill '$Id' has an invalid source."
    }

    $PathValue = ([string](Get-DevKitProperty -Object $Entry -Name 'path' -Default '')).Trim() -replace '\\', '/'
    if ([string]::IsNullOrWhiteSpace($PathValue)) {
        throw "$Context skill '$Id' is missing path."
    }
    if ($PathValue.StartsWith('/', [System.StringComparison]::Ordinal) -or
        $PathValue -match '^[A-Za-z]:' -or
        [System.IO.Path]::IsPathRooted($PathValue)) {
        throw "$Context skill '$Id' path must be relative."
    }
    foreach ($Segment in @($PathValue -split '/')) {
        if ([string]::IsNullOrWhiteSpace($Segment) -or $Segment -eq '.' -or $Segment -eq '..') {
            throw "$Context skill '$Id' path is not normalized."
        }
        if ($Segment -match '[\x00-\x1f:*?"<>|]') {
            throw "$Context skill '$Id' path contains characters that cannot be installed on Windows."
        }
        if ($Segment.EndsWith('.', [System.StringComparison]::Ordinal) -or
            $Segment.EndsWith(' ', [System.StringComparison]::Ordinal)) {
            throw "$Context skill '$Id' path contains a segment that cannot be installed on Windows."
        }
    }

    $Ref = [string](Get-DevKitProperty -Object $Entry -Name 'ref' -Default '')
    if ($Ref -notmatch '^[0-9a-f]{40}$') {
        throw "$Context skill '$Id' ref must be a full 40-character lowercase hexadecimal commit SHA."
    }

    $Install = [string](Get-DevKitProperty -Object $Entry -Name 'install' -Default '')
    if ($RequireInstall) {
        if ($Install -notin @('mandatory', 'optional')) {
            throw "$Context skill '$Id' has invalid install '$Install'. Use 'mandatory' or 'optional'."
        }
    }

    $Release = ([string](Get-DevKitProperty -Object $Entry -Name 'release' -Default '')).Trim()
    if ($Release -notin @('', 'latest-stable')) {
        throw "$Context skill '$Id' has invalid release '$Release'. Use 'latest-stable' or omit the field."
    }

    $Tag = ([string](Get-DevKitProperty -Object $Entry -Name 'tag' -Default '')).Trim()
    if (-not [string]::IsNullOrEmpty($Tag) -and $Tag -notmatch '^[A-Za-z0-9][A-Za-z0-9.+-]*$') {
        throw "$Context skill '$Id' has an invalid release tag '$Tag'."
    }

    $Sha256 = ''
    if ($RequireHash) {
        $Sha256 = [string](Get-DevKitProperty -Object $Entry -Name 'sha256' -Default '')
        if ($Sha256 -notmatch '^[0-9a-f]{64}$') {
            throw "$Context skill '$Id' has an invalid SHA-256 hash."
        }
    }

    return [pscustomobject]@{
        id      = $Id
        source  = $Source
        path    = $PathValue
        ref     = $Ref
        install = $Install
        release = $Release
        tag     = $Tag
        sha256  = $Sha256
    }
}

function Read-DevKitSkillCatalog {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Path
    )

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "Skill catalog not found: '$Path'."
    }
    try {
        $Raw = [System.IO.File]::ReadAllText($Path) | ConvertFrom-Json -ErrorAction Stop
    }
    catch {
        throw "Skill catalog '$Path' is not valid JSON. $($_.Exception.Message)"
    }

    $SchemaValue = Get-DevKitProperty -Object $Raw -Name 'schema'
    $SchemaNumber = 0
    if ($null -eq $SchemaValue -or
        -not [int]::TryParse([string]$SchemaValue, [ref]$SchemaNumber) -or
        $SchemaNumber -ne 1) {
        throw "Skill catalog '$Path' has unsupported schema '$SchemaValue'. Expected 1. Run devkit update or bump the catalog with src/Core/SkillCatalog.ps1."
    }

    $Skills = @()
    $SeenIds = @{}
    foreach ($RawEntry in @(Get-DevKitProperty -Object $Raw -Name 'skills' -Default @())) {
        $Entry = ConvertTo-DevKitSkillEntry -Entry $RawEntry -Context "Skill catalog '$Path'" -RequireInstall
        if ($SeenIds.ContainsKey($Entry.id)) {
            throw "Skill catalog '$Path' contains duplicate skill id '$($Entry.id)'."
        }
        $SeenIds[$Entry.id] = $true
        $Skills += $Entry
    }

    return [pscustomobject]@{
        schema = 1
        skills = @($Skills)
    }
}

function Write-DevKitSkillCatalog {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)]$Catalog
    )

    $Skills = @()
    foreach ($Entry in @($Catalog.skills)) {
        $Skills += [pscustomobject]@{
            id      = [string]$Entry.id
            source  = [string]$Entry.source
            path    = [string]$Entry.path
            ref     = [string]$Entry.ref
            install = [string]$Entry.install
            release = [string]$Entry.release
        }
    }

    $Value = [pscustomobject]@{
        schema = 1
        skills = @($Skills)
    }
    $Json = $Value | ConvertTo-Json -Depth 10
    Write-DevKitTextFile -Path $Path -Content ($Json + [Environment]::NewLine)
}

function New-DevKitSkillLock {
    [CmdletBinding()]
    param()

    return [pscustomobject]@{
        schema = 1
        skills = @()
    }
}

function Read-DevKitSkillLock {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [switch]$AllowMissing
    )

    $Path = Get-DevKitSkillLockPath -ProjectRoot $ProjectRoot
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        if ($AllowMissing) {
            return New-DevKitSkillLock
        }
        throw "Skill lock not found: '$Path'. Run devkit setup."
    }

    try {
        $Raw = [System.IO.File]::ReadAllText($Path) | ConvertFrom-Json -ErrorAction Stop
    }
    catch {
        throw "Skill lock '$Path' is not valid JSON. $($_.Exception.Message)"
    }

    $SchemaValue = Get-DevKitProperty -Object $Raw -Name 'schema'
    $SchemaNumber = 0
    if ($null -eq $SchemaValue -or
        -not [int]::TryParse([string]$SchemaValue, [ref]$SchemaNumber) -or
        $SchemaNumber -ne 1) {
        throw "Skill lock '$Path' has unsupported schema '$SchemaValue'. Expected 1. Run devkit update."
    }

    $Skills = @()
    $SeenIds = @{}
    foreach ($RawEntry in @(Get-DevKitProperty -Object $Raw -Name 'skills' -Default @())) {
        $Entry = ConvertTo-DevKitSkillEntry -Entry $RawEntry -Context "Skill lock '$Path'" -RequireHash
        if ($SeenIds.ContainsKey($Entry.id)) {
            throw "Skill lock '$Path' contains duplicate skill id '$($Entry.id)'."
        }
        $SeenIds[$Entry.id] = $true
        $Skills += $Entry
    }

    return [pscustomobject]@{
        schema = 1
        skills = @($Skills)
    }
}

function Write-DevKitSkillLock {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [Parameter(Mandatory = $true)]$Lock
    )

    $Skills = @()
    foreach ($Entry in @($Lock.skills)) {
        $Skills += [pscustomobject]@{
            id     = [string]$Entry.id
            source = [string]$Entry.source
            path   = [string]$Entry.path
            ref    = [string]$Entry.ref
            tag    = [string]$Entry.tag
            sha256 = [string]$Entry.sha256
        }
    }
    $Skills = @($Skills | Sort-Object -Property id -CaseSensitive)

    $Value = [pscustomobject]@{
        schema = 1
        skills = @($Skills)
    }
    $Path = Get-DevKitSkillLockPath -ProjectRoot $ProjectRoot
    $Json = $Value | ConvertTo-Json -Depth 10
    Write-DevKitTextFile -Path $Path -Content ($Json + [Environment]::NewLine)
}

function Get-DevKitSkillLockEntry {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Lock,
        [Parameter(Mandatory = $true)][string]$Id
    )

    foreach ($Entry in @($Lock.skills)) {
        if ([string]$Entry.id -eq $Id) {
            return $Entry
        }
    }
    return $null
}

function Set-DevKitSkillLockEntry {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [Parameter(Mandatory = $true)]$Entry
    )

    $Lock = Read-DevKitSkillLock -ProjectRoot $ProjectRoot -AllowMissing
    $Skills = @()
    $Replaced = $false
    foreach ($Existing in @($Lock.skills)) {
        if ([string]$Existing.id -eq [string]$Entry.id) {
            $Skills += $Entry
            $Replaced = $true
        }
        else {
            $Skills += $Existing
        }
    }
    if (-not $Replaced) {
        $Skills += $Entry
    }

    $NewLock = [pscustomobject]@{
        schema = 1
        skills = @($Skills)
    }
    Write-DevKitSkillLock -ProjectRoot $ProjectRoot -Lock $NewLock
    return $NewLock
}

function Remove-DevKitSkillLockEntry {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [Parameter(Mandatory = $true)][string]$Id
    )

    $Lock = Read-DevKitSkillLock -ProjectRoot $ProjectRoot -AllowMissing
    $Skills = @()
    $Removed = $false
    foreach ($Existing in @($Lock.skills)) {
        if ([string]$Existing.id -eq $Id) {
            $Removed = $true
        }
        else {
            $Skills += $Existing
        }
    }

    $NewLock = [pscustomobject]@{
        schema = 1
        skills = @($Skills)
    }
    Write-DevKitSkillLock -ProjectRoot $ProjectRoot -Lock $NewLock
    return [pscustomobject]@{
        Removed = $Removed
        Lock    = $NewLock
    }
}

function Get-DevKitSkillFiles {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Path
    )

    if (-not (Test-Path -LiteralPath $Path -PathType Container)) {
        throw "Skill directory not found: '$Path'."
    }

    $Results = New-Object System.Collections.Generic.List[object]
    $Stack = New-Object System.Collections.Generic.Stack[string]
    $Stack.Push((Get-DevKitNormalizedPath -Path $Path))
    while ($Stack.Count -gt 0) {
        $Current = $Stack.Pop()
        foreach ($Item in @(Get-ChildItem -LiteralPath $Current -Force)) {
            if ($Item.Name -eq '.git') {
                continue
            }
            if (Test-DevKitIsLink -Item $Item) {
                throw "Skill content contains a link: '$($Item.FullName)'. Links are not supported in installed skill content."
            }
            if ($Item.PSIsContainer) {
                $Stack.Push($Item.FullName)
            }
            else {
                $Results.Add($Item)
            }
        }
    }
    return @($Results | ForEach-Object { $_ })
}

function Test-DevKitSkillExtensionStatePath {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$RelativePath
    )

    # Extension state is user-managed. Excluding it keeps installing an
    # extension from registering as drift against the pinned skill content.
    return ($RelativePath -eq 'extensions/installed.json') -or
        ($RelativePath -match '^extensions/[^/]+/.+$')
}

function Get-DevKitSkillTreeHash {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [switch]$ExcludeExtensions
    )

    $Entries = @()
    foreach ($File in @(Get-DevKitSkillFiles -Path $Path)) {
        $Relative = (Get-DevKitRelativePath -RootPath $Path -Path $File.FullName) -replace '\\', '/'
        if ($ExcludeExtensions -and (Test-DevKitSkillExtensionStatePath -RelativePath $Relative)) {
            continue
        }
        $Entries += [pscustomobject]@{
            path = $Relative
            hash = Get-DevKitFileHash -Path $File.FullName
        }
    }
    $Entries = @($Entries | Sort-Object -Property path -CaseSensitive)

    $Builder = New-Object System.Text.StringBuilder
    foreach ($Entry in $Entries) {
        [void]$Builder.Append([string]$Entry.path)
        [void]$Builder.Append("`n")
        [void]$Builder.Append([string]$Entry.hash)
        [void]$Builder.Append("`n")
    }
    return Get-DevKitStringHash -Value $Builder.ToString()
}

function Copy-DevKitSkillTree {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Source,
        [Parameter(Mandatory = $true)][string]$Destination
    )

    if (-not (Test-Path -LiteralPath $Source -PathType Container)) {
        throw "Skill source directory not found: '$Source'."
    }
    if (-not (Test-Path -LiteralPath $Destination -PathType Container)) {
        New-Item -ItemType Directory -Path $Destination -Force | Out-Null
    }

    $Stack = New-Object System.Collections.Generic.Stack[object]
    $Stack.Push([pscustomobject]@{
            source      = (Get-DevKitNormalizedPath -Path $Source)
            destination = (Get-DevKitNormalizedPath -Path $Destination)
        })
    while ($Stack.Count -gt 0) {
        $Pair = $Stack.Pop()
        foreach ($Item in @(Get-ChildItem -LiteralPath $Pair.source -Force)) {
            if ($Item.Name -eq '.git') {
                continue
            }
            if (Test-DevKitIsLink -Item $Item) {
                throw "Skill content contains a link: '$($Item.FullName)'. Links are not supported in installed skill content."
            }
            $TargetPath = Join-Path $Pair.destination $Item.Name
            if ($Item.PSIsContainer) {
                New-Item -ItemType Directory -Path $TargetPath -Force | Out-Null
                $Stack.Push([pscustomobject]@{
                        source      = $Item.FullName
                        destination = $TargetPath
                    })
            }
            else {
                Copy-Item -LiteralPath $Item.FullName -Destination $TargetPath -Force
            }
        }
    }
}

function Copy-DevKitSkillExtensionState {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Source,
        [Parameter(Mandatory = $true)][string]$Destination
    )

    $Extensions = Join-Path $Source 'extensions'
    if (-not (Test-Path -LiteralPath $Extensions -PathType Container)) {
        return
    }

    New-Item -ItemType Directory -Path $Destination -Force | Out-Null
    $DestinationExtensions = Join-Path $Destination 'extensions'
    New-Item -ItemType Directory -Path $DestinationExtensions -Force | Out-Null
    $InstalledPath = Join-Path $Extensions 'installed.json'
    if (Test-Path -LiteralPath $InstalledPath -PathType Leaf) {
        Copy-Item -LiteralPath $InstalledPath -Destination (Join-Path $DestinationExtensions 'installed.json') -Force
    }
    foreach ($Directory in @(Get-ChildItem -LiteralPath $Extensions -Directory -Force)) {
        if ($Directory.Name -eq '.git') {
            continue
        }
        Copy-DevKitSkillTree `
            -Source $Directory.FullName `
            -Destination (Join-Path $Destination ('extensions/' + $Directory.Name))
    }
}

function Merge-DevKitSkillExtensionState {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Preserved,
        [Parameter(Mandatory = $true)][string]$Target
    )

    $PreservedExtensions = Join-Path $Preserved 'extensions'
    if (-not (Test-Path -LiteralPath $PreservedExtensions -PathType Container)) {
        return
    }

    $TargetExtensions = Join-Path $Target 'extensions'
    New-Item -ItemType Directory -Path $TargetExtensions -Force | Out-Null
    $InstalledPath = Join-Path $PreservedExtensions 'installed.json'
    if (Test-Path -LiteralPath $InstalledPath -PathType Leaf) {
        Copy-Item -LiteralPath $InstalledPath -Destination (Join-Path $TargetExtensions 'installed.json') -Force
    }
    foreach ($Directory in @(Get-ChildItem -LiteralPath $PreservedExtensions -Directory -Force)) {
        $TargetPath = Join-Path $TargetExtensions $Directory.Name
        if (Test-Path -LiteralPath $TargetPath) {
            Remove-DevKitPath -Path $TargetPath
        }
        Copy-DevKitSkillTree -Source $Directory.FullName -Destination $TargetPath
    }
}

function Get-DevKitStableReleaseTag {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][AllowEmptyCollection()][string[]]$Lines
    )

    # git ls-remote --tags emits '<sha><TAB>refs/tags/<name>' with an optional
    # peeled '<sha><TAB>refs/tags/<name>^{}' line for annotated tags. Only
    # stable SemVer tags (no prerelease, no build metadata) are release
    # candidates; prereleases and every other ref are ignored.
    $Candidates = @{}
    foreach ($Line in @($Lines)) {
        $Text = ([string]$Line).TrimEnd()
        if ([string]::IsNullOrWhiteSpace($Text)) {
            continue
        }
        $Parts = $Text -split "`t", 2
        if ($Parts.Count -ne 2) {
            continue
        }
        $Sha = ([string]$Parts[0]).Trim()
        $RefName = ([string]$Parts[1]).Trim()
        if ($Sha -notmatch '^[0-9a-f]{40}$' -and $Sha -notmatch '^[0-9a-f]{64}$') {
            continue
        }
        $Peeled = $false
        if ($RefName.EndsWith('^{}')) {
            $Peeled = $true
            $RefName = $RefName.Substring(0, $RefName.Length - 3)
        }
        if ($RefName -notmatch '^refs/tags/(?<tag>v?[0-9]+\.[0-9]+\.[0-9]+)$') {
            continue
        }
        $Tag = $Matches['tag']
        if (-not $Peeled -and $Candidates.ContainsKey($Tag)) {
            continue
        }
        $Candidates[$Tag] = $Sha
    }

    $BestTag = $null
    $BestVersion = $null
    foreach ($Tag in @($Candidates.Keys | Sort-Object)) {
        $VersionText = $Tag -replace '^[vV]', ''
        if ($null -eq $BestTag) {
            $BestTag = $Tag
            $BestVersion = $VersionText
            continue
        }
        if ((Compare-DevKitVersion -Left $VersionText -Right $BestVersion) -gt 0) {
            $BestTag = $Tag
            $BestVersion = $VersionText
        }
    }

    if ($null -eq $BestTag) {
        return $null
    }
    return [pscustomobject]@{
        tag = $BestTag
        sha = $Candidates[$BestTag]
    }
}

function Get-DevKitSkillReleaseTarget {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Source,
        [Parameter(Mandatory = $true)][string]$Id,
        [Parameter(Mandatory = $true)][string]$WorkingDirectory
    )

    $Remote = Invoke-DevKitScopedGit `
        -RepositoryPath $WorkingDirectory `
        -Arguments @('ls-remote', '--tags', $Source)
    if ($Remote.ExitCode -ne 0) {
        throw "Could not list tags for skill '$Id' from '$Source'. Git exited with code $($Remote.ExitCode): $($Remote.Output -join ' ')"
    }
    return Get-DevKitStableReleaseTag -Lines $Remote.Output
}

function Test-DevKitSkillReleaseRefresh {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [Parameter(Mandatory = $true)]$Entry,
        [Parameter(Mandatory = $true)]$LockEntry
    )

    try {
        $ReleaseTarget = Get-DevKitSkillReleaseTarget `
            -Source ([string]$Entry.source) `
            -Id ([string]$Entry.id) `
            -WorkingDirectory $ProjectRoot
    }
    catch {
        Write-Host ("WARN Could not check releases for skill '{0}': {1}" -f $Entry.id, $_.Exception.Message) -ForegroundColor Yellow
        return $false
    }
    if ($null -eq $ReleaseTarget) {
        return $false
    }
    if ([string]$ReleaseTarget.tag -eq [string]$LockEntry.tag -and
        [string]$ReleaseTarget.sha -eq [string]$LockEntry.ref) {
        return $false
    }
    return $true
}

function Get-DevKitSkillClone {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Source,
        [Parameter(Mandatory = $true)][string]$Ref,
        [Parameter(Mandatory = $true)][string]$Destination,
        [Parameter(Mandatory = $true)][string]$Id
    )

    $Parent = Split-Path -Parent $Destination
    $Clone = Invoke-DevKitScopedGit `
        -RepositoryPath $Parent `
        -Arguments @('clone', '--quiet', '--no-checkout', $Source, $Destination)
    if ($Clone.ExitCode -ne 0) {
        throw "Could not clone skill '$Id' from '$Source'. Git exited with code $($Clone.ExitCode): $($Clone.Output -join ' ')"
    }

    $Checkout = Invoke-DevKitScopedGit `
        -RepositoryPath $Destination `
        -Arguments @('checkout', '--detach', '--quiet', $Ref)
    if ($Checkout.ExitCode -ne 0) {
        throw "Skill '$Id' ref '$Ref' is not available in '$Source'. $($Checkout.Output -join ' ')"
    }

    $Head = Invoke-DevKitScopedGit `
        -RepositoryPath $Destination `
        -Arguments @('rev-parse', 'HEAD')
    if ($Head.ExitCode -ne 0 -or $Head.Output.Count -eq 0) {
        throw "Could not resolve the checked-out skill '$Id' commit. $($Head.Output -join ' ')"
    }
    $HeadSha = ([string]($Head.Output | Select-Object -Last 1)).Trim()
    if (-not [string]::Equals($HeadSha, $Ref, [System.StringComparison]::OrdinalIgnoreCase)) {
        throw "Skill '$Id' checked out '$HeadSha', not the pinned ref '$Ref'."
    }
    return $Destination
}

function Install-DevKitSkill {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [Parameter(Mandatory = $true)]$Entry
    )

    $SkillsRoot = Get-DevKitSkillsRoot -ProjectRoot $ProjectRoot
    $InstallPath = Get-DevKitSkillInstallPath -ProjectRoot $ProjectRoot -Id $Entry.id
    $StagingRoot = Join-Path $SkillsRoot '.staging'
    New-Item -ItemType Directory -Path $StagingRoot -Force | Out-Null

    $Token = [guid]::NewGuid().ToString('N')
    $StagingPath = Join-Path $StagingRoot ($Entry.id + '-staging-' + $Token)
    $BackupPath = Join-Path $StagingRoot ($Entry.id + '-previous-' + $Token)
    $PreservedPath = Join-Path $StagingRoot ($Entry.id + '-preserved-' + $Token)
    $TempRoot = Join-Path ([System.IO.Path]::GetTempPath()) ('devkit-skill-' + $Token)

    try {
        $Ref = [string]$Entry.ref
        $Tag = ''
        if ([string]$Entry.release -eq 'latest-stable') {
            $ReleaseTarget = Get-DevKitSkillReleaseTarget `
                -Source ([string]$Entry.source) `
                -Id ([string]$Entry.id) `
                -WorkingDirectory $ProjectRoot
            if ($null -ne $ReleaseTarget) {
                $Ref = [string]$ReleaseTarget.sha
                $Tag = [string]$ReleaseTarget.tag
            }
        }

        New-Item -ItemType Directory -Path $TempRoot -Force | Out-Null
        $ClonePath = Join-Path $TempRoot 'repo'
        $null = Get-DevKitSkillClone `
            -Source $Entry.source `
            -Ref $Ref `
            -Destination $ClonePath `
            -Id $Entry.id

        $SourcePath = Join-Path $ClonePath ($Entry.path -replace '/', [System.IO.Path]::DirectorySeparatorChar)
        if (-not (Test-Path -LiteralPath $SourcePath -PathType Container)) {
            throw "Skill '$($Entry.id)' path '$($Entry.path)' was not found at ref '$Ref'."
        }
        if (-not (Test-Path -LiteralPath (Join-Path $SourcePath 'SKILL.md') -PathType Leaf)) {
            throw "Skill '$($Entry.id)' path '$($Entry.path)' does not contain SKILL.md."
        }

        $Preserved = $false
        if (Test-Path -LiteralPath $InstallPath) {
            $ExistingItem = Get-Item -LiteralPath $InstallPath -Force
            if (Test-DevKitIsLink -Item $ExistingItem) {
                throw (New-DevKitExitException -ExitCode 4 -Message "Refusing to replace the skill link '$InstallPath'. Remove it and rerun the install.")
            }
            if (-not $ExistingItem.PSIsContainer) {
                throw "The skill install path is not a directory: '$InstallPath'."
            }
            Copy-DevKitSkillExtensionState -Source $InstallPath -Destination $PreservedPath
            $Preserved = $true
        }

        New-Item -ItemType Directory -Path $StagingPath -Force | Out-Null
        Copy-DevKitSkillTree -Source $SourcePath -Destination $StagingPath
        if ($Preserved) {
            Merge-DevKitSkillExtensionState -Preserved $PreservedPath -Target $StagingPath
        }

        $BackedUp = $false
        if (Test-Path -LiteralPath $InstallPath) {
            Move-Item -LiteralPath $InstallPath -Destination $BackupPath
            $BackedUp = $true
        }
        try {
            Move-Item -LiteralPath $StagingPath -Destination $InstallPath
        }
        catch {
            if ($BackedUp -and (Test-Path -LiteralPath $BackupPath)) {
                Move-Item -LiteralPath $BackupPath -Destination $InstallPath
            }
            throw "Could not activate the installed skill '$($Entry.id)'. $($_.Exception.Message)"
        }
        if ($BackedUp -and (Test-Path -LiteralPath $BackupPath)) {
            Remove-DevKitPath -Path $BackupPath
        }

        $TreeHash = Get-DevKitSkillTreeHash -Path $InstallPath -ExcludeExtensions
        $LockEntry = [pscustomobject]@{
            id     = [string]$Entry.id
            source = [string]$Entry.source
            path   = [string]$Entry.path
            ref    = $Ref
            tag    = $Tag
            sha256 = $TreeHash
        }
        $null = Set-DevKitSkillLockEntry -ProjectRoot $ProjectRoot -Entry $LockEntry

        Write-Host "OK  Skill $($Entry.id) -> $InstallPath" -ForegroundColor Green
        return [pscustomobject]@{
            id     = [string]$Entry.id
            path   = $InstallPath
            ref    = $Ref
            tag    = $Tag
            sha256 = $TreeHash
        }
    }
    finally {
        foreach ($Path in @($StagingPath, $BackupPath, $PreservedPath)) {
            if (Test-Path -LiteralPath $Path) {
                Remove-DevKitPath -Path $Path
            }
        }
        if (Test-Path -LiteralPath $TempRoot) {
            Remove-DevKitPath -Path $TempRoot
        }
    }
}

function Get-DevKitSkillStateEntry {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [Parameter(Mandatory = $true)]$Entry,
        [Parameter(Mandatory = $true)]$Lock
    )

    $LockEntry = Get-DevKitSkillLockEntry -Lock $Lock -Id $Entry.id
    $InstallPath = Get-DevKitSkillInstallPath -ProjectRoot $ProjectRoot -Id $Entry.id
    $Installed = Test-Path -LiteralPath $InstallPath -PathType Container
    $State = 'missing'
    if ($Installed) {
        $Item = Get-Item -LiteralPath $InstallPath -Force
        if (Test-DevKitIsLink -Item $Item) {
            $State = 'drift'
        }
        elseif ($null -eq $LockEntry) {
            $State = 'unlocked'
        }
        else {
            $TreeHash = Get-DevKitSkillTreeHash -Path $InstallPath -ExcludeExtensions
            if ($TreeHash -ne $LockEntry.sha256) {
                $State = 'drift'
            }
            else {
                # A release-tracked install resolved a tag, so the lock ref is
                # the released commit, not the catalog fallback ref. Compare
                # the fallback ref only when no release tag was resolved.
                $ReleaseResolved = ([string]$Entry.release -eq 'latest-stable') -and
                    (-not [string]::IsNullOrEmpty([string]$LockEntry.tag))
                if ($LockEntry.source -ne $Entry.source -or
                    $LockEntry.path -ne $Entry.path) {
                    $State = 'update'
                }
                elseif (-not $ReleaseResolved -and [string]$LockEntry.ref -ne [string]$Entry.ref) {
                    $State = 'update'
                }
                else {
                    $State = 'ok'
                }
            }
        }
    }

    return [pscustomobject]@{
        id        = [string]$Entry.id
        install   = [string]$Entry.install
        ref       = [string]$Entry.ref
        lockRef   = if ($null -eq $LockEntry) { '' } else { [string]$LockEntry.ref }
        lockTag   = if ($null -eq $LockEntry) { '' } else { [string]$LockEntry.tag }
        installed = $Installed
        state     = $State
        path      = $InstallPath
    }
}

function Get-DevKitSkillStates {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [Parameter(Mandatory = $true)][string]$EngineRoot
    )

    $Catalog = Read-DevKitSkillCatalog -Path (Get-DevKitSkillCatalogPath -EngineRoot $EngineRoot)
    $Lock = Read-DevKitSkillLock -ProjectRoot $ProjectRoot -AllowMissing
    $States = @()
    $CatalogIds = @{}
    foreach ($Entry in @($Catalog.skills)) {
        $CatalogIds[$Entry.id] = $true
        $States += Get-DevKitSkillStateEntry -ProjectRoot $ProjectRoot -Entry $Entry -Lock $Lock
    }

    foreach ($LockEntry in @($Lock.skills)) {
        if ($CatalogIds.ContainsKey([string]$LockEntry.id)) {
            continue
        }
        $InstallPath = Get-DevKitSkillInstallPath -ProjectRoot $ProjectRoot -Id $LockEntry.id
        $States += [pscustomobject]@{
            id        = [string]$LockEntry.id
            install   = 'locked'
            ref       = ''
            lockRef   = [string]$LockEntry.ref
            installed = (Test-Path -LiteralPath $InstallPath -PathType Container)
            state     = 'orphaned'
            path      = $InstallPath
        }
    }

    return @($States)
}

function Install-DevKitMandatorySkills {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [Parameter(Mandatory = $true)][string]$EngineRoot
    )

    $Catalog = Read-DevKitSkillCatalog -Path (Get-DevKitSkillCatalogPath -EngineRoot $EngineRoot)
    $Lock = Read-DevKitSkillLock -ProjectRoot $ProjectRoot -AllowMissing
    $Installed = 0
    $Skipped = 0
    foreach ($Entry in @($Catalog.skills)) {
        if ($Entry.install -ne 'mandatory') {
            continue
        }
        $State = Get-DevKitSkillStateEntry -ProjectRoot $ProjectRoot -Entry $Entry -Lock $Lock
        if ($State.state -eq 'ok') {
            if ([string]$Entry.release -eq 'latest-stable') {
                $LockEntry = Get-DevKitSkillLockEntry -Lock $Lock -Id ([string]$Entry.id)
                if ($null -ne $LockEntry -and
                    (Test-DevKitSkillReleaseRefresh -ProjectRoot $ProjectRoot -Entry $Entry -LockEntry $LockEntry)) {
                    $null = Install-DevKitSkill -ProjectRoot $ProjectRoot -Entry $Entry
                    $Installed++
                    $Lock = Read-DevKitSkillLock -ProjectRoot $ProjectRoot
                    continue
                }
            }
            $Skipped++
            continue
        }
        $null = Install-DevKitSkill -ProjectRoot $ProjectRoot -Entry $Entry
        $Installed++
        $Lock = Read-DevKitSkillLock -ProjectRoot $ProjectRoot
    }

    return [pscustomobject]@{
        Installed = $Installed
        Skipped   = $Skipped
    }
}

function Assert-DevKitSkills {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [Parameter(Mandatory = $true)][string]$EngineRoot
    )

    $Catalog = Read-DevKitSkillCatalog -Path (Get-DevKitSkillCatalogPath -EngineRoot $EngineRoot)
    $States = @(Get-DevKitSkillStates -ProjectRoot $ProjectRoot -EngineRoot $EngineRoot)
    $CatalogIds = @{}
    foreach ($Entry in @($Catalog.skills)) {
        $CatalogIds[$Entry.id] = $true
        $State = $null
        foreach ($Candidate in $States) {
            if ([string]$Candidate.id -eq [string]$Entry.id) {
                $State = $Candidate
                break
            }
        }

        if ($Entry.install -eq 'mandatory') {
            if ($null -eq $State -or $State.state -ne 'ok') {
                $StateName = if ($null -eq $State) { 'missing' } else { [string]$State.state }
                throw "Mandatory skill '$($Entry.id)' is not ready ($StateName). Run devkit setup."
            }
        }
        elseif ($null -ne $State -and $State.state -notin @('ok', 'missing')) {
            throw "Skill '$($Entry.id)' is $($State.state). Run devkit skills add '$($Entry.id)' or devkit skills remove '$($Entry.id)'."
        }
    }

    foreach ($State in $States) {
        if (-not $CatalogIds.ContainsKey([string]$State.id)) {
            Write-Host "WARN Skill '$($State.id)' is installed but not in the catalog. Run devkit skills remove '$($State.id)'." -ForegroundColor Yellow
        }
    }

    Write-Host ("OK  Skills: {0} catalog entries checked" -f $Catalog.skills.Count) -ForegroundColor Green
}
