# DevKit test suite: Package

    Write-Host 'Test: version' -ForegroundColor Cyan
    $VersionResult = Invoke-DevKit -Arguments @('version')
    Write-Check -Condition ($VersionResult.ExitCode -eq 0) -Message 'version command succeeds'
    Write-Check -Condition ($VersionResult.Output.Trim() -match '^\d+\.\d+\.\d+(?:-[0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*)?(?:\+[0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*)?$') -Message 'version prints a semantic version'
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

    $PackagedToolRegistryPath = Join-Path $script:RuntimeRoot 'templates/tools.json'
    Assert-Path -Path $PackagedToolRegistryPath -Label 'packaged source tool registry'
    $PackagedToolRegistry = Read-DevKitToolRegistry -EngineRoot $script:RuntimeRoot -Path $PackagedToolRegistryPath
    Write-Check -Condition ($PackagedToolRegistry.schema -eq 1) -Message 'packaged tool registry uses schema 1'
    Write-Check -Condition ($ZipEntries -contains 'templates/tools.json') -Message 'package carries templates/tools.json'
    Write-Check -Condition ($ZipEntries -contains 'src/Lib/Inventory.ps1') -Message 'package carries the inventory engine'
    Write-Check -Condition ($ZipEntries -contains 'src/Lib/Sync.ps1') -Message 'package carries the sync engine'
    Write-Check -Condition ($ZipEntries -contains 'src/Lib/SyncReset.ps1') -Message 'package carries the scoped sync reset engine'
    Write-Check -Condition ($ZipEntries -contains 'src/Lib/SyncBranch.ps1') -Message 'package carries the sync branch engine'
    Write-Check -Condition ($ZipEntries -contains 'src/Commands/Invoke-DevKitInventory.ps1') -Message 'package carries the inventory command'
    $TemplateReparsePoints = @(Get-ChildItem -LiteralPath (Join-Path $script:RuntimeRoot 'templates') -Recurse -Force |
            Where-Object { $_.Attributes -band [System.IO.FileAttributes]::ReparsePoint })
    Write-Check -Condition ($TemplateReparsePoints.Count -eq 0) -Message 'extracted package templates contain no links'

    $PackagedCatalogPath = Join-Path $script:RuntimeRoot 'templates/skills/catalog.json'
    Assert-Path -Path $PackagedCatalogPath -Label 'packaged skill catalog'
    $PackagedCatalog = Read-DevKitSkillCatalog -Path $PackagedCatalogPath
    Write-Check -Condition ($PackagedCatalog.skills.Count -ge 1) -Message 'packaged catalog lists at least one skill'
    Write-Check -Condition (@($PackagedCatalog.skills | Where-Object { $_.ref -notmatch '^[0-9a-f]{40}$' }).Count -eq 0) -Message 'packaged catalog pins every skill to a full commit SHA'
    $VendoredSkillDirectories = @(Get-ChildItem -LiteralPath (Join-Path $script:RuntimeRoot 'templates/skills') -Directory -Force)
    Write-Check -Condition ($VendoredSkillDirectories.Count -eq 0) -Message 'package contains no vendored skill directories'

    $PackagedAgentRoot = Join-Path $script:RuntimeRoot 'templates/agents/project-devkit'
    Assert-Path -Path (Join-Path $PackagedAgentRoot 'AGENT.md') -Label 'packaged project-devkit OpenCode definition'
    Assert-Path -Path (Join-Path $PackagedAgentRoot 'AGENT.openclaude.md') -Label 'packaged project-devkit OpenClaude definition'
    foreach ($ContextName in @('git.md', 'private-data.md', 'inventory.md', 'sync.md', 'reports.md', 'setup.md')) {
        Assert-Path -Path (Join-Path $PackagedAgentRoot $ContextName) -Label "packaged agent context $ContextName"
    }
    $PackagedAgentEntries = @($ZipEntries | Where-Object { $_ -like 'templates/agents/project-devkit/*.md' })
    Write-Check -Condition ($PackagedAgentEntries.Count -eq 8) -Message 'package carries every project-devkit definition and context file'
    Write-Check -Condition (@($ZipEntries | Where-Object { $_ -like 'templates/agent-context/*' }).Count -eq 0) -Message 'package excludes the removed agent context root'
    Write-Check -Condition (@($ZipEntries | Where-Object { $_ -like 'templates/openclaude/agents/*' }).Count -eq 0) -Message 'package excludes the removed OpenClaude agent root'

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
