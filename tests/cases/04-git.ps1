# DevKit test suite: Git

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
    $GitIdentityName = Invoke-TestGit -RepositoryPath (Join-Path $GitProject '.devkit') -Arguments @('config', '--local', '--get', 'user.name')
    Write-Check -Condition ($GitIdentityName.ExitCode -ne 0) -Message 'init writes no local user.name into the project DevKit repository'
    $GitIdentityEmail = Invoke-TestGit -RepositoryPath (Join-Path $GitProject '.devkit') -Arguments @('config', '--local', '--get', 'user.email')
    Write-Check -Condition ($GitIdentityEmail.ExitCode -ne 0) -Message 'init writes no local user.email into the project DevKit repository'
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
