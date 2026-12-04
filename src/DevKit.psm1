Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$script:DevKitSourceRoot = Split-Path -Parent $PSScriptRoot
$script:DevKitVersionPath = Join-Path $script:DevKitSourceRoot 'VERSION'

$LibPath = Join-Path $PSScriptRoot 'Lib'
$CommandPath = Join-Path $PSScriptRoot 'Commands'

foreach ($File in @(Get-ChildItem -LiteralPath $LibPath -Filter '*.ps1' -File | Sort-Object Name)) {
    . $File.FullName
}
foreach ($File in @(Get-ChildItem -LiteralPath $CommandPath -Filter '*.ps1' -File | Sort-Object Name)) {
    . $File.FullName
}

Export-ModuleMember -Function *
