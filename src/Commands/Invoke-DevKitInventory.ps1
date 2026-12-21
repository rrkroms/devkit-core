Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Invoke-DevKitInventory {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [Parameter(Mandatory = $true)][ValidateSet('scan', 'list', 'status', 'verify', 'register')][string]$InventoryAction,
        [string]$InventoryPath,
        [ValidateSet('devkit-tracked', 'devkit-ignored', 'product-excluded', 'external-link', 'devkit-git', 'local-only')][string]$InventoryTracking = 'devkit-ignored',
        [switch]$AllowPinDrift
    )

    switch ($InventoryAction) {
        'register' {
            if ([string]::IsNullOrWhiteSpace($InventoryPath)) {
                throw 'Pass -InventoryPath with the project-relative file or directory to register.'
            }
            $Tracking = switch ($InventoryTracking) {
                'devkit-git' { 'devkit-tracked' }
                'local-only' { 'devkit-ignored' }
                default { $InventoryTracking }
            }
            $Result = New-DevKitInventoryRegistration -ProjectRoot $ProjectRoot -Path $InventoryPath -Tracking $Tracking
            Write-Host "Registered $($Result.Count) entries as $Tracking. Review and commit through devkit git when appropriate."
        }
        'scan' {
            $Manifest = New-DevKitInventoryScan -ProjectRoot $ProjectRoot
            Write-Host "Inventory updated: $(Get-DevKitPrivateManifestPath -ProjectRoot $ProjectRoot)"
            Write-Host "Entries: $(@($Manifest.inventory).Count). Review and commit through devkit git when ready."
            return
        }
        'list' {
            $Manifest = Read-DevKitPrivateManifest -ProjectRoot $ProjectRoot
            $Entries = @(Get-DevKitProperty -Object $Manifest -Name 'inventory' -Default @())
            if ($Entries.Count -eq 0) {
                Write-Host 'No inventory entries. Run devkit inventory scan first.'
                return @()
            }
            foreach ($Entry in $Entries) {
                Write-Host ("  {0}  {1}  {2}  {3}" -f $Entry.tracking, $Entry.management, $Entry.kind, $Entry.path)
            }
            return
        }
        'status' {
            $Results = @(Get-DevKitInventoryComparison -ProjectRoot $ProjectRoot)
            if ($Results.Count -eq 0) {
                Write-Host 'Private inventory matches the live state.'
            }
            else {
                foreach ($Result in $Results) {
                    Write-Host ("  {0}  {1}  {2}" -f $Result.State, $Result.Path, $Result.Detail)
                }
                Write-Host "Inventory differences: $($Results.Count). Run devkit inventory scan after reviewing them."
            }
            return
        }
        'verify' {
            $Manifest = Read-DevKitPrivateManifest -ProjectRoot $ProjectRoot
            if ($Manifest.schema -lt 3) {
                throw (New-DevKitExitException -ExitCode 2 -Message 'Private inventory requires schema 3. Run devkit inventory scan to migrate it.')
            }
            Assert-DevKitInventoryManifest -ProjectRoot $ProjectRoot
            $Lifecycle = Invoke-DevKitPrivateVerify -ProjectRoot $ProjectRoot
            if (-not $Lifecycle.Ok) {
                throw (New-DevKitExitException -ExitCode 2 -Message "$($Lifecycle.Failed) collected private data entries failed verification.")
            }
            $Results = @(Get-DevKitInventoryComparison -ProjectRoot $ProjectRoot -AllowPinDrift:$AllowPinDrift)
            if ($Results.Count -gt 0) {
                foreach ($Result in $Results) {
                    Write-Host ("  FAIL {0}  {1}  {2}" -f $Result.State, $Result.Path, $Result.Detail)
                }
                throw (New-DevKitExitException -ExitCode 2 -Message "Private inventory verification failed for $($Results.Count) entries. Review and run devkit inventory scan.")
            }
            Write-Host 'Private inventory verified.' -ForegroundColor Green
        }
    }
}
