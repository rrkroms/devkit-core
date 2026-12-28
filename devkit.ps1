[CmdletBinding()]
param(
    [Parameter(Position = 0)]
    [ValidateSet('init', 'setup', 'validate', 'doctor', 'git', 'private', 'inventory', 'sync', 'skills', 'update', 'report', 'version', 'help')]
    [string]$Command = 'help',

    [Parameter(Position = 1)]
    [ValidateSet('list', 'add', 'remove', 'status')]
    [string]$SkillAction = 'list',

    [Parameter(Position = 2)]
    [string]$SkillId,

    [string]$Path = (Get-Location).Path,

    [string]$Config,

    [switch]$Force,

    [ValidateSet('system', 'portable')]
    [string]$EngineMode,

    [ValidateSet('plain', 'multi-repo', 'superproject', 'mixed')]
    [string]$WorkspaceKind,

    [string[]]$PrivateData,

    [string]$ProjectId,

    [string]$ProjectName,

    [switch]$NoOpenCode,

    [switch]$OpenClaude,

    [switch]$DryRun,

    [switch]$SkipValidate,

    [switch]$NoToolMigration,

    [string]$GitArgumentsJson,

    [switch]$Approve,

    [ValidateSet('collect', 'verify', 'prune', 'restore', 'list')]
    [string]$PrivateAction = 'list',

    [ValidateSet('scan', 'list', 'status', 'verify', 'register')]
    [string]$InventoryAction = 'status',

    [string]$InventoryPath,

    [ValidateSet('devkit-tracked', 'devkit-ignored', 'product-excluded', 'external-link', 'devkit-git', 'local-only')]
    [string]$InventoryTracking = 'devkit-ignored',

    [ValidateSet('status', 'adopt', 'reset', 'uncommit', 'commit', 'branch', 'merge', 'cherry-pick', 'fetch', 'pull', 'push', 'rebase')]
    [string]$SyncAction = 'status',

    [AllowEmptyString()][ValidateSet('product', 'devkit', 'workspace')]
    [string]$Scope = '',

    [string]$To = '',

    [AllowEmptyString()]
    [string]$Message = '',

    [AllowEmptyString()][ValidateSet('', 'create', 'switch')]
    [string]$BranchAction = '',

    [AllowEmptyString()]
    [string]$Name = '',

    [AllowEmptyString()]
    [string]$From = '',

    [AllowEmptyString()]
    [string]$ProductCommit = '',

    [AllowEmptyString()]
    [string]$DevkitCommit = '',

    [AllowEmptyCollection()]
    [string[]]$ChildCommit = @(),

    [AllowEmptyString()]
    [string]$Remote = '',

    [AllowEmptyString()]
    [string]$Branch = '',

    [AllowEmptyString()]
    [string]$ProductRemote = '',

    [AllowEmptyString()]
    [string]$DevkitRemote = '',

    [AllowEmptyCollection()]
    [string[]]$ChildRemote = @(),

    [AllowEmptyString()]
    [string]$RebaseOnto = '',

    [switch]$ConfirmHistoryRewrite,

    [switch]$PreserveLocal,

    [string]$PrivateSource,

    [string]$PrivateDestination,

    [string]$PrivateId,

    [switch]$PrivateAll,

    [string]$CoreRepository,

    [string]$ReportRemote,

    [ValidateSet('write', 'send', 'list')]
    [string]$ReportAction = 'write',

    [string]$ReportPath,

    [ValidateSet('local', 'remote')]
    [string]$SendTarget = 'local',

    [ValidateSet('agent-failure', 'capability-gap', 'setup-failure', 'validation-failure', 'test-failure', 'other')]
    [string]$ReportKind = 'agent-failure',

    [string]$ReportCommand,

    [int]$ReportExitCode = 0,

    [string]$ReportReasonCode,

    [string[]]$ReportCounts = @()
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
    Write-Host '  devkit init     -Path <project> [options]'
    Write-Host '  devkit setup    -Path <project> [options]'
    Write-Host '  devkit validate -Path <project>'
    Write-Host '  devkit doctor   [-Path <project>]'
    Write-Host '  devkit git      -Path <project> [-GitArgumentsJson ''["status"]''] [-Approve]'
    Write-Host '  devkit private  -Path <project> -PrivateAction <action> [options]'
    Write-Host '  devkit inventory -Path <project> [-InventoryAction scan|list|status|verify|register] [-InventoryPath <path> [-InventoryTracking <class>]]'
    Write-Host '  devkit sync     -Path <project> [-SyncAction status|adopt|reset|uncommit|commit|branch|merge|cherry-pick|fetch|pull|push] [options]'
    Write-Host '  devkit skills   -Path <project> [-SkillAction list|add|remove|status] [-SkillId <id>]'
    Write-Host '  devkit update   -Path <project> [-Force]'
    Write-Host '  devkit report   -Path <project> [-ReportAction write|send|list] [options]'
    Write-Host '  devkit version'
    Write-Host ''
    Write-Host 'If devkit is not on PATH, run the same arguments with the runtime'
    Write-Host 'devkit.ps1, or with <project>\.devkit\engine\devkit.ps1 for a'
    Write-Host 'portable project.'
    Write-Host ''
    Write-Host 'Init options:'
    Write-Host '  -ProjectId <id>            Lowercase kebab-case project id'
    Write-Host '  -ProjectName <name>        Display name'
    Write-Host '  -WorkspaceKind <kind>      plain | multi-repo | superproject | mixed'
    Write-Host '  -EngineMode <mode>         system (default) | portable'
    Write-Host '  -PrivateData <list>        docs,datasets,secrets,none (comma separated)'
    Write-Host '  -NoOpenCode                Do not generate OpenCode config'
    Write-Host '  -OpenClaude                Generate OpenClaude config'
    Write-Host '  -CoreRepository <path>     Override the recorded devkit-core checkout'
    Write-Host '  -ReportRemote <url>        Record the devkit-core issue URL'
    Write-Host ''
    Write-Host 'Setup options:'
    Write-Host '  -Force                     Replace existing non-link paths after backup'
    Write-Host '  -DryRun                    Print the plan without changing files'
    Write-Host '  -SkipValidate              Do not run validation after setup'
    Write-Host '  -NoToolMigration           Skip real tool-folder migration without refusing'
    Write-Host ''
    Write-Host 'Git gateway:'
    Write-Host '  -GitArgumentsJson <json>   JSON array of Git arguments, for example ''["status"]'''
    Write-Host '  -Approve                   Approve one scoped Git write for this invocation'
    Write-Host '  The runtime and a portable engine also ship devkit-git.ps1 (not on PATH):'
    Write-Host '    <runtime>\devkit-git.ps1 --devkit-project . status'
    Write-Host '    <project>\.devkit\engine\devkit-git.ps1 --devkit-project . --devkit-approve commit -m "message"'
    Write-Host ''
    Write-Host 'Private data:'
    Write-Host '  -PrivateAction <action>    collect | verify | prune | restore | list'
    Write-Host '  -PrivateSource <path>      Source file or directory inside the project'
    Write-Host '  -PrivateDestination <path> Relative destination under .devkit/private'
    Write-Host '  -PrivateId <id>            Manifest entry id'
    Write-Host '  -PrivateAll                Select every collected entry'
    Write-Host '  -Approve                   Approve the copy commit, prune or restore'
    Write-Host ''
    Write-Host 'Inventory:'
    Write-Host '  -InventoryAction <action>  status (default) | scan | list | verify | register'
    Write-Host '  -InventoryPath <path>      Project-relative file or directory to register'
    Write-Host '  -InventoryTracking <class> devkit-tracked | devkit-ignored | product-excluded |'
    Write-Host '                             external-link | devkit-git | local-only'
    Write-Host '  scan updates .devkit/private/manifest.json; it does not commit.'
    Write-Host ''
    Write-Host 'Workspace sync:'
    Write-Host '  -SyncAction <action>       status (default) | adopt | reset | uncommit | commit | branch | merge | cherry-pick | fetch | pull | push | rebase'
    Write-Host '  -Scope <scope>             product | devkit | workspace (required for reset/uncommit/branch/merge/cherry-pick/fetch/pull/push/rebase)'
    Write-Host '  -To <commit>               Full 40-character commit id or workspace checkpoint id'
    Write-Host '  -Message <message>         Required non-empty commit message for commit (never stored)'
    Write-Host '  -BranchAction <action>     create | switch (required for branch)'
    Write-Host '  -Name <branch>             Local branch name for branch (check-ref-format valid)'
    Write-Host '  -From <commit>             Full 40-character local source commit for branch create'
    Write-Host '  -ProductCommit <commit>    Full 40-character local source commit for product/workspace merge or cherry-pick'
    Write-Host '  -DevkitCommit <commit>     Full 40-character local source commit for devkit/workspace merge or cherry-pick'
    Write-Host '  -ChildCommit <id>=<commit> Affected child source commit for workspace merge or cherry-pick (comma separated allowed)'
    Write-Host '  -Remote <name>             Explicit remote for fetch/pull/push scope product or devkit (no default)'
    Write-Host '  -Branch <branch>           Remote branch for pull/push; must match each affected checked-out branch'
    Write-Host '  -ProductRemote <name>      Product remote for workspace fetch/pull/push'
    Write-Host '  -DevkitRemote <name>       Private remote for workspace fetch/pull/push'
    Write-Host '  -ChildRemote <id>=<name>   Child remote map for workspace fetch/pull/push (comma separated allowed)'
    Write-Host '  -RebaseOnto <commit-or-branch> New base for rebase, resolved in each affected repository'
    Write-Host '  -ConfirmHistoryRewrite     Required with -Approve for rebase; existing commit ids change'
    Write-Host '  -PreserveLocal             Snapshot local overlays, config, audit and mount links'
    Write-Host '  -Approve                   Write a checkpoint or approve reset/uncommit/commit/branch/merge/cherry-pick/fetch/pull/push/rebase after review'
    Write-Host '  Commit selects staged changes only, uses the shared message and moves no pin.'
    Write-Host '  Reset runs setup and validation; uncommit leaves staged changes. No remote or pin moves.'
    Write-Host '  Branch creates or switches local branches without hooks, reset, force or remote contact.'
    Write-Host '  Merge and cherry-pick match the latest checkpoint linkage, stop on conflicts and restore every affected repository.'
    Write-Host '  Fetch updates remote-tracking refs only and reports drift; it never merges.'
    Write-Host '  Pull is fetch plus the approved mapped merge; push publishes working branches then metadata and reports partial failure.'
    Write-Host '  Rebase replays affected branches onto a new base under backup refs and never publishes or force-pushes.'
    Write-Host ''
    Write-Host 'Skills:'
    Write-Host '  -SkillAction <action>      list (default) | add | remove | status'
    Write-Host '  -SkillId <id>              Catalog skill id for add or remove'
    Write-Host '  -Force                     Remove a mandatory skill'
    Write-Host ''
    Write-Host 'Update options:'
    Write-Host '  Portable projects only; copies the system runtime into .devkit/engine.'
    Write-Host '  -Force                     Downgrade when the source runtime is older'
    Write-Host ''
    Write-Host 'Reports:'
    Write-Host '  -ReportAction <action>     write (default) | send | list'
    Write-Host '  -ReportPath <path>         Local report file for send'
    Write-Host '  -SendTarget <target>       local (default) | remote'
    Write-Host '  -ReportKind <kind>         agent-failure | capability-gap | setup-failure'
    Write-Host '                             validation-failure | test-failure | other'
    Write-Host '  -ReportCommand <token>     Command name only, for example validate'
    Write-Host '  -ReportExitCode <number>   Exit code to record'
    Write-Host '  -ReportReasonCode <token>  Machine-readable reason code'
    Write-Host '  -ReportCounts <key=n>      Numeric counts, for example checks=143,failures=2'
    Write-Host '  -Approve                   Post with gh when the target is the DevKit default;'
    Write-Host '                             otherwise prepare .issue.md for manual submission'
    Write-Host '  Reports are written to .devkit/reports and contain no paths or private data.'
}

try {
    if ($Command -ne 'help') {
        Assert-DevKitRuntimeCommand
        if ($Command -ne 'version') {
            Assert-DevKitPortableOwner -ProjectRoot $Path
        }
    }

    # Commands that need Git must fail with exit code 5 (missing runtime
    # dependency) when Git is not installed.
    $RequiresGit = $false
    if ($Command -in 'init', 'setup', 'git', 'inventory', 'sync') {
        $RequiresGit = $true
    }
    if ($Command -eq 'private' -and $PrivateAction -in 'collect', 'prune', 'restore') {
        $RequiresGit = $true
    }
    if ($Command -eq 'skills' -and @('add', 'remove') -contains $SkillAction) {
        $RequiresGit = $true
    }
    if ($RequiresGit -and -not (Get-Command git -ErrorAction SilentlyContinue)) {
        Write-Host 'FAIL Git was not found in PATH.' -ForegroundColor Red
        Write-Host 'This command requires Git (missing runtime dependency).' -ForegroundColor Red
        exit 5
    }

    switch ($Command) {
        'init' {
            if (-not $PSBoundParameters.ContainsKey('WorkspaceKind')) {
                $WorkspaceKind = 'plain'
            }
            if (-not $PSBoundParameters.ContainsKey('EngineMode')) {
                $EngineMode = 'system'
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

            $InitToolOverrides = @{}
            if ($PSBoundParameters.ContainsKey('NoOpenCode')) {
                $InitToolOverrides['OpenCode'] = -not [bool]$NoOpenCode
            }
            if ($PSBoundParameters.ContainsKey('OpenClaude')) {
                $InitToolOverrides['OpenClaude'] = [bool]$OpenClaude
            }

            $Result = Initialize-DevKitProject `
                -Path $Path `
                -ProjectId $ProjectId `
                -ProjectName $ProjectName `
                -WorkspaceKind $WorkspaceKind `
                -EngineMode $EngineMode `
                -PrivateData $Selections `
                @InitToolOverrides `
                -CoreRepository $CoreRepository `
                -ReportRemote $ReportRemote `
                -Force:$Force

            Write-Host ''
            Write-Host 'Next steps:' -ForegroundColor Cyan
            Write-Host ("  1. Edit {0}" -f $Result.ConfigPath)
            Write-Host ("  2. Run: {0} setup -Path '{1}'" -f $PSCommandPath, $Result.ProjectRoot)
            Write-Host ("  3. Run: {0} validate -Path '{1}'" -f $PSCommandPath, $Result.ProjectRoot)
        }
        'setup' {
            $SetupArguments = @{
                Path            = $Path
                Force           = $Force
                DryRun          = $DryRun
                SkipValidate    = $SkipValidate
                NoToolMigration = $NoToolMigration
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
            try {
                Invoke-DevKitValidation @ValidateArguments
            }
            catch {
                Write-Host ("FAIL {0}" -f $_.Exception.Message) -ForegroundColor Red
                exit 2
            }
        }
        'doctor' {
            $Doctor = Get-DevKitDoctor -Path $Path
            if (-not $Doctor.Ok) {
                exit 1
            }
        }
        'git' {
            $GitArguments = @()
            if (-not [string]::IsNullOrWhiteSpace($GitArgumentsJson)) {
                $JsonText = $GitArgumentsJson.Trim()
                if (-not ($JsonText.StartsWith('[', [System.StringComparison]::Ordinal) -and
                        $JsonText.EndsWith(']', [System.StringComparison]::Ordinal))) {
                    throw 'GitArgumentsJson must be a JSON array of Git arguments, for example ["status"].'
                }
                try {
                    $Parsed = $JsonText | ConvertFrom-Json -ErrorAction Stop
                }
                catch {
                    # Windows PowerShell 5.1 running this script with -File strips
                    # double quotes from command-line arguments, so ["status"]
                    # arrives as [status]. Accept that common form as well.
                    if ($JsonText -notmatch '"' -and $JsonText -notmatch "'") {
                        $Inner = $JsonText.Substring(1, $JsonText.Length - 2).Trim()
                        if ([string]::IsNullOrWhiteSpace($Inner)) {
                            $Parsed = @()
                        }
                        else {
                            $Parsed = @()
                            foreach ($Part in @($Inner -split ',')) {
                                $Parsed += $Part.Trim()
                            }
                        }
                    }
                    else {
                        throw "GitArgumentsJson is not valid JSON. $($_.Exception.Message)"
                    }
                }
                $Items = @($Parsed | Where-Object { $null -ne $_ })
                foreach ($Item in $Items) {
                    if ($Item -isnot [string]) {
                        throw 'GitArgumentsJson must contain only string arguments.'
                    }
                }
                $GitArguments = @($Items | ForEach-Object { [string]$_ })
            }

            $GitResult = Invoke-DevKitProjectGitCommand `
                -Path $Path `
                -ConfigPath $Config `
                -Arguments $GitArguments `
                -Approve:$Approve
            if ($GitResult.ExitCode -ne 0) {
                exit $GitResult.ExitCode
            }
        }
        'version' {
            $RuntimeRoot = Get-DevKitRuntimeRoot
            Write-Host (Get-DevKitRuntimeVersion -RuntimeRoot $RuntimeRoot)
        }
        'private' {
            $ProjectRoot = Resolve-DevKitProjectRootPath -Path $Path
            switch ($PrivateAction) {
                'collect' {
                    if ([string]::IsNullOrWhiteSpace($PrivateSource)) {
                        throw 'Pass -PrivateSource with the file or directory to collect.'
                    }
                    $PrivateResult = Invoke-DevKitPrivateCollect `
                        -ProjectRoot $ProjectRoot `
                        -Source $PrivateSource `
                        -Destination $PrivateDestination `
                        -Force:$Force `
                        -Approve:$Approve
                    foreach ($Entry in @($PrivateResult.Entries)) {
                        Write-Host ("  {0}  {1}  {2}" -f $Entry.id, $Entry.status, $Entry.source)
                    }
                    if ($PrivateResult.ExitCode -eq 3) {
                        Write-Host 'APPROVAL REQUIRED : commit the collected private data.' -ForegroundColor Yellow
                        Write-Host 'Rerun the same command with -Approve after reviewing the copy.' -ForegroundColor Yellow
                        exit 3
                    }
                    if ($PrivateResult.ExitCode -ne 0) {
                        throw "The private data commit failed with exit code $($PrivateResult.ExitCode)."
                    }
                    Write-Host "Manifest: $($PrivateResult.ManifestPath)"
                    Write-Host 'Collected and committed. The source is now a link into .devkit/private.' -ForegroundColor Green
                }
                'verify' {
                    $PrivateResult = Invoke-DevKitPrivateVerify -ProjectRoot $ProjectRoot -Id $PrivateId
                    foreach ($Result in @($PrivateResult.Results)) {
                        $Label = if ($Result.Ok) { 'OK  ' } else { 'FAIL' }
                        Write-Host ("  {0} {1}  {2}  {3}" -f $Label, $Result.Id, $Result.Status, $Result.Destination)
                    }
                    if (-not $PrivateResult.Ok) {
                        throw "$($PrivateResult.Failed) private data entries failed verification."
                    }
                    Write-Host 'Private data manifest verified.' -ForegroundColor Green
                }
                'prune' {
                    $PrivateResult = Invoke-DevKitPrivatePrune `
                        -ProjectRoot $ProjectRoot `
                        -Id $PrivateId `
                        -All:$PrivateAll `
                        -Approve:$Approve
                    foreach ($Entry in @($PrivateResult.Entries)) {
                        Write-Host ("  {0}  {1}  {2}" -f $Entry.id, $Entry.status, $Entry.source)
                    }
                    if ($PrivateResult.ExitCode -ne 0) {
                        throw "The private data prune commit failed with exit code $($PrivateResult.ExitCode)."
                    }
                    Write-Host 'Source links removed; committed copies remain in .devkit/private.' -ForegroundColor Green
                }
                'restore' {
                    if ([string]::IsNullOrWhiteSpace($PrivateId)) {
                        throw 'Pass -PrivateId with the entry to restore.'
                    }
                    $PrivateResult = Invoke-DevKitPrivateRestore `
                        -ProjectRoot $ProjectRoot `
                        -Id $PrivateId `
                        -Approve:$Approve
                    Write-Host ("  {0}  {1}  {2}" -f $PrivateResult.Entry.id, $PrivateResult.Entry.status, $PrivateResult.Entry.source)
                    if ($PrivateResult.ExitCode -ne 0) {
                        throw "The private data restore commit failed with exit code $($PrivateResult.ExitCode)."
                    }
                    Write-Host 'Private data restored.' -ForegroundColor Green
                }
                'list' {
                    $Entries = @(Get-DevKitPrivateDataList -ProjectRoot $ProjectRoot)
                    if ($Entries.Count -eq 0) {
                        Write-Host 'No collected private data.'
                    }
                    else {
                        foreach ($Entry in $Entries) {
                            Write-Host ("  {0}  {1}  {2}  {3}" -f $Entry.id, $Entry.status, $Entry.size, $Entry.source)
                        }
                    }
                }
            }
        }
        'inventory' {
            $ProjectRoot = Resolve-DevKitProjectRootPath -Path $Path
            $InventoryArguments = @{
                ProjectRoot      = $ProjectRoot
                InventoryAction = $InventoryAction
            }
            if ($InventoryPath) {
                $InventoryArguments.InventoryPath = $InventoryPath
            }
            if ($PSBoundParameters.ContainsKey('InventoryTracking')) {
                $InventoryArguments.InventoryTracking = $InventoryTracking
            }
            Invoke-DevKitInventory @InventoryArguments
        }
        'sync' {
            $ProjectRoot = Resolve-DevKitProjectRootPath -Path $Path
            $SyncArguments = @{
                ProjectRoot   = $ProjectRoot
                SyncAction   = $SyncAction
                Message       = $Message
                BranchAction  = $BranchAction
                Name          = $Name
                From          = $From
                PreserveLocal = $PreserveLocal
                Approve       = $Approve
            }
            if ($Scope) { $SyncArguments.Scope = $Scope }
            if ($To) { $SyncArguments.To = $To }
            if ($ProductCommit) { $SyncArguments.ProductCommit = $ProductCommit }
            if ($DevkitCommit) { $SyncArguments.DevkitCommit = $DevkitCommit }
            if (@($ChildCommit).Count -gt 0) { $SyncArguments.ChildCommit = @($ChildCommit | ForEach-Object { [string]$_ }) }
            if ($Remote) { $SyncArguments.Remote = $Remote }
            if ($Branch) { $SyncArguments.Branch = $Branch }
            if ($ProductRemote) { $SyncArguments.ProductRemote = $ProductRemote }
            if ($DevkitRemote) { $SyncArguments.DevkitRemote = $DevkitRemote }
            if (@($ChildRemote).Count -gt 0) { $SyncArguments.ChildRemote = @($ChildRemote | ForEach-Object { [string]$_ }) }
            if ($RebaseOnto) { $SyncArguments.RebaseOnto = $RebaseOnto }
            if ($ConfirmHistoryRewrite) { $SyncArguments.ConfirmHistoryRewrite = $true }
            Invoke-DevKitSync @SyncArguments
        }
        'skills' {
            $SkillArguments = @{
                Path   = $Path
                Action = $SkillAction
            }
            if ($Config) {
                $SkillArguments.ConfigPath = $Config
            }
            if (-not [string]::IsNullOrWhiteSpace($SkillId)) {
                $SkillArguments.Id = $SkillId
            }
            if ($Force) {
                $SkillArguments.Force = $true
            }
            Invoke-DevKitSkills @SkillArguments
        }
        'update' {
            $UpdateArguments = @{
                Path = $Path
            }
            if ($Config) {
                $UpdateArguments.ConfigPath = $Config
            }
            if ($Force) {
                $UpdateArguments.Force = $true
            }
            $null = Invoke-DevKitUpdate @UpdateArguments
        }
        'report' {
            $ProjectRoot = Resolve-DevKitProjectRootPath -Path $Path
            switch ($ReportAction) {
                'write' {
                    $ReportPath = Write-DevKitProjectReport `
                        -ProjectRoot $ProjectRoot `
                        -Kind $ReportKind `
                        -Command $ReportCommand `
                        -ExitCode $ReportExitCode `
                        -ReasonCode $ReportReasonCode `
                        -Counts $ReportCounts
                    Write-Host $ReportPath
                }
                'list' {
                    $Reports = @(Get-DevKitReportFiles -ProjectRoot $ProjectRoot)
                    if ($Reports.Count -eq 0) {
                        Write-Host 'No local reports.'
                    }
                    else {
                        foreach ($Report in $Reports) {
                            Write-Host $Report.FullName
                        }
                    }
                }
                'send' {
                    if ([string]::IsNullOrWhiteSpace($ReportPath)) {
                        throw 'Pass -ReportPath with the local report to send.'
                    }
                    $SendResult = Send-DevKitProjectReport `
                        -ProjectRoot $ProjectRoot `
                        -ReportPath $ReportPath `
                        -Target $SendTarget `
                        -Approve:$Approve
                    if ($SendResult.Target -eq 'local') {
                        Write-Host "Sent: $($SendResult.Destination)"
                        Write-Host "SHA-256: $($SendResult.Sha256)"
                    }
                    elseif ($SendResult.Submitted) {
                        if ([string]::IsNullOrWhiteSpace([string]$SendResult.IssueUrl)) {
                            Write-Host "Submitted an issue to $($SendResult.Repo)."
                        }
                        else {
                            Write-Host "Submitted: $($SendResult.IssueUrl)"
                        }
                    }
                    else {
                        Write-Host "Remote target: $($SendResult.Url)"
                        Write-Host "Issue body: $($SendResult.IssueBody)"
                        if (-not [string]::IsNullOrWhiteSpace([string]$SendResult.Message)) {
                            Write-Host $SendResult.Message -ForegroundColor Yellow
                        }
                        Write-Host 'Prepared only. Nothing was uploaded or posted.' -ForegroundColor Yellow
                    }
                }
            }
        }
        'help' {
            Show-DevKitHelp
        }
    }
}
catch {
    Write-Host ("FAIL {0}" -f $_.Exception.Message) -ForegroundColor Red
    exit (Get-DevKitErrorExitCode -ErrorRecord $_)
}
