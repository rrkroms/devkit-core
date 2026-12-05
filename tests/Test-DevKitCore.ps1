[CmdletBinding()]
param(
    [switch]$KeepTestWorkspace
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$DevKitRoot = Split-Path -Parent $PSScriptRoot
$DevKitScript = Join-Path $DevKitRoot 'devkit.ps1'
if (-not (Test-Path -LiteralPath $DevKitScript -PathType Leaf)) {
    throw "DevKit script not found: '$DevKitScript'"
}

Import-Module (Join-Path $DevKitRoot 'src/DevKit.psd1') -Force

$TestRoot = Join-Path ([System.IO.Path]::GetTempPath()) ('devkit-core-tests-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $TestRoot -Force | Out-Null

$script:Checks = 0
$script:Failures = 0
$PowerShellExe = (Get-Process -Id $PID).Path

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

function Invoke-DevKit {
    param(
        [Parameter(Mandatory = $true)][string[]]$Arguments
    )

    $Output = & $PowerShellExe -NoProfile -ExecutionPolicy Bypass -File $DevKitScript @Arguments 2>&1
    $ExitCode = $LASTEXITCODE
    return [pscustomobject]@{
        ExitCode = $ExitCode
        Output   = (($Output | ForEach-Object { [string]$_ }) -join [Environment]::NewLine)
    }
}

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
    Assert-Path -Path (Join-Path $Plain '.devkit/engine/devkit.ps1') -Label 'vendored engine'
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

    $Validate = Invoke-DevKit -Arguments @('validate', '-Path', $Plain)
    Write-Check -Condition ($Validate.ExitCode -eq 0) -Message "plain validate succeeds: $($Validate.Output)"

    $SetupAgain = Invoke-DevKit -Arguments @('setup', '-Path', $Plain)
    Write-Check -Condition ($SetupAgain.ExitCode -eq 0) -Message 'plain setup is idempotent'
    $ValidateAgain = Invoke-DevKit -Arguments @('validate', '-Path', $Plain)
    Write-Check -Condition ($ValidateAgain.ExitCode -eq 0) -Message 'plain validate still passes'

    $ProfilePath = Join-Path $Plain '.devkit/profile/AGENTS.md'
    [System.IO.File]::AppendAllText($ProfilePath, [Environment]::NewLine + 'Stale change.' + [Environment]::NewLine)
    $StaleValidate = Invoke-DevKit -Arguments @('validate', '-Path', $Plain)
    Write-Check -Condition ($StaleValidate.ExitCode -ne 0) -Message 'validate fails after a profile change without setup'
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

    Write-Host ''
    Write-Host 'Test: global engine mode' -ForegroundColor Cyan
    $GlobalHome = Join-Path $TestRoot 'global-home'
    $GlobalEngine = Join-Path $GlobalHome 'engine'
    $InstallScript = Join-Path $DevKitRoot 'bootstrap/Install-DevKit.ps1'
    $InstallOutput = & $PowerShellExe -NoProfile -ExecutionPolicy Bypass -File $InstallScript -Destination $GlobalEngine 2>&1
    $InstallExit = $LASTEXITCODE
    Write-Check -Condition ($InstallExit -eq 0) -Message "global engine install succeeds: $(($InstallOutput | ForEach-Object { [string]$_ }) -join ' ')"
    Assert-Path -Path (Join-Path $GlobalEngine 'devkit.ps1') -Label 'global engine script'

    $GlobalProject = Join-Path $TestRoot 'global-project'
    New-Item -ItemType Directory -Path $GlobalProject -Force | Out-Null
    $PreviousDevKitHome = $env:DEVKIT_HOME
    $env:DEVKIT_HOME = $GlobalHome
    try {
        $GlobalInit = Invoke-DevKit -Arguments @(
            'init', '-Path', $GlobalProject,
            '-ProjectId', 'global-project',
            '-EngineMode', 'global'
        )
        Write-Check -Condition ($GlobalInit.ExitCode -eq 0) -Message "global init succeeds: $($GlobalInit.Output)"
        Assert-NoPath -Path (Join-Path $GlobalProject '.devkit/engine') -Label 'vendored engine in global mode'
        $GlobalConfig = Get-Content -LiteralPath (Join-Path $GlobalProject '.devkit/config.json') -Raw | ConvertFrom-Json
        Write-Check -Condition ($GlobalConfig.engine.mode -eq 'global') -Message 'config records global engine mode'

        $GlobalSetup = Invoke-DevKit -Arguments @('setup', '-Path', $GlobalProject)
        Write-Check -Condition ($GlobalSetup.ExitCode -eq 0) -Message "global setup succeeds: $($GlobalSetup.Output)"
        $GlobalValidate = Invoke-DevKit -Arguments @('validate', '-Path', $GlobalProject)
        Write-Check -Condition ($GlobalValidate.ExitCode -eq 0) -Message "global validate succeeds: $($GlobalValidate.Output)"
        $GlobalDoctor = Invoke-DevKit -Arguments @('doctor', '-Path', $GlobalProject)
        Write-Check -Condition ($GlobalDoctor.ExitCode -eq 0) -Message "global doctor succeeds: $($GlobalDoctor.Output)"
    }
    finally {
        if ($null -eq $PreviousDevKitHome) {
            Remove-Item Env:\DEVKIT_HOME -ErrorAction SilentlyContinue
        }
        else {
            $env:DEVKIT_HOME = $PreviousDevKitHome
        }
    }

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
    Write-Check -Condition ($GitExclude -match [regex]::Escape('/.devkit/engine')) -Message 'git exclude contains the engine'
    Write-Check -Condition ($GitExclude -match [regex]::Escape('/AGENTS.md')) -Message 'git exclude contains AGENTS.md'
    Write-Check -Condition ($GitExclude -match [regex]::Escape('/.opencode')) -Message 'git exclude contains .opencode'
    Invoke-TestGit -RepositoryPath $GitProject -Arguments @('add', '.devkit/config.json', '.devkit/profile') | Out-Null
    Invoke-TestGit -RepositoryPath $GitProject -Arguments @('-c', 'user.name=DevKit', '-c', 'user.email=devkit@example.invalid', 'commit', '-m', 'Add DevKit project config') | Out-Null
    if ($LASTEXITCODE -ne 0) {
        throw 'Could not commit the DevKit project config in the test repository.'
    }
    $GitStatus = Get-TestGitStatus -RepositoryPath $GitProject
    Write-Check -Condition ([string]::IsNullOrWhiteSpace($GitStatus)) -Message "managed paths are not visible to git status: $GitStatus"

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
    Write-Check -Condition ($TrackedSetup.ExitCode -ne 0) -Message 'setup refuses to replace a tracked path'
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
    Invoke-TestGit -RepositoryPath $Private -Arguments @('add', '.devkit/config.json', '.devkit/profile') | Out-Null
    Invoke-TestGit -RepositoryPath $Private -Arguments @('-c', 'user.name=DevKit', '-c', 'user.email=devkit@example.invalid', 'commit', '-m', 'Add DevKit project config') | Out-Null
    if ($LASTEXITCODE -ne 0) {
        throw 'Could not commit the DevKit project config in the private-data test repository.'
    }
    $PrivateStatus = Get-TestGitStatus -RepositoryPath $Private
    Write-Check -Condition ([string]::IsNullOrWhiteSpace($PrivateStatus)) -Message "private targets are not visible to git status: $PrivateStatus"

    $OpenCodeConfigPath = Join-Path $Private '.devkit/generated/opencode/opencode.json'
    $OpenCodeConfig = [System.IO.File]::ReadAllText($OpenCodeConfigPath) | ConvertFrom-Json
    $PermissionText = $OpenCodeConfig.permissions | ConvertTo-Json -Depth 5
    Write-Check -Condition ($PermissionText -match 'docs/private/\*\*') -Message 'OpenCode denies edits under private docs'
    Write-Check -Condition ($PermissionText -match '\.devkit/mounts/research/\*\*') -Message 'OpenCode applies dataset access rules'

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
    Invoke-TestGit -RepositoryPath $FolderProject -Arguments @('add', '.devkit/config.json', '.devkit/profile') | Out-Null
    Invoke-TestGit -RepositoryPath $FolderProject -Arguments @('-c', 'user.name=DevKit', '-c', 'user.email=devkit@example.invalid', 'commit', '-m', 'Add DevKit project config') | Out-Null
    if ($LASTEXITCODE -ne 0) {
        throw 'Could not commit the DevKit project config in the folder test repository.'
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
    Write-Check -Condition ($TrackedManage.ExitCode -ne 0) -Message 'manage mode refuses a tracked target'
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

    Invoke-TestGit -RepositoryPath $Super -Arguments @('add', '.devkit/config.json', '.devkit/profile') | Out-Null
    Invoke-TestGit -RepositoryPath $Super -Arguments @('-c', 'user.name=DevKit', '-c', 'user.email=devkit@example.invalid', 'commit', '-m', 'Add DevKit project config') | Out-Null
    if ($LASTEXITCODE -ne 0) {
        throw 'Could not commit the DevKit project config in the superproject.'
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
    Write-Check -Condition ($NoForce.ExitCode -ne 0) -Message 'setup refuses to replace a regular file without -Force'
    Write-Check -Condition ($NoForce.Output -match 'Rerun with -Force') -Message 'setup explains the -Force requirement'

    $BackupRoot = Join-Path $TestRoot 'backups'
    $env:DEVKIT_BACKUP_ROOT = $BackupRoot
    try {
        $Forced = Invoke-DevKit -Arguments @('setup', '-Path', $BackupProject, '-Force')
        Write-Check -Condition ($Forced.ExitCode -eq 0) -Message "setup -Force succeeds: $($Forced.Output)"
        $BackupFiles = @(Get-ChildItem -LiteralPath $BackupRoot -Recurse -File -Filter 'AGENTS.md' -ErrorAction SilentlyContinue)
        Write-Check -Condition ($BackupFiles.Count -ge 1) -Message 'replaced file is backed up'
        if ($BackupFiles.Count -ge 1) {
            $BackupText = [System.IO.File]::ReadAllText($BackupFiles[0].FullName)
            Write-Check -Condition ($BackupText -match 'user-owned content') -Message 'backup contains the original content'
        }
        $ForcedValidate = Invoke-DevKit -Arguments @('validate', '-Path', $BackupProject)
        Write-Check -Condition ($ForcedValidate.ExitCode -eq 0) -Message 'validate passes after forced replacement'
    }
    finally {
        Remove-Item Env:\DEVKIT_BACKUP_ROOT -ErrorAction SilentlyContinue
    }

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

    Write-Host ''
    Write-Host 'Test: doctor on an uninitialized folder' -ForegroundColor Cyan
    $Empty = Join-Path $TestRoot 'empty-project'
    New-Item -ItemType Directory -Path $Empty -Force | Out-Null
    $EmptyDoctor = Invoke-DevKit -Arguments @('doctor', '-Path', $Empty)
    Write-Check -Condition ($EmptyDoctor.ExitCode -eq 0) -Message 'doctor passes on an uninitialized folder'
    Write-Check -Condition ($EmptyDoctor.Output -match 'not initialized') -Message 'doctor reports an uninitialized project'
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
