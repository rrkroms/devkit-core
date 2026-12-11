Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Test-DevKitIsLink {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][System.IO.FileSystemInfo]$Item
    )

    return [bool]($Item.Attributes -band [System.IO.FileAttributes]::ReparsePoint)
}

function Get-DevKitLinkTarget {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Path
    )

    $Item = Get-Item -LiteralPath $Path -Force -ErrorAction Stop
    if (-not (Test-DevKitIsLink -Item $Item)) {
        return $null
    }

    $TargetValue = $Item.Target
    if ($null -eq $TargetValue) {
        return $null
    }
    if ($TargetValue -is [array]) {
        $TargetValue = $TargetValue[0]
    }

    $TargetText = [string]$TargetValue
    if ([string]::IsNullOrWhiteSpace($TargetText)) {
        return $null
    }
    if (-not [System.IO.Path]::IsPathRooted($TargetText)) {
        $TargetText = Join-Path (Split-Path -Parent $Path) $TargetText
    }
    return Get-DevKitNormalizedPath -Path $TargetText
}

function Remove-DevKitLinkPath {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Path
    )

    $Item = Get-Item -LiteralPath $Path -Force -ErrorAction Stop
    if (-not (Test-DevKitIsLink -Item $Item)) {
        throw (New-DevKitExitException -ExitCode 4 -Message "Refusing to remove a non-link path: $Path")
    }

    try {
        if ($Item.PSIsContainer) {
            [System.IO.Directory]::Delete($Path, $false)
        }
        else {
            [System.IO.File]::Delete($Path)
        }
    }
    catch {
        throw "Could not remove the link '$Path'. The link target was not modified. Error: $($_.Exception.Message)"
    }
}

function Remove-DevKitTree {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Path
    )

    $Item = Get-Item -LiteralPath $Path -Force -ErrorAction Stop
    if (Test-DevKitIsLink -Item $Item) {
        Remove-DevKitLinkPath -Path $Path
        return
    }
    if ($Item.PSIsContainer) {
        foreach ($Child in @(Get-ChildItem -LiteralPath $Path -Force)) {
            Remove-DevKitTree -Path $Child.FullName
        }
        if ($Item.Attributes -band [System.IO.FileAttributes]::ReadOnly) {
            $Item.Attributes = $Item.Attributes -band (-bnot [System.IO.FileAttributes]::ReadOnly)
        }
        [System.IO.Directory]::Delete($Path, $false)
        return
    }
    if ($Item.Attributes -band [System.IO.FileAttributes]::ReadOnly) {
        $Item.Attributes = $Item.Attributes -band (-bnot [System.IO.FileAttributes]::ReadOnly)
    }
    [System.IO.File]::Delete($Path)
}

function Remove-DevKitPath {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Path
    )

    $Item = Get-Item -LiteralPath $Path -Force -ErrorAction Stop
    if (Test-DevKitIsLink -Item $Item) {
        Remove-DevKitLinkPath -Path $Path
        return
    }
    if ($Item.PSIsContainer) {
        Remove-DevKitTree -Path $Path
        return
    }
    if ($Item.Attributes -band [System.IO.FileAttributes]::ReadOnly) {
        $Item.Attributes = $Item.Attributes -band (-bnot [System.IO.FileAttributes]::ReadOnly)
    }
    [System.IO.File]::Delete($Path)
}

function New-DevKitDirectoryLink {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$LinkPath,
        [Parameter(Mandatory = $true)][string]$TargetPath,
        [bool]$PreferJunction = $false
    )

    $SymlinkError = 'not attempted'
    if (-not $PreferJunction) {
        try {
            New-Item -ItemType SymbolicLink -Path $LinkPath -Target $TargetPath -ErrorAction Stop | Out-Null
            return 'SymbolicLink'
        }
        catch {
            $SymlinkError = $_.Exception.Message
        }
    }

    try {
        New-Item -ItemType Junction -Path $LinkPath -Target $TargetPath -ErrorAction Stop | Out-Null
        return 'Junction'
    }
    catch {
        throw "Could not create a directory link at '$LinkPath' to '$TargetPath'. Symbolic-link error: $SymlinkError. Junction error: $($_.Exception.Message)."
    }
}

function New-DevKitFileLink {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$LinkPath,
        [Parameter(Mandatory = $true)][string]$TargetPath
    )

    $FirstError = $null
    try {
        New-Item -ItemType SymbolicLink -Path $LinkPath -Target $TargetPath -ErrorAction Stop | Out-Null
        return 'SymbolicLink'
    }
    catch {
        $FirstError = $_.Exception.Message
    }

    try {
        if (-not ('DevKitCoreFileLink' -as [type])) {
            Add-Type -TypeDefinition @'
using System;
using System.ComponentModel;
using System.Runtime.InteropServices;

public static class DevKitCoreFileLink
{
    private const uint SYMBOLIC_LINK_FLAG_FILE = 0x0;
    private const uint SYMBOLIC_LINK_FLAG_ALLOW_UNPRIVILEGED_CREATE = 0x2;

    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern bool CreateSymbolicLink(string lpSymlinkFileName, string lpFileName, uint dwFlags);

    public static void Create(string linkPath, string targetPath)
    {
        bool created = CreateSymbolicLink(
            linkPath,
            targetPath,
            SYMBOLIC_LINK_FLAG_FILE | SYMBOLIC_LINK_FLAG_ALLOW_UNPRIVILEGED_CREATE);
        if (!created)
        {
            throw new Win32Exception(Marshal.GetLastWin32Error());
        }
    }
}
'@
        }
        [DevKitCoreFileLink]::Create($LinkPath, $TargetPath)
        return 'SymbolicLink'
    }
    catch {
        throw "Could not create a file link at '$LinkPath' to '$TargetPath'. Enable Windows Developer Mode or run from an elevated shell. First attempt: $FirstError Native attempt: $($_.Exception.Message)."
    }
}

function Copy-DevKitPath {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$SourcePath,
        [Parameter(Mandatory = $true)][string]$DestinationPath
    )

    $Parent = Split-Path -Parent $DestinationPath
    if (-not [string]::IsNullOrWhiteSpace($Parent) -and -not (Test-Path -LiteralPath $Parent -PathType Container)) {
        New-Item -ItemType Directory -Path $Parent -Force | Out-Null
    }
    Copy-Item -LiteralPath $SourcePath -Destination $DestinationPath -Recurse -Force
}

function Get-DevKitProjectBackupRoot {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Path
    )

    $Current = Split-Path -Parent (Get-DevKitNormalizedPath -Path $Path)
    while (-not [string]::IsNullOrWhiteSpace($Current)) {
        if ((Split-Path -Leaf $Current) -eq '.devkit') {
            return (Join-Path $Current 'backups')
        }
        $DevKitDir = Join-Path $Current '.devkit'
        if (Test-Path -LiteralPath $DevKitDir -PathType Container) {
            return (Join-Path $DevKitDir 'backups')
        }
        $Parent = Split-Path -Parent $Current
        if ($Parent -eq $Current) {
            break
        }
        $Current = $Parent
    }

    $Fallback = Join-Path ([System.IO.Path]::GetTempPath()) 'devkit-backups'
    return (Get-DevKitNormalizedPath -Path $Fallback)
}

function Backup-DevKitPath {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $false)][string]$BackupRoot
    )

    if ([string]::IsNullOrWhiteSpace($BackupRoot)) {
        $BackupRoot = Get-DevKitProjectBackupRoot -Path $Path
    }
    $Timestamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    $Suffix = [guid]::NewGuid().ToString('N').Substring(0, 8)
    $DestinationRoot = Join-Path $BackupRoot ($Timestamp + '-' + $Suffix)
    New-Item -ItemType Directory -Path $DestinationRoot -Force | Out-Null

    $Item = Get-Item -LiteralPath $Path -Force -ErrorAction Stop
    if (Test-DevKitIsLink -Item $Item) {
        $Target = Get-DevKitLinkTarget -Path $Path
        $Line = ("{0} -> {1}" -f $Path, $Target)
        Write-DevKitTextFile -Path (Join-Path $DestinationRoot 'links.txt') -Content ($Line + [Environment]::NewLine)
    }
    else {
        $Destination = Join-Path $DestinationRoot $Item.Name
        Copy-DevKitPath -SourcePath $Path -DestinationPath $Destination
    }

    return $DestinationRoot
}

function Set-DevKitLink {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$LinkPath,
        [Parameter(Mandatory = $true)][string]$TargetPath,
        [ValidateSet('File', 'Directory')][string]$Kind = 'File',
        [switch]$AllowCopy,
        [switch]$Force,
        [string]$BackupRoot,
        [switch]$DryRun
    )

    $LinkPath = Get-DevKitNormalizedPath -Path $LinkPath
    $TargetPath = Get-DevKitNormalizedPath -Path $TargetPath

    Assert-DevKitPathNotTracked -Path $LinkPath

    if (-not (Test-Path -LiteralPath $TargetPath)) {
        throw "Link target does not exist: '$TargetPath'"
    }

    $ExistingItem = Get-Item -LiteralPath $LinkPath -Force -ErrorAction SilentlyContinue
    $Exists = $null -ne $ExistingItem
    if (-not $Exists -and (Test-Path -LiteralPath $LinkPath)) {
        $Exists = $true
    }

    if ($Exists) {
        if ($null -eq $ExistingItem) {
            if (-not $Force) {
                throw (New-DevKitExitException -ExitCode 4 -Message "Existing path could not be inspected and may be a broken link: '$LinkPath'. Rerun with -Force to replace it after backup.")
            }
        }
        elseif (Test-DevKitIsLink -Item $ExistingItem) {
            $ExistingTarget = Get-DevKitLinkTarget -Path $LinkPath
            if ($ExistingTarget -and (Test-DevKitSamePath -FirstPath $ExistingTarget -SecondPath $TargetPath) -and (Test-Path -LiteralPath $TargetPath)) {
                return [pscustomobject]@{
                    Path     = $LinkPath
                    Target   = $TargetPath
                    Kind     = $Kind
                    State    = 'Unchanged'
                    LinkType = 'Existing'
                }
            }
            if (-not $Force) {
                throw (New-DevKitExitException -ExitCode 4 -Message "Existing link '$LinkPath' points to '$ExistingTarget', not '$TargetPath'. Rerun with -Force to repair it after backup.")
            }
        }
        elseif (-not $ExistingItem.PSIsContainer -and (Test-Path -LiteralPath $TargetPath -PathType Leaf)) {
            if ((Get-DevKitFileHash -Path $LinkPath) -eq (Get-DevKitFileHash -Path $TargetPath)) {
                return [pscustomobject]@{
                    Path     = $LinkPath
                    Target   = $TargetPath
                    Kind     = $Kind
                    State    = 'Unchanged'
                    LinkType = 'Copy'
                }
            }
            if (-not $Force) {
                throw (New-DevKitExitException -ExitCode 4 -Message "Existing file '$LinkPath' differs from '$TargetPath'. Rerun with -Force to replace it after backup.")
            }
        }
        else {
            if (-not $Force) {
                throw (New-DevKitExitException -ExitCode 4 -Message "Existing path '$LinkPath' is not a link. Rerun with -Force to replace it after backup.")
            }
        }

        if ($DryRun) {
            return [pscustomobject]@{
                Path     = $LinkPath
                Target   = $TargetPath
                Kind     = $Kind
                State    = 'Replace'
                LinkType = 'Planned'
            }
        }

        $BackupPath = Backup-DevKitPath -Path $LinkPath -BackupRoot $BackupRoot
        Write-Host "Backed up '$LinkPath' to '$BackupPath'" -ForegroundColor Yellow
        Remove-DevKitPath -Path $LinkPath
    }
    elseif ($DryRun) {
        return [pscustomobject]@{
            Path     = $LinkPath
            Target   = $TargetPath
            Kind     = $Kind
            State    = 'Create'
            LinkType = 'Planned'
        }
    }

    $Parent = Split-Path -Parent $LinkPath
    if (-not [string]::IsNullOrWhiteSpace($Parent) -and -not (Test-Path -LiteralPath $Parent -PathType Container)) {
        New-Item -ItemType Directory -Path $Parent -Force | Out-Null
    }

    $LinkType = $null
    $State = 'Created'
    try {
        if ($Kind -eq 'Directory') {
            $LinkType = New-DevKitDirectoryLink -LinkPath $LinkPath -TargetPath $TargetPath
        }
        else {
            $LinkType = New-DevKitFileLink -LinkPath $LinkPath -TargetPath $TargetPath
        }
    }
    catch {
        if ($AllowCopy) {
            Copy-DevKitPath -SourcePath $TargetPath -DestinationPath $LinkPath
            $LinkType = 'Copy'
            $State = 'Copied'
            Write-Host "Link creation failed; copied generated file instead: $LinkPath" -ForegroundColor Yellow
        }
        else {
            throw
        }
    }

    if ($LinkType -ne 'Copy') {
        $ResolvedTarget = Get-DevKitLinkTarget -Path $LinkPath
        if (-not $ResolvedTarget -or -not (Test-DevKitSamePath -FirstPath $ResolvedTarget -SecondPath $TargetPath)) {
            throw "Link verification failed for '$LinkPath'. Expected '$TargetPath'; resolved '$ResolvedTarget'."
        }
    }

    return [pscustomobject]@{
        Path     = $LinkPath
        Target   = $TargetPath
        Kind     = $Kind
        State    = $State
        LinkType = $LinkType
    }
}

function Get-DevKitLinkState {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$LinkPath,
        [Parameter(Mandatory = $true)][string]$TargetPath
    )

    $Item = Get-Item -LiteralPath $LinkPath -Force -ErrorAction SilentlyContinue
    if ($null -eq $Item) {
        return [pscustomobject]@{
            Path    = $LinkPath
            Target  = $TargetPath
            Exists  = $false
            IsLink  = $false
            Matches = $false
        }
    }

    $IsLink = Test-DevKitIsLink -Item $Item
    $ActualTarget = $null
    if ($IsLink) {
        $ActualTarget = Get-DevKitLinkTarget -Path $LinkPath
    }
    $Matches = $false
    if ($IsLink -and $ActualTarget) {
        $Matches = Test-DevKitSamePath -FirstPath $ActualTarget -SecondPath $TargetPath
    }

    return [pscustomobject]@{
        Path         = $LinkPath
        Target       = $TargetPath
        Exists       = $true
        IsLink       = $IsLink
        ActualTarget = $ActualTarget
        Matches      = $Matches
    }
}
