Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Get-DevKitDoctor {
    [CmdletBinding()]
    param(
        [string]$Path = (Get-Location).Path
    )

    $Failures = @()
    $Warnings = @()

    Write-Host 'DevKit doctor' -ForegroundColor Cyan
    Write-Host ''

    $Version = $PSVersionTable.PSVersion
    if ($Version -lt [version]'5.1') {
        $Failures += "PowerShell $Version is older than 5.1."
        Write-Host ("FAIL PowerShell {0} is older than 5.1." -f $Version) -ForegroundColor Red
    }
    else {
        Write-Host ("OK  PowerShell {0} ({1})" -f $Version, $PSVersionTable.PSEdition) -ForegroundColor Green
    }

    $Git = Get-Command git -ErrorAction SilentlyContinue
    if ($null -eq $Git) {
        $Warnings += 'Git was not found in PATH. DevKit init and setup require Git for the project DevKit repository.'
        Write-Host 'WARN Git was not found in PATH; init and setup require it.' -ForegroundColor Yellow
    }
    else {
        $GitVersion = (& git --version 2>$null | Select-Object -Last 1)
        Write-Host ("OK  {0}" -f $GitVersion) -ForegroundColor Green
    }

    try {
        $Role = Get-DevKitRole
        Write-Host ("OK  Role: {0}" -f $Role) -ForegroundColor Green
        $RuntimeRoot = Get-DevKitRuntimeRoot
        $RuntimeVersion = Get-DevKitRuntimeVersion -RuntimeRoot $RuntimeRoot
        Write-Host ("OK  Runtime: {0} ({1})" -f $RuntimeRoot, $RuntimeVersion) -ForegroundColor Green
        $RuntimePayload = Test-DevKitRuntimePayload -RuntimeRoot $RuntimeRoot
        if ($RuntimePayload.Ok) {
            Write-Host ("OK  Payload: {0} files" -f $RuntimePayload.Files.Count) -ForegroundColor Green
        }
        else {
            $Failures += "Runtime payload is incomplete: $($RuntimePayload.Missing -join ', ')."
            Write-Host ("FAIL Runtime payload is incomplete: {0}" -f ($RuntimePayload.Missing -join ', ')) -ForegroundColor Red
        }
    }
    catch {
        $Failures += $_.Exception.Message
        Write-Host ("FAIL {0}" -f $_.Exception.Message) -ForegroundColor Red
    }

    $TempRoot = Join-Path ([System.IO.Path]::GetTempPath()) ('devkit-doctor-' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $TempRoot -Force | Out-Null
    try {
        $TargetFile = Join-Path $TempRoot 'target.txt'
        Write-DevKitTextFile -Path $TargetFile -Content 'target'
        $FileLink = Join-Path $TempRoot 'file-link.txt'
        try {
            $FileLinkType = New-DevKitFileLink -LinkPath $FileLink -TargetPath $TargetFile
            Write-Host ("OK  File links: {0}" -f $FileLinkType) -ForegroundColor Green
        }
        catch {
            $Warnings += 'File symlinks are unavailable. DevKit copies generated files instead; AGENTS.md remains usable.'
            Write-Host 'WARN File symlinks are unavailable; generated files will be copied.' -ForegroundColor Yellow
        }

        $TargetDir = Join-Path $TempRoot 'target-dir'
        New-Item -ItemType Directory -Path $TargetDir -Force | Out-Null
        $DirLink = Join-Path $TempRoot 'dir-link'
        try {
            $DirLinkType = New-DevKitDirectoryLink -LinkPath $DirLink -TargetPath $TargetDir
            Write-Host ("OK  Directory links: {0}" -f $DirLinkType) -ForegroundColor Green
        }
        catch {
            $Failures += 'Directory links (symlink or junction) are unavailable.'
            Write-Host 'FAIL Directory links are unavailable.' -ForegroundColor Red
        }
    }
    finally {
        if (Test-Path -LiteralPath $TempRoot) {
            Remove-DevKitPath -Path $TempRoot
        }
    }

    $ProjectRoot = $null
    try {
        $ProjectRoot = Find-DevKitProjectRoot -Path $Path
    }
    catch {
        try {
            $ProjectRoot = Get-DevKitProjectRoot -Path $Path
        }
        catch {
            $Warnings += "Project path is not a directory: '$Path'."
            Write-Host ("WARN Project path is not a directory: {0}" -f $Path) -ForegroundColor Yellow
        }
    }

    if ($ProjectRoot) {
        $ConfigPath = Join-Path $ProjectRoot '.devkit/config.json'
        if (Test-Path -LiteralPath $ConfigPath -PathType Leaf) {
            try {
                $Config = Read-DevKitConfig -Path $ConfigPath
                Write-Host ("OK  Config: {0}" -f $ConfigPath) -ForegroundColor Green
                $EngineMode = Get-DevKitConfigEngineMode -Config $Config
                Write-Host ("OK  Engine mode: {0}" -f $EngineMode) -ForegroundColor Green
                $EngineRoot = Get-DevKitEngineRoot -ProjectRoot $ProjectRoot -Config $Config
                $EngineVersion = Get-DevKitEngineVersion -EngineRoot $EngineRoot
                $ConfiguredVersion = Get-DevKitEngineVersionFromConfig -Config $Config
                Write-Host ("OK  Engine: {0} ({1})" -f $EngineRoot, $EngineVersion) -ForegroundColor Green
                $Compatibility = Assert-DevKitSchemaCompatibility -Config $Config -EngineRoot $EngineRoot
                foreach ($Hint in @($Compatibility.Hints)) {
                    $Warnings += $Hint
                    Write-Host ("WARN {0}" -f $Hint) -ForegroundColor Yellow
                }
                $Payload = Test-DevKitRuntimePayload -RuntimeRoot $EngineRoot
                if (-not $Payload.Ok) {
                    $Failures += "Engine payload is incomplete: $($Payload.Missing -join ', ')."
                    Write-Host ("FAIL Engine payload is incomplete: {0}" -f ($Payload.Missing -join ', ')) -ForegroundColor Red
                }
                if ($ConfiguredVersion -ne $EngineVersion) {
                    $Warnings += "Config expects engine $ConfiguredVersion but $EngineVersion is installed."
                    Write-Host ("WARN Engine version mismatch: config {0}, installed {1}" -f $ConfiguredVersion, $EngineVersion) -ForegroundColor Yellow
                }
                $WorkspaceRoot = Get-DevKitWorkspaceRoot -ProjectRoot $ProjectRoot -EngineRoot $EngineRoot -Config $Config
                if (Test-Path -LiteralPath $WorkspaceRoot -PathType Container) {
                    Write-Host ("OK  Workspace: {0}" -f $WorkspaceRoot) -ForegroundColor Green
                }
                else {
                    $Failures += "Workspace root is missing: '$WorkspaceRoot'."
                    Write-Host ("FAIL Workspace root is missing: {0}" -f $WorkspaceRoot) -ForegroundColor Red
                }

                $GitSettings = Get-DevKitProjectGitSettings -Config $Config -ConfigPath $ConfigPath
                if (-not (Test-DevKitProjectGitRepository -ProjectRoot $ProjectRoot)) {
                    $ProjectGitRoot = Get-DevKitProjectGitRoot -ProjectRoot $ProjectRoot
                    $Failures += "Project DevKit repository is missing or invalid: '$ProjectGitRoot'."
                    Write-Host ("FAIL Project DevKit repository is missing or invalid: {0}" -f $ProjectGitRoot) -ForegroundColor Red
                }
                else {
                    $ProjectGitRoot = Get-DevKitProjectGitRoot -ProjectRoot $ProjectRoot
                    Write-Host ("OK  DevKit Git: {0} (mode: {1})" -f $ProjectGitRoot, $GitSettings.Mode) -ForegroundColor Green
                    $MissingIgnores = @(Get-DevKitProjectGitIgnoreMissing -RepositoryPath $ProjectGitRoot)
                    if ($MissingIgnores.Count -gt 0) {
                        $Failures += "Project DevKit .gitignore is missing: $($MissingIgnores -join ', ')."
                        Write-Host ("FAIL Project DevKit .gitignore is missing: {0}" -f ($MissingIgnores -join ', ')) -ForegroundColor Red
                    }
                    $GitStatusText = Get-DevKitProjectGitStatusText -ProjectRoot $ProjectRoot
                    if (-not [string]::IsNullOrWhiteSpace($GitStatusText)) {
                        $Warnings += 'Project DevKit repository has uncommitted changes.'
                        Write-Host 'WARN Project DevKit repository has uncommitted changes.' -ForegroundColor Yellow
                    }
                }

                $Maintainer = Get-DevKitMaintainerSettings -Config $Config
                if (-not [string]::IsNullOrWhiteSpace($Maintainer.CoreRepository)) {
                    $CorePath = Resolve-DevKitProjectPath -Value $Maintainer.CoreRepository -ProjectRoot $ProjectRoot -EngineRoot $EngineRoot
                    if (-not (Test-Path -LiteralPath $CorePath -PathType Container)) {
                        $Warnings += 'maintainer.coreRepository points to a missing directory.'
                        Write-Host 'WARN maintainer.coreRepository points to a missing directory.' -ForegroundColor Yellow
                    }
                }
                $ReportTarget = Resolve-DevKitReportTarget -ProjectRoot $ProjectRoot -Config $Config -Target local
                if ($ReportTarget.Kind -eq 'path' -and -not $ReportTarget.Exists) {
                    if (-not [string]::IsNullOrWhiteSpace($Maintainer.ReportTarget) -and
                        $Maintainer.ReportTarget -notmatch '^https?://') {
                        $Message = 'maintainer.reportTarget points to a missing local path.'
                    }
                    else {
                        $Message = 'The local report target points to a missing path.'
                    }
                    $Warnings += $Message
                    Write-Host "WARN $Message" -ForegroundColor Yellow
                }

                $StrayContextPath = Join-Path $ProjectRoot '.devkit/private/CONTEXT.md'
                if (Test-Path -LiteralPath $StrayContextPath -PathType Leaf) {
                    $ConfiguredContext = Get-DevKitContextPath -ProjectRoot $ProjectRoot -EngineRoot $EngineRoot -Config $Config
                    if (-not (Test-DevKitSamePath -FirstPath $ConfiguredContext -SecondPath $StrayContextPath)) {
                        $Message = 'Found .devkit/private/CONTEXT.md, which instructions.context does not use. DevKit never moves private data itself: move the file to .devkit/private/context/CONTEXT.md, point instructions.context in .devkit/config.json at it and run devkit setup, or delete or archive the file when it is stale migration data.'
                        $Warnings += $Message
                        Write-Host "WARN $Message" -ForegroundColor Yellow
                    }
                }
            }
            catch {
                $Failures += $_.Exception.Message
                Write-Host ("FAIL {0}" -f $_.Exception.Message) -ForegroundColor Red
            }
        }
        else {
            Write-Host 'INFO Project is not initialized. Run devkit init.' -ForegroundColor Cyan
        }
    }

    Write-Host ''
    if ($Failures.Count -gt 0) {
        Write-Host ("Doctor found {0} failure(s) and {1} warning(s)." -f $Failures.Count, $Warnings.Count) -ForegroundColor Red
    }
    else {
        Write-Host ("Doctor passed with {0} warning(s)." -f $Warnings.Count) -ForegroundColor Green
    }

    return [pscustomobject]@{
        Ok       = ($Failures.Count -eq 0)
        Failures = $Failures
        Warnings = $Warnings
    }
}
