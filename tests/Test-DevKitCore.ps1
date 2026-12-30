[CmdletBinding()]
param(
    [switch]$KeepTestWorkspace,
    [ValidateSet('All', 'Package', 'Core', 'Schema', 'Git', 'Private', 'Sync', 'Reports', 'Folders', 'Workspace', 'Templates', 'Static')]
    [string[]]$Suite = @('All')
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$DevKitRoot = Split-Path -Parent $PSScriptRoot
$CoreDevKitScript = Join-Path $DevKitRoot 'devkit.ps1'
if (-not (Test-Path -LiteralPath $CoreDevKitScript -PathType Leaf)) {
    throw "DevKit script not found: '$CoreDevKitScript'"
}

Import-Module (Join-Path $DevKitRoot 'src/DevKit.psd1') -Force

$TestRoot = Join-Path ([System.IO.Path]::GetTempPath()) ('devkit-core-tests-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $TestRoot -Force | Out-Null

$script:Checks = 0
$script:Failures = 0
$PowerShellExe = (Get-Process -Id $PID).Path

function Find-TestRomsBuilder {
    $Override = [System.Environment]::GetEnvironmentVariable('DEVKIT_ROMS_BUILDER')
    if (-not [string]::IsNullOrWhiteSpace($Override)) {
        if (-not (Test-Path -LiteralPath $Override -PathType Leaf)) {
            throw "DEVKIT_ROMS_BUILDER does not point at builder.ps1: '$Override'"
        }
        return (Get-DevKitNormalizedPath -Path $Override)
    }

    $Command = Get-Command builder.ps1 -ErrorAction SilentlyContinue
    if ($null -ne $Command) {
        return (Get-DevKitNormalizedPath -Path $Command.Source)
    }

    $Candidates = @(
        (Join-Path (Split-Path -Parent $DevKitRoot) 'ROMs-util/package_builder/builder.ps1'),
        (Join-Path $DevKitRoot 'builder.ps1')
    )
    foreach ($Candidate in $Candidates) {
        if (Test-Path -LiteralPath $Candidate -PathType Leaf) {
            return (Get-DevKitNormalizedPath -Path $Candidate)
        }
    }
    throw 'ROMS package builder not found. Set DEVKIT_ROMS_BUILDER to builder.ps1 or add it to PATH.'
}

function Invoke-TestPackageBuild {
    param(
        [Parameter(Mandatory = $true)][string]$SourceRoot,
        [Parameter(Mandatory = $true)][string]$OutputRoot,
        [Parameter(Mandatory = $true)][string]$BuilderPath
    )

    $BuildScript = Join-Path $DevKitRoot 'src/Core/Build-Package.ps1'
    $Output = & $PowerShellExe -NoProfile -ExecutionPolicy Bypass -File $BuildScript -SourceRoot $SourceRoot -OutputRoot $OutputRoot -BuilderPath $BuilderPath 2>&1
    $ExitCode = $LASTEXITCODE
    return [pscustomobject]@{
        ExitCode = $ExitCode
        Output   = (($Output | ForEach-Object { [string]$_ }) -join [Environment]::NewLine)
    }
}

function Get-TestZipEntries {
    param(
        [Parameter(Mandatory = $true)][string]$Path
    )

    Add-Type -AssemblyName System.IO.Compression
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $Archive = [System.IO.Compression.ZipFile]::OpenRead($Path)
    try {
        return @($Archive.Entries | ForEach-Object { $_.FullName -replace '\\', '/' })
    }
    finally {
        $Archive.Dispose()
    }
}

function New-TestRuntimeFixture {
    param(
        [Parameter(Mandatory = $true)][string]$Root,
        [int]$Schema = 1,
        [string]$SourceRoot = $DevKitRoot
    )

    New-Item -ItemType Directory -Path $Root -Force | Out-Null
    Copy-DevKitPayload -SourceRoot $SourceRoot -DestinationRoot $Root
    $Files = @(Get-DevKitPayloadFiles -SourceRoot $SourceRoot)
    $Version = ((Get-Content -LiteralPath (Join-Path $SourceRoot 'VERSION') -Raw).Trim())
    $Manifest = [pscustomobject]@{
        schema       = $Schema
        name         = 'devkit'
        version      = $Version
        reportRemote = 'https://github.com/rrkroms/devkit-core/issues'
        reportRepo   = 'rrkroms/devkit-core'
        files        = @($Files)
    }
    [System.IO.File]::WriteAllText(
        (Join-Path $Root 'runtime.json'),
        ($Manifest | ConvertTo-Json -Depth 5) + [Environment]::NewLine,
        (New-Object System.Text.UTF8Encoding($false)))
    return $Root
}

$script:PackageVersion = ((Get-Content -LiteralPath (Join-Path $DevKitRoot 'VERSION') -Raw).Trim())
$script:BuilderPath = Find-TestRomsBuilder
$script:PackageSource = Join-Path $TestRoot 'package-source'
Copy-DevKitPayload -SourceRoot $DevKitRoot -DestinationRoot $script:PackageSource
& git -C $script:PackageSource init --quiet 2>&1 | Out-Null
if ($LASTEXITCODE -ne 0) {
    throw 'Failed to initialize the package fixture Git repository.'
}
& git -C $script:PackageSource remote add origin 'https://github.com/rrkroms/devkit-core.git' 2>&1 | Out-Null
if ($LASTEXITCODE -ne 0) {
    throw 'Failed to configure the package fixture origin.'
}
$script:PackageBuildRoot = Join-Path $TestRoot 'package-build'
$script:PackageBuild = Invoke-TestPackageBuild `
    -SourceRoot $script:PackageSource `
    -OutputRoot $script:PackageBuildRoot `
    -BuilderPath $script:BuilderPath
if ($script:PackageBuild.ExitCode -ne 0) {
    throw "Package build failed with exit code $($script:PackageBuild.ExitCode): $($script:PackageBuild.Output)"
}
$script:PackagePath = Join-Path $script:PackageBuildRoot "devkit-$($script:PackageVersion).rms"
if (-not (Test-Path -LiteralPath $script:PackagePath -PathType Leaf)) {
    throw "Package was not produced: '$script:PackagePath'"
}

$script:RuntimeRoot = Join-Path $TestRoot 'runtime'
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem
[System.IO.Compression.ZipFile]::ExtractToDirectory($script:PackagePath, $script:RuntimeRoot)
$DevKitScript = Join-Path $script:RuntimeRoot 'devkit.ps1'
$GatewayScript = Join-Path $script:RuntimeRoot 'devkit-git.ps1'
$env:DEVKIT_RUNTIME_ROOT = $script:RuntimeRoot

function Invoke-TestGit {
    param(
        [Parameter(Mandatory = $true)][string]$RepositoryPath,
        [Parameter(Mandatory = $true)][string[]]$Arguments
    )

    $Previous = $ErrorActionPreference
    # Keep read-only harness Git calls from opportunistically rewriting fixture
    # indexes; mandatory writes (add, commit, update-ref) are unaffected.
    $PreviousOptionalLocks = [System.Environment]::GetEnvironmentVariable('GIT_OPTIONAL_LOCKS')
    try {
        $ErrorActionPreference = 'Continue'
        [System.Environment]::SetEnvironmentVariable('GIT_OPTIONAL_LOCKS', '0')
        $Output = @(& git -C $RepositoryPath @Arguments 2>&1)
        $ExitCode = $LASTEXITCODE
    }
    finally {
        $ErrorActionPreference = $Previous
        if ([string]::IsNullOrEmpty($PreviousOptionalLocks)) {
            Remove-Item -LiteralPath 'Env:GIT_OPTIONAL_LOCKS' -ErrorAction SilentlyContinue
        }
        else {
            [System.Environment]::SetEnvironmentVariable('GIT_OPTIONAL_LOCKS', $PreviousOptionalLocks)
        }
    }

    $Lines = @()
    foreach ($Item in $Output) {
        if ($Item -is [System.Management.Automation.ErrorRecord]) {
            $Lines += [string]$Item.Exception.Message
        }
        else {
            $Lines += [string]$Item
        }
    }
    return [pscustomobject]@{
        ExitCode = $ExitCode
        Output   = $Lines
    }
}

$script:SkillWorkRoot = Join-Path $TestRoot 'skill-source'
$script:SkillBareRoot = Join-Path $TestRoot 'skill-source.git'
$script:OptionalSkillId = 'optional-skill'
Write-DevKitTextFile -Path (Join-Path $script:SkillWorkRoot 'fixture-skill/SKILL.md') -Content @'
---
name: fixture-skill
description: Test skill installed by the DevKit test suite.
---

# Fixture skill

This file is installed from a local bare Git repository.
'@
Write-DevKitTextFile -Path (Join-Path $script:SkillWorkRoot 'fixture-skill/extensions/index.json') -Content (@'
{
  "schema": 1,
  "extensions": []
}
'@ + [Environment]::NewLine)
Write-DevKitTextFile -Path (Join-Path $script:SkillWorkRoot 'fixture-skill/extensions/installed.json') -Content (@'
{
  "schema": 1,
  "installed": {}
}
'@ + [Environment]::NewLine)
Write-DevKitTextFile -Path (Join-Path $script:SkillWorkRoot 'optional-skill/SKILL.md') -Content @'
---
name: optional-skill
description: Optional test skill installed by devkit skills add.
---

# Optional fixture skill
'@

$SkillInit = Invoke-TestGit -RepositoryPath $script:SkillWorkRoot -Arguments @('init', '--quiet')
if ($SkillInit.ExitCode -ne 0) {
    throw 'Failed to initialize the skill fixture repository.'
}
$null = Invoke-TestGit -RepositoryPath $script:SkillWorkRoot -Arguments @('config', 'user.name', 'DevKit Tests')
$null = Invoke-TestGit -RepositoryPath $script:SkillWorkRoot -Arguments @('config', 'user.email', 'devkit-tests@localhost')
$SkillAdd = Invoke-TestGit -RepositoryPath $script:SkillWorkRoot -Arguments @('add', '-A')
if ($SkillAdd.ExitCode -ne 0) {
    throw 'Failed to stage the skill fixture repository.'
}
$SkillCommit = Invoke-TestGit -RepositoryPath $script:SkillWorkRoot -Arguments @('commit', '-m', 'fixture skills')
if ($SkillCommit.ExitCode -ne 0) {
    throw "Failed to commit the skill fixture repository: $($SkillCommit.Output -join ' ')"
}
$SkillHead = Invoke-TestGit -RepositoryPath $script:SkillWorkRoot -Arguments @('rev-parse', 'HEAD')
$script:SkillRef = ([string]($SkillHead.Output | Select-Object -Last 1)).Trim()
$SkillBareClone = Invoke-TestGit -RepositoryPath $TestRoot -Arguments @('clone', '--bare', $script:SkillWorkRoot, $script:SkillBareRoot)
if ($SkillBareClone.ExitCode -ne 0) {
    throw "Failed to create the bare skill fixture: $($SkillBareClone.Output -join ' ')"
}
$script:SkillBareRootNoTags = Join-Path $TestRoot 'skill-source-notags.git'
$SkillBareNoTagsClone = Invoke-TestGit -RepositoryPath $TestRoot -Arguments @('clone', '--bare', $script:SkillWorkRoot, $script:SkillBareRootNoTags)
if ($SkillBareNoTagsClone.ExitCode -ne 0) {
    throw "Failed to create the tagless skill fixture: $($SkillBareNoTagsClone.Output -join ' ')"
}
$null = Invoke-TestGit -RepositoryPath $script:SkillWorkRoot -Arguments @('tag', 'v1.0.0')
$SkillTagPush = Invoke-TestGit -RepositoryPath $script:SkillWorkRoot -Arguments @('push', $script:SkillBareRoot, 'refs/tags/v1.0.0')
if ($SkillTagPush.ExitCode -ne 0) {
    throw "Failed to publish the skill fixture tag: $($SkillTagPush.Output -join ' ')"
}
$script:SkillCatalogPath = Join-Path $script:RuntimeRoot 'templates/skills/catalog.json'
$SkillCatalog = [pscustomobject]@{
    schema = 1
    skills = @(
        [pscustomobject]@{
            id      = 'fixture-skill'
            source  = $script:SkillBareRoot
            path    = 'fixture-skill'
            ref     = $script:SkillRef
            install = 'mandatory'
        },
        [pscustomobject]@{
            id      = $script:OptionalSkillId
            source  = $script:SkillBareRoot
            path    = $script:OptionalSkillId
            ref     = $script:SkillRef
            install = 'optional'
        },
        [pscustomobject]@{
            id      = 'release-skill'
            source  = $script:SkillBareRoot
            path    = 'fixture-skill'
            ref     = $script:SkillRef
            install = 'optional'
            release = 'latest-stable'
        },
        [pscustomobject]@{
            id      = 'release-fallback'
            source  = $script:SkillBareRootNoTags
            path    = 'fixture-skill'
            ref     = $script:SkillRef
            install = 'optional'
            release = 'latest-stable'
        },
        [pscustomobject]@{
            id      = 'release-mandatory'
            source  = $script:SkillBareRoot
            path    = 'fixture-skill'
            ref     = $script:SkillRef
            install = 'mandatory'
            release = 'latest-stable'
        }
    )
}
Write-DevKitTextFile -Path $script:SkillCatalogPath -Content (($SkillCatalog | ConvertTo-Json -Depth 10) + [Environment]::NewLine)
$script:SkillCatalogCorePath = Join-Path $TestRoot 'skill-catalog-core.json'
Copy-Item -LiteralPath $script:SkillCatalogPath -Destination $script:SkillCatalogCorePath -Force

function Write-Check {
    param(
        [Parameter(Mandatory = $true)][bool]$Condition,
        [Parameter(Mandatory = $true)][string]$Message
    )

    $script:Checks++
    if ($Condition) {
        Write-Host "  OK  $Message" -ForegroundColor Green
    }
    else {
        $script:Failures++
        Write-Host "  FAIL $Message" -ForegroundColor Red
    }
}

function Assert-Path {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string]$Label
    )

    Write-Check -Condition (Test-Path -LiteralPath $Path) -Message "$Label exists"
}

function Assert-NoPath {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string]$Label
    )

    Write-Check -Condition (-not (Test-Path -LiteralPath $Path)) -Message "$Label is absent"
}

function Assert-Content {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string]$Pattern,
        [Parameter(Mandatory = $true)][string]$Label
    )

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        Write-Check -Condition $false -Message "$Label (file missing: $Path)"
        return
    }
    $Content = [System.IO.File]::ReadAllText($Path)
    Write-Check -Condition ($Content -match $Pattern) -Message $Label
}

function Invoke-DevKitScript {
    param(
        [Parameter(Mandatory = $true)][string]$ScriptPath,
        [Parameter(Mandatory = $true)][string[]]$Arguments
    )

    $Output = & $PowerShellExe -NoProfile -ExecutionPolicy Bypass -File $ScriptPath @Arguments 2>&1
    $ExitCode = $LASTEXITCODE
    return [pscustomobject]@{
        ExitCode = $ExitCode
        Output   = (($Output | ForEach-Object { [string]$_ }) -join [Environment]::NewLine)
    }
}

function Invoke-DevKit {
    param(
        [Parameter(Mandatory = $true)][string[]]$Arguments
    )

    return Invoke-DevKitScript -ScriptPath $DevKitScript -Arguments $Arguments
}

function Invoke-CoreDevKit {
    param(
        [Parameter(Mandatory = $true)][string[]]$Arguments
    )

    return Invoke-DevKitScript -ScriptPath $CoreDevKitScript -Arguments $Arguments
}

function Invoke-TestGateway {
    param(
        [Parameter(Mandatory = $true)][string[]]$Arguments,
        [string]$WorkingDirectory = ''
    )

    $GatewayScript = $script:GatewayScript
    $Output = @()
    if ([string]::IsNullOrWhiteSpace($WorkingDirectory)) {
        $Output = @(& $PowerShellExe -NoProfile -ExecutionPolicy Bypass -File $GatewayScript @Arguments 2>&1)
        $ExitCode = $LASTEXITCODE
    }
    else {
        Push-Location -LiteralPath $WorkingDirectory
        try {
            $Output = @(& $PowerShellExe -NoProfile -ExecutionPolicy Bypass -File $GatewayScript @Arguments 2>&1)
            $ExitCode = $LASTEXITCODE
        }
        finally {
            Pop-Location
        }
    }

    return [pscustomobject]@{
        ExitCode = $ExitCode
        Output   = (($Output | ForEach-Object { [string]$_ }) -join [Environment]::NewLine)
    }
}

function Get-TestProjectGitHead {
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot
    )

    $RepositoryPath = Join-Path $ProjectRoot '.devkit'
    $Result = Invoke-TestGit -RepositoryPath $RepositoryPath -Arguments @('rev-parse', '--verify', 'HEAD')
    if ($Result.ExitCode -ne 0) {
        return ''
    }
    return ([string]($Result.Output | Select-Object -Last 1)).Trim()
}

function New-TestGitRepository {
    param(
        [Parameter(Mandatory = $true)][string]$Path
    )

    New-Item -ItemType Directory -Path $Path -Force | Out-Null
    $Result = Invoke-TestGit -RepositoryPath $Path -Arguments @('init')
    if ($Result.ExitCode -ne 0) {
        throw "git init failed for '$Path'"
    }
}

function Set-TestConfig {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][scriptblock]$Mutate
    )

    $Config = [System.IO.File]::ReadAllText($Path) | ConvertFrom-Json
    & $Mutate $Config
    $Json = $Config | ConvertTo-Json -Depth 20
    $Encoding = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($Path, ($Json + [Environment]::NewLine), $Encoding)
}

function Set-TestSkillCatalogRef {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string]$Id,
        [Parameter(Mandatory = $true)][string]$Ref
    )

    $Catalog = [System.IO.File]::ReadAllText($Path) | ConvertFrom-Json
    $Found = $false
    foreach ($Skill in @($Catalog.skills)) {
        if ([string]$Skill.id -eq $Id) {
            $Skill.ref = $Ref
            $Found = $true
        }
    }
    if (-not $Found) {
        throw "Skill '$Id' not found in '$Path'."
    }
    Write-DevKitTextFile -Path $Path -Content (($Catalog | ConvertTo-Json -Depth 10) + [Environment]::NewLine)
}

function Set-TestRuntimeVersion {
    param(
        [Parameter(Mandatory = $true)][string]$Root,
        [Parameter(Mandatory = $true)][string]$Version
    )

    Write-DevKitTextFile -Path (Join-Path $Root 'VERSION') -Content ($Version + [Environment]::NewLine)
    $ManifestPath = Join-Path $Root 'runtime.json'
    $Manifest = [System.IO.File]::ReadAllText($ManifestPath) | ConvertFrom-Json
    $Manifest.version = $Version
    Write-DevKitTextFile -Path $ManifestPath -Content (($Manifest | ConvertTo-Json -Depth 10) + [Environment]::NewLine)
}

function Get-TestExcludeText {
    param(
        [Parameter(Mandatory = $true)][string]$RepositoryPath
    )

    $Result = Invoke-TestGit -RepositoryPath $RepositoryPath -Arguments @('rev-parse', '--git-path', 'info/exclude')
    if ($Result.ExitCode -ne 0 -or $Result.Output.Count -eq 0) {
        return ''
    }
    $ExcludePath = ([string]($Result.Output | Select-Object -Last 1)).Trim()
    if (-not [System.IO.Path]::IsPathRooted($ExcludePath)) {
        $ExcludePath = Join-Path $RepositoryPath $ExcludePath
    }
    if (-not (Test-Path -LiteralPath $ExcludePath -PathType Leaf)) {
        return ''
    }
    return [System.IO.File]::ReadAllText($ExcludePath)
}

function Get-TestGitStatus {
    param(
        [Parameter(Mandatory = $true)][string]$RepositoryPath
    )

    $Result = Invoke-TestGit -RepositoryPath $RepositoryPath -Arguments @('status', '--porcelain')
    if ($Result.ExitCode -ne 0) {
        throw "git status failed for '$RepositoryPath'"
    }
    return (($Result.Output | ForEach-Object { [string]$_ }) -join [Environment]::NewLine).Trim()
}

try {

    $SuiteOrder = @('Package', 'Core', 'Schema', 'Git', 'Private', 'Sync', 'Reports', 'Folders', 'Workspace', 'Templates', 'Static')
    $SuiteFiles = @{
        Package   = '01-package.ps1'
        Core      = '02-core.ps1'
        Schema    = '03-schema.ps1'
        Git       = '04-git.ps1'
        Private   = '05-private.ps1'
        Sync      = '10-sync.ps1'
        Reports   = '06-reports.ps1'
        Folders   = '07-folders.ps1'
        Workspace = '08-workspace.ps1'
        Templates = '14-tool-templates.ps1'
        Static    = '09-static.ps1'
    }
    $SuiteRequires = @{
        Workspace = @('Core')
    }

    $Requested = @($Suite)
    if ($Requested.Count -eq 0 -or $Requested -contains 'All') {
        $Selected = @($SuiteOrder)
    }
    else {
        $Selected = New-Object System.Collections.Generic.List[string]
        $Pending = New-Object System.Collections.Generic.Queue[string]
        foreach ($Name in $Requested) { $Pending.Enqueue($Name) }
        while ($Pending.Count -gt 0) {
            $Name = $Pending.Dequeue()
            if ($Selected.Contains($Name)) { continue }
            foreach ($Requirement in @($SuiteRequires[$Name])) {
                if (-not [string]::IsNullOrWhiteSpace($Requirement) -and -not $Selected.Contains($Requirement)) {
                    $Pending.Enqueue($Requirement)
                }
            }
            $Selected.Add($Name)
        }
        $Selected = @($SuiteOrder | Where-Object { $Selected -contains $_ })
    }

    foreach ($Name in $SuiteOrder) {
        if ($Selected -notcontains $Name) { continue }
        . (Join-Path $PSScriptRoot ('cases/' + $SuiteFiles[$Name]))
    }
}
catch {
    $script:Failures++
    Write-Host ("ERROR {0}" -f $_.Exception.Message) -ForegroundColor Red
}
finally {
    if ($KeepTestWorkspace) {
        Write-Host ''
        Write-Host "Kept test workspace: $TestRoot" -ForegroundColor Yellow
    }
    else {
        if (Test-Path -LiteralPath $TestRoot) {
            Remove-DevKitPath -Path $TestRoot
        }
    }
}

Write-Host ''
if ($script:Failures -gt 0) {
    Write-Host ("FAILED: {0} of {1} checks failed." -f $script:Failures, $script:Checks) -ForegroundColor Red
    exit 1
}
Write-Host ("PASSED: {0} checks." -f $script:Checks) -ForegroundColor Green
