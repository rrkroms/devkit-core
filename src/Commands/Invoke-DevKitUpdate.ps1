Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Invoke-DevKitUpdate {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [string]$ConfigPath,
        [switch]$Force
    )

    $ProjectRoot = Resolve-DevKitProjectRootPath -Path $Path
    if ([string]::IsNullOrWhiteSpace($ConfigPath)) {
        $ConfigPath = Join-Path $ProjectRoot '.devkit/config.json'
    }
    $ConfigPath = Get-DevKitNormalizedPath -Path $ConfigPath
    $Config = Read-DevKitConfig -Path $ConfigPath
    $Mode = Get-DevKitConfigEngineMode -Config $Config
    if ($Mode -ne 'portable') {
        throw "devkit update is portable-only. This project uses the system runtime; update it with 'roms install devkit'."
    }

    Assert-DevKitPortableOwner -ProjectRoot $ProjectRoot

    $DevKitDir = Join-Path $ProjectRoot '.devkit'
    $TargetRoot = Join-Path $DevKitDir 'engine'
    $NewRoot = Join-Path $DevKitDir 'engine.new'
    $OldRoot = Join-Path $DevKitDir 'engine.old'

    $SourceRoot = Get-DevKitUpdateSourceRoot
    $SourceVersion = Get-DevKitRuntimeVersion -RuntimeRoot $SourceRoot

    $EngineExists = Test-DevKitRuntimeRoot -Path $TargetRoot
    if ($EngineExists) {
        $CurrentVersion = Get-DevKitRuntimeVersion -RuntimeRoot $TargetRoot
    }
    else {
        $CurrentVersion = Get-DevKitEngineVersionFromConfig -Config $Config
        if ([string]::IsNullOrWhiteSpace($CurrentVersion)) {
            $CurrentVersion = '0.0.0'
        }
    }

    $Comparison = Compare-DevKitVersion -Left $SourceVersion -Right $CurrentVersion
    if ($EngineExists -and $Comparison -eq 0) {
        Write-Host "Portable engine is already at $CurrentVersion. Nothing to update." -ForegroundColor Green
        return [pscustomobject]@{
            ProjectRoot     = $ProjectRoot
            Changed         = $false
            PreviousVersion = $CurrentVersion
            Version         = $CurrentVersion
            SourceRoot      = $SourceRoot
            EngineRoot      = $TargetRoot
        }
    }
    if ($Comparison -lt 0 -and -not $Force) {
        throw (New-DevKitExitException -ExitCode 4 -Message "The update source is $SourceVersion, older than the portable engine $CurrentVersion. Rerun with -Force to downgrade.")
    }

    if (Test-Path -LiteralPath $NewRoot) {
        Remove-DevKitPath -Path $NewRoot
    }
    if (Test-Path -LiteralPath $OldRoot) {
        if ($EngineExists) {
            Remove-DevKitPath -Path $OldRoot
        }
        else {
            throw "Found '$OldRoot' without an active portable engine. Inspect it, then remove or rename it before running devkit update."
        }
    }

    New-Item -ItemType Directory -Path $NewRoot -Force | Out-Null
    try {
        $null = Copy-DevKitRuntime -SourceRoot $SourceRoot -DestinationRoot $NewRoot
    }
    catch {
        Remove-DevKitPath -Path $NewRoot
        throw "Could not stage the update from '$SourceRoot'. $($_.Exception.Message)"
    }

    $StagedVersion = Get-DevKitRuntimeVersion -RuntimeRoot $NewRoot
    if ($StagedVersion -ne $SourceVersion) {
        Remove-DevKitPath -Path $NewRoot
        throw "The staged engine reports $StagedVersion, but the update source is $SourceVersion."
    }

    $ConfigText = [System.IO.File]::ReadAllText($ConfigPath)
    $MovedOld = $false
    $Activated = $false
    try {
        if ($EngineExists) {
            Move-Item -LiteralPath $TargetRoot -Destination $OldRoot
            $MovedOld = $true
        }
        Move-Item -LiteralPath $NewRoot -Destination $TargetRoot
        $Activated = $true

        $Config.engine.version = $SourceVersion
        Write-DevKitConfig -Config $Config -Path $ConfigPath

        $PowerShellExe = (Get-Process -Id $PID).Path
        $SetupScript = Join-Path $TargetRoot 'devkit.ps1'
        $SetupOutput = @(& $PowerShellExe -NoProfile -ExecutionPolicy Bypass -File $SetupScript 'setup' '-Path' $ProjectRoot '-SkipValidate' 2>&1)
        $SetupExit = $LASTEXITCODE
        if ($SetupExit -ne 0) {
            $Tail = @($SetupOutput | Select-Object -Last 20) -join ' '
            throw "The new engine setup failed with exit code $SetupExit. $Tail"
        }
    }
    catch {
        $Failure = $_.Exception.Message
        if ($Activated -and (Test-Path -LiteralPath $TargetRoot)) {
            Remove-DevKitPath -Path $TargetRoot
        }
        if ($MovedOld -and (Test-Path -LiteralPath $OldRoot)) {
            Move-Item -LiteralPath $OldRoot -Destination $TargetRoot
        }
        Write-DevKitTextFile -Path $ConfigPath -Content $ConfigText
        if (Test-Path -LiteralPath $NewRoot) {
            Remove-DevKitPath -Path $NewRoot
        }
        throw "DevKit update failed and the previous portable engine was restored. $Failure"
    }

    if (Test-Path -LiteralPath $OldRoot) {
        try {
            Remove-DevKitPath -Path $OldRoot
        }
        catch {
            Write-Host "WARN Could not remove the previous engine at '$OldRoot'. Remove it manually." -ForegroundColor Yellow
        }
    }

    Write-Host "Updated portable engine $CurrentVersion -> $SourceVersion at $TargetRoot" -ForegroundColor Green
    Write-Host "  Engine: $TargetRoot"
    Write-Host "  Setup:  $TargetRoot/devkit.ps1 setup -Path '$ProjectRoot'"
    return [pscustomobject]@{
        ProjectRoot     = $ProjectRoot
        Changed         = $true
        PreviousVersion = $CurrentVersion
        Version         = $SourceVersion
        SourceRoot      = $SourceRoot
        EngineRoot      = $TargetRoot
    }
}
