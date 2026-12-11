# DevKit test suite: Static

    Write-Host 'Test: CLI help vocabulary' -ForegroundColor Cyan
    $SourceHelp = Invoke-DevKitScript -ScriptPath (Join-Path $DevKitRoot 'devkit.ps1') -Arguments @('help')
    Write-Check -Condition ($SourceHelp.ExitCode -eq 0) -Message 'source help exits 0'
    Write-Check -Condition ($SourceHelp.Output -match '(?m)^\s*devkit git\s+-Path') -Message 'source help shows the system gateway'
    Write-Check -Condition (-not ($SourceHelp.Output -match '(?m)^\s*devkit-git\.ps1\s+--devkit-project')) -Message 'source help has no bare devkit-git command'
    Write-Check -Condition (-not ($SourceHelp.Output -match '(?m)^\s*devkit\.ps1\s+(init|setup|validate|doctor|git|private|skills|update|report|version)')) -Message 'source help has no bare devkit.ps1 command'
    Write-Check -Condition ($SourceHelp.Output.Contains('<runtime>\devkit-git.ps1')) -Message 'source help locates the runtime gateway'

    $SourceGatewayHelp = Invoke-DevKitScript -ScriptPath (Join-Path $DevKitRoot 'devkit-git.ps1') -Arguments @('--devkit-help')
    Write-Check -Condition ($SourceGatewayHelp.ExitCode -eq 0) -Message 'source gateway help exits 0'
    Write-Check -Condition ($SourceGatewayHelp.Output.Contains('devkit git -Path')) -Message 'source gateway help points at the system gateway'
    Write-Check -Condition (-not ($SourceGatewayHelp.Output -match '(?m)^\s*devkit-git\.ps1\s+--devkit-project')) -Message 'source gateway help has no bare wrapper command'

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
