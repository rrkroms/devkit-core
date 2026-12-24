Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Assert-DevKitToolRegistryRelativePath {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][AllowEmptyString()][string]$Value,
        [Parameter(Mandatory = $true)][string]$Field,
        [Parameter(Mandatory = $true)][string]$RegistryPath
    )

    if ([string]::IsNullOrWhiteSpace($Value)) {
        throw "Tool registry '$RegistryPath' has an empty $Field."
    }
    if ($Value -match '[\x00-\x1f]') {
        throw "Tool registry '$RegistryPath' field $Field contains control characters."
    }
    $Normalized = $Value -replace '\\', '/'
    if ($Normalized.StartsWith('/') -or $Normalized.Contains(':') -or [System.IO.Path]::IsPathRooted($Normalized)) {
        throw "Tool registry '$RegistryPath' field $Field must be a safe relative path: '$Value'."
    }
    foreach ($Segment in @($Normalized -split '/')) {
        if ([string]::IsNullOrWhiteSpace($Segment) -or $Segment -eq '.' -or $Segment -eq '..') {
            throw "Tool registry '$RegistryPath' field $Field is not normalized: '$Value'."
        }
    }
    return $Normalized
}

function Read-DevKitToolRegistry {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$EngineRoot,
        [string]$Path
    )

    if ([string]::IsNullOrWhiteSpace($Path)) {
        $Path = Join-Path $EngineRoot 'templates/tools.json'
    }
    $Path = Get-DevKitNormalizedPath -Path $Path
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "Tool registry not found: '$Path'"
    }
    try {
        $Registry = [System.IO.File]::ReadAllText($Path) | ConvertFrom-Json -ErrorAction Stop
    }
    catch {
        throw "Tool registry '$Path' is not valid JSON. $($_.Exception.Message)"
    }

    $Schema = Get-DevKitProperty -Object $Registry -Name 'schema' -Default 0
    if ($Schema -isnot [int] -and $Schema -isnot [long]) {
        throw "Tool registry '$Path' has a non-integer schema."
    }
    if ([int]$Schema -ne 1) {
        throw "Tool registry '$Path' has unsupported schema '$Schema'. Expected 1."
    }

    $Tools = @(Get-DevKitProperty -Object $Registry -Name 'tools' -Default @())
    if ($Tools.Count -eq 0) {
        throw "Tool registry '$Path' contains no tools."
    }

    $SeenIds = @{}
    $SeenRoots = @{}
    $SeenGeneratedRoots = @{}
    foreach ($Tool in $Tools) {
        $Id = [string](Get-DevKitProperty -Object $Tool -Name 'id' -Default '')
        if ($Id -notmatch '^[a-z0-9][a-z0-9-]*$') {
            throw "Tool registry '$Path' has invalid tool id '$Id'. Use lowercase kebab-case."
        }
        if ($SeenIds.ContainsKey($Id)) {
            throw "Tool registry '$Path' contains duplicate tool id '$Id'."
        }
        $SeenIds[$Id] = $true

        $RootLink = [string](Get-DevKitProperty -Object $Tool -Name 'rootLink' -Default '')
        if ($RootLink -notmatch '^\.[a-z0-9][a-z0-9-]*$') {
            throw "Tool registry '$Path' tool '$Id' has unsafe rootLink '$RootLink'."
        }
        if ($SeenRoots.ContainsKey($RootLink)) {
            throw "Tool registry '$Path' contains duplicate root link '$RootLink'."
        }
        $SeenRoots[$RootLink] = $true

        $GeneratedRoot = Assert-DevKitToolRegistryRelativePath `
            -Value ([string](Get-DevKitProperty -Object $Tool -Name 'generatedRoot' -Default '')) `
            -Field "generatedRoot for tool '$Id'" `
            -RegistryPath $Path
        if ($GeneratedRoot -cne "tools/$Id") {
            throw "Tool registry '$Path' tool '$Id' generatedRoot must be 'tools/$Id'."
        }
        if ($SeenGeneratedRoots.ContainsKey($GeneratedRoot)) {
            throw "Tool registry '$Path' contains duplicate generated root '$GeneratedRoot'."
        }
        $SeenGeneratedRoots[$GeneratedRoot] = $true

        $ConfigTemplate = Assert-DevKitToolRegistryRelativePath `
            -Value ([string](Get-DevKitProperty -Object $Tool -Name 'configTemplate' -Default '')) `
            -Field "configTemplate for tool '$Id'" `
            -RegistryPath $Path
        $ConfigTemplatePath = Join-Path $EngineRoot ('templates/' + $ConfigTemplate)
        if (-not (Test-Path -LiteralPath $ConfigTemplatePath -PathType Leaf)) {
            throw "Tool registry '$Path' tool '$Id' config template is missing: '$ConfigTemplatePath'."
        }

        $ConfigTarget = Assert-DevKitToolRegistryRelativePath `
            -Value ([string](Get-DevKitProperty -Object $Tool -Name 'configTarget' -Default '')) `
            -Field "configTarget for tool '$Id'" `
            -RegistryPath $Path
        $ConfigAdapter = [string](Get-DevKitProperty -Object $Tool -Name 'configAdapter' -Default '')
        if ($ConfigAdapter -notin @('opencode', 'copy')) {
            throw "Tool registry '$Path' tool '$Id' has unknown config adapter '$ConfigAdapter'."
        }

        $AgentDefinition = Assert-DevKitToolRegistryRelativePath `
            -Value ([string](Get-DevKitProperty -Object $Tool -Name 'agentDefinition' -Default '')) `
            -Field "agentDefinition for tool '$Id'" `
            -RegistryPath $Path
        if ($AgentDefinition.Contains('/') -or -not $AgentDefinition.EndsWith('.md', [System.StringComparison]::OrdinalIgnoreCase)) {
            throw "Tool registry '$Path' tool '$Id' agentDefinition must be a Markdown file name."
        }
        $AgentDirectory = Assert-DevKitToolRegistryRelativePath `
            -Value ([string](Get-DevKitProperty -Object $Tool -Name 'agentDirectory' -Default '')) `
            -Field "agentDirectory for tool '$Id'" `
            -RegistryPath $Path
        $SkillDirectory = Assert-DevKitToolRegistryRelativePath `
            -Value ([string](Get-DevKitProperty -Object $Tool -Name 'skillDirectory' -Default '')) `
            -Field "skillDirectory for tool '$Id'" `
            -RegistryPath $Path
        if ($AgentDirectory.Contains('/') -or $SkillDirectory.Contains('/') -or $AgentDirectory -eq $SkillDirectory) {
            throw "Tool registry '$Path' tool '$Id' agentDirectory and skillDirectory must be different single path segments."
        }
        $ConfigFirstSegment = ($ConfigTarget -split '/')[0]
        if ($ConfigFirstSegment -in @($AgentDirectory, $SkillDirectory)) {
            throw "Tool registry '$Path' tool '$Id' configTarget collides with a managed directory."
        }

        $DefaultEnabled = Get-DevKitProperty -Object $Tool -Name 'defaultEnabled'
        if ($DefaultEnabled -isnot [bool]) {
            throw "Tool registry '$Path' tool '$Id' defaultEnabled must be boolean."
        }

        $Tool.rootLink = $RootLink
        $Tool.generatedRoot = $GeneratedRoot
        $Tool.configTemplate = $ConfigTemplate
        $Tool.configTarget = $ConfigTarget
        $Tool.agentDefinition = $AgentDefinition
        $Tool.agentDirectory = $AgentDirectory
        $Tool.skillDirectory = $SkillDirectory
    }

    return $Registry
}

function Get-DevKitToolTemplateConfigPath {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Tool
    )

    if ([string]::IsNullOrWhiteSpace([string]$Tool.TemplatePath)) {
        return ''
    }
    return Get-DevKitNormalizedPath -Path (Join-Path $Tool.TemplatePath ($Tool.configTarget -replace '/', [System.IO.Path]::DirectorySeparatorChar))
}

function Get-DevKitToolOverlayConfigPath {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Tool
    )

    return Get-DevKitNormalizedPath -Path (Join-Path $Tool.OverlayPath ($Tool.configTarget -replace '/', [System.IO.Path]::DirectorySeparatorChar))
}

function Test-DevKitToolTemplatePlaceholderValue {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Value
    )

    if ($Value -match '^(?i)(?:\$\{?[A-Za-z_][A-Za-z0-9_]*\}?|\{\{[^}]+\}\}|<[^>]+>|your[-_].*|example.*|sample.*|changeme.*|placeholder.*|redacted.*|\[REDACTED\]|x{4,}|\*+|process\.env\..+|env\..+|os\.environ\..+)') {
        return $true
    }
    return $false
}

function Get-DevKitToolTemplateJsonViolation {
    [CmdletBinding()]
    param(
        [AllowNull()]$Value,
        [int]$Depth = 0
    )

    if ($null -eq $Value) {
        return ''
    }
    if ($Depth -gt 64) {
        return 'JSON nesting is too deep'
    }
    if ($Value -is [string]) {
        $Text = [string]$Value
        if ($Text -match '^(?i)[A-Z]:[\\/]') {
            return 'absolute Windows path'
        }
        if ($Text.StartsWith('\\', [System.StringComparison]::Ordinal)) {
            return 'UNC absolute path'
        }
        if ($Text.StartsWith('/', [System.StringComparison]::Ordinal) -or $Text.StartsWith('\', [System.StringComparison]::Ordinal)) {
            return 'absolute path'
        }
        if ($Text -match '^~[\\/]') {
            return 'home absolute path'
        }
        $Segments = @(($Text -replace '\\', '/') -split '/')
        if ($Segments -contains '..') {
            return "'..' path traversal"
        }
        return ''
    }
    if ($Value -is [System.Collections.IDictionary]) {
        foreach ($Key in @($Value.Keys)) {
            $Violation = Get-DevKitToolTemplateJsonViolation -Value $Value[$Key] -Depth ($Depth + 1)
            if (-not [string]::IsNullOrWhiteSpace($Violation)) {
                return $Violation
            }
        }
        return ''
    }
    if ($Value -is [System.Collections.IEnumerable] -and -not ($Value -is [string])) {
        foreach ($Item in @($Value)) {
            $Violation = Get-DevKitToolTemplateJsonViolation -Value $Item -Depth ($Depth + 1)
            if (-not [string]::IsNullOrWhiteSpace($Violation)) {
                return $Violation
            }
        }
        return ''
    }
    if ($Value -is [System.Management.Automation.PSCustomObject]) {
        foreach ($Property in @($Value.PSObject.Properties)) {
            $Violation = Get-DevKitToolTemplateJsonViolation -Value $Property.Value -Depth ($Depth + 1)
            if (-not [string]::IsNullOrWhiteSpace($Violation)) {
                return $Violation
            }
        }
    }
    return ''
}

function Get-DevKitToolTemplateTextViolation {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][AllowEmptyString()][string]$Text,
        [Parameter(Mandatory = $true)][string]$Path
    )

    $SecretPatterns = @(
        @{ Pattern = '-----BEGIN [A-Z0-9 ]*PRIVATE KEY-----'; Reason = 'private key material' },
        @{ Pattern = '(?<![A-Za-z0-9])(?:AKIA|ASIA)[A-Z0-9]{16}(?![A-Za-z0-9])'; Reason = 'AWS access key' },
        @{ Pattern = '(?i)\bgh[pousr]_[A-Za-z0-9]{30,}\b'; Reason = 'GitHub token' },
        @{ Pattern = '(?i)\bgithub_pat_[A-Za-z0-9_]{20,}\b'; Reason = 'GitHub token' },
        @{ Pattern = '(?i)\bxox[baprs]-[A-Za-z0-9-]{10,}\b'; Reason = 'Slack token' },
        @{ Pattern = '(?i)\bsk-(?:proj-|ant-)?[A-Za-z0-9_-]{20,}\b'; Reason = 'API secret key' },
        @{ Pattern = '\bAIza[0-9A-Za-z_-]{30,}\b'; Reason = 'Google API key' },
        @{ Pattern = '(?i)\bsk_live_[A-Za-z0-9]{16,}\b'; Reason = 'Stripe secret key' },
        @{ Pattern = '(?i)\bAuthorization\s*[:=]\s*["'']?Bearer\s+[A-Za-z0-9._~+/=-]{16,}'; Reason = 'Bearer token' },
        @{ Pattern = '\beyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\b'; Reason = 'JWT token' }
    )
    foreach ($Entry in $SecretPatterns) {
        if ($Text -match $Entry.Pattern) {
            return $Entry.Reason
        }
    }

    $AssignmentPattern = '(?i)\b(?:api[_-]?key|secret|password|passwd|access[_-]?token|auth[_-]?token|client[_-]?secret|private[_-]?key)\b["'']?\s*[:=]\s*["'']?([A-Za-z0-9+/=._-]{12,})["'']?'
    foreach ($Match in [regex]::Matches($Text, $AssignmentPattern)) {
        $Value = $Match.Groups[1].Value
        if (-not (Test-DevKitToolTemplatePlaceholderValue -Value $Value)) {
            return 'secret-like key/value assignment'
        }
    }

    if ($Text -match '(?i)(?<![A-Za-z0-9])[A-Z]:[\\/]') {
        return 'absolute Windows path'
    }
    if ($Text -match '(?<![\\/])\\{2,}[A-Za-z0-9._-]+\\') {
        return 'UNC absolute path'
    }
    if ($Text -match '(?<![\w.])\.\.[\\/]') {
        return "'..' path traversal"
    }
    if ($Text -match '(?m)(?:^|[\s"''`(=:])/(?:[A-Za-z0-9._-]+/)+') {
        return 'absolute POSIX path'
    }
    if ($Text -match '(?m)(?:^|[\s"''`(=:])/(?:home|Users|root|tmp|var|etc|opt|mnt|srv|usr|bin|dev|proc|data)(?:/|[\s"'',;)]|$)') {
        return 'absolute POSIX path'
    }
    if ($Text -match '(?m)(?:^|[\s"''`(=:])~[\\/]') {
        return 'home absolute path'
    }

    $Extension = [System.IO.Path]::GetExtension($Path)
    if ($Extension -ieq '.json') {
        try {
            $Parsed = $Text | ConvertFrom-Json -ErrorAction Stop
        }
        catch {
            return ''
        }
        $JsonViolation = Get-DevKitToolTemplateJsonViolation -Value $Parsed
        if (-not [string]::IsNullOrWhiteSpace($JsonViolation)) {
            return $JsonViolation
        }
    }
    return ''
}

function Assert-DevKitToolTemplateLink {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][System.IO.FileSystemInfo]$Item,
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [Parameter(Mandatory = $true)][string]$Label
    )

    $TargetValue = $Item.Target
    if ($null -eq $TargetValue) {
        throw (New-DevKitExitException -ExitCode 4 -Message "Refusing tool template link '$Label': the link has no target.")
    }
    if ($TargetValue -is [array]) {
        $TargetValue = $TargetValue[0]
    }
    $RawTarget = [string]$TargetValue
    if ([string]::IsNullOrWhiteSpace($RawTarget)) {
        throw (New-DevKitExitException -ExitCode 4 -Message "Refusing tool template link '$Label': the link has no target.")
    }
    $NormalizedRaw = $RawTarget -replace '\\', '/'
    $Resolved = Get-DevKitLinkTarget -Path $Item.FullName
    if ([string]::IsNullOrWhiteSpace([string]$Resolved) -or -not (Test-DevKitPathWithin -ParentPath $ProjectRoot -ChildPath $Resolved)) {
        throw (New-DevKitExitException -ExitCode 4 -Message "Refusing tool template link '$Label': target escapes the project.")
    }

    $ReservedRelatives = @(
        '.devkit/generated',
        '.devkit/engine',
        '.devkit/backups',
        '.devkit/mounts',
        '.devkit/sync',
        '.devkit/reports',
        '.devkit/state.json',
        '.devkit/config.local.json'
    )
    foreach ($ReservedRelative in $ReservedRelatives) {
        $ReservedFull = Get-DevKitNormalizedPath -Path (Join-Path $ProjectRoot ($ReservedRelative -replace '/', [System.IO.Path]::DirectorySeparatorChar))
        if ((Test-DevKitSamePath -FirstPath $ReservedFull -SecondPath $Resolved) -or
            (Test-DevKitPathWithin -ParentPath $ReservedFull -ChildPath $Resolved)) {
            throw (New-DevKitExitException -ExitCode 4 -Message "Refusing tool template link '$Label': target writes into reserved managed path '$ReservedRelative'.")
        }
    }
    if ([System.IO.Path]::IsPathRooted($RawTarget) -or
        $NormalizedRaw -match '^[A-Za-z]:' -or
        $NormalizedRaw.StartsWith('/', [System.StringComparison]::Ordinal)) {
        throw (New-DevKitExitException -ExitCode 4 -Message "Refusing tool template link '$Label': absolute path target '$RawTarget'.")
    }
    $Segments = @($NormalizedRaw -split '/')
    if ($Segments -contains '..') {
        throw (New-DevKitExitException -ExitCode 4 -Message "Refusing tool template link '$Label': '..' traversal target '$RawTarget'.")
    }
}

function Assert-DevKitToolTemplateTree {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$RootPath,
        [Parameter(Mandatory = $true)][string]$ProjectRoot
    )

    $Stack = New-Object System.Collections.Stack
    $Stack.Push($RootPath)
    while ($Stack.Count -gt 0) {
        $Current = [string]$Stack.Pop()
        foreach ($Item in @(Get-ChildItem -LiteralPath $Current -Force | Sort-Object Name)) {
            $Relative = (Get-DevKitRelativePath -RootPath $ProjectRoot -Path $Item.FullName) -replace '\\', '/'
            $IsLink = Test-DevKitIsLink -Item $Item
            if ($IsLink) {
                Assert-DevKitToolTemplateLink -Item $Item -ProjectRoot $ProjectRoot -Label $Relative
                continue
            }
            $SensitiveReason = Get-DevKitPrivateSensitiveReason -Name $Item.Name
            if (-not [string]::IsNullOrWhiteSpace($SensitiveReason)) {
                throw (New-DevKitExitException -ExitCode 4 -Message "Refusing tool template path '$Relative': $SensitiveReason.")
            }
            if ($Item.PSIsContainer) {
                $Stack.Push($Item.FullName)
                continue
            }
            $Text = [System.IO.File]::ReadAllText($Item.FullName)
            $Violation = Get-DevKitToolTemplateTextViolation -Text $Text -Path $Item.FullName
            if (-not [string]::IsNullOrWhiteSpace($Violation)) {
                throw (New-DevKitExitException -ExitCode 4 -Message "Refusing tool template file '$Relative': $Violation.")
            }
        }
    }
}

function Assert-DevKitToolTemplates {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [Parameter(Mandatory = $true)][object[]]$Tools
    )

    $TemplatesRoot = Join-Path $ProjectRoot '.devkit/profile/tool-templates'
    if (-not (Test-Path -LiteralPath $TemplatesRoot)) {
        return
    }
    $RootItem = Get-Item -LiteralPath $TemplatesRoot -Force -ErrorAction Stop
    if (Test-DevKitIsLink -Item $RootItem) {
        Assert-DevKitToolTemplateLink -Item $RootItem -ProjectRoot $ProjectRoot -Label '.devkit/profile/tool-templates'
    }
    if (-not $RootItem.PSIsContainer) {
        throw (New-DevKitExitException -ExitCode 4 -Message "Refusing tool templates path '.devkit/profile/tool-templates': expected a directory.")
    }

    $Known = @{}
    $SkillDirectories = @{}
    foreach ($Tool in @($Tools)) {
        $Known[[string]$Tool.id] = $true
        $SkillDirectories[[string]$Tool.id] = [string]$Tool.skillDirectory
    }
    foreach ($Item in @(Get-ChildItem -LiteralPath $TemplatesRoot -Force | Sort-Object Name)) {
        if (-not $Known.ContainsKey($Item.Name)) {
            throw (New-DevKitExitException -ExitCode 4 -Message "Refusing tool template for unknown tool id '$($Item.Name)'. Use a registered tool id under .devkit/profile/tool-templates/.")
        }
        $Relative = (Get-DevKitRelativePath -RootPath $ProjectRoot -Path $Item.FullName) -replace '\\', '/'
        if (Test-DevKitIsLink -Item $Item) {
            Assert-DevKitToolTemplateLink -Item $Item -ProjectRoot $ProjectRoot -Label $Relative
        }
        if (-not $Item.PSIsContainer) {
            throw (New-DevKitExitException -ExitCode 4 -Message "Refusing tool template '$Relative': template root must be a directory.")
        }
        $SkillDirectory = [string]$SkillDirectories[$Item.Name]
        if (-not [string]::IsNullOrWhiteSpace($SkillDirectory)) {
            foreach ($Child in @(Get-ChildItem -LiteralPath $Item.FullName -Force | Sort-Object Name)) {
                if ($Child.Name -ieq $SkillDirectory) {
                    $ChildRelative = (Get-DevKitRelativePath -RootPath $ProjectRoot -Path $Child.FullName) -replace '\\', '/'
                    throw (New-DevKitExitException -ExitCode 4 -Message "Refusing tool template path '$ChildRelative': shared skills belong in '.devkit/profile/skills'. Tool templates cannot define skills.")
                }
            }
        }
        Assert-DevKitToolTemplateTree -RootPath $Item.FullName -ProjectRoot $ProjectRoot
    }
}

function Get-DevKitResolvedTools {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [Parameter(Mandatory = $true)][string]$EngineRoot,
        [Parameter(Mandatory = $true)]$Config,
        $Registry
    )

    if ($null -eq $Registry) {
        $Registry = Read-DevKitToolRegistry -EngineRoot $EngineRoot
    }
    $ConfigTools = Get-DevKitTools -Config $Config
    $Known = @{}
    foreach ($Tool in @($Registry.tools)) {
        $Known[[string]$Tool.id] = $true
    }
    if ($null -ne $ConfigTools) {
        foreach ($Property in @($ConfigTools.PSObject.Properties)) {
            if ($Property.Value -isnot [bool]) {
                throw "Config tools.$($Property.Name) must be boolean."
            }
            if (-not $Known.ContainsKey([string]$Property.Name) -and [bool]$Property.Value) {
                throw "Config enables unknown tool id '$($Property.Name)'. Add it to templates/tools.json or disable it."
            }
        }
    }
    Assert-DevKitToolTemplates -ProjectRoot $ProjectRoot -Tools @($Registry.tools)

    $Resolved = @()
    foreach ($Tool in @($Registry.tools)) {
        $Enabled = [bool]$Tool.defaultEnabled
        $Property = $null
        if ($null -ne $ConfigTools) {
            $Property = $ConfigTools.PSObject.Properties[[string]$Tool.id]
        }
        if ($null -ne $Property) {
            $Enabled = [bool]$Property.Value
        }

        $GeneratedRoot = Join-Path (Get-DevKitGeneratedRoot -ProjectRoot $ProjectRoot) ($Tool.generatedRoot -replace '/', [System.IO.Path]::DirectorySeparatorChar)
        $ConfigTemplatePath = Join-Path $EngineRoot ('templates/' + $Tool.configTemplate)
        $ConfigTargetPath = Join-Path $GeneratedRoot ($Tool.configTarget -replace '/', [System.IO.Path]::DirectorySeparatorChar)
        $Resolved += [pscustomobject]@{
            id                 = [string]$Tool.id
            rootLink           = [string]$Tool.rootLink
            generatedRoot      = [string]$Tool.generatedRoot
            configTemplate     = [string]$Tool.configTemplate
            configTarget       = [string]$Tool.configTarget
            configAdapter      = [string]$Tool.configAdapter
            agentDefinition    = [string]$Tool.agentDefinition
            agentDirectory     = [string]$Tool.agentDirectory
            skillDirectory     = [string]$Tool.skillDirectory
            defaultEnabled     = [bool]$Tool.defaultEnabled
            Enabled            = $Enabled
            RootPath           = Join-Path $ProjectRoot $Tool.rootLink
            GeneratedPath      = $GeneratedRoot
            ConfigTemplatePath = $ConfigTemplatePath
            ConfigTargetPath   = $ConfigTargetPath
            OverlayPath        = Join-Path $ProjectRoot ('.devkit/profile/tools/' + [string]$Tool.id)
            TemplatePath       = Join-Path $ProjectRoot ('.devkit/profile/tool-templates/' + [string]$Tool.id)
        }
    }
    return @($Resolved)
}

function Get-DevKitRealToolRootTools {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][object[]]$Tools
    )

    $Real = @()
    foreach ($Tool in @($Tools | Where-Object { $_.Enabled })) {
        $Item = Get-Item -LiteralPath $Tool.RootPath -Force -ErrorAction SilentlyContinue
        if ($null -ne $Item -and $Item.PSIsContainer -and -not (Test-DevKitIsLink -Item $Item)) {
            $Real += $Tool
        }
    }
    return @($Real)
}

function Get-DevKitGeneratedToolRegistryModel {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][object[]]$Tools
    )

    $Entries = @()
    foreach ($Tool in @($Tools | Where-Object { $_.Enabled })) {
        $GeneratedRelative = '.devkit/generated/' + ([string]$Tool.generatedRoot)
        $Entries += [pscustomobject][ordered]@{
            id              = [string]$Tool.id
            rootLink        = [string]$Tool.rootLink
            generatedRoot   = $GeneratedRelative
            configPath      = $GeneratedRelative + '/' + [string]$Tool.configTarget
            agentDefinition = [string]$Tool.agentDefinition
            agentDirectory  = [string]$Tool.agentDirectory
            skillDirectory  = [string]$Tool.skillDirectory
            skillsRoot      = '.devkit/generated/skills'
        }
    }
    return [pscustomobject][ordered]@{
        schema = 1
        tools  = @($Entries)
    }
}

function New-DevKitGeneratedToolRegistry {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [Parameter(Mandatory = $true)][object[]]$Tools
    )

    $Model = Get-DevKitGeneratedToolRegistryModel -Tools $Tools
    $Path = Join-Path (Get-DevKitGeneratedRoot -ProjectRoot $ProjectRoot) 'tools.json'
    Write-DevKitConfig -Config $Model -Path $Path
    return $Path
}

function Get-DevKitCanonicalSkillSources {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [object[]]$Tools = @()
    )

    $Sources = @{}
    $Order = @()
    $InstalledRoot = Join-Path $ProjectRoot '.devkit/skills'
    if (Test-Path -LiteralPath $InstalledRoot -PathType Container) {
        foreach ($Item in @(Get-ChildItem -LiteralPath $InstalledRoot -Directory -Force |
                Where-Object { -not $_.Name.StartsWith('.', [System.StringComparison]::Ordinal) } |
                Sort-Object Name)) {
            if (-not $Sources.ContainsKey($Item.Name)) {
                $Order += $Item.Name
            }
            $Sources[$Item.Name] = $Item.FullName
        }
    }

    $ProfileRoot = Join-Path $ProjectRoot '.devkit/profile/skills'
    if (Test-Path -LiteralPath $ProfileRoot -PathType Container) {
        foreach ($Item in @(Get-ChildItem -LiteralPath $ProfileRoot -Directory | Sort-Object Name)) {
            if (-not $Sources.ContainsKey($Item.Name)) {
                $Order += $Item.Name
            }
            $Sources[$Item.Name] = $Item.FullName
        }
    }

    foreach ($Tool in @($Tools | Where-Object { $_.Enabled })) {
        $OverlaySkills = Join-Path $Tool.OverlayPath 'skills'
        if (-not (Test-Path -LiteralPath $OverlaySkills -PathType Container)) {
            continue
        }
        foreach ($Item in @(Get-ChildItem -LiteralPath $OverlaySkills -Directory -Force | Sort-Object Name)) {
            if ($Sources.ContainsKey($Item.Name)) {
                $ExistingPath = $Sources[$Item.Name]
                if ((Get-DevKitDirectoryContentHash -Path $ExistingPath) -ne (Get-DevKitDirectoryContentHash -Path $Item.FullName)) {
                    throw "Tool overlay skill '$($Item.Name)' from '$($Item.FullName)' conflicts with '$ExistingPath'. Use identical content or remove one source."
                }
                continue
            }
            $Order += $Item.Name
            $Sources[$Item.Name] = $Item.FullName
        }
    }

    $Result = @()
    foreach ($Id in $Order) {
        $Result += [pscustomobject]@{
            Id         = $Id
            SourcePath = $Sources[$Id]
        }
    }
    return @($Result)
}

function New-DevKitGeneratedSharedSkills {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [object[]]$Tools = @()
    )

    $SkillSources = @(Get-DevKitCanonicalSkillSources -ProjectRoot $ProjectRoot -Tools $Tools)
    $TargetRoot = Join-Path (Get-DevKitGeneratedRoot -ProjectRoot $ProjectRoot) 'skills'
    Clear-DevKitGeneratedDirectory -Path $TargetRoot
    foreach ($Skill in $SkillSources) {
        Set-DevKitLink `
            -LinkPath (Join-Path $TargetRoot $Skill.Id) `
            -TargetPath $Skill.SourcePath `
            -Kind Directory `
            -AllowCopy `
            -Force | Out-Null
    }
    return $TargetRoot
}

function Get-DevKitToolAgentSources {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [Parameter(Mandatory = $true)]$Tool
    )

    $Sources = @{}
    $Order = @()
    $GeneratedAgents = Get-DevKitGeneratedAgentsRoot -ProjectRoot $ProjectRoot
    foreach ($AgentDirectory in @(Get-ChildItem -LiteralPath $GeneratedAgents -Directory | Sort-Object Name)) {
        $DefinitionPath = Join-Path $AgentDirectory.FullName $Tool.agentDefinition
        if (-not (Test-Path -LiteralPath $DefinitionPath -PathType Leaf)) {
            throw "Tool '$($Tool.id)' definition '$($Tool.agentDefinition)' is missing for agent '$($AgentDirectory.Name)'."
        }
        $Name = $AgentDirectory.Name + '.md'
        $Order += $Name
        $Sources[$Name] = $DefinitionPath
    }

    if ($Tool.id -eq 'opencode') {
        $NeutralAgents = Join-Path $ProjectRoot '.devkit/profile/agents'
        if (Test-Path -LiteralPath $NeutralAgents -PathType Container) {
            foreach ($File in @(Get-ChildItem -LiteralPath $NeutralAgents -File -Filter '*.md' | Sort-Object Name)) {
                if (-not $Sources.ContainsKey($File.Name)) {
                    $Order += $File.Name
                }
                $Sources[$File.Name] = $File.FullName
            }
        }
    }

    $TemplateAgents = Join-Path $Tool.TemplatePath $Tool.agentDirectory
    if (Test-Path -LiteralPath $TemplateAgents -PathType Container) {
        foreach ($File in @(Get-ChildItem -LiteralPath $TemplateAgents -File -Filter '*.md' | Sort-Object Name)) {
            if ($Sources.ContainsKey($File.Name)) {
                if ((Get-DevKitFileHash -Path $Sources[$File.Name]) -ne (Get-DevKitFileHash -Path $File.FullName)) {
                    throw (New-DevKitExitException -ExitCode 4 -Message "Tool template agent '$($File.BaseName)' from '$($File.FullName)' conflicts with '$($Sources[$File.Name])'. Use identical content or remove one source.")
                }
                continue
            }
            $Order += $File.Name
            $Sources[$File.Name] = $File.FullName
        }
    }

    $OverlayAgents = Join-Path $Tool.OverlayPath $Tool.agentDirectory
    if (Test-Path -LiteralPath $OverlayAgents -PathType Container) {
        foreach ($File in @(Get-ChildItem -LiteralPath $OverlayAgents -File -Filter '*.md' | Sort-Object Name)) {
            if ($Sources.ContainsKey($File.Name)) {
                if ((Get-DevKitFileHash -Path $Sources[$File.Name]) -ne (Get-DevKitFileHash -Path $File.FullName)) {
                    throw (New-DevKitExitException -ExitCode 4 -Message "Tool overlay agent '$($File.BaseName)' from '$($File.FullName)' conflicts with '$($Sources[$File.Name])'. Use identical content or remove one source.")
                }
                continue
            }
            $Order += $File.Name
            $Sources[$File.Name] = $File.FullName
        }
    }

    $Result = @()
    foreach ($Name in $Order) {
        $Result += [pscustomobject]@{
            Name       = $Name
            SourcePath = $Sources[$Name]
        }
    }
    return @($Result)
}

function Get-DevKitToolConfigSource {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Tool
    )

    $OverlayConfig = Get-DevKitToolOverlayConfigPath -Tool $Tool
    if (Test-Path -LiteralPath $OverlayConfig -PathType Leaf) {
        return $OverlayConfig
    }
    $TemplateConfig = Get-DevKitToolTemplateConfigPath -Tool $Tool
    if (-not [string]::IsNullOrWhiteSpace($TemplateConfig) -and (Test-Path -LiteralPath $TemplateConfig -PathType Leaf)) {
        return $TemplateConfig
    }
    return Get-DevKitNormalizedPath -Path $Tool.ConfigTemplatePath
}

function Get-DevKitOpenCodeConfig {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Tool,
        [Parameter(Mandatory = $true)][string]$WorkspaceRoot,
        [Parameter(Mandatory = $true)]$Config
    )

    $Base = [System.IO.File]::ReadAllText($Tool.ConfigTemplatePath) | ConvertFrom-Json
    $EnginePermissionValue = Get-DevKitProperty -Object $Base -Name 'permissions' -Default @()
    $EnginePermissions = @()
    if ($null -ne $EnginePermissionValue) {
        $EnginePermissions = @($EnginePermissionValue | Where-Object { $null -ne $_ })
    }
    $Permissions = $EnginePermissions

    $LayerPaths = @()
    $TemplateConfig = Get-DevKitToolTemplateConfigPath -Tool $Tool
    if (-not [string]::IsNullOrWhiteSpace($TemplateConfig) -and (Test-Path -LiteralPath $TemplateConfig -PathType Leaf)) {
        $LayerPaths += $TemplateConfig
    }
    $OverlayConfig = Get-DevKitToolOverlayConfigPath -Tool $Tool
    if (Test-Path -LiteralPath $OverlayConfig -PathType Leaf) {
        $LayerPaths += $OverlayConfig
    }
    foreach ($LayerPath in $LayerPaths) {
        $Layer = [System.IO.File]::ReadAllText($LayerPath) | ConvertFrom-Json
        foreach ($Property in @($Layer.PSObject.Properties)) {
            if ($Property.Name -eq 'permissions') {
                continue
            }
            if ($null -ne $Base.PSObject.Properties[$Property.Name]) {
                $Base.($Property.Name) = $Property.Value
            }
            else {
                $Base | Add-Member -NotePropertyName $Property.Name -NotePropertyValue $Property.Value
            }
        }
        if ($null -ne $Layer.PSObject.Properties['permissions']) {
            $LayerPermissions = Get-DevKitProperty -Object $Layer -Name 'permissions' -Default @()
            $Permissions = @()
            if ($null -ne $LayerPermissions) {
                $Permissions = @($LayerPermissions | Where-Object { $null -ne $_ })
            }
        }
    }

    $Merged = @()
    $Seen = @{}
    $RawPermissions = @(@($Permissions) + @($EnginePermissions) + @(Get-DevKitPrivatePermissionRules -WorkspaceRoot $WorkspaceRoot -Config $Config))
    $AllPermissions = @($RawPermissions | Where-Object { $null -ne $_ })
    foreach ($Rule in $AllPermissions) {
        $Key = ([string](Get-DevKitProperty -Object $Rule -Name 'action' -Default '')) + "`0" +
            ([string](Get-DevKitProperty -Object $Rule -Name 'resource' -Default '')) + "`0" +
            ([string](Get-DevKitProperty -Object $Rule -Name 'effect' -Default ''))
        if (-not $Seen.ContainsKey($Key)) {
            $Seen[$Key] = $true
            $Merged += $Rule
        }
    }
    $Base.permissions = $Merged
    $Base.default_agent = 'project-devkit'
    return $Base
}

function Get-DevKitToolOverlayEntries {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Tool
    )

    if (-not (Test-Path -LiteralPath $Tool.OverlayPath -PathType Container)) {
        return @()
    }
    $Reserved = @($Tool.agentDirectory, $Tool.skillDirectory)
    $ConfigFirstSegment = ([string]$Tool.configTarget -split '/')[0]
    $Reserved += $ConfigFirstSegment
    $Entries = @()
    foreach ($Item in @(Get-ChildItem -LiteralPath $Tool.OverlayPath -Force | Sort-Object Name)) {
        if ($Item.Name -in $Reserved) {
            continue
        }
        $Entries += [pscustomobject]@{
            Name       = $Item.Name
            SourcePath = $Item.FullName
            Kind       = if ($Item.PSIsContainer) { 'Directory' } else { 'File' }
        }
    }
    return @($Entries)
}

function Get-DevKitToolTemplateEntries {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Tool
    )

    if (-not (Test-Path -LiteralPath $Tool.TemplatePath -PathType Container)) {
        return @()
    }
    $Reserved = @($Tool.agentDirectory, $Tool.skillDirectory)
    $ConfigFirstSegment = ([string]$Tool.configTarget -split '/')[0]
    $Reserved += $ConfigFirstSegment
    $Entries = @()
    foreach ($Item in @(Get-ChildItem -LiteralPath $Tool.TemplatePath -Force | Sort-Object Name)) {
        if ($Item.Name -in $Reserved) {
            continue
        }
        $Entries += [pscustomobject]@{
            Name       = $Item.Name
            SourcePath = $Item.FullName
            Kind       = if ($Item.PSIsContainer) { 'Directory' } else { 'File' }
        }
    }
    return @($Entries)
}

function Get-DevKitToolEntryContentHash {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][object]$Entry
    )

    if ($Entry.Kind -eq 'Directory') {
        return Get-DevKitDirectoryContentHash -Path $Entry.SourcePath
    }
    return Get-DevKitFileHash -Path $Entry.SourcePath
}

function Get-DevKitToolEntries {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Tool
    )

    $Merged = @()
    $ByName = @{}
    foreach ($Entry in @(Get-DevKitToolTemplateEntries -Tool $Tool)) {
        $Merged += $Entry
        $ByName[$Entry.Name] = $Entry
    }
    foreach ($Entry in @(Get-DevKitToolOverlayEntries -Tool $Tool)) {
        if ($ByName.ContainsKey($Entry.Name)) {
            $Existing = $ByName[$Entry.Name]
            $Same = ([string]$Existing.Kind -eq [string]$Entry.Kind) -and
                ((Get-DevKitToolEntryContentHash -Entry $Existing) -eq (Get-DevKitToolEntryContentHash -Entry $Entry))
            if (-not $Same) {
                throw (New-DevKitExitException -ExitCode 4 -Message "Tool overlay entry '$($Entry.Name)' from '$($Entry.SourcePath)' conflicts with tracked template entry '$($Existing.SourcePath)'. Use identical content or remove one source.")
            }
            continue
        }
        $Merged += $Entry
        $ByName[$Entry.Name] = $Entry
    }
    return @($Merged)
}

function Add-DevKitToolEntries {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Tool,
        [object[]]$Entries = @()
    )

    foreach ($Entry in @($Entries)) {
        $TargetPath = Join-Path $Tool.GeneratedPath $Entry.Name
        if (Test-Path -LiteralPath $TargetPath) {
            throw "Tool entry '$($Entry.Name)' collides with a DevKit-managed entry in '$($Tool.GeneratedPath)'."
        }
        Set-DevKitLink -LinkPath $TargetPath -TargetPath $Entry.SourcePath -Kind $Entry.Kind -AllowCopy -Force | Out-Null
    }
}

function Add-DevKitToolOverlayEntries {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Tool
    )

    $Entries = @(Get-DevKitToolEntries -Tool $Tool)
    Add-DevKitToolEntries -Tool $Tool -Entries $Entries
}

function New-DevKitGeneratedToolConfig {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Tool,
        [Parameter(Mandatory = $true)][string]$WorkspaceRoot,
        [Parameter(Mandatory = $true)]$Config
    )

    $Parent = Split-Path -Parent $Tool.ConfigTargetPath
    if (-not (Test-Path -LiteralPath $Parent -PathType Container)) {
        New-Item -ItemType Directory -Path $Parent -Force | Out-Null
    }

    switch ($Tool.configAdapter) {
        'opencode' {
            $Base = Get-DevKitOpenCodeConfig -Tool $Tool -WorkspaceRoot $WorkspaceRoot -Config $Config
            $ConfigJson = $Base | ConvertTo-Json -Depth 20
            Write-DevKitTextFile -Path $Tool.ConfigTargetPath -Content ($ConfigJson + [Environment]::NewLine)
        }
        'copy' {
            Copy-Item -LiteralPath (Get-DevKitToolConfigSource -Tool $Tool) -Destination $Tool.ConfigTargetPath -Force
        }
        default {
            throw "Unknown config adapter '$($Tool.configAdapter)' for tool '$($Tool.id)'."
        }
    }
}

function New-DevKitGeneratedToolFolder {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Tool,
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [Parameter(Mandatory = $true)][string]$WorkspaceRoot,
        [Parameter(Mandatory = $true)]$Config
    )

    $AgentSources = @(Get-DevKitToolAgentSources -ProjectRoot $ProjectRoot -Tool $Tool)
    $ArbitraryEntries = @(Get-DevKitToolEntries -Tool $Tool)
    if ($Tool.configAdapter -eq 'opencode') {
        $null = Get-DevKitOpenCodeConfig -Tool $Tool -WorkspaceRoot $WorkspaceRoot -Config $Config
    }
    else {
        $ConfigSource = Get-DevKitToolConfigSource -Tool $Tool
        if (-not (Test-Path -LiteralPath $ConfigSource -PathType Leaf)) {
            throw "Tool '$($Tool.id)' config source is missing: '$ConfigSource'."
        }
    }
    Clear-DevKitGeneratedDirectory -Path $Tool.GeneratedPath
    New-DevKitGeneratedToolConfig -Tool $Tool -WorkspaceRoot $WorkspaceRoot -Config $Config

    $AgentsTarget = Join-Path $Tool.GeneratedPath $Tool.agentDirectory
    New-Item -ItemType Directory -Path $AgentsTarget -Force | Out-Null
    foreach ($Agent in $AgentSources) {
        Set-DevKitLink `
            -LinkPath (Join-Path $AgentsTarget $Agent.Name) `
            -TargetPath $Agent.SourcePath `
            -Kind File `
            -AllowCopy `
            -Force | Out-Null
    }

    $OverlayAgents = Join-Path $Tool.OverlayPath $Tool.agentDirectory
    if (Test-Path -LiteralPath $OverlayAgents -PathType Container) {
        foreach ($Directory in @(Get-ChildItem -LiteralPath $OverlayAgents -Directory -Force | Sort-Object Name)) {
            Write-Host "Preserving nested overlay agents without linking them: $($Directory.FullName)" -ForegroundColor Yellow
        }
    }
    $TemplateAgents = Join-Path $Tool.TemplatePath $Tool.agentDirectory
    if (Test-Path -LiteralPath $TemplateAgents -PathType Container) {
        foreach ($Directory in @(Get-ChildItem -LiteralPath $TemplateAgents -Directory -Force | Sort-Object Name)) {
            Write-Host "Preserving nested template agents without linking them: $($Directory.FullName)" -ForegroundColor Yellow
        }
    }
    Add-DevKitToolEntries -Tool $Tool -Entries $ArbitraryEntries

    $SharedSkills = Join-Path (Get-DevKitGeneratedRoot -ProjectRoot $ProjectRoot) 'skills'
    Set-DevKitLink `
        -LinkPath (Join-Path $Tool.GeneratedPath $Tool.skillDirectory) `
        -TargetPath $SharedSkills `
        -Kind Directory `
        -AllowCopy `
        -Force | Out-Null

    return $Tool
}

function New-DevKitGeneratedTools {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [Parameter(Mandatory = $true)][string]$WorkspaceRoot,
        [Parameter(Mandatory = $true)]$Config,
        [Parameter(Mandatory = $true)][object[]]$Tools
    )

    $Generated = @()
    foreach ($Tool in @($Tools | Where-Object { $_.Enabled })) {
        $Generated += New-DevKitGeneratedToolFolder `
            -Tool $Tool `
            -ProjectRoot $ProjectRoot `
            -WorkspaceRoot $WorkspaceRoot `
            -Config $Config
    }
    return @($Generated)
}

function Set-DevKitGeneratedToolRoot {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Tool,
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [switch]$Force
    )

    $Item = Get-Item -LiteralPath $Tool.RootPath -Force -ErrorAction SilentlyContinue
    if ($null -ne $Item -and $Item.PSIsContainer -and -not (Test-DevKitIsLink -Item $Item)) {
        throw (New-DevKitExitException -ExitCode 4 -Message "Real tool directory '$($Tool.RootPath)' requires migration into '.devkit/profile/tools/$($Tool.id)'. The directory was not changed.")
    }

    $RootForce = [bool]$Force
    if ($null -ne $Item -and (Test-DevKitIsLink -Item $Item)) {
        $ExistingTarget = Get-DevKitLinkTarget -Path $Tool.RootPath
        $GeneratedRoot = Get-DevKitGeneratedRoot -ProjectRoot $ProjectRoot
        if ($ExistingTarget -and (Test-DevKitPathWithin -ParentPath $GeneratedRoot -ChildPath $ExistingTarget)) {
            $RootForce = $true
        }
    }
    return Set-DevKitLink -LinkPath $Tool.RootPath -TargetPath $Tool.GeneratedPath -Kind Directory -Force:$RootForce
}

function Remove-DevKitStaleToolLayout {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [Parameter(Mandatory = $true)][object[]]$Tools
    )

    $GeneratedRoot = Get-DevKitGeneratedRoot -ProjectRoot $ProjectRoot
    $ToolsRoot = Join-Path $GeneratedRoot 'tools'
    $Expected = @{}
    foreach ($Tool in @($Tools | Where-Object { $_.Enabled })) {
        $Expected[[string]$Tool.id] = $true
    }
    if (Test-Path -LiteralPath $ToolsRoot -PathType Container) {
        foreach ($Item in @(Get-ChildItem -LiteralPath $ToolsRoot -Force)) {
            if (-not $Expected.ContainsKey($Item.Name)) {
                Remove-DevKitPath -Path $Item.FullName
            }
        }
    }

    foreach ($LegacyName in @('opencode', 'openclaude')) {
        $LegacyPath = Join-Path $GeneratedRoot $LegacyName
        if (Test-Path -LiteralPath $LegacyPath) {
            Remove-DevKitPath -Path $LegacyPath
        }
    }

    foreach ($Tool in @($Tools | Where-Object { -not $_.Enabled })) {
        $Item = Get-Item -LiteralPath $Tool.RootPath -Force -ErrorAction SilentlyContinue
        if ($null -eq $Item) {
            continue
        }
        if (Test-DevKitIsLink -Item $Item) {
            $Target = Get-DevKitLinkTarget -Path $Tool.RootPath
            if ($Target -and (Test-DevKitPathWithin -ParentPath $GeneratedRoot -ChildPath $Target)) {
                Assert-DevKitPathNotTracked -Path $Tool.RootPath
                Remove-DevKitLinkPath -Path $Tool.RootPath
                continue
            }
        }
        Write-Host "Leaving disabled tool root untouched: $($Tool.RootPath)" -ForegroundColor Yellow
    }
}
