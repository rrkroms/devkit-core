# DevKit test suite: Tool templates

function New-TemplateTestProject {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Name,
        [switch]$OpenClaude,
        [switch]$PrivateDocs,
        [switch]$Portable
    )

    $Root = Join-Path $TestRoot $Name
    $Arguments = @('init', '-Path', $Root, '-ProjectId', $Name)
    if ($OpenClaude) { $Arguments += '-OpenClaude' }
    if ($PrivateDocs) { $Arguments += @('-PrivateData', 'docs') }
    if ($Portable) { $Arguments += @('-EngineMode', 'portable') }
    $Init = Invoke-DevKit -Arguments $Arguments
    if ($Init.ExitCode -ne 0) {
        throw "Template fixture init failed for '$Name': $($Init.Output)"
    }
    return $Root
}

function Set-TemplateTestFile {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Root,
        [Parameter(Mandatory = $true)][string]$ToolId,
        [Parameter(Mandatory = $true)][string]$RelativePath,
        [Parameter(Mandatory = $true)][string]$Content
    )

    $FullPath = Join-Path $Root ('.devkit/profile/tool-templates/' + $ToolId + '/' + $RelativePath)
    Write-DevKitTextFile -Path $FullPath -Content $Content
    return $FullPath
}

function Set-TemplateTestOverlayFile {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Root,
        [Parameter(Mandatory = $true)][string]$ToolId,
        [Parameter(Mandatory = $true)][string]$RelativePath,
        [Parameter(Mandatory = $true)][string]$Content
    )

    $FullPath = Join-Path $Root ('.devkit/profile/tools/' + $ToolId + '/' + $RelativePath)
    Write-DevKitTextFile -Path $FullPath -Content $Content
    return $FullPath
}

function Remove-TemplateTestPath {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Path
    )

    if (Test-Path -LiteralPath $Path) {
        Remove-DevKitPath -Path $Path
    }
}

function New-TemplateTestRelativeDirectoryLink {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$LinkPath,
        [Parameter(Mandatory = $true)][string]$TargetPath
    )

    if (-not ('DevKitTemplateTestDirectoryLink' -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.ComponentModel;
using System.Runtime.InteropServices;

public static class DevKitTemplateTestDirectoryLink
{
    private const uint SYMBOLIC_LINK_FLAG_DIRECTORY = 0x1;
    private const uint SYMBOLIC_LINK_FLAG_ALLOW_UNPRIVILEGED_CREATE = 0x2;

    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern bool CreateSymbolicLink(string lpSymlinkFileName, string lpFileName, uint dwFlags);

    public static void Create(string linkPath, string targetPath)
    {
        bool created = CreateSymbolicLink(
            linkPath,
            targetPath,
            SYMBOLIC_LINK_FLAG_DIRECTORY | SYMBOLIC_LINK_FLAG_ALLOW_UNPRIVILEGED_CREATE);
        if (!created)
        {
            throw new Win32Exception(Marshal.GetLastWin32Error());
        }
    }
}
'@
    }
    [DevKitTemplateTestDirectoryLink]::Create($LinkPath, $TargetPath)
}

function Read-TemplateTestJson {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Path
    )

    return ([System.IO.File]::ReadAllText($Path) | ConvertFrom-Json)
}

function Get-TemplateTestOpenCodeConfig {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Root
    )

    return Read-TemplateTestJson -Path (Join-Path $Root '.devkit/generated/tools/opencode/opencode.json')
}

function Get-TemplateTestPermissionKeys {
    [CmdletBinding()]
    param(
        [AllowNull()]$Permissions
    )

    $Keys = @()
    foreach ($Rule in @($Permissions)) {
        if ($null -eq $Rule) { continue }
        $Keys += ([string](Get-DevKitProperty -Object $Rule -Name 'action' -Default '')) + '|' +
            ([string](Get-DevKitProperty -Object $Rule -Name 'resource' -Default '')) + '|' +
            ([string](Get-DevKitProperty -Object $Rule -Name 'effect' -Default ''))
    }
    return @($Keys)
}

function Get-TemplateTestExpectedPermissionKeys {
    [CmdletBinding()]
    param(
        [AllowNull()][object[]]$Layers = @()
    )

    $Keys = @()
    $Seen = @{}
    foreach ($Layer in @($Layers)) {
        foreach ($Key in @(Get-TemplateTestPermissionKeys -Permissions $Layer)) {
            if (-not $Seen.ContainsKey($Key)) {
                $Seen[$Key] = $true
                $Keys += $Key
            }
        }
    }
    return @($Keys)
}

function Test-TemplateTestRuleExists {
    [CmdletBinding()]
    param(
        [AllowNull()]$Permissions,
        [Parameter(Mandatory = $true)][string]$Action,
        [Parameter(Mandatory = $true)][string]$Resource,
        [Parameter(Mandatory = $true)][string]$Effect
    )

    $Key = $Action + '|' + $Resource + '|' + $Effect
    return (@(Get-TemplateTestPermissionKeys -Permissions $Permissions) -contains $Key)
}

function Test-TemplateTestLinkedTo {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string]$ExpectedPath
    )

    $Item = Get-Item -LiteralPath $Path -Force -ErrorAction SilentlyContinue
    if ($null -eq $Item -or -not (Test-DevKitIsLink -Item $Item)) {
        return $false
    }
    $Target = Get-DevKitLinkTarget -Path $Path
    if ([string]::IsNullOrWhiteSpace([string]$Target)) {
        return $false
    }
    return (Test-DevKitSamePath -FirstPath $Target -SecondPath $ExpectedPath)
}

Write-Host 'Test: tool template init, ignore and tracking boundaries' -ForegroundColor Cyan
$TemplateInitRoot = New-TemplateTestProject -Name 'template-init'
Assert-NoPath -Path (Join-Path $TemplateInitRoot '.devkit/profile/tool-templates') -Label 'init creates no template directory'
$TemplateInitSetup = Invoke-DevKit -Arguments @('setup', '-Path', $TemplateInitRoot)
Write-Check -Condition ($TemplateInitSetup.ExitCode -eq 0) -Message "setup without templates succeeds: $($TemplateInitSetup.Output)"
Assert-NoPath -Path (Join-Path $TemplateInitRoot '.devkit/profile/tool-templates') -Label 'setup without templates creates no template directory'
$TemplateIgnoreText = [System.IO.File]::ReadAllText((Join-Path $TemplateInitRoot '.devkit/.gitignore'))
Write-Check -Condition ($TemplateIgnoreText -match '(?m)^/profile/tools/\r?$') -Message 'devkit ignore keeps the local overlay directory'
Write-Check -Condition (-not ($TemplateIgnoreText -match '(?m)^/profile/tool-templates/?\r?$')) -Message 'devkit ignore does not ignore tracked tool templates'

$TemplateInitAgent = Set-TemplateTestFile `
    -Root $TemplateInitRoot `
    -ToolId 'opencode' `
    -RelativePath 'agents/template-init-agent.md' `
    -Content (@'
---
description: Template init agent fixture.
mode: subagent
---

# Template init agent
'@ + [Environment]::NewLine)
$TemplateInitOverlay = Set-TemplateTestOverlayFile `
    -Root $TemplateInitRoot `
    -ToolId 'opencode' `
    -RelativePath 'local-init.txt' `
    -Content ('local init overlay' + [Environment]::NewLine)
$TemplateInitTracked = Invoke-TestGit -RepositoryPath (Join-Path $TemplateInitRoot '.devkit') -Arguments @('check-ignore', '-q', '--', 'profile/tool-templates/opencode/agents/template-init-agent.md')
Write-Check -Condition ($TemplateInitTracked.ExitCode -ne 0) -Message 'tool template files are not ignored by the project DevKit repository'
$TemplateInitOverlayIgnored = Invoke-TestGit -RepositoryPath (Join-Path $TemplateInitRoot '.devkit') -Arguments @('check-ignore', '-q', '--', 'profile/tools/opencode/local-init.txt')
Write-Check -Condition ($TemplateInitOverlayIgnored.ExitCode -eq 0) -Message 'local overlay files remain ignored by the project DevKit repository'
$TemplateInitStatus = Invoke-TestGit -RepositoryPath (Join-Path $TemplateInitRoot '.devkit') -Arguments @('status', '--porcelain', '--untracked-files=all')
Write-Check -Condition (($TemplateInitStatus.Output -join "`n") -match 'profile/tool-templates/opencode/agents/template-init-agent\.md') -Message 'untracked template files appear in private status'
Write-Check -Condition (-not (($TemplateInitStatus.Output -join "`n") -match 'profile/tools/opencode/local-init\.txt')) -Message 'ignored local overlay files stay out of private status'
$TemplateInitSetup2 = Invoke-DevKit -Arguments @('setup', '-Path', $TemplateInitRoot)
Write-Check -Condition ($TemplateInitSetup2.ExitCode -eq 0) -Message "setup consumes the init template fixture: $($TemplateInitSetup2.Output)"
Assert-Path -Path (Join-Path $TemplateInitRoot '.opencode/agents/template-init-agent.md') -Label 'template agent exposed to OpenCode'
Assert-Path -Path (Join-Path $TemplateInitRoot '.opencode/local-init.txt') -Label 'local overlay entry exposed to OpenCode'
$TemplateInitFiles = Invoke-TestGit -RepositoryPath (Join-Path $TemplateInitRoot '.devkit') -Arguments @('ls-files', '--', 'profile/tool-templates')
Write-Check -Condition ([string]::IsNullOrWhiteSpace(($TemplateInitFiles.Output -join ''))) -Message 'setup does not stage tool templates'

Write-Host ''
Write-Host 'Test: OpenCode config precedence and permission merging' -ForegroundColor Cyan
$ConfigRoot = New-TemplateTestProject -Name 'template-config' -PrivateDocs
$EngineOpenCodePath = Join-Path $script:RuntimeRoot 'templates/opencode/opencode.base.json'
$EngineOpenCode = Read-TemplateTestJson -Path $EngineOpenCodePath
$EnginePermissions = @(Get-DevKitProperty -Object $EngineOpenCode -Name 'permissions' -Default @())
$PrivateRules = @([pscustomobject]@{ action = 'edit'; resource = 'docs/private/**'; effect = 'deny' })
$TemplateRules = @(
    [pscustomobject]@{ action = 'read'; resource = 'template-only/*'; effect = 'allow' },
    [pscustomobject]@{ action = 'shell'; resource = 'git status *'; effect = 'allow' },
    [pscustomobject]@{ action = 'read'; resource = '*.env'; effect = 'deny' }
)
$TemplateOpenCodePath = Set-TemplateTestFile `
    -Root $ConfigRoot `
    -ToolId 'opencode' `
    -RelativePath 'opencode.json' `
    -Content (@'
{
  "theme": "template-theme",
  "model": "template-model",
  "default_agent": "template-default",
  "permissions": [
    { "action": "read", "resource": "template-only/*", "effect": "allow" },
    { "action": "shell", "resource": "git status *", "effect": "allow" },
    { "action": "read", "resource": "*.env", "effect": "deny" }
  ]
}
'@ + [Environment]::NewLine)
$ConfigSetup = Invoke-DevKit -Arguments @('setup', '-Path', $ConfigRoot)
Write-Check -Condition ($ConfigSetup.ExitCode -eq 0) -Message "template OpenCode config setup succeeds: $($ConfigSetup.Output)"
$Config = Get-TemplateTestOpenCodeConfig -Root $ConfigRoot
Write-Check -Condition ([string](Get-DevKitProperty -Object $Config -Name 'theme' -Default '') -eq 'template-theme') -Message 'template config overrides engine non-permission defaults'
Write-Check -Condition ([string](Get-DevKitProperty -Object $Config -Name 'model' -Default '') -eq 'template-model') -Message 'template config supplies new non-permission properties'
Write-Check -Condition ([string](Get-DevKitProperty -Object $Config -Name '$schema' -Default '') -eq [string](Get-DevKitProperty -Object $EngineOpenCode -Name '$schema' -Default '')) -Message 'template config keeps the engine schema property'
Write-Check -Condition ([string](Get-DevKitProperty -Object $Config -Name 'default_agent' -Default '') -eq 'project-devkit') -Message 'template config cannot change default_agent'
$ConfigPermissions = @(Get-DevKitProperty -Object $Config -Name 'permissions' -Default @())
$ExpectedTemplateKeys = @(Get-TemplateTestExpectedPermissionKeys -Layers @($TemplateRules, $EnginePermissions, $PrivateRules))
Write-Check -Condition ((Get-TemplateTestPermissionKeys -Permissions $ConfigPermissions) -join ';' -eq ($ExpectedTemplateKeys -join ';')) -Message 'template permissions replace the base array and append missing engine and private rules'
Write-Check -Condition ((@(Get-TemplateTestPermissionKeys -Permissions $ConfigPermissions | Where-Object { $_ -eq 'shell|git status *|allow' })).Count -eq 1) -Message 'template permission duplicates collapse exactly'
Write-Check -Condition (Test-TemplateTestRuleExists -Permissions $ConfigPermissions -Action 'external_directory' -Resource '*' -Effect 'ask') -Message 'engine rules missing from template permissions are added'
Write-Check -Condition (Test-TemplateTestRuleExists -Permissions $ConfigPermissions -Action 'edit' -Resource 'docs/private/**' -Effect 'deny') -Message 'private-data permission rules are added to template permissions'

$LocalRules = @(
    [pscustomobject]@{ action = 'read'; resource = 'local-only/*'; effect = 'deny' },
    [pscustomobject]@{ action = 'read'; resource = '*.env'; effect = 'deny' }
)
$LocalOpenCodePath = Set-TemplateTestOverlayFile `
    -Root $ConfigRoot `
    -ToolId 'opencode' `
    -RelativePath 'opencode.json' `
    -Content (@'
{
  "theme": "local-theme",
  "localFlag": true,
  "default_agent": "local-default",
  "permissions": [
    { "action": "read", "resource": "local-only/*", "effect": "deny" },
    { "action": "read", "resource": "*.env", "effect": "deny" }
  ]
}
'@ + [Environment]::NewLine)
$LocalSetup = Invoke-DevKit -Arguments @('setup', '-Path', $ConfigRoot)
Write-Check -Condition ($LocalSetup.ExitCode -eq 0) -Message "local overlay config setup succeeds: $($LocalSetup.Output)"
$LocalConfig = Get-TemplateTestOpenCodeConfig -Root $ConfigRoot
Write-Check -Condition ([string](Get-DevKitProperty -Object $LocalConfig -Name 'theme' -Default '') -eq 'local-theme') -Message 'local config overrides template non-permission properties'
Write-Check -Condition ([string](Get-DevKitProperty -Object $LocalConfig -Name 'model' -Default '') -eq 'template-model') -Message 'local config inherits unspecified template properties'
Write-Check -Condition ([bool](Get-DevKitProperty -Object $LocalConfig -Name 'localFlag' -Default $false)) -Message 'local config adds new non-permission properties'
Write-Check -Condition ([string](Get-DevKitProperty -Object $LocalConfig -Name 'default_agent' -Default '') -eq 'project-devkit') -Message 'local config cannot change default_agent'
$LocalPermissions = @(Get-DevKitProperty -Object $LocalConfig -Name 'permissions' -Default @())
$ExpectedLocalKeys = @(Get-TemplateTestExpectedPermissionKeys -Layers @($LocalRules, $EnginePermissions, $PrivateRules))
Write-Check -Condition ((Get-TemplateTestPermissionKeys -Permissions $LocalPermissions) -join ';' -eq ($ExpectedLocalKeys -join ';')) -Message 'local permissions replace earlier arrays and append missing engine and private rules'
Write-Check -Condition (-not (Test-TemplateTestRuleExists -Permissions $LocalPermissions -Action 'read' -Resource 'template-only/*' -Effect 'allow')) -Message 'permission arrays are not unioned across template and local layers'
Write-Check -Condition ((@(Get-TemplateTestPermissionKeys -Permissions $LocalPermissions | Where-Object { $_ -eq 'read|*.env|deny' })).Count -eq 1) -Message 'local permission duplicates collapse exactly'
Write-Check -Condition (Test-TemplateTestRuleExists -Permissions $LocalPermissions -Action 'edit' -Resource 'docs/private/**' -Effect 'deny') -Message 'private-data permission rules survive local permission replacement'

$LocalNullPath = Set-TemplateTestOverlayFile `
    -Root $ConfigRoot `
    -ToolId 'opencode' `
    -RelativePath 'opencode.json' `
    -Content (@'
{
  "theme": "local-null-permissions",
  "permissions": null
}
'@ + [Environment]::NewLine)
$LocalNullSetup = Invoke-DevKit -Arguments @('setup', '-Path', $ConfigRoot)
Write-Check -Condition ($LocalNullSetup.ExitCode -eq 0) -Message "null local permissions fall back safely: $($LocalNullSetup.Output)"
$LocalNullConfig = Get-TemplateTestOpenCodeConfig -Root $ConfigRoot
$LocalNullPermissions = @(Get-DevKitProperty -Object $LocalNullConfig -Name 'permissions' -Default @())
$ExpectedNullKeys = @(Get-TemplateTestExpectedPermissionKeys -Layers @($EnginePermissions, $PrivateRules))
Write-Check -Condition ((Get-TemplateTestPermissionKeys -Permissions $LocalNullPermissions) -join ';' -eq ($ExpectedNullKeys -join ';')) -Message 'null local permissions produce only engine and private rules'
Write-Check -Condition (-not (@($LocalNullPermissions | Where-Object { $null -eq $_ }).Count -gt 0)) -Message 'null local permissions never add a null rule'

Remove-TemplateTestPath -Path $LocalNullPath
Remove-TemplateTestPath -Path $TemplateOpenCodePath
$EngineFallbackSetup = Invoke-DevKit -Arguments @('setup', '-Path', $ConfigRoot)
Write-Check -Condition ($EngineFallbackSetup.ExitCode -eq 0) -Message "engine-only OpenCode config setup succeeds: $($EngineFallbackSetup.Output)"
$EngineFallbackConfig = Get-TemplateTestOpenCodeConfig -Root $ConfigRoot
Write-Check -Condition ($null -eq (Get-DevKitProperty -Object $EngineFallbackConfig -Name 'theme' -Default $null)) -Message 'removing template and local configs restores engine defaults'
Write-Check -Condition ([string](Get-DevKitProperty -Object $EngineFallbackConfig -Name 'default_agent' -Default '') -eq 'project-devkit') -Message 'engine-only config still forces default_agent'
$EngineFallbackPermissions = @(Get-DevKitProperty -Object $EngineFallbackConfig -Name 'permissions' -Default @())
$ExpectedEngineKeys = @(Get-TemplateTestExpectedPermissionKeys -Layers @($EnginePermissions, $PrivateRules))
Write-Check -Condition ((Get-TemplateTestPermissionKeys -Permissions $EngineFallbackPermissions) -join ';' -eq ($ExpectedEngineKeys -join ';')) -Message 'engine-only permissions keep engine and private rules'
Write-Check -Condition ((Invoke-DevKit -Arguments @('validate', '-Path', $ConfigRoot)).ExitCode -eq 0) -Message 'validation passes after config precedence checks'

Write-Host ''
Write-Host 'Test: copy-adapter config precedence' -ForegroundColor Cyan
$CopyRoot = New-TemplateTestProject -Name 'template-copy-config' -OpenClaude
$EngineCopyPath = Join-Path $script:RuntimeRoot 'templates/openclaude/settings.routing.example.json'
$CopyGeneratedPath = Join-Path $CopyRoot '.devkit/generated/tools/openclaude/settings.routing.example.json'
$CopySetup = Invoke-DevKit -Arguments @('setup', '-Path', $CopyRoot)
Write-Check -Condition ($CopySetup.ExitCode -eq 0) -Message "copy-adapter baseline setup succeeds: $($CopySetup.Output)"
Write-Check -Condition ((Get-DevKitFileHash -Path $CopyGeneratedPath) -eq (Get-DevKitFileHash -Path $EngineCopyPath)) -Message 'copy adapter uses the engine template when no overlay exists'
$CopyTemplatePath = Set-TemplateTestFile `
    -Root $CopyRoot `
    -ToolId 'openclaude' `
    -RelativePath 'settings.routing.example.json' `
    -Content (@'
{
  "routing": "template-routing",
  "nested": {
    "mode": "template"
  }
}
'@ + [Environment]::NewLine)
$CopyTemplateSetup = Invoke-DevKit -Arguments @('setup', '-Path', $CopyRoot)
Write-Check -Condition ($CopyTemplateSetup.ExitCode -eq 0) -Message "copy-adapter template setup succeeds: $($CopyTemplateSetup.Output)"
Write-Check -Condition ((Get-DevKitFileHash -Path $CopyGeneratedPath) -eq (Get-DevKitFileHash -Path $CopyTemplatePath)) -Message 'copy adapter uses the tracked template verbatim'
$CopyLocalPath = Set-TemplateTestOverlayFile `
    -Root $CopyRoot `
    -ToolId 'openclaude' `
    -RelativePath 'settings.routing.example.json' `
    -Content (@'
{
  "routing": "local-routing-verbatim"
}
'@ + [Environment]::NewLine)
$CopyLocalSetup = Invoke-DevKit -Arguments @('setup', '-Path', $CopyRoot)
Write-Check -Condition ($CopyLocalSetup.ExitCode -eq 0) -Message "copy-adapter local setup succeeds: $($CopyLocalSetup.Output)"
Write-Check -Condition ((Get-DevKitFileHash -Path $CopyGeneratedPath) -eq (Get-DevKitFileHash -Path $CopyLocalPath)) -Message 'copy adapter prefers the local overlay config verbatim'
Remove-TemplateTestPath -Path $CopyLocalPath
$CopyTemplateAgain = Invoke-DevKit -Arguments @('setup', '-Path', $CopyRoot)
Write-Check -Condition ($CopyTemplateAgain.ExitCode -eq 0 -and (Get-DevKitFileHash -Path $CopyGeneratedPath) -eq (Get-DevKitFileHash -Path $CopyTemplatePath)) -Message 'removing local config restores the tracked template copy'
Remove-TemplateTestPath -Path $CopyTemplatePath
$CopyEngineAgain = Invoke-DevKit -Arguments @('setup', '-Path', $CopyRoot)
Write-Check -Condition ($CopyEngineAgain.ExitCode -eq 0 -and (Get-DevKitFileHash -Path $CopyGeneratedPath) -eq (Get-DevKitFileHash -Path $EngineCopyPath)) -Message 'removing template config restores the engine template copy'
Write-Check -Condition ((Invoke-DevKit -Arguments @('validate', '-Path', $CopyRoot)).ExitCode -eq 0) -Message 'validation passes after copy-adapter precedence checks'

Write-Host ''
Write-Host 'Test: template and local overlay agents' -ForegroundColor Cyan
$AgentRoot = New-TemplateTestProject -Name 'template-agents' -OpenClaude
$AgentSetup = Invoke-DevKit -Arguments @('setup', '-Path', $AgentRoot)
Write-Check -Condition ($AgentSetup.ExitCode -eq 0) -Message "agent template fixture setup succeeds: $($AgentSetup.Output)"
$TemplateOpenCodeAgentPath = Set-TemplateTestFile `
    -Root $AgentRoot `
    -ToolId 'opencode' `
    -RelativePath 'agents/template-helper.md' `
    -Content (@'
---
description: Template helper agent fixture.
mode: subagent
---

# Template helper
'@ + [Environment]::NewLine)
$TemplateOpenClaudeAgentPath = Set-TemplateTestFile `
    -Root $AgentRoot `
    -ToolId 'openclaude' `
    -RelativePath 'agents/template-claude.md' `
    -Content (@'
# Template Claude agent

Template Claude agent body.
'@ + [Environment]::NewLine)
$TemplateAgentSetup = Invoke-DevKit -Arguments @('setup', '-Path', $AgentRoot)
Write-Check -Condition ($TemplateAgentSetup.ExitCode -eq 0) -Message "template agents setup succeeds: $($TemplateAgentSetup.Output)"
$OpenCodeTemplateAgentGenerated = Join-Path $AgentRoot '.devkit/generated/tools/opencode/agents/template-helper.md'
$OpenClaudeTemplateAgentGenerated = Join-Path $AgentRoot '.devkit/generated/tools/openclaude/agents/template-claude.md'
Assert-Path -Path $OpenCodeTemplateAgentGenerated -Label 'template OpenCode agent is generated'
Assert-Path -Path $OpenClaudeTemplateAgentGenerated -Label 'template OpenClaude agent is generated'
Assert-NoPath -Path (Join-Path $AgentRoot '.openclaude/agents/template-helper.md') -Label 'OpenCode template agent stays tool-scoped'
Assert-NoPath -Path (Join-Path $AgentRoot '.opencode/agents/template-claude.md') -Label 'OpenClaude template agent stays tool-scoped'
Write-Check -Condition (Test-TemplateTestLinkedTo -Path $OpenCodeTemplateAgentGenerated -ExpectedPath $TemplateOpenCodeAgentPath) -Message 'generated OpenCode template agent links to its template source'
Write-Check -Condition (Test-TemplateTestLinkedTo -Path $OpenClaudeTemplateAgentGenerated -ExpectedPath $TemplateOpenClaudeAgentPath) -Message 'generated OpenClaude template agent links to its template source'

$CanonicalAgentSource = Join-Path $AgentRoot '.devkit/generated/agents/project-devkit/AGENT.md'
$TemplateCanonicalCopy = Set-TemplateTestFile `
    -Root $AgentRoot `
    -ToolId 'opencode' `
    -RelativePath 'agents/project-devkit.md' `
    -Content ([System.IO.File]::ReadAllText($CanonicalAgentSource))
$CanonicalCollapseSetup = Invoke-DevKit -Arguments @('setup', '-Path', $AgentRoot)
Write-Check -Condition ($CanonicalCollapseSetup.ExitCode -eq 0) -Message "identical canonical template agent collapses: $($CanonicalCollapseSetup.Output)"
Write-Check -Condition (Test-TemplateTestLinkedTo -Path (Join-Path $AgentRoot '.devkit/generated/tools/opencode/agents/project-devkit.md') -ExpectedPath $CanonicalAgentSource) -Message 'identical canonical duplicate retains the canonical source'
Remove-TemplateTestPath -Path $TemplateCanonicalCopy

$NeutralAgentPath = Join-Path $AgentRoot '.devkit/profile/agents/neutral-shared.md'
Write-DevKitTextFile -Path $NeutralAgentPath -Content (@'
---
description: Neutral project agent fixture.
mode: subagent
---

# Neutral shared agent
'@ + [Environment]::NewLine)
$NeutralSetup = Invoke-DevKit -Arguments @('setup', '-Path', $AgentRoot)
Write-Check -Condition ($NeutralSetup.ExitCode -eq 0) -Message "neutral agent setup succeeds: $($NeutralSetup.Output)"
Assert-Path -Path (Join-Path $AgentRoot '.opencode/agents/neutral-shared.md') -Label 'neutral agent exposed to OpenCode'
Assert-NoPath -Path (Join-Path $AgentRoot '.openclaude/agents/neutral-shared.md') -Label 'neutral agent remains OpenCode-only'
$TemplateNeutralCopy = Set-TemplateTestFile `
    -Root $AgentRoot `
    -ToolId 'opencode' `
    -RelativePath 'agents/neutral-shared.md' `
    -Content ([System.IO.File]::ReadAllText($NeutralAgentPath))
$NeutralCollapseSetup = Invoke-DevKit -Arguments @('setup', '-Path', $AgentRoot)
Write-Check -Condition ($NeutralCollapseSetup.ExitCode -eq 0) -Message "identical neutral template agent collapses: $($NeutralCollapseSetup.Output)"
Write-Check -Condition (Test-TemplateTestLinkedTo -Path (Join-Path $AgentRoot '.devkit/generated/tools/opencode/agents/neutral-shared.md') -ExpectedPath $NeutralAgentPath) -Message 'identical neutral duplicate retains the neutral source'
Set-TemplateTestFile `
    -Root $AgentRoot `
    -ToolId 'opencode' `
    -RelativePath 'agents/neutral-shared.md' `
    -Content ('conflicting neutral template agent' + [Environment]::NewLine) | Out-Null
$NeutralConflictSetup = Invoke-DevKit -Arguments @('setup', '-Path', $AgentRoot)
Write-Check -Condition ($NeutralConflictSetup.ExitCode -eq 4) -Message "different template agent content stops setup with exit 4 against neutral: exit=$($NeutralConflictSetup.ExitCode)"
Write-Check -Condition ($NeutralConflictSetup.Output -match "Tool template agent 'neutral-shared'.*conflicts") -Message 'template-neutral agent conflict identifies the collision'
Remove-TemplateTestPath -Path $TemplateNeutralCopy

Set-TemplateTestFile `
    -Root $AgentRoot `
    -ToolId 'opencode' `
    -RelativePath 'agents/project-devkit.md' `
    -Content ('conflicting canonical template agent' + [Environment]::NewLine) | Out-Null
$CanonicalConflictSetup = Invoke-DevKit -Arguments @('setup', '-Path', $AgentRoot)
Write-Check -Condition ($CanonicalConflictSetup.ExitCode -eq 4) -Message "different template agent content stops setup with exit 4 against canonical: exit=$($CanonicalConflictSetup.ExitCode)"
Write-Check -Condition ($CanonicalConflictSetup.Output -match "Tool template agent 'project-devkit'.*conflicts") -Message 'template-canonical agent conflict identifies the collision'
Remove-TemplateTestPath -Path (Join-Path $AgentRoot '.devkit/profile/tool-templates/opencode/agents/project-devkit.md')

$OverlayTemplateConflictPath = Set-TemplateTestOverlayFile `
    -Root $AgentRoot `
    -ToolId 'opencode' `
    -RelativePath 'agents/template-helper.md' `
    -Content ('conflicting local overlay agent' + [Environment]::NewLine)
$OverlayConflictSetup = Invoke-DevKit -Arguments @('setup', '-Path', $AgentRoot)
Write-Check -Condition ($OverlayConflictSetup.ExitCode -eq 4) -Message "different local overlay agent stops setup with exit 4: exit=$($OverlayConflictSetup.ExitCode)"
Write-Check -Condition ($OverlayConflictSetup.Output -match "Tool overlay agent 'template-helper'.*conflicts") -Message 'local-template agent conflict identifies the collision'
Write-DevKitTextFile -Path $OverlayTemplateConflictPath -Content ([System.IO.File]::ReadAllText($TemplateOpenCodeAgentPath))
$OverlayCollapseSetup = Invoke-DevKit -Arguments @('setup', '-Path', $AgentRoot)
Write-Check -Condition ($OverlayCollapseSetup.ExitCode -eq 0) -Message "identical local overlay agent collapses: $($OverlayCollapseSetup.Output)"
Write-Check -Condition (Test-TemplateTestLinkedTo -Path $OpenCodeTemplateAgentGenerated -ExpectedPath $TemplateOpenCodeAgentPath) -Message 'identical local overlay agent retains the template source'
Remove-TemplateTestPath -Path $OverlayTemplateConflictPath
$AgentValidate = Invoke-DevKit -Arguments @('validate', '-Path', $AgentRoot)
Write-Check -Condition ($AgentValidate.ExitCode -eq 0) -Message "validation passes after agent conflict checks: $($AgentValidate.Output)"

Write-Host ''
Write-Host 'Test: arbitrary template entries' -ForegroundColor Cyan
$EntryRoot = New-TemplateTestProject -Name 'template-entries'
$EntryTemplateFile = Set-TemplateTestFile `
    -Root $EntryRoot `
    -ToolId 'opencode' `
    -RelativePath 'template-flag.txt' `
    -Content ('template flag content' + [Environment]::NewLine)
$EntryTemplateCommand = Set-TemplateTestFile `
    -Root $EntryRoot `
    -ToolId 'opencode' `
    -RelativePath 'command/template-cmd.txt' `
    -Content ('template command content' + [Environment]::NewLine)
$EntryTemplatePlugin = Set-TemplateTestFile `
    -Root $EntryRoot `
    -ToolId 'opencode' `
    -RelativePath 'plugins/template-plugin/plugin.txt' `
    -Content ('template plugin content' + [Environment]::NewLine)
$EntryOverlayLocal = Set-TemplateTestOverlayFile `
    -Root $EntryRoot `
    -ToolId 'opencode' `
    -RelativePath 'prompts/local-prompt.txt' `
    -Content ('local prompt content' + [Environment]::NewLine)
$EntrySetup = Invoke-DevKit -Arguments @('setup', '-Path', $EntryRoot)
Write-Check -Condition ($EntrySetup.ExitCode -eq 0) -Message "template arbitrary entries setup succeeds: $($EntrySetup.Output)"
$GeneratedEntryRoot = Join-Path $EntryRoot '.devkit/generated/tools/opencode'
Assert-Content -Path (Join-Path $GeneratedEntryRoot 'template-flag.txt') -Pattern 'template flag content' -Label 'template file entry is generated'
Assert-Content -Path (Join-Path $GeneratedEntryRoot 'command/template-cmd.txt') -Pattern 'template command content' -Label 'template directory entry is generated'
Assert-Content -Path (Join-Path $GeneratedEntryRoot 'plugins/template-plugin/plugin.txt') -Pattern 'template plugin content' -Label 'nested template plugin entry is generated'
Assert-Content -Path (Join-Path $GeneratedEntryRoot 'prompts/local-prompt.txt') -Pattern 'local prompt content' -Label 'local arbitrary entry is generated'
Write-Check -Condition (Test-TemplateTestLinkedTo -Path (Join-Path $GeneratedEntryRoot 'template-flag.txt') -ExpectedPath $EntryTemplateFile) -Message 'template file entry links to the template source'
Write-Check -Condition (Test-TemplateTestLinkedTo -Path (Join-Path $GeneratedEntryRoot 'command') -ExpectedPath (Split-Path -Parent $EntryTemplateCommand)) -Message 'template directory entry links to the template source'
Write-Check -Condition (Test-TemplateTestLinkedTo -Path (Join-Path $GeneratedEntryRoot 'prompts') -ExpectedPath (Split-Path -Parent $EntryOverlayLocal)) -Message 'local arbitrary entry links to the overlay source'
Write-Check -Condition ((Invoke-DevKit -Arguments @('validate', '-Path', $EntryRoot)).ExitCode -eq 0) -Message 'validation passes with template and local arbitrary entries'

$OverlayIdenticalFlag = Set-TemplateTestOverlayFile `
    -Root $EntryRoot `
    -ToolId 'opencode' `
    -RelativePath 'template-flag.txt' `
    -Content ([System.IO.File]::ReadAllText($EntryTemplateFile))
$OverlayIdenticalCommand = Join-Path $EntryRoot '.devkit/profile/tools/opencode/command'
Copy-Item -LiteralPath (Join-Path $EntryRoot '.devkit/profile/tool-templates/opencode/command') -Destination $OverlayIdenticalCommand -Recurse -Force
$EntryCollapseSetup = Invoke-DevKit -Arguments @('setup', '-Path', $EntryRoot)
Write-Check -Condition ($EntryCollapseSetup.ExitCode -eq 0) -Message "identical local entry duplicates collapse: $($EntryCollapseSetup.Output)"
Write-Check -Condition (Test-TemplateTestLinkedTo -Path (Join-Path $GeneratedEntryRoot 'template-flag.txt') -ExpectedPath $EntryTemplateFile) -Message 'identical local file duplicate retains the template source'
Write-Check -Condition (Test-TemplateTestLinkedTo -Path (Join-Path $GeneratedEntryRoot 'command') -ExpectedPath (Split-Path -Parent $EntryTemplateCommand)) -Message 'identical local directory duplicate retains the template source'
Remove-TemplateTestPath -Path $OverlayIdenticalFlag
Remove-TemplateTestPath -Path $OverlayIdenticalCommand

$OverlayConflictCommand = Join-Path $EntryRoot '.devkit/profile/tools/opencode/command'
Copy-Item -LiteralPath (Join-Path $EntryRoot '.devkit/profile/tool-templates/opencode/command') -Destination $OverlayConflictCommand -Recurse -Force
Write-DevKitTextFile -Path (Join-Path $OverlayConflictCommand 'template-cmd.txt') -Content ('conflicting local command content' + [Environment]::NewLine)
$EntryConflictSetup = Invoke-DevKit -Arguments @('setup', '-Path', $EntryRoot)
Write-Check -Condition ($EntryConflictSetup.ExitCode -eq 4) -Message "different local directory entry stops setup with exit 4: exit=$($EntryConflictSetup.ExitCode)"
Write-Check -Condition ($EntryConflictSetup.Output -match "Tool overlay entry 'command'.*conflicts with tracked template entry") -Message 'local-template arbitrary entry conflict identifies the collision'
Assert-Content -Path (Join-Path $GeneratedEntryRoot 'command/template-cmd.txt') -Pattern 'template command content' -Label 'entry conflict leaves the previous generated content intact'
Remove-TemplateTestPath -Path $OverlayConflictCommand

$OverlayKindConflict = Set-TemplateTestOverlayFile `
    -Root $EntryRoot `
    -ToolId 'opencode' `
    -RelativePath 'plugins' `
    -Content ('local plugins file conflicts with directory' + [Environment]::NewLine)
$EntryKindSetup = Invoke-DevKit -Arguments @('setup', '-Path', $EntryRoot)
Write-Check -Condition ($EntryKindSetup.ExitCode -eq 4) -Message "different local entry kind stops setup with exit 4: exit=$($EntryKindSetup.ExitCode)"
Write-Check -Condition ($EntryKindSetup.Output -match "Tool overlay entry 'plugins'.*conflicts with tracked template entry") -Message 'local-template kind conflict identifies the collision'
Remove-TemplateTestPath -Path $OverlayKindConflict
$EntryRepairSetup = Invoke-DevKit -Arguments @('setup', '-Path', $EntryRoot)
Write-Check -Condition ($EntryRepairSetup.ExitCode -eq 0) -Message "removing conflicting entries repairs setup: $($EntryRepairSetup.Output)"

Write-Host ''
Write-Host 'Test: disabled tool templates and neutral skills' -ForegroundColor Cyan
$DisabledRoot = New-TemplateTestProject -Name 'template-disabled'
$DisabledTemplateAgent = Set-TemplateTestFile `
    -Root $DisabledRoot `
    -ToolId 'openclaude' `
    -RelativePath 'agents/template-disabled.md' `
    -Content ('template disabled agent' + [Environment]::NewLine)
$DisabledTemplateConfig = Set-TemplateTestFile `
    -Root $DisabledRoot `
    -ToolId 'openclaude' `
    -RelativePath 'settings.routing.example.json' `
    -Content ('{"routing":"template-disabled"}' + [Environment]::NewLine)
$DisabledTemplateEntry = Set-TemplateTestFile `
    -Root $DisabledRoot `
    -ToolId 'openclaude' `
    -RelativePath 'command/template-disabled.txt' `
    -Content ('template disabled command' + [Environment]::NewLine)
$NeutralSkillPath = Join-Path $DisabledRoot '.devkit/profile/skills/neutral-template-skill/SKILL.md'
Write-DevKitTextFile -Path $NeutralSkillPath -Content (@'
---
name: neutral-template-skill
description: Neutral skill fixture for tool templates.
---

# Neutral template skill
'@ + [Environment]::NewLine)
$DisabledSetup = Invoke-DevKit -Arguments @('setup', '-Path', $DisabledRoot)
Write-Check -Condition ($DisabledSetup.ExitCode -eq 0) -Message "disabled tool template setup succeeds: $($DisabledSetup.Output)"
Assert-NoPath -Path (Join-Path $DisabledRoot '.devkit/generated/tools/openclaude') -Label 'disabled tool template is not consumed'
Assert-NoPath -Path (Join-Path $DisabledRoot '.openclaude') -Label 'disabled tool root is absent'
Assert-Path -Path (Join-Path $DisabledRoot '.devkit/generated/skills/neutral-template-skill/SKILL.md') -Label 'neutral skill stays in the canonical shared tree'
Assert-Path -Path (Join-Path $DisabledRoot '.opencode/skills/neutral-template-skill/SKILL.md') -Label 'enabled tool consumes the neutral shared skill'
Assert-NoPath -Path (Join-Path $DisabledRoot '.devkit/profile/tool-templates/openclaude/skills') -Label 'setup does not create template skills directories'
Assert-Path -Path $DisabledTemplateAgent -Label 'disabled tool template remains on disk'
Assert-Path -Path $DisabledTemplateConfig -Label 'disabled tool template config remains on disk'
Assert-Path -Path $DisabledTemplateEntry -Label 'disabled tool template entry remains on disk'

$DisabledInvalidFile = Set-TemplateTestFile `
    -Root $DisabledRoot `
    -ToolId 'openclaude' `
    -RelativePath 'probe.txt' `
    -Content ('api_key = "abcdefghijklmnop1234"' + [Environment]::NewLine)
$DisabledInvalidSetup = Invoke-DevKit -Arguments @('setup', '-Path', $DisabledRoot)
Write-Check -Condition ($DisabledInvalidSetup.ExitCode -eq 4) -Message "invalid content in a disabled tool template still refuses setup: exit=$($DisabledInvalidSetup.ExitCode)"
Write-Check -Condition ($DisabledInvalidSetup.Output -match 'secret-like key/value assignment') -Message 'disabled tool template validation reports the refusal reason'
Remove-TemplateTestPath -Path $DisabledInvalidFile

$TemplateSkillProbe = Set-TemplateTestFile `
    -Root $DisabledRoot `
    -ToolId 'opencode' `
    -RelativePath 'skills/template-skill/SKILL.md' `
    -Content ('template skill must be refused' + [Environment]::NewLine)
$TemplateSkillSetup = Invoke-DevKit -Arguments @('setup', '-Path', $DisabledRoot)
Write-Check -Condition ($TemplateSkillSetup.ExitCode -eq 4) -Message "tool template skills directory is refused with exit 4: exit=$($TemplateSkillSetup.ExitCode)"
Write-Check -Condition ($TemplateSkillSetup.Output -match "\.devkit/profile/skills") -Message 'template skill refusal points to neutral profile skills'
Remove-TemplateTestPath -Path (Join-Path $DisabledRoot '.devkit/profile/tool-templates/opencode/skills')

Set-TestConfig -Path (Join-Path $DisabledRoot '.devkit/config.json') -Mutate {
    param($Config)
    $Config.tools.openclaude = $true
}
$EnabledSetup = Invoke-DevKit -Arguments @('setup', '-Path', $DisabledRoot)
Write-Check -Condition ($EnabledSetup.ExitCode -eq 0) -Message "enabling the tool consumes its template: $($EnabledSetup.Output)"
Assert-Path -Path (Join-Path $DisabledRoot '.openclaude/agents/template-disabled.md') -Label 'enabled tool template agent is generated'
Assert-Path -Path (Join-Path $DisabledRoot '.openclaude/command/template-disabled.txt') -Label 'enabled tool template entry is generated'
Assert-Content -Path (Join-Path $DisabledRoot '.devkit/generated/tools/openclaude/settings.routing.example.json') -Pattern 'template-disabled' -Label 'enabled tool template config is consumed'

Write-Host ''
Write-Host 'Test: template validation refusals' -ForegroundColor Cyan
$ValidationRoot = New-TemplateTestProject -Name 'template-validation'
$ValidationSetup = Invoke-DevKit -Arguments @('setup', '-Path', $ValidationRoot)
Write-Check -Condition ($ValidationSetup.ExitCode -eq 0) -Message "validation fixture baseline setup succeeds: $($ValidationSetup.Output)"
$ValidationConfigHash = Get-DevKitFileHash -Path (Join-Path $ValidationRoot '.devkit/generated/tools/opencode/opencode.json')
$TemplateRoot = Join-Path $ValidationRoot '.devkit/profile/tool-templates'
$OpenCodeTemplateRoot = Join-Path $TemplateRoot 'opencode'

$UnknownTemplateRoot = Join-Path $TemplateRoot 'unknown-tool'
Write-DevKitTextFile -Path (Join-Path $UnknownTemplateRoot 'probe.txt') -Content ('unknown tool probe' + [Environment]::NewLine)
$UnknownToolSetup = Invoke-DevKit -Arguments @('setup', '-Path', $ValidationRoot)
Write-Check -Condition ($UnknownToolSetup.ExitCode -eq 4) -Message "unknown tool template id refuses setup with exit 4: exit=$($UnknownToolSetup.ExitCode)"
Write-Check -Condition ($UnknownToolSetup.Output -match "unknown tool id 'unknown-tool'") -Message 'unknown tool template id is named in the refusal'
Remove-TemplateTestPath -Path $UnknownTemplateRoot

New-Item -ItemType Directory -Path $TemplateRoot -Force | Out-Null
$TemplateFileRoot = Join-Path $TemplateRoot 'README.md'
Write-DevKitTextFile -Path $TemplateFileRoot -Content ('template root file probe' + [Environment]::NewLine)
$UnknownFileSetup = Invoke-DevKit -Arguments @('setup', '-Path', $ValidationRoot)
Write-Check -Condition ($UnknownFileSetup.ExitCode -eq 4 -and $UnknownFileSetup.Output -match "unknown tool id 'README.md'") -Message 'non-tool entries directly under tool-templates are refused'
Remove-TemplateTestPath -Path $TemplateFileRoot

$DisabledDryRun = Invoke-DevKit -Arguments @('setup', '-Path', $ValidationRoot, '-DryRun')
Write-Check -Condition ($DisabledDryRun.ExitCode -eq 0) -Message 'dry-run setup succeeds without templates'
Write-DevKitTextFile -Path (Join-Path $OpenCodeTemplateRoot 'dryrun-secret.txt') -Content ('-----BEGIN RSA PRIVATE KEY-----' + [Environment]::NewLine)
$DryRunInvalid = Invoke-DevKit -Arguments @('setup', '-Path', $ValidationRoot, '-DryRun')
Write-Check -Condition ($DryRunInvalid.ExitCode -eq 4 -and $DryRunInvalid.Output -match 'private key material') -Message 'dry-run setup validates tool templates before any change'
Write-Check -Condition ((Get-DevKitFileHash -Path (Join-Path $ValidationRoot '.devkit/generated/tools/opencode/opencode.json')) -eq $ValidationConfigHash) -Message 'dry-run and invalid template checks leave generated content unchanged'
Remove-TemplateTestPath -Path (Join-Path $OpenCodeTemplateRoot 'dryrun-secret.txt')

$SensitiveNameCases = @(
    @{ Path = '.env'; Content = ('SAFE=value' + [Environment]::NewLine); Pattern = 'environment files are secrets' },
    @{ Path = 'id_rsa'; Content = ('not a real key' + [Environment]::NewLine); Pattern = 'private keys are not allowed' },
    @{ Path = 'vault.pem'; Content = ('not a real key' + [Environment]::NewLine); Pattern = 'key and secret containers are not allowed' }
)
foreach ($Case in $SensitiveNameCases) {
    $SensitivePath = Join-Path $OpenCodeTemplateRoot $Case.Path
    Write-DevKitTextFile -Path $SensitivePath -Content $Case.Content
    $SensitiveSetup = Invoke-DevKit -Arguments @('setup', '-Path', $ValidationRoot)
    Write-Check -Condition ($SensitiveSetup.ExitCode -eq 4) -Message "sensitive template name '$($Case.Path)' refuses setup with exit 4: exit=$($SensitiveSetup.ExitCode)"
    Write-Check -Condition ($SensitiveSetup.Output -match $Case.Pattern) -Message "sensitive template name refusal reports '$($Case.Pattern)'"
    Remove-TemplateTestPath -Path $SensitivePath
}

$SecretContentCases = @(
    @{ Name = 'case-pem.txt'; Content = ('-----BEGIN PRIVATE KEY-----' + [Environment]::NewLine); Pattern = 'private key material' },
    @{ Name = 'case-aws.txt'; Content = ('AKIA1234567890ABCDEF' + [Environment]::NewLine); Pattern = 'AWS access key' },
    @{ Name = 'case-github.txt'; Content = ('ghp_' + ('a' * 36) + [Environment]::NewLine); Pattern = 'GitHub token' },
    @{ Name = 'case-slack.txt'; Content = ('xoxb-1234567890-abcdefghij' + [Environment]::NewLine); Pattern = 'Slack token' },
    @{ Name = 'case-openai.txt'; Content = ('sk-' + ('a' * 32) + [Environment]::NewLine); Pattern = 'API secret key' },
    @{ Name = 'case-google.txt'; Content = ('AIza' + ('a' * 35) + [Environment]::NewLine); Pattern = 'Google API key' },
    @{ Name = 'case-stripe.txt'; Content = ('sk_live_' + ('a' * 24) + [Environment]::NewLine); Pattern = 'Stripe secret key' },
    @{ Name = 'case-bearer.txt'; Content = ('Authorization: Bearer abcdefghijklmnop1234' + [Environment]::NewLine); Pattern = 'Bearer token' },
    @{ Name = 'case-jwt.txt'; Content = ('eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjM0NTY3ODkwIn0.abcdefghijklmnop' + [Environment]::NewLine); Pattern = 'JWT token' },
    @{ Name = 'case-assignment.txt'; Content = ('api_key = "abcdefghijklmnop1234"' + [Environment]::NewLine); Pattern = 'secret-like key/value assignment' }
)
foreach ($Case in $SecretContentCases) {
    $SecretPath = Join-Path $OpenCodeTemplateRoot $Case.Name
    Write-DevKitTextFile -Path $SecretPath -Content $Case.Content
    $SecretSetup = Invoke-DevKit -Arguments @('setup', '-Path', $ValidationRoot)
    Write-Check -Condition ($SecretSetup.ExitCode -eq 4) -Message "secret-like template content '$($Case.Name)' refuses setup with exit 4: exit=$($SecretSetup.ExitCode)"
    Write-Check -Condition ($SecretSetup.Output -match [regex]::Escape($Case.Pattern)) -Message "secret content refusal reports '$($Case.Pattern)'"
    Remove-TemplateTestPath -Path $SecretPath
}

$PlaceholderPath = Set-TemplateTestFile `
    -Root $ValidationRoot `
    -ToolId 'opencode' `
    -RelativePath 'agents/placeholder-agent.md' `
    -Content (@'
---
description: Placeholder agent fixture.
mode: subagent
---

api_key = "example123456789"
password: changeme-secret-value
home reference ~/not-allowed-is-absent-here
'@ + [Environment]::NewLine)
$PlaceholderSetup = Invoke-DevKit -Arguments @('setup', '-Path', $ValidationRoot)
Write-Check -Condition ($PlaceholderSetup.ExitCode -ne 0) -Message 'home path markers in template content are still refused'
Write-DevKitTextFile -Path $PlaceholderPath -Content (@'
---
description: Placeholder agent fixture.
mode: subagent
---

api_key = "example123456789"
password: changeme-secret-value
note: ${SAMPLE_SETTING}
'@ + [Environment]::NewLine)
$PlaceholderSetup2 = Invoke-DevKit -Arguments @('setup', '-Path', $ValidationRoot)
Write-Check -Condition ($PlaceholderSetup2.ExitCode -eq 0) -Message "placeholder secret forms are accepted: $($PlaceholderSetup2.Output)"
$PlaceholderValidate = Invoke-DevKit -Arguments @('validate', '-Path', $ValidationRoot)
Write-Check -Condition ($PlaceholderValidate.ExitCode -eq 0) -Message 'validation passes with placeholder template content'
Remove-TemplateTestPath -Path $PlaceholderPath

$PathContentCases = @(
    @{ Name = 'case-winpath.txt'; Content = ('path is C:\Users\someone\notes.txt' + [Environment]::NewLine); Pattern = 'absolute Windows path' },
    @{ Name = 'case-unc.txt'; Content = ('share is \\server\share\notes.txt' + [Environment]::NewLine); Pattern = 'UNC absolute path' },
    @{ Name = 'case-posix.txt'; Content = ('path is /home/user/notes.txt' + [Environment]::NewLine); Pattern = 'absolute POSIX path' },
    @{ Name = 'case-home.txt'; Content = ('home is ~/notes.txt' + [Environment]::NewLine); Pattern = 'home absolute path' },
    @{ Name = 'case-traversal.txt'; Content = ('traversal is ../outside/notes.txt' + [Environment]::NewLine); Pattern = "\.\.' path traversal" },
    @{ Name = 'case-json-dotdot.json'; Content = ('{"path":".."}' + [Environment]::NewLine); Pattern = "\.\.' path traversal" },
    @{ Name = 'case-json-root.json'; Content = ('{"root":"/"}' + [Environment]::NewLine); Pattern = 'absolute path' }
)
foreach ($Case in $PathContentCases) {
    $PathProbe = Join-Path $OpenCodeTemplateRoot $Case.Name
    Write-DevKitTextFile -Path $PathProbe -Content $Case.Content
    $PathSetup = Invoke-DevKit -Arguments @('setup', '-Path', $ValidationRoot)
    Write-Check -Condition ($PathSetup.ExitCode -eq 4) -Message "unsafe template path content '$($Case.Name)' refuses setup with exit 4: exit=$($PathSetup.ExitCode)"
    Write-Check -Condition ($PathSetup.Output -match $Case.Pattern) -Message "unsafe template path refusal reports '$($Case.Pattern)'"
    Remove-TemplateTestPath -Path $PathProbe
}

$ValidationLinkPath = Join-Path $OpenCodeTemplateRoot 'probe-link.txt'
$AbsoluteInsideTarget = Join-Path $ValidationRoot '.devkit/profile/AGENTS.md'
$null = New-DevKitFileLink -LinkPath $ValidationLinkPath -TargetPath $AbsoluteInsideTarget
$AbsoluteLinkSetup = Invoke-DevKit -Arguments @('setup', '-Path', $ValidationRoot)
Write-Check -Condition ($AbsoluteLinkSetup.ExitCode -eq 4 -and $AbsoluteLinkSetup.Output -match 'absolute path target') -Message 'absolute template link targets are refused'
Remove-TemplateTestPath -Path $ValidationLinkPath

$TraversalLinkPath = Join-Path $OpenCodeTemplateRoot 'probe-traversal-link.txt'
$null = New-DevKitFileLink -LinkPath $TraversalLinkPath -TargetPath '../../../profile/AGENTS.md'
$TraversalLinkSetup = Invoke-DevKit -Arguments @('setup', '-Path', $ValidationRoot)
Write-Check -Condition ($TraversalLinkSetup.ExitCode -eq 4 -and $TraversalLinkSetup.Output -match "\.\.' traversal target") -Message 'template link targets with .. are refused'
Remove-TemplateTestPath -Path $TraversalLinkPath

$OutsideTargetPath = Join-Path $TestRoot 'template-outside-target.txt'
Write-DevKitTextFile -Path $OutsideTargetPath -Content ('outside target' + [Environment]::NewLine)
$EscapeLinkPath = Join-Path $OpenCodeTemplateRoot 'probe-escape-link.txt'
$null = New-DevKitFileLink -LinkPath $EscapeLinkPath -TargetPath $OutsideTargetPath
$EscapeLinkSetup = Invoke-DevKit -Arguments @('setup', '-Path', $ValidationRoot)
Write-Check -Condition ($EscapeLinkSetup.ExitCode -eq 4 -and $EscapeLinkSetup.Output -match 'target escapes the project') -Message 'template links escaping the project are refused'
Remove-TemplateTestPath -Path $EscapeLinkPath

$ReservedTargets = @(
    @{ Relative = '.devkit/generated'; Target = '../../../generated'; Directory = $true },
    @{ Relative = '.devkit/engine'; Target = '../../../engine'; Directory = $true },
    @{ Relative = '.devkit/backups'; Target = '../../../backups'; Directory = $true },
    @{ Relative = '.devkit/mounts'; Target = '../../../mounts'; Directory = $true },
    @{ Relative = '.devkit/sync'; Target = '../../../sync'; Directory = $true },
    @{ Relative = '.devkit/reports'; Target = '../../../reports'; Directory = $true },
    @{ Relative = '.devkit/state.json'; Target = '../../../state.json'; Directory = $false },
    @{ Relative = '.devkit/config.local.json'; Target = '../../../config.local.json'; Directory = $false }
)
$CreatedReserved = @()
foreach ($Reserved in $ReservedTargets) {
    $ReservedFull = Join-Path $ValidationRoot ($Reserved.Relative -replace '/', [System.IO.Path]::DirectorySeparatorChar)
    if (-not (Test-Path -LiteralPath $ReservedFull)) {
        if ($Reserved.Directory) {
            New-Item -ItemType Directory -Path $ReservedFull -Force | Out-Null
        }
        else {
            Write-DevKitTextFile -Path $ReservedFull -Content ('{}' + [Environment]::NewLine)
        }
        $CreatedReserved += $ReservedFull
    }
    $ReservedLinkPath = Join-Path $OpenCodeTemplateRoot 'probe-reserved-link'
    if ($Reserved.Directory) {
        $null = New-TemplateTestRelativeDirectoryLink -LinkPath $ReservedLinkPath -TargetPath $Reserved.Target
    }
    else {
        $null = New-DevKitFileLink -LinkPath $ReservedLinkPath -TargetPath $Reserved.Target
    }
    $ReservedSetup = Invoke-DevKit -Arguments @('setup', '-Path', $ValidationRoot)
    Write-Check -Condition ($ReservedSetup.ExitCode -eq 4) -Message "template link into $($Reserved.Relative) refuses setup with exit 4: exit=$($ReservedSetup.ExitCode)"
    Write-Check -Condition ($ReservedSetup.Output -match ("reserved managed path '" + [regex]::Escape($Reserved.Relative) + "'")) -Message "template link into $($Reserved.Relative) reports the reserved path"
    Remove-TemplateTestPath -Path $ReservedLinkPath
}
foreach ($CreatedPath in $CreatedReserved) {
    Remove-TemplateTestPath -Path $CreatedPath
}

$ValidateRefusalPath = Set-TemplateTestFile `
    -Root $ValidationRoot `
    -ToolId 'opencode' `
    -RelativePath 'validate-probe.txt' `
    -Content ('-----BEGIN RSA PRIVATE KEY-----' + [Environment]::NewLine)
$ValidateTemplateFailure = Invoke-DevKit -Arguments @('validate', '-Path', $ValidationRoot)
Write-Check -Condition ($ValidateTemplateFailure.ExitCode -eq 2) -Message "validate fails on invalid template content with exit 2: exit=$($ValidateTemplateFailure.ExitCode)"
Write-Check -Condition ($ValidateTemplateFailure.Output -match 'private key material') -Message 'validate reports the template refusal reason'
$SetupAfterValidateFailure = Invoke-DevKit -Arguments @('setup', '-Path', $ValidationRoot)
Write-Check -Condition ($SetupAfterValidateFailure.ExitCode -eq 4) -Message 'setup still refuses invalid template content with exit 4'
Remove-TemplateTestPath -Path $ValidateRefusalPath
Write-Check -Condition ((Get-DevKitFileHash -Path (Join-Path $ValidationRoot '.devkit/generated/tools/opencode/opencode.json')) -eq $ValidationConfigHash) -Message 'all invalid template refusals leave generated tool config unchanged'

Write-Host ''
Write-Host 'Test: sync reset restores templates and preserves local overlays' -ForegroundColor Cyan
$ResetRoot = Join-Path $TestRoot 'template-sync-reset'
New-TestGitRepository -Path $ResetRoot
$ResetProductFile = Join-Path $ResetRoot 'product-file.txt'
Write-DevKitTextFile -Path $ResetProductFile -Content ('template product v1' + [Environment]::NewLine)
$null = Invoke-TestGit -RepositoryPath $ResetRoot -Arguments @('add', 'product-file.txt')
$null = Invoke-TestGit -RepositoryPath $ResetRoot -Arguments @('-c', 'user.name=DevKit', '-c', 'user.email=devkit@example.invalid', 'commit', '-m', 'Product v1')
$ResetInit = Invoke-DevKit -Arguments @('init', '-Path', $ResetRoot, '-ProjectId', 'template-sync-reset')
Write-Check -Condition ($ResetInit.ExitCode -eq 0) -Message "sync reset template fixture initializes: $($ResetInit.Output)"
$ResetRepo = Join-Path $ResetRoot '.devkit'

# Committed fixture files use LF so the worktree bytes match the Git blob
# regardless of the machine's autocrlf setting; the engine resets with its
# own pinned core.autocrlf=false and must reproduce the manifest hashes.
$ResetTemplateAgentV1 = Set-TemplateTestFile `
    -Root $ResetRoot `
    -ToolId 'opencode' `
    -RelativePath 'agents/reset-agent.md' `
    -Content ('template reset agent v1' + "`n")
$ResetTemplateConfigV1 = Set-TemplateTestFile `
    -Root $ResetRoot `
    -ToolId 'opencode' `
    -RelativePath 'opencode.json' `
    -Content ('{"theme":"reset-v1"}' + "`n")
$ResetOverlayFile = Set-TemplateTestOverlayFile `
    -Root $ResetRoot `
    -ToolId 'opencode' `
    -RelativePath 'local-keep.txt' `
    -Content ('local overlay keep' + [Environment]::NewLine)
$ResetOverlayAgent = Set-TemplateTestOverlayFile `
    -Root $ResetRoot `
    -ToolId 'opencode' `
    -RelativePath 'agents/local-agent.md' `
    -Content ('local overlay agent keep' + [Environment]::NewLine)
$ResetSetupV1 = Invoke-DevKit -Arguments @('setup', '-Path', $ResetRoot)
Write-Check -Condition ($ResetSetupV1.ExitCode -eq 0) -Message "sync reset template fixture v1 setup succeeds: $($ResetSetupV1.Output)"
$ResetConfigV1 = Get-TemplateTestOpenCodeConfig -Root $ResetRoot
Write-Check -Condition ([string](Get-DevKitProperty -Object $ResetConfigV1 -Name 'theme' -Default '') -eq 'reset-v1') -Message 'sync reset fixture starts from template v1'
Assert-Content -Path (Join-Path $ResetRoot '.opencode/agents/reset-agent.md') -Pattern 'template reset agent v1' -Label 'sync reset fixture generates v1 template agent'
Assert-Path -Path (Join-Path $ResetRoot '.opencode/agents/local-agent.md') -Label 'sync reset fixture generates the local overlay agent'

$null = Invoke-TestGit -RepositoryPath $ResetRepo -Arguments @('add', '-A')
$null = Invoke-TestGit -RepositoryPath $ResetRepo -Arguments @('-c', 'user.name=DevKit', '-c', 'user.email=devkit@example.invalid', 'commit', '-m', 'Private template v1')
$ResetSettleV1 = Invoke-DevKit -Arguments @('setup', '-Path', $ResetRoot)
Write-Check -Condition ($ResetSettleV1.ExitCode -eq 0) -Message "sync reset template fixture settles inventory tracking: $($ResetSettleV1.Output)"
$null = Invoke-TestGit -RepositoryPath $ResetRepo -Arguments @('add', '-A')
$ResetV1TrackCommit = Invoke-TestGit -RepositoryPath $ResetRepo -Arguments @('-c', 'user.name=DevKit', '-c', 'user.email=devkit@example.invalid', 'commit', '-m', 'Private template v1 tracking')
Write-Check -Condition ($ResetV1TrackCommit.ExitCode -eq 0) -Message 'sync reset template fixture records the settled v1 manifest'
$ResetV1 = ([string](Invoke-TestGit -RepositoryPath $ResetRepo -Arguments @('rev-parse', 'HEAD')).Output | Select-Object -Last 1).Trim()
$ResetTrackedTemplate = Invoke-TestGit -RepositoryPath $ResetRepo -Arguments @('ls-files', '--', 'profile/tool-templates/opencode/agents/reset-agent.md')
Write-Check -Condition (($ResetTrackedTemplate.Output -join '') -match 'profile/tool-templates/opencode/agents/reset-agent\.md') -Message 'tracked template file is committed in the private repository'
$ResetTrackedOverlay = Invoke-TestGit -RepositoryPath $ResetRepo -Arguments @('ls-files', '--', 'profile/tools')
Write-Check -Condition ([string]::IsNullOrWhiteSpace(($ResetTrackedOverlay.Output -join ''))) -Message 'local overlay stays untracked in the private repository'
$ResetAdoptV1 = Invoke-DevKit -Arguments @('sync', '-Path', $ResetRoot, '-SyncAction', 'adopt', '-Approve')
Write-Check -Condition ($ResetAdoptV1.ExitCode -eq 0) -Message "sync reset template fixture adopt v1 succeeds: $($ResetAdoptV1.Output)"

Write-DevKitTextFile -Path $ResetTemplateAgentV1 -Content ('template reset agent v2' + "`n")
Write-DevKitTextFile -Path $ResetTemplateConfigV1 -Content ('{"theme":"reset-v2"}' + "`n")
$ResetSetupV2 = Invoke-DevKit -Arguments @('setup', '-Path', $ResetRoot)
Write-Check -Condition ($ResetSetupV2.ExitCode -eq 0) -Message "sync reset template fixture v2 setup succeeds: $($ResetSetupV2.Output)"
$ResetConfigV2 = Get-TemplateTestOpenCodeConfig -Root $ResetRoot
Write-Check -Condition ([string](Get-DevKitProperty -Object $ResetConfigV2 -Name 'theme' -Default '') -eq 'reset-v2') -Message 'sync reset fixture registers template v2'
$null = Invoke-TestGit -RepositoryPath $ResetRepo -Arguments @('add', '-A')
$null = Invoke-TestGit -RepositoryPath $ResetRepo -Arguments @('-c', 'user.name=DevKit', '-c', 'user.email=devkit@example.invalid', 'commit', '-m', 'Private template v2')
$ResetV2 = ([string](Invoke-TestGit -RepositoryPath $ResetRepo -Arguments @('rev-parse', 'HEAD')).Output | Select-Object -Last 1).Trim()
$ResetAdoptV2 = Invoke-DevKit -Arguments @('sync', '-Path', $ResetRoot, '-SyncAction', 'adopt', '-Approve')
Write-Check -Condition ($ResetAdoptV2.ExitCode -eq 0) -Message "sync reset template fixture adopt v2 succeeds: $($ResetAdoptV2.Output)"

Write-DevKitTextFile -Path $ResetTemplateAgentV1 -Content ('uncommitted template edit' + "`n")
$DirtyTemplateReset = Invoke-DevKit -Arguments @('sync', '-Path', $ResetRoot, '-SyncAction', 'reset', '-Scope', 'devkit', '-To', $ResetV1, '-Approve', '-PreserveLocal')
Write-Check -Condition ($DirtyTemplateReset.ExitCode -eq 4) -Message "uncommitted tracked template changes stop reset with exit 4: exit=$($DirtyTemplateReset.ExitCode)"
Write-Check -Condition ($DirtyTemplateReset.Output -match 'clean tracked worktrees') -Message 'tracked template dirt refuses reset through the clean-worktree preflight'
Write-Check -Condition ([System.IO.File]::ReadAllText($ResetTemplateAgentV1) -match 'uncommitted template edit') -Message 'refused reset leaves the uncommitted template edit untouched'
Write-Check -Condition (([string](Invoke-TestGit -RepositoryPath $ResetRepo -Arguments @('rev-parse', 'HEAD')).Output | Select-Object -Last 1).Trim() -eq $ResetV2) -Message 'refused reset leaves the private branch unchanged'
Write-DevKitTextFile -Path $ResetTemplateAgentV1 -Content ('template reset agent v2' + "`n")

$ResetApply = Invoke-DevKit -Arguments @('sync', '-Path', $ResetRoot, '-SyncAction', 'reset', '-Scope', 'devkit', '-To', $ResetV1, '-Approve', '-PreserveLocal')
Write-Check -Condition ($ResetApply.ExitCode -eq 0) -Message "devkit reset restores template history and preserves the local overlay: $($ResetApply.Output)"
$ResetHeadAfter = ([string](Invoke-TestGit -RepositoryPath $ResetRepo -Arguments @('rev-parse', 'HEAD')).Output | Select-Object -Last 1).Trim()
Write-Check -Condition ($ResetHeadAfter -eq $ResetV1) -Message 'devkit reset moves the private branch to the template v1 target'
Write-Check -Condition ([System.IO.File]::ReadAllText($ResetTemplateAgentV1) -match 'template reset agent v1') -Message 'devkit reset restores the tracked template agent content'
Write-Check -Condition ([System.IO.File]::ReadAllText($ResetTemplateConfigV1) -match 'reset-v1') -Message 'devkit reset restores the tracked template config content'
Write-Check -Condition ([System.IO.File]::ReadAllText($ResetOverlayFile) -match 'local overlay keep') -Message 'devkit reset preserves the ignored local overlay file'
Write-Check -Condition ([System.IO.File]::ReadAllText($ResetOverlayAgent) -match 'local overlay agent keep') -Message 'devkit reset preserves the ignored local overlay agent'
$ResetConfigAfter = Get-TemplateTestOpenCodeConfig -Root $ResetRoot
Write-Check -Condition ([string](Get-DevKitProperty -Object $ResetConfigAfter -Name 'theme' -Default '') -eq 'reset-v1') -Message 'post-reset setup regenerates the config from the restored template'
Assert-Content -Path (Join-Path $ResetRoot '.opencode/agents/reset-agent.md') -Pattern 'template reset agent v1' -Label 'post-reset generated template agent returns to v1'
Assert-Path -Path (Join-Path $ResetRoot '.opencode/agents/local-agent.md') -Label 'post-reset generated local overlay agent is preserved'
Write-Check -Condition ((Invoke-DevKit -Arguments @('validate', '-Path', $ResetRoot)).ExitCode -eq 0) -Message 'validation passes after template reset'
$ResetStatus = Invoke-DevKit -Arguments @('sync', '-Path', $ResetRoot, '-SyncAction', 'status')
Write-Check -Condition ($ResetStatus.ExitCode -eq 0 -and $ResetStatus.Output -match 'State: paired') -Message "template reset finishes paired: $($ResetStatus.Output)"

Write-Host ''
Write-Host 'Test: portable update resolves and validates templates' -ForegroundColor Cyan
$UpdateRoot = New-TemplateTestProject -Name 'template-portable-update' -Portable
$PortableScript = Join-Path $UpdateRoot '.devkit/engine/devkit.ps1'
$UpdateTemplatePath = Set-TemplateTestFile `
    -Root $UpdateRoot `
    -ToolId 'opencode' `
    -RelativePath 'agents/template-update.md' `
    -Content ('template update agent v1' + [Environment]::NewLine)
$UpdateSetup = Invoke-DevKitScript -ScriptPath $PortableScript -Arguments @('setup', '-Path', $UpdateRoot)
Write-Check -Condition ($UpdateSetup.ExitCode -eq 0) -Message "portable template fixture setup succeeds: $($UpdateSetup.Output)"
Assert-Content -Path (Join-Path $UpdateRoot '.opencode/agents/template-update.md') -Pattern 'template update agent v1' -Label 'portable setup consumes the tracked template'

$UpdateSource = Join-Path $TestRoot 'template-update-source'
$null = Copy-DevKitRuntime -SourceRoot $script:RuntimeRoot -DestinationRoot $UpdateSource
Set-TestRuntimeVersion -Root $UpdateSource -Version '9.9.8'
$PreviousRuntimeRoot = $env:DEVKIT_RUNTIME_ROOT
try {
    $env:DEVKIT_RUNTIME_ROOT = $UpdateSource
    $PortableUpdate = Invoke-DevKit -Arguments @('update', '-Path', $UpdateRoot)
}
finally {
    if ($null -eq $PreviousRuntimeRoot) {
        Remove-Item Env:\DEVKIT_RUNTIME_ROOT -ErrorAction SilentlyContinue
    }
    else {
        $env:DEVKIT_RUNTIME_ROOT = $PreviousRuntimeRoot
    }
}
Write-Check -Condition ($PortableUpdate.ExitCode -eq 0) -Message "portable update with tool templates succeeds: $($PortableUpdate.Output)"
Write-Check -Condition ($PortableUpdate.Output -match 'Updated portable engine .* -> 9\.9\.8') -Message 'portable update reports the template-aware update'
Write-Check -Condition ([System.IO.File]::ReadAllText($UpdateTemplatePath) -match 'template update agent v1') -Message 'portable update leaves the tracked template unchanged'
$UpdateTrackedTemplates = Invoke-TestGit -RepositoryPath (Join-Path $UpdateRoot '.devkit') -Arguments @('ls-files', '--', 'profile/tool-templates')
Write-Check -Condition ([string]::IsNullOrWhiteSpace(($UpdateTrackedTemplates.Output -join ''))) -Message 'portable update does not track tool templates'
Assert-Content -Path (Join-Path $UpdateRoot '.opencode/agents/template-update.md') -Pattern 'template update agent v1' -Label 'portable update regenerates the template agent'
$UpdatedValidate = Invoke-DevKitScript -ScriptPath $PortableScript -Arguments @('validate', '-Path', $UpdateRoot)
Write-Check -Condition ($UpdatedValidate.ExitCode -eq 0) -Message "updated portable engine validates tool templates: $($UpdatedValidate.Output)"

$InvalidUpdateSource = Join-Path $TestRoot 'template-update-invalid-source'
$null = Copy-DevKitRuntime -SourceRoot $script:RuntimeRoot -DestinationRoot $InvalidUpdateSource
Set-TestRuntimeVersion -Root $InvalidUpdateSource -Version '9.9.9'
Write-DevKitTextFile -Path $UpdateTemplatePath -Content ('-----BEGIN RSA PRIVATE KEY-----' + [Environment]::NewLine)
$PreviousRuntimeRoot = $env:DEVKIT_RUNTIME_ROOT
try {
    $env:DEVKIT_RUNTIME_ROOT = $InvalidUpdateSource
    $InvalidPortableUpdate = Invoke-DevKit -Arguments @('update', '-Path', $UpdateRoot)
}
finally {
    if ($null -eq $PreviousRuntimeRoot) {
        Remove-Item Env:\DEVKIT_RUNTIME_ROOT -ErrorAction SilentlyContinue
    }
    else {
        $env:DEVKIT_RUNTIME_ROOT = $PreviousRuntimeRoot
    }
}
Write-Check -Condition ($InvalidPortableUpdate.ExitCode -ne 0) -Message 'portable update rejects invalid tool templates'
Write-Check -Condition ($InvalidPortableUpdate.Output -match 'previous portable engine was restored') -Message 'failed template validation rolls back the portable engine'
$RollbackVersion = ((Get-Content -LiteralPath (Join-Path $UpdateRoot '.devkit/engine/VERSION') -Raw).Trim())
Write-Check -Condition ($RollbackVersion -eq '9.9.8') -Message 'failed template update restores the previous portable engine version'
Write-Check -Condition ([System.IO.File]::ReadAllText($UpdateTemplatePath) -match 'BEGIN RSA PRIVATE KEY') -Message 'failed template update leaves the template file untouched'
Remove-TemplateTestPath -Path $UpdateTemplatePath
$FinalPortableSetup = Invoke-DevKitScript -ScriptPath $PortableScript -Arguments @('setup', '-Path', $UpdateRoot)
Write-Check -Condition ($FinalPortableSetup.ExitCode -eq 0) -Message "removing the invalid template lets rolled-back engine setup succeed: $($FinalPortableSetup.Output)"
Assert-NoPath -Path (Join-Path $UpdateRoot '.opencode/agents/template-update.md') -Label 'rolled-back engine setup removes the stale template agent link'
$FinalPortableValidate = Invoke-DevKitScript -ScriptPath $PortableScript -Arguments @('validate', '-Path', $UpdateRoot)
Write-Check -Condition ($FinalPortableValidate.ExitCode -eq 0) -Message "removing the invalid template restores portable validation: $($FinalPortableValidate.Output)"
