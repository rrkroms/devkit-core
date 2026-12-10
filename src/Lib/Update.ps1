Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Get-DevKitUpdateSourceRoot {
    [CmdletBinding()]
    param()

    $Override = [System.Environment]::GetEnvironmentVariable('DEVKIT_RUNTIME_ROOT')
    if (-not [string]::IsNullOrWhiteSpace($Override)) {
        $OverrideRoot = Get-DevKitNormalizedPath -Path $Override
        if (-not (Test-DevKitRuntimeRoot -Path $OverrideRoot)) {
            throw "DEVKIT_RUNTIME_ROOT does not point at a DevKit runtime: '$OverrideRoot'. It must contain runtime.json, devkit.ps1 and VERSION."
        }
        return $OverrideRoot
    }

    $DefaultRoot = Join-Path ([System.IO.Path]::GetPathRoot($script:DevKitSourceRoot)) 'roms/devkit'
    if (Test-DevKitRuntimeRoot -Path $DefaultRoot) {
        return (Get-DevKitNormalizedPath -Path $DefaultRoot)
    }

    throw "No system DevKit runtime found at '$DefaultRoot'. Install it with 'roms install devkit' or set DEVKIT_RUNTIME_ROOT to a runtime directory."
}
