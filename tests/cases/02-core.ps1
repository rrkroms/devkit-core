# DevKit test suite: Core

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
    Assert-Path -Path (Join-Path $Plain '.devkit/generated/tools/opencode/opencode.json') -Label 'generated OpenCode config'
    Assert-Path -Path (Join-Path $Plain '.devkit/generated/skills') -Label 'canonical shared skills tree'
    Assert-NoPath -Path (Join-Path $Plain '.devkit/generated/opencode') -Label 'removed generated OpenCode root'
    Assert-NoPath -Path (Join-Path $Plain '.devkit/generated/openclaude') -Label 'removed generated OpenClaude root'
    $PlainInventory = Read-DevKitPrivateManifest -ProjectRoot $Plain
    Write-Check -Condition (@($PlainInventory.inventory | Where-Object { $_.path -eq '.devkit/generated/tools/opencode/opencode.json' -and $_.tracking -eq 'devkit-ignored' }).Count -eq 1) -Message 'inventory records generated config as local-only'
    Write-Check -Condition (@($PlainInventory.inventory | Where-Object { $_.path -eq '.opencode' -and $_.kind -eq 'directory-link' -and $_.tracking -eq 'unclassified' }).Count -eq 1) -Message 'inventory records the root tool link without a product repository'
    $PlainToolRegistryPath = Join-Path $Plain '.devkit/generated/tools.json'
    Assert-Path -Path $PlainToolRegistryPath -Label 'generated tool registry'
    $PlainToolRegistry = [System.IO.File]::ReadAllText($PlainToolRegistryPath) | ConvertFrom-Json
    Write-Check -Condition ($PlainToolRegistry.schema -eq 1) -Message 'generated tool registry uses schema 1'
    Write-Check -Condition (@($PlainToolRegistry.tools).Count -eq 1 -and [string]$PlainToolRegistry.tools[0].id -eq 'opencode') -Message 'generated tool registry lists only the enabled tool'
    Write-Check -Condition ([string]$PlainToolRegistry.tools[0].generatedRoot -eq '.devkit/generated/tools/opencode') -Message 'generated tool registry records the project-relative generated root'
    $PlainRootTarget = Get-DevKitLinkTarget -Path (Join-Path $Plain '.opencode')
    Write-Check -Condition (Test-DevKitSamePath -FirstPath $PlainRootTarget -SecondPath (Join-Path $Plain '.devkit/generated/tools/opencode')) -Message 'root OpenCode link resolves to the registry tool folder'
    $GeneratedAgentRoot = Join-Path $Plain '.devkit/generated/agents'
    foreach ($AgentId in @('project-devkit')) {
        Assert-Path -Path (Join-Path $GeneratedAgentRoot "$AgentId/AGENT.md") -Label "generated $AgentId OpenCode definition"
        Assert-Path -Path (Join-Path $GeneratedAgentRoot "$AgentId/AGENT.openclaude.md") -Label "generated $AgentId OpenClaude definition"
        Write-Check -Condition ((Get-DevKitFileHash -Path (Join-Path $GeneratedAgentRoot "$AgentId/AGENT.md")) -eq (Get-DevKitFileHash -Path (Join-Path $DevKitRoot "templates/agents/$AgentId/AGENT.md"))) -Message "generated $AgentId OpenCode definition is byte-identical"
        Write-Check -Condition ((Get-DevKitFileHash -Path (Join-Path $GeneratedAgentRoot "$AgentId/AGENT.openclaude.md")) -eq (Get-DevKitFileHash -Path (Join-Path $DevKitRoot "templates/agents/$AgentId/AGENT.openclaude.md"))) -Message "generated $AgentId OpenClaude definition is byte-identical"
    }
    Write-Check -Condition (@(Get-ChildItem -LiteralPath $GeneratedAgentRoot -Directory).Count -eq 1) -Message 'setup generates only the preinstalled project-devkit agent'
    Assert-NoPath -Path (Join-Path $GeneratedAgentRoot 'project-coder') -Label 'no preinstalled coding agent'
    Assert-NoPath -Path (Join-Path $Plain '.devkit/generated/agent-context') -Label 'legacy generated agent context absent'
    Assert-Path -Path (Join-Path $Plain '.devkit/state.json') -Label 'state file'
    Assert-Content -Path (Join-Path $Plain 'AGENTS.md') -Pattern 'GENERATED by DevKit' -Label 'generated header present'
    Assert-Content -Path (Join-Path $Plain 'AGENTS.md') -Pattern 'Plain Project' -Label 'profile appended to generated AGENTS.md'

    $PlainConfig = [System.IO.File]::ReadAllText((Join-Path $Plain '.devkit/config.json')) | ConvertFrom-Json
    Write-Check -Condition ($PlainConfig.schemaVersion -eq 2) -Message 'init writes config schema 2'
    Write-Check -Condition ([string]$PlainConfig.engine.mode -eq 'system') -Message 'init defaults to the system engine'
    Write-Check -Condition ([string]$PlainConfig.engine.version -match '^\d+\.\d+\.\d+(?:-[0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*)?(?:\+[0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*)?$') -Message 'init records the runtime version'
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
    Write-Check -Condition ($PlainTrackedText -match '(?m)^private/manifest\.json$') -Message 'project DevKit repository tracks the private inventory manifest'
    $PlainPrivateManifest = Read-DevKitPrivateManifest -ProjectRoot $Plain
    Write-Check -Condition ($PlainPrivateManifest.schema -eq 3) -Message 'plain init creates schema 3 inventory manifest'
    Write-Check -Condition ($PlainTrackedText -notmatch '(?m)^engine/') -Message 'project DevKit repository does not track the engine'
    $PlainIgnore = [System.IO.File]::ReadAllText((Join-Path $Plain '.devkit/.gitignore'))
    Write-Check -Condition ($PlainIgnore -match '(?m)^/engine/\r?$') -Message 'project DevKit .gitignore excludes engine'
    Write-Check -Condition ($PlainIgnore -match '(?m)^/generated/\r?$') -Message 'project DevKit .gitignore excludes generated'
    Write-Check -Condition ($PlainIgnore -match '(?m)^/reports/git\.log\r?$') -Message 'project DevKit .gitignore excludes the Git audit log'
    Write-Check -Condition ($PlainIgnore -match '(?m)^/profile/tools/\r?$') -Message 'project DevKit .gitignore excludes local tool overlays'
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

    Write-DevKitTextFile -Path $PlainToolRegistryPath -Content (@'
{
  "schema": 1,
  "tools": [
    {
      "id": "unknown-tool",
      "rootLink": ".unknown",
      "generatedRoot": ".devkit/generated/tools/unknown-tool"
    }
  ]
}
'@ + [Environment]::NewLine)
    $TamperedRegistryValidate = Invoke-DevKit -Arguments @('validate', '-Path', $Plain)
    Write-Check -Condition ($TamperedRegistryValidate.ExitCode -eq 2) -Message 'validate rejects a tampered generated tool registry'
    $RegistryRebuild = Invoke-DevKit -Arguments @('setup', '-Path', $Plain)
    Write-Check -Condition ($RegistryRebuild.ExitCode -eq 0) -Message 'setup rebuilds a tampered generated tool registry from source'
    $RebuiltRegistry = [System.IO.File]::ReadAllText($PlainToolRegistryPath) | ConvertFrom-Json
    Write-Check -Condition (@($RebuiltRegistry.tools).Count -eq 1 -and [string]$RebuiltRegistry.tools[0].id -eq 'opencode') -Message 'generated registry tampering does not drive generation'
    Assert-NoPath -Path (Join-Path $Plain '.devkit/generated/tools/unknown-tool') -Label 'unknown generated tool from tampered registry'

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

    $DoctorContextProject = Join-Path $TestRoot 'doctor-context-project'
    $DoctorContextInit = Invoke-DevKit -Arguments @(
        'init', '-Path', $DoctorContextProject,
        '-ProjectId', 'doctor-context-project',
        '-ProjectName', 'Doctor Context Project',
        '-WorkspaceKind', 'plain',
        '-PrivateData', 'none'
    )
    Write-Check -Condition ($DoctorContextInit.ExitCode -eq 0) -Message "doctor context init succeeds: $($DoctorContextInit.Output)"
    New-Item -ItemType Directory -Path (Join-Path $DoctorContextProject '.devkit/private') -Force | Out-Null
    Write-DevKitTextFile -Path (Join-Path $DoctorContextProject '.devkit/private/CONTEXT.md') -Content ('# Stale migrated context' + [Environment]::NewLine)
    $StrayContextDoctor = Invoke-DevKit -Arguments @('doctor', '-Path', $DoctorContextProject)
    Write-Check -Condition ($StrayContextDoctor.ExitCode -eq 0) -Message "doctor passes with a stray private context file: $($StrayContextDoctor.Output)"
    Write-Check -Condition ($StrayContextDoctor.Output -match 'instructions\.context does not use') -Message 'doctor warns about an unreferenced private CONTEXT.md'
    Set-TestConfig -Path (Join-Path $DoctorContextProject '.devkit/config.json') -Mutate {
        param($Config)
        $Config.instructions.context = '.devkit/private/CONTEXT.md'
    }
    $ReferencedContextDoctor = Invoke-DevKit -Arguments @('doctor', '-Path', $DoctorContextProject)
    Write-Check -Condition ($ReferencedContextDoctor.ExitCode -eq 0) -Message "doctor passes when instructions.context references the file: $($ReferencedContextDoctor.Output)"
    Write-Check -Condition ($ReferencedContextDoctor.Output -notmatch 'instructions\.context does not use') -Message 'doctor stays quiet about a referenced private context file'

    Set-TestConfig -Path (Join-Path $Plain '.devkit/config.json') -Mutate {
        param($Config)
        $Config.tools.openclaude = $true
    }
    $OpenClaudeSetup = Invoke-DevKit -Arguments @('setup', '-Path', $Plain)
    Write-Check -Condition ($OpenClaudeSetup.ExitCode -eq 0) -Message 'setup generates OpenClaude when enabled'
    Assert-Path -Path (Join-Path $Plain '.openclaude') -Label 'root .openclaude'
    Assert-Path -Path (Join-Path $Plain '.openclaude/agents/project-devkit.md') -Label 'OpenClaude project-devkit agent'
    Assert-Content -Path (Join-Path $Plain '.devkit/generated/tools/openclaude/settings.routing.example.json') -Pattern 'project-devkit' -Label 'OpenClaude routing includes project-devkit'
    $BothToolsRegistry = [System.IO.File]::ReadAllText($PlainToolRegistryPath) | ConvertFrom-Json
    Write-Check -Condition ((@($BothToolsRegistry.tools | ForEach-Object { [string]$_.id }) -join ',') -eq 'opencode,openclaude') -Message 'generated registry records both enabled tools in source order'
    $OpenClaudeRootTarget = Get-DevKitLinkTarget -Path (Join-Path $Plain '.openclaude')
    Write-Check -Condition (Test-DevKitSamePath -FirstPath $OpenClaudeRootTarget -SecondPath (Join-Path $Plain '.devkit/generated/tools/openclaude')) -Message 'root OpenClaude link resolves to the registry tool folder'
    foreach ($ToolId in @('opencode', 'openclaude')) {
        $ToolSkillsTarget = Get-DevKitLinkTarget -Path (Join-Path $Plain ".devkit/generated/tools/$ToolId/skills")
        Write-Check -Condition (Test-DevKitSamePath -FirstPath $ToolSkillsTarget -SecondPath (Join-Path $Plain '.devkit/generated/skills')) -Message "$ToolId consumes the one canonical skills tree"
    }
    $ProfileAgentPath = Join-Path $Plain '.devkit/profile/agents/project-notes.md'
    Write-DevKitTextFile -Path $ProfileAgentPath -Content @'
---
description: Project-only notes agent fixture.
mode: subagent
---

# Project notes
'@
    $ProfileAgentSetup = Invoke-DevKit -Arguments @('setup', '-Path', $Plain)
    Write-Check -Condition ($ProfileAgentSetup.ExitCode -eq 0) -Message 'setup links a project agent'
    Assert-Path -Path (Join-Path $Plain '.opencode/agents/project-notes.md') -Label 'OpenCode project agent'
    Assert-NoPath -Path (Join-Path $Plain '.openclaude/agents/project-notes.md') -Label 'OpenClaude project agent stays OpenCode-only'
    $ProfileAgentValidate = Invoke-DevKit -Arguments @('validate', '-Path', $Plain)
    Write-Check -Condition ($ProfileAgentValidate.ExitCode -eq 0) -Message 'validate passes with a project agent'
    foreach ($AgentId in @('project-devkit')) {
        Write-Check -Condition ((Get-DevKitFileHash -Path (Join-Path $Plain ".opencode/agents/$AgentId.md")) -eq (Get-DevKitFileHash -Path (Join-Path $DevKitRoot "templates/agents/$AgentId/AGENT.md"))) -Message "OpenCode root $AgentId uses the OpenCode definition"
        Write-Check -Condition ((Get-DevKitFileHash -Path (Join-Path $Plain ".openclaude/agents/$AgentId.md")) -eq (Get-DevKitFileHash -Path (Join-Path $DevKitRoot "templates/agents/$AgentId/AGENT.openclaude.md"))) -Message "OpenClaude root $AgentId uses the OpenClaude definition"
    }
    $AgentContextRoot = Join-Path $Plain '.devkit/generated/agents/project-devkit'
    foreach ($ContextName in @('git.md', 'private-data.md', 'inventory.md', 'sync.md', 'reports.md', 'setup.md')) {
        Assert-Path -Path (Join-Path $AgentContextRoot $ContextName) -Label "generated project-devkit context $ContextName"
    }
    Assert-Content -Path (Join-Path $AgentContextRoot 'git.md') -Pattern 'GENERATED by DevKit' -Label 'generated agent context carries the DevKit header'
    Assert-Content -Path (Join-Path $AgentContextRoot 'git.md') -Pattern 'templates/agents/project-devkit/git\.md' -Label 'generated agent context names the canonical source'
    Assert-Content -Path (Join-Path $AgentContextRoot 'git.md') -Pattern 'devkit-git\.ps1' -Label 'Git context uses the gateway'
    Assert-Content -Path (Join-Path $AgentContextRoot 'git.md') -Pattern '--devkit-project' -Label 'Git context passes the project flag'
    Assert-Content -Path (Join-Path $AgentContextRoot 'private-data.md') -Pattern 'entry-folder junction' -Label 'private context describes the directory link'
    Assert-Content -Path (Join-Path $AgentContextRoot 'private-data.md') -Pattern 'keeps the committed\s+private\s+copy' -Label 'private context describes prune correctly'
    Assert-Content -Path (Join-Path $AgentContextRoot 'reports.md') -Pattern 'gh issue create' -Label 'report context describes default submission'
    Assert-Content -Path (Join-Path $AgentContextRoot 'setup.md') -Pattern 'devkit skills' -Label 'setup context covers skills'
    Assert-Content -Path (Join-Path $AgentContextRoot 'inventory.md') -Pattern 'unclassified' -Label 'inventory context covers unclassified content'
    Assert-Content -Path (Join-Path $AgentContextRoot 'inventory.md') -Pattern 'devkit inventory -InventoryAction scan' -Label 'inventory context uses the literal scan command'
    Assert-Content -Path (Join-Path $AgentContextRoot 'inventory.md') -Pattern 'project-git|devkit-git' -Label 'inventory context covers tracking recommendations'
    Assert-Content -Path (Join-Path $AgentContextRoot 'sync.md') -Pattern 'devkit sync -SyncAction status' -Label 'sync context uses the literal status command'
    Assert-Content -Path (Join-Path $AgentContextRoot 'sync.md') -Pattern 'devkit sync -SyncAction adopt -Approve' -Label 'sync context requires adoption approval'
    Assert-Content -Path (Join-Path $AgentContextRoot 'sync.md') -Pattern 'devkit sync -SyncAction reset -Scope' -Label 'sync context uses the literal scoped reset command'
    Assert-Content -Path (Join-Path $AgentContextRoot 'sync.md') -Pattern 'devkit sync -SyncAction uncommit -Scope' -Label 'sync context uses the literal scoped uncommit command'
    Assert-Content -Path (Join-Path $AgentContextRoot 'sync.md') -Pattern '-PreserveLocal' -Label 'sync context requires local preservation'
    Assert-Path -Path (Join-Path $Plain '.devkit/generated/tools/opencode/agents/project-devkit.md') -Label 'OpenCode project-devkit agent'

    $StaleContext = Join-Path $AgentContextRoot 'stale.md'
    Write-DevKitTextFile -Path $StaleContext -Content ('stale context' + [Environment]::NewLine)
    $StaleAgentFolder = Join-Path $Plain '.devkit/generated/agents/retired-agent/AGENT.md'
    Write-DevKitTextFile -Path $StaleAgentFolder -Content ('retired agent' + [Environment]::NewLine)
    $LegacyGeneratedContext = Join-Path $Plain '.devkit/generated/agent-context/project-devkit/git.md'
    Write-DevKitTextFile -Path $LegacyGeneratedContext -Content ('legacy context' + [Environment]::NewLine)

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
    Assert-NoPath -Path $StaleContext -Label 'stale agent context removed by setup'
    Assert-NoPath -Path (Join-Path $Plain '.devkit/generated/agents/retired-agent') -Label 'stale agent folder removed by setup'
    Assert-NoPath -Path (Join-Path $Plain '.devkit/generated/agent-context') -Label 'legacy generated agent context removed by setup'
    foreach ($TreeRoot in @('.devkit/generated/skills', '.devkit/generated/tools/opencode/skills', '.devkit/generated/tools/openclaude/skills')) {
        Assert-Path -Path (Join-Path $Plain ($TreeRoot + '/fixture-skill/SKILL.md')) -Label "$TreeRoot installed skill"
        Assert-Path -Path (Join-Path $Plain ($TreeRoot + '/fixture-skill/extensions/index.json')) -Label "$TreeRoot installed skill extensions"
        Assert-Path -Path (Join-Path $Plain ($TreeRoot + '/release-notes/SKILL.md')) -Label "$TreeRoot profile skill"
        Assert-NoPath -Path (Join-Path $Plain ($TreeRoot + '/catalog.json')) -Label "$TreeRoot engine catalogue"
    }
    Assert-Path -Path (Join-Path $Plain '.opencode/skills/fixture-skill/SKILL.md') -Label 'OpenCode root installed skill'
    Assert-Path -Path (Join-Path $Plain '.openclaude/skills/release-notes/SKILL.md') -Label 'OpenClaude root profile skill'
    $FirstSetupLock = [System.IO.File]::ReadAllText((Join-Path $Plain '.devkit/skills/lock.json')) | ConvertFrom-Json
    $FirstMandatoryRelease = @($FirstSetupLock.skills | Where-Object { $_.id -eq 'release-mandatory' })[0]
    Write-Check -Condition ($null -ne $FirstMandatoryRelease) -Message 'setup installs the mandatory release-tracked skill'
    if ($null -ne $FirstMandatoryRelease) {
        Write-Check -Condition ([string]$FirstMandatoryRelease.tag -eq 'v1.0.0') -Message 'install resolves the latest stable tag at install time'
        Write-Check -Condition ([string]$FirstMandatoryRelease.ref -eq $script:SkillRef) -Message 'release install records the resolved commit SHA'
    }
    $SkillLinkValidate = Invoke-DevKit -Arguments @('validate', '-Path', $Plain)
    Write-Check -Condition ($SkillLinkValidate.ExitCode -eq 0) -Message "validate passes with linked project skills: $($SkillLinkValidate.Output)"

    $TamperedContext = Join-Path $AgentContextRoot 'git.md'
    [System.IO.File]::AppendAllText($TamperedContext, ([Environment]::NewLine + 'stale context' + [Environment]::NewLine))
    $RetiredAgentFolder = Join-Path $Plain '.devkit/generated/agents/retired-agent/AGENT.md'
    Write-DevKitTextFile -Path $RetiredAgentFolder -Content ('retired agent' + [Environment]::NewLine)
    $StaleValidate = Invoke-DevKit -Arguments @('validate', '-Path', $Plain)
    Write-Check -Condition ($StaleValidate.ExitCode -eq 2) -Message 'validate rejects stale generated agent context'
    $ContextRepair = Invoke-DevKit -Arguments @('setup', '-Path', $Plain)
    Write-Check -Condition ($ContextRepair.ExitCode -eq 0) -Message 'setup repairs stale generated agent context'
    $RepairedContext = [System.IO.File]::ReadAllText($TamperedContext)
    Write-Check -Condition (-not $RepairedContext.Contains('stale context')) -Message 'setup rewrites the generated agent context'
    Assert-NoPath -Path (Join-Path $Plain '.devkit/generated/agents/retired-agent') -Label 'setup removes a stale generated agent folder'

    $NestedAgentContext = Join-Path $Plain '.devkit/generated/tools/opencode/agents/project-devkit_context/task.md'
    Write-DevKitTextFile -Path $NestedAgentContext -Content ('nested context must not be discovered' + [Environment]::NewLine)
    $NestedAgentValidate = Invoke-DevKit -Arguments @('validate', '-Path', $Plain)
    Write-Check -Condition ($NestedAgentValidate.ExitCode -eq 2) -Message 'validate rejects nested Markdown in a tool agents tree'
    Write-Check -Condition ($NestedAgentValidate.Output -match 'nested directory') -Message 'nested agent discovery failure explains the problem'
    $NestedAgentRepair = Invoke-DevKit -Arguments @('setup', '-Path', $Plain)
    Write-Check -Condition ($NestedAgentRepair.ExitCode -eq 0) -Message 'setup removes nested tool agent context'
    foreach ($ToolId in @('opencode', 'openclaude')) {
        $NestedMarkdown = @(Get-ChildItem -LiteralPath (Join-Path $Plain ".devkit/generated/tools/$ToolId/agents") -Recurse -File -Filter '*.md' |
                Where-Object { $_.Directory.FullName -ne (Join-Path $Plain ".devkit/generated/tools/$ToolId/agents") })
        Write-Check -Condition ($NestedMarkdown.Count -eq 0) -Message "$ToolId agents tree contains only top-level definitions"
    }

    $GeneratedOpenCode = [System.IO.File]::ReadAllText((Join-Path $Plain '.devkit/generated/tools/opencode/opencode.json')) | ConvertFrom-Json
    Write-Check -Condition ([string]$GeneratedOpenCode.default_agent -eq 'project-devkit') -Message 'OpenCode defaults to the project-devkit agent'
    $ProjectAgentText = [System.IO.File]::ReadAllText((Join-Path $Plain '.devkit/generated/tools/opencode/agents/project-devkit.md'))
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
    foreach ($ContextName in @('git.md', 'private-data.md', 'inventory.md', 'sync.md', 'reports.md', 'setup.md')) {
        $ContextRoute = ".devkit/generated/agents/project-devkit/$ContextName"
        Write-Check -Condition ($ProjectAgentText.Contains($ContextRoute)) -Message "project-devkit routes to $ContextName"
    }
    Write-Check -Condition (-not $ProjectAgentText.Contains('gh issue create')) -Message 'project-devkit keeps report procedures out of the prompt'

    $OpenClaudeAgentText = [System.IO.File]::ReadAllText((Join-Path $Plain '.openclaude/agents/project-devkit.md'))
    Write-Check -Condition ($OpenClaudeAgentText -match 'primary agent') -Message 'OpenClaude project-devkit is a primary agent'
    Write-Check -Condition ($OpenClaudeAgentText -match 'system runtime') -Message 'OpenClaude project-devkit names the system runtime'
    Write-Check -Condition ($OpenClaudeAgentText -match 'devkit update') -Message 'OpenClaude project-devkit covers portable updates'
    foreach ($ContextName in @('git.md', 'private-data.md', 'inventory.md', 'sync.md', 'reports.md', 'setup.md')) {
        $ContextRoute = ".devkit/generated/agents/project-devkit/$ContextName"
        Write-Check -Condition ($OpenClaudeAgentText.Contains($ContextRoute)) -Message "OpenClaude project-devkit routes to $ContextName"
    }
    Write-Check -Condition (-not $OpenClaudeAgentText.Contains('gh issue create')) -Message 'OpenClaude project-devkit keeps report procedures out of the prompt'
    foreach ($AgentText in @($ProjectAgentText, $OpenClaudeAgentText)) {
        Write-Check -Condition (-not ($AgentText -match '(?i)Vendored engine|Global engine|never posts|deletes the source|never deletes the original')) -Message 'project-devkit has no stale engine or private-data text'
    }

    $CoreAgentPath = Join-Path $DevKitRoot '.opencode/agents/core-maintainer.md'
    Assert-Path -Path $CoreAgentPath -Label 'core-maintainer agent'
    $CoreAgentText = [System.IO.File]::ReadAllText($CoreAgentPath)
    Write-Check -Condition ($CoreAgentText -match '(?m)^mode: primary\r?$') -Message 'core-maintainer is a primary agent'
    Write-Check -Condition ($CoreAgentText -match '(?s)- action: subagent\r?\n\s+resource: "\*"\r?\n\s+effect: ask') -Message 'core-maintainer asks before starting subagents'
    Write-Check -Condition ($CoreAgentText -match '(?s)- action: shell\r?\n\s+resource: "git commit \*"\r?\n\s+effect: allow') -Message 'core-maintainer may commit in the authoring checkout'
    Write-Check -Condition ($CoreAgentText -match '(?s)- action: shell\r?\n\s+resource: "git rebase \*"\r?\n\s+effect: ask') -Message 'core-maintainer asks before destructive Git operations'
    Write-Check -Condition ($CoreAgentText -match [regex]::Escape('pwsh *src/Core/Build-Package.ps1*')) -Message 'core-maintainer may build the package'
    Write-Check -Condition ($CoreAgentText -match [regex]::Escape('pwsh *src/Core/SkillCatalog.ps1*')) -Message 'core-maintainer may maintain the skill catalogue'
    Write-Check -Condition ($CoreAgentText -match [regex]::Escape('gh issue view *')) -Message 'core-maintainer may read GitHub issues'
    Write-Check -Condition ($CoreAgentText -match 'devkit-core' -and $CoreAgentText -match 'GitHub') -Message 'core-maintainer routes reports to devkit-core issues'
    Write-Check -Condition (-not ($CoreAgentText -match '(?i)vendored engine by default|global engine opt-in')) -Message 'core-maintainer has no vendored or global default text'
    Write-Check -Condition ($CoreAgentText.Contains('templates/agents/<agent>/<topic>.md')) -Message 'core-maintainer points at the task context templates'
    Write-Check -Condition ($CoreAgentText -match '(?m)^## Agent context rule\r?$') -Message 'core-maintainer states the agent context rule'

    Write-Host ''
    Write-Host 'Test: tool registry and generated layout' -ForegroundColor Cyan
    $SourceRegistryPath = Join-Path $DevKitRoot 'templates/tools.json'
    $SourceRegistryText = [System.IO.File]::ReadAllText($SourceRegistryPath)
    $RegistryCases = @(
        [pscustomobject]@{
            Name = 'duplicate IDs'
            Pattern = 'duplicate tool id'
            Mutate = { param($Registry) $Registry.tools = @($Registry.tools) + @($Registry.tools[0]) }
        },
        [pscustomobject]@{
            Name = 'unknown adapters'
            Pattern = 'unknown config adapter'
            Mutate = { param($Registry) $Registry.tools[0].configAdapter = 'unknown' }
        },
        [pscustomobject]@{
            Name = 'missing templates'
            Pattern = 'config template is missing'
            Mutate = { param($Registry) $Registry.tools[0].configTemplate = 'opencode/missing.json' }
        },
        [pscustomobject]@{
            Name = 'unsafe generated roots'
            Pattern = 'not normalized'
            Mutate = { param($Registry) $Registry.tools[0].generatedRoot = '../opencode' }
        },
        [pscustomobject]@{
            Name = 'unsafe root links'
            Pattern = 'unsafe rootLink'
            Mutate = { param($Registry) $Registry.tools[0].rootLink = '/opencode' }
        }
    )
    $RegistryCaseIndex = 0
    foreach ($RegistryCase in $RegistryCases) {
        $RegistryCaseIndex++
        $BadRegistry = $SourceRegistryText | ConvertFrom-Json
        & $RegistryCase.Mutate $BadRegistry
        $BadRegistryPath = Join-Path $TestRoot "bad-tools-$RegistryCaseIndex.json"
        Write-DevKitTextFile -Path $BadRegistryPath -Content (($BadRegistry | ConvertTo-Json -Depth 20) + [Environment]::NewLine)
        $Rejected = $false
        $RejectionText = ''
        try {
            $null = Read-DevKitToolRegistry -EngineRoot $script:RuntimeRoot -Path $BadRegistryPath
        }
        catch {
            $Rejected = $true
            $RejectionText = $_.Exception.Message
        }
        Write-Check -Condition $Rejected -Message "tool registry rejects $($RegistryCase.Name)"
        Write-Check -Condition ($RejectionText -match $RegistryCase.Pattern) -Message "tool registry $($RegistryCase.Name) error is specific"
    }

    $UnknownToolProject = Join-Path $TestRoot 'unknown-tool-project'
    $UnknownToolInit = Invoke-DevKit -Arguments @('init', '-Path', $UnknownToolProject, '-ProjectId', 'unknown-tool-project')
    Write-Check -Condition ($UnknownToolInit.ExitCode -eq 0) -Message 'unknown tool fixture initializes'
    Set-TestConfig -Path (Join-Path $UnknownToolProject '.devkit/config.json') -Mutate {
        param($Config)
        $Config.tools | Add-Member -NotePropertyName 'unknown-tool' -NotePropertyValue $true
    }
    $UnknownToolSetup = Invoke-DevKit -Arguments @('setup', '-Path', $UnknownToolProject)
    Write-Check -Condition ($UnknownToolSetup.ExitCode -ne 0) -Message 'setup rejects an enabled unknown tool id'
    Write-Check -Condition ($UnknownToolSetup.Output -match 'unknown tool id') -Message 'unknown tool error names the invalid id'
    Assert-NoPath -Path (Join-Path $UnknownToolProject '.devkit/generated') -Label 'unknown tool failure changes no generated files'
    Set-TestConfig -Path (Join-Path $UnknownToolProject '.devkit/config.json') -Mutate {
        param($Config)
        $Config.tools.'unknown-tool' = $false
    }
    $DisabledUnknownSetup = Invoke-DevKit -Arguments @('setup', '-Path', $UnknownToolProject)
    Write-Check -Condition ($DisabledUnknownSetup.ExitCode -eq 0) -Message 'a disabled unknown tool id does not enable generation'
    $DisabledUnknownRegistry = [System.IO.File]::ReadAllText((Join-Path $UnknownToolProject '.devkit/generated/tools.json')) | ConvertFrom-Json
    Write-Check -Condition (@($DisabledUnknownRegistry.tools | Where-Object { $_.id -eq 'unknown-tool' }).Count -eq 0) -Message 'disabled unknown id is absent from generated registry'

    $RuntimeRegistryPath = Join-Path $script:RuntimeRoot 'templates/tools.json'
    $RuntimeRegistryText = [System.IO.File]::ReadAllText($RuntimeRegistryPath)
    try {
        $RuntimeRegistry = $RuntimeRegistryText | ConvertFrom-Json
        $RuntimeRegistry.tools[1].defaultEnabled = $true
        Write-DevKitTextFile -Path $RuntimeRegistryPath -Content (($RuntimeRegistry | ConvertTo-Json -Depth 20) + [Environment]::NewLine)
        $RegistryDefaultsProject = Join-Path $TestRoot 'registry-defaults-project'
        $RegistryDefaultsInit = Invoke-DevKit -Arguments @('init', '-Path', $RegistryDefaultsProject, '-ProjectId', 'registry-defaults-project')
        Write-Check -Condition ($RegistryDefaultsInit.ExitCode -eq 0) -Message 'registry default fixture initializes'
        $RegistryDefaultsConfig = [System.IO.File]::ReadAllText((Join-Path $RegistryDefaultsProject '.devkit/config.json')) | ConvertFrom-Json
        Write-Check -Condition ($RegistryDefaultsConfig.tools.opencode -and $RegistryDefaultsConfig.tools.openclaude) -Message 'omitted init flags preserve registry defaultEnabled values'
        $RegistryFlagsProject = Join-Path $TestRoot 'registry-flags-project'
        $RegistryFlagsInit = Invoke-DevKit -Arguments @('init', '-Path', $RegistryFlagsProject, '-ProjectId', 'registry-flags-project', '-NoOpenCode')
        Write-Check -Condition ($RegistryFlagsInit.ExitCode -eq 0) -Message 'registry flag override fixture initializes'
        $RegistryFlagsConfig = [System.IO.File]::ReadAllText((Join-Path $RegistryFlagsProject '.devkit/config.json')) | ConvertFrom-Json
        Write-Check -Condition (-not $RegistryFlagsConfig.tools.opencode -and $RegistryFlagsConfig.tools.openclaude) -Message 'explicit init flag overrides only its own registry default'
    }
    finally {
        Write-DevKitTextFile -Path $RuntimeRegistryPath -Content $RuntimeRegistryText
    }

    $MigrationGuardProject = Join-Path $TestRoot 'migration-guard-project'
    $MigrationGuardInit = Invoke-DevKit -Arguments @('init', '-Path', $MigrationGuardProject, '-ProjectId', 'migration-guard-project')
    Write-Check -Condition ($MigrationGuardInit.ExitCode -eq 0) -Message 'migration guard fixture initializes'
    $MigrationGuardRoot = Join-Path $MigrationGuardProject '.opencode'
    $MigrationGuardFile = Join-Path $MigrationGuardRoot 'keep.txt'
    Write-DevKitTextFile -Path $MigrationGuardFile -Content ('user tool content' + [Environment]::NewLine)
    $MigrationDryRun = Invoke-DevKit -Arguments @('setup', '-Path', $MigrationGuardProject, '-DryRun')
    Write-Check -Condition ($MigrationDryRun.ExitCode -eq 0) -Message 'dry run reports a real tool folder without changing it'
    Write-Check -Condition ($MigrationDryRun.Output -match 'Migration required') -Message 'dry run names the required migration'
    $MigrationNoForce = Invoke-DevKit -Arguments @('setup', '-Path', $MigrationGuardProject)
    Write-Check -Condition ($MigrationNoForce.ExitCode -eq 4) -Message 'setup refuses a real tool folder without migration'
    Write-Check -Condition ($MigrationNoForce.Output -match 'Migration is required') -Message 'real tool folder error explains that migration is required'
    Assert-NoPath -Path (Join-Path $MigrationGuardProject '.devkit/generated') -Label 'migration refusal happens before generation'
    $MigrationForcePhase = Invoke-DevKit -Arguments @('setup', '-Path', $MigrationGuardProject, '-Force')
    Write-Check -Condition ($MigrationForcePhase.ExitCode -eq 0) -Message "setup -Force migrates a real tool folder: $($MigrationForcePhase.Output)"
    Assert-Content -Path (Join-Path $MigrationGuardProject '.devkit/profile/tools/opencode/keep.txt') -Pattern 'user tool content' -Label 'migration preserves real tool content in the overlay'
    $MigratedGuardTarget = Get-DevKitLinkTarget -Path $MigrationGuardRoot
    Write-Check -Condition (Test-DevKitSamePath -FirstPath $MigratedGuardTarget -SecondPath (Join-Path $MigrationGuardProject '.devkit/generated/tools/opencode')) -Message 'migrated real root becomes a managed tool link'
    Assert-Path -Path (Join-Path $MigrationGuardProject '.devkit/generated/tools/opencode/keep.txt') -Label 'migrated arbitrary file is exposed in the generated tool folder'

    $OldGeneratedOpenCode = Join-Path $Plain '.devkit/generated/opencode'
    New-Item -ItemType Directory -Path $OldGeneratedOpenCode -Force | Out-Null
    Remove-DevKitLinkPath -Path (Join-Path $Plain '.opencode')
    $null = New-DevKitDirectoryLink -LinkPath (Join-Path $Plain '.opencode') -TargetPath $OldGeneratedOpenCode
    $ManagedRetarget = Invoke-DevKit -Arguments @('setup', '-Path', $Plain)
    Write-Check -Condition ($ManagedRetarget.ExitCode -eq 0) -Message "old managed root retargets without -Force: $($ManagedRetarget.Output)"
    $RetargetedRoot = Get-DevKitLinkTarget -Path (Join-Path $Plain '.opencode')
    Write-Check -Condition (Test-DevKitSamePath -FirstPath $RetargetedRoot -SecondPath (Join-Path $Plain '.devkit/generated/tools/opencode')) -Message 'old managed root resolves to the new tool folder'
    Assert-NoPath -Path $OldGeneratedOpenCode -Label 'old generated tool folder removed after retargeting'

    $ExternalToolRoot = Join-Path $TestRoot 'external-tool-root'
    New-Item -ItemType Directory -Path $ExternalToolRoot -Force | Out-Null
    Remove-DevKitLinkPath -Path (Join-Path $Plain '.opencode')
    $null = New-DevKitDirectoryLink -LinkPath (Join-Path $Plain '.opencode') -TargetPath $ExternalToolRoot
    $ExternalNoForce = Invoke-DevKit -Arguments @('setup', '-Path', $Plain)
    Write-Check -Condition ($ExternalNoForce.ExitCode -eq 4) -Message 'non-DevKit root link still requires -Force'
    $ExternalTargetAfterRefusal = Get-DevKitLinkTarget -Path (Join-Path $Plain '.opencode')
    Write-Check -Condition (Test-DevKitSamePath -FirstPath $ExternalTargetAfterRefusal -SecondPath $ExternalToolRoot) -Message 'refused external root link is unchanged'
    $ExternalForced = Invoke-DevKit -Arguments @('setup', '-Path', $Plain, '-Force')
    Write-Check -Condition ($ExternalForced.ExitCode -eq 0) -Message 'explicit force replaces an external root link'
    Assert-Path -Path $ExternalToolRoot -Label 'external root link target preserved'

    $RetiredGeneratedTool = Join-Path $Plain '.devkit/generated/tools/retired-tool'
    Write-DevKitTextFile -Path (Join-Path $RetiredGeneratedTool 'stale.txt') -Content ('stale' + [Environment]::NewLine)
    Set-TestConfig -Path (Join-Path $Plain '.devkit/config.json') -Mutate {
        param($Config)
        $Config.tools.openclaude = $false
    }
    $DisableToolSetup = Invoke-DevKit -Arguments @('setup', '-Path', $Plain)
    Write-Check -Condition ($DisableToolSetup.ExitCode -eq 0) -Message 'setup cleans stale and disabled generated tool folders'
    Assert-NoPath -Path $RetiredGeneratedTool -Label 'stale generated tool folder removed'
    Assert-NoPath -Path (Join-Path $Plain '.devkit/generated/tools/openclaude') -Label 'disabled generated tool folder removed'
    Assert-NoPath -Path (Join-Path $Plain '.openclaude') -Label 'disabled managed root link removed'
    $DisabledRealRoot = Join-Path $Plain '.openclaude'
    $DisabledRealFile = Join-Path $DisabledRealRoot 'keep.txt'
    Write-DevKitTextFile -Path $DisabledRealFile -Content ('disabled user tool content' + [Environment]::NewLine)
    $DisabledRealSetup = Invoke-DevKit -Arguments @('setup', '-Path', $Plain)
    Write-Check -Condition ($DisabledRealSetup.ExitCode -eq 0) -Message 'disabled real tool root does not require migration'
    Assert-Content -Path $DisabledRealFile -Pattern 'disabled user tool content' -Label 'disabled real tool root is never deleted'

    $LinksScriptPath = Join-Path $script:RuntimeRoot 'src/Lib/Links.ps1'
    $LinksScriptText = [System.IO.File]::ReadAllText($LinksScriptPath)
    $FileCopyProject = Join-Path $TestRoot 'file-copy-project'
    $FileCopyInit = Invoke-DevKit -Arguments @('init', '-Path', $FileCopyProject, '-ProjectId', 'file-copy-project')
    Write-Check -Condition ($FileCopyInit.ExitCode -eq 0) -Message 'file-copy fallback fixture initializes'
    try {
        $ModifiedLinks = $LinksScriptText.Replace('    $FirstError = $null', "    throw 'simulated file link failure'")
        Write-Check -Condition ($ModifiedLinks -ne $LinksScriptText) -Message 'file-link failure injection applies'
        Write-DevKitTextFile -Path $LinksScriptPath -Content $ModifiedLinks
        $FileCopySetup = Invoke-DevKit -Arguments @('setup', '-Path', $FileCopyProject)
        Write-Check -Condition ($FileCopySetup.ExitCode -eq 0) -Message "file-link failure falls back to copies: $($FileCopySetup.Output)"
        $CopiedDefinitionPath = Join-Path $FileCopyProject '.devkit/generated/tools/opencode/agents/project-devkit.md'
        $CopiedDefinitionItem = Get-Item -LiteralPath $CopiedDefinitionPath -Force
        Write-Check -Condition (-not (Test-DevKitIsLink -Item $CopiedDefinitionItem)) -Message 'fallback definition is a real file copy'
        Write-Check -Condition ((Get-DevKitFileHash -Path $CopiedDefinitionPath) -eq (Get-DevKitFileHash -Path (Join-Path $FileCopyProject '.devkit/generated/agents/project-devkit/AGENT.md'))) -Message 'fallback definition copy is byte-identical'
        $FileCopyValidate = Invoke-DevKit -Arguments @('validate', '-Path', $FileCopyProject)
        Write-Check -Condition ($FileCopyValidate.ExitCode -eq 0) -Message 'validation accepts byte-identical definition fallback copies'
    }
    finally {
        Write-DevKitTextFile -Path $LinksScriptPath -Content $LinksScriptText
    }

    $DirectoryCopyProject = Join-Path $TestRoot 'directory-copy-project'
    $DirectoryCopyInit = Invoke-DevKit -Arguments @('init', '-Path', $DirectoryCopyProject, '-ProjectId', 'directory-copy-project')
    Write-Check -Condition ($DirectoryCopyInit.ExitCode -eq 0) -Message 'directory-copy fallback fixture initializes'
    try {
        $Injection = "    if (`$LinkPath -match '[\\/]tools[\\/][^\\/]+[\\/]skills`$') { throw 'simulated directory link failure' }" + [Environment]::NewLine + '    $SymlinkError = ''not attempted'''
        $ModifiedLinks = $LinksScriptText.Replace('    $SymlinkError = ''not attempted''', $Injection)
        Write-Check -Condition ($ModifiedLinks -ne $LinksScriptText) -Message 'directory-link failure injection applies'
        Write-DevKitTextFile -Path $LinksScriptPath -Content $ModifiedLinks
        $DirectoryCopySetup = Invoke-DevKit -Arguments @('setup', '-Path', $DirectoryCopyProject)
        Write-Check -Condition ($DirectoryCopySetup.ExitCode -eq 0) -Message "directory-link failure falls back to a skills copy: $($DirectoryCopySetup.Output)"
        $CopiedSkillsPath = Join-Path $DirectoryCopyProject '.devkit/generated/tools/opencode/skills'
        $CopiedSkillsItem = Get-Item -LiteralPath $CopiedSkillsPath -Force
        Write-Check -Condition (-not (Test-DevKitIsLink -Item $CopiedSkillsItem)) -Message 'fallback shared skills path is a real directory copy'
        $SharedSkillsPath = Join-Path $DirectoryCopyProject '.devkit/generated/skills'
        Write-Check -Condition ((Get-DevKitDirectoryContentHash -Path $CopiedSkillsPath) -eq (Get-DevKitDirectoryContentHash -Path $SharedSkillsPath)) -Message 'fallback skills copy matches the complete canonical tree'
        $DirectoryCopyValidate = Invoke-DevKit -Arguments @('validate', '-Path', $DirectoryCopyProject)
        Write-Check -Condition ($DirectoryCopyValidate.ExitCode -eq 0) -Message "validation accepts an identical skills fallback copy: $($DirectoryCopyValidate.Output)"
        $CopyOnlyFile = Join-Path $CopiedSkillsPath 'copy-only.txt'
        Write-DevKitTextFile -Path $CopyOnlyFile -Content ('drift' + [Environment]::NewLine)
        $DirectoryDriftValidate = Invoke-DevKit -Arguments @('validate', '-Path', $DirectoryCopyProject)
        Write-Check -Condition ($DirectoryDriftValidate.ExitCode -eq 2) -Message 'validation rejects a differing skills fallback copy'
        Write-Check -Condition ($DirectoryDriftValidate.Output -match 'differs from the generated directory') -Message 'skills copy drift reports the whole-tree comparison failure'
    }
    finally {
        Write-DevKitTextFile -Path $LinksScriptPath -Content $LinksScriptText
    }
    $DirectoryCopyRepair = Invoke-DevKit -Arguments @('setup', '-Path', $DirectoryCopyProject)
    Write-Check -Condition ($DirectoryCopyRepair.ExitCode -eq 0) -Message 'setup repairs a drifted skills fallback copy'
    Assert-NoPath -Path (Join-Path $DirectoryCopyProject '.devkit/generated/tools/opencode/skills/copy-only.txt') -Label 'skills fallback drift removed'

    Write-Host ''
    Write-Host 'Test: existing tool folder migration' -ForegroundColor Cyan
    $MigrationProject = Join-Path $TestRoot 'migration-project'
    $MigrationInit = Invoke-DevKit -Arguments @('init', '-Path', $MigrationProject, '-ProjectId', 'migration-project', '-OpenClaude')
    Write-Check -Condition ($MigrationInit.ExitCode -eq 0) -Message 'migration fixture initializes both tools'
    $MigrationInitialSetup = Invoke-DevKit -Arguments @('setup', '-Path', $MigrationProject)
    Write-Check -Condition ($MigrationInitialSetup.ExitCode -eq 0) -Message 'migration fixture starts from a valid generated layout'

    $MigrationGeneratedOpenCodeConfig = Join-Path $MigrationProject '.devkit/generated/tools/opencode/opencode.json'
    $MigrationOpenCodeConfig = [System.IO.File]::ReadAllText($MigrationGeneratedOpenCodeConfig) | ConvertFrom-Json
    $MigrationOpenCodeConfig | Add-Member -NotePropertyName 'theme' -NotePropertyValue 'migration-theme'
    $MigrationOpenCodeConfig | Add-Member -NotePropertyName 'customSetting' -NotePropertyValue 'preserve-opencode'
    Write-DevKitTextFile -Path $MigrationGeneratedOpenCodeConfig -Content (($MigrationOpenCodeConfig | ConvertTo-Json -Depth 20) + [Environment]::NewLine)
    $MigrationGeneratedOpenClaudeConfig = Join-Path $MigrationProject '.devkit/generated/tools/openclaude/settings.routing.example.json'
    $MigrationOpenClaudeConfig = [System.IO.File]::ReadAllText($MigrationGeneratedOpenClaudeConfig) | ConvertFrom-Json
    $MigrationOpenClaudeConfig | Add-Member -NotePropertyName 'customSetting' -NotePropertyValue 'preserve-openclaude'
    Write-DevKitTextFile -Path $MigrationGeneratedOpenClaudeConfig -Content (($MigrationOpenClaudeConfig | ConvertTo-Json -Depth 20) + [Environment]::NewLine)

    $MigrationOpenCodeRoot = Join-Path $MigrationProject '.opencode'
    $MigrationOpenClaudeRoot = Join-Path $MigrationProject '.openclaude'
    Remove-DevKitLinkPath -Path $MigrationOpenCodeRoot
    Remove-DevKitLinkPath -Path $MigrationOpenClaudeRoot
    New-Item -ItemType Directory -Path $MigrationOpenCodeRoot -Force | Out-Null
    New-Item -ItemType Directory -Path $MigrationOpenClaudeRoot -Force | Out-Null
    $null = New-DevKitFileLink -LinkPath (Join-Path $MigrationOpenCodeRoot 'opencode.json') -TargetPath $MigrationGeneratedOpenCodeConfig
    Copy-Item -LiteralPath $MigrationGeneratedOpenClaudeConfig -Destination (Join-Path $MigrationOpenClaudeRoot 'settings.routing.example.json') -Force

    Write-DevKitTextFile -Path (Join-Path $MigrationOpenCodeRoot 'agents/custom-agent.md') -Content @'
---
description: Migrated custom OpenCode agent.
mode: subagent
---

# Custom OpenCode agent
'@
    Write-DevKitTextFile -Path (Join-Path $MigrationOpenClaudeRoot 'agents/claude-agent.md') -Content @'
---
name: claude-agent
description: Migrated custom OpenClaude agent.
---

# Custom OpenClaude agent
'@
    Copy-Item -LiteralPath (Join-Path $MigrationProject '.devkit/generated/agents/project-devkit/AGENT.md') -Destination (Join-Path $MigrationOpenCodeRoot 'agents/project-devkit.md') -Force
    $null = New-DevKitFileLink -LinkPath (Join-Path $MigrationOpenCodeRoot 'agents/managed-agent.md') -TargetPath (Join-Path $MigrationProject '.devkit/generated/agents/project-devkit/AGENT.md')
    Write-DevKitTextFile -Path (Join-Path $MigrationOpenCodeRoot 'agents/nested/task.md') -Content ('nested user agent content' + [Environment]::NewLine)

    Copy-Item -LiteralPath (Join-Path $MigrationProject '.devkit/skills/fixture-skill') -Destination (Join-Path $MigrationOpenCodeRoot 'skills/fixture-skill') -Recurse -Force
    Write-DevKitTextFile -Path (Join-Path $MigrationOpenCodeRoot 'skills/custom-skill/SKILL.md') -Content @'
---
name: custom-skill
description: Migrated shared custom skill.
---

# Migrated custom skill
'@
    Write-DevKitTextFile -Path (Join-Path $MigrationOpenClaudeRoot 'skills/claude-skill/SKILL.md') -Content @'
---
name: claude-skill
description: Migrated OpenClaude overlay skill shared by design.
---

# OpenClaude overlay skill
'@
    $null = New-DevKitDirectoryLink -LinkPath (Join-Path $MigrationOpenCodeRoot 'skills/managed-skill') -TargetPath (Join-Path $MigrationProject '.devkit/generated/skills/fixture-skill')
    Write-DevKitTextFile -Path (Join-Path $MigrationOpenCodeRoot 'command/custom.cmd') -Content ('@echo migrated command' + [Environment]::NewLine)
    Write-DevKitTextFile -Path (Join-Path $MigrationOpenCodeRoot 'plugins/custom.txt') -Content ('migrated plugin content' + [Environment]::NewLine)

    $MigrationWithoutForce = Invoke-DevKit -Arguments @('setup', '-Path', $MigrationProject)
    Write-Check -Condition ($MigrationWithoutForce.ExitCode -eq 4) -Message 'real-folder migration requires explicit -Force'
    Write-Check -Condition ($MigrationWithoutForce.Output -match 'devkit setup -Path.*-Force') -Message 'migration refusal prints the force command'
    Assert-NoPath -Path (Join-Path $MigrationProject '.devkit/profile/tools/opencode') -Label 'unapproved OpenCode overlay absent'
    Assert-NoPath -Path (Join-Path $MigrationProject '.devkit/profile/tools/openclaude') -Label 'unapproved OpenClaude overlay absent'
    Assert-Path -Path (Join-Path $MigrationOpenCodeRoot 'command/custom.cmd') -Label 'real root remains usable without -Force'

    $MigrateBoth = Invoke-DevKit -Arguments @('setup', '-Path', $MigrationProject, '-Force')
    Write-Check -Condition ($MigrateBoth.ExitCode -eq 0) -Message "staged migration succeeds for both tools: $($MigrateBoth.Output)"
    foreach ($ToolId in @('opencode', 'openclaude')) {
        $MigratedRoot = Get-Item -LiteralPath (Join-Path $MigrationProject ".$ToolId") -Force
        Write-Check -Condition (Test-DevKitIsLink -Item $MigratedRoot) -Message "$ToolId real root is replaced by a link"
        $MigratedTarget = Get-DevKitLinkTarget -Path $MigratedRoot.FullName
        Write-Check -Condition (Test-DevKitSamePath -FirstPath $MigratedTarget -SecondPath (Join-Path $MigrationProject ".devkit/generated/tools/$ToolId")) -Message "$ToolId migrated root targets its generated tool folder"
    }
    $OpenCodeOverlay = Join-Path $MigrationProject '.devkit/profile/tools/opencode'
    $OpenClaudeOverlay = Join-Path $MigrationProject '.devkit/profile/tools/openclaude'
    Assert-Content -Path (Join-Path $OpenCodeOverlay 'agents/custom-agent.md') -Pattern 'Custom OpenCode agent' -Label 'custom OpenCode agent preserved in overlay'
    Assert-Content -Path (Join-Path $OpenClaudeOverlay 'agents/claude-agent.md') -Pattern 'Custom OpenClaude agent' -Label 'custom OpenClaude agent preserved in overlay'
    Assert-Path -Path (Join-Path $MigrationProject '.opencode/agents/custom-agent.md') -Label 'custom OpenCode agent exposed to OpenCode'
    Assert-NoPath -Path (Join-Path $MigrationProject '.openclaude/agents/custom-agent.md') -Label 'OpenCode overlay agent stays out of OpenClaude'
    Assert-Path -Path (Join-Path $MigrationProject '.openclaude/agents/claude-agent.md') -Label 'custom OpenClaude agent exposed to OpenClaude'
    Assert-NoPath -Path (Join-Path $MigrationProject '.opencode/agents/claude-agent.md') -Label 'OpenClaude overlay agent stays out of OpenCode'
    Assert-NoPath -Path (Join-Path $OpenCodeOverlay 'agents/project-devkit.md') -Label 'byte-identical generated agent copy skipped'
    Assert-NoPath -Path (Join-Path $OpenCodeOverlay 'agents/managed-agent.md') -Label 'managed agent link skipped'
    Assert-NoPath -Path (Join-Path $OpenCodeOverlay 'skills/fixture-skill') -Label 'byte-identical installed skill copy skipped'
    Assert-NoPath -Path (Join-Path $OpenCodeOverlay 'skills/managed-skill') -Label 'managed skill link skipped'
    Assert-Path -Path (Join-Path $OpenCodeOverlay 'agents/nested/task.md') -Label 'nested overlay agent content preserved'
    Assert-NoPath -Path (Join-Path $MigrationProject '.opencode/agents/nested') -Label 'nested overlay agent content is not linked for discovery'
    foreach ($ToolId in @('opencode', 'openclaude')) {
        Assert-Path -Path (Join-Path $MigrationProject ".$ToolId/skills/custom-skill/SKILL.md") -Label "OpenCode overlay skill shared with $ToolId"
        Assert-Path -Path (Join-Path $MigrationProject ".$ToolId/skills/claude-skill/SKILL.md") -Label "OpenClaude overlay skill shared with $ToolId"
    }
    Assert-Content -Path (Join-Path $OpenCodeOverlay 'command/custom.cmd') -Pattern 'migrated command' -Label 'arbitrary command overlay preserved'
    Assert-Path -Path (Join-Path $MigrationProject '.opencode/command/custom.cmd') -Label 'arbitrary command overlay exposed'
    Assert-Content -Path (Join-Path $MigrationProject '.opencode/plugins/custom.txt') -Pattern 'migrated plugin content' -Label 'arbitrary plugin overlay exposed'
    $MigratedOpenCodeConfig = [System.IO.File]::ReadAllText($MigrationGeneratedOpenCodeConfig) | ConvertFrom-Json
    Write-Check -Condition ([string]$MigratedOpenCodeConfig.theme -eq 'migration-theme' -and [string]$MigratedOpenCodeConfig.customSetting -eq 'preserve-opencode') -Message 'linked effective OpenCode config content and custom settings survive migration'
    Write-Check -Condition ([string]$MigratedOpenCodeConfig.default_agent -eq 'project-devkit') -Message 'migrated OpenCode config keeps the managed default agent'
    $MigratedOpenClaudeConfig = [System.IO.File]::ReadAllText($MigrationGeneratedOpenClaudeConfig) | ConvertFrom-Json
    Write-Check -Condition ([string]$MigratedOpenClaudeConfig.customSetting -eq 'preserve-openclaude') -Message 'copy-adapter overlay config preserves custom settings'
    $MigrationIgnore = [System.IO.File]::ReadAllText((Join-Path $MigrationProject '.devkit/.gitignore'))
    Write-Check -Condition ($MigrationIgnore -match '(?m)^/profile/tools/\r?$') -Message 'project DevKit ignore excludes profile tools'
    $OverlayTracked = Invoke-TestGit -RepositoryPath (Join-Path $MigrationProject '.devkit') -Arguments @('ls-files', '--', 'profile/tools')
    Write-Check -Condition ([string]::IsNullOrWhiteSpace(($OverlayTracked.Output -join ''))) -Message 'migration stages no overlay content for commit'
    $OverlayIgnored = Invoke-TestGit -RepositoryPath (Join-Path $MigrationProject '.devkit') -Arguments @('check-ignore', '-q', '--', 'profile/tools/opencode')
    Write-Check -Condition ($OverlayIgnored.ExitCode -eq 0) -Message 'profile tools overlay is ignored by the project DevKit repository'
    $MigrationBackups = @(Get-ChildItem -LiteralPath (Join-Path $MigrationProject '.devkit/backups') -Recurse -File -Filter 'custom.cmd' -ErrorAction SilentlyContinue)
    Write-Check -Condition ($MigrationBackups.Count -ge 1) -Message 'full backup retains the original arbitrary tool content'
    $MigrationValidate = Invoke-DevKit -Arguments @('validate', '-Path', $MigrationProject)
    Write-Check -Condition ($MigrationValidate.ExitCode -eq 0) -Message "validation passes after migration: $($MigrationValidate.Output)"
    $BackupCountBeforeRerun = @(Get-ChildItem -LiteralPath (Join-Path $MigrationProject '.devkit/backups') -Directory -ErrorAction SilentlyContinue).Count
    $MigrationRerun = Invoke-DevKit -Arguments @('setup', '-Path', $MigrationProject)
    Write-Check -Condition ($MigrationRerun.ExitCode -eq 0) -Message 'migration rerun is idempotent without -Force'
    $BackupCountAfterRerun = @(Get-ChildItem -LiteralPath (Join-Path $MigrationProject '.devkit/backups') -Directory -ErrorAction SilentlyContinue).Count
    Write-Check -Condition ($BackupCountAfterRerun -eq $BackupCountBeforeRerun) -Message 'idempotent rerun creates no migration backup'
    Assert-Content -Path (Join-Path $OpenCodeOverlay 'agents/custom-agent.md') -Pattern 'Custom OpenCode agent' -Label 'idempotent rerun preserves the existing overlay'

    Write-DevKitTextFile -Path (Join-Path $OpenClaudeOverlay 'agents/disabled-agent.md') -Content ('disabled overlay agent' + [Environment]::NewLine)
    Write-DevKitTextFile -Path (Join-Path $OpenClaudeOverlay 'skills/disabled-skill/SKILL.md') -Content ('disabled overlay skill' + [Environment]::NewLine)
    Set-TestConfig -Path (Join-Path $MigrationProject '.devkit/config.json') -Mutate {
        param($Config)
        $Config.tools.openclaude = $false
    }
    $DisabledOverlaySetup = Invoke-DevKit -Arguments @('setup', '-Path', $MigrationProject)
    Write-Check -Condition ($DisabledOverlaySetup.ExitCode -eq 0) -Message 'setup leaves a disabled tool overlay on disk'
    Assert-Path -Path (Join-Path $OpenClaudeOverlay 'agents/disabled-agent.md') -Label 'disabled overlay agent remains on disk'
    Assert-Path -Path (Join-Path $OpenClaudeOverlay 'skills/disabled-skill/SKILL.md') -Label 'disabled overlay skill remains on disk'
    Assert-NoPath -Path (Join-Path $MigrationProject '.devkit/generated/skills/claude-skill') -Label 'disabled tool existing overlay skill does not contribute'
    Assert-NoPath -Path (Join-Path $MigrationProject '.devkit/generated/skills/disabled-skill') -Label 'disabled tool new overlay skill does not contribute'
    Assert-NoPath -Path (Join-Path $MigrationProject '.opencode/agents/claude-agent.md') -Label 'disabled tool overlay agent never crosses tools'
    Assert-Path -Path (Join-Path $MigrationProject '.devkit/generated/skills/custom-skill/SKILL.md') -Label 'enabled tool overlay skill still contributes'
    $DisabledOverlayValidate = Invoke-DevKit -Arguments @('validate', '-Path', $MigrationProject)
    Write-Check -Condition ($DisabledOverlayValidate.ExitCode -eq 0) -Message 'validation passes with a disabled overlay preserved on disk'

    Set-TestConfig -Path (Join-Path $MigrationProject '.devkit/config.json') -Mutate {
        param($Config)
        $Config.tools.openclaude = $true
    }
    $ReenabledOverlaySetup = Invoke-DevKit -Arguments @('setup', '-Path', $MigrationProject)
    Write-Check -Condition ($ReenabledOverlaySetup.ExitCode -eq 0) -Message 're-enabling a tool reassembles its overlay'
    Assert-Path -Path (Join-Path $MigrationProject '.openclaude/agents/disabled-agent.md') -Label 're-enabled overlay agent is linked to its own tool'
    Assert-NoPath -Path (Join-Path $MigrationProject '.opencode/agents/disabled-agent.md') -Label 're-enabled overlay agent remains tool-scoped'
    Assert-Path -Path (Join-Path $MigrationProject '.devkit/generated/skills/disabled-skill/SKILL.md') -Label 're-enabled overlay skill joins the shared tree'

    Write-DevKitTextFile -Path (Join-Path $OpenClaudeOverlay 'skills/custom-skill/SKILL.md') -Content ('conflicting custom skill' + [Environment]::NewLine)
    $OverlaySkillConflict = Invoke-DevKit -Arguments @('setup', '-Path', $MigrationProject)
    Write-Check -Condition ($OverlaySkillConflict.ExitCode -ne 0) -Message 'different overlay content for one skill ID stops setup'
    Write-Check -Condition ($OverlaySkillConflict.Output -match 'overlay skill.*conflicts') -Message 'overlay skill conflict identifies the problem'
    Assert-Content -Path (Join-Path $MigrationProject '.devkit/generated/skills/custom-skill/SKILL.md') -Pattern 'Migrated custom skill' -Label 'skill conflict leaves the previous generated content usable'
    Remove-DevKitPath -Path (Join-Path $OpenClaudeOverlay 'skills/custom-skill')
    Copy-Item -LiteralPath (Join-Path $OpenCodeOverlay 'skills/custom-skill') -Destination (Join-Path $OpenClaudeOverlay 'skills/custom-skill') -Recurse -Force
    $IdenticalOverlaySkills = Invoke-DevKit -Arguments @('setup', '-Path', $MigrationProject)
    Write-Check -Condition ($IdenticalOverlaySkills.ExitCode -eq 0) -Message 'identical duplicate overlay skills collapse safely'
    $SharedCustomSkillTarget = Get-DevKitLinkTarget -Path (Join-Path $MigrationProject '.devkit/generated/skills/custom-skill')
    Write-Check -Condition (Test-DevKitSamePath -FirstPath $SharedCustomSkillTarget -SecondPath (Join-Path $OpenCodeOverlay 'skills/custom-skill')) -Message 'identical skill duplicates retain the earlier winning source'
    $IdenticalOverlayValidate = Invoke-DevKit -Arguments @('validate', '-Path', $MigrationProject)
    Write-Check -Condition ($IdenticalOverlayValidate.ExitCode -eq 0) -Message 'validation passes with identical overlay skill duplicates'

    Write-DevKitTextFile -Path (Join-Path $OpenClaudeOverlay 'skills/fixture-skill/SKILL.md') -Content ('conflicts with installed skill' + [Environment]::NewLine)
    $InstalledSkillConflict = Invoke-DevKit -Arguments @('setup', '-Path', $MigrationProject)
    Write-Check -Condition ($InstalledSkillConflict.ExitCode -ne 0) -Message 'an overlay cannot silently replace a different installed skill'
    Write-Check -Condition ($InstalledSkillConflict.Output -match 'fixture-skill.*conflicts|overlay skill.*conflicts') -Message 'installed skill conflict names the colliding ID'
    Remove-DevKitPath -Path (Join-Path $OpenClaudeOverlay 'skills/fixture-skill')
    $ConflictRepair = Invoke-DevKit -Arguments @('setup', '-Path', $MigrationProject)
    Write-Check -Condition ($ConflictRepair.ExitCode -eq 0) -Message 'removing a conflicting overlay skill repairs setup'

    Write-Host ''
    Write-Host 'Test: migration conflicts and rollback' -ForegroundColor Cyan
    $AgentConflictProject = Join-Path $TestRoot 'agent-conflict-project'
    $AgentConflictInit = Invoke-DevKit -Arguments @('init', '-Path', $AgentConflictProject, '-ProjectId', 'agent-conflict-project')
    Write-Check -Condition ($AgentConflictInit.ExitCode -eq 0) -Message 'agent conflict fixture initializes'
    $AgentConflictSetup = Invoke-DevKit -Arguments @('setup', '-Path', $AgentConflictProject)
    Write-Check -Condition ($AgentConflictSetup.ExitCode -eq 0) -Message 'agent conflict fixture starts from valid generated state'
    $AgentConflictRoot = Join-Path $AgentConflictProject '.opencode'
    Remove-DevKitLinkPath -Path $AgentConflictRoot
    $AgentConflictFile = Join-Path $AgentConflictRoot 'agents/project-devkit.md'
    Write-DevKitTextFile -Path $AgentConflictFile -Content ('conflicting project-devkit definition' + [Environment]::NewLine)
    $AgentConflictMigration = Invoke-DevKit -Arguments @('setup', '-Path', $AgentConflictProject, '-Force')
    Write-Check -Condition ($AgentConflictMigration.ExitCode -ne 0) -Message 'a conflicting migrated agent ID stops setup'
    Write-Check -Condition ($AgentConflictMigration.Output -match 'overlay agent.*conflicts') -Message 'agent migration conflict identifies the collision'
    Assert-Content -Path $AgentConflictFile -Pattern 'conflicting project-devkit definition' -Label 'agent conflict leaves the original real folder usable'
    Assert-NoPath -Path (Join-Path $AgentConflictProject '.devkit/profile/tools/opencode') -Label 'failed agent migration removes its new overlay'
    $AgentConflictTemp = @(Get-ChildItem -LiteralPath $AgentConflictProject -Force | Where-Object { $_.Name -like '.opencode.devkit-migration-*' })
    Write-Check -Condition ($AgentConflictTemp.Count -eq 0) -Message 'failed agent migration leaves no temporary root link'

    $RollbackProject = Join-Path $TestRoot 'migration-rollback-project'
    $RollbackInit = Invoke-DevKit -Arguments @('init', '-Path', $RollbackProject, '-ProjectId', 'migration-rollback-project')
    Write-Check -Condition ($RollbackInit.ExitCode -eq 0) -Message 'rollback fixture initializes'
    $RollbackSetup = Invoke-DevKit -Arguments @('setup', '-Path', $RollbackProject)
    Write-Check -Condition ($RollbackSetup.ExitCode -eq 0) -Message 'rollback fixture starts from valid generated state'
    $RollbackRoot = Join-Path $RollbackProject '.opencode'
    Remove-DevKitLinkPath -Path $RollbackRoot
    $RollbackKeep = Join-Path $RollbackRoot 'keep.txt'
    Write-DevKitTextFile -Path $RollbackKeep -Content ('original root after rollback' + [Environment]::NewLine)
    $MigrationScriptPath = Join-Path $script:RuntimeRoot 'src/Lib/Migration.ps1'
    $MigrationScriptText = [System.IO.File]::ReadAllText($MigrationScriptPath)
    try {
        $ModifiedMigration = $MigrationScriptText.Replace('    $Migration.RootMoved = $true', "    `$Migration.RootMoved = `$true" + [Environment]::NewLine + "    throw 'simulated post-move migration failure'")
        Write-Check -Condition ($ModifiedMigration -ne $MigrationScriptText) -Message 'post-move migration failure injection applies'
        Write-DevKitTextFile -Path $MigrationScriptPath -Content $ModifiedMigration
        $FailedMigration = Invoke-DevKit -Arguments @('setup', '-Path', $RollbackProject, '-Force')
        Write-Check -Condition ($FailedMigration.ExitCode -ne 0) -Message 'injected post-move failure stops migration'
        Write-Check -Condition ($FailedMigration.Output -match 'simulated post-move migration failure') -Message 'post-move failure reports the injected cause'
        $RollbackRootItem = Get-Item -LiteralPath $RollbackRoot -Force
        Write-Check -Condition ($RollbackRootItem.PSIsContainer -and -not (Test-DevKitIsLink -Item $RollbackRootItem)) -Message 'rollback restores the original real root directory'
        Assert-Content -Path $RollbackKeep -Pattern 'original root after rollback' -Label 'rollback leaves the original folder usable'
        Assert-NoPath -Path (Join-Path $RollbackProject '.devkit/profile/tools/opencode') -Label 'rollback removes the overlay created by the failed migration'
        $RollbackTemp = @(Get-ChildItem -LiteralPath $RollbackProject -Force | Where-Object { $_.Name -like '.opencode.devkit-migration-*' })
        Write-Check -Condition ($RollbackTemp.Count -eq 0) -Message 'rollback removes the temporary root link'
    }
    finally {
        Write-DevKitTextFile -Path $MigrationScriptPath -Content $MigrationScriptText
    }
    $RollbackRetry = Invoke-DevKit -Arguments @('setup', '-Path', $RollbackProject, '-Force')
    Write-Check -Condition ($RollbackRetry.ExitCode -eq 0) -Message 'migration can be retried after a clean rollback'
    $RollbackValidate = Invoke-DevKit -Arguments @('validate', '-Path', $RollbackProject)
    Write-Check -Condition ($RollbackValidate.ExitCode -eq 0) -Message 'validation passes after rollback and retry'

    $ExistingOverlayProject = Join-Path $TestRoot 'existing-overlay-project'
    $ExistingOverlayInit = Invoke-DevKit -Arguments @('init', '-Path', $ExistingOverlayProject, '-ProjectId', 'existing-overlay-project')
    Write-Check -Condition ($ExistingOverlayInit.ExitCode -eq 0) -Message 'existing overlay fixture initializes'
    $ExistingOverlaySetup = Invoke-DevKit -Arguments @('setup', '-Path', $ExistingOverlayProject)
    Write-Check -Condition ($ExistingOverlaySetup.ExitCode -eq 0) -Message 'existing overlay fixture starts from valid generated state'
    $ExistingOverlayRoot = Join-Path $ExistingOverlayProject '.opencode'
    Remove-DevKitLinkPath -Path $ExistingOverlayRoot
    $ExistingOverlayRootFile = Join-Path $ExistingOverlayRoot 'keep.txt'
    Write-DevKitTextFile -Path $ExistingOverlayRootFile -Content ('real root wins on destination conflict' + [Environment]::NewLine)
    $ExistingOverlayPath = Join-Path $ExistingOverlayProject '.devkit/profile/tools/opencode'
    $ExistingOverlayFile = Join-Path $ExistingOverlayPath 'existing.txt'
    Write-DevKitTextFile -Path $ExistingOverlayFile -Content ('existing overlay is never merged' + [Environment]::NewLine)
    $ExistingBackupCount = @(Get-ChildItem -LiteralPath (Join-Path $ExistingOverlayProject '.devkit/backups') -Directory -ErrorAction SilentlyContinue).Count
    $ExistingOverlayMigration = Invoke-DevKit -Arguments @('setup', '-Path', $ExistingOverlayProject, '-Force')
    Write-Check -Condition ($ExistingOverlayMigration.ExitCode -eq 4) -Message 'an existing overlay destination stops migration'
    Write-Check -Condition ($ExistingOverlayMigration.Output -match 'Refusing to merge or overwrite') -Message 'existing overlay error explains the no-merge rule'
    Assert-Content -Path $ExistingOverlayRootFile -Pattern 'real root wins on destination conflict' -Label 'existing destination refusal leaves the real root unchanged'
    Assert-Content -Path $ExistingOverlayFile -Pattern 'existing overlay is never merged' -Label 'existing destination refusal leaves the overlay unchanged'
    $ExistingBackupAfter = @(Get-ChildItem -LiteralPath (Join-Path $ExistingOverlayProject '.devkit/backups') -Directory -ErrorAction SilentlyContinue).Count
    Write-Check -Condition ($ExistingBackupAfter -eq $ExistingBackupCount) -Message 'existing destination refusal happens before backup or migration changes'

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
    $null = Invoke-TestGit -RepositoryPath $script:SkillWorkRoot -Arguments @('tag', 'v1.1.0')
    $null = Invoke-TestGit -RepositoryPath $script:SkillWorkRoot -Arguments @('tag', 'v2.0.0-rc.1')
    $TagPush2 = Invoke-TestGit -RepositoryPath $script:SkillWorkRoot -Arguments @('push', $script:SkillBareRoot, 'refs/tags/v1.1.0', 'refs/tags/v2.0.0-rc.1')
    if ($TagPush2.ExitCode -ne 0) {
        throw "Failed to publish the updated skill fixture tags: $($TagPush2.Output -join ' ')"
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
    Write-Host 'Test: skill release tracking' -ForegroundColor Cyan
    $ReleaseStatus = Invoke-DevKit -Arguments @('skills', 'status', '-Path', $Plain)
    Write-Check -Condition ($ReleaseStatus.Output -match 'release v1\.1\.0') -Message 'skills status shows the resolved release tag'
    $AutoUpgradedLock = [System.IO.File]::ReadAllText($SkillLockPath) | ConvertFrom-Json
    $AutoUpgradedEntry = @($AutoUpgradedLock.skills | Where-Object { $_.id -eq 'release-mandatory' })[0]
    Write-Check -Condition ($null -ne $AutoUpgradedEntry) -Message 'mandatory release skill has a lock entry'
    if ($null -ne $AutoUpgradedEntry) {
        Write-Check -Condition ([string]$AutoUpgradedEntry.tag -eq 'v1.1.0') -Message 'setup upgrades a release-tracked skill to the newest stable tag'
        Write-Check -Condition ([string]$AutoUpgradedEntry.ref -eq $script:SkillRef2) -Message 'setup records the resolved release commit'
    }
    $StableReleaseContent = [System.IO.File]::ReadAllText((Join-Path $Plain '.devkit/skills/release-mandatory/SKILL.md'))
    Write-Check -Condition ($StableReleaseContent -match 'Version 2\.') -Message 'release upgrade installs the stable tag content'

    $ReleaseAdd = Invoke-DevKit -Arguments @('skills', 'add', 'release-skill', '-Path', $Plain)
    Write-Check -Condition ($ReleaseAdd.ExitCode -eq 0) -Message "skills add installs the release-tracked optional skill: $($ReleaseAdd.Output)"
    $ReleaseAddLock = [System.IO.File]::ReadAllText($SkillLockPath) | ConvertFrom-Json
    $ReleaseAddEntry = @($ReleaseAddLock.skills | Where-Object { $_.id -eq 'release-skill' })[0]
    Write-Check -Condition ($null -ne $ReleaseAddEntry) -Message 'release-tracked optional skill has a lock entry'
    if ($null -ne $ReleaseAddEntry) {
        Write-Check -Condition ([string]$ReleaseAddEntry.tag -eq 'v1.1.0') -Message 'skills add resolves the latest stable tag'
        Write-Check -Condition ([string]$ReleaseAddEntry.ref -eq $script:SkillRef2) -Message 'skills add records the resolved commit SHA'
    }

    $FallbackAdd = Invoke-DevKit -Arguments @('skills', 'add', 'release-fallback', '-Path', $Plain)
    Write-Check -Condition ($FallbackAdd.ExitCode -eq 0) -Message "skills add installs from a source without release tags: $($FallbackAdd.Output)"
    $FallbackLock = [System.IO.File]::ReadAllText($SkillLockPath) | ConvertFrom-Json
    $FallbackEntry = @($FallbackLock.skills | Where-Object { $_.id -eq 'release-fallback' })[0]
    Write-Check -Condition ($null -ne $FallbackEntry) -Message 'fallback skill has a lock entry'
    if ($null -ne $FallbackEntry) {
        Write-Check -Condition ([string]$FallbackEntry.tag -eq '') -Message 'a source without stable tags falls back to the catalog ref'
        Write-Check -Condition ([string]$FallbackEntry.ref -eq $script:SkillRef) -Message 'fallback install records the catalog commit SHA'
    }

    Rename-Item -LiteralPath $script:SkillBareRootNoTags -NewName 'skill-source-notags-unavailable.git'
    try {
        $OfflineAdd = Invoke-DevKit -Arguments @('skills', 'add', 'release-fallback', '-Path', $Plain)
        Write-Check -Condition ($OfflineAdd.ExitCode -eq 0) -Message "an unreachable source keeps the installed release skill: $($OfflineAdd.Output)"
        $OfflineLock = [System.IO.File]::ReadAllText($SkillLockPath) | ConvertFrom-Json
        $OfflineEntry = @($OfflineLock.skills | Where-Object { $_.id -eq 'release-fallback' })[0]
        Write-Check -Condition ($null -ne $OfflineEntry -and [string]$OfflineEntry.ref -eq $script:SkillRef) -Message 'offline release check leaves the lock entry unchanged'
    }
    finally {
        Rename-Item -LiteralPath (Join-Path $TestRoot 'skill-source-notags-unavailable.git') -NewName 'skill-source-notags.git'
    }
    $CoreCatalogReleaseCheck = Invoke-DevKitScript -ScriptPath $CoreSkillCatalogScript -Arguments @('check', '-CatalogPath', $script:SkillCatalogCorePath)
    Write-Check -Condition ($CoreCatalogReleaseCheck.Output -match 'release-skill\s+optional\s+[0-9a-f]{40}\s+release=latest-stable') -Message 'core skill catalog check lists the release policy'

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
    Write-Host 'Test: SemVer precedence' -ForegroundColor Cyan
    $VersionOrder = @(
        '0.4.0-alpha',
        '0.4.0-alpha.1',
        '0.4.0-alpha.beta',
        '0.4.0-beta',
        '0.4.0-beta.2',
        '0.4.0-beta.11',
        '0.4.0-rc.1',
        '0.4.0',
        '0.4.1',
        '0.5.0-alpha.1'
    )
    for ($Index = 0; $Index -lt ($VersionOrder.Count - 1); $Index++) {
        $LowerVersion = $VersionOrder[$Index]
        $HigherVersion = $VersionOrder[$Index + 1]
        Write-Check -Condition ((Compare-DevKitVersion -Left $LowerVersion -Right $HigherVersion) -eq -1) -Message "SemVer orders $LowerVersion below $HigherVersion"
        Write-Check -Condition ((Compare-DevKitVersion -Left $HigherVersion -Right $LowerVersion) -eq 1) -Message "SemVer orders $HigherVersion above $LowerVersion"
    }
    Write-Check -Condition ((Compare-DevKitVersion -Left '0.4.0-alpha.1' -Right '0.4.0-alpha.1') -eq 0) -Message 'SemVer equal prereleases compare equal'
    Write-Check -Condition ((Compare-DevKitVersion -Left '0.4.0+build.1' -Right '0.4.0+build.2') -eq 0) -Message 'SemVer ignores build metadata'
    Write-Check -Condition ((Compare-DevKitVersion -Left '0.4.0-alpha.1+sha.abc' -Right '0.4.0-alpha.1') -eq 0) -Message 'SemVer ignores prerelease build metadata'
    Write-Check -Condition ((Compare-DevKitVersion -Left 'v0.4.0-alpha.1' -Right '0.4.0-alpha.1') -eq 0) -Message 'SemVer comparison accepts a leading v'
    Write-Check -Condition ((Compare-DevKitVersion -Left '1.0.0-1' -Right '1.0.0-alpha') -eq -1) -Message 'SemVer orders numeric prerelease identifiers below alphanumeric ones'
    Write-Check -Condition ((Compare-DevKitVersion -Left '0.4.0-alpha.2' -Right '0.4.0-alpha.10') -eq -1) -Message 'SemVer orders numeric prerelease identifiers numerically'

    Write-Host ''
    Write-Host 'Test: portable update' -ForegroundColor Cyan
    $UpdateCurrentVersion = ((Get-Content -LiteralPath (Join-Path $Portable '.devkit/engine/VERSION') -Raw).Trim())
    $PrereleaseSource = Join-Path $TestRoot 'update-prerelease-source'
    $null = Copy-DevKitRuntime -SourceRoot $script:RuntimeRoot -DestinationRoot $PrereleaseSource
    $PreviousRuntimeRoot = $env:DEVKIT_RUNTIME_ROOT
    try {
        foreach ($PrereleaseVersion in @('9.9.8-alpha.1', '9.9.8-alpha.2', '9.9.8-beta.1', '9.9.8-rc.1', '9.9.8')) {
            Set-TestRuntimeVersion -Root $PrereleaseSource -Version $PrereleaseVersion
            $env:DEVKIT_RUNTIME_ROOT = $PrereleaseSource
            $PrereleaseUpdate = Invoke-DevKit -Arguments @('update', '-Path', $Portable)
            $PrereleaseActual = ((Get-Content -LiteralPath (Join-Path $Portable '.devkit/engine/VERSION') -Raw).Trim())
            Write-Check -Condition ($PrereleaseUpdate.ExitCode -eq 0 -and $PrereleaseActual -eq $PrereleaseVersion) -Message "portable update advances to $PrereleaseVersion"
        }
        Set-TestRuntimeVersion -Root $PrereleaseSource -Version '9.9.8-rc.1'
        $env:DEVKIT_RUNTIME_ROOT = $PrereleaseSource
        $PrereleaseDowngrade = Invoke-DevKit -Arguments @('update', '-Path', $Portable)
    }
    finally {
        $env:DEVKIT_RUNTIME_ROOT = $PreviousRuntimeRoot
    }
    Write-Check -Condition ($PrereleaseDowngrade.ExitCode -eq 4) -Message 'prerelease older than its release is refused with exit code 4'
    Write-Check -Condition ($PrereleaseDowngrade.Output -match '-Force') -Message 'prerelease downgrade refusal names -Force'
    $UpdateBaselineVersion = '9.9.8'
    $UpdateSource = Join-Path $TestRoot 'update-source'
    $null = Copy-DevKitRuntime -SourceRoot $script:RuntimeRoot -DestinationRoot $UpdateSource
    Set-TestRuntimeVersion -Root $UpdateSource -Version '9.9.9'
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
    Write-Check -Condition ($Update.Output -match ('Updated portable engine ' + [regex]::Escape($UpdateBaselineVersion) + ' -> 9\.9\.9')) -Message 'update reports both versions'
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
