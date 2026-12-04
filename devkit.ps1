[CmdletBinding()]
param(
    [Parameter(Position = 0)]
    [ValidateSet('init', 'setup', 'validate', 'doctor', 'version', 'help')]
    [string]$Command = 'help',

    [string]$Path = (Get-Location).Path,

    [string]$Config,

    [switch]$Force,

    [ValidateSet('vendored', 'global')]
    [string]$EngineMode,

    [ValidateSet('plain', 'multi-repo', 'superproject', 'mixed')]
    [string]$WorkspaceKind,

    [string[]]$PrivateData,

    [string]$ProjectId,

    [string]$ProjectName,

    [switch]$NoOpenCode,

    [switch]$OpenClaude,

    [switch]$DryRun,

    [switch]$SkipValidate
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$ModulePath = Join-Path (Join-Path $PSScriptRoot 'src') 'DevKit.psd1'
if (-not (Test-Path -LiteralPath $ModulePath -PathType Leaf)) {
    throw "DevKit module not found: '$ModulePath'"
}

Import-Module $ModulePath -Force

function Show-DevKitHelp {
    Write-Host 'DevKit Core - universal project-local development toolkit' -ForegroundColor Cyan
    Write-Host ''
    Write-Host 'Usage:'
    Write-Host '  devkit.ps1 init     -Path <project> [options]'
    Write-Host '  devkit.ps1 setup    -Path <project> [options]'
    Write-Host '  devkit.ps1 validate -Path <project>'
    Write-Host '  devkit.ps1 doctor   [-Path <project>]'
    Write-Host '  devkit.ps1 version'
    Write-Host ''
    Write-Host 'Init options:'
    Write-Host '  -ProjectId <id>            Lowercase kebab-case project id'
    Write-Host '  -ProjectName <name>        Display name'
    Write-Host '  -WorkspaceKind <kind>      plain | multi-repo | superproject | mixed'
    Write-Host '  -EngineMode <mode>         vendored (default) | global'
    Write-Host '  -PrivateData <list>        docs,datasets,secrets,none (comma separated)'
    Write-Host '  -NoOpenCode                Do not generate OpenCode config'
    Write-Host '  -OpenClaude                Generate OpenClaude config'
    Write-Host ''
    Write-Host 'Setup options:'
    Write-Host '  -Force                     Replace existing non-link paths after backup'
    Write-Host '  -DryRun                    Print the plan without changing files'
    Write-Host '  -SkipValidate              Do not run validation after setup'
}

try {
    switch ($Command) {
        'init' {
            if (-not $PSBoundParameters.ContainsKey('WorkspaceKind')) {
                $WorkspaceKind = 'plain'
            }
            if (-not $PSBoundParameters.ContainsKey('EngineMode')) {
                $EngineMode = 'vendored'
            }
            $Selections = @()
            foreach ($Item in $PrivateData) {
                foreach ($Part in ([string]$Item -split ',')) {
                    if (-not [string]::IsNullOrWhiteSpace($Part)) {
                        $Selections += $Part.Trim().ToLowerInvariant()
                    }
                }
            }
            if ($Selections.Count -eq 0) {
                $Selections = @('none')
            }

            $Result = Initialize-DevKitProject `
                -Path $Path `
                -ProjectId $ProjectId `
                -ProjectName $ProjectName `
                -WorkspaceKind $WorkspaceKind `
                -EngineMode $EngineMode `
                -PrivateData $Selections `
                -OpenCode (-not $NoOpenCode) `
                -OpenClaude ([bool]$OpenClaude) `
                -Force:$Force

            Write-Host ''
            Write-Host 'Next steps:' -ForegroundColor Cyan
            Write-Host ("  1. Edit {0}" -f $Result.ConfigPath)
            Write-Host ("  2. Run: {0} setup -Path '{1}'" -f $PSCommandPath, $Result.ProjectRoot)
            Write-Host ("  3. Run: {0} validate -Path '{1}'" -f $PSCommandPath, $Result.ProjectRoot)
        }
        'setup' {
            $SetupArguments = @{
                Path          = $Path
                Force         = $Force
                DryRun        = $DryRun
                SkipValidate  = $SkipValidate
            }
            if ($Config) {
                $SetupArguments.ConfigPath = $Config
            }
            Invoke-DevKitSetup @SetupArguments
        }
        'validate' {
            $ValidateArguments = @{ Path = $Path }
            if ($Config) {
                $ValidateArguments.ConfigPath = $Config
            }
            Test-DevKitProject @ValidateArguments
        }
        'doctor' {
            $Doctor = Get-DevKitDoctor -Path $Path
            if (-not $Doctor.Ok) {
                exit 1
            }
        }
        'version' {
            $VersionPath = Join-Path $PSScriptRoot 'VERSION'
            if (-not (Test-Path -LiteralPath $VersionPath -PathType Leaf)) {
                throw "VERSION file not found: '$VersionPath'"
            }
            Write-Host ((Get-Content -LiteralPath $VersionPath -Raw).Trim())
        }
        'help' {
            Show-DevKitHelp
        }
    }
}
catch {
    Write-Host ("FAIL {0}" -f $_.Exception.Message) -ForegroundColor Red
    exit 1
}
