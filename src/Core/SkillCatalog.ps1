[CmdletBinding()]
param(
    [Parameter(Position = 0)]
    [ValidateSet('check', 'bump')]
    [string]$Action = 'check',

    [string]$CatalogPath,

    [string]$Id,

    [string]$Ref
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$ModulePath = Join-Path (Split-Path -Parent $PSScriptRoot) 'DevKit.psd1'
if (-not (Test-Path -LiteralPath $ModulePath -PathType Leaf)) {
    throw "DevKit module not found: '$ModulePath'"
}
Import-Module $ModulePath -Force

if ([string]::IsNullOrWhiteSpace($CatalogPath)) {
    $CatalogPath = Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) 'templates/skills/catalog.json'
}
$CatalogPath = Get-DevKitNormalizedPath -Path $CatalogPath

try {
    $Catalog = Read-DevKitSkillCatalog -Path $CatalogPath
    switch ($Action) {
        'check' {
            foreach ($Entry in @($Catalog.skills)) {
                $Release = [string]$Entry.release
                if ([string]::IsNullOrWhiteSpace($Release)) {
                    Write-Host ("OK  {0}  {1}  {2}" -f $Entry.id, $Entry.install, $Entry.ref) -ForegroundColor Green
                }
                else {
                    Write-Host ("OK  {0}  {1}  {2}  release={3}" -f $Entry.id, $Entry.install, $Entry.ref, $Release) -ForegroundColor Green
                }
            }
            Write-Host ("Catalog OK: {0} skill(s)." -f $Catalog.skills.Count) -ForegroundColor Green
        }
        'bump' {
            if ([string]::IsNullOrWhiteSpace($Id)) {
                throw 'Pass -Id with the catalog skill to update.'
            }
            if ($Ref -notmatch '^[0-9a-f]{40}$') {
                throw "Ref must be a full 40-character lowercase hexadecimal commit SHA."
            }

            $Found = $false
            $Skills = @()
            foreach ($Entry in @($Catalog.skills)) {
                if ([string]$Entry.id -eq $Id) {
                    $Skills += [pscustomobject]@{
                        id      = [string]$Entry.id
                        source  = [string]$Entry.source
                        path    = [string]$Entry.path
                        ref     = $Ref
                        install = [string]$Entry.install
                        release = [string]$Entry.release
                    }
                    $Found = $true
                }
                else {
                    $Skills += $Entry
                }
            }
            if (-not $Found) {
                throw "Skill '$Id' is not in the catalog."
            }

            Write-DevKitSkillCatalog -Path $CatalogPath -Catalog ([pscustomobject]@{
                    schema = 1
                    skills = @($Skills)
                })
            Write-Host ("Updated {0} to {1}." -f $Id, $Ref) -ForegroundColor Green
        }
    }
}
catch {
    Write-Host ("FAIL {0}" -f $_.Exception.Message) -ForegroundColor Red
    exit 1
}
