Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Invoke-DevKitSkills {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [string]$ConfigPath,
        [ValidateSet('list', 'add', 'remove', 'status')]
        [string]$Action = 'list',
        [string]$Id,
        [switch]$Force
    )

    $ProjectRoot = Resolve-DevKitProjectRootPath -Path $Path
    if ([string]::IsNullOrWhiteSpace($ConfigPath)) {
        $ConfigPath = Join-Path $ProjectRoot '.devkit/config.json'
    }
    $ConfigPath = Get-DevKitNormalizedPath -Path $ConfigPath
    $Config = Read-DevKitConfig -Path $ConfigPath
    $EngineRoot = Get-DevKitEngineRoot -ProjectRoot $ProjectRoot -Config $Config

    switch ($Action) {
        'list' {
            $States = @(Get-DevKitSkillStates -ProjectRoot $ProjectRoot -EngineRoot $EngineRoot)
            if ($States.Count -eq 0) {
                Write-Host 'No catalog skills.'
                return
            }
            Write-Host ('  {0,-10} {1,-28} {2}' -f 'INSTALL', 'ID', 'STATE')
            foreach ($State in $States) {
                Write-Host ('  {0,-10} {1,-28} {2}' -f $State.install, $State.id, $State.state)
            }
        }
        'status' {
            $States = @(Get-DevKitSkillStates -ProjectRoot $ProjectRoot -EngineRoot $EngineRoot)
            if ($States.Count -eq 0) {
                Write-Host 'No catalog skills.'
                return
            }
            Write-Host ('  {0,-8} {1,-28} {2}' -f 'STATE', 'ID', 'REF')
            $Problems = 0
            foreach ($State in $States) {
                $RefText = [string]$State.lockRef
                if (-not [string]::IsNullOrEmpty([string]$State.lockTag)) {
                    $RefText = ('{0} (release {1})' -f $State.lockRef, $State.lockTag)
                }
                Write-Host ('  {0,-8} {1,-28} {2}' -f $State.state, $State.id, $RefText)
                if ($State.state -ne 'ok' -and $State.state -ne 'missing') {
                    $Problems++
                }
            }
            if ($Problems -eq 0) {
                Write-Host 'Skills are up to date.' -ForegroundColor Green
            }
            else {
                Write-Host ("{0} skill(s) need attention." -f $Problems) -ForegroundColor Yellow
            }
        }
        'add' {
            if ([string]::IsNullOrWhiteSpace($Id)) {
                throw 'Pass -SkillId with the optional skill to add.'
            }
            $Id = Assert-DevKitSkillId -Id $Id
            $Catalog = Read-DevKitSkillCatalog -Path (Get-DevKitSkillCatalogPath -EngineRoot $EngineRoot)
            $Entry = $null
            foreach ($Candidate in @($Catalog.skills)) {
                if ([string]$Candidate.id -eq $Id) {
                    $Entry = $Candidate
                    break
                }
            }
            if ($null -eq $Entry) {
                throw "Skill '$Id' is not in the catalog."
            }
            if ($Entry.install -ne 'optional') {
                throw (New-DevKitExitException -ExitCode 4 -Message "Skill '$Id' is mandatory and installs during devkit setup.")
            }

            $Lock = Read-DevKitSkillLock -ProjectRoot $ProjectRoot -AllowMissing
            $State = Get-DevKitSkillStateEntry -ProjectRoot $ProjectRoot -Entry $Entry -Lock $Lock
            if ($State.state -eq 'ok') {
                $Refreshed = $false
                if ([string]$Entry.release -eq 'latest-stable') {
                    $LockEntry = Get-DevKitSkillLockEntry -Lock $Lock -Id $Id
                    if ($null -ne $LockEntry -and
                        (Test-DevKitSkillReleaseRefresh -ProjectRoot $ProjectRoot -Entry $Entry -LockEntry $LockEntry)) {
                        $null = Install-DevKitSkill -ProjectRoot $ProjectRoot -Entry $Entry
                        $Refreshed = $true
                    }
                }
                if (-not $Refreshed) {
                    Write-Host "Skill '$Id' is already installed." -ForegroundColor Green
                }
                return
            }
            $null = Install-DevKitSkill -ProjectRoot $ProjectRoot -Entry $Entry
        }
        'remove' {
            if ([string]::IsNullOrWhiteSpace($Id)) {
                throw 'Pass -SkillId with the skill to remove.'
            }
            $Id = Assert-DevKitSkillId -Id $Id
            $Lock = Read-DevKitSkillLock -ProjectRoot $ProjectRoot -AllowMissing
            $LockEntry = Get-DevKitSkillLockEntry -Lock $Lock -Id $Id
            $InstallPath = Get-DevKitSkillInstallPath -ProjectRoot $ProjectRoot -Id $Id
            $Installed = Test-Path -LiteralPath $InstallPath
            if ($null -eq $LockEntry -and -not $Installed) {
                Write-Host "Skill '$Id' is not installed."
                return
            }

            $Catalog = Read-DevKitSkillCatalog -Path (Get-DevKitSkillCatalogPath -EngineRoot $EngineRoot)
            $CatalogEntry = $null
            foreach ($Candidate in @($Catalog.skills)) {
                if ([string]$Candidate.id -eq $Id) {
                    $CatalogEntry = $Candidate
                    break
                }
            }
            if ($null -ne $CatalogEntry -and $CatalogEntry.install -eq 'mandatory' -and -not $Force) {
                throw (New-DevKitExitException -ExitCode 4 -Message "Skill '$Id' is mandatory. Rerun with -Force to remove it.")
            }

            if ($Installed) {
                Remove-DevKitPath -Path $InstallPath
            }
            $null = Remove-DevKitSkillLockEntry -ProjectRoot $ProjectRoot -Id $Id
            Write-Host "Removed skill '$Id'." -ForegroundColor Green
        }
    }
}
