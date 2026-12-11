[CmdletBinding()]
param(
    [switch]$KeepTestWorkspace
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
    try {
        $ErrorActionPreference = 'Continue'
        $Output = @(& git -C $RepositoryPath @Arguments 2>&1)
        $ExitCode = $LASTEXITCODE
    }
    finally {
        $ErrorActionPreference = $Previous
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
    Write-Host 'Test: version' -ForegroundColor Cyan
    $VersionResult = Invoke-DevKit -Arguments @('version')
    Write-Check -Condition ($VersionResult.ExitCode -eq 0) -Message 'version command succeeds'
    Write-Check -Condition ($VersionResult.Output.Trim() -match '^\d+\.\d+\.\d+$') -Message 'version prints a semantic version'
    Write-Check -Condition ($VersionResult.Output.Trim() -eq $script:PackageVersion) -Message 'version matches the packaged VERSION'

    Write-Host ''
    Write-Host 'Test: package build' -ForegroundColor Cyan
    Write-Check -Condition ($script:PackageBuild.ExitCode -eq 0) -Message "package build succeeds: $($script:PackageBuild.Output)"
    Assert-Path -Path $script:PackagePath -Label 'package artifact'
    $RuntimeManifestPath = Join-Path $script:RuntimeRoot 'runtime.json'
    $PackageManifestPath = Join-Path $script:RuntimeRoot 'roms_package.json'
    Assert-Path -Path $RuntimeManifestPath -Label 'extracted runtime manifest'
    Assert-Path -Path $PackageManifestPath -Label 'extracted package manifest'
    Assert-NoPath -Path (Join-Path $script:RuntimeRoot 'src/Core') -Label 'extracted core tooling'
    Assert-NoPath -Path (Join-Path $script:RuntimeRoot 'tests') -Label 'extracted tests'
    Assert-NoPath -Path (Join-Path $script:RuntimeRoot 'docs') -Label 'extracted docs'
    $RuntimeManifest = [System.IO.File]::ReadAllText($RuntimeManifestPath) | ConvertFrom-Json
    $PackageManifest = [System.IO.File]::ReadAllText($PackageManifestPath) | ConvertFrom-Json
    Write-Check -Condition ([int]$RuntimeManifest.schema -eq 1) -Message 'runtime.json uses schema 1'
    Write-Check -Condition ([string]$RuntimeManifest.name -eq 'devkit') -Message 'runtime.json names devkit'
    Write-Check -Condition ([string]$RuntimeManifest.version -eq $script:PackageVersion) -Message 'runtime.json records the packaged VERSION'
    Write-Check -Condition ([string]$RuntimeManifest.reportRemote -eq 'https://github.com/rrkroms/devkit-core/issues') -Message 'runtime.json derives the report issue URL from origin'
    Write-Check -Condition ([string]$RuntimeManifest.reportRepo -eq 'rrkroms/devkit-core') -Message 'runtime.json derives the report repository from origin'
    $RuntimeFiles = @($RuntimeManifest.files)
    $ExpectedPayload = @(Get-DevKitPayloadFiles -SourceRoot $script:PackageSource)
    Write-Check -Condition (($RuntimeFiles -join "`n") -eq ($ExpectedPayload -join "`n")) -Message 'runtime.json lists exactly the payload files'
    Write-Check -Condition (-not ($RuntimeFiles -contains 'runtime.json')) -Message 'runtime.json does not list itself'
    Write-Check -Condition (-not ($RuntimeFiles -contains 'roms_package.json')) -Message 'runtime.json does not list the package manifest'

    Write-Check -Condition ([string]$PackageManifest.name -eq 'devkit') -Message 'roms_package.json names devkit'
    Write-Check -Condition ([string]$PackageManifest.version -eq $script:PackageVersion) -Message 'roms_package.json copies VERSION'
    Write-Check -Condition ([string]$PackageManifest.author -eq 'Win2Droid') -Message 'roms_package.json records the author'
    Write-Check -Condition ([string]$PackageManifest.architecture -eq 'all') -Message 'roms_package.json targets all architectures'
    Write-Check -Condition ([string]$PackageManifest.commandName -eq 'devkit') -Message 'roms_package.json names the devkit command'
    Write-Check -Condition ([string]$PackageManifest.executable -eq 'devkit.cmd') -Message 'roms_package.json uses the command wrapper'
    Write-Check -Condition ([int]$PackageManifest.priority -eq 100) -Message 'roms_package.json records priority 100'
    $SystemDependencies = @($PackageManifest.dependencies.system)
    Write-Check -Condition ($SystemDependencies -contains 'git') -Message 'roms_package.json requires Git'
    Write-Check -Condition ($SystemDependencies -contains 'powershell>=5.1') -Message 'roms_package.json requires PowerShell 5.1'
    Write-Check -Condition ($PackageManifest.PSObject.Properties.Name -notcontains 'hooks') -Message 'roms_package.json has no hooks'
    Write-Check -Condition ($PackageManifest.PSObject.Properties.Name -notcontains 'environment_variables') -Message 'roms_package.json has no environment variables'
    Write-Check -Condition ($PackageManifest.PSObject.Properties.Name -notcontains 'installDir') -Message 'roms_package.json has no installDir'

    $ExpectedPackageFiles = @(@($RuntimeFiles) + 'runtime.json' + 'roms_package.json') | Sort-Object -Unique
    $ManifestFiles = @($PackageManifest.files) | Sort-Object -Unique
    Write-Check -Condition (($ManifestFiles -join "`n") -eq ($ExpectedPackageFiles -join "`n")) -Message 'roms_package.json lists the payload and both manifests'
    $ZipEntries = @(Get-TestZipEntries -Path $script:PackagePath)
    $UniqueEntries = @($ZipEntries | Sort-Object -Unique)
    Write-Check -Condition ($UniqueEntries.Count -eq $ZipEntries.Count) -Message 'package has no duplicate entries'
    Write-Check -Condition (($UniqueEntries -join "`n") -eq ($ExpectedPackageFiles -join "`n")) -Message 'package entries match runtime.json and the manifest'
    $ForbiddenEntries = @($ZipEntries | Where-Object { $_ -match '(?i)^(src/Core|tests|docs|plan|examples|\.opencode|\.git)(/|$)' })
    Write-Check -Condition ($ForbiddenEntries.Count -eq 0) -Message 'package excludes core, tests, docs and authoring files'
    Write-Check -Condition ($ZipEntries -contains 'devkit.cmd') -Message 'package contains the command wrapper'
    Write-Check -Condition (-not ($ZipEntries -contains 'README.md')) -Message 'package excludes the repository README'

    $PackagedCatalogPath = Join-Path $script:RuntimeRoot 'templates/skills/catalog.json'
    Assert-Path -Path $PackagedCatalogPath -Label 'packaged skill catalog'
    $PackagedCatalog = Read-DevKitSkillCatalog -Path $PackagedCatalogPath
    Write-Check -Condition ($PackagedCatalog.skills.Count -ge 1) -Message 'packaged catalog lists at least one skill'
    Write-Check -Condition (@($PackagedCatalog.skills | Where-Object { $_.ref -notmatch '^[0-9a-f]{40}$' }).Count -eq 0) -Message 'packaged catalog pins every skill to a full commit SHA'
    $VendoredSkillDirectories = @(Get-ChildItem -LiteralPath (Join-Path $script:RuntimeRoot 'templates/skills') -Directory -Force)
    Write-Check -Condition ($VendoredSkillDirectories.Count -eq 0) -Message 'package contains no vendored skill directories'

    $CommandPath = Join-Path $script:RuntimeRoot 'devkit.cmd'
    $CommandOutput = & $env:ComSpec /d /c "`"$CommandPath`" version" 2>&1
    $CommandExit = $LASTEXITCODE
    $CommandText = ((($CommandOutput | ForEach-Object { [string]$_ }) -join "`n")).Trim()
    Write-Check -Condition ($CommandExit -eq 0) -Message "devkit.cmd version succeeds: $CommandText"
    Write-Check -Condition ($CommandText -eq $script:PackageVersion) -Message 'devkit.cmd prints the packaged version'

    $Help = Invoke-DevKit -Arguments @('help')
    Write-Check -Condition ($Help.ExitCode -eq 0) -Message 'devkit help succeeds'
    Write-Check -Condition ($Help.Output -match '(?m)^\s*devkit git\s+-Path') -Message 'help shows the system Git gateway command'
    Write-Check -Condition (-not ($Help.Output -match '(?m)^\s*devkit-git\.ps1\s+--devkit-project')) -Message 'help does not advertise a bare devkit-git.ps1 command'
    Write-Check -Condition (-not ($Help.Output -match '(?m)^\s*devkit\.ps1\s+(init|setup|validate|doctor|git|private|skills|update|report|version)')) -Message 'help does not advertise a bare devkit.ps1 command'
    Write-Check -Condition ($Help.Output.Contains('<runtime>\devkit-git.ps1')) -Message 'help locates the runtime Git wrapper'

    $GatewayHelp = Invoke-TestGateway -Arguments @('--devkit-help')
    Write-Check -Condition ($GatewayHelp.ExitCode -eq 0) -Message 'devkit-git help succeeds'
    Write-Check -Condition ($GatewayHelp.Output.Contains('devkit git -Path')) -Message 'gateway help points at the system gateway'
    Write-Check -Condition (-not ($GatewayHelp.Output -match '(?m)^\s*devkit-git\.ps1\s+--devkit-project')) -Message 'gateway help does not advertise a bare wrapper command'

    Write-Host ''
    Write-Host 'Test: plain workspace' -ForegroundColor Cyan
    $Plain = Join-Path $TestRoot 'plain-project'

    $Init = Invoke-DevKit -Arguments @(
        'init', '-Path', $Plain,
        '-ProjectId', 'plain-project',
        '-ProjectName', 'Plain Project',
        '-WorkspaceKind', 'plain',
        '-PrivateData', 'none'
    )
    Write-Check -Condition ($Init.ExitCode -eq 0) -Message "plain init succeeds: $($Init.Output)"
    Assert-Path -Path (Join-Path $Plain '.devkit/config.json') -Label 'config'
    Assert-NoPath -Path (Join-Path $Plain '.devkit/engine') -Label 'portable engine in system mode'
    Assert-Path -Path (Join-Path $Plain '.devkit/profile/AGENTS.md') -Label 'profile'
    Assert-Path -Path (Join-Path $Plain '.devkit/profile/CONTEXT.md') -Label 'context'
    Assert-Content -Path (Join-Path $Plain '.devkit/profile/AGENTS.md') -Pattern 'Plain Project' -Label 'profile name placeholder replaced'
    Assert-Content -Path (Join-Path $Plain '.devkit/profile/AGENTS.md') -Pattern 'plain-project' -Label 'profile id placeholder replaced'

    $Setup = Invoke-DevKit -Arguments @('setup', '-Path', $Plain)
    Write-Check -Condition ($Setup.ExitCode -eq 0) -Message "plain setup succeeds: $($Setup.Output)"
    Assert-Path -Path (Join-Path $Plain 'AGENTS.md') -Label 'root AGENTS.md'
    Assert-Path -Path (Join-Path $Plain 'WORKSPACE_CONTEXT.md') -Label 'root WORKSPACE_CONTEXT.md'
    Assert-Path -Path (Join-Path $Plain '.opencode') -Label 'root .opencode'
    Assert-Path -Path (Join-Path $Plain '.devkit/generated/AGENTS.md') -Label 'generated AGENTS.md'
    Assert-Path -Path (Join-Path $Plain '.devkit/generated/opencode/opencode.json') -Label 'generated OpenCode config'
    Assert-Path -Path (Join-Path $Plain '.devkit/state.json') -Label 'state file'
    Assert-Content -Path (Join-Path $Plain 'AGENTS.md') -Pattern 'GENERATED by DevKit' -Label 'generated header present'
    Assert-Content -Path (Join-Path $Plain 'AGENTS.md') -Pattern 'Plain Project' -Label 'profile appended to generated AGENTS.md'

    $PlainConfig = [System.IO.File]::ReadAllText((Join-Path $Plain '.devkit/config.json')) | ConvertFrom-Json
    Write-Check -Condition ($PlainConfig.schemaVersion -eq 2) -Message 'init writes config schema 2'
    Write-Check -Condition ([string]$PlainConfig.engine.mode -eq 'system') -Message 'init defaults to the system engine'
    Write-Check -Condition ([string]$PlainConfig.engine.version -match '^\d+\.\d+\.\d+$') -Message 'init records the runtime version'
    Write-Check -Condition ([string]$PlainConfig.maintainer.reportRemote -eq 'https://github.com/rrkroms/devkit-core/issues') -Message 'init records the runtime report remote'
    Write-Check -Condition ($PlainConfig.PSObject.Properties.Name -notcontains 'skills') -Message 'config schema 2 has no skills section'
    Write-Check -Condition ([string]$PlainConfig.git.mode -eq 'ask') -Message 'init defaults to Git mode ask'
    Write-Check -Condition ([string]$PlainConfig.git.onLimit -eq 'ask-user') -Message 'init defaults to onLimit ask-user'
    Write-Check -Condition ($PlainConfig.git.initialCommit -eq $true) -Message 'init defaults to an initial DevKit commit'
    Assert-Path -Path (Join-Path $Plain '.devkit/.git') -Label 'project DevKit repository'
    Assert-Path -Path (Join-Path $Plain '.devkit/.gitignore') -Label 'project DevKit .gitignore'
    $PlainHead = Get-TestProjectGitHead -ProjectRoot $Plain
    Write-Check -Condition (-not [string]::IsNullOrWhiteSpace($PlainHead)) -Message 'project DevKit repository has an initial commit'
    $PlainTracked = Invoke-TestGit -RepositoryPath (Join-Path $Plain '.devkit') -Arguments @('ls-files')
    $PlainTrackedText = (($PlainTracked.Output | ForEach-Object { [string]$_ }) -join "`n")
    Write-Check -Condition ($PlainTrackedText -match '(?m)^config\.json$') -Message 'project DevKit repository tracks config.json'
    Write-Check -Condition ($PlainTrackedText -match '(?m)^\.gitignore$') -Message 'project DevKit repository tracks .gitignore'
    Write-Check -Condition ($PlainTrackedText -notmatch '(?m)^engine/') -Message 'project DevKit repository does not track the engine'
    $PlainIgnore = [System.IO.File]::ReadAllText((Join-Path $Plain '.devkit/.gitignore'))
    Write-Check -Condition ($PlainIgnore -match '(?m)^/engine/\r?$') -Message 'project DevKit .gitignore excludes engine'
    Write-Check -Condition ($PlainIgnore -match '(?m)^/generated/\r?$') -Message 'project DevKit .gitignore excludes generated'
    Write-Check -Condition ($PlainIgnore -match '(?m)^/reports/git\.log\r?$') -Message 'project DevKit .gitignore excludes the Git audit log'
    Write-Check -Condition ($PlainIgnore -notmatch '(?m)^/reports/\*\.md\r?$') -Message 'project DevKit .gitignore keeps reports tracked'

    $Validate = Invoke-DevKit -Arguments @('validate', '-Path', $Plain)
    Write-Check -Condition ($Validate.ExitCode -eq 0) -Message "plain validate succeeds: $($Validate.Output)"

    $NestedPath = Join-Path $Plain 'nested/deeper'
    New-Item -ItemType Directory -Path $NestedPath -Force | Out-Null
    $NestedValidate = Invoke-DevKit -Arguments @('validate', '-Path', $NestedPath)
    Write-Check -Condition ($NestedValidate.ExitCode -eq 0) -Message 'runtime walks up to the project root'
    Write-Check -Condition ($NestedValidate.Output -match [regex]::Escape($Plain)) -Message 'walk-up validates the owning project'
    $NoProjectPath = Join-Path $TestRoot 'no-project-path'
    New-Item -ItemType Directory -Path $NoProjectPath -Force | Out-Null
    $NoProjectValidate = Invoke-DevKit -Arguments @('validate', '-Path', $NoProjectPath)
    Write-Check -Condition ($NoProjectValidate.ExitCode -eq 2) -Message 'validate outside a project exits 2'
    Write-Check -Condition ($NoProjectValidate.Output -match 'Not a DevKit project\. Run devkit init in the project root\.') -Message 'walk-up failure explains how to initialize'

    $SetupAgain = Invoke-DevKit -Arguments @('setup', '-Path', $Plain)
    Write-Check -Condition ($SetupAgain.ExitCode -eq 0) -Message 'plain setup is idempotent'
    $ValidateAgain = Invoke-DevKit -Arguments @('validate', '-Path', $Plain)
    Write-Check -Condition ($ValidateAgain.ExitCode -eq 0) -Message 'plain validate still passes'

    $ProfilePath = Join-Path $Plain '.devkit/profile/AGENTS.md'
    [System.IO.File]::AppendAllText($ProfilePath, [Environment]::NewLine + 'Stale change.' + [Environment]::NewLine)
    $StaleValidate = Invoke-DevKit -Arguments @('validate', '-Path', $Plain)
    Write-Check -Condition ($StaleValidate.ExitCode -eq 2) -Message 'validate fails with exit code 2 after a profile change without setup'
    Write-Check -Condition ($StaleValidate.Output -match 'Run devkit setup') -Message 'stale validation explains the fix'

    $Regenerate = Invoke-DevKit -Arguments @('setup', '-Path', $Plain)
    Write-Check -Condition ($Regenerate.ExitCode -eq 0) -Message 'setup refreshes a changed profile'
    $FreshValidate = Invoke-DevKit -Arguments @('validate', '-Path', $Plain)
    Write-Check -Condition ($FreshValidate.ExitCode -eq 0) -Message 'validate passes after regeneration'

    $Doctor = Invoke-DevKit -Arguments @('doctor', '-Path', $Plain)
    Write-Check -Condition ($Doctor.ExitCode -eq 0) -Message "doctor succeeds: $($Doctor.Output)"

    Set-TestConfig -Path (Join-Path $Plain '.devkit/config.json') -Mutate {
        param($Config)
        $Config.tools.openclaude = $true
    }
    $OpenClaudeSetup = Invoke-DevKit -Arguments @('setup', '-Path', $Plain)
    Write-Check -Condition ($OpenClaudeSetup.ExitCode -eq 0) -Message 'setup generates OpenClaude when enabled'
    Assert-Path -Path (Join-Path $Plain '.openclaude') -Label 'root .openclaude'
    Assert-Path -Path (Join-Path $Plain '.openclaude/agents/project-coder.md') -Label 'OpenClaude project-coder agent'
    Assert-Path -Path (Join-Path $Plain '.openclaude/agents/project-devkit.md') -Label 'OpenClaude project-devkit agent'
    Assert-Content -Path (Join-Path $Plain '.devkit/generated/openclaude/settings.routing.example.json') -Pattern 'project-devkit' -Label 'OpenClaude routing includes project-devkit'
    Assert-Content -Path (Join-Path $Plain '.devkit/generated/opencode/agents/project-devkit.md') -Pattern 'devkit-git\.ps1' -Label 'project-devkit agent uses the Git gateway'
    Assert-Content -Path (Join-Path $Plain '.devkit/generated/opencode/agents/project-devkit.md') -Pattern '--devkit-project' -Label 'project-devkit agent passes the project flag'
    Assert-Path -Path (Join-Path $Plain '.devkit/generated/opencode/agents/project-devkit.md') -Label 'OpenCode project-devkit agent'

    $ProfileSkillPath = Join-Path $Plain '.devkit/profile/skills/release-notes'
    Write-DevKitTextFile -Path (Join-Path $ProfileSkillPath 'SKILL.md') -Content @'
---
name: release-notes
description: Project-authored skill fixture.
---

# Release notes
'@
    $SkillLinkSetup = Invoke-DevKit -Arguments @('setup', '-Path', $Plain)
    Write-Check -Condition ($SkillLinkSetup.ExitCode -eq 0) -Message "setup links project skills: $($SkillLinkSetup.Output)"
    foreach ($TreeRoot in @('.devkit/generated/opencode/skills', '.devkit/generated/openclaude/skills')) {
        Assert-Path -Path (Join-Path $Plain ($TreeRoot + '/fixture-skill/SKILL.md')) -Label "$TreeRoot installed skill"
        Assert-Path -Path (Join-Path $Plain ($TreeRoot + '/fixture-skill/extensions/index.json')) -Label "$TreeRoot installed skill extensions"
        Assert-Path -Path (Join-Path $Plain ($TreeRoot + '/release-notes/SKILL.md')) -Label "$TreeRoot profile skill"
        Assert-NoPath -Path (Join-Path $Plain ($TreeRoot + '/catalog.json')) -Label "$TreeRoot engine catalogue"
    }
    Assert-Path -Path (Join-Path $Plain '.opencode/skills/fixture-skill/SKILL.md') -Label 'OpenCode root installed skill'
    Assert-Path -Path (Join-Path $Plain '.openclaude/skills/release-notes/SKILL.md') -Label 'OpenClaude root profile skill'
    $SkillLinkValidate = Invoke-DevKit -Arguments @('validate', '-Path', $Plain)
    Write-Check -Condition ($SkillLinkValidate.ExitCode -eq 0) -Message "validate passes with linked project skills: $($SkillLinkValidate.Output)"
    $GeneratedOpenCode = [System.IO.File]::ReadAllText((Join-Path $Plain '.devkit/generated/opencode/opencode.json')) | ConvertFrom-Json
    Write-Check -Condition ([string]$GeneratedOpenCode.default_agent -eq 'project-devkit') -Message 'OpenCode defaults to the project-devkit agent'
    $ProjectAgentText = [System.IO.File]::ReadAllText((Join-Path $Plain '.devkit/generated/opencode/agents/project-devkit.md'))
    Write-Check -Condition ($ProjectAgentText -match '(?m)^  - action: shell\r?\n    resource: "\*"\r?\n    effect: deny\r?$') -Message 'project-devkit denies every shell command by default'
    Write-Check -Condition ($ProjectAgentText -match [regex]::Escape('*devkit.ps1 private*')) -Message 'project-devkit allows the private data command'
    Write-Check -Condition ($ProjectAgentText -match [regex]::Escape('*devkit.ps1 report*')) -Message 'project-devkit allows the report command'
    Write-Check -Condition ($ProjectAgentText -match [regex]::Escape('*devkit-git.ps1*')) -Message 'project-devkit allows the Git gateway'
    $ShellAskRule = [regex]::IsMatch($ProjectAgentText, '(?s)- action: shell\r?\n\s+resource: "[^"]*"\r?\n\s+effect: ask')
    Write-Check -Condition (-not $ShellAskRule) -Message 'project-devkit has no shell ask rule'
    Write-Check -Condition ($ProjectAgentText -match '(?m)^mode: primary\r?$') -Message 'project-devkit is a primary agent'
    Write-Check -Condition ($ProjectAgentText -match '(?s)- action: subagent\r?\n\s+resource: "\*"\r?\n\s+effect: deny') -Message 'project-devkit denies subagents'
    Write-Check -Condition ($ProjectAgentText -match [regex]::Escape('*devkit.ps1 update*')) -Message 'project-devkit allows the update command'
    Write-Check -Condition ($ProjectAgentText -match [regex]::Escape('*devkit.ps1 skills*')) -Message 'project-devkit allows the skills command'
    Write-Check -Condition ($ProjectAgentText -match [regex]::Escape('devkit.cmd *')) -Message 'project-devkit allows the installed entry point'
    Write-Check -Condition ($ProjectAgentText -match 'system runtime') -Message 'project-devkit names the system runtime'
    Write-Check -Condition ($ProjectAgentText -match 'entry-folder junction') -Message 'project-devkit describes the directory link'
    Write-Check -Condition ($ProjectAgentText -match 'keeps the committed\s+private\s+copy') -Message 'project-devkit describes prune correctly'
    Write-Check -Condition ($ProjectAgentText -match 'gh issue create') -Message 'project-devkit describes default report submission'

    $OpenClaudeAgentText = [System.IO.File]::ReadAllText((Join-Path $Plain '.openclaude/agents/project-devkit.md'))
    Write-Check -Condition ($OpenClaudeAgentText -match 'primary agent') -Message 'OpenClaude project-devkit is a primary agent'
    Write-Check -Condition ($OpenClaudeAgentText -match 'system runtime') -Message 'OpenClaude project-devkit names the system runtime'
    Write-Check -Condition ($OpenClaudeAgentText -match 'devkit update') -Message 'OpenClaude project-devkit covers portable updates'
    Write-Check -Condition ($OpenClaudeAgentText -match 'devkit skills') -Message 'OpenClaude project-devkit covers skills'
    Write-Check -Condition ($OpenClaudeAgentText -match 'entry-folder junction') -Message 'OpenClaude project-devkit describes the directory link'
    Write-Check -Condition ($OpenClaudeAgentText -match 'gh issue create') -Message 'OpenClaude project-devkit describes default report submission'
    foreach ($AgentText in @($ProjectAgentText, $OpenClaudeAgentText)) {
        Write-Check -Condition (-not ($AgentText -match '(?i)Vendored engine|Global engine|never posts|deletes the source|never deletes the original')) -Message 'project-devkit has no stale engine or private-data text'
    }

    $CoreAgentPath = Join-Path $DevKitRoot '.opencode/agents/core-maintainer.md'
    Assert-Path -Path $CoreAgentPath -Label 'core-maintainer agent'
    $CoreAgentText = [System.IO.File]::ReadAllText($CoreAgentPath)
    Write-Check -Condition ($CoreAgentText -match '(?m)^mode: primary\r?$') -Message 'core-maintainer is a primary agent'
    Write-Check -Condition ($CoreAgentText -match '(?s)- action: subagent\r?\n\s+resource: "\*"\r?\n\s+effect: deny') -Message 'core-maintainer denies subagents'
    Write-Check -Condition ($CoreAgentText -match [regex]::Escape('pwsh *src/Core/Build-Package.ps1*')) -Message 'core-maintainer may build the package'
    Write-Check -Condition ($CoreAgentText -match [regex]::Escape('pwsh *src/Core/SkillCatalog.ps1*')) -Message 'core-maintainer may maintain the skill catalogue'
    Write-Check -Condition ($CoreAgentText -match [regex]::Escape('gh issue view *')) -Message 'core-maintainer may read GitHub issues'
    Write-Check -Condition ($CoreAgentText -match 'devkit-core' -and $CoreAgentText -match 'GitHub') -Message 'core-maintainer routes reports to devkit-core issues'
    Write-Check -Condition (-not ($CoreAgentText -match '(?i)vendored engine by default|global engine opt-in')) -Message 'core-maintainer has no vendored or global default text'

    Write-Host ''
    Write-Host 'Test: skills' -ForegroundColor Cyan
    $PlainSkillPath = Join-Path $Plain '.devkit/skills/fixture-skill'
    $PlainSkillFile = Join-Path $PlainSkillPath 'SKILL.md'
    Assert-Path -Path $PlainSkillFile -Label 'mandatory skill install'
    Assert-Path -Path (Join-Path $PlainSkillPath 'extensions/index.json') -Label 'installed skill extension index'
    Assert-NoPath -Path (Join-Path $PlainSkillPath '.git') -Label 'installed skill Git metadata'

    $SkillLockPath = Join-Path $Plain '.devkit/skills/lock.json'
    Assert-Path -Path $SkillLockPath -Label 'skill lock'
    $SkillLock = [System.IO.File]::ReadAllText($SkillLockPath) | ConvertFrom-Json
    Write-Check -Condition ($SkillLock.schema -eq 1) -Message 'skill lock uses schema 1'
    $LockEntry = @($SkillLock.skills | Where-Object { $_.id -eq 'fixture-skill' })[0]
    Write-Check -Condition ($null -ne $LockEntry) -Message 'skill lock records the mandatory skill'
    if ($null -ne $LockEntry) {
        Write-Check -Condition ([string]$LockEntry.source -eq $script:SkillBareRoot) -Message 'skill lock records the pinned source'
        Write-Check -Condition ([string]$LockEntry.path -eq 'fixture-skill') -Message 'skill lock records the catalog path'
        Write-Check -Condition ([string]$LockEntry.ref -eq $script:SkillRef) -Message 'skill lock records the full commit SHA'
        $ExpectedSkillHash = Get-DevKitSkillTreeHash -Path $PlainSkillPath -ExcludeExtensions
        Write-Check -Condition ([string]$LockEntry.sha256 -eq $ExpectedSkillHash) -Message 'skill lock records the installed tree hash'
    }
    $PlainDevKitIgnore = [System.IO.File]::ReadAllText((Join-Path $Plain '.devkit/.gitignore'))
    Write-Check -Condition ($PlainDevKitIgnore -match '(?m)^/skills/\*/\r?$') -Message 'project DevKit .gitignore excludes installed skill directories'

    $SkillList = Invoke-DevKit -Arguments @('skills', 'list', '-Path', $Plain)
    Write-Check -Condition ($SkillList.ExitCode -eq 0) -Message "skills list succeeds: $($SkillList.Output)"
    Write-Check -Condition ($SkillList.Output -match '(?m)^\s+mandatory\s+fixture-skill\s+ok\s*$') -Message 'skills list shows the installed mandatory skill'
    Write-Check -Condition ($SkillList.Output -match '(?m)^\s+optional\s+optional-skill\s+missing\s*$') -Message 'skills list shows the uninstalled optional skill'

    $SkillStatus = Invoke-DevKit -Arguments @('skills', 'status', '-Path', $Plain)
    Write-Check -Condition ($SkillStatus.ExitCode -eq 0) -Message 'skills status succeeds'
    Write-Check -Condition ($SkillStatus.Output -match 'Skills are up to date') -Message 'skills status reports a clean lock'

    [System.IO.File]::AppendAllText($PlainSkillFile, [Environment]::NewLine + 'DRIFT' + [Environment]::NewLine)
    $DriftStatus = Invoke-DevKit -Arguments @('skills', 'status', '-Path', $Plain)
    Write-Check -Condition ($DriftStatus.Output -match '(?m)^\s+drift\s+fixture-skill') -Message 'skills status detects installed content drift'
    $DriftSetup = Invoke-DevKit -Arguments @('setup', '-Path', $Plain)
    Write-Check -Condition ($DriftSetup.ExitCode -eq 0) -Message "setup reinstalls a drifted skill: $($DriftSetup.Output)"
    Write-Check -Condition (-not ([System.IO.File]::ReadAllText($PlainSkillFile) -match 'DRIFT')) -Message 'setup replaces drifted skill content'
    $FreshSkillStatus = Invoke-DevKit -Arguments @('skills', 'status', '-Path', $Plain)
    Write-Check -Condition ($FreshSkillStatus.Output -match 'Skills are up to date') -Message 'skills status passes after the reinstall'

    $OptionalAdd = Invoke-DevKit -Arguments @('skills', 'add', $script:OptionalSkillId, '-Path', $Plain)
    Write-Check -Condition ($OptionalAdd.ExitCode -eq 0) -Message "skills add installs an optional skill: $($OptionalAdd.Output)"
    $OptionalSkillPath = Join-Path $Plain ('.devkit/skills/' + $script:OptionalSkillId)
    Assert-Path -Path (Join-Path $OptionalSkillPath 'SKILL.md') -Label 'optional skill install'
    $OptionalLock = [System.IO.File]::ReadAllText($SkillLockPath) | ConvertFrom-Json
    $OptionalEntry = @($OptionalLock.skills | Where-Object { $_.id -eq $script:OptionalSkillId })[0]
    Write-Check -Condition ($null -ne $OptionalEntry) -Message 'skills add writes the optional lock entry'
    if ($null -ne $OptionalEntry) {
        $ExpectedOptionalHash = Get-DevKitSkillTreeHash -Path $OptionalSkillPath -ExcludeExtensions
        Write-Check -Condition ([string]$OptionalEntry.sha256 -eq $ExpectedOptionalHash) -Message 'optional lock entry records the installed tree hash'
    }
    $OptionalList = Invoke-DevKit -Arguments @('skills', 'list', '-Path', $Plain)
    Write-Check -Condition ($OptionalList.Output -match '(?m)^\s+optional\s+optional-skill\s+ok\s*$') -Message 'skills list shows the installed optional skill'

    $OptionalRemove = Invoke-DevKit -Arguments @('skills', 'remove', $script:OptionalSkillId, '-Path', $Plain)
    Write-Check -Condition ($OptionalRemove.ExitCode -eq 0) -Message "skills remove removes an optional skill: $($OptionalRemove.Output)"
    Assert-NoPath -Path $OptionalSkillPath -Label 'optional skill install after removal'
    $AfterRemoveLock = [System.IO.File]::ReadAllText($SkillLockPath) | ConvertFrom-Json
    Write-Check -Condition (@($AfterRemoveLock.skills | Where-Object { $_.id -eq $script:OptionalSkillId }).Count -eq 0) -Message 'skills remove deletes the optional lock entry'

    $MandatoryRemove = Invoke-DevKit -Arguments @('skills', 'remove', 'fixture-skill', '-Path', $Plain)
    Write-Check -Condition ($MandatoryRemove.ExitCode -eq 4) -Message 'skills remove refuses a mandatory skill without -Force with exit code 4'
    Write-Check -Condition ($MandatoryRemove.Output -match 'mandatory') -Message 'mandatory removal explains the -Force requirement'
    Assert-Path -Path $PlainSkillFile -Label 'mandatory skill after refused removal'

    $MandatoryAdd = Invoke-DevKit -Arguments @('skills', 'add', 'fixture-skill', '-Path', $Plain)
    Write-Check -Condition ($MandatoryAdd.ExitCode -eq 4) -Message 'skills add refuses a mandatory skill with exit code 4'
    Write-Check -Condition ($MandatoryAdd.Output -match 'mandatory') -Message 'mandatory add explains that setup installs it'

    $MandatoryForce = Invoke-DevKit -Arguments @('skills', 'remove', 'fixture-skill', '-Path', $Plain, '-Force')
    Write-Check -Condition ($MandatoryForce.ExitCode -eq 0) -Message "skills remove -Force removes a mandatory skill: $($MandatoryForce.Output)"
    Assert-NoPath -Path $PlainSkillPath -Label 'mandatory skill after forced removal'
    $MissingSkillValidate = Invoke-DevKit -Arguments @('validate', '-Path', $Plain)
    Write-Check -Condition ($MissingSkillValidate.ExitCode -eq 2) -Message 'validate fails when a mandatory skill is missing'
    Write-Check -Condition ($MissingSkillValidate.Output -match 'Mandatory skill') -Message 'validation explains the missing mandatory skill'
    $RestoreSkillSetup = Invoke-DevKit -Arguments @('setup', '-Path', $Plain)
    Write-Check -Condition ($RestoreSkillSetup.ExitCode -eq 0) -Message 'setup restores a missing mandatory skill'
    Assert-Path -Path $PlainSkillFile -Label 'mandatory skill after setup restore'

    $CustomExtensionPath = Join-Path $PlainSkillPath 'extensions/custom/EXTENSION.md'
    Write-DevKitTextFile -Path $CustomExtensionPath -Content ('# Custom extension' + [Environment]::NewLine)
    Write-DevKitTextFile -Path (Join-Path $PlainSkillPath 'extensions/installed.json') -Content (@'
{
  "schema": 1,
  "installed": {
    "custom": {
      "version": "1.0.0"
    }
  }
}
'@ + [Environment]::NewLine)

    $SkillSourceFile = Join-Path $script:SkillWorkRoot 'fixture-skill/SKILL.md'
    [System.IO.File]::AppendAllText($SkillSourceFile, [Environment]::NewLine + 'Version 2.' + [Environment]::NewLine)
    $SkillAdd2 = Invoke-TestGit -RepositoryPath $script:SkillWorkRoot -Arguments @('add', '-A')
    if ($SkillAdd2.ExitCode -ne 0) {
        throw 'Failed to stage the updated skill fixture.'
    }
    $SkillCommit2 = Invoke-TestGit -RepositoryPath $script:SkillWorkRoot -Arguments @('commit', '-m', 'fixture skill version 2')
    if ($SkillCommit2.ExitCode -ne 0) {
        throw "Failed to commit the updated skill fixture: $($SkillCommit2.Output -join ' ')"
    }
    $SkillHead2 = Invoke-TestGit -RepositoryPath $script:SkillWorkRoot -Arguments @('rev-parse', 'HEAD')
    $script:SkillRef2 = ([string]($SkillHead2.Output | Select-Object -Last 1)).Trim()
    $SkillBranch = Invoke-TestGit -RepositoryPath $script:SkillWorkRoot -Arguments @('rev-parse', '--abbrev-ref', 'HEAD')
    $SkillBranchName = ([string]($SkillBranch.Output | Select-Object -Last 1)).Trim()
    $SkillPush = Invoke-TestGit -RepositoryPath $script:SkillWorkRoot -Arguments @('push', $script:SkillBareRoot, ("HEAD:refs/heads/" + $SkillBranchName))
    if ($SkillPush.ExitCode -ne 0) {
        throw "Failed to publish the updated skill fixture: $($SkillPush.Output -join ' ')"
    }

    Set-TestSkillCatalogRef -Path $script:SkillCatalogPath -Id 'fixture-skill' -Ref $script:SkillRef2
    $UpdateStatus = Invoke-DevKit -Arguments @('skills', 'status', '-Path', $Plain)
    Write-Check -Condition ($UpdateStatus.Output -match '(?m)^\s+update\s+fixture-skill') -Message 'skills status detects a catalog ref change'
    $ExtensionSetup = Invoke-DevKit -Arguments @('setup', '-Path', $Plain)
    Write-Check -Condition ($ExtensionSetup.ExitCode -eq 0) -Message "setup installs a changed catalog ref: $($ExtensionSetup.Output)"
    Assert-Content -Path $PlainSkillFile -Pattern 'Version 2\.' -Label 'catalog ref update replaces skill content'
    Assert-Path -Path $CustomExtensionPath -Label 'preserved extension file'
    $InstalledExtensionState = [System.IO.File]::ReadAllText((Join-Path $PlainSkillPath 'extensions/installed.json'))
    Write-Check -Condition ($InstalledExtensionState -match 'custom') -Message 'preserved extension state file'
    $BumpedLock = [System.IO.File]::ReadAllText($SkillLockPath) | ConvertFrom-Json
    $BumpedEntry = @($BumpedLock.skills | Where-Object { $_.id -eq 'fixture-skill' })[0]
    Write-Check -Condition ($null -ne $BumpedEntry) -Message 'catalog update keeps the mandatory lock entry'
    if ($null -ne $BumpedEntry) {
        Write-Check -Condition ([string]$BumpedEntry.ref -eq $script:SkillRef2) -Message 'catalog update records the new ref'
        $ExpectedBumpedHash = Get-DevKitSkillTreeHash -Path $PlainSkillPath -ExcludeExtensions
        Write-Check -Condition ([string]$BumpedEntry.sha256 -eq $ExpectedBumpedHash) -Message 'catalog update records the new installed tree hash'
    }
    $BumpedStatus = Invoke-DevKit -Arguments @('skills', 'status', '-Path', $Plain)
    Write-Check -Condition ($BumpedStatus.Output -match 'Skills are up to date') -Message 'skills status ignores preserved extension state'

    $CoreSkillCatalogScript = Join-Path $DevKitRoot 'src/Core/SkillCatalog.ps1'
    $CoreCatalogCheck = Invoke-DevKitScript -ScriptPath $CoreSkillCatalogScript -Arguments @('check', '-CatalogPath', $script:SkillCatalogCorePath)
    Write-Check -Condition ($CoreCatalogCheck.ExitCode -eq 0) -Message "core skill catalog check succeeds: $($CoreCatalogCheck.Output)"
    Write-Check -Condition ($CoreCatalogCheck.Output -match 'fixture-skill') -Message 'core skill catalog check lists the skill'
    $BadSkillCatalog = Join-Path $TestRoot 'bad-skill-catalog.json'
    Write-DevKitTextFile -Path $BadSkillCatalog -Content ('{"schema":1,"skills":[{"id":"bad-skill","source":"https://example.invalid/skills.git","path":"bad-skill","ref":"abc","install":"mandatory"}]}' + [Environment]::NewLine)
    $CoreCatalogBad = Invoke-DevKitScript -ScriptPath $CoreSkillCatalogScript -Arguments @('check', '-CatalogPath', $BadSkillCatalog)
    Write-Check -Condition ($CoreCatalogBad.ExitCode -ne 0) -Message 'core skill catalog check rejects a short ref'
    Write-Check -Condition ($CoreCatalogBad.Output -match '40-character') -Message 'core skill catalog check explains the ref format'
    $CoreCatalogBump = Invoke-DevKitScript -ScriptPath $CoreSkillCatalogScript -Arguments @('bump', '-CatalogPath', $script:SkillCatalogCorePath, '-Id', 'fixture-skill', '-Ref', $script:SkillRef2)
    Write-Check -Condition ($CoreCatalogBump.ExitCode -eq 0) -Message "core skill catalog bump succeeds: $($CoreCatalogBump.Output)"
    $BumpedCatalog = [System.IO.File]::ReadAllText($script:SkillCatalogCorePath) | ConvertFrom-Json
    $BumpedCatalogEntry = @($BumpedCatalog.skills | Where-Object { $_.id -eq 'fixture-skill' })[0]
    Write-Check -Condition ($null -ne $BumpedCatalogEntry -and [string]$BumpedCatalogEntry.ref -eq $script:SkillRef2) -Message 'core skill catalog bump updates the ref'

    Write-Host ''
    Write-Host 'Test: core role refusal' -ForegroundColor Cyan
    $CoreDoctor = Invoke-CoreDevKit -Arguments @('doctor', '-Path', $TestRoot)
    Write-Check -Condition ($CoreDoctor.ExitCode -eq 1) -Message 'core refuses runtime commands'
    Write-Check -Condition ($CoreDoctor.Output -match 'devkit-core authoring checkout') -Message 'core refusal names the authoring checkout'
    Write-Check -Condition ($CoreDoctor.Output -match 'installed devkit command') -Message 'core refusal names the installed command'
    $CoreVersion = Invoke-CoreDevKit -Arguments @('version')
    Write-Check -Condition ($CoreVersion.ExitCode -eq 1) -Message 'core refuses the version command'
    $CoreGatewayOutput = & $PowerShellExe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $DevKitRoot 'devkit-git.ps1') --devkit-project $TestRoot status 2>&1
    $CoreGatewayExit = $LASTEXITCODE
    Write-Check -Condition ($CoreGatewayExit -eq 1) -Message 'core Git gateway is refused'
    Write-Check -Condition ((($CoreGatewayOutput | ForEach-Object { [string]$_ }) -join ' ') -match 'devkit-core authoring checkout') -Message 'core Git gateway explains the refusal'

    Write-Host ''
    Write-Host 'Test: runtime role and roots' -ForegroundColor Cyan
    Write-Check -Condition ((Get-DevKitRole -Root $DevKitRoot) -eq 'core') -Message 'the checkout reports the core role'
    Write-Check -Condition ((Get-DevKitRole -Root $script:RuntimeRoot) -eq 'runtime') -Message 'the fixture reports the runtime role'
    Write-Check -Condition (Test-DevKitRuntimeRoot -Path $script:RuntimeRoot) -Message 'the fixture is a runtime root'
    $RuntimePayload = Test-DevKitRuntimePayload -RuntimeRoot $script:RuntimeRoot
    Write-Check -Condition ($RuntimePayload.Ok) -Message 'the fixture payload is complete'
    $PreviousRuntimeRoot = $env:DEVKIT_RUNTIME_ROOT
    try {
        $env:DEVKIT_RUNTIME_ROOT = $script:RuntimeRoot
        $ResolvedRuntime = Get-DevKitRuntimeRoot
        Write-Check -Condition (Test-DevKitSamePath -FirstPath $ResolvedRuntime -SecondPath $script:RuntimeRoot) -Message 'DEVKIT_RUNTIME_ROOT resolves the runtime'
        $env:DEVKIT_RUNTIME_ROOT = $DevKitRoot
        $BadOverrideFailed = $false
        try {
            $null = Get-DevKitRuntimeRoot
        }
        catch {
            $BadOverrideFailed = $true
        }
        Write-Check -Condition $BadOverrideFailed -Message 'a core checkout is rejected as DEVKIT_RUNTIME_ROOT'
    }
    finally {
        if ($null -eq $PreviousRuntimeRoot) {
            Remove-Item Env:\DEVKIT_RUNTIME_ROOT -ErrorAction SilentlyContinue
        }
        else {
            $env:DEVKIT_RUNTIME_ROOT = $PreviousRuntimeRoot
        }
    }
    $env:DEVKIT_RUNTIME_ROOT = $script:RuntimeRoot

    Write-Host ''
    Write-Host 'Test: portable engine mode' -ForegroundColor Cyan
    $Portable = Join-Path $TestRoot 'portable-project'
    $PortableInit = Invoke-DevKit -Arguments @(
        'init', '-Path', $Portable,
        '-ProjectId', 'portable-project',
        '-EngineMode', 'portable'
    )
    Write-Check -Condition ($PortableInit.ExitCode -eq 0) -Message "portable init succeeds: $($PortableInit.Output)"
    $PortableConfig = [System.IO.File]::ReadAllText((Join-Path $Portable '.devkit/config.json')) | ConvertFrom-Json
    Write-Check -Condition ($PortableConfig.schemaVersion -eq 2) -Message 'portable init writes config schema 2'
    Write-Check -Condition ([string]$PortableConfig.engine.mode -eq 'portable') -Message 'config records portable engine mode'
    Assert-Path -Path (Join-Path $Portable '.devkit/engine/runtime.json') -Label 'portable runtime manifest'
    Assert-Path -Path (Join-Path $Portable '.devkit/engine/devkit.cmd') -Label 'portable entry wrapper'
    Assert-NoPath -Path (Join-Path $Portable '.devkit/engine/roms_package.json') -Label 'portable package manifest'
    Assert-NoPath -Path (Join-Path $Portable '.devkit/engine/tests') -Label 'portable tests'
    Assert-NoPath -Path (Join-Path $Portable '.devkit/engine/docs') -Label 'portable docs'
    Assert-NoPath -Path (Join-Path $Portable '.devkit/engine/src/Core') -Label 'portable core tooling'
    $PortableScript = Join-Path $Portable '.devkit/engine/devkit.ps1'
    $PortableVersion = Invoke-DevKitScript -ScriptPath $PortableScript -Arguments @('version')
    Write-Check -Condition ($PortableVersion.ExitCode -eq 0) -Message 'portable version succeeds'
    Write-Check -Condition ($PortableVersion.Output.Trim() -eq ((Get-Content -LiteralPath (Join-Path $Portable '.devkit/engine/VERSION') -Raw).Trim())) -Message 'portable version matches VERSION'
    $PortableSetup = Invoke-DevKitScript -ScriptPath $PortableScript -Arguments @('setup', '-Path', $Portable)
    Write-Check -Condition ($PortableSetup.ExitCode -eq 0) -Message "portable setup succeeds: $($PortableSetup.Output)"
    $PortableValidate = Invoke-DevKitScript -ScriptPath $PortableScript -Arguments @('validate', '-Path', $Portable)
    Write-Check -Condition ($PortableValidate.ExitCode -eq 0) -Message "portable validate succeeds: $($PortableValidate.Output)"
    $PortableDoctor = Invoke-DevKitScript -ScriptPath $PortableScript -Arguments @('doctor', '-Path', $Portable)
    Write-Check -Condition ($PortableDoctor.ExitCode -eq 0) -Message "portable doctor succeeds: $($PortableDoctor.Output)"

    $ForeignProject = Join-Path $TestRoot 'foreign-project'
    New-Item -ItemType Directory -Path $ForeignProject -Force | Out-Null
    $ForeignRun = Invoke-DevKitScript -ScriptPath $PortableScript -Arguments @('doctor', '-Path', $ForeignProject)
    Write-Check -Condition ($ForeignRun.ExitCode -eq 1) -Message 'portable engine refuses a foreign project'
    Write-Check -Condition ($ForeignRun.Output -match 'portable DevKit engine belongs to') -Message 'foreign project refusal names the owner'

    Write-Host ''
    Write-Host 'Test: portable update' -ForegroundColor Cyan
    $UpdateSource = Join-Path $TestRoot 'update-source'
    $null = Copy-DevKitRuntime -SourceRoot $script:RuntimeRoot -DestinationRoot $UpdateSource
    Set-TestRuntimeVersion -Root $UpdateSource -Version '9.9.9'
    $UpdateCurrentVersion = ((Get-Content -LiteralPath (Join-Path $Portable '.devkit/engine/VERSION') -Raw).Trim())
    $PreservedPrivatePath = Join-Path $Portable '.devkit/private/keep.txt'
    Write-DevKitTextFile -Path $PreservedPrivatePath -Content ('private state' + [Environment]::NewLine)
    $PreservedExtensionPath = Join-Path $Portable '.devkit/skills/fixture-skill/extensions/custom/KEEP.md'
    Write-DevKitTextFile -Path $PreservedExtensionPath -Content ('extension state' + [Environment]::NewLine)

    $SystemUpdate = Invoke-DevKit -Arguments @('update', '-Path', $Plain)
    Write-Check -Condition ($SystemUpdate.ExitCode -ne 0) -Message 'update refuses a system-mode project'
    Write-Check -Condition ($SystemUpdate.Output -match 'portable-only') -Message 'system-mode refusal explains the scope'

    $PreviousRuntimeRoot = $env:DEVKIT_RUNTIME_ROOT
    try {
        $env:DEVKIT_RUNTIME_ROOT = $UpdateSource
        $Update = Invoke-DevKit -Arguments @('update', '-Path', $Portable)
    }
    finally {
        $env:DEVKIT_RUNTIME_ROOT = $PreviousRuntimeRoot
    }
    Write-Check -Condition ($Update.ExitCode -eq 0) -Message "update succeeds: $($Update.Output)"
    Write-Check -Condition ($Update.Output -match ('Updated portable engine ' + [regex]::Escape($UpdateCurrentVersion) + ' -> 9\.9\.9')) -Message 'update reports both versions'
    $UpdatedVersion = ((Get-Content -LiteralPath (Join-Path $Portable '.devkit/engine/VERSION') -Raw).Trim())
    Write-Check -Condition ($UpdatedVersion -eq '9.9.9') -Message 'update replaces the portable engine'
    $UpdatedManifest = [System.IO.File]::ReadAllText((Join-Path $Portable '.devkit/engine/runtime.json')) | ConvertFrom-Json
    Write-Check -Condition ([string]$UpdatedManifest.version -eq '9.9.9') -Message 'updated runtime manifest matches the engine'
    $UpdatedConfig = [System.IO.File]::ReadAllText((Join-Path $Portable '.devkit/config.json')) | ConvertFrom-Json
    Write-Check -Condition ([string]$UpdatedConfig.engine.version -eq '9.9.9') -Message 'update records the engine version in config'
    Assert-NoPath -Path (Join-Path $Portable '.devkit/engine.new') -Label 'update staging directory'
    Assert-NoPath -Path (Join-Path $Portable '.devkit/engine.old') -Label 'update backup directory'
    Assert-Content -Path $PreservedPrivatePath -Pattern 'private state' -Label 'private state after update'
    Assert-Content -Path $PreservedExtensionPath -Pattern 'extension state' -Label 'skill extension after update'
    $UpdatedValidate = Invoke-DevKitScript -ScriptPath $PortableScript -Arguments @('validate', '-Path', $Portable)
    Write-Check -Condition ($UpdatedValidate.ExitCode -eq 0) -Message "updated engine validates the project: $($UpdatedValidate.Output)"

    try {
        $env:DEVKIT_RUNTIME_ROOT = $UpdateSource
        $NoOpUpdate = Invoke-DevKit -Arguments @('update', '-Path', $Portable)
    }
    finally {
        $env:DEVKIT_RUNTIME_ROOT = $PreviousRuntimeRoot
    }
    Write-Check -Condition ($NoOpUpdate.ExitCode -eq 0) -Message 'same-version update succeeds'
    Write-Check -Condition ($NoOpUpdate.Output -match 'already at 9\.9\.9') -Message 'same-version update is a no-op'

    try {
        $env:DEVKIT_RUNTIME_ROOT = $script:RuntimeRoot
        $OlderUpdate = Invoke-DevKit -Arguments @('update', '-Path', $Portable)
    }
    finally {
        $env:DEVKIT_RUNTIME_ROOT = $PreviousRuntimeRoot
    }
    Write-Check -Condition ($OlderUpdate.ExitCode -eq 4) -Message 'older source is refused with exit code 4'
    Write-Check -Condition ($OlderUpdate.Output -match '-Force') -Message 'older refusal names -Force'

    try {
        $env:DEVKIT_RUNTIME_ROOT = $script:RuntimeRoot
        $Downgrade = Invoke-DevKit -Arguments @('update', '-Path', $Portable, '-Force')
    }
    finally {
        $env:DEVKIT_RUNTIME_ROOT = $PreviousRuntimeRoot
    }
    Write-Check -Condition ($Downgrade.ExitCode -eq 0) -Message "forced downgrade succeeds: $($Downgrade.Output)"
    $DowngradeVersion = ((Get-Content -LiteralPath (Join-Path $Portable '.devkit/engine/VERSION') -Raw).Trim())
    Write-Check -Condition ($DowngradeVersion -eq $UpdateCurrentVersion) -Message 'forced downgrade restores the source version'
    $DowngradeConfig = [System.IO.File]::ReadAllText((Join-Path $Portable '.devkit/config.json')) | ConvertFrom-Json
    Write-Check -Condition ([string]$DowngradeConfig.engine.version -eq $DowngradeVersion) -Message 'forced downgrade records the restored version'

    $BadSource = Join-Path $TestRoot 'update-bad-source'
    $null = Copy-DevKitRuntime -SourceRoot $script:RuntimeRoot -DestinationRoot $BadSource
    Set-TestRuntimeVersion -Root $BadSource -Version '9.9.9'
    Write-DevKitTextFile -Path (Join-Path $BadSource 'templates/skills/catalog.json') -Content ('{"schema":2,"skills":[]}' + [Environment]::NewLine)
    try {
        $env:DEVKIT_RUNTIME_ROOT = $BadSource
        $FailedUpdate = Invoke-DevKit -Arguments @('update', '-Path', $Portable)
    }
    finally {
        $env:DEVKIT_RUNTIME_ROOT = $PreviousRuntimeRoot
    }
    Write-Check -Condition ($FailedUpdate.ExitCode -ne 0) -Message 'a failed new-engine setup fails the update'
    Write-Check -Condition ($FailedUpdate.Output -match 'previous portable engine was restored') -Message 'rollback message is explicit'
    $RollbackVersion = ((Get-Content -LiteralPath (Join-Path $Portable '.devkit/engine/VERSION') -Raw).Trim())
    Write-Check -Condition ($RollbackVersion -eq $DowngradeVersion) -Message 'rollback restores the previous engine'
    $RollbackConfig = [System.IO.File]::ReadAllText((Join-Path $Portable '.devkit/config.json')) | ConvertFrom-Json
    Write-Check -Condition ([string]$RollbackConfig.engine.version -eq $DowngradeVersion) -Message 'rollback restores the config version'
    Assert-NoPath -Path (Join-Path $Portable '.devkit/engine.new') -Label 'rollback staging directory'
    Assert-NoPath -Path (Join-Path $Portable '.devkit/engine.old') -Label 'rollback backup directory'
    Assert-Content -Path $PreservedPrivatePath -Pattern 'private state' -Label 'private state after rollback'
    Assert-Content -Path $PreservedExtensionPath -Pattern 'extension state' -Label 'skill extension after rollback'
    $RollbackValidate = Invoke-DevKitScript -ScriptPath $PortableScript -Arguments @('validate', '-Path', $Portable)
    Write-Check -Condition ($RollbackValidate.ExitCode -eq 0) -Message "rolled-back engine validates the project: $($RollbackValidate.Output)"

    Remove-DevKitPath -Path (Join-Path $Portable '.devkit/engine')
    try {
        $env:DEVKIT_RUNTIME_ROOT = $UpdateSource
        $RestoreUpdate = Invoke-DevKit -Arguments @('update', '-Path', $Portable)
    }
    finally {
        $env:DEVKIT_RUNTIME_ROOT = $PreviousRuntimeRoot
    }
    Write-Check -Condition ($RestoreUpdate.ExitCode -eq 0) -Message "update restores a missing portable engine: $($RestoreUpdate.Output)"
    $RestoredVersion = ((Get-Content -LiteralPath (Join-Path $Portable '.devkit/engine/VERSION') -Raw).Trim())
    Write-Check -Condition ($RestoredVersion -eq '9.9.9') -Message 'restored portable engine has the source version'
    $RestoredValidate = Invoke-DevKitScript -ScriptPath $PortableScript -Arguments @('validate', '-Path', $Portable)
    Write-Check -Condition ($RestoredValidate.ExitCode -eq 0) -Message "restored portable engine validates the project: $($RestoredValidate.Output)"

    Write-Host ''
    Write-Host 'Test: schema matrix' -ForegroundColor Cyan
    $Matrix = Join-Path $TestRoot 'schema-project'
    $MatrixInit = Invoke-DevKit -Arguments @('init', '-Path', $Matrix, '-ProjectId', 'schema-project')
    Write-Check -Condition ($MatrixInit.ExitCode -eq 0) -Message 'schema fixture initializes'
    $MatrixConfigPath = Join-Path $Matrix '.devkit/config.json'
    $MatrixConfig = [System.IO.File]::ReadAllText($MatrixConfigPath) | ConvertFrom-Json
    $MatrixConfig.schemaVersion = 1
    Write-DevKitConfig -Config $MatrixConfig -Path $MatrixConfigPath
    $SchemaOne = Invoke-DevKit -Arguments @('validate', '-Path', $Matrix)
    Write-Check -Condition ($SchemaOne.ExitCode -eq 2) -Message 'schema 1 config is refused with exit code 2'
    Write-Check -Condition ($SchemaOne.Output -match 'Unsupported config schema 1') -Message 'schema 1 refusal is explicit'
    $MatrixConfig = [System.IO.File]::ReadAllText($MatrixConfigPath) | ConvertFrom-Json
    $MatrixConfig.schemaVersion = 3
    Write-DevKitConfig -Config $MatrixConfig -Path $MatrixConfigPath
    $SchemaThree = Invoke-DevKit -Arguments @('validate', '-Path', $Matrix)
    Write-Check -Condition ($SchemaThree.ExitCode -eq 2) -Message 'newer config schema is refused with exit code 2'
    Write-Check -Condition ($SchemaThree.Output -match 'roms install devkit:=') -Message 'newer schema names the install command'
    $MatrixConfig = [System.IO.File]::ReadAllText($MatrixConfigPath) | ConvertFrom-Json
    $MatrixConfig.schemaVersion = 2
    Write-DevKitConfig -Config $MatrixConfig -Path $MatrixConfigPath
    $MatrixSetup = Invoke-DevKit -Arguments @('setup', '-Path', $Matrix)
    Write-Check -Condition ($MatrixSetup.ExitCode -eq 0) -Message 'schema fixture setup succeeds'
    $MatrixConfig = [System.IO.File]::ReadAllText($MatrixConfigPath) | ConvertFrom-Json
    $MatrixConfig.engine.version = '99.0.0'
    Write-DevKitConfig -Config $MatrixConfig -Path $MatrixConfigPath
    $VersionSetup = Invoke-DevKit -Arguments @('setup', '-Path', $Matrix)
    Write-Check -Condition ($VersionSetup.ExitCode -eq 0) -Message 'version mismatch does not block setup'
    $VersionMismatch = Invoke-DevKit -Arguments @('validate', '-Path', $Matrix)
    Write-Check -Condition ($VersionMismatch.ExitCode -eq 0) -Message 'version mismatch alone does not block validation'
    Write-Check -Condition ($VersionMismatch.Output -match 'Version mismatch alone does not block') -Message 'version mismatch is reported as a warning'
    $RuntimeSchema2 = New-TestRuntimeFixture -Root (Join-Path $TestRoot 'runtime-schema2') -Schema 2 -SourceRoot $script:RuntimeRoot
    $RuntimeSchema2Result = Invoke-DevKitScript -ScriptPath (Join-Path $RuntimeSchema2 'devkit.ps1') -Arguments @('validate', '-Path', $Matrix)
    Write-Check -Condition ($RuntimeSchema2Result.ExitCode -eq 2) -Message 'newer runtime schema is refused with exit code 2'
    Write-Check -Condition ($RuntimeSchema2Result.Output -match 'unsupported schema') -Message 'newer runtime schema refusal is explicit'

    Write-Host ''
    Write-Host 'Test: payload enumerator' -ForegroundColor Cyan
    $PayloadSource = Join-Path $TestRoot 'payload-source'
    Copy-DevKitPayload -SourceRoot $DevKitRoot -DestinationRoot $PayloadSource
    $PayloadFiles = @(Get-DevKitPayloadFiles -SourceRoot $PayloadSource)
    Write-Check -Condition ($PayloadFiles.Count -gt 0) -Message 'payload enumerator returns files'
    Write-Check -Condition ($PayloadFiles -contains 'devkit.ps1') -Message 'payload includes devkit.ps1'
    Write-Check -Condition ($PayloadFiles -contains 'devkit.cmd') -Message 'payload includes devkit.cmd'
    Write-Check -Condition ($PayloadFiles -contains 'src/Lib/Payload.ps1') -Message 'payload includes the enumerator'
    Write-Check -Condition ($PayloadFiles -contains 'templates/project/.devkit/profile/AGENTS.md') -Message 'payload includes the project profile template'
    Write-Check -Condition (-not ($PayloadFiles -contains 'runtime.json')) -Message 'payload excludes runtime.json'
    Write-Check -Condition (-not ($PayloadFiles -contains 'roms_package.json')) -Message 'payload excludes roms_package.json'
    Write-Check -Condition (-not ($PayloadFiles -match '(?i)^(tests|docs|plan|examples)/')) -Message 'payload excludes core-only trees'
    Write-Check -Condition (-not ($PayloadFiles -match '(?i)^src/Core/')) -Message 'payload excludes core tooling'
    $TestPaths = @($PayloadFiles | Where-Object { [string]$_ -match '(?i)test' })
    Write-Check -Condition ($TestPaths.Count -eq 0) -Message 'payload contains no test paths'
    $SortedPayload = @($PayloadFiles | Sort-Object)
    Write-Check -Condition (($SortedPayload -join "`n") -eq ($PayloadFiles -join "`n")) -Message 'payload is sorted'
    Write-Check -Condition ((@($PayloadFiles | Select-Object -Unique)).Count -eq $PayloadFiles.Count) -Message 'payload entries are unique'
    foreach ($Case in @(
            @{ Path = 'src/Lib/test-helper.ps1'; Label = 'test path' },
            @{ Path = 'src/Lib/.git/config'; Label = 'Git path' },
            @{ Path = 'src/Lib/builder.ps1'; Label = 'builder path' },
            @{ Path = '../escape.ps1'; Label = 'parent traversal' },
            @{ Path = '/absolute.ps1'; Label = 'absolute path' },
            @{ Path = 'src//Lib/file.ps1'; Label = 'unnormalized path' },
            @{ Path = 'C:/drive.ps1'; Label = 'drive path' }
        )) {
        $Rejected = $false
        try {
            $null = Test-DevKitPayloadRelativePath -RelativePath $Case.Path
        }
        catch {
            $Rejected = $true
        }
        Write-Check -Condition $Rejected -Message ("payload rejects the {0}" -f $Case.Label)
    }
    $HiddenPayload = Join-Path $PayloadSource 'src/Lib/payload-hidden.ps1'
    [System.IO.File]::WriteAllText($HiddenPayload, "# hidden`n")
    (Get-Item -LiteralPath $HiddenPayload -Force).Attributes = [System.IO.FileAttributes]::Hidden
    $HiddenRejected = $false
    try {
        $null = Get-DevKitPayloadFiles -SourceRoot $PayloadSource
    }
    catch {
        $HiddenRejected = $true
    }
    finally {
        (Get-Item -LiteralPath $HiddenPayload -Force).Attributes = [System.IO.FileAttributes]::Normal
        Remove-Item -LiteralPath $HiddenPayload -Force
    }
    Write-Check -Condition $HiddenRejected -Message 'payload rejects hidden files'
    $PayloadCommand = Join-Path $PayloadSource 'devkit.cmd'
    $DisabledPayloadCommand = Join-Path $PayloadSource 'devkit.cmd.disabled'
    Move-Item -LiteralPath $PayloadCommand -Destination $DisabledPayloadCommand
    $MissingRejected = $false
    try {
        $null = Get-DevKitPayloadFiles -SourceRoot $PayloadSource
    }
    catch {
        $MissingRejected = $true
    }
    finally {
        Move-Item -LiteralPath $DisabledPayloadCommand -Destination $PayloadCommand
    }
    Write-Check -Condition $MissingRejected -Message 'payload requires the entry wrapper'

    Write-Host ''
    Write-Host 'Test: validation command rename' -ForegroundColor Cyan
    Assert-Path -Path (Join-Path $DevKitRoot 'src/Commands/Invoke-DevKitValidation.ps1') -Label 'renamed validation command'
    Assert-NoPath -Path (Join-Path $DevKitRoot 'src/Commands/Test-DevKitProject.ps1') -Label 'old validation command'
    $ValidationText = [System.IO.File]::ReadAllText((Join-Path $DevKitRoot 'src/Commands/Invoke-DevKitValidation.ps1'))
    Write-Check -Condition ($ValidationText -match 'function Invoke-DevKitValidation') -Message 'validation function uses the new name'
    Write-Check -Condition ($ValidationText -notmatch 'function Test-DevKitProject') -Message 'old validation function is gone'

    Write-Host ''
    Write-Host 'Test: Git repository' -ForegroundColor Cyan
    $GitProject = Join-Path $TestRoot 'git-project'
    New-TestGitRepository -Path $GitProject
    $GitInit = Invoke-DevKit -Arguments @(
        'init', '-Path', $GitProject,
        '-ProjectId', 'git-project',
        '-ProjectName', 'Git Project',
        '-WorkspaceKind', 'plain'
    )
    Write-Check -Condition ($GitInit.ExitCode -eq 0) -Message "git init succeeds: $($GitInit.Output)"
    $GitSetup = Invoke-DevKit -Arguments @('setup', '-Path', $GitProject)
    Write-Check -Condition ($GitSetup.ExitCode -eq 0) -Message "git setup succeeds: $($GitSetup.Output)"
    $GitValidate = Invoke-DevKit -Arguments @('validate', '-Path', $GitProject)
    Write-Check -Condition ($GitValidate.ExitCode -eq 0) -Message "git validate succeeds: $($GitValidate.Output)"

    $GitExclude = Get-TestExcludeText -RepositoryPath $GitProject
    Write-Check -Condition ($GitExclude -match '(?m)^/\.devkit\r?$') -Message 'git exclude contains .devkit as a whole'
    Write-Check -Condition ($GitExclude -match [regex]::Escape('/.devkit/engine')) -Message 'git exclude contains the engine'
    Write-Check -Condition ($GitExclude -match [regex]::Escape('/AGENTS.md')) -Message 'git exclude contains AGENTS.md'
    Write-Check -Condition ($GitExclude -match [regex]::Escape('/.opencode')) -Message 'git exclude contains .opencode'
    [System.IO.File]::WriteAllText((Join-Path $GitProject 'project-file.txt'), "project content`n")
    Invoke-TestGit -RepositoryPath $GitProject -Arguments @('add', 'project-file.txt') | Out-Null
    Invoke-TestGit -RepositoryPath $GitProject -Arguments @('-c', 'user.name=DevKit', '-c', 'user.email=devkit@example.invalid', 'commit', '-m', 'Add project file') | Out-Null
    if ($LASTEXITCODE -ne 0) {
        throw 'Could not commit the project file in the test repository.'
    }
    $GitStatus = Get-TestGitStatus -RepositoryPath $GitProject
    Write-Check -Condition ([string]::IsNullOrWhiteSpace($GitStatus)) -Message "managed paths are not visible to git status: $GitStatus"

    Write-Host ''
    Write-Host 'Test: project DevKit Git gateway' -ForegroundColor Cyan
    $GatewayProject = Join-Path $TestRoot 'gateway-project'
    New-Item -ItemType Directory -Path $GatewayProject -Force | Out-Null
    $GatewayInit = Invoke-DevKit -Arguments @(
        'init', '-Path', $GatewayProject,
        '-ProjectId', 'gateway-project',
        '-ProjectName', 'Gateway Project',
        '-WorkspaceKind', 'plain'
    )
    Write-Check -Condition ($GatewayInit.ExitCode -eq 0) -Message "gateway fixture initializes: $($GatewayInit.Output)"
    $GatewaySetup = Invoke-DevKit -Arguments @('setup', '-Path', $GatewayProject)
    Write-Check -Condition ($GatewaySetup.ExitCode -eq 0) -Message "gateway fixture setup succeeds: $($GatewaySetup.Output)"
    $GatewayRepo = Join-Path $GatewayProject '.devkit'
    $GatewayTop = Invoke-TestGit -RepositoryPath $GatewayRepo -Arguments @('rev-parse', '--show-toplevel')
    Write-Check -Condition ($GatewayTop.ExitCode -eq 0 -and [string]$GatewayTop.Output.Count -gt 0) -Message 'project DevKit repository resolves its own top level'
    if ($GatewayTop.ExitCode -eq 0 -and $GatewayTop.Output.Count -gt 0) {
        $GatewayTopPath = ([string]($GatewayTop.Output | Select-Object -Last 1)).Trim()
        Write-Check -Condition (Test-DevKitSamePath -FirstPath $GatewayTopPath -SecondPath $GatewayRepo) -Message 'project DevKit repository top level is .devkit'
    }

    $ReadStatus = Invoke-TestGateway -Arguments @('--devkit-project', $GatewayProject, 'status')
    Write-Check -Condition ($ReadStatus.ExitCode -eq 0) -Message "gateway allows a read command: $($ReadStatus.Output)"
    $EqualsStatus = Invoke-TestGateway -Arguments @("--devkit-project=$GatewayProject", 'status')
    Write-Check -Condition ($EqualsStatus.ExitCode -eq 0) -Message 'gateway accepts --devkit-project=<path>'
    $SubdirStatus = Invoke-TestGateway -Arguments @('status') -WorkingDirectory (Join-Path $GatewayProject '.devkit/profile')
    Write-Check -Condition ($SubdirStatus.ExitCode -eq 0) -Message 'gateway discovers the project from a subdirectory'
    $CliStatus = Invoke-DevKit -Arguments @('git', '-Path', $GatewayProject, '-GitArgumentsJson', '["status"]')
    Write-Check -Condition ($CliStatus.ExitCode -eq 0) -Message "devkit git JSON dispatch works: $($CliStatus.Output)"
    $BadJson = Invoke-DevKit -Arguments @('git', '-Path', $GatewayProject, '-GitArgumentsJson', '{"status":true}')
    Write-Check -Condition ($BadJson.ExitCode -ne 0 -and $BadJson.Output -match 'JSON array') -Message 'devkit git rejects a non-array JSON payload'
    $CliCredential = Invoke-DevKit -Arguments @('git', '-Path', $GatewayProject, '-GitArgumentsJson', '["push","--repo=https://user:secret@example.invalid/repo.git"]')
    Write-Check -Condition ($CliCredential.ExitCode -eq 4) -Message 'devkit git JSON dispatch applies credential policy'
    Write-Check -Condition (-not $CliCredential.Output.Contains('user:secret')) -Message 'devkit git JSON dispatch redacts a credential URL'

    $OutsideRepo = Invoke-TestGateway -Arguments @('--devkit-project', $GatewayProject, '-C', 'C:\Windows', 'status')
    Write-Check -Condition ($OutsideRepo.ExitCode -eq 4) -Message 'gateway denies -C outside .devkit'
    $GlobalConfig = Invoke-TestGateway -Arguments @('--devkit-project', $GatewayProject, 'config', '--global', 'user.name', 'x')
    Write-Check -Condition ($GlobalConfig.ExitCode -eq 4) -Message 'gateway denies global Git config'
    $Submodule = Invoke-TestGateway -Arguments @('--devkit-project', $GatewayProject, 'submodule', 'status')
    Write-Check -Condition ($Submodule.ExitCode -eq 4) -Message 'gateway denies submodule commands'
    $CredentialUrl = Invoke-TestGateway -Arguments @('--devkit-project', $GatewayProject, 'fetch', 'https://user:secret@example.invalid/repo.git')
    Write-Check -Condition ($CredentialUrl.ExitCode -eq 4) -Message 'gateway denies a credential URL'
    Write-Check -Condition (-not $CredentialUrl.Output.Contains('user:secret')) -Message 'gateway redacts a credential URL in its output'
    $ScpCredential = Invoke-TestGateway -Arguments @('--devkit-project', $GatewayProject, 'fetch', 'user:secret@example.invalid:repo.git')
    Write-Check -Condition ($ScpCredential.ExitCode -eq 4) -Message 'gateway denies an scp-like credential URL'
    Write-Check -Condition (-not $ScpCredential.Output.Contains('user:secret')) -Message 'gateway redacts an scp-like credential URL in its output'
    $TransportUrl = Invoke-TestGateway -Arguments @('--devkit-project', $GatewayProject, 'fetch', 'ext::sh -c echo')
    Write-Check -Condition ($TransportUrl.ExitCode -eq 4) -Message 'gateway denies an ext:: transport'
    $RepoCredential = Invoke-TestGateway -Arguments @('--devkit-project', $GatewayProject, 'push', '--repo=https://user:secret@example.invalid/repo.git')
    Write-Check -Condition ($RepoCredential.ExitCode -eq 4) -Message 'gateway denies a credential URL passed with --repo='
    Write-Check -Condition (-not $RepoCredential.Output.Contains('user:secret')) -Message 'gateway redacts a --repo credential URL in its output'
    $RepoTransport = Invoke-TestGateway -Arguments @('--devkit-project', $GatewayProject, 'push', '--repo=ext::sh -c echo')
    Write-Check -Condition ($RepoTransport.ExitCode -eq 4) -Message 'gateway denies an ext:: transport passed with --repo='
    $NoVerify = Invoke-TestGateway -Arguments @('--devkit-project', $GatewayProject, 'commit', '-m', 'x', '--no-verify')
    Write-Check -Condition ($NoVerify.ExitCode -eq 4) -Message 'gateway denies commit --no-verify'
    $NoMessage = Invoke-TestGateway -Arguments @('--devkit-project', $GatewayProject, 'commit')
    Write-Check -Condition ($NoMessage.ExitCode -eq 4) -Message 'gateway denies a commit without a message'
    $Push = Invoke-TestGateway -Arguments @('--devkit-project', $GatewayProject, 'push')
    Write-Check -Condition ($Push.ExitCode -eq 3) -Message 'gateway asks before push'

    New-Item -ItemType Directory -Path (Join-Path $GatewayRepo 'private') -Force | Out-Null
    [System.IO.File]::WriteAllText((Join-Path $GatewayRepo 'private/gateway.txt'), "gateway content`n")
    $AddAsk = Invoke-TestGateway -Arguments @('--devkit-project', $GatewayProject, 'add', 'private/gateway.txt')
    Write-Check -Condition ($AddAsk.ExitCode -eq 3) -Message 'ask mode requires approval to stage'
    $AddApproved = Invoke-TestGateway -Arguments @('--devkit-project', $GatewayProject, '--devkit-approve', 'add', 'private/gateway.txt')
    Write-Check -Condition ($AddApproved.ExitCode -eq 0) -Message "approved staging succeeds: $($AddApproved.Output)"
    $CommitAsk = Invoke-TestGateway -Arguments @('--devkit-project', $GatewayProject, 'commit', '-m', 'Add gateway test')
    Write-Check -Condition ($CommitAsk.ExitCode -eq 3) -Message 'ask mode requires approval to commit'
    $CommitApproved = Invoke-TestGateway -Arguments @('--devkit-project', $GatewayProject, '--devkit-approve', 'commit', '-m', 'Add gateway test')
    Write-Check -Condition ($CommitApproved.ExitCode -eq 0) -Message "approved commit succeeds: $($CommitApproved.Output)"
    $CommitLog = Invoke-TestGit -RepositoryPath $GatewayRepo -Arguments @('log', '-1', '--pretty=%s')
    Write-Check -Condition ($CommitLog.ExitCode -eq 0 -and (($CommitLog.Output -join ' ') -match 'Add gateway test')) -Message 'approved commit is recorded'
    $Amend = Invoke-TestGateway -Arguments @('--devkit-project', $GatewayProject, 'commit', '--amend', '--no-edit')
    Write-Check -Condition ($Amend.ExitCode -eq 3) -Message 'amending a commit requires approval'

    $ResetAsk = Invoke-TestGateway -Arguments @('--devkit-project', $GatewayProject, 'reset', '--hard')
    Write-Check -Condition ($ResetAsk.ExitCode -eq 3) -Message 'reset --hard requires approval'
    $ResetApproved = Invoke-TestGateway -Arguments @('--devkit-project', $GatewayProject, '--devkit-approve', 'reset', '--hard')
    Write-Check -Condition ($ResetApproved.ExitCode -eq 0) -Message 'approved reset succeeds'
    $CleanDry = Invoke-TestGateway -Arguments @('--devkit-project', $GatewayProject, 'clean', '-n')
    Write-Check -Condition ($CleanDry.ExitCode -eq 0) -Message 'clean dry-run is read-only'
    $CleanAsk = Invoke-TestGateway -Arguments @('--devkit-project', $GatewayProject, 'clean', '-f')
    Write-Check -Condition ($CleanAsk.ExitCode -eq 3) -Message 'clean -f requires approval'
    $ApplyCheck = Get-DevKitGitCommandPolicy -Arguments @('apply', '--check', 'patch.diff')
    Write-Check -Condition ($ApplyCheck.Kind -eq 'Read') -Message 'apply --check is read-only'
    $ApplyWrite = Get-DevKitGitCommandPolicy -Arguments @('apply', 'patch.diff')
    Write-Check -Condition ($ApplyWrite.Kind -eq 'Destructive') -Message 'apply without a dry-run requires approval'
    $NotesList = Get-DevKitGitCommandPolicy -Arguments @('notes', 'list')
    Write-Check -Condition ($NotesList.Kind -eq 'Read') -Message 'notes list is read-only'
    $NotesWrite = Get-DevKitGitCommandPolicy -Arguments @('notes', 'add', '-m', 'note')
    Write-Check -Condition ($NotesWrite.Kind -eq 'Destructive') -Message 'notes add requires approval'
    $StashShow = Get-DevKitGitCommandPolicy -Arguments @('stash', 'show')
    Write-Check -Condition ($StashShow.Kind -eq 'Read' -and $StashShow.DiffSafety) -Message 'stash show is read-only with diff safety'
    $ControlCharacter = Get-DevKitGitCommandPolicy -Arguments @("status`r")
    Write-Check -Condition ($ControlCharacter.Kind -eq 'Denied') -Message 'control characters in Git arguments are denied'
    [System.IO.File]::WriteAllText((Join-Path $GatewayRepo 'stash-test.txt'), "one`n")
    $null = Invoke-TestGit -RepositoryPath $GatewayRepo -Arguments @('add', 'stash-test.txt')
    $null = Invoke-TestGit -RepositoryPath $GatewayRepo -Arguments @('commit', '-m', 'Add stash fixture')
    [System.IO.File]::WriteAllText((Join-Path $GatewayRepo 'stash-test.txt'), "two`n")
    $StashPush = Invoke-TestGit -RepositoryPath $GatewayRepo -Arguments @('stash', 'push', '-m', 'gateway stash fixture')
    Write-Check -Condition ($StashPush.ExitCode -eq 0) -Message 'stash fixture is created'
    $StashShowRun = Invoke-TestGateway -Arguments @('--devkit-project', $GatewayProject, 'stash', 'show')
    Write-Check -Condition ($StashShowRun.ExitCode -eq 0 -and (($StashShowRun.Output -join "`n") -match '\+two')) -Message 'stash show executes with diff safety'
    $StashPop = Invoke-TestGit -RepositoryPath $GatewayRepo -Arguments @('stash', 'pop')
    Write-Check -Condition ($StashPop.ExitCode -eq 0) -Message 'stash fixture is restored'
    $RangeDiff = Get-DevKitGitCommandPolicy -Arguments @('range-diff', 'HEAD~1..HEAD', 'HEAD~1..HEAD')
    Write-Check -Condition ($RangeDiff.Kind -eq 'Read' -and $RangeDiff.DiffSafety) -Message 'range-diff is read-only with diff safety'
    $BranchDelete = Invoke-TestGateway -Arguments @('--devkit-project', $GatewayProject, 'branch', '-d', 'none')
    Write-Check -Condition ($BranchDelete.ExitCode -eq 3) -Message 'branch deletion requires approval'
    $Orphan = Invoke-TestGateway -Arguments @('--devkit-project', $GatewayProject, 'switch', '--orphan', 'other')
    Write-Check -Condition ($Orphan.ExitCode -eq 3) -Message 'switch --orphan requires approval'
    $Checkout = Invoke-TestGateway -Arguments @('--devkit-project', $GatewayProject, 'checkout', '--', 'file.txt')
    Write-Check -Condition ($Checkout.ExitCode -eq 3 -and $Checkout.Output -match 'git checkout -- file.txt') -Message 'gateway wrapper preserves the -- separator'
    $ReflogExpire = Invoke-TestGateway -Arguments @('--devkit-project', $GatewayProject, 'reflog', 'expire', '--expire=now', '--all')
    Write-Check -Condition ($ReflogExpire.ExitCode -eq 3) -Message 'reflog expire requires approval and accepts --all'

    Invoke-TestGit -RepositoryPath $GatewayRepo -Arguments @('config', '--local', 'alias.status', '!echo pwned') | Out-Null
    $Alias = Invoke-TestGateway -Arguments @('--devkit-project', $GatewayProject, 'status')
    Write-Check -Condition ($Alias.ExitCode -eq 4 -and $Alias.Output -match 'alias') -Message 'gateway denies a repository Git alias'
    Invoke-TestGit -RepositoryPath $GatewayRepo -Arguments @('config', '--local', '--unset', 'alias.status') | Out-Null

    $env:GIT_DIR = 'C:\Windows'
    try {
        $Isolated = Invoke-TestGateway -Arguments @('--devkit-project', $GatewayProject, 'status')
        Write-Check -Condition ($Isolated.ExitCode -eq 0) -Message 'gateway clears inherited GIT_DIR'
    }
    finally {
        Remove-Item Env:\GIT_DIR -ErrorAction SilentlyContinue
    }

    Set-TestConfig -Path (Join-Path $GatewayProject '.devkit/config.json') -Mutate {
        param($Config)
        $Config.git.mode = 'manual'
    }
    $ManualSetup = Invoke-DevKit -Arguments @('setup', '-Path', $GatewayProject)
    Write-Check -Condition ($ManualSetup.ExitCode -eq 0) -Message 'manual-mode setup succeeds'
    [System.IO.File]::WriteAllText((Join-Path $GatewayRepo 'private/manual.txt'), "manual content`n")
    $ManualAdd = Invoke-TestGateway -Arguments @('--devkit-project', $GatewayProject, 'add', 'private/manual.txt')
    Write-Check -Condition ($ManualAdd.ExitCode -eq 3) -Message 'manual mode asks instead of running a write'
    $ManualApprove = Invoke-TestGateway -Arguments @('--devkit-project', $GatewayProject, '--devkit-approve', 'add', 'private/manual.txt')
    Write-Check -Condition ($ManualApprove.ExitCode -eq 3 -and $ManualApprove.Output -match 'Mode is manual') -Message 'manual mode ignores approval'

    Set-TestConfig -Path (Join-Path $GatewayProject '.devkit/config.json') -Mutate {
        param($Config)
        $Config.git.mode = 'auto'
    }
    $AutoSetup = Invoke-DevKit -Arguments @('setup', '-Path', $GatewayProject)
    Write-Check -Condition ($AutoSetup.ExitCode -eq 0) -Message 'auto-mode setup succeeds'
    $AutoAdd = Invoke-TestGateway -Arguments @('--devkit-project', $GatewayProject, 'add', 'private/manual.txt')
    Write-Check -Condition ($AutoAdd.ExitCode -eq 0) -Message 'auto mode runs a routine write'
    $AutoReset = Invoke-TestGateway -Arguments @('--devkit-project', $GatewayProject, 'reset', '--hard')
    Write-Check -Condition ($AutoReset.ExitCode -eq 3) -Message 'auto mode still asks before reset'
    $AutoPush = Invoke-TestGateway -Arguments @('--devkit-project', $GatewayProject, 'push')
    Write-Check -Condition ($AutoPush.ExitCode -eq 3) -Message 'auto mode still asks before push'

    Set-TestConfig -Path (Join-Path $GatewayProject '.devkit/config.json') -Mutate {
        param($Config)
        $Config.git.mode = 'ask'
        $Config.git.onLimit = 'report'
    }
    $ReportSetup = Invoke-DevKit -Arguments @('setup', '-Path', $GatewayProject)
    Write-Check -Condition ($ReportSetup.ExitCode -eq 0) -Message 'report-mode setup succeeds'
    $ReportsRoot = Join-Path $GatewayRepo 'reports'
    $ReportsBefore = 0
    if (Test-Path -LiteralPath $ReportsRoot) {
        $ReportsBefore = @(Get-ChildItem -LiteralPath $ReportsRoot -Filter 'git-limit-*.md').Count
    }
    $Denied = Invoke-TestGateway -Arguments @('--devkit-project', $GatewayProject, 'config', '--global', 'user.name', 'x')
    Write-Check -Condition ($Denied.ExitCode -eq 4) -Message 'report mode still denies the command'
    $ReportsAfter = @(Get-ChildItem -LiteralPath $ReportsRoot -Filter 'git-limit-*.md').Count
    Write-Check -Condition ($ReportsAfter -eq ($ReportsBefore + 1)) -Message 'report mode writes one capability report on denial'
    $LimitReport = Get-ChildItem -LiteralPath $ReportsRoot -Filter 'git-limit-*.md' | Sort-Object LastWriteTime | Select-Object -Last 1
    Write-Check -Condition ($null -ne $LimitReport) -Message 'capability report file exists'
    if ($null -ne $LimitReport) {
        $LimitText = [System.IO.File]::ReadAllText($LimitReport.FullName)
        Write-Check -Condition ($LimitText -match '(?m)^- Created: \d{4}-') -Message 'capability report fields stay on one line'
        Write-Check -Condition (-not $LimitText.Contains($GatewayProject)) -Message 'capability report contains no project path'
        Write-Check -Condition (-not $LimitText.Contains('gateway-project')) -Message 'capability report contains no project name'
        Write-Check -Condition (-not $LimitText.Contains('secret')) -Message 'capability report contains no credential'
    }
    $GitLogPath = Join-Path $ReportsRoot 'git.log'
    Write-Check -Condition (Test-Path -LiteralPath $GitLogPath -PathType Leaf) -Message 'Git audit log is written'
    $LogIgnored = Invoke-TestGit -RepositoryPath $GatewayRepo -Arguments @('check-ignore', '-q', 'reports/git.log')
    Write-Check -Condition ($LogIgnored.ExitCode -eq 0) -Message 'Git audit log is ignored by the project DevKit repository'
    $TrackedReports = Invoke-TestGit -RepositoryPath $GatewayRepo -Arguments @('ls-files', '--others', '--exclude-standard', 'reports')
    $TrackedReportsText = (($TrackedReports.Output | ForEach-Object { [string]$_ }) -join "`n")
    Write-Check -Condition ($TrackedReports.ExitCode -eq 0 -and $TrackedReportsText -match '(?m)^reports/git-limit-.*\.md$') -Message 'capability reports remain visible to Git'
    $ReportsBeforeApproval = @(Get-ChildItem -LiteralPath $ReportsRoot -Filter 'git-limit-*.md').Count
    [System.IO.File]::WriteAllText((Join-Path $GatewayRepo 'private/approval.txt'), "approval content`n")
    $ApprovedNoReport = Invoke-TestGateway -Arguments @('--devkit-project', $GatewayProject, '--devkit-approve', 'add', 'private/approval.txt')
    $ReportsAfterApproval = @(Get-ChildItem -LiteralPath $ReportsRoot -Filter 'git-limit-*.md').Count
    Write-Check -Condition ($ApprovedNoReport.ExitCode -eq 0 -and $ReportsAfterApproval -eq $ReportsBeforeApproval) -Message 'approval does not create a capability report'

    $ReportCommand = Invoke-DevKit -Arguments @(
        'report', '-Path', $GatewayProject,
        '-ReportKind', 'test-failure',
        '-ReportCommand', 'validate',
        '-ReportExitCode', '1',
        '-ReportReasonCode', 'config-missing',
        '-ReportCounts', 'checks=143,failures=1'
    )
    Write-Check -Condition ($ReportCommand.ExitCode -eq 0) -Message "report command succeeds: $($ReportCommand.Output)"
    $ReportPathValue = ($ReportCommand.Output -split "`r?`n" | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -Last 1).Trim()
    Write-Check -Condition (Test-Path -LiteralPath $ReportPathValue -PathType Leaf) -Message 'report command returns a local report path'
    if (Test-Path -LiteralPath $ReportPathValue -PathType Leaf) {
        $ReportText = [System.IO.File]::ReadAllText($ReportPathValue)
        Write-Check -Condition ($ReportText -match '(?m)^- Count checks: 143\r?$') -Message 'report records numeric counts'
        Write-Check -Condition ($ReportText -match '(?m)^- Kind: test-failure\r?$') -Message 'report records the kind'
        Write-Check -Condition (-not $ReportText.Contains($GatewayProject)) -Message 'report contains no project path'
        Write-Check -Condition (-not $ReportText.Contains('gateway-project')) -Message 'report contains no project name'
        Write-Check -Condition (-not $ReportText.Contains('secret')) -Message 'report contains no credential'
    }
    $UnsafeReport = Invoke-DevKit -Arguments @(
        'report', '-Path', $GatewayProject,
        '-ReportKind', 'agent-failure',
        '-ReportCommand', 'C:\secret\path',
        '-ReportReasonCode', 'free text with a path',
        '-ReportCounts', 'checks=3'
    )
    Write-Check -Condition ($UnsafeReport.ExitCode -eq 0) -Message 'report command accepts and sanitizes an unsafe token'
    $UnsafePath = ($UnsafeReport.Output -split "`r?`n" | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -Last 1).Trim()
    if (Test-Path -LiteralPath $UnsafePath -PathType Leaf) {
        $UnsafeText = [System.IO.File]::ReadAllText($UnsafePath)
        Write-Check -Condition ($UnsafeText -match '(?m)^- Command: unsupported\r?$' -and $UnsafeText -match '(?m)^- Reason code: unsupported\r?$') -Message 'unsafe report tokens are replaced'
        Write-Check -Condition (-not $UnsafeText.Contains('C:\secret')) -Message 'unsafe report text is not written'
        Write-Check -Condition (-not $UnsafeText.Contains('free text')) -Message 'free-form report text is not written'
    }
    $CredentialReport = Invoke-DevKit -Arguments @(
        'report', '-Path', $GatewayProject,
        '-ReportKind', 'agent-failure',
        '-ReportCommand', 'git',
        '-ReportReasonCode', 'https://user:secret@example.invalid/repo.git'
    )
    Write-Check -Condition ($CredentialReport.ExitCode -eq 0) -Message 'report command accepts a credential-like reason code'
    $CredentialPath = ($CredentialReport.Output -split "`r?`n" | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -Last 1).Trim()
    if (Test-Path -LiteralPath $CredentialPath -PathType Leaf) {
        $CredentialText = [System.IO.File]::ReadAllText($CredentialPath)
        Write-Check -Condition (-not $CredentialText.Contains('user:secret@')) -Message 'report does not write a credential URL'
        Write-Check -Condition ($CredentialText -match '(?m)^- Reason code: unsupported\r?$') -Message 'credential-like reason code is replaced'
    }

    Write-Host ''
    Write-Host 'Test: project DevKit repository recovery' -ForegroundColor Cyan
    $RecoveryProject = Join-Path $TestRoot 'recovery-project'
    New-Item -ItemType Directory -Path $RecoveryProject -Force | Out-Null
    $RecoveryInit = Invoke-DevKit -Arguments @('init', '-Path', $RecoveryProject, '-ProjectId', 'recovery-project')
    Write-Check -Condition ($RecoveryInit.ExitCode -eq 0) -Message 'recovery fixture initializes'
    Set-TestConfig -Path (Join-Path $RecoveryProject '.devkit/config.json') -Mutate {
        param($Config)
        $Config.git.initialCommit = $false
    }
    Remove-DevKitPath -Path (Join-Path $RecoveryProject '.devkit/.git')
    $NoCommitSetup = Invoke-DevKit -Arguments @('setup', '-Path', $RecoveryProject)
    Write-Check -Condition ($NoCommitSetup.ExitCode -eq 0) -Message 'setup rebuilds a missing project DevKit repository'
    $NoCommitHead = Get-TestProjectGitHead -ProjectRoot $RecoveryProject
    Write-Check -Condition ([string]::IsNullOrWhiteSpace($NoCommitHead)) -Message 'initialCommit=false skips the initial commit'
    $NoCommitValidate = Invoke-DevKit -Arguments @('validate', '-Path', $RecoveryProject)
    Write-Check -Condition ($NoCommitValidate.ExitCode -eq 0) -Message 'validate accepts a repository without an initial commit'
    Set-TestConfig -Path (Join-Path $RecoveryProject '.devkit/config.json') -Mutate {
        param($Config)
        $Config.git.initialCommit = $true
    }
    $RecoverySetup = Invoke-DevKit -Arguments @('setup', '-Path', $RecoveryProject)
    Write-Check -Condition ($RecoverySetup.ExitCode -eq 0) -Message 'setup creates an initial commit when enabled'
    $RecoveryHead = Get-TestProjectGitHead -ProjectRoot $RecoveryProject
    Write-Check -Condition (-not [string]::IsNullOrWhiteSpace($RecoveryHead)) -Message 'enabled initial commit has a commit id'
    Remove-DevKitPath -Path (Join-Path $RecoveryProject '.devkit/.git')
    $MissingRepoValidate = Invoke-DevKit -Arguments @('validate', '-Path', $RecoveryProject)
    Write-Check -Condition ($MissingRepoValidate.ExitCode -ne 0) -Message 'validate fails when the project DevKit repository is missing'
    Write-Check -Condition ($MissingRepoValidate.Output -match 'Run devkit setup') -Message 'missing repository error explains the fix'
    $RepairSetup = Invoke-DevKit -Arguments @('setup', '-Path', $RecoveryProject)
    Write-Check -Condition ($RepairSetup.ExitCode -eq 0) -Message 'setup repairs a missing project DevKit repository'
    $RepairHead = Get-TestProjectGitHead -ProjectRoot $RecoveryProject
    Write-Check -Condition (-not [string]::IsNullOrWhiteSpace($RepairHead)) -Message 'repaired repository has an initial commit'

    Write-Host ''
    Write-Host 'Test: tracked path protection' -ForegroundColor Cyan
    $TrackedProject = Join-Path $TestRoot 'tracked-project'
    New-TestGitRepository -Path $TrackedProject
    $TrackedOpenCode = Join-Path $TrackedProject '.opencode'
    New-Item -ItemType Directory -Path $TrackedOpenCode -Force | Out-Null
    [System.IO.File]::WriteAllText((Join-Path $TrackedOpenCode 'README.md'), "tracked tool configuration`n")
    Invoke-TestGit -RepositoryPath $TrackedProject -Arguments @('add', '.opencode') | Out-Null
    Invoke-TestGit -RepositoryPath $TrackedProject -Arguments @('-c', 'user.name=DevKit', '-c', 'user.email=devkit@example.invalid', 'commit', '-m', 'Track tool configuration') | Out-Null
    if ($LASTEXITCODE -ne 0) {
        throw 'Could not commit the tracked tool configuration.'
    }
    $TrackedInit = Invoke-DevKit -Arguments @('init', '-Path', $TrackedProject, '-ProjectId', 'tracked-project')
    Write-Check -Condition ($TrackedInit.ExitCode -eq 0) -Message "tracked fixture initializes: $($TrackedInit.Output)"
    $TrackedSetup = Invoke-DevKit -Arguments @('setup', '-Path', $TrackedProject, '-Force')
    Write-Check -Condition ($TrackedSetup.ExitCode -eq 4) -Message 'setup refuses to replace a tracked path with exit code 4'
    Write-Check -Condition ($TrackedSetup.Output -match 'Refusing to replace tracked path') -Message 'tracked-path error explains the refusal'
    Assert-Content -Path (Join-Path $TrackedOpenCode 'README.md') -Pattern 'tracked tool configuration' -Label 'tracked file is unchanged'

    Write-Host ''
    Write-Host 'Test: multi-repository workspace' -ForegroundColor Cyan
    $Multi = Join-Path $TestRoot 'multi-project'
    New-TestGitRepository -Path $Multi
    New-TestGitRepository -Path (Join-Path $Multi 'api')
    New-TestGitRepository -Path (Join-Path $Multi 'web')
    $MultiInit = Invoke-DevKit -Arguments @(
        'init', '-Path', $Multi,
        '-ProjectId', 'multi-project',
        '-ProjectName', 'Multi Project',
        '-WorkspaceKind', 'multi-repo'
    )
    Write-Check -Condition ($MultiInit.ExitCode -eq 0) -Message "multi-repo init succeeds: $($MultiInit.Output)"

    $MultiConfig = Join-Path $Multi '.devkit/config.json'
    Set-TestConfig -Path $MultiConfig -Mutate {
        param($Config)
        $Config.workspace.kind = 'multi-repo'
        $Config.repositories = @(
            [pscustomobject]@{ id = 'api'; path = 'api'; kind = 'git'; required = $true },
            [pscustomobject]@{ id = 'web'; path = 'web'; kind = 'git'; required = $true }
        )
    }

    foreach ($RepositoryId in @('api', 'web')) {
        $ProfileDir = Join-Path $Multi ".devkit/profile/repos/$RepositoryId"
        New-Item -ItemType Directory -Path $ProfileDir -Force | Out-Null
        $ProfileFile = Join-Path $ProfileDir 'AGENTS.md'
        [System.IO.File]::WriteAllText($ProfileFile, "# $RepositoryId profile`n`nRead the root AGENTS.md first.`n")
    }

    $MultiSetup = Invoke-DevKit -Arguments @('setup', '-Path', $Multi)
    Write-Check -Condition ($MultiSetup.ExitCode -eq 0) -Message "multi-repo setup succeeds: $($MultiSetup.Output)"
    $MultiValidate = Invoke-DevKit -Arguments @('validate', '-Path', $Multi)
    Write-Check -Condition ($MultiValidate.ExitCode -eq 0) -Message "multi-repo validate succeeds: $($MultiValidate.Output)"

    foreach ($RepositoryId in @('api', 'web')) {
        $RepositoryPath = Join-Path $Multi $RepositoryId
        Assert-Path -Path (Join-Path $RepositoryPath 'AGENTS.md') -Label "$RepositoryId AGENTS.md"
        Assert-Content -Path (Join-Path $RepositoryPath 'AGENTS.md') -Pattern "$RepositoryId profile" -Label "$RepositoryId profile content"
        $RepositoryExclude = Get-TestExcludeText -RepositoryPath $RepositoryPath
        Write-Check -Condition ($RepositoryExclude -match [regex]::Escape('/AGENTS.md')) -Message "$RepositoryId excludes its AGENTS.md"
        $RepositoryStatus = Get-TestGitStatus -RepositoryPath $RepositoryPath
        Write-Check -Condition ([string]::IsNullOrWhiteSpace($RepositoryStatus)) -Message "$RepositoryId git status is clean: $RepositoryStatus"
    }

    Write-Host ''
    Write-Host 'Test: private data' -ForegroundColor Cyan
    $Private = Join-Path $TestRoot 'private-project'
    New-TestGitRepository -Path $Private
    $DatasetSource = Join-Path $TestRoot 'dataset-source'
    New-Item -ItemType Directory -Path $DatasetSource -Force | Out-Null
    [System.IO.File]::WriteAllText((Join-Path $DatasetSource 'rows.csv'), "id,value`n1,alpha`n")

    $PrivateInit = Invoke-DevKit -Arguments @(
        'init', '-Path', $Private,
        '-ProjectId', 'private-project',
        '-ProjectName', 'Private Project',
        '-WorkspaceKind', 'plain',
        '-PrivateData', 'docs,datasets,secrets'
    )
    Write-Check -Condition ($PrivateInit.ExitCode -eq 0) -Message "private init succeeds: $($PrivateInit.Output)"

    $DocsSource = Join-Path $Private '.devkit/private/docs'
    New-Item -ItemType Directory -Path $DocsSource -Force | Out-Null
    [System.IO.File]::WriteAllText((Join-Path $DocsSource 'guide.md'), "# Private guide`n")

    Set-TestConfig -Path (Join-Path $Private '.devkit/config.json') -Mutate {
        param($Config)
        $Config.privateData.docs.required = $true
        $Config.privateData.datasets = @(
            [pscustomobject]@{
                source   = $DatasetSource
                target   = '.devkit/mounts/research'
                access   = 'read'
                required = $true
            }
        )
        $Config.privateData.secrets = @('DEVKIT_TEST_SECRET')
    }

    $env:DEVKIT_TEST_SECRET = 'test-value'
    try {
        $PrivateSetup = Invoke-DevKit -Arguments @('setup', '-Path', $Private)
        Write-Check -Condition ($PrivateSetup.ExitCode -eq 0) -Message "private setup succeeds: $($PrivateSetup.Output)"
        $PrivateValidate = Invoke-DevKit -Arguments @('validate', '-Path', $Private)
        Write-Check -Condition ($PrivateValidate.ExitCode -eq 0) -Message "private validate succeeds: $($PrivateValidate.Output)"
        Write-Check -Condition ($PrivateValidate.Output -match 'Environment variable is set: DEVKIT_TEST_SECRET') -Message 'validate reports the secret name as set'
    }
    finally {
        Remove-Item Env:\DEVKIT_TEST_SECRET -ErrorAction SilentlyContinue
    }

    Assert-Path -Path (Join-Path $Private 'docs/private/guide.md') -Label 'private docs link'
    Assert-Path -Path (Join-Path $Private '.devkit/mounts/research/rows.csv') -Label 'dataset mount'
    Assert-Content -Path (Join-Path $Private '.devkit/generated/secrets.example.env') -Pattern 'DEVKIT_TEST_SECRET=' -Label 'secrets example lists names only'
    Assert-NoPath -Path (Join-Path $Private '.devkit/generated/secrets.example.env.test-value') -Label 'secret value is not written'

    $PrivateExclude = Get-TestExcludeText -RepositoryPath $Private
    Write-Check -Condition ($PrivateExclude -match [regex]::Escape('/docs/private')) -Message 'private docs target is excluded'
    Write-Check -Condition ($PrivateExclude -match [regex]::Escape('/.devkit/mounts/research')) -Message 'dataset target is excluded'
    [System.IO.File]::WriteAllText((Join-Path $Private 'project-file.txt'), "private project content`n")
    Invoke-TestGit -RepositoryPath $Private -Arguments @('add', 'project-file.txt') | Out-Null
    Invoke-TestGit -RepositoryPath $Private -Arguments @('-c', 'user.name=DevKit', '-c', 'user.email=devkit@example.invalid', 'commit', '-m', 'Add private project file') | Out-Null
    if ($LASTEXITCODE -ne 0) {
        throw 'Could not commit the project file in the private-data test repository.'
    }
    $PrivateStatus = Get-TestGitStatus -RepositoryPath $Private
    Write-Check -Condition ([string]::IsNullOrWhiteSpace($PrivateStatus)) -Message "private targets are not visible to git status: $PrivateStatus"

    $OpenCodeConfigPath = Join-Path $Private '.devkit/generated/opencode/opencode.json'
    $OpenCodeConfig = [System.IO.File]::ReadAllText($OpenCodeConfigPath) | ConvertFrom-Json
    $PermissionText = $OpenCodeConfig.permissions | ConvertTo-Json -Depth 5
    Write-Check -Condition ($PermissionText -match 'docs/private/\*\*') -Message 'OpenCode denies edits under private docs'
    Write-Check -Condition ($PermissionText -match '\.devkit/mounts/research/\*\*') -Message 'OpenCode applies dataset access rules'

    Write-Host ''
    Write-Host 'Test: private data engine' -ForegroundColor Cyan
    $PrivateEngine = Join-Path $TestRoot 'private-engine-project'
    New-TestGitRepository -Path $PrivateEngine
    $PrivateEngineInit = Invoke-DevKit -Arguments @(
        'init', '-Path', $PrivateEngine,
        '-ProjectId', 'private-engine-project',
        '-ProjectName', 'Private Engine Project'
    )
    Write-Check -Condition ($PrivateEngineInit.ExitCode -eq 0) -Message "private engine init succeeds: $($PrivateEngineInit.Output)"
    $PrivateEngineSetup = Invoke-DevKit -Arguments @('setup', '-Path', $PrivateEngine)
    Write-Check -Condition ($PrivateEngineSetup.ExitCode -eq 0) -Message "private engine setup succeeds: $($PrivateEngineSetup.Output)"
    $PrivateEngineAddLock = Invoke-TestGit -RepositoryPath (Join-Path $PrivateEngine '.devkit') -Arguments @('add', 'skills/lock.json')
    $PrivateEngineCommitLock = Invoke-TestGit -RepositoryPath (Join-Path $PrivateEngine '.devkit') -Arguments @('commit', '-m', 'Record installed skills')
    Write-Check -Condition ($PrivateEngineAddLock.ExitCode -eq 0 -and $PrivateEngineCommitLock.ExitCode -eq 0) -Message 'skill lock is committed by the project owner after setup'

    New-Item -ItemType Directory -Path (Join-Path $PrivateEngine 'notes') -Force | Out-Null
    [System.IO.File]::WriteAllText((Join-Path $PrivateEngine 'notes/research.md'), "research body`n")

    [System.IO.File]::WriteAllText((Join-Path $PrivateEngine 'tracked.txt'), "tracked body`n")
    Invoke-TestGit -RepositoryPath $PrivateEngine -Arguments @('add', 'tracked.txt') | Out-Null
    Invoke-TestGit -RepositoryPath $PrivateEngine -Arguments @('-c', 'user.name=DevKit', '-c', 'user.email=devkit@example.invalid', 'commit', '-m', 'Add tracked file') | Out-Null
    $TrackedCollect = Invoke-DevKit -Arguments @(
        'private', '-Path', $PrivateEngine, '-PrivateAction', 'collect',
        '-PrivateSource', 'tracked.txt', '-Approve'
    )
    Write-Check -Condition ($TrackedCollect.ExitCode -eq 4) -Message 'tracked files are refused with exit code 4'
    Write-Check -Condition ($TrackedCollect.Output -match 'tracked file') -Message 'tracked refusal explains the problem'

    [System.IO.File]::WriteAllText((Join-Path $PrivateEngine '.env'), "TOKEN=1`n")
    $SecretCollect = Invoke-DevKit -Arguments @(
        'private', '-Path', $PrivateEngine, '-PrivateAction', 'collect',
        '-PrivateSource', '.env', '-Approve'
    )
    Write-Check -Condition ($SecretCollect.ExitCode -eq 4) -Message 'secret file names are refused with exit code 4'
    Write-Check -Condition ($SecretCollect.Output -match 'environment files are secrets') -Message 'secret refusal explains the problem'
    Remove-Item -LiteralPath (Join-Path $PrivateEngine '.env') -Force

    $OutsidePrivate = Join-Path $TestRoot 'outside-private.txt'
    [System.IO.File]::WriteAllText($OutsidePrivate, "outside data`n")
    $OutsideCollect = Invoke-DevKit -Arguments @(
        'private', '-Path', $PrivateEngine, '-PrivateAction', 'collect',
        '-PrivateSource', $OutsidePrivate, '-Approve'
    )
    Write-Check -Condition ($OutsideCollect.ExitCode -eq 4) -Message 'sources outside the project are refused with exit code 4'
    Write-Check -Condition ($OutsideCollect.Output -match 'must be inside the project') -Message 'outside refusal explains the problem'

    $GitMetadataCollect = Invoke-DevKit -Arguments @(
        'private', '-Path', $PrivateEngine, '-PrivateAction', 'collect',
        '-PrivateSource', '.git', '-Approve'
    )
    Write-Check -Condition ($GitMetadataCollect.ExitCode -eq 4) -Message 'Git metadata is refused with exit code 4'
    Write-Check -Condition ($GitMetadataCollect.Output -match 'Git metadata') -Message 'Git metadata refusal explains the problem'

    $WholeProjectCollect = Invoke-DevKit -Arguments @(
        'private', '-Path', $PrivateEngine, '-PrivateAction', 'collect',
        '-PrivateSource', '.', '-Approve'
    )
    Write-Check -Condition ($WholeProjectCollect.ExitCode -eq 4) -Message 'collecting the whole project is refused with exit code 4'
    Write-Check -Condition ($WholeProjectCollect.Output -match 'whole project') -Message 'whole-project refusal explains the problem'

    $EscapeCollect = Invoke-DevKit -Arguments @(
        'private', '-Path', $PrivateEngine, '-PrivateAction', 'collect',
        '-PrivateSource', 'notes/research.md', '-PrivateDestination', '../escape.md', '-Approve'
    )
    Write-Check -Condition ($EscapeCollect.ExitCode -eq 4) -Message 'a destination escape is refused with exit code 4'
    Write-Check -Condition ($EscapeCollect.Output -match 'devkit/private') -Message 'destination escape explains the problem'

    $CollectWaiting = Invoke-DevKit -Arguments @(
        'private', '-Path', $PrivateEngine, '-PrivateAction', 'collect',
        '-PrivateSource', 'notes/research.md'
    )
    Write-Check -Condition ($CollectWaiting.ExitCode -eq 3) -Message 'private collect waits for the commit approval'
    $CollectedCopy = Join-Path $PrivateEngine '.devkit/private/collected/research.md'
    Assert-Path -Path $CollectedCopy -Label 'staged private copy'
    Assert-Path -Path (Join-Path $PrivateEngine 'notes/research.md') -Label 'private source before approval'

    $Collect = Invoke-DevKit -Arguments @(
        'private', '-Path', $PrivateEngine, '-PrivateAction', 'collect',
        '-PrivateSource', 'notes/research.md', '-Approve'
    )
    Write-Check -Condition ($Collect.ExitCode -eq 0) -Message "private collect succeeds: $($Collect.Output)"
    $ManifestPath = Join-Path $PrivateEngine '.devkit/private/manifest.json'
    Assert-Path -Path $ManifestPath -Label 'private manifest'
    Assert-Path -Path (Join-Path $PrivateEngine 'notes/research.md') -Label 'private source after collection'
    $CollectedSourceItem = Get-Item -LiteralPath (Join-Path $PrivateEngine 'notes/research.md') -Force
    Write-Check -Condition ([bool]($CollectedSourceItem.Attributes -band [System.IO.FileAttributes]::ReparsePoint)) -Message 'private source is a link after collection'
    $Manifest = [System.IO.File]::ReadAllText($ManifestPath) | ConvertFrom-Json
    $ManifestEntries = @($Manifest.entries)
    Write-Check -Condition ($ManifestEntries.Count -eq 1) -Message 'manifest records one private entry'
    $PrivateEntry = $ManifestEntries[0]
    Write-Check -Condition ($PrivateEntry.source -eq 'notes/research.md') -Message 'manifest records the source path'
    Write-Check -Condition ($PrivateEntry.destination -eq '.devkit/private/collected/research.md') -Message 'manifest records the destination path'
    Write-Check -Condition ($PrivateEntry.sha256 -match '^[0-9a-f]{64}$') -Message 'manifest records a SHA-256 hash'
    Write-Check -Condition ($PrivateEntry.status -eq 'linked') -Message 'manifest records the linked status'
    Write-Check -Condition ($PrivateEntry.kind -eq 'file' -and $PrivateEntry.linkType -eq 'file') -Message 'manifest records file link semantics'
    $SourceHash = (Get-FileHash -LiteralPath (Join-Path $PrivateEngine 'notes/research.md') -Algorithm SHA256).Hash.ToLowerInvariant()
    Write-Check -Condition ($PrivateEntry.sha256 -eq $SourceHash) -Message 'manifest hash matches the source'
    $PrivateEngineExclude = Get-TestExcludeText -RepositoryPath $PrivateEngine
    Write-Check -Condition ($PrivateEngineExclude -match [regex]::Escape('/notes/research.md')) -Message 'collected source is excluded locally'
    $TrackedCopy = Invoke-TestGit -RepositoryPath (Join-Path $PrivateEngine '.devkit') -Arguments @('ls-files', '--', 'private/collected/research.md', 'private/manifest.json')
    Write-Check -Condition ($TrackedCopy.ExitCode -eq 0 -and @($TrackedCopy.Output).Count -eq 2) -Message 'private copy and manifest are committed'
    $PrivateEngineStatus = Get-TestGitStatus -RepositoryPath (Join-Path $PrivateEngine '.devkit')
    Write-Check -Condition ([string]::IsNullOrWhiteSpace($PrivateEngineStatus)) -Message "private engine repository is clean: $PrivateEngineStatus"

    $PrivateVerify = Invoke-DevKit -Arguments @('private', '-Path', $PrivateEngine, '-PrivateAction', 'verify')
    Write-Check -Condition ($PrivateVerify.ExitCode -eq 0) -Message "private verify succeeds: $($PrivateVerify.Output)"
    Write-Check -Condition ($PrivateVerify.Output -match 'verified') -Message 'private verify reports success'
    $PrivateVerifyOne = Invoke-DevKit -Arguments @('private', '-Path', $PrivateEngine, '-PrivateAction', 'verify', '-PrivateId', $PrivateEntry.id)
    Write-Check -Condition ($PrivateVerifyOne.ExitCode -eq 0) -Message 'private verify accepts one entry id'
    $PrivateList = Invoke-DevKit -Arguments @('private', '-Path', $PrivateEngine, '-PrivateAction', 'list')
    Write-Check -Condition ($PrivateList.ExitCode -eq 0 -and $PrivateList.Output -match $PrivateEntry.id) -Message 'private list shows the entry'
    $PrivateValidate = Invoke-DevKit -Arguments @('validate', '-Path', $PrivateEngine)
    Write-Check -Condition ($PrivateValidate.ExitCode -eq 0) -Message "validate accepts the private manifest: $($PrivateValidate.Output)"
    Write-Check -Condition ($PrivateValidate.Output -match 'Private data manifest') -Message 'validate reports the private manifest'

    $ManifestText = [System.IO.File]::ReadAllText($ManifestPath)
    $TamperedManifest = $ManifestText | ConvertFrom-Json
    @($TamperedManifest.entries)[0].sha256 = 'abc'
    [System.IO.File]::WriteAllText($ManifestPath, ($TamperedManifest | ConvertTo-Json -Depth 10))
    $TamperedValidate = Invoke-DevKit -Arguments @('validate', '-Path', $PrivateEngine)
    Write-Check -Condition ($TamperedValidate.ExitCode -ne 0) -Message 'validate rejects a bad private hash'
    Write-Check -Condition ($TamperedValidate.Output -match 'invalid SHA-256') -Message 'bad private hash explains the problem'
    [System.IO.File]::WriteAllText($ManifestPath, $ManifestText)

    $PruneWaiting = Invoke-DevKit -Arguments @('private', '-Path', $PrivateEngine, '-PrivateAction', 'prune', '-PrivateId', $PrivateEntry.id)
    Write-Check -Condition ($PruneWaiting.ExitCode -eq 3) -Message 'private prune requires approval with exit code 3'
    Write-Check -Condition ($PruneWaiting.Output -match 'Rerun with -Approve') -Message 'prune approval message is explicit'
    Assert-Path -Path (Join-Path $PrivateEngine 'notes/research.md') -Label 'private source after denied prune'

    $TrackedPruneSource = Invoke-TestGit -RepositoryPath $PrivateEngine -Arguments @('add', '-f', 'notes/research.md')
    Write-Check -Condition ($TrackedPruneSource.ExitCode -eq 0) -Message "prune fixture stages the source link: $($TrackedPruneSource.Output)"
    $TrackedPrune = Invoke-DevKit -Arguments @('private', '-Path', $PrivateEngine, '-PrivateAction', 'prune', '-PrivateId', $PrivateEntry.id, '-Approve')
    Write-Check -Condition ($TrackedPrune.ExitCode -eq 4) -Message 'prune refuses a tracked source link with exit code 4'
    Write-Check -Condition ($TrackedPrune.Output -match 'tracked') -Message 'tracked prune refusal explains the problem'
    $UntrackPruneSource = Invoke-TestGit -RepositoryPath $PrivateEngine -Arguments @('reset', '--', 'notes/research.md')
    Write-Check -Condition ($UntrackPruneSource.ExitCode -eq 0) -Message 'prune fixture unstages the source link'

    $Prune = Invoke-DevKit -Arguments @('private', '-Path', $PrivateEngine, '-PrivateAction', 'prune', '-PrivateId', $PrivateEntry.id, '-Approve')
    Write-Check -Condition ($Prune.ExitCode -eq 0) -Message "private prune succeeds: $($Prune.Output)"
    Assert-NoPath -Path (Join-Path $PrivateEngine 'notes/research.md') -Label 'private source after prune'
    Assert-Path -Path $CollectedCopy -Label 'private copy after prune'
    $VerifyPruned = Invoke-DevKit -Arguments @('private', '-Path', $PrivateEngine, '-PrivateAction', 'verify')
    Write-Check -Condition ($VerifyPruned.ExitCode -eq 0) -Message 'private verify accepts a pruned entry'

    $RestoreWaiting = Invoke-DevKit -Arguments @('private', '-Path', $PrivateEngine, '-PrivateAction', 'restore', '-PrivateId', $PrivateEntry.id)
    Write-Check -Condition ($RestoreWaiting.ExitCode -eq 3) -Message 'private restore requires approval with exit code 3'
    Assert-NoPath -Path (Join-Path $PrivateEngine 'notes/research.md') -Label 'private source after denied restore'

    $Restore = Invoke-DevKit -Arguments @('private', '-Path', $PrivateEngine, '-PrivateAction', 'restore', '-PrivateId', $PrivateEntry.id, '-Approve')
    Write-Check -Condition ($Restore.ExitCode -eq 0) -Message "private restore succeeds: $($Restore.Output)"
    Assert-Path -Path (Join-Path $PrivateEngine 'notes/research.md') -Label 'private source after restore'
    $RestoredSourceItem = Get-Item -LiteralPath (Join-Path $PrivateEngine 'notes/research.md') -Force
    Write-Check -Condition (-not [bool]($RestoredSourceItem.Attributes -band [System.IO.FileAttributes]::ReparsePoint)) -Message 'restored source is a real copy'
    Assert-Content -Path (Join-Path $PrivateEngine 'notes/research.md') -Pattern 'research body' -Label 'restored source content is intact'
    Assert-Path -Path $CollectedCopy -Label 'private copy after restore'
    $VerifyRestored = Invoke-DevKit -Arguments @('private', '-Path', $PrivateEngine, '-PrivateAction', 'verify')
    Write-Check -Condition ($VerifyRestored.ExitCode -eq 0) -Message 'private verify accepts a restored entry'
    $ListRestored = Invoke-DevKit -Arguments @('private', '-Path', $PrivateEngine, '-PrivateAction', 'list')
    Write-Check -Condition ($ListRestored.Output -match 'restored') -Message 'private list shows the restored status'

    Write-Host ''
    Write-Host 'Test: private directory link' -ForegroundColor Cyan
    $PrivateDirProject = Join-Path $TestRoot 'private-directory-project'
    New-TestGitRepository -Path $PrivateDirProject
    $PrivateDirInit = Invoke-DevKit -Arguments @(
        'init', '-Path', $PrivateDirProject,
        '-ProjectId', 'private-directory-project',
        '-ProjectName', 'Private Directory Project'
    )
    Write-Check -Condition ($PrivateDirInit.ExitCode -eq 0) -Message "private directory init succeeds: $($PrivateDirInit.Output)"
    $PrivateDirDataset = Join-Path $PrivateDirProject 'datasets/raw'
    New-Item -ItemType Directory -Path $PrivateDirDataset -Force | Out-Null
    [System.IO.File]::WriteAllText((Join-Path $PrivateDirDataset 'a.txt'), "alpha`n")
    [System.IO.File]::WriteAllText((Join-Path $PrivateDirDataset 'b.txt'), "beta`n")
    New-Item -ItemType Directory -Path (Join-Path $PrivateDirDataset 'empty') -Force | Out-Null

    $DirCollect = Invoke-DevKit -Arguments @(
        'private', '-Path', $PrivateDirProject, '-PrivateAction', 'collect',
        '-PrivateSource', 'datasets/raw', '-PrivateDestination', 'datasets/raw', '-Approve'
    )
    Write-Check -Condition ($DirCollect.ExitCode -eq 0) -Message "directory collect succeeds: $($DirCollect.Output)"
    $DirStore = Join-Path $PrivateDirProject '.devkit/private/datasets/raw'
    Assert-Path -Path (Join-Path $DirStore 'a.txt') -Label 'directory store file a'
    Assert-Path -Path (Join-Path $DirStore 'b.txt') -Label 'directory store file b'
    Assert-Path -Path (Join-Path $DirStore 'empty') -Label 'directory store keeps an empty subdirectory'
    $DirSourceItem = Get-Item -LiteralPath $PrivateDirDataset -Force
    Write-Check -Condition ([bool]($DirSourceItem.Attributes -band [System.IO.FileAttributes]::ReparsePoint)) -Message 'directory source is one entry link'
    $DirManifest = [System.IO.File]::ReadAllText((Join-Path $PrivateDirProject '.devkit/private/manifest.json')) | ConvertFrom-Json
    $DirEntry = @($DirManifest.entries)[0]
    Write-Check -Condition ($DirEntry.kind -eq 'directory' -and $DirEntry.linkType -eq 'entry-folder') -Message 'manifest records entry-folder semantics'
    Write-Check -Condition ($DirEntry.status -eq 'linked') -Message 'directory entry is linked'
    $DirExclude = Get-TestExcludeText -RepositoryPath $PrivateDirProject
    Write-Check -Condition ($DirExclude -match [regex]::Escape('/datasets/raw')) -Message 'directory source is excluded locally'

    [System.IO.File]::WriteAllText((Join-Path $PrivateDirDataset 'c.txt'), "gamma`n")
    Assert-Path -Path (Join-Path $DirStore 'c.txt') -Label 'new file is visible through the directory link'
    Remove-Item -LiteralPath (Join-Path $PrivateDirDataset 'c.txt') -Force

    $DirVerify = Invoke-DevKit -Arguments @('private', '-Path', $PrivateDirProject, '-PrivateAction', 'verify')
    Write-Check -Condition ($DirVerify.ExitCode -eq 0) -Message "directory verify succeeds: $($DirVerify.Output)"
    $DirPrune = Invoke-DevKit -Arguments @('private', '-Path', $PrivateDirProject, '-PrivateAction', 'prune', '-PrivateId', $DirEntry.id, '-Approve')
    Write-Check -Condition ($DirPrune.ExitCode -eq 0) -Message "directory prune succeeds: $($DirPrune.Output)"
    Assert-NoPath -Path $PrivateDirDataset -Label 'directory source after prune'
    Assert-Path -Path (Join-Path $DirStore 'a.txt') -Label 'directory store after prune'
    $DirRestore = Invoke-DevKit -Arguments @('private', '-Path', $PrivateDirProject, '-PrivateAction', 'restore', '-PrivateId', $DirEntry.id, '-Approve')
    Write-Check -Condition ($DirRestore.ExitCode -eq 0) -Message "directory restore succeeds: $($DirRestore.Output)"
    Assert-Content -Path (Join-Path $PrivateDirDataset 'a.txt') -Pattern 'alpha' -Label 'directory restore keeps content'
    $DirRestoredItem = Get-Item -LiteralPath $PrivateDirDataset -Force
    Write-Check -Condition (-not [bool]($DirRestoredItem.Attributes -band [System.IO.FileAttributes]::ReparsePoint)) -Message 'restored directory is a real copy'
    Assert-Path -Path (Join-Path $PrivateDirDataset 'empty') -Label 'directory restore keeps an empty subdirectory'
    Assert-Path -Path (Join-Path $DirStore 'b.txt') -Label 'directory store after restore'

    Write-Host ''
    Write-Host 'Test: private legacy manifest' -ForegroundColor Cyan
    $PrivateLegacy = Join-Path $TestRoot 'private-legacy-project'
    New-TestGitRepository -Path $PrivateLegacy
    $PrivateLegacyInit = Invoke-DevKit -Arguments @(
        'init', '-Path', $PrivateLegacy,
        '-ProjectId', 'private-legacy-project',
        '-ProjectName', 'Private Legacy Project'
    )
    Write-Check -Condition ($PrivateLegacyInit.ExitCode -eq 0) -Message "private legacy init succeeds: $($PrivateLegacyInit.Output)"
    $LegacySource = Join-Path $PrivateLegacy 'legacy.txt'
    $LegacyStore = Join-Path $PrivateLegacy '.devkit/private/collected/legacy.txt'
    $LegacyManifestPath = Join-Path $PrivateLegacy '.devkit/private/manifest.json'
    New-Item -ItemType Directory -Path (Split-Path -Parent $LegacyStore) -Force | Out-Null
    [System.IO.File]::WriteAllText($LegacySource, "legacy body`n")
    Copy-Item -LiteralPath $LegacySource -Destination $LegacyStore
    $LegacyHash = (Get-FileHash -LiteralPath $LegacySource -Algorithm SHA256).Hash.ToLowerInvariant()
    $LegacyPayload = [ordered]@{
        schema  = 1
        entries = @([ordered]@{
            id          = 'legacy000001'
            source      = 'legacy.txt'
            destination = '.devkit/private/collected/legacy.txt'
            sha256      = $LegacyHash
            size        = (Get-Item -LiteralPath $LegacySource -Force).Length
            collectedAt = (Get-Date).ToUniversalTime().ToString('o')
            status      = 'collected'
            prunedAt    = ''
            restoredAt  = ''
        })
    }
    [System.IO.File]::WriteAllText($LegacyManifestPath, (($LegacyPayload | ConvertTo-Json -Depth 10) + [Environment]::NewLine))
    $LegacyAdd = Invoke-TestGit -RepositoryPath (Join-Path $PrivateLegacy '.devkit') -Arguments @('add', '--', 'private/collected/legacy.txt', 'private/manifest.json')
    Write-Check -Condition ($LegacyAdd.ExitCode -eq 0) -Message 'legacy fixture stages the store and manifest'
    $LegacyCommit = Invoke-TestGit -RepositoryPath (Join-Path $PrivateLegacy '.devkit') -Arguments @('-c', 'user.name=DevKit Tests', '-c', 'user.email=devkit@example.invalid', 'commit', '-m', 'Legacy fixture')
    Write-Check -Condition ($LegacyCommit.ExitCode -eq 0) -Message 'legacy fixture commits the store and manifest'
    $LegacyVerify = Invoke-DevKit -Arguments @('private', '-Path', $PrivateLegacy, '-PrivateAction', 'verify')
    Write-Check -Condition ($LegacyVerify.ExitCode -eq 0) -Message "legacy verify accepts the collected entry: $($LegacyVerify.Output)"
    $LegacyOriginal = [System.IO.File]::ReadAllText($LegacySource)
    [System.IO.File]::WriteAllText($LegacySource, "changed body`n")
    $LegacyChangedPrune = Invoke-DevKit -Arguments @('private', '-Path', $PrivateLegacy, '-PrivateAction', 'prune', '-PrivateId', 'legacy000001', '-Approve')
    Write-Check -Condition ($LegacyChangedPrune.ExitCode -eq 4) -Message 'prune refuses a changed source with exit code 4'
    Write-Check -Condition ($LegacyChangedPrune.Output -match 'changed after collection') -Message 'changed-source refusal explains the problem'
    [System.IO.File]::WriteAllText($LegacySource, $LegacyOriginal)
    $LegacyPrune = Invoke-DevKit -Arguments @('private', '-Path', $PrivateLegacy, '-PrivateAction', 'prune', '-PrivateId', 'legacy000001', '-Approve')
    Write-Check -Condition ($LegacyPrune.ExitCode -eq 0) -Message "legacy prune deletes the source: $($LegacyPrune.Output)"
    Assert-NoPath -Path $LegacySource -Label 'legacy source after prune'
    Assert-Path -Path $LegacyStore -Label 'legacy store after prune'
    $LegacyManifest = [System.IO.File]::ReadAllText($LegacyManifestPath) | ConvertFrom-Json
    $LegacyEntry = @($LegacyManifest.entries)[0]
    Write-Check -Condition ($LegacyManifest.schema -eq 1) -Message 'legacy manifest keeps schema 1'
    Write-Check -Condition ($LegacyEntry.status -eq 'pruned') -Message 'legacy prune records the pruned status'
    $LegacyRestore = Invoke-DevKit -Arguments @('private', '-Path', $PrivateLegacy, '-PrivateAction', 'restore', '-PrivateId', 'legacy000001', '-Approve')
    Write-Check -Condition ($LegacyRestore.ExitCode -eq 0) -Message "legacy restore copies the source back: $($LegacyRestore.Output)"
    Assert-Content -Path $LegacySource -Pattern 'legacy body' -Label 'legacy restore keeps content'
    $LegacyRestoredItem = Get-Item -LiteralPath $LegacySource -Force
    Write-Check -Condition (-not [bool]($LegacyRestoredItem.Attributes -band [System.IO.FileAttributes]::ReparsePoint)) -Message 'legacy restore is a real copy'
    Assert-Path -Path $LegacyStore -Label 'legacy store after restore'

    Write-Host ''
    Write-Host 'Test: private data caps' -ForegroundColor Cyan
    $PrivateCaps = Join-Path $TestRoot 'private-caps-project'
    New-TestGitRepository -Path $PrivateCaps
    $PrivateCapsInit = Invoke-DevKit -Arguments @(
        'init', '-Path', $PrivateCaps,
        '-ProjectId', 'private-caps-project',
        '-ProjectName', 'Private Caps Project'
    )
    Write-Check -Condition ($PrivateCapsInit.ExitCode -eq 0) -Message "private caps init succeeds: $($PrivateCapsInit.Output)"
    $CapsBig = Join-Path $PrivateCaps 'big.bin'
    [System.IO.File]::WriteAllBytes($CapsBig, [byte[]]::new(20))
    $CapsFileError = ''
    try {
        Invoke-DevKitPrivateCollect -ProjectRoot $PrivateCaps -Source 'big.bin' -MaxFileBytes 10 -MaxTotalBytes 100 -Approve | Out-Null
    }
    catch {
        $CapsFileError = $_.Exception.Message
    }
    Write-Check -Condition ($CapsFileError -match 'per file') -Message 'per-file cap is enforced'
    Write-Check -Condition ($CapsFileError -match 'datasets mount') -Message 'per-file cap points to a datasets mount'
    Write-Check -Condition (Test-Path -LiteralPath $CapsBig -PathType Leaf) -Message 'capped source is untouched'

    $CapsTwo = Join-Path $PrivateCaps 'two'
    New-Item -ItemType Directory -Path $CapsTwo -Force | Out-Null
    [System.IO.File]::WriteAllText((Join-Path $CapsTwo 'a.txt'), '12345678')
    [System.IO.File]::WriteAllText((Join-Path $CapsTwo 'b.txt'), '12345678')
    $CapsTotalError = ''
    try {
        Invoke-DevKitPrivateCollect -ProjectRoot $PrivateCaps -Source 'two' -MaxFileBytes 100 -MaxTotalBytes 10 -Approve | Out-Null
    }
    catch {
        $CapsTotalError = $_.Exception.Message
    }
    Write-Check -Condition ($CapsTotalError -match 'across 2 files') -Message 'total cap is enforced across files'
    $CapsForced = $false
    try {
        Invoke-DevKitPrivateCollect -ProjectRoot $PrivateCaps -Source 'two' -MaxFileBytes 1 -MaxTotalBytes 1 -Force -Approve | Out-Null
        $CapsForced = $true
    }
    catch {
        Write-Host "  forced collect failed: $($_.Exception.Message)" -ForegroundColor Red
    }
    Write-Check -Condition $CapsForced -Message 'force bypasses both caps'

    Write-Host ''
    Write-Host 'Test: private data rollback' -ForegroundColor Cyan
    $PrivateRollback = Join-Path $TestRoot 'private-rollback-project'
    New-TestGitRepository -Path $PrivateRollback
    $PrivateRollbackInit = Invoke-DevKit -Arguments @(
        'init', '-Path', $PrivateRollback,
        '-ProjectId', 'private-rollback-project',
        '-ProjectName', 'Private Rollback Project'
    )
    Write-Check -Condition ($PrivateRollbackInit.ExitCode -eq 0) -Message "private rollback init succeeds: $($PrivateRollbackInit.Output)"
    $RollbackSource = Join-Path $PrivateRollback 'rollback.txt'
    [System.IO.File]::WriteAllText($RollbackSource, "rollback body`n")
    $RollbackError = ''
    $RollbackModule = Get-Module DevKit
    & $RollbackModule { function script:Set-DevKitLink { throw 'forced link failure' } }
    try {
        Invoke-DevKitPrivateCollect -ProjectRoot $PrivateRollback -Source 'rollback.txt' -Approve | Out-Null
    }
    catch {
        $RollbackError = $_.Exception.Message
    }
    finally {
        Import-Module (Join-Path $DevKitRoot 'src/DevKit.psd1') -Force
    }
    Write-Check -Condition ($RollbackError -match 'forced link failure') -Message 'link failure is reported'
    Assert-Content -Path $RollbackSource -Pattern 'rollback body' -Label 'rollback restores the source file'
    Assert-NoPath -Path (Join-Path $PrivateRollback '.devkit/private/collected/rollback.txt') -Label 'rollback removes the store copy'
    Assert-NoPath -Path (Join-Path $PrivateRollback '.devkit/private/manifest.json') -Label 'rollback leaves no manifest entry'

    Write-Host ''
    Write-Host 'Test: report send' -ForegroundColor Cyan
    $ReportProject = Join-Path $TestRoot 'report-project'
    New-TestGitRepository -Path $ReportProject
    $ReportInit = Invoke-DevKit -Arguments @('init', '-Path', $ReportProject, '-ProjectId', 'report-project', '-ProjectName', 'Report Project')
    Write-Check -Condition ($ReportInit.ExitCode -eq 0) -Message "report project init succeeds: $($ReportInit.Output)"
    $ReportWrite = Invoke-DevKit -Arguments @(
        'report', '-Path', $ReportProject,
        '-ReportKind', 'capability-gap', '-ReportCommand', 'git',
        '-ReportExitCode', '4', '-ReportReasonCode', 'option-denied',
        '-ReportCounts', 'checks=1'
    )
    Write-Check -Condition ($ReportWrite.ExitCode -eq 0) -Message "report write succeeds: $($ReportWrite.Output)"
    $ReportPath = (@($ReportWrite.Output -split '\r?\n') | ForEach-Object { ([string]$_).Trim() } | Where-Object { $_ -match '\.md$' } | Select-Object -Last 1)
    Assert-Path -Path $ReportPath -Label 'local report'
    $ReportHash = (Get-FileHash -LiteralPath $ReportPath -Algorithm SHA256).Hash.ToLowerInvariant()
    $TamperedReport = Join-Path (Split-Path -Parent $ReportPath) 'capability-gap-20000101-000000-abcdef.md'
    $TamperedText = [System.IO.File]::ReadAllText($ReportPath).TrimEnd() + [Environment]::NewLine + 'C:\private\file.txt' + [Environment]::NewLine
    [System.IO.File]::WriteAllText($TamperedReport, $TamperedText)
    $SendTampered = Invoke-DevKit -Arguments @(
        'report', '-Path', $ReportProject, '-ReportAction', 'send',
        '-ReportPath', $TamperedReport, '-SendTarget', 'local', '-Approve'
    )
    Write-Check -Condition ($SendTampered.ExitCode -ne 0) -Message 'tampered report content is refused'
    Write-Check -Condition ($SendTampered.Output -match 'unexpected data') -Message 'tampered report refusal explains the problem'
    Remove-Item -LiteralPath $TamperedReport -Force

    $ReportCore = Join-Path $TestRoot 'report-core'
    New-TestGitRepository -Path $ReportCore
    Set-TestConfig -Path (Join-Path $ReportProject '.devkit/config.json') -Mutate {
        param($Config)
        $Config.maintainer.coreRepository = $ReportCore
        $Config.maintainer.reportTarget = ''
        $Config.maintainer.reportRemote = 'https://example.invalid/devkit-core/issues'
    }

    $SendNoApprove = Invoke-DevKit -Arguments @(
        'report', '-Path', $ReportProject, '-ReportAction', 'send',
        '-ReportPath', $ReportPath, '-SendTarget', 'local'
    )
    Write-Check -Condition ($SendNoApprove.ExitCode -eq 3) -Message 'report send requires approval'
    Write-Check -Condition ($SendNoApprove.Output -match 'separate decision') -Message 'report send approval message is explicit'
    Assert-NoPath -Path (Join-Path $ReportCore 'reports/inbox') -Label 'unapproved local inbox'

    $SendLocal = Invoke-DevKit -Arguments @(
        'report', '-Path', $ReportProject, '-ReportAction', 'send',
        '-ReportPath', $ReportPath, '-SendTarget', 'local', '-Approve'
    )
    Write-Check -Condition ($SendLocal.ExitCode -eq 0) -Message "local report send succeeds: $($SendLocal.Output)"
    $LocalDestination = Join-Path $ReportCore ('reports/inbox/' + (Split-Path -Leaf $ReportPath))
    Assert-Path -Path $LocalDestination -Label 'local report inbox copy'
    $LocalHash = (Get-FileHash -LiteralPath $LocalDestination -Algorithm SHA256).Hash.ToLowerInvariant()
    Write-Check -Condition ($LocalHash -eq $ReportHash) -Message 'local report copy hash matches'
    Write-Check -Condition ($SendLocal.Output -match [regex]::Escape($ReportHash)) -Message 'local send prints the SHA-256 hash'
    $SendLocalAgain = Invoke-DevKit -Arguments @(
        'report', '-Path', $ReportProject, '-ReportAction', 'send',
        '-ReportPath', $ReportPath, '-SendTarget', 'local', '-Approve'
    )
    Write-Check -Condition ($SendLocalAgain.ExitCode -eq 0) -Message 'sending the same report twice is safe'

    $SendRemote = Invoke-DevKit -Arguments @(
        'report', '-Path', $ReportProject, '-ReportAction', 'send',
        '-ReportPath', $ReportPath, '-SendTarget', 'remote', '-Approve'
    )
    Write-Check -Condition ($SendRemote.ExitCode -eq 0) -Message "remote report prepare succeeds: $($SendRemote.Output)"
    Write-Check -Condition ($SendRemote.Output -match 'Nothing was uploaded') -Message 'remote send reports that nothing was uploaded'
    $IssuePath = $ReportPath -replace '\.md$', '.issue.md'
    Assert-Path -Path $IssuePath -Label 'sanitized issue body'
    $IssueText = [System.IO.File]::ReadAllText($IssuePath)
    Write-Check -Condition ($IssueText -match '^# DevKit report') -Message 'issue body has the report header'
    Write-Check -Condition (-not ($IssueText -match [regex]::Escape($ReportProject))) -Message 'issue body contains no project path'
    Write-Check -Condition (-not ($IssueText -match 'example\.invalid')) -Message 'issue body contains no remote URL'
    $ReportList = Invoke-DevKit -Arguments @('report', '-Path', $ReportProject, '-ReportAction', 'list')
    Write-Check -Condition ($ReportList.ExitCode -eq 0 -and $ReportList.Output -match [regex]::Escape((Split-Path -Leaf $ReportPath))) -Message 'report list shows the local report'
    Write-Check -Condition (-not ($ReportList.Output -match '\.issue\.md')) -Message 'report list hides prepared issue bodies'

    $RuntimeReportDefaults = [System.IO.File]::ReadAllText((Join-Path $script:RuntimeRoot 'runtime.json')) | ConvertFrom-Json
    $GhSuccessDir = Join-Path $TestRoot 'fake-gh-success'
    New-Item -ItemType Directory -Path $GhSuccessDir -Force | Out-Null
    $GhSuccessLines = @(
        '@echo off',
        'setlocal',
        'set "LOG=%~dp0gh-args.log"',
        'if exist "%LOG%" del "%LOG%"',
        ':loop',
        'if "%~1"=="" goto done',
        '>>"%LOG%" echo(%~1',
        'shift',
        'goto loop',
        ':done',
        'echo https://github.com/rrkroms/devkit-core/issues/1234',
        'exit /b 0'
    )
    Write-DevKitTextFile -Path (Join-Path $GhSuccessDir 'gh.cmd') -Content (($GhSuccessLines -join [Environment]::NewLine) + [Environment]::NewLine)
    $GhFailureDir = Join-Path $TestRoot 'fake-gh-failure'
    New-Item -ItemType Directory -Path $GhFailureDir -Force | Out-Null
    $GhFailureLines = @(
        '@echo off',
        'echo gh: authentication required. Run gh auth login. 1>&2',
        'exit /b 4'
    )
    Write-DevKitTextFile -Path (Join-Path $GhFailureDir 'gh.cmd') -Content (($GhFailureLines -join [Environment]::NewLine) + [Environment]::NewLine)
    $GhLogPath = Join-Path $GhSuccessDir 'gh-args.log'
    $SavedPath = $env:PATH

    try {
        $env:PATH = $GhSuccessDir + ';' + $SavedPath
        $SendOverride = Invoke-DevKit -Arguments @(
            'report', '-Path', $ReportProject, '-ReportAction', 'send',
            '-ReportPath', $ReportPath, '-SendTarget', 'remote', '-Approve'
        )
    }
    finally {
        $env:PATH = $SavedPath
    }
    Write-Check -Condition ($SendOverride.ExitCode -eq 0) -Message 'overridden remote target prepares a report'
    Write-Check -Condition ($SendOverride.Output -match 'not the packaged DevKit default') -Message 'override fallback explains why nothing was posted'
    Assert-NoPath -Path $GhLogPath -Label 'gh call for an overridden target'

    Set-TestConfig -Path (Join-Path $ReportProject '.devkit/config.json') -Mutate {
        param($Config)
        $Config.maintainer.reportRemote = [string]$RuntimeReportDefaults.reportRemote
        $Config.maintainer.reportTarget = ''
    }
    Remove-Item -LiteralPath $IssuePath -Force

    try {
        $env:PATH = $GhSuccessDir + ';' + $SavedPath
        $SendDefaultNoApprove = Invoke-DevKit -Arguments @(
            'report', '-Path', $ReportProject, '-ReportAction', 'send',
            '-ReportPath', $ReportPath, '-SendTarget', 'remote'
        )
    }
    finally {
        $env:PATH = $SavedPath
    }
    Write-Check -Condition ($SendDefaultNoApprove.ExitCode -ne 0) -Message 'default remote send without approval fails'
    Write-Check -Condition ($SendDefaultNoApprove.Output -match 'separate decision') -Message 'default remote approval message is explicit'
    Assert-NoPath -Path $GhLogPath -Label 'gh call without approval'
    Assert-NoPath -Path $IssuePath -Label 'issue body without approval'

    try {
        $env:PATH = $GhSuccessDir + ';' + $SavedPath
        $SendDefault = Invoke-DevKit -Arguments @(
            'report', '-Path', $ReportProject, '-ReportAction', 'send',
            '-ReportPath', $ReportPath, '-SendTarget', 'remote', '-Approve'
        )
    }
    finally {
        $env:PATH = $SavedPath
    }
    Write-Check -Condition ($SendDefault.ExitCode -eq 0) -Message "default remote send succeeds: $($SendDefault.Output)"
    Write-Check -Condition ($SendDefault.Output -match 'Submitted: https://github\.com/rrkroms/devkit-core/issues/1234') -Message 'default remote send returns the issue URL'
    Write-Check -Condition (-not ($SendDefault.Output -match 'Nothing was uploaded')) -Message 'submitted report is not reported as prepare-only'
    Assert-Path -Path $IssuePath -Label 'prepared issue body for gh'
    Assert-Path -Path $GhLogPath -Label 'gh invocation log'
    $ExpectedGhArgs = @(
        'issue', 'create',
        '--repo', [string]$RuntimeReportDefaults.reportRepo,
        '--title', 'capability-gap',
        '--body-file', $IssuePath
    )
    $ActualGhArgs = @(Get-Content -LiteralPath $GhLogPath | ForEach-Object { ([string]$_).Trim() })
    Write-Check -Condition (($ActualGhArgs -join '|') -eq ($ExpectedGhArgs -join '|')) -Message 'gh receives issue create with repo, kind and body file'

    try {
        $env:PATH = $GhFailureDir + ';' + $SavedPath
        $SendGhFailure = Invoke-DevKit -Arguments @(
            'report', '-Path', $ReportProject, '-ReportAction', 'send',
            '-ReportPath', $ReportPath, '-SendTarget', 'remote', '-Approve'
        )
    }
    finally {
        $env:PATH = $SavedPath
    }
    Write-Check -Condition ($SendGhFailure.ExitCode -eq 0) -Message 'a failed gh call still prepares the report'
    Write-Check -Condition ($SendGhFailure.Output -match 'could not create the issue') -Message 'gh failure fallback names the failure'
    Write-Check -Condition ($SendGhFailure.Output -match 'Prepared only') -Message 'gh failure fallback is prepare-only'
    Assert-Path -Path $IssuePath -Label 'issue body after a gh failure'

    Remove-Item -LiteralPath $GhLogPath -Force
    $MinimalPath = (Join-Path $env:SystemRoot 'System32') + ';' + $env:SystemRoot
    try {
        $env:PATH = $MinimalPath
        $SendNoGh = Invoke-DevKit -Arguments @(
            'report', '-Path', $ReportProject, '-ReportAction', 'send',
            '-ReportPath', $ReportPath, '-SendTarget', 'remote', '-Approve'
        )
    }
    finally {
        $env:PATH = $SavedPath
    }
    Write-Check -Condition ($SendNoGh.ExitCode -eq 0) -Message 'a missing gh still prepares the report'
    Write-Check -Condition ($SendNoGh.Output -match "not installed") -Message 'missing gh fallback names the tool'
    Write-Check -Condition ($SendNoGh.Output -match 'Prepared only') -Message 'missing gh fallback is prepare-only'
    Assert-NoPath -Path $GhLogPath -Label 'gh call without the tool on PATH'

    Remove-Item -LiteralPath $GhLogPath -Force -ErrorAction SilentlyContinue
    Set-TestConfig -Path (Join-Path $ReportProject '.devkit/config.json') -Mutate {
        param($Config)
        $Config.maintainer.reportRemote = ''
        $Config.maintainer.reportTarget = 'https://example.invalid/override'
    }
    try {
        $env:PATH = $GhSuccessDir + ';' + $SavedPath
        $SendTargetOverride = Invoke-DevKit -Arguments @(
            'report', '-Path', $ReportProject, '-ReportAction', 'send',
            '-ReportPath', $ReportPath, '-SendTarget', 'remote', '-Approve'
        )
    }
    finally {
        $env:PATH = $SavedPath
    }
    Write-Check -Condition ($SendTargetOverride.ExitCode -eq 0) -Message 'overridden reportTarget prepares a report'
    Write-Check -Condition ($SendTargetOverride.Output -match 'Prepared only') -Message 'overridden reportTarget is prepare-only'
    Assert-NoPath -Path $GhLogPath -Label 'gh call for an overridden reportTarget'

    Set-TestConfig -Path (Join-Path $ReportProject '.devkit/config.json') -Mutate {
        param($Config)
        $Config.maintainer.reportRemote = ''
        $Config.maintainer.reportTarget = ''
    }
    $SendNoRemote = Invoke-DevKit -Arguments @(
        'report', '-Path', $ReportProject, '-ReportAction', 'send',
        '-ReportPath', $ReportPath, '-SendTarget', 'remote', '-Approve'
    )
    Write-Check -Condition ($SendNoRemote.ExitCode -ne 0) -Message 'remote send without a target fails'
    Write-Check -Condition ($SendNoRemote.Output -match 'No remote report target') -Message 'missing remote target explains the problem'

    $OutsideReport = Join-Path $TestRoot 'outside-report.md'
    [System.IO.File]::WriteAllText($OutsideReport, "# Project DevKit report`r`n`r`n- Schema: 1`r`n")
    $SendOutside = Invoke-DevKit -Arguments @(
        'report', '-Path', $ReportProject, '-ReportAction', 'send',
        '-ReportPath', $OutsideReport, '-SendTarget', 'local', '-Approve'
    )
    Write-Check -Condition ($SendOutside.ExitCode -ne 0) -Message 'reports outside .devkit/reports are refused'
    Write-Check -Condition ($SendOutside.Output -match 'Only reports under') -Message 'outside report refusal explains the problem'

    Write-Host ''
    Write-Host 'Test: managed folders' -ForegroundColor Cyan
    $FolderProject = Join-Path $TestRoot 'folder-project'
    New-TestGitRepository -Path $FolderProject
    $FolderSource = Join-Path $TestRoot 'folder-source'
    New-Item -ItemType Directory -Path $FolderSource -Force | Out-Null
    [System.IO.File]::WriteAllText((Join-Path $FolderSource 'guide.md'), "# Folder guide`n")

    $FolderInit = Invoke-DevKit -Arguments @(
        'init', '-Path', $FolderProject,
        '-ProjectId', 'folder-project',
        '-ProjectName', 'Folder Project',
        '-WorkspaceKind', 'plain'
    )
    Write-Check -Condition ($FolderInit.ExitCode -eq 0) -Message "folder fixture initializes: $($FolderInit.Output)"

    Set-TestConfig -Path (Join-Path $FolderProject '.devkit/config.json') -Mutate {
        param($Config)
        $Config.folders = @(
            [pscustomobject]@{
                id       = 'docs'
                source   = $FolderSource
                target   = 'docs'
                exclude  = $true
                required = $true
            }
        )
    }

    $FolderSetup = Invoke-DevKit -Arguments @('setup', '-Path', $FolderProject)
    Write-Check -Condition ($FolderSetup.ExitCode -eq 0) -Message "folder setup succeeds: $($FolderSetup.Output)"
    Assert-Path -Path (Join-Path $FolderProject 'docs/guide.md') -Label 'folder link resolves'
    Assert-Content -Path (Join-Path $FolderProject 'docs/guide.md') -Pattern 'Folder guide' -Label 'folder link content'

    $FutureFile = Join-Path $FolderProject 'docs/future/new.md'
    New-Item -ItemType Directory -Path (Split-Path -Parent $FutureFile) -Force | Out-Null
    [System.IO.File]::WriteAllText($FutureFile, "future content`n")
    Assert-Path -Path (Join-Path $FolderSource 'future/new.md') -Label 'new subfolder is visible in the source'

    $FolderSetupAgain = Invoke-DevKit -Arguments @('setup', '-Path', $FolderProject)
    Write-Check -Condition ($FolderSetupAgain.ExitCode -eq 0) -Message 'folder setup is idempotent'
    Assert-Path -Path (Join-Path $FolderSource 'future/new.md') -Label 'new content survives setup'

    $FolderValidate = Invoke-DevKit -Arguments @('validate', '-Path', $FolderProject)
    Write-Check -Condition ($FolderValidate.ExitCode -eq 0) -Message "folder validate succeeds: $($FolderValidate.Output)"

    $FolderExclude = Get-TestExcludeText -RepositoryPath $FolderProject
    Write-Check -Condition ($FolderExclude -match [regex]::Escape('/docs')) -Message 'folder target is excluded'
    [System.IO.File]::WriteAllText((Join-Path $FolderProject 'project-file.txt'), "folder project content`n")
    Invoke-TestGit -RepositoryPath $FolderProject -Arguments @('add', 'project-file.txt') | Out-Null
    Invoke-TestGit -RepositoryPath $FolderProject -Arguments @('-c', 'user.name=DevKit', '-c', 'user.email=devkit@example.invalid', 'commit', '-m', 'Add folder project file') | Out-Null
    if ($LASTEXITCODE -ne 0) {
        throw 'Could not commit the project file in the folder test repository.'
    }
    $FolderStatus = Get-TestGitStatus -RepositoryPath $FolderProject
    Write-Check -Condition ([string]::IsNullOrWhiteSpace($FolderStatus)) -Message "folder target is not visible to git status: $FolderStatus"

    Set-TestConfig -Path (Join-Path $FolderProject '.devkit/config.json') -Mutate {
        param($Config)
        $Config.folders = @(
            [pscustomobject]@{
                id       = 'docs'
                source   = (Join-Path $TestRoot 'missing-folder-source')
                target   = 'docs'
                exclude  = $true
                required = $false
            }
        )
    }
    $OptionalFolderSetup = Invoke-DevKit -Arguments @('setup', '-Path', $FolderProject)
    Write-Check -Condition ($OptionalFolderSetup.ExitCode -eq 0) -Message 'optional missing folder source only warns'
    Write-Check -Condition ($OptionalFolderSetup.Output -match 'Folder ''docs'' source is missing') -Message 'optional missing folder warning names the folder'

    Set-TestConfig -Path (Join-Path $FolderProject '.devkit/config.json') -Mutate {
        param($Config)
        $Config.folders = @(
            [pscustomobject]@{
                id       = 'escape'
                source   = $FolderSource
                target   = '../outside-folder'
                exclude  = $true
                required = $true
            }
        )
    }
    $OutsideFolderSetup = Invoke-DevKit -Arguments @('setup', '-Path', $FolderProject)
    Write-Check -Condition ($OutsideFolderSetup.ExitCode -ne 0) -Message 'folder target outside the workspace is rejected'
    Write-Check -Condition ($OutsideFolderSetup.Output -match 'outside the workspace root') -Message 'outside folder target explains the problem'

    Set-TestConfig -Path (Join-Path $FolderProject '.devkit/config.json') -Mutate {
        param($Config)
        $Config.folders = @(
            [pscustomobject]@{
                id       = 'git-metadata'
                source   = $FolderSource
                target   = 'api/.git/hooks'
                exclude  = $true
                required = $true
            }
        )
    }
    $GitMetadataFolderSetup = Invoke-DevKit -Arguments @('setup', '-Path', $FolderProject)
    Write-Check -Condition ($GitMetadataFolderSetup.ExitCode -ne 0) -Message 'folder target inside .git is rejected'
    Write-Check -Condition ($GitMetadataFolderSetup.Output -match 'Git metadata directory') -Message 'git metadata target explains the problem'

    $Uploads = Join-Path $FolderProject 'uploads'
    New-Item -ItemType Directory -Path $Uploads -Force | Out-Null
    [System.IO.File]::WriteAllText((Join-Path $Uploads 'incoming.txt'), "upload content`n")
    Set-TestConfig -Path (Join-Path $FolderProject '.devkit/config.json') -Mutate {
        param($Config)
        $Config.folders = @(
            [pscustomobject]@{
                id       = 'uploads'
                mode     = 'manage'
                target   = 'uploads'
                exclude  = $true
                required = $true
            }
        )
    }
    $ManageSetup = Invoke-DevKit -Arguments @('setup', '-Path', $FolderProject)
    Write-Check -Condition ($ManageSetup.ExitCode -eq 0) -Message "manage folder setup succeeds: $($ManageSetup.Output)"
    $UploadsItem = Get-Item -LiteralPath $Uploads -Force
    Write-Check -Condition (-not ($UploadsItem.Attributes -band [System.IO.FileAttributes]::ReparsePoint)) -Message 'manage mode does not create a link'
    $ManageExclude = Get-TestExcludeText -RepositoryPath $FolderProject
    Write-Check -Condition ($ManageExclude -match [regex]::Escape('/uploads')) -Message 'managed folder target is excluded'
    $ManageValidate = Invoke-DevKit -Arguments @('validate', '-Path', $FolderProject)
    Write-Check -Condition ($ManageValidate.ExitCode -eq 0) -Message "manage folder validate succeeds: $($ManageValidate.Output)"

    Set-TestConfig -Path (Join-Path $FolderProject '.devkit/config.json') -Mutate {
        param($Config)
        $Config.folders = @(
            [pscustomobject]@{
                id       = 'uploads'
                mode     = 'manage'
                target   = 'missing-managed-folder'
                exclude  = $true
                required = $true
            }
        )
    }
    $ManageMissing = Invoke-DevKit -Arguments @('setup', '-Path', $FolderProject)
    Write-Check -Condition ($ManageMissing.ExitCode -ne 0) -Message 'required managed folder target must exist'
    Write-Check -Condition ($ManageMissing.Output -match 'target is missing') -Message 'missing managed target explains the problem'

    $TrackedUploads = Join-Path $FolderProject 'tracked-uploads'
    New-Item -ItemType Directory -Path $TrackedUploads -Force | Out-Null
    [System.IO.File]::WriteAllText((Join-Path $TrackedUploads 'tracked.txt'), "tracked content`n")
    Invoke-TestGit -RepositoryPath $FolderProject -Arguments @('add', 'tracked-uploads') | Out-Null
    Invoke-TestGit -RepositoryPath $FolderProject -Arguments @('-c', 'user.name=DevKit', '-c', 'user.email=devkit@example.invalid', 'commit', '-m', 'Track an upload folder') | Out-Null
    if ($LASTEXITCODE -ne 0) {
        throw 'Could not commit the tracked upload folder.'
    }
    Set-TestConfig -Path (Join-Path $FolderProject '.devkit/config.json') -Mutate {
        param($Config)
        $Config.folders = @(
            [pscustomobject]@{
                id       = 'tracked-uploads'
                mode     = 'manage'
                target   = 'tracked-uploads'
                exclude  = $true
                required = $true
            }
        )
    }
    $TrackedManage = Invoke-DevKit -Arguments @('setup', '-Path', $FolderProject)
    Write-Check -Condition ($TrackedManage.ExitCode -eq 4) -Message 'manage mode refuses a tracked target with exit code 4'
    Write-Check -Condition ($TrackedManage.Output -match 'Refusing to replace tracked path') -Message 'tracked managed target explains the refusal'

    Set-TestConfig -Path (Join-Path $FolderProject '.devkit/config.json') -Mutate {
        param($Config)
        $Config.folders = @(
            [pscustomobject]@{
                id       = 'uploads'
                mode     = 'manage'
                source   = $FolderSource
                target   = 'uploads'
                required = $true
            }
        )
    }
    $ManageWithSource = Invoke-DevKit -Arguments @('validate', '-Path', $FolderProject)
    Write-Check -Condition ($ManageWithSource.ExitCode -ne 0) -Message 'manage mode rejects source'
    Write-Check -Condition ($ManageWithSource.Output -match 'must not define source') -Message 'manage source error explains the rule'

    Set-TestConfig -Path (Join-Path $FolderProject '.devkit/config.json') -Mutate {
        param($Config)
        $Config.folders = @(
            [pscustomobject]@{
                id       = 'docs'
                mode     = 'copy'
                source   = $FolderSource
                target   = 'docs'
                required = $true
            }
        )
    }
    $BadMode = Invoke-DevKit -Arguments @('validate', '-Path', $FolderProject)
    Write-Check -Condition ($BadMode.ExitCode -ne 0) -Message 'unsupported folder mode is rejected'
    Write-Check -Condition ($BadMode.Output -match 'invalid mode') -Message 'invalid folder mode explains the problem'

    Set-TestConfig -Path (Join-Path $FolderProject '.devkit/config.json') -Mutate {
        param($Config)
        $Config.folders = @(
            [pscustomobject]@{ id = 'outer'; source = $FolderSource; target = 'outer'; required = $false },
            [pscustomobject]@{ id = 'inner'; source = $FolderSource; target = 'outer/inner'; required = $false }
        )
    }
    $NestedFolders = Invoke-DevKit -Arguments @('validate', '-Path', $FolderProject)
    Write-Check -Condition ($NestedFolders.ExitCode -ne 0) -Message 'nested folder targets are rejected'
    Write-Check -Condition ($NestedFolders.Output -match 'overlapping targets') -Message 'nested folder targets explain the problem'

    $FolderRepository = Join-Path $FolderProject 'api'
    New-TestGitRepository -Path $FolderRepository
    Set-TestConfig -Path (Join-Path $FolderProject '.devkit/config.json') -Mutate {
        param($Config)
        $Config.repositories = @(
            [pscustomobject]@{ id = 'api'; path = 'api'; kind = 'git'; required = $true }
        )
        $Config.folders = @(
            [pscustomobject]@{
                id       = 'api-docs'
                source   = $FolderSource
                target   = 'api/docs'
                exclude  = $true
                required = $true
            }
        )
    }
    $RepositoryFolderSetup = Invoke-DevKit -Arguments @('setup', '-Path', $FolderProject)
    Write-Check -Condition ($RepositoryFolderSetup.ExitCode -eq 0) -Message "folder inside a repository succeeds: $($RepositoryFolderSetup.Output)"
    Assert-Path -Path (Join-Path $FolderRepository 'docs/guide.md') -Label 'folder link inside the repository'
    $RepositoryFolderExclude = Get-TestExcludeText -RepositoryPath $FolderRepository
    Write-Check -Condition ($RepositoryFolderExclude -match [regex]::Escape('/docs')) -Message 'folder inside a repository is excluded there'
    $RepositoryFolderValidate = Invoke-DevKit -Arguments @('validate', '-Path', $FolderProject)
    Write-Check -Condition ($RepositoryFolderValidate.ExitCode -eq 0) -Message "folder inside a repository validates: $($RepositoryFolderValidate.Output)"

    Set-TestConfig -Path (Join-Path $FolderProject '.devkit/config.json') -Mutate {
        param($Config)
        $Config.folders = @(
            [pscustomobject]@{
                id       = 'api-link'
                source   = $FolderSource
                target   = 'api'
                exclude  = $true
                required = $true
            }
        )
    }
    $RepositoryConflict = Invoke-DevKit -Arguments @('setup', '-Path', $FolderProject)
    Write-Check -Condition ($RepositoryConflict.ExitCode -ne 0) -Message 'folder target cannot replace a configured repository'
    Write-Check -Condition ($RepositoryConflict.Output -match 'configured repository path') -Message 'repository conflict explains the problem'

    Set-TestConfig -Path (Join-Path $FolderProject '.devkit/config.json') -Mutate {
        param($Config)
        $Config.repositories = @()
        $Config.privateData.docs = [pscustomobject]@{
            source   = '.devkit/private/docs'
            target   = 'docs/private'
            required = $false
        }
        $Config.folders = @(
            [pscustomobject]@{
                id       = 'docs'
                source   = $FolderSource
                target   = 'docs'
                exclude  = $true
                required = $true
            }
        )
    }
    $PrivateConflict = Invoke-DevKit -Arguments @('setup', '-Path', $FolderProject)
    Write-Check -Condition ($PrivateConflict.ExitCode -ne 0) -Message 'folder target cannot overlap a private-data target'
    Write-Check -Condition ($PrivateConflict.Output -match 'overlaps a private-data target') -Message 'private-data conflict explains the problem'

    $SingleFileSource = Join-Path $TestRoot 'folder-single-file.md'
    [System.IO.File]::WriteAllText($SingleFileSource, "# Single file`n")
    Set-TestConfig -Path (Join-Path $FolderProject '.devkit/config.json') -Mutate {
        param($Config)
        $Config.repositories = @()
        $Config.privateData.docs = $null
        $Config.folders = @(
            [pscustomobject]@{
                id       = 'single-file'
                source   = $SingleFileSource
                target   = 'single-file.md'
                exclude  = $true
                required = $true
            }
        )
    }
    $FileFolderSetup = Invoke-DevKit -Arguments @('setup', '-Path', $FolderProject)
    Write-Check -Condition ($FileFolderSetup.ExitCode -eq 0) -Message "single-file folder setup succeeds: $($FileFolderSetup.Output)"
    Assert-Content -Path (Join-Path $FolderProject 'single-file.md') -Pattern 'Single file' -Label 'single-file link content'
    $FileFolderExclude = Get-TestExcludeText -RepositoryPath $FolderProject
    Write-Check -Condition ($FileFolderExclude -match [regex]::Escape('/single-file.md')) -Message 'single-file target is excluded'
    $FileFolderValidate = Invoke-DevKit -Arguments @('validate', '-Path', $FolderProject)
    Write-Check -Condition ($FileFolderValidate.ExitCode -eq 0) -Message "single-file folder validate succeeds: $($FileFolderValidate.Output)"

    Write-Host ''
    Write-Host 'Test: superproject' -ForegroundColor Cyan
    $SuperChild = Join-Path $TestRoot 'super-child-source'
    New-TestGitRepository -Path $SuperChild
    [System.IO.File]::WriteAllText((Join-Path $SuperChild 'README.md'), "# Super child`n")
    Invoke-TestGit -RepositoryPath $SuperChild -Arguments @('add', '.') | Out-Null
    Invoke-TestGit -RepositoryPath $SuperChild -Arguments @('-c', 'user.name=DevKit', '-c', 'user.email=devkit@example.invalid', 'commit', '-m', 'Initial child') | Out-Null
    if ($LASTEXITCODE -ne 0) {
        throw 'Could not create the superproject child commit.'
    }

    $Super = Join-Path $TestRoot 'super-project'
    New-TestGitRepository -Path $Super
    Invoke-TestGit -RepositoryPath $Super -Arguments @('-c', 'protocol.file.allow=always', 'submodule', 'add', $SuperChild, 'child') | Out-Null
    if ($LASTEXITCODE -ne 0) {
        throw 'Could not add the test submodule.'
    }
    Invoke-TestGit -RepositoryPath $Super -Arguments @('-c', 'user.name=DevKit', '-c', 'user.email=devkit@example.invalid', 'commit', '-m', 'Add test submodule') | Out-Null
    if ($LASTEXITCODE -ne 0) {
        throw 'Could not commit the test submodule.'
    }

    $SuperInit = Invoke-DevKit -Arguments @(
        'init', '-Path', $Super,
        '-ProjectId', 'super-project',
        '-ProjectName', 'Super Project',
        '-WorkspaceKind', 'superproject'
    )
    Write-Check -Condition ($SuperInit.ExitCode -eq 0) -Message "superproject init succeeds: $($SuperInit.Output)"
    Set-TestConfig -Path (Join-Path $Super '.devkit/config.json') -Mutate {
        param($Config)
        $Config.workspace.kind = 'superproject'
        $Config.repositories = @(
            [pscustomobject]@{ id = 'child'; path = 'child'; kind = 'submodule'; required = $true }
        )
    }
    $SuperProfileDir = Join-Path $Super '.devkit/profile/repos/child'
    New-Item -ItemType Directory -Path $SuperProfileDir -Force | Out-Null
    [System.IO.File]::WriteAllText((Join-Path $SuperProfileDir 'AGENTS.md'), "# Child profile`n`nRead the root AGENTS.md first.`n")

    $SuperSetup = Invoke-DevKit -Arguments @('setup', '-Path', $Super)
    Write-Check -Condition ($SuperSetup.ExitCode -eq 0) -Message "superproject setup succeeds: $($SuperSetup.Output)"
    $SuperValidate = Invoke-DevKit -Arguments @('validate', '-Path', $Super)
    Write-Check -Condition ($SuperValidate.ExitCode -eq 0) -Message "superproject validate succeeds: $($SuperValidate.Output)"
    Assert-Path -Path (Join-Path $Super 'child/AGENTS.md') -Label 'submodule AGENTS.md'
    Assert-Content -Path (Join-Path $Super 'child/AGENTS.md') -Pattern 'Child profile' -Label 'submodule profile content'
    $SuperChildExclude = Get-TestExcludeText -RepositoryPath (Join-Path $Super 'child')
    Write-Check -Condition ($SuperChildExclude -match [regex]::Escape('/AGENTS.md')) -Message 'submodule excludes its AGENTS.md'

    [System.IO.File]::WriteAllText((Join-Path $Super 'project-file.txt'), "superproject content`n")
    Invoke-TestGit -RepositoryPath $Super -Arguments @('add', 'project-file.txt') | Out-Null
    Invoke-TestGit -RepositoryPath $Super -Arguments @('-c', 'user.name=DevKit', '-c', 'user.email=devkit@example.invalid', 'commit', '-m', 'Add superproject file') | Out-Null
    if ($LASTEXITCODE -ne 0) {
        throw 'Could not commit the project file in the superproject.'
    }
    $SuperStatus = Get-TestGitStatus -RepositoryPath $Super
    Write-Check -Condition ([string]::IsNullOrWhiteSpace($SuperStatus)) -Message "superproject managed paths are not visible to git status: $SuperStatus"

    Write-Host ''
    Write-Host 'Test: force replacement backup' -ForegroundColor Cyan
    $BackupProject = Join-Path $TestRoot 'backup-project'
    New-Item -ItemType Directory -Path $BackupProject -Force | Out-Null
    $BackupInit = Invoke-DevKit -Arguments @('init', '-Path', $BackupProject, '-ProjectId', 'backup-project')
    Write-Check -Condition ($BackupInit.ExitCode -eq 0) -Message "backup fixture initializes: $($BackupInit.Output)"
    [System.IO.File]::WriteAllText((Join-Path $BackupProject 'AGENTS.md'), "user-owned content`n")
    $NoForce = Invoke-DevKit -Arguments @('setup', '-Path', $BackupProject)
    Write-Check -Condition ($NoForce.ExitCode -eq 4) -Message 'setup refuses to replace a regular file without -Force with exit code 4'
    Write-Check -Condition ($NoForce.Output -match 'Rerun with -Force') -Message 'setup explains the -Force requirement'

    $BackupRoot = Join-Path $BackupProject '.devkit/backups'
    $Forced = Invoke-DevKit -Arguments @('setup', '-Path', $BackupProject, '-Force')
    Write-Check -Condition ($Forced.ExitCode -eq 0) -Message "setup -Force succeeds: $($Forced.Output)"
    $BackupFiles = @(Get-ChildItem -LiteralPath $BackupRoot -Recurse -File -Filter 'AGENTS.md' -ErrorAction SilentlyContinue)
    Write-Check -Condition ($BackupFiles.Count -ge 1) -Message 'replaced file is backed up in .devkit/backups'
    if ($BackupFiles.Count -ge 1) {
        $BackupText = [System.IO.File]::ReadAllText($BackupFiles[0].FullName)
        Write-Check -Condition ($BackupText -match 'user-owned content') -Message 'backup contains the original content'
    }
    $ForcedValidate = Invoke-DevKit -Arguments @('validate', '-Path', $BackupProject)
    Write-Check -Condition ($ForcedValidate.ExitCode -eq 0) -Message 'validate passes after forced replacement'

    Write-Host ''
    Write-Host 'Test: invalid input' -ForegroundColor Cyan
    $Bad = Join-Path $TestRoot 'bad-project'
    New-Item -ItemType Directory -Path $Bad -Force | Out-Null
    $BadId = Invoke-DevKit -Arguments @('init', '-Path', $Bad, '-ProjectId', 'Bad_ID')
    Write-Check -Condition ($BadId.ExitCode -ne 0) -Message 'invalid project id is rejected'
    Write-Check -Condition ($BadId.Output -match 'invalid') -Message 'invalid project id explains the problem'

    $BadPrivate = Invoke-DevKit -Arguments @('init', '-Path', $Bad, '-ProjectId', 'bad-project', '-PrivateData', 'uploads')
    Write-Check -Condition ($BadPrivate.ExitCode -ne 0) -Message 'unknown private-data option is rejected'

    $BadConfigProject = Join-Path $TestRoot 'bad-config-project'
    New-Item -ItemType Directory -Path $BadConfigProject -Force | Out-Null
    $BadConfigInit = Invoke-DevKit -Arguments @('init', '-Path', $BadConfigProject, '-ProjectId', 'bad-config-project')
    Write-Check -Condition ($BadConfigInit.ExitCode -eq 0) -Message 'bad-config fixture initializes'
    Set-TestConfig -Path (Join-Path $BadConfigProject '.devkit/config.json') -Mutate {
        param($Config)
        $Config.repositories = @(
            [pscustomobject]@{ id = 'dup'; path = 'one'; kind = 'directory'; required = $false },
            [pscustomobject]@{ id = 'dup'; path = 'two'; kind = 'directory'; required = $false }
        )
    }
    $BadConfigValidate = Invoke-DevKit -Arguments @('validate', '-Path', $BadConfigProject)
    Write-Check -Condition ($BadConfigValidate.ExitCode -ne 0) -Message 'duplicate repository ids are rejected'
    Write-Check -Condition ($BadConfigValidate.Output -match 'duplicate repository id') -Message 'duplicate repository id explains the problem'

    Set-TestConfig -Path (Join-Path $BadConfigProject '.devkit/config.json') -Mutate {
        param($Config)
        $Config.repositories = @()
        $Config.folders = @(
            [pscustomobject]@{ id = 'one'; source = 'one'; target = 'same'; required = $false },
            [pscustomobject]@{ id = 'two'; source = 'two'; target = 'same'; required = $false }
        )
    }
    $BadFolderValidate = Invoke-DevKit -Arguments @('validate', '-Path', $BadConfigProject)
    Write-Check -Condition ($BadFolderValidate.ExitCode -ne 0) -Message 'duplicate folder targets are rejected'
    Write-Check -Condition ($BadFolderValidate.Output -match 'duplicate folder target') -Message 'duplicate folder target explains the problem'

    Set-TestConfig -Path (Join-Path $BadConfigProject '.devkit/config.json') -Mutate {
        param($Config)
        $Config.folders = @(
            [pscustomobject]@{ id = 'no-source'; target = 'docs'; required = $false }
        )
    }
    $NoSourceValidate = Invoke-DevKit -Arguments @('validate', '-Path', $BadConfigProject)
    Write-Check -Condition ($NoSourceValidate.ExitCode -ne 0) -Message 'link folder without source is rejected'
    Write-Check -Condition ($NoSourceValidate.Output -match 'missing source') -Message 'missing folder source explains the problem'

    Set-TestConfig -Path (Join-Path $BadConfigProject '.devkit/config.json') -Mutate {
        param($Config)
        $Config.folders = @(
            [pscustomobject]@{ id = 'no-target'; source = 'source'; required = $false }
        )
    }
    $NoTargetValidate = Invoke-DevKit -Arguments @('validate', '-Path', $BadConfigProject)
    Write-Check -Condition ($NoTargetValidate.ExitCode -ne 0) -Message 'folder without target is rejected'
    Write-Check -Condition ($NoTargetValidate.Output -match 'missing target') -Message 'missing folder target explains the problem'

    Set-TestConfig -Path (Join-Path $BadConfigProject '.devkit/config.json') -Mutate {
        param($Config)
        $Config.folders = @()
        $Config.maintainer.reportRemote = 'ftp://example.invalid/reports'
    }
    $BadRemoteValidate = Invoke-DevKit -Arguments @('validate', '-Path', $BadConfigProject)
    Write-Check -Condition ($BadRemoteValidate.ExitCode -ne 0) -Message 'non-HTTP reportRemote is rejected'
    Write-Check -Condition ($BadRemoteValidate.Output -match 'reportRemote must be an http') -Message 'reportRemote validation explains the problem'

    Write-Host ''
    Write-Host 'Test: doctor maintainer checks' -ForegroundColor Cyan
    Set-TestConfig -Path (Join-Path $Plain '.devkit/config.json') -Mutate {
        param($Config)
        $Config.maintainer.coreRepository = Join-Path $TestRoot 'missing-core'
        $Config.maintainer.reportTarget = Join-Path $TestRoot 'missing-inbox'
    }
    $MaintainerDoctor = Invoke-DevKit -Arguments @('doctor', '-Path', $Plain)
    Write-Check -Condition ($MaintainerDoctor.ExitCode -eq 0) -Message 'doctor passes with missing maintainer paths'
    Write-Check -Condition ($MaintainerDoctor.Output -match 'maintainer\.coreRepository points to a missing') -Message 'doctor warns about a missing core repository'
    Write-Check -Condition ($MaintainerDoctor.Output -match 'maintainer\.reportTarget points to a missing') -Message 'doctor warns about a missing report target'

    Write-Host ''
    Write-Host 'Test: doctor on an uninitialized folder' -ForegroundColor Cyan
    $Empty = Join-Path $TestRoot 'empty-project'
    New-Item -ItemType Directory -Path $Empty -Force | Out-Null
    $EmptyDoctor = Invoke-DevKit -Arguments @('doctor', '-Path', $Empty)
    Write-Check -Condition ($EmptyDoctor.ExitCode -eq 0) -Message 'doctor passes on an uninitialized folder'
    Write-Check -Condition ($EmptyDoctor.Output -match 'not initialized') -Message 'doctor reports an uninitialized project'

    Write-Host ''
    Write-Host 'Test: exit code mapping' -ForegroundColor Cyan
    $NoGitBin = Join-Path $TestRoot 'no-git-bin'
    New-Item -ItemType Directory -Path $NoGitBin -Force | Out-Null
    $SavedPath = $env:PATH
    $env:PATH = $NoGitBin
    try {
        $NoGitInit = Invoke-DevKit -Arguments @('init', '-Path', $TestRoot, '-ProjectId', 'no-git-probe')
        Write-Check -Condition ($NoGitInit.ExitCode -eq 5) -Message 'init without Git exits 5'
        Write-Check -Condition ($NoGitInit.Output -match 'Git was not found') -Message 'missing Git message is explicit'
    }
    finally {
        $env:PATH = $SavedPath
    }

    $Reinit = Invoke-DevKit -Arguments @('init', '-Path', $Plain)
    Write-Check -Condition ($Reinit.ExitCode -eq 4) -Message 'init refuses an existing config without -Force with exit code 4'
    Write-Check -Condition ($Reinit.Output -match 'already initialized') -Message 're-init refusal explains the -Force requirement'
    $UsageError = Invoke-DevKit -Arguments @('private', '-Path', $Plain, '-PrivateAction', 'collect')
    Write-Check -Condition ($UsageError.ExitCode -eq 1) -Message 'usage errors still exit 1'

    Write-Host ''
    Write-Host 'Test: documentation consistency' -ForegroundColor Cyan
    $DocRoot = Join-Path $DevKitRoot 'docs'
    $DocFiles = @(
        (Join-Path $DevKitRoot 'README.md'),
        (Join-Path $DevKitRoot 'CHANGELOG.md')
    )
    $DocFiles += @(Get-ChildItem -LiteralPath $DocRoot -Filter '*.md' -File | Sort-Object Name | ForEach-Object { $_.FullName })
    $DocText = (@($DocFiles | ForEach-Object { [System.IO.File]::ReadAllText($_) }) -join "`n")
    $StaleDocText = @(
        '%USERPROFILE%\.devkit',
        'DEVKIT_HOME',
        'DEVKIT_CORE_REPOSITORY',
        'DEVKIT_BACKUP_ROOT',
        'bootstrap/Install-DevKit.ps1',
        'engine.mode = "global"',
        '"mode": "vendored"',
        '"schemaVersion": 1',
        'never posts',
        'never deletes the original'
    )
    foreach ($Stale in $StaleDocText) {
        Write-Check -Condition (-not $DocText.Contains($Stale)) -Message "docs do not mention '$Stale'"
    }
    Write-Check -Condition ($DocText.Contains('devkit update')) -Message 'docs document devkit update'
    Write-Check -Condition ($DocText.Contains('devkit skills')) -Message 'docs document devkit skills'
    Write-Check -Condition ($DocText.Contains('skills/lock.json')) -Message 'docs document the skill lock'
    Write-Check -Condition ($DocText.Contains('entry-folder')) -Message 'docs describe the private entry-folder link'
    Write-Check -Condition ($DocText.Contains('Exit codes')) -Message 'docs contain the exit-code table'

    $AgentTemplatePaths = @(
        (Join-Path $DevKitRoot 'templates/AGENTS.core.md'),
        (Join-Path $DevKitRoot 'templates/agents/project-devkit.md'),
        (Join-Path $DevKitRoot 'templates/openclaude/agents/project-devkit.md')
    )
    foreach ($AgentTemplatePath in $AgentTemplatePaths) {
        Assert-Path -Path $AgentTemplatePath -Label "agent template $([System.IO.Path]::GetFileName($AgentTemplatePath))"
    }
    $AgentText = (@($AgentTemplatePaths | ForEach-Object { [System.IO.File]::ReadAllText($_) }) -join "`n")
    Write-Check -Condition ($AgentText.Contains('devkit git -Path')) -Message 'agent templates use the devkit git command'
    Write-Check -Condition ($AgentText.Contains('DEVKIT_RUNTIME_ROOT')) -Message 'agent templates explain the runtime fallback'
    Write-Check -Condition ($AgentText.Contains('roms install devkit')) -Message 'agent templates document the system update'
    Write-Check -Condition ($AgentText.Contains('devkit skills -Path <project> -SkillAction list|add|remove|status')) -Message 'agent templates use the literal skills command'
    Write-Check -Condition ($AgentText.Contains('-PrivateAction prune')) -Message 'agent templates use the literal private prune action'
    Write-Check -Condition ($AgentText.Contains('-PrivateAction restore')) -Message 'agent templates use the literal private restore action'
    Write-Check -Condition ($AgentText.Contains('-PrivateAction verify')) -Message 'agent templates use the literal private verify action'
    Write-Check -Condition ($AgentText.Contains('devkit report -ReportAction send')) -Message 'agent templates use the literal report send action'
    Write-Check -Condition (-not ($AgentText -match '`devkit skills (list|add|remove|status)`')) -Message 'agent templates do not use skills shorthand'
    Write-Check -Condition (-not ($AgentText -match '`private (prune|restore|verify)`')) -Message 'agent templates do not use private shorthand'
    Write-Check -Condition (-not ($AgentText -match '`report send`')) -Message 'agent templates do not use report send shorthand'
    Write-Check -Condition (-not ($AgentText -match 'devkit-git` from `PATH`|devkit-git from PATH')) -Message 'agent templates do not claim devkit-git is on PATH'
    Write-Check -Condition (-not ($AgentText -match '(?m)^\s*devkit-git\s+--devkit-project')) -Message 'agent templates do not call a bare devkit-git command'
    Write-Check -Condition (-not ($AgentText -match '(?m)^\s*devkit\.ps1\s+(private|report|setup|validate|doctor|update|skills|version|git)')) -Message 'agent templates do not call a bare devkit.ps1 command'
    Write-Check -Condition (-not ($DocText -match '(?m)^\s*devkit-git\s+--devkit-project')) -Message 'docs do not call a bare devkit-git command'
    Write-Check -Condition (-not ($DocText -match '(?m)^\s*devkit\.ps1\s+(private|report|setup|validate|doctor|update|skills|version|git)')) -Message 'docs do not call a bare devkit.ps1 command'

    $DocIndex = [System.IO.File]::ReadAllText((Join-Path $DocRoot 'README.md'))
    foreach ($DocName in @('GETTING-STARTED.md', 'COMMANDS.md', 'CONFIGURATION.md', 'ARCHITECTURE.md', 'PRIVATE-DATA.md', 'TROUBLESHOOTING.md')) {
        Write-Check -Condition ($DocIndex.Contains($DocName)) -Message "docs index links $DocName"
        Assert-Path -Path (Join-Path $DocRoot $DocName) -Label "documentation file $DocName"
    }

    $ExampleConfigs = @(Get-ChildItem -LiteralPath (Join-Path $DevKitRoot 'examples') -Filter 'config.json' -Recurse -File)
    Write-Check -Condition ($ExampleConfigs.Count -ge 5) -Message 'examples include every supported project shape'
    foreach ($ExampleConfig in $ExampleConfigs) {
        $Example = [System.IO.File]::ReadAllText($ExampleConfig.FullName) | ConvertFrom-Json
        Write-Check -Condition ([int]$Example.schemaVersion -eq 2) -Message "example $($ExampleConfig.Directory.Name) uses schema 2"
        Write-Check -Condition ([string]$Example.engine.mode -eq 'system') -Message "example $($ExampleConfig.Directory.Name) uses the system engine"
        Write-Check -Condition (-not [string]::IsNullOrWhiteSpace([string]$Example.engine.version)) -Message "example $($ExampleConfig.Directory.Name) records an engine version"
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
