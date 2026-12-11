Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# This wrapper deliberately has no param() block. Git flags such as -a, -d,
# -p, -O and --all must never bind to PowerShell parameters.
$AllArguments = @($args)

function Show-DevKitGitHelp {
    Write-Host 'DevKit project Git gateway' -ForegroundColor Cyan
    Write-Host ''
    Write-Host 'Usage:'
    Write-Host '  devkit-git.ps1 [--devkit-project <path>] [--devkit-config <path>] [--devkit-approve] <git arguments>'
    Write-Host ''
    Write-Host 'This wrapper is not on PATH. Run it from the runtime or a portable engine.'
    Write-Host 'For a system project, prefer the engine gateway:'
    Write-Host '  devkit git -Path <project> -GitArgumentsJson ''["status"]'''
    Write-Host ''
    Write-Host 'Examples:'
    Write-Host '  <runtime>\devkit-git.ps1 --devkit-project . status --short'
    Write-Host '  <project>\.devkit\engine\devkit-git.ps1 --devkit-project . --devkit-approve commit -m "Describe the change"'
    Write-Host ''
    Write-Host 'DevKit options must come before the Git subcommand.'
    Write-Host 'The gateway only operates on <project>/.devkit and never on product repositories.'
}

function Join-DevKitSplitDrivePath {
    # PowerShell -File splits an argument such as --devkit-project=C:\work at
    # the colon, producing '--devkit-project=C' and '\work'. Rejoin the drive
    # path so the documented --devkit-project=<path> form works either way.
    param(
        [Parameter(Mandatory = $true)][string]$Value,
        [Parameter(Mandatory = $true)][int]$NextIndex
    )

    if ($Value -match '^[A-Za-z]$' -and $NextIndex -lt $AllArguments.Count) {
        $Next = [string]$AllArguments[$NextIndex]
        if ($Next -match '^:[\\/]') {
            return ($Value + $Next)
        }
        if ($Next -match '^[\\/]') {
            return ($Value + ':' + $Next)
        }
    }
    return $Value
}

function Join-DevKitSplitValueArgument {
    # PowerShell 7 -File splits some --option=value arguments at an embedded
    # colon. Rejoin the common security-relevant forms so the gateway validates
    # the same argument the caller intended: --repo=https + //host -> URL and
    # --repo=ext + :sh -> ext:: transport.
    param(
        [Parameter(Mandatory = $true)][string[]]$Arguments
    )

    $Joined = @()
    $Position = 0
    while ($Position -lt $Arguments.Count) {
        $Current = [string]$Arguments[$Position]
        if ($Position + 1 -lt $Arguments.Count -and
            $Current -match '^--[A-Za-z0-9-]+=' -and
            -not $Current.Contains(':')) {
            $Next = [string]$Arguments[$Position + 1]
            if ($Next.StartsWith(':') -or $Next.StartsWith('//')) {
                $Joined += ($Current + ':' + $Next)
                $Position += 2
                continue
            }
        }
        $Joined += $Current
        $Position++
    }
    return $Joined
}

$ProjectPath = (Get-Location).Path
$ConfigPath = ''
$Approve = $false
$GitArguments = @()
$Index = 0

while ($Index -lt $AllArguments.Count) {
    $Argument = [string]$AllArguments[$Index]

    if ($Argument -eq '--devkit-help') {
        Show-DevKitGitHelp
        exit 0
    }
    if ($Argument -eq '--devkit-project') {
        if ($Index + 1 -ge $AllArguments.Count) {
            throw '--devkit-project requires a directory path.'
        }
        $ProjectPath = [string]$AllArguments[$Index + 1]
        $Index += 2
        continue
    }
    if ($Argument.StartsWith('--devkit-project=', [System.StringComparison]::Ordinal)) {
        $ProjectPath = $Argument.Substring('--devkit-project='.Length)
        $SplitDrive = Join-DevKitSplitDrivePath -Value $ProjectPath -NextIndex ($Index + 1)
        if ($SplitDrive -ne $ProjectPath) {
            $ProjectPath = $SplitDrive
            $Index += 2
        }
        else {
            $Index++
        }
        if ([string]::IsNullOrWhiteSpace($ProjectPath)) {
            throw '--devkit-project requires a directory path.'
        }
        continue
    }
    if ($Argument -eq '--devkit-config') {
        if ($Index + 1 -ge $AllArguments.Count) {
            throw '--devkit-config requires a config path.'
        }
        $ConfigPath = [string]$AllArguments[$Index + 1]
        $Index += 2
        continue
    }
    if ($Argument.StartsWith('--devkit-config=', [System.StringComparison]::Ordinal)) {
        $ConfigPath = $Argument.Substring('--devkit-config='.Length)
        $SplitDrive = Join-DevKitSplitDrivePath -Value $ConfigPath -NextIndex ($Index + 1)
        if ($SplitDrive -ne $ConfigPath) {
            $ConfigPath = $SplitDrive
            $Index += 2
        }
        else {
            $Index++
        }
        if ([string]::IsNullOrWhiteSpace($ConfigPath)) {
            throw '--devkit-config requires a config path.'
        }
        continue
    }
    if ($Argument -eq '--devkit-approve') {
        $Approve = $true
        $Index++
        continue
    }
    if ($Argument -eq '--') {
        $Index++
    }
    break
}

if ($Index -lt $AllArguments.Count) {
    $TailArguments = @($AllArguments | Select-Object -Skip $Index)
    $GitArguments = @(Join-DevKitSplitValueArgument -Arguments $TailArguments)
}

$ModulePath = Join-Path (Join-Path $PSScriptRoot 'src') 'DevKit.psd1'
if (-not (Test-Path -LiteralPath $ModulePath -PathType Leaf)) {
    Write-Host "FAIL DevKit module not found: '$ModulePath'" -ForegroundColor Red
    exit 1
}

try {
    Import-Module $ModulePath -Force
    Assert-DevKitRuntimeCommand
    Assert-DevKitPortableOwner -ProjectRoot $ProjectPath
    $GitResult = Invoke-DevKitProjectGitCommand `
        -Path $ProjectPath `
        -ConfigPath $ConfigPath `
        -Arguments $GitArguments `
        -Approve:$Approve
    exit $GitResult.ExitCode
}
catch {
    Write-Host (("FAIL {0}" -f $_.Exception.Message)) -ForegroundColor Red
    exit 1
}
