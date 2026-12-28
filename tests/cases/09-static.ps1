# DevKit test suite: Static

    Write-Host 'Test: CLI help vocabulary' -ForegroundColor Cyan
    $SourceHelp = Invoke-DevKitScript -ScriptPath (Join-Path $DevKitRoot 'devkit.ps1') -Arguments @('help')
    Write-Check -Condition ($SourceHelp.ExitCode -eq 0) -Message 'source help exits 0'
    Write-Check -Condition ($SourceHelp.Output -match '(?m)^\s*devkit git\s+-Path') -Message 'source help shows the system gateway'
    Write-Check -Condition (-not ($SourceHelp.Output -match '(?m)^\s*devkit-git\.ps1\s+--devkit-project')) -Message 'source help has no bare devkit-git command'
    Write-Check -Condition (-not ($SourceHelp.Output -match '(?m)^\s*devkit\.ps1\s+(init|setup|validate|doctor|git|private|skills|update|report|version)')) -Message 'source help has no bare devkit.ps1 command'
    Write-Check -Condition ($SourceHelp.Output.Contains('<runtime>\devkit-git.ps1')) -Message 'source help locates the runtime gateway'
    Write-Check -Condition ($SourceHelp.Output -match '(?m)^\s*devkit inventory\s+-Path') -Message 'source help shows the inventory command'
    Write-Check -Condition ($SourceHelp.Output -match 'register') -Message 'source help shows inventory registration'
    Write-Check -Condition ($SourceHelp.Output.Contains('status|adopt|reset|uncommit|commit|branch')) -Message 'source help shows the sync branch action'
    Write-Check -Condition ($SourceHelp.Output.Contains('-Message <message>')) -Message 'source help shows the sync commit message'
    Write-Check -Condition ($SourceHelp.Output.Contains('-BranchAction')) -Message 'source help shows the sync branch action option'
    Write-Check -Condition ($SourceHelp.Output.Contains('-Name <branch>')) -Message 'source help shows the sync branch name option'
    Write-Check -Condition ($SourceHelp.Output.Contains('-From <commit>')) -Message 'source help shows the sync branch source option'
    Write-Check -Condition ($SourceHelp.Output.Contains('-NoToolMigration')) -Message 'source help shows the setup migration skip'
    Write-Check -Condition ($SourceHelp.Output.Contains('-ProductCommit <commit>')) -Message 'source help shows the sync merge product commit option'
    Write-Check -Condition ($SourceHelp.Output.Contains('-DevkitCommit <commit>')) -Message 'source help shows the sync merge devkit commit option'
    Write-Check -Condition ($SourceHelp.Output.Contains('-ChildCommit <id>=<commit>')) -Message 'source help shows the sync merge child commit option'
    Write-Check -Condition ($SourceHelp.Output.Contains('-Remote <name>')) -Message 'source help shows the sync remote option'
    Write-Check -Condition ($SourceHelp.Output.Contains('-Branch <branch>')) -Message 'source help shows the sync remote branch option'
    Write-Check -Condition ($SourceHelp.Output.Contains('-ProductRemote <name>')) -Message 'source help shows the sync product remote option'
    Write-Check -Condition ($SourceHelp.Output.Contains('-DevkitRemote <name>')) -Message 'source help shows the sync devkit remote option'
    Write-Check -Condition ($SourceHelp.Output.Contains('-ChildRemote <id>=<name>')) -Message 'source help shows the sync child remote option'
    Write-Check -Condition ($SourceHelp.Output.Contains('-RebaseOnto <commit-or-branch>')) -Message 'source help shows the rebase target option'
    Write-Check -Condition ($SourceHelp.Output.Contains('-ConfirmHistoryRewrite')) -Message 'source help shows the history rewrite confirmation'
    Write-Check -Condition ($SourceHelp.Output.Contains('fetch | pull | push | rebase')) -Message 'source help lists the rebase action'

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
    Write-Check -Condition ($DocText.Contains('.devkit/generated/agents')) -Message 'docs document generated task context'
    Write-Check -Condition ($DocText.Contains('.devkit/generated/tools.json')) -Message 'docs document the generated tool registry'
    Write-Check -Condition ($DocText.Contains('.devkit/generated/skills')) -Message 'docs document canonical shared skills'
    Write-Check -Condition ($DocText.Contains('templates/tools.json')) -Message 'docs document the packaged source tool registry'
    Write-Check -Condition ($DocText.Contains('Existing tool-folder migration')) -Message 'docs document real tool-folder migration'
    Write-Check -Condition ($DocText.Contains('/profile/tools/')) -Message 'docs document the local-only profile overlay ignore'
    Write-Check -Condition ($DocText.Contains('.devkit/profile/tool-templates/')) -Message 'docs document tracked tool templates'
    Write-Check -Condition ($DocText.Contains('profile/tool-templates/<tool-id>')) -Message 'docs document the per-tool template path'
    Write-Check -Condition ($DocText.Contains('most specific layer that supplies')) -Message 'docs document the permission selection rule'
    Write-Check -Condition ($DocText.Contains('default_agent')) -Message 'docs document the forced default agent'
    Write-Check -Condition ($DocText.Contains('Copy-adapter')) -Message 'docs describe copy-adapter verbatim precedence'
    Write-Check -Condition ($DocText.Contains('duplicates collapse to the earlier source')) -Message 'docs document the template duplicate rule'
    Write-Check -Condition ($DocText.Contains('devkit inventory')) -Message 'docs document the inventory command'
    Write-Check -Condition ($DocText.Contains('.devkit/private/manifest.json')) -Message 'docs locate the unified inventory manifest'
    Write-Check -Condition ($DocText.Contains('unclassified')) -Message 'docs explain unclassified inventory entries'
    Write-Check -Condition ($DocText.Contains('Always-loaded context')) -Message 'docs explain the always-loaded context boundary'
    Write-Check -Condition ($DocText.Contains('devkit sync -SyncAction commit')) -Message 'docs document selective sync commit'
    Write-Check -Condition ($DocText.Contains('-NoToolMigration')) -Message 'docs document the setup migration skip'
    Write-Check -Condition ($DocText.Contains('.devkit/backups/sync-commit-<id>/')) -Message 'docs document retained commit rollback backups'
    Write-Check -Condition ($DocText.Contains('devkit sync -SyncAction branch')) -Message 'docs document sync branch actions'
    Write-Check -Condition ($DocText.Contains('operation=branch')) -Message 'docs document branch metadata'
    Write-Check -Condition ($DocText.Contains('devkit sync -SyncAction merge')) -Message 'docs document coordinated merge'
    Write-Check -Condition ($DocText.Contains('operation=merge')) -Message 'docs document merge metadata'
    Write-Check -Condition ($DocText.Contains('operation=cherry-pick')) -Message 'docs document cherry-pick metadata'
    Write-Check -Condition ($DocText.Contains('.devkit/backups/sync-merge-<id>/')) -Message 'docs document retained merge rollback backups'
    Write-Check -Condition ($DocText.Contains('-ChildCommit <id>=<sha>')) -Message 'docs document the child commit option form'
    Write-Check -Condition ($DocText.Contains('devkit sync -SyncAction fetch')) -Message 'docs document sync fetch'
    Write-Check -Condition ($DocText.Contains('devkit sync -SyncAction pull')) -Message 'docs document sync pull'
    Write-Check -Condition ($DocText.Contains('devkit sync -SyncAction push')) -Message 'docs document sync push'
    Write-Check -Condition ($DocText.Contains('-ProductRemote')) -Message 'docs document the product remote option'
    Write-Check -Condition ($DocText.Contains('-DevkitRemote')) -Message 'docs document the devkit remote option'
    Write-Check -Condition ($DocText.Contains('-ChildRemote')) -Message 'docs document the child remote option'
    Write-Check -Condition ($DocText.Contains('Push partial publication')) -Message 'docs document partial push publication reporting'
    Write-Check -Condition ($DocText.Contains('never force-pushes')) -Message 'docs document the no-force push rule'
    Write-Check -Condition ($DocText.Contains('Remote updates cannot be rolled back')) -Message 'docs state remote updates cannot be rolled back'
    Write-Check -Condition ($DocText.Contains('devkit sync -SyncAction rebase')) -Message 'docs document sync rebase'
    Write-Check -Condition ($DocText.Contains('-RebaseOnto')) -Message 'docs document the rebase target option'
    Write-Check -Condition ($DocText.Contains('-ConfirmHistoryRewrite')) -Message 'docs document the history rewrite confirmation'
    Write-Check -Condition ($DocText.Contains('refs/devkit-sync/backup/rebase-<operation>/<repoId>')) -Message 'docs document rebase backup refs'
    Write-Check -Condition ($DocText.Contains('DEVKIT_UNATTENDED')) -Message 'docs document the unattended rebase prohibition'

    $SourceToolRegistryPath = Join-Path $DevKitRoot 'templates/tools.json'
    Assert-Path -Path $SourceToolRegistryPath -Label 'source tool registry'
    $SourceToolRegistry = Read-DevKitToolRegistry -EngineRoot $DevKitRoot -Path $SourceToolRegistryPath
    Write-Check -Condition ($SourceToolRegistry.schema -eq 1) -Message 'source tool registry uses schema 1'
    Write-Check -Condition (@($SourceToolRegistry.tools | Where-Object { $_.id -in @('opencode', 'openclaude') }).Count -eq 2) -Message 'source registry contains OpenCode and OpenClaude'
    $SourceTemplateLinks = @(Get-ChildItem -LiteralPath (Join-Path $DevKitRoot 'templates') -Recurse -Force |
            Where-Object { $_.Attributes -band [System.IO.FileAttributes]::ReparsePoint })
    Write-Check -Condition ($SourceTemplateLinks.Count -eq 0) -Message 'source templates contain no links'

    $AgentTemplatePaths = @(
        (Join-Path $DevKitRoot 'templates/AGENTS.core.md'),
        (Join-Path $DevKitRoot 'templates/agents/project-devkit/AGENT.md'),
        (Join-Path $DevKitRoot 'templates/agents/project-devkit/AGENT.openclaude.md')
    )
    foreach ($AgentTemplatePath in $AgentTemplatePaths) {
        Assert-Path -Path $AgentTemplatePath -Label "agent template $([System.IO.Path]::GetFileName($AgentTemplatePath))"
    }
    $ContextTemplateRoot = Join-Path $DevKitRoot 'templates/agents/project-devkit'
    $ContextTemplatePaths = @(Get-ChildItem -LiteralPath $ContextTemplateRoot -File -Filter '*.md' |
            Where-Object { $_.Name -notin @('AGENT.md', 'AGENT.openclaude.md') } |
            Sort-Object Name | ForEach-Object { $_.FullName })
    foreach ($ContextName in @('git.md', 'private-data.md', 'inventory.md', 'sync.md', 'reports.md', 'setup.md')) {
        Assert-Path -Path (Join-Path $ContextTemplateRoot $ContextName) -Label "agent context template $ContextName"
    }
    Write-Check -Condition ($ContextTemplatePaths.Count -eq 6) -Message 'project-devkit has one context template per task area'
    $PromptText = (@($AgentTemplatePaths | ForEach-Object { [System.IO.File]::ReadAllText($_) }) -join "`n")
    $ContextText = (@($ContextTemplatePaths | ForEach-Object { [System.IO.File]::ReadAllText($_) }) -join "`n")
    $AgentText = $PromptText + "`n" + $ContextText

    $CoreTemplatePath = Join-Path $DevKitRoot 'templates/AGENTS.core.md'
    $CoreTemplateText = [System.IO.File]::ReadAllText($CoreTemplatePath)
    Write-Check -Condition ($CoreTemplateText.Contains('## Agent context rule')) -Message 'core template states the agent context rule'
    Write-Check -Condition ($CoreTemplateText.Contains('.devkit/generated/agents/<agent>/<topic>.md')) -Message 'core template points procedures at generated task context'
    Write-Check -Condition (-not $CoreTemplateText.Contains('templates/agents/')) -Message 'core template keeps source template paths out of always-loaded context'
    Write-Check -Condition ($CoreTemplateText.Contains('devkit help')) -Message 'core template points commands at devkit help'
    Write-Check -Condition ($CoreTemplateText.Length -le 9000) -Message "core template stays within the 9000-character budget ($($CoreTemplateText.Length))"
    foreach ($AgentTemplatePath in @(
            (Join-Path $DevKitRoot 'templates/agents/project-devkit/AGENT.md'),
            (Join-Path $DevKitRoot 'templates/agents/project-devkit/AGENT.openclaude.md'))) {
        $Prompt = [System.IO.File]::ReadAllText($AgentTemplatePath)
        $PromptLabel = (Split-Path -Leaf (Split-Path -Parent $AgentTemplatePath)) + '/' + [System.IO.Path]::GetFileName($AgentTemplatePath)
        Write-Check -Condition ($Prompt.Length -le 6000) -Message "$PromptLabel stays within the 6000-character budget ($($Prompt.Length))"
        foreach ($ContextName in @('git.md', 'private-data.md', 'inventory.md', 'sync.md', 'reports.md', 'setup.md')) {
            $Route = ".devkit/generated/agents/project-devkit/$ContextName"
            Write-Check -Condition ($Prompt.Contains($Route)) -Message "$PromptLabel routes to $ContextName"
        }
        Write-Check -Condition (-not $Prompt.Contains('generated/agent-context')) -Message "$PromptLabel has no legacy generated context path"
        Write-Check -Condition (-not ($Prompt -match '-PrivateAction (collect|prune|restore|verify)')) -Message "$PromptLabel keeps private procedures in context"
        Write-Check -Condition (-not $Prompt.Contains('gh issue create')) -Message "$PromptLabel keeps report procedures in context"
    }
    foreach ($ContextTemplatePath in $ContextTemplatePaths) {
        $ContextLength = [System.IO.File]::ReadAllText($ContextTemplatePath).Length
        Write-Check -Condition ($ContextLength -le 3500) -Message "context template $([System.IO.Path]::GetFileName($ContextTemplatePath)) stays within the 3500-character budget ($ContextLength)"
    }
    Assert-NoPath -Path (Join-Path $DevKitRoot 'templates/agent-context') -Label 'removed agent context template root'
    Assert-NoPath -Path (Join-Path $DevKitRoot 'templates/openclaude/agents') -Label 'removed OpenClaude agent template root'
    Assert-NoPath -Path (Join-Path $DevKitRoot 'templates/agents/project-devkit.md') -Label 'removed loose agent definition'
    Write-Check -Condition ($AgentText.Contains('devkit git -Path')) -Message 'agent templates use the devkit git command'
    Write-Check -Condition ($AgentText.Contains('DEVKIT_RUNTIME_ROOT')) -Message 'agent templates explain the runtime fallback'
    Write-Check -Condition ($AgentText.Contains('roms install devkit')) -Message 'agent templates document the system update'
    Write-Check -Condition ($AgentText.Contains('devkit skills -Path <project> -SkillAction list|add|remove|status')) -Message 'agent templates use the literal skills command'
    Write-Check -Condition ($AgentText.Contains('-PrivateAction prune')) -Message 'agent templates use the literal private prune action'
    Write-Check -Condition ($AgentText.Contains('-PrivateAction restore')) -Message 'agent templates use the literal private restore action'
    Write-Check -Condition ($AgentText.Contains('-PrivateAction verify')) -Message 'agent templates use the literal private verify action'
    Write-Check -Condition ($AgentText.Contains('devkit report -ReportAction send')) -Message 'agent templates use the literal report send action'
    Write-Check -Condition ($AgentText.Contains('devkit inventory -InventoryAction scan')) -Message 'agent templates use the literal inventory scan action'
    Write-Check -Condition ($AgentText.Contains('project-git')) -Message 'agent templates recommend public product tracking when appropriate'
    Write-Check -Condition ($AgentText.Contains('devkit-git')) -Message 'agent templates recommend private DevKit tracking when appropriate'
    Write-Check -Condition ($AgentText.Contains('unclassified')) -Message 'agent templates leave uncertain classifications unresolved'
    Write-Check -Condition ($AgentText.Contains('devkit inventory -InventoryAction register')) -Message 'agent templates use the literal inventory register action'
    Write-Check -Condition ($AgentText.Contains('external-link')) -Message 'agent templates preserve external-link classification'
    Write-Check -Condition ($AgentText.Contains('devkit sync -SyncAction status')) -Message 'agent templates use the literal sync status action'
    Write-Check -Condition ($AgentText.Contains('devkit sync -SyncAction adopt -Approve')) -Message 'agent templates require sync adoption approval'
    Write-Check -Condition ($AgentText.Contains('devkit sync -SyncAction reset -Scope')) -Message 'agent templates use the literal scoped sync reset command'
    Write-Check -Condition ($AgentText.Contains('devkit sync -SyncAction uncommit -Scope')) -Message 'agent templates use the literal scoped sync uncommit command'
    Write-Check -Condition ($AgentText.Contains('devkit sync -SyncAction commit -Message')) -Message 'agent templates use the literal sync commit command'
    Write-Check -Condition ($AgentText.Contains('devkit sync -SyncAction branch -BranchAction create|switch')) -Message 'agent templates use the literal sync branch command'
    Write-Check -Condition ($AgentText.Contains('product-owner')) -Message 'agent templates keep coordinated commits with the product owner'
    Write-Check -Condition ($AgentText.Contains('-PreserveLocal')) -Message 'agent templates require local preservation for scoped sync actions'
    Write-Check -Condition ($AgentText.Contains('pin-drift')) -Message 'agent templates detect submodule pin drift'
    Write-Check -Condition ($AgentText.Contains('devkit sync -SyncAction fetch|pull|push')) -Message 'agent templates use the literal sync remote actions'
    Write-Check -Condition ($AgentText.Contains('-ProductRemote')) -Message 'agent templates require workspace product remotes'
    Write-Check -Condition ($AgentText.Contains('-DevkitRemote')) -Message 'agent templates require workspace devkit remotes'
    Write-Check -Condition ($AgentText.Contains('-ChildRemote <id>=<remote>')) -Message 'agent templates require per-child workspace remotes'
    Write-Check -Condition ($AgentText.Contains('-RebaseOnto')) -Message 'agent templates document the rebase target option'
    Write-Check -Condition ($AgentText.Contains('-ConfirmHistoryRewrite')) -Message 'agent templates require the history rewrite confirmation'
    Write-Check -Condition ($AgentText.Contains('DEVKIT_UNATTENDED')) -Message 'agent templates document the unattended rebase prohibition'
    Write-Check -Condition ($AgentText.Contains('updates remote-tracking refs only')) -Message 'agent templates state fetch updates remote-tracking refs only'
    Write-Check -Condition ($AgentText.Contains('without force')) -Message 'agent templates state push never forces'
    Write-Check -Condition (-not ($AgentText -match '`devkit skills (list|add|remove|status)`')) -Message 'agent templates do not use skills shorthand'
    Write-Check -Condition (-not ($AgentText -match '`private (prune|restore|verify)`')) -Message 'agent templates do not use private shorthand'
    Write-Check -Condition (-not ($AgentText -match '`report send`')) -Message 'agent templates do not use report send shorthand'
    Write-Check -Condition (-not ($AgentText -match 'devkit-git` from `PATH`|devkit-git from PATH')) -Message 'agent templates do not claim devkit-git is on PATH'
    Write-Check -Condition (-not ($AgentText -match '(?m)^\s*devkit-git\s+--devkit-project')) -Message 'agent templates do not call a bare devkit-git command'
    Write-Check -Condition (-not ($AgentText -match '(?m)^\s*devkit\.ps1\s+(private|report|setup|validate|doctor|update|skills|version|git)')) -Message 'agent templates do not call a bare devkit.ps1 command'
    Write-Check -Condition (-not ($DocText -match '(?m)^\s*devkit-git\s+--devkit-project')) -Message 'docs do not call a bare devkit-git command'
    Write-Check -Condition (-not ($DocText -match '(?m)^\s*devkit\.ps1\s+(private|report|setup|validate|doctor|update|skills|version|git)')) -Message 'docs do not call a bare devkit.ps1 command'

    $DocIndex = [System.IO.File]::ReadAllText((Join-Path $DocRoot 'README.md'))
    foreach ($DocName in @('GETTING-STARTED.md', 'COMMANDS.md', 'CONFIGURATION.md', 'ARCHITECTURE.md', 'PRIVATE-DATA.md', 'INVENTORY.md', 'TROUBLESHOOTING.md')) {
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
