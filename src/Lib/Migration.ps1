Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Test-DevKitMigrationManagedTarget {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [Parameter(Mandatory = $true)][string]$TargetPath
    )

    foreach ($Relative in @('.devkit/generated', '.devkit/skills', '.devkit/profile')) {
        $ManagedRoot = Join-Path $ProjectRoot $Relative
        if ((Test-DevKitSamePath -FirstPath $ManagedRoot -SecondPath $TargetPath) -or
            (Test-DevKitPathWithin -ParentPath $ManagedRoot -ChildPath $TargetPath)) {
            return $true
        }
    }
    return $false
}

function Copy-DevKitMigrationItem {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$SourcePath,
        [Parameter(Mandatory = $true)][string]$RelativePath,
        [Parameter(Mandatory = $true)][string]$StagingRoot,
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [Parameter(Mandatory = $true)]$Tool,
        [Parameter(Mandatory = $true)][hashtable]$AgentSources,
        [Parameter(Mandatory = $true)][hashtable]$SkillSources,
        [Parameter(Mandatory = $true)][AllowEmptyCollection()][System.Collections.ArrayList]$Skipped,
        [int]$Depth = 0
    )

    if ($Depth -gt 64) {
        throw "Tool migration exceeded 64 directory levels at '$SourcePath'."
    }
    $DestinationPath = Join-Path $StagingRoot ($RelativePath -replace '/', [System.IO.Path]::DirectorySeparatorChar)
    $Item = Get-Item -LiteralPath $SourcePath -Force -ErrorAction Stop
    $IsConfig = [string]::Equals($RelativePath, [string]$Tool.configTarget, [System.StringComparison]::OrdinalIgnoreCase)

    if ($IsConfig -and -not $Item.PSIsContainer) {
        $Parent = Split-Path -Parent $DestinationPath
        if (-not (Test-Path -LiteralPath $Parent -PathType Container)) {
            New-Item -ItemType Directory -Path $Parent -Force | Out-Null
        }
        Copy-Item -LiteralPath $SourcePath -Destination $DestinationPath -Force
        return
    }

    if (Test-DevKitIsLink -Item $Item) {
        $Target = Get-DevKitLinkTarget -Path $SourcePath
        if ($Target -and (Test-DevKitMigrationManagedTarget -ProjectRoot $ProjectRoot -TargetPath $Target)) {
            $null = $Skipped.Add($RelativePath)
            return
        }
        $Parent = Split-Path -Parent $DestinationPath
        if (-not (Test-Path -LiteralPath $Parent -PathType Container)) {
            New-Item -ItemType Directory -Path $Parent -Force | Out-Null
        }
        if ([string]::IsNullOrWhiteSpace($Target)) {
            throw "Cannot preserve an unreadable tool link during migration: '$SourcePath'"
        }
        if ($Item.PSIsContainer) {
            $null = New-DevKitDirectoryLink -LinkPath $DestinationPath -TargetPath $Target
        }
        else {
            try {
                $null = New-DevKitFileLink -LinkPath $DestinationPath -TargetPath $Target
            }
            catch {
                Copy-Item -LiteralPath $SourcePath -Destination $DestinationPath -Force
            }
        }
        return
    }

    if (-not $Item.PSIsContainer) {
        $AgentPattern = '^' + [regex]::Escape([string]$Tool.agentDirectory) + '/[^/]+\.md$'
        if ($RelativePath -match $AgentPattern) {
            $Name = Split-Path -Leaf $RelativePath
            if ($AgentSources.ContainsKey($Name) -and
                (Get-DevKitFileHash -Path $SourcePath) -eq (Get-DevKitFileHash -Path $AgentSources[$Name])) {
                $null = $Skipped.Add($RelativePath)
                return
            }
        }
        $Parent = Split-Path -Parent $DestinationPath
        if (-not (Test-Path -LiteralPath $Parent -PathType Container)) {
            New-Item -ItemType Directory -Path $Parent -Force | Out-Null
        }
        Copy-Item -LiteralPath $SourcePath -Destination $DestinationPath -Force
        return
    }

    $SkillPattern = '^' + [regex]::Escape([string]$Tool.skillDirectory) + '/[^/]+$'
    if ($RelativePath -match $SkillPattern) {
        $Name = Split-Path -Leaf $RelativePath
        if ($SkillSources.ContainsKey($Name) -and
            (Get-DevKitDirectoryContentHash -Path $SourcePath) -eq (Get-DevKitDirectoryContentHash -Path $SkillSources[$Name])) {
            $null = $Skipped.Add($RelativePath)
            return
        }
    }

    New-Item -ItemType Directory -Path $DestinationPath -Force | Out-Null
    foreach ($Child in @(Get-ChildItem -LiteralPath $SourcePath -Force | Sort-Object Name)) {
        Copy-DevKitMigrationItem `
            -SourcePath $Child.FullName `
            -RelativePath ($RelativePath + '/' + $Child.Name) `
            -StagingRoot $StagingRoot `
            -ProjectRoot $ProjectRoot `
            -Tool $Tool `
            -AgentSources $AgentSources `
            -SkillSources $SkillSources `
            -Skipped $Skipped `
            -Depth ($Depth + 1)
    }
}

function Start-DevKitToolMigration {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Tool,
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [Parameter(Mandatory = $true)][object[]]$Tools
    )

    $StagingGroup = Join-Path $ProjectRoot ('.devkit/profile/tools/.staging/' + [guid]::NewGuid().ToString('N'))
    $StagingRoot = Join-Path $StagingGroup $Tool.id
    $Migration = [pscustomobject]@{
        Tool           = $Tool
        BackupPath     = ''
        OriginalPath   = ''
        OverlayPath    = [string]$Tool.OverlayPath
        OverlayCreated = $false
        RootMoved      = $false
        RootLinked     = $false
        TempLinkPath   = ''
        StagingGroup   = $StagingGroup
    }

    try {
        $Migration.BackupPath = Backup-DevKitPath -Path $Tool.RootPath
        $Migration.OriginalPath = Join-Path $Migration.BackupPath 'original-root'
        Write-Host "Backed up '$($Tool.RootPath)' to '$($Migration.BackupPath)'" -ForegroundColor Yellow
        New-Item -ItemType Directory -Path $StagingRoot -Force | Out-Null

        $AgentSources = @{}
        foreach ($Agent in @(Get-DevKitToolAgentSources -ProjectRoot $ProjectRoot -Tool $Tool)) {
            $AgentSources[$Agent.Name] = $Agent.SourcePath
        }
        $SkillSources = @{}
        foreach ($Skill in @(Get-DevKitCanonicalSkillSources -ProjectRoot $ProjectRoot -Tools $Tools)) {
            $SkillSources[$Skill.Id] = $Skill.SourcePath
        }
        $Skipped = New-Object System.Collections.ArrayList
        foreach ($Item in @(Get-ChildItem -LiteralPath $Tool.RootPath -Force | Sort-Object Name)) {
            Copy-DevKitMigrationItem `
                -SourcePath $Item.FullName `
                -RelativePath $Item.Name `
                -StagingRoot $StagingRoot `
                -ProjectRoot $ProjectRoot `
                -Tool $Tool `
                -AgentSources $AgentSources `
                -SkillSources $SkillSources `
                -Skipped $Skipped
        }
        foreach ($Relative in $Skipped) {
            Write-Host "Skipped regenerated tool content: $($Tool.rootLink)/$Relative" -ForegroundColor Yellow
        }

        if (Test-Path -LiteralPath $Tool.OverlayPath) {
            throw "Tool overlay destination already exists: '$($Tool.OverlayPath)'. Refusing to merge or overwrite it."
        }
        Move-Item -LiteralPath $StagingRoot -Destination $Tool.OverlayPath -ErrorAction Stop
        $Migration.OverlayCreated = $true
        Remove-DevKitPath -Path $StagingGroup
        Write-Host "Staged tool overlay: $($Tool.OverlayPath)" -ForegroundColor Green
        return $Migration
    }
    catch {
        $Failure = $_.Exception.Message
        try {
            if ($Migration.OverlayCreated -and (Test-Path -LiteralPath $Tool.OverlayPath)) {
                Remove-DevKitPath -Path $Tool.OverlayPath
            }
            if (Test-Path -LiteralPath $StagingGroup) {
                Remove-DevKitPath -Path $StagingGroup
            }
        }
        catch {
            throw "Tool migration failed: $Failure Cleanup also failed: $($_.Exception.Message)"
        }
        throw
    }
}

function Complete-DevKitToolMigration {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Migration,
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [Parameter(Mandatory = $true)][string]$WorkspaceRoot,
        [Parameter(Mandatory = $true)]$Config,
        [Parameter(Mandatory = $true)][object[]]$Tools
    )

    $Tool = $Migration.Tool
    Assert-DevKitGeneratedToolContent `
        -Tool $Tool `
        -ProjectRoot $ProjectRoot `
        -WorkspaceRoot $WorkspaceRoot `
        -Config $Config `
        -Tools $Tools

    $TempLinkPath = $Tool.RootPath + '.devkit-migration-' + [guid]::NewGuid().ToString('N')
    Assert-DevKitPathNotTracked -Path $TempLinkPath
    $Migration.TempLinkPath = $TempLinkPath
    $null = New-DevKitDirectoryLink -LinkPath $TempLinkPath -TargetPath $Tool.GeneratedPath
    $ResolvedTemp = Get-DevKitLinkTarget -Path $TempLinkPath
    if (-not $ResolvedTemp -or -not (Test-DevKitSamePath -FirstPath $ResolvedTemp -SecondPath $Tool.GeneratedPath)) {
        throw "Temporary migration link verification failed for '$TempLinkPath'."
    }

    Move-Item -LiteralPath $Tool.RootPath -Destination $Migration.OriginalPath -ErrorAction Stop
    $Migration.RootMoved = $true
    Move-Item -LiteralPath $TempLinkPath -Destination $Tool.RootPath -ErrorAction Stop
    $Migration.TempLinkPath = ''
    $Migration.RootLinked = $true

    $ResolvedRoot = Get-DevKitLinkTarget -Path $Tool.RootPath
    if (-not $ResolvedRoot -or -not (Test-DevKitSamePath -FirstPath $ResolvedRoot -SecondPath $Tool.GeneratedPath)) {
        throw "Migrated root link verification failed for '$($Tool.RootPath)'."
    }
    Assert-DevKitManagedDirectory -Path $Tool.RootPath -ExpectedPath $Tool.GeneratedPath -Label $Tool.rootLink
    Assert-DevKitGeneratedToolContent `
        -Tool $Tool `
        -ProjectRoot $ProjectRoot `
        -WorkspaceRoot $WorkspaceRoot `
        -Config $Config `
        -Tools $Tools

    return [pscustomobject]@{
        Path     = [string]$Tool.RootPath
        Target   = [string]$Tool.GeneratedPath
        Kind     = 'Directory'
        State    = 'Migrated'
        LinkType = 'Existing'
    }
}

function Restore-DevKitToolMigrations {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][object[]]$Migrations,
        [Parameter(Mandatory = $true)][string]$ProjectRoot
    )

    $Errors = @()
    $OrderedMigrations = @($Migrations)
    [Array]::Reverse($OrderedMigrations)
    foreach ($Migration in $OrderedMigrations) {
        $Tool = $Migration.Tool
        try {
            if (-not [string]::IsNullOrWhiteSpace($Migration.TempLinkPath) -and
                (Test-Path -LiteralPath $Migration.TempLinkPath)) {
                $TempItem = Get-Item -LiteralPath $Migration.TempLinkPath -Force
                if (-not (Test-DevKitIsLink -Item $TempItem)) {
                    throw "Temporary migration path is no longer a link: '$($Migration.TempLinkPath)'"
                }
                Remove-DevKitLinkPath -Path $Migration.TempLinkPath
            }

            if ($Migration.RootMoved) {
                if (Test-Path -LiteralPath $Tool.RootPath) {
                    $RootItem = Get-Item -LiteralPath $Tool.RootPath -Force
                    $GeneratedRoot = Get-DevKitGeneratedRoot -ProjectRoot $ProjectRoot
                    $RootTarget = $null
                    if (Test-DevKitIsLink -Item $RootItem) {
                        $RootTarget = Get-DevKitLinkTarget -Path $Tool.RootPath
                    }
                    if (-not $RootTarget -or -not (Test-DevKitPathWithin -ParentPath $GeneratedRoot -ChildPath $RootTarget)) {
                        throw "Refusing to remove an unexpected root path during migration rollback: '$($Tool.RootPath)'"
                    }
                    Remove-DevKitLinkPath -Path $Tool.RootPath
                }
                if (-not (Test-Path -LiteralPath $Migration.OriginalPath)) {
                    throw "Moved original tool folder is missing: '$($Migration.OriginalPath)'"
                }
                Move-Item -LiteralPath $Migration.OriginalPath -Destination $Tool.RootPath -ErrorAction Stop
            }

            if ($Migration.OverlayCreated -and (Test-Path -LiteralPath $Migration.OverlayPath)) {
                Remove-DevKitPath -Path $Migration.OverlayPath
            }
            if (Test-Path -LiteralPath $Migration.StagingGroup) {
                Remove-DevKitPath -Path $Migration.StagingGroup
            }
        }
        catch {
            $Errors += "Rollback for '$($Tool.RootPath)' failed: $($_.Exception.Message). Original backup: '$($Migration.BackupPath)'."
        }
    }
    return @($Errors)
}
