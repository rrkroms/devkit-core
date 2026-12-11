# DevKit test suite: Reports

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
